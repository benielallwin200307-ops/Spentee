import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import '../models/transaction.dart';
import '../models/roast.dart';
import '../models/budget.dart';
import '../models/savings_goal.dart';
import '../models/category_model.dart';
import '../models/lent_borrowed_record.dart';
import '../theme/app_theme.dart';
import '../services/auth_service.dart';
import '../services/ai_chat_service.dart';
import '../services/roast_engine.dart';
import '../services/roast_library.dart';
import '../services/financial_calculator.dart';
import '../services/sync_service.dart';
import '../services/notification_history_store.dart';
import '../services/notification_service.dart';
// ignore_for_file: depend_on_referenced_packages
import '../utils/date_restriction.dart';
import '../utils/amount_validation.dart';
import '../utils/app_currency.dart';
import '../utils/storage_directory_resolver.dart';

/// Immutable snapshot of a guest session's data taken before signing into
/// another existing account, enabling safe, duplicate-free merging.
class GuestDataSnapshot {
  final String guestUid;
  final List<Transaction> transactions;
  final List<Budget> budgets;
  final List<SavingsGoal> savingsGoals;
  final List<LentBorrowedRecord> debts;
  final List<CategoryItem> customCategories;
  final double openingBalance;
  final DateTime? openingBalanceUpdatedAt;
  final bool creditCardEnabled;

  const GuestDataSnapshot({
    required this.guestUid,
    required this.transactions,
    required this.budgets,
    required this.savingsGoals,
    required this.debts,
    required this.customCategories,
    required this.openingBalance,
    this.openingBalanceUpdatedAt,
    this.creditCardEnabled = false,
  });

  bool get hasData =>
      transactions.isNotEmpty ||
      budgets.isNotEmpty ||
      savingsGoals.isNotEmpty ||
      debts.isNotEmpty ||
      customCategories.isNotEmpty ||
      openingBalance != 0;
}

/// Counts of items newly merged from a guest snapshot into an existing account.
class GuestMergeSummary {
  final int transactionsMerged;
  final int budgetsMerged;
  final int goalsMerged;
  final int debtsMerged;
  final int categoriesMerged;
  final bool openingBalanceAdopted;

  const GuestMergeSummary({
    this.transactionsMerged = 0,
    this.budgetsMerged = 0,
    this.goalsMerged = 0,
    this.debtsMerged = 0,
    this.categoriesMerged = 0,
    this.openingBalanceAdopted = false,
  });

  int get totalMerged =>
      transactionsMerged +
      budgetsMerged +
      goalsMerged +
      debtsMerged +
      categoriesMerged +
      (openingBalanceAdopted ? 1 : 0);
}

/// Central state manager with persistent user profile and theme preferences.
class AppState extends ChangeNotifier {
  DateTime Function()? _customNowProvider;
  DateTime _nowProvider() => _customNowProvider?.call() ?? DateTime.now();
  Directory? _storageDirOverrideForTesting;

  /// Current local date/time used by state calculations (overridable in tests).
  DateTime get currentDateTime => _nowProvider();

  int _lastObservedYear = DateTime.now().year;
  int _lastObservedMonth = DateTime.now().month;
  int _lastObservedDay = DateTime.now().day;

  @visibleForTesting
  void setNowProviderForTesting(DateTime Function()? provider) {
    _customNowProvider = provider;
    final now = _nowProvider();
    _lastObservedYear = now.year;
    _lastObservedMonth = now.month;
    _lastObservedDay = now.day;
  }

  bool _isFutureDate(DateTime date) {
    if (_customNowProvider == null) {
      return DateRestriction.isFuture(date);
    }
    final now = _nowProvider();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    return target.isAfter(today);
  }

  @visibleForTesting
  void setStorageDirOverrideForTesting(Directory? dir) {
    _storageDirOverrideForTesting = dir;
  }

  // Main Balance: reflects opening balance + actual money flow after income,
  // expenses, investments, lending, borrowing, and repayments.
  double _openingBalance = 0.0;
  double get openingBalance => _openingBalance;
  DateTime? _openingBalanceUpdatedAt;

  double _balance = 0.0;
  double get balance => _balance;

  static const List<String> cashAndBankAccounts = [
    'Primary Bank Account',
  ];

  /// Signed credit card running balance (starts at 0; purchases make it more
  /// negative; card payments bring it back toward 0).
  double get creditCardBalance {
    double bal = 0.0;
    for (final tx in _transactions) {
      if (tx.isDeleted) continue;
      if (tx.isCreditCardExpense) {
        bal -= tx.amount;
      } else if (tx.isCreditCardPayment) {
        bal += tx.amount;
      }
    }
    return bal;
  }

  /// Cash and bank funds combined (matches [availableBalance]; unpaid credit
  /// card expenses do not subtract from cash/bank funds, while credit card
  /// payments from Primary Bank Account reduce them).
  double get cashAndBankBalance => _balance;

  /// Spendable cash and bank funds (equals Main Balance; unaffected by unpaid
  /// credit card purchases until a payment transfer is made from bank/cash).
  double get availableBalance => _balance;

  /// Net Worth = Cash & Bank Balance + Signed Credit Card Balance + Money to Collect − Money to Repay
  double get netWorth =>
      _balance + creditCardBalance + totalLentOutstanding - totalBorrowedOutstanding;

  double _txCashDelta(Transaction tx) {
    if (tx.isDeleted) return 0.0;
    if (tx.isCreditCardExpense) return 0.0;
    if (tx.isCreditCardPayment) return -tx.amount;
    if (tx.isCashOutflow) return -tx.amount;
    if (tx.isCashInflow) return tx.amount;
    return 0.0;
  }

  /// Returns the effective spendable balance available for a new or edited outflow.
  /// If [excludeTransactionId] is provided, any cash effect of that existing transaction is
  /// temporarily reverted so the user can re-spend funds freed up by modifying it.
  double getEffectiveAvailableBalance({String? excludeTransactionId}) {
    if (excludeTransactionId == null || excludeTransactionId.isEmpty) {
      return _balance;
    }
    final idx = _transactions.indexWhere((t) => t.id == excludeTransactionId);
    if (idx < 0) return _balance;
    return _balance - _txCashDelta(_transactions[idx]);
  }

  /// Checks whether a cash outflow (expense, investment transfer, or lending) of
  /// [amount] can be afforded.
  bool canAffordOutflow(double amount, {String? excludeTransactionId}) {
    if (!amount.isFinite || amount <= 0) return false;
    final effectiveBal =
        getEffectiveAvailableBalance(excludeTransactionId: excludeTransactionId);
    return amount <= effectiveBal + 0.000001;
  }

  /// Checks whether an expense of [amount] can be afforded.
  /// An expense is allowed if and only if [amount] > 0 and [amount] <= effective available balance.
  bool canAffordExpense(double amount, {String? excludeTransactionId}) =>
      canAffordOutflow(amount, excludeTransactionId: excludeTransactionId);

  /// Returns effective cash and bank balance, excluding any prior delta from [excludeTransactionId].
  double getEffectiveCashAndBankBalance({String? excludeTransactionId}) =>
      getEffectiveAvailableBalance(excludeTransactionId: excludeTransactionId);

  /// Checks whether a credit card payment of [amount] can be funded from cash/bank balances.
  bool canAffordCreditCardPayment(
    double amount, {
    String? excludeTransactionId,
  }) {
    if (!amount.isFinite || amount <= 0) return false;
    final effectiveCashAndBank = getEffectiveCashAndBankBalance(
      excludeTransactionId: excludeTransactionId,
    );
    return amount <= effectiveCashAndBank + 0.000001;
  }

  /// Updates the user's opening balance and deterministically recalculates
  /// the available balance without touching historical transactions.
  Future<bool> setOpeningBalance(double amount) async {
    if (!AmountValidation.isValidAmountValue(amount, allowZero: true)) {
      return false;
    }
    _openingBalance = amount;
    _openingBalanceUpdatedAt = _nowProvider();
    _recalculateBalance();
    refreshRoast();
    rescheduleNotifications();
    notifyListeners();
    await saveTransactionsToStorage();
    await saveToStorage();
    return true;
  }


  // User Profile
  String _userUid = '';
  String get userUid => _userUid;

  String _userName = 'Alex';
  String get userName => _userName;

  String _userEmail = 'alex@example.com';
  String get userEmail => _userEmail;

  String _userGender = 'male';
  String get userGender => _userGender;

  bool _isAuthenticated = false;
  bool get isAuthenticated => _isAuthenticated;

  bool _isGuest = false;
  bool get isGuest {
    final fbUser = AuthService.instance.currentUser;
    if (fbUser != null && _userUid.isNotEmpty && _userUid == fbUser.uid) {
      return fbUser.isAnonymous;
    }
    return _isGuest;
  }

  // Single unified Spentee theme (Neon Mint & Teal-Navy)
  String _selectedMascot = 'default';
  String get selectedMascot => _selectedMascot;
  bool get isFemaleMascot => _selectedMascot == 'female';
  MascotThemeData get mascotTheme => MascotThemeData.defaultTheme;

  // Isolated per-user profile mapping keyed by user UID
  final Map<String, dynamic> _userProfiles = {};
  Map<String, dynamic> get userProfiles => _userProfiles;
  final Set<String> _legacyUserUids = {
    'dss2jlEKu5MZxx6diMLLBez92vj2',
    'TbAJfw8lhRRYRp4olcHD7zGlCnp2',
    '2SQElZNM3vaItUjEssRvtGZhv3m1',
  };

  // ─── First-Time App Guided Tour State & Per-User Persistence ─────────────
  bool _hasCompletedAppTour = false;
  int _appTourResumeStep = 0;
  bool _hasCompletedOnboarding = false;
  bool _tourReplayRequested = false;

  bool get hasCompletedAppTour => _hasCompletedAppTour;
  int get appTourResumeStep => _appTourResumeStep;
  bool get hasCompletedOnboarding => _hasCompletedOnboarding;
  bool get hasPendingAppTourReplay => _tourReplayRequested;

  /// True when an authenticated, verified user who completed normal onboarding
  /// has not yet finished or skipped the interactive walkthrough.
  bool get shouldShowInitialAppTour =>
      _isAuthenticated &&
      !requiresEmailVerification &&
      _hasCompletedOnboarding &&
      !_hasCompletedAppTour;

  @visibleForTesting
  void setOnboardingCompletedForTesting(bool completed) {
    _hasCompletedOnboarding = completed;
    if (_userUid.isNotEmpty) {
      final existing = _userProfiles[_userUid] is Map
          ? Map<String, dynamic>.from(_userProfiles[_userUid])
          : <String, dynamic>{};
      existing['hasCompletedOnboarding'] = completed;
      _userProfiles[_userUid] = existing;
    }
    notifyListeners();
  }

  /// Records that normal onboarding has completed for the current user/session.
  Future<void> markOnboardingCompleted() async {
    _hasCompletedOnboarding = true;
    if (_userUid.isNotEmpty) {
      final existing = _userProfiles[_userUid] is Map
          ? Map<String, dynamic>.from(_userProfiles[_userUid])
          : <String, dynamic>{};
      existing['hasCompletedOnboarding'] = true;
      _userProfiles[_userUid] = existing;
    }
    await saveAppTourToStorage();
    await saveToStorage();
  }

  /// Persists the active tour step index so interrupted sessions can resume
  /// cleanly without resetting user progress or triggering duplicate overlays.
  Future<void> saveAppTourProgress(
    int stepIndex, {
    bool forcePersist = false,
  }) async {
    final clamped = stepIndex.clamp(0, 6);
    if (!forcePersist && _appTourResumeStep == clamped) return;
    _appTourResumeStep = clamped;
    await saveAppTourToStorage();
  }

  /// Marks the interactive guided tour completed (via Finish or Skip Tour)
  /// cleanly per user account so it never auto-reappears.
  Future<void> completeAppTour() async {
    _hasCompletedAppTour = true;
    _appTourResumeStep = 0;
    if (_userUid.isNotEmpty) {
      final existing = _userProfiles[_userUid] is Map
          ? Map<String, dynamic>.from(_userProfiles[_userUid])
          : <String, dynamic>{};
      existing['hasCompletedAppTour'] = true;
      existing['hasCompletedOnboarding'] = _hasCompletedOnboarding;
      _userProfiles[_userUid] = existing;
    }
    notifyListeners();
    await saveAppTourToStorage();
    await saveToStorage();
  }

  /// Requests an on-demand tour replay from Settings / Help & Support without
  /// modifying onboarding, language, transactions, budgets, or account settings.
  void requestAppTourReplay() {
    _tourReplayRequested = true;
    notifyListeners();
  }

  /// Consumes a pending replay request once MainShell begins playing the tour.
  bool consumeAppTourReplayRequest() {
    if (!_tourReplayRequested) return false;
    _tourReplayRequested = false;
    return true;
  }

  Future<File?> _getAppTourFile() async {
    try {
      final dir = await _getAppStorageDirectory();
      if (dir == null) return null;
      if (_userUid.isNotEmpty) {
        return File('${dir.path}/spentee_app_tour_$_userUid.json');
      }
      return File('${dir.path}/spentee_app_tour_guest.json');
    } catch (e) {
      debugPrint('App tour storage lookup error: $e');
      return null;
    }
  }

  Future<void> saveAppTourToStorage() async {
    try {
      final file = await _getAppTourFile();
      if (file == null) return;
      final payload = jsonEncode({
        'hasCompletedAppTour': _hasCompletedAppTour,
        'appTourResumeStep': _appTourResumeStep,
        'hasCompletedOnboarding': _hasCompletedOnboarding,
      });
      if (!file.parent.existsSync()) {
        file.parent.createSync(recursive: true);
      }
      file.writeAsStringSync(payload, flush: true);
    } catch (e) {
      debugPrint('Error saving app tour state: $e');
    }
  }

  Future<void> loadAppTourFromStorage() async {
    try {
      _hasCompletedAppTour = false;
      _appTourResumeStep = 0;
      final file = await _getAppTourFile();
      if (file != null && await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final data = jsonDecode(content);
          if (data is Map<String, dynamic>) {
            if (data['hasCompletedAppTour'] is bool) {
              _hasCompletedAppTour = data['hasCompletedAppTour'] as bool;
            }
            if (data['appTourResumeStep'] is int) {
              _appTourResumeStep =
                  (data['appTourResumeStep'] as int).clamp(0, 6);
            }
            if (data['hasCompletedOnboarding'] is bool &&
                data['hasCompletedOnboarding'] == true) {
              _hasCompletedOnboarding = true;
            }
          }
        }
      }
      if (_userUid.isNotEmpty && _userProfiles[_userUid] is Map) {
        final profileMap = _userProfiles[_userUid] as Map;
        if (profileMap['hasCompletedAppTour'] == true) {
          _hasCompletedAppTour = true;
        }
        if (profileMap['hasCompletedOnboarding'] == true) {
          _hasCompletedOnboarding = true;
        }
      }
      if (_hasCompletedAppTour) {
        _appTourResumeStep = 0;
      }
    } catch (e) {
      debugPrint('Error loading app tour state: $e');
    }
  }

  StreamSubscription<dynamic>? _authStateSub;
  Timer? _syncRescheduleTimer;

  void _scheduleSyncedNotificationRefresh() {
    if (!NotificationService.instance.shouldRunReschedule) return;
    _syncRescheduleTimer?.cancel();
    _syncRescheduleTimer = Timer(const Duration(milliseconds: 250), () {
      _syncRescheduleTimer = null;
      if (_isAuthenticated && _userUid.isNotEmpty) {
        rescheduleNotifications();
      }
    });
  }

  AppState() {
    // Listen to Firebase auth state changes to keep session synchronized
    try {
      _authStateSub = AuthService.instance.authStateChanges.listen((user) async {
      if (user == null && _isAuthenticated && !_userUid.startsWith('local_')) {
        if (_userUid.isNotEmpty) {
          _saveUserPrefsToProfile(_userUid);
        }
        try {
          await NotificationService.instance.cancelAll();
        } catch (e) {
          debugPrint('Notification cancel error on auth sign-out: $e');
        }
        _isAuthenticated = false;
        _isGuest = false;
        _requiresEmailVerification = false;
        _userUid = '';
        _userName = 'User';
        _userEmail = '';
        _transactions.clear();
        _openingBalance = 0.0;
        _openingBalanceUpdatedAt = null;
        _balance = 0.0;
        _budgets.clear();
        _initializedBudgetMonths.clear();
        _viewedBudgetSummaryMonths.clear();
        _hasCompletedAppTour = false;
        _appTourResumeStep = 0;
        _tourReplayRequested = false;
        _savingsGoals.clear();
        _debts.clear();
        _resetAiAndConsentState();
        _resetUserNotificationAndRoastState();
        _resetCategoriesToDefaults();
        SyncService.instance.stopListening();
        refreshRoast();
        notifyListeners();
      } else if (user != null) {
        final bool isDifferentUser = (!_isAuthenticated || _userUid != user.uid);
        final String prevUid = _userUid;
        if (isDifferentUser && prevUid.isNotEmpty) {
          _saveUserPrefsToProfile(prevUid);
        }
        _isAuthenticated = true;
        _isGuest = user.isAnonymous;
        _requiresEmailVerification =
            AuthService.shouldEnforceVerificationForUser(user);
        _userUid = user.uid;
        _userEmail = user.email ?? (isDifferentUser ? '' : _userEmail);
        if (user.displayName != null && user.displayName!.isNotEmpty) {
          _userName = user.displayName!;
        } else if (isDifferentUser) {
          final savedName = (_userProfiles[user.uid] is Map)
              ? _userProfiles[user.uid]['userName']?.toString()
              : null;
          if (savedName != null && savedName.trim().isNotEmpty) {
            _userName = savedName.trim();
          } else {
            _userName = user.isAnonymous ? 'Guest' : 'Spentee User';
          }
        }
        if (_userProfiles.containsKey(user.uid) &&
            _userProfiles[user.uid]['selectedMascot'] != null) {
          _selectedMascot = _userProfiles[user.uid]['selectedMascot'];
          _userGender = _selectedMascot;
        }
        if (isDifferentUser) {
          try {
            await NotificationService.instance.cancelAll();
          } catch (e) {
            debugPrint('Notification cancel error on user switch: $e');
          }
          _resetAiAndConsentState();
          _loadUserPrefsFromProfile(user.uid, preserveOnboardingLang: prevUid.isEmpty);
          _viewedBudgetSummaryMonths.clear();
          _hasCompletedAppTour = false;
          _appTourResumeStep = 0;
          _tourReplayRequested = false;
          _resetCategoriesToDefaults();
          if (!_requiresEmailVerification) {
            await _promoteOfflineData(user.uid);
          }
          await loadTransactionsFromStorage();
          await loadBudgetsFromStorage();
          await loadAppTourFromStorage();
          await loadSavingsGoalsFromStorage();
          await loadDebtsFromStorage();
          await loadCategoriesFromStorage();
          await loadChatSessionsFromDisk();
          await ensureMonthlyBudgetsInitialized();
          refreshRoast();
          rescheduleNotifications();
          notifyListeners();
        }
        if (!_requiresEmailVerification) {
          _initSync();
        }
      }
      });
    } catch (e) {
      debugPrint('Auth listener init error: $e');
    }
  }

  @override
  void dispose() {
    _syncRescheduleTimer?.cancel();
    _syncRescheduleTimer = null;
    _authStateSub?.cancel();
    _authStateSub = null;
    super.dispose();
  }

  bool _requiresEmailVerification = false;
  bool get requiresEmailVerification =>
      _requiresEmailVerification ||
      AuthService.instance.isCurrentUserVerificationPending;

  @visibleForTesting
  void setEmailVerificationPendingForTesting(bool pending) {
    _requiresEmailVerification = pending;
    notifyListeners();
  }

  Future<bool> refreshEmailVerificationStatus() async {
    final verified = await AuthService.instance.reloadAndCheckEmailVerified();
    if (verified) {
      _requiresEmailVerification = false;
      if (_userUid.isNotEmpty && !_userUid.startsWith('local_')) {
        await _promoteOfflineData(_userUid);
        _initSync();
      }
      rescheduleNotifications();
      notifyListeners();
    }
    return verified;
  }

  @visibleForTesting
  Future<void> Function(String uid, String? password)? testReauthHandler;

  @visibleForTesting
  Future<void> Function(String uid)? testRemoteDataDeleteHandler;

  @visibleForTesting
  Future<void> Function(String uid, String? password)? testAuthDeleteHandler;

  /// Testing helper to initialize sync handlers with a dummy user UID
  @visibleForTesting
  void initSyncForTesting([String uid = 'test_user_uid']) {
    _userUid = uid;
    _isAuthenticated = true;
    _initSync();
  }

  /// Initialize Firestore sync: set up callbacks and start real-time listeners.
  Future<void> _initSync({bool awaitMigration = false}) async {
    if (_userUid.isEmpty ||
        _userUid.startsWith('local_') ||
        requiresEmailVerification) {
      return;
    }

    final sync = SyncService.instance;
    sync.setActiveUid(_userUid);
    sync.stopListening();

    // Register callbacks for remote changes using resilient union-merge strategy
    sync.onTransactionsChanged = (remoteTxs) {
      final txMap = <String, Transaction>{};
      for (final tx in _transactions) {
        txMap[tx.id] = tx;
      }
      for (final remote in remoteTxs) {
        final local = txMap[remote.id];
        if (local == null || remote.updatedAt.isAfter(local.updatedAt) || remote.updatedAt.isAtSameMomentAs(local.updatedAt)) {
          txMap[remote.id] = remote;
        }
      }
      _transactions.clear();
      _transactions.addAll(txMap.values.where((tx) => !tx.isDeleted));
      _transactions.sort((a, b) => b.date.compareTo(a.date));
      _recalculateBalance();
      refreshRoast();
      _scheduleSyncedNotificationRefresh();
      notifyListeners();
      saveTransactionsToStorage();
    };

    sync.onBudgetsChanged = (remoteBudgets) async {
      final budgetMap = <String, Budget>{};
      for (final b in _budgets) {
        budgetMap[b.id] = b;
      }
      bool cyclesUpdated = false;
      for (final remote in remoteBudgets) {
        if (remote.isDeleted) {
          final key = Budget.monthKey(remote.year, remote.month);
          if (_initializedBudgetMonths.add(key)) {
            cyclesUpdated = true;
          }
        }
        final local = budgetMap[remote.id];
        if (local == null || remote.updatedAt.isAfter(local.updatedAt) || remote.updatedAt.isAtSameMomentAs(local.updatedAt)) {
          budgetMap[remote.id] = remote;
        }
      }
      _budgets.clear();
      _budgets.addAll(budgetMap.values.where((b) => !b.isDeleted));
      _deduplicateBudgets();
      for (final b in _budgets) {
        if (_initializedBudgetMonths.add(Budget.monthKey(b.year, b.month))) {
          cyclesUpdated = true;
        }
      }
      if (cyclesUpdated) {
        await saveBudgetCyclesToStorage();
      }
      await ensureMonthlyBudgetsInitialized();
      refreshRoast();
      _scheduleSyncedNotificationRefresh();
      notifyListeners();
      await saveBudgetsToStorage();
    };

    sync.onSavingsGoalsChanged = (remoteGoals) {
      final goalMap = <String, SavingsGoal>{};
      for (final g in _savingsGoals) {
        goalMap[g.id] = g;
      }
      for (final remote in remoteGoals) {
        final local = goalMap[remote.id];
        if (local == null || remote.updatedAt.isAfter(local.updatedAt) || remote.updatedAt.isAtSameMomentAs(local.updatedAt)) {
          goalMap[remote.id] = remote;
        }
      }
      _savingsGoals.clear();
      _savingsGoals.addAll(goalMap.values.where((g) => !g.isDeleted));
      notifyListeners();
      saveSavingsGoalsToStorage();
    };

    sync.onDebtsChanged = (remoteDebts) {
      final debtMap = <String, LentBorrowedRecord>{};
      for (final d in _debts) {
        debtMap[d.id] = d;
      }
      for (final remote in remoteDebts) {
        final local = debtMap[remote.id];
        if (local == null) {
          debtMap[remote.id] = remote;
        } else {
          // Merge repayments additively by repayment ID
          final repMap = <String, RepaymentRecord>{};
          for (final r in local.repayments) {
            repMap[r.id] = r;
          }
          for (final r in remote.repayments) {
            repMap[r.id] = r;
          }
          final mergedRepayments = repMap.values.toList()
            ..sort((a, b) => b.date.compareTo(a.date));

          final newerRecord = (remote.updatedAt.isAfter(local.updatedAt) ||
                  remote.updatedAt.isAtSameMomentAs(local.updatedAt))
              ? remote
              : local;

          debtMap[remote.id] = newerRecord.copyWith(
            repayments: mergedRepayments,
          );
        }
      }
      _debts.clear();
      _debts.addAll(debtMap.values.where((d) => !d.isDeleted));

      // Reflect debt and repayment transactions locally for deterministic balance sync
      for (final debt in _debts) {
        final dTxId = 'tx_debt_${debt.id}';
        final existingDTxIdx = _transactions.indexWhere((t) => t.id == dTxId);
        final dTx = _buildDebtTransaction(debt);
        if (existingDTxIdx >= 0) {
          _transactions[existingDTxIdx] = dTx;
        } else {
          _transactions.add(dTx);
        }
        for (final r in debt.repayments) {
          final rTxId = 'tx_rep_${r.id}';
          final existingRTxIdx = _transactions.indexWhere((t) => t.id == rTxId);
          final rTx = _buildRepaymentTransaction(debt: debt, repayment: r);
          if (existingRTxIdx >= 0) {
            _transactions[existingRTxIdx] = rTx;
          } else {
            _transactions.add(rTx);
          }
        }
      }
      final activeDebtIds = _debts.map((d) => d.id).toSet();
      final activeRepIds =
          _debts.expand((d) => d.repayments.map((r) => r.id)).toSet();
      _transactions.removeWhere((t) {
        if (t.isLent || t.isBorrowed) {
          return t.debtId != null && !activeDebtIds.contains(t.debtId);
        }
        if (t.isRepaymentReceived || t.isRepaymentMade) {
          final repId = t.id.replaceFirst('tx_rep_', '');
          return !activeRepIds.contains(repId);
        }
        return false;
      });
      _transactions.sort((a, b) => b.date.compareTo(a.date));
      _recalculateBalance();
      saveTransactionsToStorage();
      notifyListeners();
      saveDebtsToStorage();
    };

    sync.onCategoriesChanged = (remoteCategories) {
      final customMap = <String, CategoryItem>{};
      for (final c in _customCategories.where((c) => c.isCustom)) {
        if (c.userId == null || c.userId == _userUid) {
          customMap[c.id] = c;
        }
      }
      for (final remote in remoteCategories) {
        if (remote.isCustom) {
          // Security isolation: reject any remote category that belongs to another user
          if (remote.userId != null && remote.userId != _userUid) {
            continue;
          }
          final local = customMap[remote.id];
          final localTombstone = _deletedCategoryTombstones[remote.id];

          if (remote.isDeleted) {
            if (local == null ||
                remote.updatedAt.isAfter(local.updatedAt) ||
                remote.updatedAt.isAtSameMomentAs(local.updatedAt)) {
              customMap.remove(remote.id);
              if (localTombstone == null ||
                  remote.updatedAt.isAfter(localTombstone.updatedAt)) {
                _deletedCategoryTombstones[remote.id] =
                    remote.userId == null && _userUid.isNotEmpty
                        ? remote.copyWith(userId: _userUid)
                        : remote;
              }
            }
            continue;
          }

          if (localTombstone != null &&
              localTombstone.updatedAt.isAfter(remote.updatedAt)) {
            // Local deletion is newer than remote active version; preserve deletion
            continue;
          }

          if (local == null ||
              remote.updatedAt.isAfter(local.updatedAt) ||
              remote.updatedAt.isAtSameMomentAs(local.updatedAt)) {
            _deletedCategoryTombstones.remove(remote.id);
            customMap[remote.id] = remote.userId == null && _userUid.isNotEmpty
                ? remote.copyWith(userId: _userUid)
                : remote;
          }
        }
      }
      final defaults = _customCategories.where((c) => !c.isCustom).toList();
      _customCategories.clear();
      _customCategories.addAll(defaults);
      _customCategories.addAll(customMap.values.where((c) => !c.isDeleted));
      notifyListeners();
      saveCategoriesToStorage();
    };

    sync.onProfileChanged = (profileData) {
      bool changed = false;
      bool balanceChanged = false;
      if (profileData['selectedMascot'] != null && profileData['selectedMascot'] != _selectedMascot) {
        _selectedMascot = profileData['selectedMascot'];
        _userGender = _selectedMascot;
        changed = true;
      }
      bool languageChanged = false;
      if (profileData['selectedLanguage'] != null) {
        final normRemoteLang =
            RoastLibrary.normalizeLanguage(profileData['selectedLanguage'].toString());
        if (normRemoteLang != _selectedLanguage) {
          _selectedLanguage = normRemoteLang;
          _roastCycleIndex = 0;
          if (_userUid.isNotEmpty) {
            _saveUserPrefsToProfile(_userUid);
          }
          changed = true;
          languageChanged = true;
        }
      }
      bool currencyChanged = false;
      if (profileData['currencyCode'] != null) {
        final normRemoteCurrency =
            AppCurrencies.normalizeCode(profileData['currencyCode'].toString());
        final remoteCurrencyUpdatedStr = profileData['currencyUpdatedAt'] as String?;
        final remoteCurrencyUpdatedAt = remoteCurrencyUpdatedStr != null
            ? DateTime.tryParse(remoteCurrencyUpdatedStr)
            : null;
        final shouldApplyCurrency =
            (_currencyUpdatedAt == null && remoteCurrencyUpdatedAt == null) ||
            (remoteCurrencyUpdatedAt != null &&
                (_currencyUpdatedAt == null ||
                    remoteCurrencyUpdatedAt.isAfter(_currencyUpdatedAt!)));
        if (shouldApplyCurrency && normRemoteCurrency != _currencyCode) {
          _currencyCode = normRemoteCurrency;
          _currencyUpdatedAt = remoteCurrencyUpdatedAt;
          AppCurrencies.activeCurrency = selectedCurrency;
          if (_userUid.isNotEmpty) {
            _saveUserPrefsToProfile(_userUid);
          }
          changed = true;
          currencyChanged = true;
        }
      }
      if (profileData['creditCardEnabled'] is bool) {
        final remoteCreditCardEnabled = profileData['creditCardEnabled'] as bool;
        final remoteCcUpdatedStr =
            profileData['creditCardEnabledUpdatedAt'] as String?;
        final remoteCcUpdatedAt = remoteCcUpdatedStr != null
            ? DateTime.tryParse(remoteCcUpdatedStr)
            : null;
        final shouldApplyCreditCard =
            (_creditCardEnabledUpdatedAt == null && remoteCcUpdatedAt == null) ||
            (remoteCcUpdatedAt != null &&
                (_creditCardEnabledUpdatedAt == null ||
                    remoteCcUpdatedAt.isAfter(_creditCardEnabledUpdatedAt!)));
        if (shouldApplyCreditCard &&
            remoteCreditCardEnabled != _creditCardEnabled) {
          _creditCardEnabled = remoteCreditCardEnabled;
          _creditCardEnabledUpdatedAt = remoteCcUpdatedAt;
          if (_userUid.isNotEmpty) {
            _saveUserPrefsToProfile(_userUid);
          }
          changed = true;
        }
      }
      if (profileData['transactionSoundsEnabled'] is bool) {
        final remoteSoundsEnabled =
            profileData['transactionSoundsEnabled'] as bool;
        final remoteSoundsUpdatedStr =
            profileData['transactionSoundsUpdatedAt'] as String?;
        final remoteSoundsUpdatedAt = remoteSoundsUpdatedStr != null
            ? DateTime.tryParse(remoteSoundsUpdatedStr)
            : null;
        final shouldApplySounds =
            (_transactionSoundsUpdatedAt == null &&
                    remoteSoundsUpdatedAt == null) ||
                (remoteSoundsUpdatedAt != null &&
                    (_transactionSoundsUpdatedAt == null ||
                        remoteSoundsUpdatedAt
                            .isAfter(_transactionSoundsUpdatedAt!)));
        if (shouldApplySounds &&
            remoteSoundsEnabled != _transactionSoundsEnabled) {
          _transactionSoundsEnabled = remoteSoundsEnabled;
          _transactionSoundsUpdatedAt = remoteSoundsUpdatedAt;
          if (_userUid.isNotEmpty) {
            _saveUserPrefsToProfile(_userUid);
          }
          changed = true;
        }
      }
      if (profileData['snowEffectEnabled'] is bool) {
        final remoteSnowEnabled = profileData['snowEffectEnabled'] as bool;
        final remoteSnowUpdatedStr =
            profileData['snowEffectUpdatedAt'] as String?;
        final remoteSnowUpdatedAt = remoteSnowUpdatedStr != null
            ? DateTime.tryParse(remoteSnowUpdatedStr)
            : null;
        final shouldApplySnow =
            (_snowEffectUpdatedAt == null && remoteSnowUpdatedAt == null) ||
                (remoteSnowUpdatedAt != null &&
                    (_snowEffectUpdatedAt == null ||
                        remoteSnowUpdatedAt.isAfter(_snowEffectUpdatedAt!)));
        if (shouldApplySnow && remoteSnowEnabled != _snowEffectEnabled) {
          _snowEffectEnabled = remoteSnowEnabled;
          _snowEffectUpdatedAt = remoteSnowUpdatedAt;
          if (_userUid.isNotEmpty) {
            _saveUserPrefsToProfile(_userUid);
          }
          changed = true;
        }
      }
      if (profileData['displayTheme'] != null && profileData['displayTheme'] != _displayTheme) {
        _displayTheme = profileData['displayTheme'];
        changed = true;
      }
      if (profileData['userName'] != null && (profileData['userName'] as String).isNotEmpty && profileData['userName'] != _userName) {
        _userName = profileData['userName'];
        changed = true;
      }
      if (profileData['viewedBudgetSummaryMonths'] is List) {
        bool addedRemote = false;
        for (final item in (profileData['viewedBudgetSummaryMonths'] as List)) {
          final key = item.toString().trim();
          if (key.isNotEmpty && _viewedBudgetSummaryMonths.add(key)) {
            addedRemote = true;
          }
        }
        if (addedRemote) {
          if (_userUid.isNotEmpty) {
            final existing = _userProfiles[_userUid] is Map
                ? Map<String, dynamic>.from(_userProfiles[_userUid])
                : <String, dynamic>{};
            existing['viewedBudgetSummaryMonths'] =
                (_viewedBudgetSummaryMonths.toList()..sort());
            _userProfiles[_userUid] = existing;
          }
          saveBudgetCyclesToStorage();
          saveToStorage();
          changed = true;
        }
      }
      if (profileData['hasCompletedAppTour'] == true && !_hasCompletedAppTour) {
        _hasCompletedAppTour = true;
        _appTourResumeStep = 0;
        if (_userUid.isNotEmpty) {
          final existing = _userProfiles[_userUid] is Map
              ? Map<String, dynamic>.from(_userProfiles[_userUid])
              : <String, dynamic>{};
          existing['hasCompletedAppTour'] = true;
          _userProfiles[_userUid] = existing;
        }
        saveAppTourToStorage();
        saveToStorage();
        changed = true;
      }
      if (profileData['openingBalance'] is num) {
        final remoteOpening = (profileData['openingBalance'] as num).toDouble();
        final remoteUpdatedAtStr = profileData['openingBalanceUpdatedAt'] as String?;
        final remoteUpdatedAt = remoteUpdatedAtStr != null
            ? DateTime.tryParse(remoteUpdatedAtStr)
            : null;
        final shouldApply = remoteOpening.isFinite &&
            remoteUpdatedAt != null &&
            (_openingBalanceUpdatedAt == null ||
                remoteUpdatedAt.isAfter(_openingBalanceUpdatedAt!));
        if (shouldApply && (remoteOpening - _openingBalance).abs() > 1e-6) {
          _openingBalance = remoteOpening;
          _openingBalanceUpdatedAt = remoteUpdatedAt;
          _recalculateBalance();
          changed = true;
          balanceChanged = true;
        }
      }
      if (balanceChanged || languageChanged || currencyChanged) {
        refreshRoast();
        if (balanceChanged) {
          saveTransactionsToStorage();
        }
        if (languageChanged || currencyChanged) {
          _scheduleSyncedNotificationRefresh();
          saveToStorage();
        }
      }
      if (changed) {
        notifyListeners();
      }
    };

    // Perform first-time migration then start listening
    if (awaitMigration) {
      await _performMigrationAndListen();
    } else {
      _performMigrationAndListen();
    }
  }

  Future<void> _performMigrationAndListen() async {
    try {
      await createLocalBackup();
      SyncService.instance.setActiveUid(_userUid);
      final isolatedLocalCategories = [
        ..._customCategories.where((c) => !c.isCustom),
        ..._customCategories
            .where((c) => c.isCustom && (c.userId == null || c.userId == _userUid))
            .map((c) => c.userId == null && _userUid.isNotEmpty ? c.copyWith(userId: _userUid) : c),
        ..._deletedCategoryTombstones.values
            .where((c) => c.userId == null || c.userId == _userUid)
            .map((c) => c.userId == null && _userUid.isNotEmpty ? c.copyWith(userId: _userUid) : c),
      ];
      final result = await SyncService.instance.performMigration(
        localTransactions: List.from(_transactions),
        localBudgets: List.from(_budgets),
        localSavingsGoals: List.from(_savingsGoals),
        localDebts: List.from(_debts),
        localCategories: isolatedLocalCategories,
        localProfile: {
          'userName': _userName,
          'userEmail': _userEmail,
          'selectedMascot': _selectedMascot,
          'userGender': _userGender,
          'selectedLanguage': _selectedLanguage,
          'currencyCode': _currencyCode,
          if (_currencyUpdatedAt != null)
            'currencyUpdatedAt': _currencyUpdatedAt!.toIso8601String(),
          'creditCardEnabled': _creditCardEnabled,
          if (_creditCardEnabledUpdatedAt != null)
            'creditCardEnabledUpdatedAt':
                _creditCardEnabledUpdatedAt!.toIso8601String(),
          'transactionSoundsEnabled': _transactionSoundsEnabled,
          if (_transactionSoundsUpdatedAt != null)
            'transactionSoundsUpdatedAt':
                _transactionSoundsUpdatedAt!.toIso8601String(),
          'snowEffectEnabled': _snowEffectEnabled,
          if (_snowEffectUpdatedAt != null)
            'snowEffectUpdatedAt': _snowEffectUpdatedAt!.toIso8601String(),
          'displayTheme': _displayTheme,
          'notificationTime': _notificationTime,
          'viewedBudgetSummaryMonths':
              (_viewedBudgetSummaryMonths.toList()..sort()),
          if (_openingBalanceUpdatedAt != null) ...{
            'openingBalance': _openingBalance,
            'openingBalanceUpdatedAt': _openingBalanceUpdatedAt!.toIso8601String(),
          },
          'updatedAt': DateTime.now().toIso8601String(),
        },
      );
      // Persist reconciled records to local storage immediately
      if (result.transactions.isNotEmpty) {
        await saveTransactionsToStorage();
      }
      if (result.budgets.isNotEmpty) {
        await saveBudgetsToStorage();
      }
      if (result.savingsGoals.isNotEmpty) {
        await saveSavingsGoalsToStorage();
      }
      if (result.debts.isNotEmpty) {
        await saveDebtsToStorage();
      }
      if (result.categories.isNotEmpty) {
        await saveCategoriesToStorage();
      }
      SyncService.instance.startListening();
    } catch (e) {
      debugPrint('Sync migration error: $e');
    }
  }

  /// Recalculate balance from opening balance and active transactions deterministically.
  void _recalculateBalance() {
    double bal = _openingBalance;
    for (final tx in _transactions) {
      bal += _txCashDelta(tx);
    }
    _balance = bal;
  }

  bool hasSavedMascotForUser(String uid) {
    if (uid.isEmpty) return false;
    return _userProfiles.containsKey(uid) &&
        _userProfiles[uid] is Map &&
        _userProfiles[uid]['selectedMascot'] != null;
  }

  String? getSavedMascotForUser(String uid) {
    if (hasSavedMascotForUser(uid)) {
      return _userProfiles[uid]['selectedMascot'] as String?;
    }
    return null;
  }

  void setSelectedMascot(String mascot, {String? uid}) {
    _selectedMascot = mascot;
    _userGender = mascot;
    final targetUid = uid ?? _userUid;
    if (targetUid.isNotEmpty) {
      final existing = _userProfiles[targetUid] is Map
          ? Map<String, dynamic>.from(_userProfiles[targetUid])
          : <String, dynamic>{};
      existing['selectedMascot'] = mascot;
      existing['userGender'] = mascot;
      _userProfiles[targetUid] = existing;
    }
    notifyListeners();
    saveToStorage();
  }

  Future<void> setUserProfile({
    required String name,
    required String email,
    String gender = 'default',
    String? uid,
    bool? isGuest,
    bool emailVerificationPending = false,
    bool? onboardingCompleted,
    bool awaitSyncMigration = false,
  }) async {
    final bool verificationPending =
        emailVerificationPending ||
        AuthService.instance.isCurrentUserVerificationPending;
    _requiresEmailVerification = verificationPending;
    if (onboardingCompleted != null) {
      _hasCompletedOnboarding = onboardingCompleted;
    }
    _userName = name;
    _userEmail = email;
    _userGender = gender;
    _selectedMascot = gender;
    final String previousUid = _userUid;
    final targetUid = uid ?? _userUid;
    final fbUser = AuthService.instance.currentUser;
    _isGuest = isGuest ??
        (fbUser != null && targetUid.isNotEmpty && fbUser.uid == targetUid
            ? fbUser.isAnonymous
            : false);
    final bool isSwitchingUser = targetUid.isNotEmpty && targetUid != previousUid;
    if (isSwitchingUser && previousUid.isNotEmpty) {
      _saveUserPrefsToProfile(previousUid);
    }
    _isAuthenticated = true;
    if (targetUid.isNotEmpty) {
      if (isSwitchingUser) {
        try {
          await NotificationService.instance.cancelAll();
        } catch (e) {
          debugPrint('Notification cancel error on user switch: $e');
        }
        _resetAiAndConsentState();
        _loadUserPrefsFromProfile(targetUid, preserveOnboardingLang: previousUid.isEmpty);
        _viewedBudgetSummaryMonths.clear();
        _hasCompletedAppTour = false;
        _appTourResumeStep = 0;
        _tourReplayRequested = false;
        _resetCategoriesToDefaults();
        if (!verificationPending) {
          await _promoteOfflineData(targetUid);
        }
      }
      _userUid = targetUid;
      final existing = _userProfiles[targetUid] is Map
          ? Map<String, dynamic>.from(_userProfiles[targetUid])
          : <String, dynamic>{};
      existing['userName'] = name;
      existing['userEmail'] = email;
      existing['isGuest'] = _isGuest;
      existing['selectedMascot'] = gender;
      existing['userGender'] = gender;
      if (_hasCompletedOnboarding) {
        existing['hasCompletedOnboarding'] = true;
      }
      _userProfiles[targetUid] = existing;
      _saveUserPrefsToProfile(targetUid);
    }
    await loadTransactionsFromStorage();
    await loadBudgetsFromStorage();
    await loadAppTourFromStorage();
    await loadSavingsGoalsFromStorage();
    await loadDebtsFromStorage();
    await loadCategoriesFromStorage();
    await loadChatSessionsFromDisk();
    await ensureMonthlyBudgetsInitialized();
    if (_hasCompletedOnboarding) {
      await saveAppTourToStorage();
    }
    refreshRoast();
    rescheduleNotifications();
    notifyListeners();
    await saveToStorage();
    if (!verificationPending) {
      await _initSync(awaitMigration: awaitSyncMigration);
    }
  }

  /// Finalizes upgrading an anonymous guest user on the same Firebase UID after
  /// linking Email/Password or Google credentials.
  Future<void> completeGuestUpgrade({
    required String name,
    required String email,
    required String uid,
    bool emailVerificationPending = false,
  }) async {
    _isGuest = false;
    await setUserProfile(
      name: name,
      email: email,
      uid: uid,
      isGuest: false,
      emailVerificationPending: emailVerificationPending,
      onboardingCompleted: true,
    );
    SyncService.instance.resetMigration();
    if (!emailVerificationPending) {
      await _initSync();
    }
  }

  /// Captures an immutable snapshot of the current guest's records before
  /// signing into another account.
  GuestDataSnapshot captureGuestDataSnapshot() {
    return GuestDataSnapshot(
      guestUid: _userUid,
      transactions: _transactions
          .where((t) => !t.isDeleted)
          .map((t) => t.copyWith())
          .toList(),
      budgets: _budgets
          .where((b) => !b.isDeleted)
          .map((b) => b.copyWith())
          .toList(),
      savingsGoals: _savingsGoals
          .where((g) => !g.isDeleted)
          .map((g) => g.copyWith())
          .toList(),
      debts: _debts
          .where((d) => !d.isDeleted)
          .map((d) => d.copyWith(repayments: List.from(d.repayments)))
          .toList(),
      customCategories: _customCategories
          .where((c) => c.isCustom && !c.isDeleted)
          .map((c) => c.copyWith())
          .toList(),
      openingBalance: _openingBalance,
      openingBalanceUpdatedAt: _openingBalanceUpdatedAt,
      creditCardEnabled: _creditCardEnabled,
    );
  }

  /// Safely merges [guest] data into the currently active authenticated user
  /// account without duplicating records or overwriting newer existing data.
  Future<GuestMergeSummary> mergeGuestDataIntoCurrentAccount(
    GuestDataSnapshot guest,
  ) async {
    if (!guest.hasData || _userUid.isEmpty || _userUid == guest.guestUid) {
      return const GuestMergeSummary();
    }

    int txAdded = 0;
    int budgetAdded = 0;
    int goalAdded = 0;
    int debtAdded = 0;
    int catAdded = 0;
    bool balanceAdopted = false;
    final bool canSyncCloud =
        !_userUid.startsWith('local_') && !requiresEmailVerification;
    final now = _nowProvider();

    // 1. Custom categories (deduped by ID and normalized name+type)
    for (final gCat in guest.customCategories) {
      final normName = gCat.name.trim().toLowerCase();
      final existsById = _customCategories.any((c) => c.id == gCat.id);
      final existsByNameType = _customCategories.any(
        (c) =>
            !c.isDeleted &&
            c.isExpense == gCat.isExpense &&
            c.name.trim().toLowerCase() == normName,
      );
      if (!existsById && !existsByNameType) {
        final ownedCat = gCat.copyWith(userId: _userUid, updatedAt: now);
        _customCategories.add(ownedCat);
        catAdded++;
        if (canSyncCloud) {
          await SyncService.instance.syncCategory(ownedCat);
        }
      }
    }

    // 2. Budgets (deduped by ID and (category, year, month))
    for (final gBudget in guest.budgets) {
      final existsById = _budgets.any((b) => b.id == gBudget.id);
      if (existsById) continue;
      final collisionIdx = _budgets.indexWhere(
        (b) =>
            !b.isDeleted &&
            b.year == gBudget.year &&
            b.month == gBudget.month &&
            Budget.normalizeCategory(b.category) ==
                Budget.normalizeCategory(gBudget.category),
      );
      if (collisionIdx >= 0) {
        final existingBudget = _budgets[collisionIdx];
        final sum = existingBudget.limitAmount + gBudget.limitAmount;
        final safeLimit = sum > AmountValidation.maxAmount
            ? AmountValidation.maxAmount
            : sum;
        final merged = existingBudget.copyWith(
          limitAmount: safeLimit,
          updatedAt: now,
        );
        _budgets[collisionIdx] = merged;
        if (canSyncCloud) {
          await SyncService.instance.syncBudget(merged);
        }
      } else {
        final addedBudget = gBudget.copyWith(updatedAt: now);
        _budgets.add(addedBudget);
        _initializedBudgetMonths.add(
          Budget.monthKey(addedBudget.year, addedBudget.month),
        );
        budgetAdded++;
        if (canSyncCloud) {
          await SyncService.instance.syncBudget(addedBudget);
        }
      }
    }
    _deduplicateBudgets();

    // 3. Debts & repayments (union repayments by ID)
    for (final gDebt in guest.debts) {
      final existingIdx = _debts.indexWhere((d) => d.id == gDebt.id);
      if (existingIdx >= 0) {
        final existingDebt = _debts[existingIdx];
        final repMap = <String, RepaymentRecord>{};
        for (final r in existingDebt.repayments) {
          repMap[r.id] = r;
        }
        for (final r in gDebt.repayments) {
          repMap.putIfAbsent(r.id, () => r);
        }
        final mergedReps = repMap.values.toList()
          ..sort((a, b) => b.date.compareTo(a.date));
        final mergedDebt = existingDebt.copyWith(
          repayments: mergedReps,
          updatedAt: now,
        );
        _debts[existingIdx] = mergedDebt;
        if (canSyncCloud) {
          await SyncService.instance.syncDebt(mergedDebt);
        }
      } else {
        final addedDebt = gDebt.copyWith(updatedAt: now);
        _debts.add(addedDebt);
        debtAdded++;
        final debtTx = _buildDebtTransaction(addedDebt);
        if (_transactions.indexWhere((t) => t.id == debtTx.id) == -1) {
          _transactions.add(debtTx);
        }
        for (final r in addedDebt.repayments) {
          final repTx = _buildRepaymentTransaction(
            debt: addedDebt,
            repayment: r,
          );
          if (_transactions.indexWhere((t) => t.id == repTx.id) == -1) {
            _transactions.add(repTx);
          }
        }
        if (canSyncCloud) {
          await SyncService.instance.syncDebt(addedDebt);
        }
      }
    }

    // 4. Transactions (skip debt synthetics handled above; dedup strictly by ID)
    for (final gTx in guest.transactions) {
      if (gTx.id.startsWith('tx_debt_') || gTx.id.startsWith('tx_rep_')) {
        continue;
      }
      if (_transactions.indexWhere((t) => t.id == gTx.id) != -1) {
        continue;
      }
      final addedTx = gTx.copyWith(updatedAt: now);
      _transactions.add(addedTx);
      txAdded++;
      if (canSyncCloud) {
        await SyncService.instance.syncTransaction(addedTx);
      }
    }
    _transactions.sort((a, b) => b.date.compareTo(a.date));

    // 5. Savings Goals (dedup strictly by ID)
    for (final gGoal in guest.savingsGoals) {
      if (_savingsGoals.indexWhere((g) => g.id == gGoal.id) != -1) {
        continue;
      }
      final addedGoal = gGoal.copyWith(updatedAt: now);
      _savingsGoals.add(addedGoal);
      goalAdded++;
      if (canSyncCloud) {
        await SyncService.instance.syncSavingsGoal(addedGoal);
      }
    }

    // 6. Opening balance (preserve existing target opening balance if already set)
    if (_openingBalance == 0.0 &&
        _openingBalanceUpdatedAt == null &&
        guest.openingBalance != 0.0) {
      _openingBalance = guest.openingBalance;
      _openingBalanceUpdatedAt = guest.openingBalanceUpdatedAt ?? now;
      balanceAdopted = true;
    }
    if (guest.creditCardEnabled && !_creditCardEnabled) {
      _creditCardEnabled = true;
      _creditCardEnabledUpdatedAt = now;
    }

    _recalculateBalance();
    await ensureMonthlyBudgetsInitialized();
    await saveTransactionsToStorage();
    await saveBudgetsToStorage();
    await saveBudgetCyclesToStorage();
    await saveSavingsGoalsToStorage();
    await saveDebtsToStorage();
    await saveCategoriesToStorage();
    await saveToStorage();
    refreshRoast();
    rescheduleNotifications();
    notifyListeners();

    return GuestMergeSummary(
      transactionsMerged: txAdded,
      budgetsMerged: budgetAdded,
      goalsMerged: goalAdded,
      debtsMerged: debtAdded,
      categoriesMerged: catAdded,
      openingBalanceAdopted: balanceAdopted,
    );
  }

  Future<void> updateUserName(String newName) async {
    _userName = newName;
    if (_userUid.isNotEmpty) {
      final existing = _userProfiles[_userUid] is Map
          ? Map<String, dynamic>.from(_userProfiles[_userUid])
          : <String, dynamic>{};
      existing['userName'] = newName;
      _userProfiles[_userUid] = existing;
    }
    try {
      await AuthService.instance.currentUser?.updateDisplayName(newName);
    } catch (e) {
      debugPrint('Firebase display name update error: $e');
    }
    notifyListeners();
    await saveToStorage();
  }

  void setAuthenticated(bool value) {
    _isAuthenticated = value;
    notifyListeners();
    saveToStorage();
  }

  Future<void> logout() async {
    final outgoingUid = _userUid;
    if (outgoingUid.isNotEmpty) {
      _saveUserPrefsToProfile(outgoingUid);
    }
    SyncService.instance.stopListening();
    try {
      await NotificationService.instance.cancelAll();
    } catch (e) {
      debugPrint('Notification cancel error on logout: $e');
    }
    try {
      await AuthService.instance.signOut();
    } catch (e) {
      debugPrint('Sign out error: $e');
    }
    _isAuthenticated = false;
    _isGuest = false;
    _requiresEmailVerification = false;
    _userUid = '';
    _userName = 'User';
    _userEmail = '';
    _transactions.clear();
    _openingBalance = 0.0;
    _openingBalanceUpdatedAt = null;
    _balance = 0.0;
    _budgets.clear();
    _initializedBudgetMonths.clear();
    _viewedBudgetSummaryMonths.clear();
    _hasCompletedAppTour = false;
    _appTourResumeStep = 0;
    _tourReplayRequested = false;
    _savingsGoals.clear();
    _debts.clear();
    _resetAiAndConsentState();
    _resetUserNotificationAndRoastState();
    _resetCategoriesToDefaults();
    refreshRoast();
    notifyListeners();
    await saveToStorage();
  }

  /// Permanently deletes the authenticated user's account and associated data:
  /// 1. Reauthentication / recent-login check runs FIRST before modifying cloud or local data.
  /// 2. Remote Firestore subcollections and root document are deleted while authenticated.
  /// 3. Firebase Authentication user account is deleted.
  /// 4. Real-time listeners & scheduled notifications are cancelled.
  /// 5. Local data files, backup files, chat history, and in-memory state are wiped.
  /// Note: On any failure before completion, local data is preserved so the user can retry safely.
  Future<void> deleteAccount({String? passwordForReauth}) async {
    final uid = _userUid;

    if (uid.isNotEmpty && !uid.startsWith('local_')) {
      if (testReauthHandler != null) {
        await testReauthHandler!(uid, passwordForReauth);
      } else {
        await AuthService.instance.reauthenticateForDeletion(
          passwordForReauth: passwordForReauth,
        );
      }

      if (testRemoteDataDeleteHandler != null) {
        await testRemoteDataDeleteHandler!(uid);
      } else {
        await SyncService.instance.deleteAllUserData(uid);
      }

      if (testAuthDeleteHandler != null) {
        await testAuthDeleteHandler!(uid, passwordForReauth);
      } else {
        await AuthService.instance.deleteAccount(
          passwordForReauth: passwordForReauth,
        );
      }
    }

    // Stop real-time synchronization and scheduled notifications
    SyncService.instance.stopListening();
    try {
      await NotificationService.instance.cancelAll();
    } catch (e) {
      debugPrint('Notification cancel error on delete: $e');
    }

    // Remove user profile metadata BEFORE local cleanup so profile backup rule is exact
    if (uid.isNotEmpty) {
      _userProfiles.remove(uid);
      _legacyUserUids.remove(uid);
    }

    // Delete local partitioned files, chat history, and backups for this user
    await _deleteLocalUserFiles(uid);

    // Reset in-memory state completely
    _isAuthenticated = false;
    _isGuest = false;
    _requiresEmailVerification = false;
    _userUid = '';
    _userName = 'User';
    _userEmail = '';
    _transactions.clear();
    _openingBalance = 0.0;
    _openingBalanceUpdatedAt = null;
    _balance = 0.0;
    _budgets.clear();
    _initializedBudgetMonths.clear();
    _viewedBudgetSummaryMonths.clear();
    _hasCompletedAppTour = false;
    _appTourResumeStep = 0;
    _hasCompletedOnboarding = false;
    _tourReplayRequested = false;
    _savingsGoals.clear();
    _debts.clear();
    _chatMessages.clear();
    _chatHistorySessions.clear();
    _userConsentedToDataAnalysis = false;
    _resetUserNotificationAndRoastState();
    _resetCategoriesToDefaults();
    refreshRoast();

    // Save clean state to disk
    await saveToStorage();
    notifyListeners();
  }

  /// Delete all local storage files, chat history, and .bak backups associated with a user UID.
  Future<void> _deleteLocalUserFiles(String uid) async {
    if (uid.isEmpty) return;
    try {
      await AiChatService.instance.deleteChatHistoryFiles(uid: uid);

      final dir = await _getAppStorageDirectory();
      if (dir == null || !await dir.exists()) return;

      final fileNames = [
        'spentee_transactions_$uid.json',
        'spentee_transactions_$uid.json.bak',
        'spentee_budgets_$uid.json',
        'spentee_budgets_$uid.json.bak',
        'spentee_budget_cycles_$uid.json',
        'spentee_budget_cycles_$uid.json.bak',
        'spentee_app_tour_$uid.json',
        'spentee_app_tour_$uid.json.bak',
        'spentee_savings_goals_$uid.json',
        'spentee_savings_goals_$uid.json.bak',
        'spentee_debts_$uid.json',
        'spentee_debts_$uid.json.bak',
        'spentee_categories_$uid.json',
        'spentee_categories_$uid.json.bak',
      ];

      for (final name in fileNames) {
        final f = File('${dir.path}/$name');
        if (await f.exists()) {
          try {
            await f.delete();
          } catch (e) {
            debugPrint('Error deleting local file $name: $e');
          }
        }
      }
    } catch (e) {
      debugPrint('Error cleaning local files for $uid: $e');
    }
  }

  Future<File?> _getStorageFile() async {
    try {
      if (_storageDirOverrideForTesting != null) {
        if (!await _storageDirOverrideForTesting!.exists()) {
          await _storageDirOverrideForTesting!.create(recursive: true);
        }
        return File('${_storageDirOverrideForTesting!.path}/user_profile.json');
      }
      // Primary Android path
      final androidFiles = Directory('/data/user/0/com.spentee.spentee/files');
      if (await androidFiles.exists()) {
        return File('${androidFiles.path}/user_profile.json');
      }
      final androidAppFlutter =
          Directory('/data/user/0/com.spentee.spentee/app_flutter');
      if (await androidAppFlutter.exists()) {
        return File('${androidAppFlutter.path}/user_profile.json');
      }
      // Fallback for desktop / unit tests / local run
      final localDir = Directory('.spentee_storage');
      if (!await localDir.exists()) {
        await localDir.create(recursive: true);
      }
      return File('${localDir.path}/user_profile.json');
    } catch (e) {
      debugPrint('Storage directory lookup error: $e');
      return null;
    }
  }

  Future<void> saveToStorage() async {
    try {
      if (_userUid.isNotEmpty) {
        _saveUserPrefsToProfile(_userUid);
      }
      final file = await _getStorageFile();
      if (file == null) return;
      final data = {
        'userName': _userName,
        'userEmail': _userEmail,
        'userGender': _userGender,
        'selectedMascot': _selectedMascot,
        'selectedLanguage': _selectedLanguage,
        'currencyCode': _currencyCode,
        if (_currencyUpdatedAt != null)
          'currencyUpdatedAt': _currencyUpdatedAt!.toIso8601String(),
        'creditCardEnabled': _creditCardEnabled,
        if (_creditCardEnabledUpdatedAt != null)
          'creditCardEnabledUpdatedAt':
              _creditCardEnabledUpdatedAt!.toIso8601String(),
        'transactionSoundsEnabled': _transactionSoundsEnabled,
        if (_transactionSoundsUpdatedAt != null)
          'transactionSoundsUpdatedAt':
              _transactionSoundsUpdatedAt!.toIso8601String(),
        'snowEffectEnabled': _snowEffectEnabled,
        if (_snowEffectUpdatedAt != null)
          'snowEffectUpdatedAt': _snowEffectUpdatedAt!.toIso8601String(),
        'displayTheme': _displayTheme,
        'notifications': _notifications,
        'notificationTime': _notificationTime,
        'isAuthenticated': _isAuthenticated,
        'isGuest': _isGuest,
        'userUid': _userUid,
        'userProfiles': _userProfiles,
        'recentRoastIds': _recentRoastIds,
        'notificationHistory':
            _notificationHistory.map((e) => e.toJson()).toList(),
        'roastIntensity': _roastIntensity.name,
        'userConsentedToDataAnalysis': _userConsentedToDataAnalysis,
        'hasCompletedOnboarding': _hasCompletedOnboarding,
      };
      await file.writeAsString(jsonEncode(data));

      if (_userUid.isNotEmpty && !_userUid.startsWith('local_')) {
        SyncService.instance.syncProfile({
          'userName': _userName,
          'userEmail': _userEmail,
          'userGender': _userGender,
          'selectedMascot': _selectedMascot,
          'selectedLanguage': _selectedLanguage,
          'currencyCode': _currencyCode,
          if (_currencyUpdatedAt != null)
            'currencyUpdatedAt': _currencyUpdatedAt!.toIso8601String(),
          'creditCardEnabled': _creditCardEnabled,
          if (_creditCardEnabledUpdatedAt != null)
            'creditCardEnabledUpdatedAt':
                _creditCardEnabledUpdatedAt!.toIso8601String(),
          'transactionSoundsEnabled': _transactionSoundsEnabled,
          if (_transactionSoundsUpdatedAt != null)
            'transactionSoundsUpdatedAt':
                _transactionSoundsUpdatedAt!.toIso8601String(),
          'snowEffectEnabled': _snowEffectEnabled,
          if (_snowEffectUpdatedAt != null)
            'snowEffectUpdatedAt': _snowEffectUpdatedAt!.toIso8601String(),
          'displayTheme': _displayTheme,
          'notificationTime': _notificationTime,
          'viewedBudgetSummaryMonths':
              (_viewedBudgetSummaryMonths.toList()..sort()),
          'hasCompletedAppTour': _hasCompletedAppTour,
          if (_openingBalanceUpdatedAt != null) ...{
            'openingBalance': _openingBalance,
            'openingBalanceUpdatedAt': _openingBalanceUpdatedAt!.toIso8601String(),
          },
          'updatedAt': DateTime.now().toIso8601String(),
        });
      }
    } catch (e) {
      debugPrint('Error saving user profile to storage: $e');
    }
  }

  Future<void> initFromStorage() async {
    try {
      final file = await _getStorageFile();
      Map<String, dynamic> data = {};
      if (file != null && await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          data = jsonDecode(content);
          if (data.containsKey('userProfiles') && data['userProfiles'] is Map) {
            _userProfiles.addAll(Map<String, dynamic>.from(data['userProfiles']));
            for (final k in _userProfiles.keys) {
              if (k.isNotEmpty && !k.startsWith('local_')) {
                _legacyUserUids.add(k);
              }
            }
          }
          if (data.containsKey('userName') && data['userName'] != null) {
            _userName = data['userName'];
          }
          if (data.containsKey('userEmail') && data['userEmail'] != null) {
            _userEmail = data['userEmail'];
          }
          if (data.containsKey('userGender') && data['userGender'] != null) {
            _userGender = data['userGender'];
          }
          if (data.containsKey('selectedMascot') && data['selectedMascot'] != null) {
            _selectedMascot = data['selectedMascot'];
          }
          if (data.containsKey('selectedLanguage') &&
              data['selectedLanguage'] != null) {
            _selectedLanguage = data['selectedLanguage'];
          }
          if (data.containsKey('currencyCode') &&
              data['currencyCode'] != null) {
            _currencyCode = AppCurrencies.normalizeCode(
              data['currencyCode'].toString(),
            );
            final currencyUpdatedStr = data['currencyUpdatedAt'] as String?;
            _currencyUpdatedAt = currencyUpdatedStr != null
                ? DateTime.tryParse(currencyUpdatedStr)
                : null;
            AppCurrencies.activeCurrency = selectedCurrency;
          }
          if (data.containsKey('creditCardEnabled') &&
              data['creditCardEnabled'] is bool) {
            _creditCardEnabled = data['creditCardEnabled'] as bool;
            final ccUpdatedStr = data['creditCardEnabledUpdatedAt'] as String?;
            _creditCardEnabledUpdatedAt =
                ccUpdatedStr != null ? DateTime.tryParse(ccUpdatedStr) : null;
          }
          if (data.containsKey('transactionSoundsEnabled') &&
              data['transactionSoundsEnabled'] is bool) {
            _transactionSoundsEnabled =
                data['transactionSoundsEnabled'] as bool;
            final soundsUpdatedStr =
                data['transactionSoundsUpdatedAt'] as String?;
            _transactionSoundsUpdatedAt = soundsUpdatedStr != null
                ? DateTime.tryParse(soundsUpdatedStr)
                : null;
          }
          if (data.containsKey('snowEffectEnabled') &&
              data['snowEffectEnabled'] is bool) {
            _snowEffectEnabled = data['snowEffectEnabled'] as bool;
            final snowUpdatedStr = data['snowEffectUpdatedAt'] as String?;
            _snowEffectUpdatedAt =
                snowUpdatedStr != null ? DateTime.tryParse(snowUpdatedStr) : null;
          }
          if (data.containsKey('displayTheme') &&
              data['displayTheme'] != null) {
            _displayTheme = data['displayTheme'];
          }
          if (data.containsKey('notificationTime') &&
              data['notificationTime'] != null) {
            final savedTime = data['notificationTime'].toString().trim();
            if (savedTime.isNotEmpty) {
              _notificationTime = savedTime;
            }
          }
          if (data.containsKey('notifications') &&
              data['notifications'] is Map) {
            final notifMap = data['notifications'] as Map;
            notifMap.forEach((k, v) {
              if (v is bool) _notifications[k.toString()] = v;
            });
          }
          if (data.containsKey('recentRoastIds') &&
              data['recentRoastIds'] is List) {
            _recentRoastIds.clear();
            _recentRoastIds.addAll(
              (data['recentRoastIds'] as List)
                  .map((e) => e.toString())
                  .where((e) => e.isNotEmpty),
            );
          }
          if (data['notificationHistory'] is List) {
            _notificationHistory.clear();
            for (final item in (data['notificationHistory'] as List)) {
              if (item is Map) {
                try {
                  _notificationHistory.add(
                    NotificationHistoryEntry.fromJson(
                      Map<String, dynamic>.from(item),
                    ),
                  );
                } catch (_) {}
              }
            }
          }
          if (data.containsKey('roastIntensity') &&
              data['roastIntensity'] != null) {
            _roastIntensity = RoastIntensity.values.firstWhere(
              (e) => e.name == data['roastIntensity'],
              orElse: () => RoastIntensity.savage,
            );
          }
          if (data['userConsentedToDataAnalysis'] is bool) {
            _userConsentedToDataAnalysis =
                data['userConsentedToDataAnalysis'] as bool;
          }
          if (data['hasCompletedOnboarding'] is bool) {
            _hasCompletedOnboarding = data['hasCompletedOnboarding'] as bool;
          }
        }
      }

      // Restore session from Firebase Authentication or local session
      final currentUser = (() {
        try {
          return AuthService.instance.currentUser;
        } catch (e) {
          debugPrint('AuthService currentUser unavailable during storage init: $e');
          return null;
        }
      })();
      if (currentUser != null) {
        _isAuthenticated = true;
        _isGuest = currentUser.isAnonymous;
        _userUid = currentUser.uid;
        _userEmail = currentUser.email ?? _userEmail;
        if (currentUser.displayName != null && currentUser.displayName!.isNotEmpty) {
          _userName = currentUser.displayName!;
        } else if (currentUser.isAnonymous &&
            (_userName.isEmpty || _userName == 'Alex')) {
          _userName = 'Guest';
        }
        if (_userProfiles.containsKey(currentUser.uid) &&
            _userProfiles[currentUser.uid]['selectedMascot'] != null) {
          _selectedMascot = _userProfiles[currentUser.uid]['selectedMascot'];
          _userGender = _selectedMascot;
        }
        if (_userProfiles.containsKey(currentUser.uid) &&
            _userProfiles[currentUser.uid]['userConsentedToDataAnalysis'] is bool) {
          _userConsentedToDataAnalysis =
              _userProfiles[currentUser.uid]['userConsentedToDataAnalysis'] as bool;
        }
      } else if (data['isAuthenticated'] == true &&
          data['userUid'] is String &&
          (data['userUid'] as String).isNotEmpty) {
        _isAuthenticated = true;
        _userUid = data['userUid'] as String;
        _isGuest = (data['isGuest'] == true) ||
            (_userProfiles[_userUid] is Map &&
                _userProfiles[_userUid]['isGuest'] == true);
        if (_userProfiles.containsKey(_userUid) &&
            _userProfiles[_userUid]['selectedMascot'] != null) {
          _selectedMascot = _userProfiles[_userUid]['selectedMascot'];
          _userGender = _selectedMascot;
        }
        if (_userProfiles.containsKey(_userUid) &&
            _userProfiles[_userUid]['userConsentedToDataAnalysis'] is bool) {
          _userConsentedToDataAnalysis =
              _userProfiles[_userUid]['userConsentedToDataAnalysis'] as bool;
        }
      } else {
        _isAuthenticated = false;
        _userUid = '';
      }

      if (_isAuthenticated &&
          _userUid.isNotEmpty &&
          _userProfiles[_userUid] is Map &&
          ((_userProfiles[_userUid] as Map).containsKey('notifications') ||
              (_userProfiles[_userUid] as Map).containsKey('notificationTime') ||
              (_userProfiles[_userUid] as Map).containsKey('selectedLanguage') ||
              (_userProfiles[_userUid] as Map).containsKey('currencyCode') ||
              (_userProfiles[_userUid] as Map).containsKey('creditCardEnabled') ||
              (_userProfiles[_userUid] as Map)
                  .containsKey('transactionSoundsEnabled') ||
              (_userProfiles[_userUid] as Map)
                  .containsKey('snowEffectEnabled') ||
              (_userProfiles[_userUid] as Map).containsKey('roastIntensity') ||
              (_userProfiles[_userUid] as Map).containsKey('recentRoastIds') ||
              (_userProfiles[_userUid] as Map)
                  .containsKey('notificationHistory') ||
              (_userProfiles[_userUid] as Map)
                  .containsKey('userConsentedToDataAnalysis'))) {
        _loadUserPrefsFromProfile(_userUid);
      }
      if (_isAuthenticated && _userUid.isNotEmpty && !_userUid.startsWith('local_')) {
        await _promoteOfflineData(_userUid);
      }
      await loadChatSessionsFromDisk();
      await loadTransactionsFromStorage();
      await loadBudgetsFromStorage();
      await loadAppTourFromStorage();
      await loadSavingsGoalsFromStorage();
      await loadDebtsFromStorage();
      await loadCategoriesFromStorage();
      await ensureMonthlyBudgetsInitialized();
      final now = _nowProvider();
      _lastObservedYear = now.year;
      _lastObservedMonth = now.month;
      _lastObservedDay = now.day;
      refreshRoast();
      rescheduleNotifications();
      notifyListeners();

      if (_isAuthenticated && _userUid.isNotEmpty && !_userUid.startsWith('local_')) {
        try {
          _initSync();
        } catch (e) {
          debugPrint('Sync init skipped during storage init: $e');
        }
      }
    } catch (e) {
      debugPrint('Error loading user profile from storage: $e');
    }
  }

  // Language selection
  String _selectedLanguage = 'English';
  String get selectedLanguage => _selectedLanguage;

  void setLanguage(String lang) {
    final normalized = RoastLibrary.normalizeLanguage(lang);
    if (_selectedLanguage != normalized) {
      _roastCycleIndex = 0;
    }
    _selectedLanguage = normalized;
    if (_userUid.isNotEmpty) {
      _saveUserPrefsToProfile(_userUid);
    }
    refreshRoast();
    rescheduleNotifications();
    notifyListeners();
    saveToStorage();
  }

  void setSelectedLanguage(String lang) => setLanguage(lang);

  // Display currency selection ('INR' default)
  String _currencyCode = AppCurrencies.defaultCode;
  DateTime? _currencyUpdatedAt;

  AppCurrency get selectedCurrency => AppCurrencies.byCode(_currencyCode);
  String get currencyCode => selectedCurrency.code;
  String get currencySymbol => selectedCurrency.symbol;

  void setCurrency(String code) {
    final normalized = AppCurrencies.normalizeCode(code);
    if (_currencyCode == normalized && AppCurrencies.activeCurrency.code == normalized) {
      return;
    }
    _currencyCode = normalized;
    _currencyUpdatedAt = _nowProvider();
    AppCurrencies.activeCurrency = selectedCurrency;
    if (_userUid.isNotEmpty) {
      _saveUserPrefsToProfile(_userUid);
    }
    refreshRoast();
    rescheduleNotifications();
    notifyListeners();
    saveToStorage();
  }

  // Opt-in Credit Card tracking (off by default)
  bool _creditCardEnabled = false;
  DateTime? _creditCardEnabledUpdatedAt;
  bool get creditCardEnabled => _creditCardEnabled;

  Future<void> setCreditCardEnabled(bool enabled) async {
    if (_creditCardEnabled == enabled) return;
    _creditCardEnabled = enabled;
    _creditCardEnabledUpdatedAt = _nowProvider();
    if (_userUid.isNotEmpty) {
      _saveUserPrefsToProfile(_userUid);
    }
    notifyListeners();
    await saveToStorage();
  }

  // Optional transaction sound effects (on by default; respects device silent mode/volume)
  bool _transactionSoundsEnabled = true;
  DateTime? _transactionSoundsUpdatedAt;
  bool get transactionSoundsEnabled => _transactionSoundsEnabled;

  Future<void> setTransactionSoundsEnabled(bool enabled) async {
    if (_transactionSoundsEnabled == enabled) return;
    _transactionSoundsEnabled = enabled;
    _transactionSoundsUpdatedAt = _nowProvider();
    if (_userUid.isNotEmpty) {
      _saveUserPrefsToProfile(_userUid);
    }
    notifyListeners();
    await saveToStorage();
  }

  // Optional subtle seasonal snow overlay across screens (on by default; respects reduced motion)
  bool _snowEffectEnabled = true;
  DateTime? _snowEffectUpdatedAt;
  bool get snowEffectEnabled => _snowEffectEnabled;

  Future<void> setSnowEffectEnabled(bool enabled) async {
    if (_snowEffectEnabled == enabled) return;
    _snowEffectEnabled = enabled;
    _snowEffectUpdatedAt = _nowProvider();
    if (_userUid.isNotEmpty) {
      _saveUserPrefsToProfile(_userUid);
    }
    notifyListeners();
    await saveToStorage();
  }

  // Display Theme ('Dark', 'Light', 'System')
  String _displayTheme = 'Dark';
  String get displayTheme => _displayTheme;

  ThemeMode get themeMode {
    switch (_displayTheme.toLowerCase()) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      default:
        return ThemeMode.dark;
    }
  }

  void setDisplayTheme(String theme) {
    _displayTheme = theme;
    notifyListeners();
    saveToStorage();
  }

  // Notification Preferences
  String _notificationTime = '22:00';
  String get notificationTime => _notificationTime;

  void setNotificationTime(String time) {
    _notificationTime = time;
    if (_userUid.isNotEmpty) {
      _saveUserPrefsToProfile(_userUid);
    }
    notifyListeners();
    saveToStorage();
    rescheduleNotifications();
  }

  final Map<String, bool> _notifications = {
    'daily': true,
    'weekly': true,
    'budget': true,
    'roasts': true,
    'puzzles': false,
  };
  Map<String, bool> get notifications => Map.unmodifiable(_notifications);

  final List<NotificationHistoryEntry> _notificationHistory = [];
  List<NotificationHistoryEntry> get notificationHistory =>
      List.unmodifiable(_notificationHistory);

  void updateNotificationHistoryFromScheduler(
    String targetUid,
    List<NotificationHistoryEntry> updated,
  ) {
    if (targetUid != _userUid || !_canScheduleUserNotifications) return;
    _notificationHistory
      ..clear()
      ..addAll(updated);
    if (_userUid.isNotEmpty) {
      _saveUserPrefsToProfile(_userUid);
    }
    saveToStorage();
  }

  void _resetUserNotificationAndRoastState({
    bool preserveLanguage = false,
    bool preserveCurrency = false,
  }) {
    _notifications['daily'] = true;
    _notifications['weekly'] = true;
    _notifications['budget'] = true;
    _notifications['roasts'] = true;
    _notifications['puzzles'] = false;
    _notificationTime = '22:00';
    if (!preserveLanguage) {
      _selectedLanguage = 'English';
    }
    if (!preserveCurrency) {
      _currencyCode = AppCurrencies.defaultCode;
      _currencyUpdatedAt = null;
      AppCurrencies.activeCurrency = selectedCurrency;
    }
    _creditCardEnabled = false;
    _creditCardEnabledUpdatedAt = null;
    _transactionSoundsEnabled = true;
    _transactionSoundsUpdatedAt = null;
    _snowEffectEnabled = true;
    _snowEffectUpdatedAt = null;
    _roastIntensity = RoastIntensity.savage;
    _recentRoastIds.clear();
    _notificationHistory.clear();
    _cachedRoast = null;
    _roastCycleIndex = 0;
  }

  void _saveUserPrefsToProfile([String? uidOverride]) {
    final targetUid = uidOverride ?? _userUid;
    if (targetUid.isEmpty) return;
    final existing = _userProfiles[targetUid] is Map
        ? Map<String, dynamic>.from(_userProfiles[targetUid])
        : <String, dynamic>{};
    existing['notifications'] = Map<String, bool>.from(_notifications);
    existing['notificationTime'] = _notificationTime;
    existing['selectedLanguage'] = _selectedLanguage;
    existing['currencyCode'] = _currencyCode;
    if (_currencyUpdatedAt != null) {
      existing['currencyUpdatedAt'] = _currencyUpdatedAt!.toIso8601String();
    } else {
      existing.remove('currencyUpdatedAt');
    }
    existing['creditCardEnabled'] = _creditCardEnabled;
    if (_creditCardEnabledUpdatedAt != null) {
      existing['creditCardEnabledUpdatedAt'] =
          _creditCardEnabledUpdatedAt!.toIso8601String();
    } else {
      existing.remove('creditCardEnabledUpdatedAt');
    }
    existing['transactionSoundsEnabled'] = _transactionSoundsEnabled;
    if (_transactionSoundsUpdatedAt != null) {
      existing['transactionSoundsUpdatedAt'] =
          _transactionSoundsUpdatedAt!.toIso8601String();
    } else {
      existing.remove('transactionSoundsUpdatedAt');
    }
    existing['snowEffectEnabled'] = _snowEffectEnabled;
    if (_snowEffectUpdatedAt != null) {
      existing['snowEffectUpdatedAt'] =
          _snowEffectUpdatedAt!.toIso8601String();
    } else {
      existing.remove('snowEffectUpdatedAt');
    }
    existing['roastIntensity'] = _roastIntensity.name;
    existing['recentRoastIds'] = List<String>.from(_recentRoastIds);
    existing['notificationHistory'] =
        _notificationHistory.map((e) => e.toJson()).toList();
    existing['userConsentedToDataAnalysis'] = _userConsentedToDataAnalysis;
    _userProfiles[targetUid] = existing;
  }

  void _loadUserPrefsFromProfile(String uid, {bool preserveOnboardingLang = false}) {
    final profile =
        (uid.isNotEmpty && _userProfiles[uid] is Map) ? _userProfiles[uid] as Map : null;
    final hasSavedLang = profile != null &&
        profile['selectedLanguage'] != null &&
        profile['selectedLanguage'].toString().trim().isNotEmpty;
    final hasSavedCurrency = profile != null &&
        profile['currencyCode'] != null &&
        profile['currencyCode'].toString().trim().isNotEmpty;
    _resetUserNotificationAndRoastState(
      preserveLanguage: preserveOnboardingLang && !hasSavedLang,
      preserveCurrency: preserveOnboardingLang && !hasSavedCurrency,
    );
    _userConsentedToDataAnalysis =
        profile != null && profile['userConsentedToDataAnalysis'] is bool
            ? profile['userConsentedToDataAnalysis'] as bool
            : false;
    if (profile == null) return;
    if (profile['notificationTime'] != null) {
      final savedTime = profile['notificationTime'].toString().trim();
      if (savedTime.isNotEmpty) {
        _notificationTime = savedTime;
      }
    }
    if (hasSavedLang) {
      _selectedLanguage =
          RoastLibrary.normalizeLanguage(profile['selectedLanguage'].toString());
    }
    if (hasSavedCurrency) {
      _currencyCode =
          AppCurrencies.normalizeCode(profile['currencyCode'].toString());
      final savedCurrUpdated = profile['currencyUpdatedAt'] as String?;
      _currencyUpdatedAt =
          savedCurrUpdated != null ? DateTime.tryParse(savedCurrUpdated) : null;
      AppCurrencies.activeCurrency = selectedCurrency;
    }
    if (profile['creditCardEnabled'] is bool) {
      _creditCardEnabled = profile['creditCardEnabled'] as bool;
      final savedCcUpdated = profile['creditCardEnabledUpdatedAt'] as String?;
      _creditCardEnabledUpdatedAt =
          savedCcUpdated != null ? DateTime.tryParse(savedCcUpdated) : null;
    }
    if (profile['transactionSoundsEnabled'] is bool) {
      _transactionSoundsEnabled = profile['transactionSoundsEnabled'] as bool;
      final savedSoundsUpdated =
          profile['transactionSoundsUpdatedAt'] as String?;
      _transactionSoundsUpdatedAt = savedSoundsUpdated != null
          ? DateTime.tryParse(savedSoundsUpdated)
          : null;
    }
    if (profile['snowEffectEnabled'] is bool) {
      _snowEffectEnabled = profile['snowEffectEnabled'] as bool;
      final savedSnowUpdated = profile['snowEffectUpdatedAt'] as String?;
      _snowEffectUpdatedAt =
          savedSnowUpdated != null ? DateTime.tryParse(savedSnowUpdated) : null;
    }
    if (profile['notifications'] is Map) {
      (profile['notifications'] as Map).forEach((k, v) {
        if (v is bool) _notifications[k.toString()] = v;
      });
    }
    if (profile['roastIntensity'] != null) {
      _roastIntensity = RoastIntensity.values.firstWhere(
        (e) => e.name == profile['roastIntensity'],
        orElse: () => RoastIntensity.savage,
      );
    }
    if (profile['recentRoastIds'] is List) {
      _recentRoastIds.addAll(
        (profile['recentRoastIds'] as List)
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty),
      );
    }
    if (profile['notificationHistory'] is List) {
      for (final item in (profile['notificationHistory'] as List)) {
        if (item is Map) {
          try {
            _notificationHistory.add(
              NotificationHistoryEntry.fromJson(
                Map<String, dynamic>.from(item),
              ),
            );
          } catch (_) {}
        }
      }
    }
  }

  bool get _canScheduleUserNotifications =>
      _isAuthenticated && _userUid.isNotEmpty && !requiresEmailVerification;

  void toggleNotification(String key) {
    if (_notifications.containsKey(key)) {
      _notifications[key] = !_notifications[key]!;
      if (_userUid.isNotEmpty) {
        _saveUserPrefsToProfile(_userUid);
      }
      notifyListeners();
      saveToStorage();
      _applyNotificationSchedule(key, _notifications[key]!);
    }
  }

  void setNotification(String key, bool value) {
    _notifications[key] = value;
    if (_userUid.isNotEmpty) {
      _saveUserPrefsToProfile(_userUid);
    }
    notifyListeners();
    saveToStorage();
    _applyNotificationSchedule(key, value);
  }

  @visibleForTesting
  void restoreSettingsFromMap(Map<String, dynamic> data) {
    if (data.containsKey('notificationTime') &&
        data['notificationTime'] != null) {
      final savedTime = data['notificationTime'].toString().trim();
      if (savedTime.isNotEmpty) {
        _notificationTime = savedTime;
      }
    }
    if (data.containsKey('notifications') && data['notifications'] is Map) {
      final notifMap = data['notifications'] as Map;
      notifMap.forEach((k, v) {
        if (v is bool) _notifications[k.toString()] = v;
      });
    }
    if (_userUid.isNotEmpty) {
      _saveUserPrefsToProfile(_userUid);
    }
  }

  /// Schedule or cancel a single notification type based on [value].
  void _applyNotificationSchedule(String key, bool value) {
    final svc = NotificationService.instance;
    if (!_canScheduleUserNotifications) {
      if (svc.shouldRunReschedule) {
        svc.cancelAll();
      }
      return;
    }
    final scheduledUid = _userUid;
    switch (key) {
      case 'daily':
        if (value) {
          svc.scheduleDailyReminder(
            _notificationTime,
            _nowProvider(),
            scheduledUid,
          );
        } else {
          svc.cancel(NotifId.daily);
        }
        break;
      case 'weekly':
        if (value) {
          svc.scheduleWeeklyReminder(
            transactions: _transactions,
            language: _selectedLanguage,
            currencySymbol: currencySymbol,
            nowOverride: _nowProvider(),
            accountUid: scheduledUid,
          );
        } else {
          svc.cancel(NotifId.weekly);
        }
        break;
      case 'roasts':
        if (value) {
          svc.scheduleRoastReminders(
            transactions: _transactions,
            budgets: _budgets,
            savingsGoals: _savingsGoals,
            language: _selectedLanguage,
            currencySymbol: currencySymbol,
            intensity: _roastIntensity,
            recentRoastIds: _recentRoastIds,
            notificationHistory: _notificationHistory,
            onHistoryUpdated: (updated) =>
                updateNotificationHistoryFromScheduler(scheduledUid, updated),
            enabled: true,
            isAuthenticated: true,
            accountUid: scheduledUid,
            dailyEnabled: _notifications['daily'] == true,
            dailyTime: _notificationTime,
            nowOverride: _nowProvider(),
          );
        } else {
          svc.cancelRoastReminders();
        }
        break;
      case 'budget':
        // Budget alerts are fired imperatively when spending is checked;
        // no persistent alarm needed. Nothing to schedule/cancel here.
        break;
    }
  }

  /// Re-applies all notifications with the current financial context.
  void rescheduleNotifications() {
    if (!NotificationService.instance.shouldRunReschedule) return;
    final scheduledUid = _userUid;
    NotificationService.instance.rescheduleAll(
      notifications: _notifications,
      notificationTime: _notificationTime,
      transactions: _transactions,
      budgets: _budgets,
      savingsGoals: _savingsGoals,
      language: _selectedLanguage,
      currencySymbol: currencySymbol,
      intensity: _roastIntensity,
      recentRoastIds: _recentRoastIds,
      notificationHistory: _notificationHistory,
      onHistoryUpdated: (updated) =>
          updateNotificationHistoryFromScheduler(scheduledUid, updated),
      isAuthenticated: _canScheduleUserNotifications,
      accountUid: scheduledUid,
      nowOverride: _nowProvider(),
    );
  }

  // In-memory Transactions list (starts empty for genuine zero-data state)
  final List<Transaction> _transactions = [];

  List<Transaction> get transactions => List.unmodifiable(_transactions);

  Future<Directory?> _getAppStorageDirectory() {
    return StorageDirectoryResolver.resolve(
      overrideDir: _storageDirOverrideForTesting,
    );
  }

  /// Create local immutable backup copies of all JSON persistence files before sync operations.
  Future<void> createLocalBackup() async {
    try {
      final dir = await _getAppStorageDirectory();
      if (dir == null || !await dir.exists()) return;

      final files = [
        await _getTransactionsFile(),
        await _getBudgetsFile(),
        await _getBudgetCyclesFile(),
        await _getAppTourFile(),
        await _getSavingsGoalsFile(),
        await _getDebtsFile(),
        await _getCategoriesFile(),
        await _getStorageFile(),
      ];

      for (final f in files) {
        if (f != null && await f.exists()) {
          final bak = File('${f.path}.bak');
          final bytes = await f.readAsBytes();
          await bak.writeAsBytes(bytes, flush: true);
        }
      }
      debugPrint('[AppState] Local data backup created successfully');
    } catch (e) {
      debugPrint('[AppState] Error creating local backup: $e');
    }
  }

  /// Promotes offline or unpartitioned data into a newly authenticated user UID.
  Future<void> _promoteOfflineData(String newUid) async {
    if (newUid.isEmpty || newUid.startsWith('local_')) return;
    try {
      final dir = await _getAppStorageDirectory();
      if (dir == null || !await dir.exists()) return;

      final newTxFile = File('${dir.path}/spentee_transactions_$newUid.json');
      final newBudgetFile = File('${dir.path}/spentee_budgets_$newUid.json');
      final newBudgetCyclesFile = File('${dir.path}/spentee_budget_cycles_$newUid.json');
      final newAppTourFile = File('${dir.path}/spentee_app_tour_$newUid.json');
      final newDebtFile = File('${dir.path}/spentee_debts_$newUid.json');
      final newGoalFile = File('${dir.path}/spentee_savings_goals_$newUid.json');
      final newCatFile = File('${dir.path}/spentee_categories_$newUid.json');

      // 1. Locate source offline UID if any (e.g. local_...)
      String? sourceUid;
      if (_userUid.startsWith('local_')) {
        sourceUid = _userUid;
      } else {
        for (final k in _userProfiles.keys) {
          if (k.startsWith('local_')) {
            sourceUid = k;
            break;
          }
        }
      }

      if (sourceUid != null) {
        final srcTx = File('${dir.path}/spentee_transactions_$sourceUid.json');
        if (await srcTx.exists() && !await newTxFile.exists()) {
          await srcTx.copy(newTxFile.path);
        }
        final srcBudget = File('${dir.path}/spentee_budgets_$sourceUid.json');
        if (await srcBudget.exists() && !await newBudgetFile.exists()) {
          await srcBudget.copy(newBudgetFile.path);
        }
        final srcBudgetCycles = File('${dir.path}/spentee_budget_cycles_$sourceUid.json');
        if (await srcBudgetCycles.exists() && !await newBudgetCyclesFile.exists()) {
          await srcBudgetCycles.copy(newBudgetCyclesFile.path);
        }
        final srcAppTour = File('${dir.path}/spentee_app_tour_$sourceUid.json');
        if (await srcAppTour.exists() && !await newAppTourFile.exists()) {
          await srcAppTour.copy(newAppTourFile.path);
        }
        final srcDebt = File('${dir.path}/spentee_debts_$sourceUid.json');
        if (await srcDebt.exists() && !await newDebtFile.exists()) {
          await srcDebt.copy(newDebtFile.path);
        }
        final srcGoal = File('${dir.path}/spentee_savings_goals_$sourceUid.json');
        if (await srcGoal.exists() && !await newGoalFile.exists()) {
          await srcGoal.copy(newGoalFile.path);
        }
        final srcCat = File('${dir.path}/spentee_categories_$sourceUid.json');
        if (await srcCat.exists() && !await newCatFile.exists()) {
          await srcCat.copy(newCatFile.path);
        }
        debugPrint('[AppState] Promoted offline data from $sourceUid to $newUid');
      }

      // 2. Check legacy unpartitioned files
      final legacyTx = File('${dir.path}/spentee_transactions.json');
      if (await legacyTx.exists() && !await newTxFile.exists()) {
        await legacyTx.copy(newTxFile.path);
        debugPrint('[AppState] Promoted legacy transactions to $newUid');
      }
      final legacyBudget = File('${dir.path}/spentee_budgets.json');
      if (await legacyBudget.exists() && !await newBudgetFile.exists()) {
        await legacyBudget.copy(newBudgetFile.path);
      }
      final legacyDebt = File('${dir.path}/spentee_debts.json');
      if (await legacyDebt.exists() && !await newDebtFile.exists()) {
        await legacyDebt.copy(newDebtFile.path);
      }
      final legacyGoal = File('${dir.path}/spentee_savings_goals.json');
      if (await legacyGoal.exists() && !await newGoalFile.exists()) {
        await legacyGoal.copy(newGoalFile.path);
      }
      final legacyCat = File('${dir.path}/spentee_categories.json');
      if (await legacyCat.exists() && !await newCatFile.exists() && _legacyUserUids.contains(newUid)) {
        await legacyCat.copy(newCatFile.path);
      }
    } catch (e) {
      debugPrint('[AppState] Error promoting offline data: $e');
    }
  }

  Future<File?> _getTransactionsFile() async {
    try {
      final dir = await _getAppStorageDirectory();
      if (dir == null) return null;

      if (_userUid.isNotEmpty) {
        final userFile = File('${dir.path}/spentee_transactions_$_userUid.json');
        if (await userFile.exists()) {
          return userFile;
        }
        // Preserve legacy shared file for existing registered user
        final legacyFile = File('${dir.path}/spentee_transactions.json');
        if (await legacyFile.exists()) {
          if (_legacyUserUids.contains(_userUid)) {
            return legacyFile;
          }
          try {
            await legacyFile.copy(userFile.path);
            return userFile;
          } catch (_) {
            return legacyFile;
          }
        }
        return userFile;
      }

      return File('${dir.path}/spentee_transactions_guest.json');
    } catch (e) {
      debugPrint('Transactions storage lookup error: $e');
      return null;
    }
  }

  Future<void> saveTransactionsToStorage() async {
    try {
      final file = await _getTransactionsFile();
      if (file == null) return;
      final data = {
        'openingBalance': _openingBalance,
        if (_openingBalanceUpdatedAt != null)
          'openingBalanceUpdatedAt': _openingBalanceUpdatedAt!.toIso8601String(),
        'balance': _balance,
        'transactions': _transactions.map((tx) => tx.toJson()).toList(),
      };
      await file.writeAsString(jsonEncode(data));
    } catch (e) {
      debugPrint('Error saving transactions to storage: $e');
    }
  }

  Future<void> loadTransactionsFromStorage() async {
    try {
      final file = await _getTransactionsFile();
      bool needsOpeningMigrationPersist = false;
      if (file != null && await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final data = jsonDecode(content);
          if (data is Map<String, dynamic>) {
            _transactions.clear();
            if (data.containsKey('transactions') &&
                data['transactions'] is List) {
              final rawList = data['transactions'] as List;
              final loaded = <Transaction>[];
              for (final item in rawList) {
                if (item is Map<String, dynamic>) {
                  loaded.add(Transaction.fromJson(item));
                }
              }
              _transactions.addAll(loaded);
            }

            double ledgerDelta = 0.0;
            for (final tx in _transactions) {
              ledgerDelta += _txCashDelta(tx);
            }

            if (data.containsKey('openingBalance') &&
                data['openingBalance'] is num) {
              final rawOpening = (data['openingBalance'] as num).toDouble();
              _openingBalance = rawOpening.isFinite ? rawOpening : 0.0;
              final updatedAtStr = data['openingBalanceUpdatedAt'] as String?;
              _openingBalanceUpdatedAt = updatedAtStr != null
                  ? DateTime.tryParse(updatedAtStr)
                  : null;
              _recalculateBalance();
            } else if (data.containsKey('balance') && data['balance'] is num) {
              // Safely migrate any difference between legacy stored balance and
              // ledger transactions into openingBalance so existing balances
              // are never overwritten on recalculation.
              final storedBalance = (data['balance'] as num).toDouble();
              if (storedBalance.isFinite) {
                final diff = storedBalance - ledgerDelta;
                _openingBalance = diff.abs() < 1e-6 ? 0.0 : diff;
                _openingBalanceUpdatedAt = null;
                _recalculateBalance();
              } else {
                _openingBalance = 0.0;
                _openingBalanceUpdatedAt = null;
                _recalculateBalance();
              }
              needsOpeningMigrationPersist = true;
            } else {
              _openingBalance = 0.0;
              _openingBalanceUpdatedAt = null;
              _recalculateBalance();
            }
          }
        }
      } else {
        // Zero-state initialization: brand new account starts with zero data
        _transactions.clear();
        _openingBalance = 0.0;
        _openingBalanceUpdatedAt = null;
        _balance = 0.0;
      }
      if (needsOpeningMigrationPersist) {
        await saveTransactionsToStorage();
      }
      refreshRoast();
    } catch (e) {
      debugPrint('Error loading transactions from storage: $e');
    }
  }

  /// Add new transaction with deterministic financial calculation.
  Future<bool> addTransaction(
    Transaction tx, {
    bool enforceBalanceValidation = false,
  }) async {
    if (!AmountValidation.isValidAmountValue(tx.amount)) {
      debugPrint('Validation failed: Invalid transaction amount ${tx.amount}');
      return false;
    }

    // Shared date-validation rule: disallow future transaction dates
    if (_isFutureDate(tx.date)) {
      debugPrint('Validation failed: Attempted to add future transaction date ${tx.date}');
      return false;
    }

    // Insufficient balance validation for cash outflows & credit card payments
    if (enforceBalanceValidation) {
      if (tx.isCreditCardPayment) {
        if (!canAffordCreditCardPayment(tx.amount)) {
          debugPrint(
              'Validation failed: Insufficient cash/bank balance ($cashAndBankBalance) for credit card payment ${tx.amount}');
          return false;
        }
      } else if (tx.isCashOutflow && !tx.isCreditCardExpense) {
        if (!canAffordOutflow(tx.amount)) {
          debugPrint(
              'Validation failed: Insufficient balance ($_balance) for outflow ${tx.amount}');
          return false;
        }
      }
    }
    // Calculate previous spending for budget warnings before inserting
    double oldSpent = 0.0;
    if (FinancialCalculator.isConsumptionExpense(tx)) {
      final normTargetCat = Budget.normalizeCategory(tx.category);
      for (final t in _transactions) {
        if (FinancialCalculator.isConsumptionExpense(t) &&
            Budget.normalizeCategory(t.category) == normTargetCat &&
            t.date.year == tx.date.year &&
            t.date.month == tx.date.month) {
          oldSpent += t.amount;
        }
      }
    }

    final syncedTx = tx.copyWith(updatedAt: _nowProvider());
    _transactions.insert(0, syncedTx);
    _balance += _txCashDelta(syncedTx);
    // Note: Own-account transfers do not alter the combined main balance.
    refreshRoast();
    rescheduleNotifications();
    notifyListeners();
    await saveTransactionsToStorage();
    SyncService.instance.syncTransaction(syncedTx);

    // Trigger budget alerts if thresholds (80% or 100%) were crossed
    if (FinancialCalculator.isConsumptionExpense(syncedTx)) {
      _checkBudgetThresholds(
        category: syncedTx.category,
        date: syncedTx.date,
        oldSpentOnCategory: oldSpent,
      );
    }
    return true;
  }

  void _checkBudgetThresholds({
    required String category,
    required DateTime date,
    required double oldSpentOnCategory,
  }) {
    if (_notifications['budget'] != true) return;
    if (_isAuthenticated && requiresEmailVerification) return;
    final now = _nowProvider();
    if (date.year != now.year || date.month != now.month) return;
    final normTargetCat = Budget.normalizeCategory(category);
    final matchingBudgets = _budgets.where((b) =>
        !b.isDeleted &&
        b.year == date.year &&
        b.month == date.month &&
        Budget.normalizeCategory(b.category) == normTargetCat);

    for (final b in matchingBudgets) {
      if (b.limitAmount <= 0) continue;
      final newSpent = b.calculateSpent(_transactions);
      final prevRatio = oldSpentOnCategory / b.limitAmount;
      final newRatio = newSpent / b.limitAmount;

      if (prevRatio < 1.0 && newRatio >= 1.0) {
        NotificationService.instance.showBudgetAlert(
          categoryName: b.category,
          percent: 100,
        );
      } else if (prevRatio < 0.8 && newRatio >= 0.8) {
        NotificationService.instance.showBudgetAlert(
          categoryName: b.category,
          percent: 80,
        );
      }
    }
  }

  /// Records a credit card payment transfer from [fromAccount] to the Credit Card.
  /// Reduces [cashAndBankBalance] by [amount] and moves [creditCardBalance] toward 0,
  /// without counting as income or another expense.
  Future<bool> payCreditCard({
    required double amount,
    required String fromAccount,
    DateTime? date,
    String note = '',
  }) async {
    final trimmedAccount = fromAccount.trim();
    if (trimmedAccount.isEmpty ||
        Transaction.isCreditCardAccountName(trimmedAccount)) {
      return false;
    }
    if (!AmountValidation.isValidAmountValue(amount)) {
      return false;
    }
    final effectiveDate = date ?? _nowProvider();
    if (_isFutureDate(effectiveDate)) {
      return false;
    }
    final paymentTx = Transaction(
      id: 'tx_ccpay_${DateTime.now().microsecondsSinceEpoch}',
      title: 'Credit Card Payment',
      amount: amount,
      type: TransactionType.transfer,
      category: Transaction.creditCardPaymentCategory,
      icon: Transaction.iconForCategory(Transaction.creditCardPaymentCategory),
      categoryColor:
          Transaction.colorForCategory(Transaction.creditCardPaymentCategory),
      date: effectiveDate,
      note: note.trim(),
      sourceAccount: trimmedAccount,
      destinationAccount: Transaction.creditCardAccount,
    );
    return addTransaction(paymentTx, enforceBalanceValidation: true);
  }

  /// Delete transaction and adjust balance deterministically.
  Future<void> deleteTransaction(String id) async {
    final idx = _transactions.indexWhere((t) => t.id == id);
    if (idx >= 0) {
      final tx = _transactions.removeAt(idx);
      _balance -= _txCashDelta(tx);

      // If this transaction was linked to a debt or repayment, update debts state
      if (tx.debtId != null) {
        if (tx.isLent || tx.isBorrowed) {
          final dIdx = _debts.indexWhere((d) => d.id == tx.debtId);
          if (dIdx >= 0) {
            final debt = _debts.removeAt(dIdx);
            for (final r in debt.repayments) {
              final rTxId = 'tx_rep_${r.id}';
              final rIdx = _transactions.indexWhere((t) => t.id == rTxId);
              if (rIdx >= 0) {
                final rTx = _transactions.removeAt(rIdx);
                _balance -= _txCashDelta(rTx);
                SyncService.instance.deleteTransactionRemote(rTxId);
              }
            }
            await saveDebtsToStorage();
            SyncService.instance.deleteDebtRemote(tx.debtId!);
          }
        } else if (tx.isRepaymentReceived || tx.isRepaymentMade) {
          final repId = tx.id.replaceFirst('tx_rep_', '');
          final dIdx = _debts.indexWhere((d) => d.id == tx.debtId);
          if (dIdx >= 0) {
            final d = _debts[dIdx];
            final updatedReps =
                d.repayments.where((r) => r.id != repId).toList();
            final updatedD = d.copyWith(
              repayments: updatedReps,
              updatedAt: _nowProvider(),
            );
            _debts[dIdx] = updatedD;
            await saveDebtsToStorage();
            SyncService.instance.syncDebt(updatedD);
          }
        }
      }

      refreshRoast();
      rescheduleNotifications();
      notifyListeners();
      await saveTransactionsToStorage();
      SyncService.instance.deleteTransactionRemote(id);
    }
  }

  /// Update an existing transaction and adjust balance, debts, and budgets deterministically.
  Future<bool> updateTransaction(
    Transaction updatedTx, {
    bool enforceBalanceValidation = false,
  }) async {
    final idx = _transactions.indexWhere((t) => t.id == updatedTx.id);
    if (idx < 0) return false;

    final oldTx = _transactions[idx];

    if (!AmountValidation.isValidAmountValue(
      updatedTx.amount,
      historicalAllowedAmount: oldTx.amount,
    )) {
      debugPrint('Validation failed: Invalid updated transaction amount ${updatedTx.amount}');
      return false;
    }

    // Disallow future transaction dates
    if (_isFutureDate(updatedTx.date)) {
      debugPrint('Validation failed: Attempted to update with future transaction date ${updatedTx.date}');
      return false;
    }

    // Protect debt-linked and repayment transactions from unsafe type conversion
    // and keep linked LentBorrowedRecord state synchronized when edited.
    final bool isDebtLinked =
        oldTx.isDebtOrRepayment || (oldTx.debtId != null && oldTx.debtId!.isNotEmpty);
    int linkedDebtIndex = -1;
    if (isDebtLinked) {
      if (updatedTx.type != oldTx.type || updatedTx.debtId != oldTx.debtId) {
        debugPrint(
            'Validation failed: Blocked unsafe type conversion on debt-linked transaction ${oldTx.id}');
        return false;
      }
      if (oldTx.debtId != null) {
        linkedDebtIndex = _debts.indexWhere((d) => d.id == oldTx.debtId);
        if (linkedDebtIndex >= 0) {
          final linkedDebt = _debts[linkedDebtIndex];
          if (oldTx.isLent || oldTx.isBorrowed) {
            if (updatedTx.amount < linkedDebt.repaidAmount - 0.001) {
              debugPrint(
                  'Validation failed: Debt principal cannot be less than repaid amount');
              return false;
            }
          } else if (oldTx.isRepaymentReceived || oldTx.isRepaymentMade) {
            final repId = oldTx.id.replaceFirst('tx_rep_', '');
            final otherRepaid = linkedDebt.repayments
                .where((r) => r.id != repId)
                .fold<double>(0.0, (sum, r) => sum + r.amount);
            if (otherRepaid + updatedTx.amount > linkedDebt.amount + 0.001) {
              debugPrint(
                  'Validation failed: Updated repayment exceeds debt amount');
              return false;
            }
          }
        }
      }
    }

    // Insufficient balance validation for cash outflows & credit card payments
    if (enforceBalanceValidation) {
      if (updatedTx.isCreditCardPayment) {
        if (!canAffordCreditCardPayment(
          updatedTx.amount,
          excludeTransactionId: updatedTx.id,
        )) {
          debugPrint(
              'Validation failed: Insufficient cash/bank balance for updated credit card payment ${updatedTx.amount}');
          return false;
        }
      } else if (updatedTx.isCashOutflow && !updatedTx.isCreditCardExpense) {
        if (!canAffordOutflow(updatedTx.amount,
            excludeTransactionId: updatedTx.id)) {
          debugPrint(
              'Validation failed: Insufficient balance for updated outflow ${updatedTx.amount}');
          return false;
        }
      }
    }

    // Compute previous spending on target category/month before applying edit
    double oldSpentOnTargetCategory = 0.0;
    if (FinancialCalculator.isConsumptionExpense(updatedTx)) {
      final normTargetCat = Budget.normalizeCategory(updatedTx.category);
      for (final t in _transactions) {
        if (FinancialCalculator.isConsumptionExpense(t) &&
            Budget.normalizeCategory(t.category) == normTargetCat &&
            t.date.year == updatedTx.date.year &&
            t.date.month == updatedTx.date.month) {
          oldSpentOnTargetCategory += t.amount;
        }
      }
    }

    final syncedTx = updatedTx.copyWith(updatedAt: _nowProvider());
    _balance += _txCashDelta(syncedTx) - _txCashDelta(oldTx);
    _transactions[idx] = syncedTx;
    // Keep transactions sorted newest first by date
    _transactions.sort((a, b) => b.date.compareTo(a.date));

    if (isDebtLinked && linkedDebtIndex >= 0) {
      final linkedDebt = _debts[linkedDebtIndex];
      if (oldTx.isLent || oldTx.isBorrowed) {
        final updatedDebt = linkedDebt.copyWith(
          amount: syncedTx.amount,
          date: syncedTx.date,
          updatedAt: syncedTx.updatedAt,
        );
        _debts[linkedDebtIndex] = updatedDebt;
        await saveDebtsToStorage();
        SyncService.instance.syncDebt(updatedDebt);
      } else if (oldTx.isRepaymentReceived || oldTx.isRepaymentMade) {
        final repId = oldTx.id.replaceFirst('tx_rep_', '');
        final updatedReps = linkedDebt.repayments.map((r) {
          if (r.id == repId) {
            return RepaymentRecord(
              id: r.id,
              amount: syncedTx.amount,
              date: syncedTx.date,
              note: r.note,
            );
          }
          return r;
        }).toList();
        final updatedDebt = linkedDebt.copyWith(
          repayments: updatedReps,
          updatedAt: syncedTx.updatedAt,
        );
        _debts[linkedDebtIndex] = updatedDebt;
        await saveDebtsToStorage();
        SyncService.instance.syncDebt(updatedDebt);
      }
    }

    refreshRoast();
    rescheduleNotifications();
    notifyListeners();
    await saveTransactionsToStorage();
    SyncService.instance.syncTransaction(syncedTx);

    if (FinancialCalculator.isConsumptionExpense(syncedTx)) {
      _checkBudgetThresholds(
        category: syncedTx.category,
        date: syncedTx.date,
        oldSpentOnCategory: oldSpentOnTargetCategory,
      );
    }
    return true;
  }


  /// Calculate today's spending total (reconciled via shared FinancialCalculator).
  double get todaySpending {
    return FinancialCalculator.forDay(_transactions, _nowProvider())
        .totalExpense;
  }

  /// Calculate net consumption expenses strictly within a given calendar month.
  double monthExpenseFor(int year, int month) {
    return FinancialCalculator.forMonth(_transactions, year, month)
        .totalExpense;
  }

  /// Calculate current month's net consumption expenses.
  double get monthExpense {
    final now = _nowProvider();
    return monthExpenseFor(now.year, now.month);
  }

  /// Calculate total lifetime net consumption expenses.
  double get totalExpense {
    return FinancialCalculator.compute(transactions: _transactions)
        .totalExpense;
  }

  /// Calculate earned income strictly within a given calendar month.
  double monthIncomeFor(int year, int month) {
    return FinancialCalculator.forMonth(_transactions, year, month)
        .totalIncome;
  }

  /// Calculate current month's earned income (strictly excluding transfers, loans & refunds).
  double get monthIncome {
    final now = _nowProvider();
    return monthIncomeFor(now.year, now.month);
  }

  /// Calculate total earned income (strictly excluding transfers, loans & refunds).
  double get totalIncome {
    return FinancialCalculator.compute(transactions: _transactions)
        .totalIncome;
  }

  /// Calculate current month's investment contributions.
  double get monthInvestments {
    final now = _nowProvider();
    double total = 0.0;
    for (final tx in _transactions) {
      if (!tx.isDeleted &&
          tx.type == TransactionType.transfer &&
          tx.isInvestment &&
          tx.date.year == now.year &&
          tx.date.month == now.month) {
        total += tx.amount;
      }
    }
    return total;
  }

  /// Calculate total lifetime investment contributions.
  double get totalInvestments {
    double total = 0.0;
    for (final tx in _transactions) {
      if (!tx.isDeleted && tx.type == TransactionType.transfer && tx.isInvestment) {
        total += tx.amount;
      }
    }
    return total;
  }

  /// Calculate the derived balance for a specific account name.
  double getAccountBalance(String accountName) {
    double bal = 0.0;
    final normalized = accountName.trim().toLowerCase();
    for (final tx in _transactions) {
      if (tx.isDeleted) continue;
      final src = tx.sourceAccount?.trim().toLowerCase();
      final dest = tx.destinationAccount?.trim().toLowerCase();

      if (tx.type == TransactionType.expense) {
        if (src == normalized) bal -= tx.amount;
      } else if (tx.type == TransactionType.income) {
        if (dest == normalized || (dest == null && src == normalized)) {
          bal += tx.amount;
        }
      } else if (tx.type == TransactionType.transfer) {
        if (src == normalized) {
          bal -= tx.amount;
        }
        if (tx.isOwnAccountTransfer && dest == normalized) {
          bal += tx.amount;
        }
      }
    }
    return bal;
  }

  // ─── Budgets State, Monthly Cycle Rollover & Persistence ──────────────────
  final List<Budget> _budgets = [];
  final Set<String> _initializedBudgetMonths = {};
  final Set<String> _viewedBudgetSummaryMonths = {};

  List<Budget> get budgets => List.unmodifiable(_budgets);
  Set<String> get viewedBudgetSummaryMonths =>
      Set.unmodifiable(_viewedBudgetSummaryMonths);

  /// Whether the active user has already viewed the Home budget summary card
  /// for [year]/[month].
  bool hasViewedBudgetSummary(int year, int month) =>
      _viewedBudgetSummaryMonths.contains(Budget.monthKey(year, month));

  /// Marks the monthly budget summary for [year]/[month] as viewed for the
  /// active user, persisting across restarts and logins without affecting
  /// Budget section visibility or financial data.
  Future<void> markBudgetSummaryViewed(int year, int month) async {
    final key = Budget.monthKey(year, month);
    final added = _viewedBudgetSummaryMonths.add(key);
    if (_userUid.isNotEmpty) {
      final existing = _userProfiles[_userUid] is Map
          ? Map<String, dynamic>.from(_userProfiles[_userUid])
          : <String, dynamic>{};
      existing['viewedBudgetSummaryMonths'] =
          (_viewedBudgetSummaryMonths.toList()..sort());
      _userProfiles[_userUid] = existing;
    }
    if (added) {
      notifyListeners();
    }
    await saveBudgetCyclesToStorage();
    await saveToStorage();
  }

  /// Active budgets strictly scoped to [year] and [month].
  List<Budget> budgetsForMonth(int year, int month) {
    final list = _budgets
        .where((b) => !b.isDeleted && b.year == year && b.month == month)
        .toList();
    return List.unmodifiable(list);
  }

  /// Active budgets for the current local calendar month.
  List<Budget> get currentMonthBudgets {
    final now = _nowProvider();
    return budgetsForMonth(now.year, now.month);
  }

  /// Computes the monthly budget savings summary (`Total Budget - Actual Spending`)
  /// using only budgets and transactions from [year]/[month].
  MonthlyBudgetSummary getMonthlyBudgetSummary(int year, int month) {
    return MonthlyBudgetSummary.compute(
      year: year,
      month: month,
      budgets: _budgets,
      transactions: _transactions,
      currentDate: _nowProvider(),
    );
  }

  /// Budget summary for the current local calendar month.
  MonthlyBudgetSummary get currentMonthBudgetSummary {
    final now = _nowProvider();
    return getMonthlyBudgetSummary(now.year, now.month);
  }

  /// Budget summary for the immediately preceding calendar month (handles Dec -> Jan).
  MonthlyBudgetSummary get previousMonthBudgetSummary {
    final now = _nowProvider();
    final prevMonthDate = DateTime(now.year, now.month - 1, 1);
    return getMonthlyBudgetSummary(prevMonthDate.year, prevMonthDate.month);
  }

  /// Earliest year/month present in saved budgets or transactions, or current month.
  DateTime get earliestBudgetOrTransactionMonth {
    final now = _nowProvider();
    DateTime earliest = DateTime(now.year, now.month, 1);
    for (final b in _budgets) {
      if (b.isDeleted) continue;
      final d = DateTime(b.year, b.month, 1);
      if (d.isBefore(earliest)) earliest = d;
    }
    for (final tx in _transactions) {
      if (tx.isDeleted) continue;
      final d = DateTime(tx.date.year, tx.date.month, 1);
      if (d.isBefore(earliest)) earliest = d;
    }
    return earliest;
  }

  int? _parseMonthKeyOrdinal(String key) {
    final parts = key.split('-');
    if (parts.length != 2) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (y == null || m == null || m < 1 || m > 12) return null;
    return Budget.monthOrdinal(y, m);
  }

  /// Deduplicate `_budgets` per `(year, month, normalizedCategory)`, retaining the latest record.
  void _deduplicateBudgets() {
    final dedup = <String, Budget>{};
    for (final b in _budgets) {
      if (b.isDeleted) continue;
      final key = '${b.year}_${b.month}_${Budget.normalizeCategory(b.category)}';
      final existing = dedup[key];
      if (existing == null || b.updatedAt.isAfter(existing.updatedAt)) {
        dedup[key] = b;
      }
    }
    _budgets
      ..clear()
      ..addAll(dedup.values);
  }

  Future<File?> _getBudgetCyclesFile() async {
    try {
      final dir = await _getAppStorageDirectory();
      if (dir == null) return null;
      if (_userUid.isNotEmpty) {
        return File('${dir.path}/spentee_budget_cycles_$_userUid.json');
      }
      return File('${dir.path}/spentee_budget_cycles_guest.json');
    } catch (e) {
      debugPrint('Budget cycles storage lookup error: $e');
      return null;
    }
  }

  Future<void> saveBudgetCyclesToStorage() async {
    try {
      final file = await _getBudgetCyclesFile();
      if (file == null) return;
      final sorted = _initializedBudgetMonths.toList()..sort();
      final sortedViewed = _viewedBudgetSummaryMonths.toList()..sort();
      await file.writeAsString(jsonEncode({
        'initializedMonths': sorted,
        'viewedBudgetSummaryMonths': sortedViewed,
      }));
    } catch (e) {
      debugPrint('Error saving budget cycles to storage: $e');
    }
  }

  Future<void> loadBudgetCyclesFromStorage() async {
    try {
      _initializedBudgetMonths.clear();
      _viewedBudgetSummaryMonths.clear();
      final file = await _getBudgetCyclesFile();
      if (file != null && await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final data = jsonDecode(content);
          if (data is Map<String, dynamic>) {
            if (data['initializedMonths'] is List) {
              for (final item in (data['initializedMonths'] as List)) {
                final key = item.toString().trim();
                if (key.isNotEmpty) _initializedBudgetMonths.add(key);
              }
            }
            if (data['viewedBudgetSummaryMonths'] is List) {
              for (final item in (data['viewedBudgetSummaryMonths'] as List)) {
                final key = item.toString().trim();
                if (key.isNotEmpty) _viewedBudgetSummaryMonths.add(key);
              }
            }
          }
        }
      }
      if (_userUid.isNotEmpty && _userProfiles[_userUid] is Map) {
        final profileViewed =
            _userProfiles[_userUid]['viewedBudgetSummaryMonths'];
        if (profileViewed is List) {
          for (final item in profileViewed) {
            final key = item.toString().trim();
            if (key.isNotEmpty) _viewedBudgetSummaryMonths.add(key);
          }
        }
      }
      // Backfill any months already present in loaded budgets.
      for (final b in _budgets) {
        if (!b.isDeleted) {
          _initializedBudgetMonths.add(Budget.monthKey(b.year, b.month));
        }
      }
    } catch (e) {
      debugPrint('Error loading budget cycles from storage: $e');
    }
  }

  /// Ensures the active calendar month has its own independent budget records.
  /// If a new calendar month begins (including after skipped days/months or year change)
  /// and the month is not yet initialized, carries forward category limits from the most
  /// recent prior active month without modifying historical records or creating duplicates.
  Future<bool> ensureMonthlyBudgetsInitialized([DateTime? overrideNow]) async {
    final now = overrideNow ?? _nowProvider();
    final targetYear = now.year;
    final targetMonth = now.month;
    final targetKey = Budget.monthKey(targetYear, targetMonth);
    final targetOrdinal = Budget.monthOrdinal(targetYear, targetMonth);

    // 1. Target month already has active budgets: mark initialized & guard duplicates.
    final hasTargetBudgets = _budgets.any(
      (b) => !b.isDeleted && b.year == targetYear && b.month == targetMonth,
    );
    if (hasTargetBudgets) {
      final beforeCount = _budgets.length;
      _deduplicateBudgets();
      final addedMeta = _initializedBudgetMonths.add(targetKey);
      if (addedMeta) {
        await saveBudgetCyclesToStorage();
      }
      if (_budgets.length != beforeCount) {
        await saveBudgetsToStorage();
      }
      return false;
    }

    // 2. Target month already processed earlier (e.g. user removed all budgets this month).
    if (_initializedBudgetMonths.contains(targetKey)) {
      return false;
    }

    // 3. Locate the most recent prior month (< targetOrdinal) with active budgets.
    final priorBudgets = _budgets
        .where((b) =>
            !b.isDeleted &&
            Budget.monthOrdinal(b.year, b.month) < targetOrdinal)
        .toList();
    if (priorBudgets.isEmpty) {
      return false;
    }

    int latestSourceOrdinal = priorBudgets
        .map((b) => Budget.monthOrdinal(b.year, b.month))
        .reduce((a, b) => a > b ? a : b);

    // If a later month between source and target was already initialized and cleared,
    // respect that intentional removal rather than resurrecting older limits.
    final hasLaterClearedMonth = _initializedBudgetMonths.any((key) {
      final ord = _parseMonthKeyOrdinal(key);
      return ord != null && ord > latestSourceOrdinal && ord < targetOrdinal;
    });
    if (hasLaterClearedMonth) {
      _initializedBudgetMonths.add(targetKey);
      await saveBudgetCyclesToStorage();
      return false;
    }

    final sourceByCategory = <String, Budget>{};
    for (final b in priorBudgets) {
      if (Budget.monthOrdinal(b.year, b.month) == latestSourceOrdinal) {
        final norm = Budget.normalizeCategory(b.category);
        final existing = sourceByCategory[norm];
        if (existing == null || b.updatedAt.isAfter(existing.updatedAt)) {
          sourceByCategory[norm] = b;
        }
      }
    }
    if (sourceByCategory.isEmpty) {
      return false;
    }

    final carriedForward = <Budget>[];
    for (final src in sourceByCategory.values) {
      final freshBudget = src.carryForwardTo(
        targetYear,
        targetMonth,
        updatedAt: now,
      );
      final alreadyExists = _budgets.any(
        (b) =>
            !b.isDeleted &&
            b.year == targetYear &&
            b.month == targetMonth &&
            Budget.normalizeCategory(b.category) ==
                Budget.normalizeCategory(freshBudget.category),
      );
      if (!alreadyExists) {
        _budgets.add(freshBudget);
        carriedForward.add(freshBudget);
      }
    }

    _initializedBudgetMonths.add(targetKey);
    await saveBudgetCyclesToStorage();
    if (carriedForward.isNotEmpty) {
      await saveBudgetsToStorage();
      for (final b in carriedForward) {
        SyncService.instance.syncBudget(b);
      }
      refreshRoast();
      rescheduleNotifications();
      notifyListeners();
      return true;
    }
    return false;
  }

  /// Checks whether the local calendar day or month rolled over on app start/resume.
  Future<bool> checkForNewMonthOnResume([DateTime? overrideNow]) async {
    final now = overrideNow ?? _nowProvider();
    final created = await ensureMonthlyBudgetsInitialized(now);
    final dateChanged = now.year != _lastObservedYear ||
        now.month != _lastObservedMonth ||
        now.day != _lastObservedDay;

    if (dateChanged) {
      _lastObservedYear = now.year;
      _lastObservedMonth = now.month;
      _lastObservedDay = now.day;
      refreshRoast();
      rescheduleNotifications();
      notifyListeners();
    }
    return created;
  }

  Future<File?> _getBudgetsFile() async {
    try {
      final dir = await _getAppStorageDirectory();
      if (dir == null) return null;

      if (_userUid.isNotEmpty) {
        final userFile = File('${dir.path}/spentee_budgets_$_userUid.json');
        if (await userFile.exists()) {
          return userFile;
        }
        final legacyFile = File('${dir.path}/spentee_budgets.json');
        if (await legacyFile.exists()) {
          if (_legacyUserUids.contains(_userUid)) {
            return legacyFile;
          }
          try {
            await legacyFile.copy(userFile.path);
            return userFile;
          } catch (_) {
            return legacyFile;
          }
        }
        return userFile;
      }

      return File('${dir.path}/spentee_budgets_guest.json');
    } catch (e) {
      debugPrint('Budgets storage lookup error: $e');
      return null;
    }
  }

  Future<void> saveBudgetsToStorage() async {
    try {
      final file = await _getBudgetsFile();
      if (file == null) return;
      final data = _budgets.map((b) => b.toJson()).toList();
      await file.writeAsString(jsonEncode(data));
    } catch (e) {
      debugPrint('Error saving budgets to storage: $e');
    }
  }

  Future<void> loadBudgetsFromStorage() async {
    try {
      final file = await _getBudgetsFile();
      if (file != null && await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final data = jsonDecode(content);
          if (data is List) {
            final loaded = <Budget>[];
            for (final item in data) {
              if (item is Map<String, dynamic>) {
                final b = Budget.fromJson(item);
                if (!b.isDeleted) {
                  loaded.add(b);
                }
              }
            }
            _budgets.clear();
            _budgets.addAll(loaded);
            _deduplicateBudgets();
          }
        }
      } else {
        _budgets.clear();
      }
      await loadBudgetCyclesFromStorage();
    } catch (e) {
      debugPrint('Error loading budgets from storage: $e');
    }
  }

  Future<bool> addBudget(Budget budget) async {
    final now = _nowProvider();
    final idx = _budgets.indexWhere((b) =>
        !b.isDeleted &&
        Budget.normalizeCategory(b.category) ==
            Budget.normalizeCategory(budget.category) &&
        b.year == budget.year &&
        b.month == budget.month);
    final historicalLimit = idx >= 0 ? _budgets[idx].limitAmount : null;
    if (!AmountValidation.isValidAmountValue(
      budget.limitAmount,
      historicalAllowedAmount: historicalLimit,
    )) {
      return false;
    }
    final syncedBudget = idx >= 0
        ? _budgets[idx].copyWith(
            limitAmount: budget.limitAmount,
            period: budget.period,
            updatedAt: now,
            isDeleted: false,
          )
        : budget.copyWith(updatedAt: now);
    if (idx >= 0) {
      _budgets[idx] = syncedBudget;
    } else {
      _budgets.add(syncedBudget);
    }
    final monthKey = Budget.monthKey(syncedBudget.year, syncedBudget.month);
    if (_initializedBudgetMonths.add(monthKey)) {
      await saveBudgetCyclesToStorage();
    }
    refreshRoast();
    rescheduleNotifications();
    notifyListeners();
    await saveBudgetsToStorage();
    SyncService.instance.syncBudget(syncedBudget);
    return true;
  }

  Future<bool> updateBudget(Budget budget) async {
    final idx = _budgets.indexWhere((b) => b.id == budget.id);
    if (idx < 0) return false;
    if (!AmountValidation.isValidAmountValue(
      budget.limitAmount,
      historicalAllowedAmount: _budgets[idx].limitAmount,
    )) {
      return false;
    }
    final syncedBudget = budget.copyWith(updatedAt: _nowProvider());
    _budgets[idx] = syncedBudget;
    refreshRoast();
    rescheduleNotifications();
    notifyListeners();
    await saveBudgetsToStorage();
    SyncService.instance.syncBudget(syncedBudget);
    return true;
  }

  Future<void> deleteBudget(String id) async {
    final idx = _budgets.indexWhere((b) => b.id == id);
    if (idx >= 0) {
      final removed = _budgets.removeAt(idx);
      final monthKey = Budget.monthKey(removed.year, removed.month);
      if (_initializedBudgetMonths.add(monthKey)) {
        await saveBudgetCyclesToStorage();
      }
      refreshRoast();
      rescheduleNotifications();
      notifyListeners();
      await saveBudgetsToStorage();
      SyncService.instance.deleteBudgetRemote(id);
    }
  }

  // ─── Savings Goals State & Persistence ─────────────────────────────────────
  final List<SavingsGoal> _savingsGoals = [];

  List<SavingsGoal> get savingsGoals => List.unmodifiable(_savingsGoals);

  Future<File?> _getSavingsGoalsFile() async {
    try {
      final dir = await _getAppStorageDirectory();
      if (dir == null) return null;

      if (_userUid.isNotEmpty) {
        final userFile = File('${dir.path}/spentee_savings_goals_$_userUid.json');
        if (await userFile.exists()) {
          return userFile;
        }
        final legacyFile = File('${dir.path}/spentee_savings_goals.json');
        if (await legacyFile.exists()) {
          if (_legacyUserUids.contains(_userUid)) {
            return legacyFile;
          }
          try {
            await legacyFile.copy(userFile.path);
            return userFile;
          } catch (_) {
            return legacyFile;
          }
        }
        return userFile;
      }

      return File('${dir.path}/spentee_savings_goals_guest.json');
    } catch (e) {
      debugPrint('Savings goals storage lookup error: $e');
      return null;
    }
  }

  Future<void> saveSavingsGoalsToStorage() async {
    try {
      final file = await _getSavingsGoalsFile();
      if (file == null) return;
      final data = _savingsGoals.map((g) => g.toJson()).toList();
      await file.writeAsString(jsonEncode(data));
    } catch (e) {
      debugPrint('Error saving savings goals to storage: $e');
    }
  }

  Future<void> loadSavingsGoalsFromStorage() async {
    try {
      final file = await _getSavingsGoalsFile();
      if (file != null && await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final data = jsonDecode(content);
          if (data is List) {
            final loaded = <SavingsGoal>[];
            for (final item in data) {
              if (item is Map<String, dynamic>) {
                loaded.add(SavingsGoal.fromJson(item));
              }
            }
            _savingsGoals.clear();
            _savingsGoals.addAll(loaded);
          }
        }
      } else {
        _savingsGoals.clear();
      }
    } catch (e) {
      debugPrint('Error loading savings goals from storage: $e');
    }
  }

  Future<void> addSavingsGoal(SavingsGoal goal) async {
    final syncedGoal = goal.copyWith(updatedAt: DateTime.now());
    final idx = _savingsGoals.indexWhere((g) => g.id == syncedGoal.id);
    if (idx >= 0) {
      _savingsGoals[idx] = syncedGoal;
    } else {
      _savingsGoals.insert(0, syncedGoal);
    }
    notifyListeners();
    await saveSavingsGoalsToStorage();
    SyncService.instance.syncSavingsGoal(syncedGoal);
  }

  Future<void> updateSavingsGoal(SavingsGoal goal) async {
    final idx = _savingsGoals.indexWhere((g) => g.id == goal.id);
    if (idx >= 0) {
      final syncedGoal = goal.copyWith(updatedAt: DateTime.now());
      _savingsGoals[idx] = syncedGoal;
      notifyListeners();
      await saveSavingsGoalsToStorage();
      SyncService.instance.syncSavingsGoal(syncedGoal);
    }
  }

  Future<void> deleteSavingsGoal(String id) async {
    _savingsGoals.removeWhere((g) => g.id == id);
    notifyListeners();
    await saveSavingsGoalsToStorage();
    SyncService.instance.deleteSavingsGoalRemote(id);
  }

  // ─── Lent & Borrowed Money State & Persistence ────────────────────────────
  final List<LentBorrowedRecord> _debts = [];

  List<LentBorrowedRecord> get debts => List.unmodifiable(_debts);

  /// All active (unsettled) money lent records
  List<LentBorrowedRecord> get activeLentRecords =>
      _debts.where((d) => d.type == DebtType.lent && !d.isFullySettled).toList();

  /// All active (unsettled) money borrowed records
  List<LentBorrowedRecord> get activeBorrowedRecords =>
      _debts.where((d) => d.type == DebtType.borrowed && !d.isFullySettled).toList();

  /// All fully settled records
  List<LentBorrowedRecord> get settledDebtRecords =>
      _debts.where((d) => d.isFullySettled).toList();

  /// Testing helper to set debts directly in memory without disk I/O
  @visibleForTesting
  void setDebtsForTesting(List<LentBorrowedRecord> records) {
    _debts.clear();
    _debts.addAll(records);
    notifyListeners();
  }

  /// Total money user lent out that is still outstanding to collect (Receivable Asset).
  double get totalLentOutstanding {
    double total = 0.0;
    for (final d in _debts) {
      if (!d.isDeleted && d.type == DebtType.lent) {
        total += d.outstandingAmount;
      }
    }
    return total;
  }

  /// Total money user borrowed that is still outstanding to repay (Payable Liability).
  double get totalBorrowedOutstanding {
    double total = 0.0;
    for (final d in _debts) {
      if (!d.isDeleted && d.type == DebtType.borrowed) {
        total += d.outstandingAmount;
      }
    }
    return total;
  }

  /// Net balance position: (Lent Outstanding - Borrowed Outstanding).
  double get netDebtPosition => totalLentOutstanding - totalBorrowedOutstanding;

  /// Count of overdue records.
  int get overdueDebtsCount =>
      _debts.where((d) => !d.isDeleted && d.isOverdue).length;

  Future<File?> _getDebtsFile() async {
    try {
      final dir = await _getAppStorageDirectory();
      if (dir == null) return null;

      if (_userUid.isNotEmpty) {
        final userFile = File('${dir.path}/spentee_debts_$_userUid.json');
        if (await userFile.exists()) {
          return userFile;
        }
        final legacyFile = File('${dir.path}/spentee_debts.json');
        if (await legacyFile.exists()) {
          if (_legacyUserUids.contains(_userUid)) {
            return legacyFile;
          }
          try {
            await legacyFile.copy(userFile.path);
            return userFile;
          } catch (_) {
            return legacyFile;
          }
        }
        return userFile;
      }

      return File('${dir.path}/spentee_debts_guest.json');
    } catch (e) {
      debugPrint('Debts storage lookup error: $e');
      return null;
    }
  }

  Future<void> saveDebtsToStorage() async {
    try {
      final file = await _getDebtsFile();
      if (file == null) return;
      final data = _debts.map((d) => d.toJson()).toList();
      await file.writeAsString(jsonEncode(data));
    } catch (e) {
      debugPrint('Error saving debts to storage: $e');
    }
  }

  /// Builds a deterministic Transaction corresponding to a lending or borrowing record.
  Transaction _buildDebtTransaction(LentBorrowedRecord record) {
    final isLent = record.type == DebtType.lent;
    final cat = isLent ? 'Money Lent' : 'Money Borrowed';
    final note = record.note.isNotEmpty
        ? '${record.personName} • ${record.note}'
        : (isLent
            ? 'Lent to ${record.personName}'
            : 'Borrowed from ${record.personName}');
    return Transaction(
      id: 'tx_debt_${record.id}',
      title: cat,
      amount: record.amount,
      type: isLent ? TransactionType.lent : TransactionType.borrowed,
      category: cat,
      icon: Transaction.iconForCategory(cat),
      categoryColor: Transaction.colorForCategory(cat),
      date: record.date,
      note: note,
      debtId: record.id,
      personName: record.personName,
      updatedAt: record.updatedAt,
    );
  }

  /// Builds a deterministic Transaction corresponding to a repayment installment.
  Transaction _buildRepaymentTransaction({
    required LentBorrowedRecord debt,
    required RepaymentRecord repayment,
  }) {
    final isLent = debt.type == DebtType.lent;
    final cat = isLent ? 'Repayment Received' : 'Repayment Made';
    final note = repayment.note.isNotEmpty
        ? '${debt.personName} • ${repayment.note}'
        : (isLent ? 'From ${debt.personName}' : 'To ${debt.personName}');
    return Transaction(
      id: 'tx_rep_${repayment.id}',
      title: cat,
      amount: repayment.amount,
      type: isLent
          ? TransactionType.repaymentReceived
          : TransactionType.repaymentMade,
      category: cat,
      icon: Transaction.iconForCategory(cat),
      categoryColor: Transaction.colorForCategory(cat),
      date: repayment.date,
      note: note,
      debtId: debt.id,
      personName: debt.personName,
    );
  }

  Future<void> loadDebtsFromStorage() async {
    try {
      final file = await _getDebtsFile();
      if (file != null && await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final data = jsonDecode(content);
          if (data is List) {
            final loaded = <LentBorrowedRecord>[];
            for (final item in data) {
              if (item is Map<String, dynamic>) {
                loaded.add(LentBorrowedRecord.fromJson(item));
              }
            }
            _debts.clear();
            _debts.addAll(loaded);
          }
        }
      } else {
        _debts.clear();
      }

      // Synchronize transactions for existing debts so historical records reflect in Main Balance
      bool neededSync = false;
      for (final debt in _debts) {
        final dTxId = 'tx_debt_${debt.id}';
        if (!_transactions.any((t) => t.id == dTxId)) {
          _transactions.add(_buildDebtTransaction(debt));
          neededSync = true;
        }
        for (final r in debt.repayments) {
          final rTxId = 'tx_rep_${r.id}';
          if (!_transactions.any((t) => t.id == rTxId)) {
            _transactions
                .add(_buildRepaymentTransaction(debt: debt, repayment: r));
            neededSync = true;
          }
        }
      }
      if (neededSync) {
        _transactions.sort((a, b) => b.date.compareTo(a.date));
        _recalculateBalance();
        await saveTransactionsToStorage();
      }
    } catch (e) {
      debugPrint('Error loading debts from storage: $e');
    }
  }

  Future<bool> addDebt(
    LentBorrowedRecord record, {
    bool enforceBalanceValidation = false,
  }) async {
    if (!AmountValidation.isValidAmountValue(record.amount)) {
      debugPrint('Validation failed: Invalid debt amount ${record.amount}');
      return false;
    }
    if (_isFutureDate(record.date)) {
      debugPrint('Validation failed: Attempted to add future debt record date ${record.date}');
      return false;
    }
    final existingIdx = _debts.indexWhere((d) => d.id == record.id);
    final debtTxId = 'tx_debt_${record.id}';
    if (enforceBalanceValidation && record.type == DebtType.lent) {
      if (!canAffordOutflow(
        record.amount,
        excludeTransactionId: existingIdx >= 0 ? debtTxId : null,
      )) {
        debugPrint(
            'Validation failed: Insufficient balance ($_balance) for lending ${record.amount}');
        return false;
      }
    }

    final syncedRecord = record.copyWith(updatedAt: _nowProvider());
    if (existingIdx >= 0) {
      _debts[existingIdx] = syncedRecord;
    } else {
      _debts.insert(0, syncedRecord);
    }

    final debtTx = _buildDebtTransaction(syncedRecord);
    final txIdx = _transactions.indexWhere((t) => t.id == debtTx.id);
    if (txIdx >= 0) {
      final oldTx = _transactions[txIdx];
      _balance += _txCashDelta(debtTx) - _txCashDelta(oldTx);
      _transactions[txIdx] = debtTx;
    } else {
      _transactions.add(debtTx);
      _balance += _txCashDelta(debtTx);
    }

    for (final r in syncedRecord.repayments) {
      final repTx =
          _buildRepaymentTransaction(debt: syncedRecord, repayment: r);
      final rIdx = _transactions.indexWhere((t) => t.id == repTx.id);
      if (rIdx < 0) {
        _transactions.add(repTx);
        _balance += _txCashDelta(repTx);
        SyncService.instance.syncTransaction(repTx);
      }
    }

    _transactions.sort((a, b) => b.date.compareTo(a.date));
    refreshRoast();
    rescheduleNotifications();
    notifyListeners();
    await saveDebtsToStorage();
    await saveTransactionsToStorage();
    SyncService.instance.syncDebt(syncedRecord);
    SyncService.instance.syncTransaction(debtTx);
    return true;
  }

  Future<bool> updateDebt(
    LentBorrowedRecord record, {
    bool enforceBalanceValidation = false,
  }) async {
    final idx = _debts.indexWhere((d) => d.id == record.id);
    if (idx < 0) return false;

    final oldDebt = _debts[idx];
    if (!AmountValidation.isValidAmountValue(
      record.amount,
      historicalAllowedAmount: oldDebt.amount,
    )) {
      debugPrint('Validation failed: Invalid updated debt amount ${record.amount}');
      return false;
    }
    if (record.amount < oldDebt.repaidAmount - 0.001) {
      debugPrint(
          'Validation failed: Updated debt amount (${record.amount}) < repaid amount (${oldDebt.repaidAmount})');
      return false;
    }
    if (_isFutureDate(record.date)) {
      debugPrint('Validation failed: Attempted to update with future debt record date ${record.date}');
      return false;
    }

    final debtTxId = 'tx_debt_${record.id}';
    if (enforceBalanceValidation && record.type == DebtType.lent) {
      if (!canAffordOutflow(record.amount, excludeTransactionId: debtTxId)) {
        debugPrint(
            'Validation failed: Insufficient balance for updated lending ${record.amount}');
        return false;
      }
    }

    final syncedRecord = record.copyWith(updatedAt: _nowProvider());
    _debts[idx] = syncedRecord;

    final debtTx = _buildDebtTransaction(syncedRecord);
    final txIdx = _transactions.indexWhere((t) => t.id == debtTx.id);
    if (txIdx >= 0) {
      final oldTx = _transactions[txIdx];
      _balance += _txCashDelta(debtTx) - _txCashDelta(oldTx);
      _transactions[txIdx] = debtTx;
    } else {
      _transactions.add(debtTx);
      _balance += _txCashDelta(debtTx);
    }

    // Ensure linked repayment transactions remain consistent if type/person changed
    for (final r in syncedRecord.repayments) {
      final repTx =
          _buildRepaymentTransaction(debt: syncedRecord, repayment: r);
      final rIdx = _transactions.indexWhere((t) => t.id == repTx.id);
      if (rIdx >= 0) {
        final oldRepTx = _transactions[rIdx];
        _balance += _txCashDelta(repTx) - _txCashDelta(oldRepTx);
        _transactions[rIdx] = repTx;
        SyncService.instance.syncTransaction(repTx);
      } else {
        _transactions.add(repTx);
        _balance += _txCashDelta(repTx);
        SyncService.instance.syncTransaction(repTx);
      }
    }

    _transactions.sort((a, b) => b.date.compareTo(a.date));
    refreshRoast();
    rescheduleNotifications();
    notifyListeners();
    await saveDebtsToStorage();
    await saveTransactionsToStorage();
    SyncService.instance.syncDebt(syncedRecord);
    SyncService.instance.syncTransaction(debtTx);
    return true;
  }

  Future<void> deleteDebt(String id) async {
    final idx = _debts.indexWhere((d) => d.id == id);
    if (idx >= 0) {
      final debt = _debts.removeAt(idx);

      final debtTxId = 'tx_debt_$id';
      final txIdx = _transactions.indexWhere((t) => t.id == debtTxId);
      if (txIdx >= 0) {
        final tx = _transactions.removeAt(txIdx);
        _balance -= _txCashDelta(tx);
        SyncService.instance.deleteTransactionRemote(debtTxId);
      } else {
        if (debt.type == DebtType.lent) {
          _balance += debt.amount;
        } else {
          _balance -= debt.amount;
        }
      }

      for (final r in debt.repayments) {
        final repTxId = 'tx_rep_${r.id}';
        final rIdx = _transactions.indexWhere((t) => t.id == repTxId);
        if (rIdx >= 0) {
          final rTx = _transactions.removeAt(rIdx);
          _balance -= _txCashDelta(rTx);
          SyncService.instance.deleteTransactionRemote(repTxId);
        } else {
          if (debt.type == DebtType.lent) {
            _balance -= r.amount;
          } else {
            _balance += r.amount;
          }
        }
      }

      refreshRoast();
      rescheduleNotifications();
      notifyListeners();
      await saveDebtsToStorage();
      await saveTransactionsToStorage();
      SyncService.instance.deleteDebtRemote(id);
    }
  }

  /// Records a repayment for a debt record safely.
  /// Validates amount > 0, within hard limit, and amount <= outstandingAmount.
  Future<bool> recordRepayment({
    required String debtId,
    required double amount,
    DateTime? date,
    String note = '',
  }) async {
    if (!AmountValidation.isValidAmountValue(amount)) {
      debugPrint('Validation failed: Invalid repayment amount $amount');
      return false;
    }

    final effectiveDate = date ?? _nowProvider();
    if (_isFutureDate(effectiveDate)) {
      debugPrint('Validation failed: Attempted to record future repayment date $effectiveDate');
      return false;
    }

    final idx = _debts.indexWhere((d) => d.id == debtId);
    if (idx < 0) return false;

    final record = _debts[idx];
    if (amount <= 0 || amount > record.outstandingAmount + 0.001) {
      return false; // Invalid amount
    }

    final baseRepId = 'rep_${_nowProvider().millisecondsSinceEpoch}';
    var repId = baseRepId;
    var suffix = 1;
    while (record.repayments.any((r) => r.id == repId)) {
      repId = '${baseRepId}_$suffix';
      suffix++;
    }
    final newRepayment = RepaymentRecord(
      id: repId,
      amount: amount,
      date: effectiveDate,
      note: note.trim(),
    );

    final updatedRepayments = List<RepaymentRecord>.from(record.repayments)
      ..add(newRepayment);

    final syncedRecord = record.copyWith(
      repayments: updatedRepayments,
      updatedAt: _nowProvider(),
    );
    _debts[idx] = syncedRecord;

    final repTx =
        _buildRepaymentTransaction(debt: syncedRecord, repayment: newRepayment);
    _transactions.insert(0, repTx);
    _balance += _txCashDelta(repTx);

    _transactions.sort((a, b) => b.date.compareTo(a.date));
    refreshRoast();
    rescheduleNotifications();
    notifyListeners();
    await saveDebtsToStorage();
    await saveTransactionsToStorage();
    SyncService.instance.syncDebt(syncedRecord);
    SyncService.instance.syncTransaction(repTx);
    return true;
  }

  /// Deletes a specific repayment installment safely, reversing its balance effect.
  Future<bool> deleteRepayment({
    required String debtId,
    required String repaymentId,
  }) async {
    final idx = _debts.indexWhere((d) => d.id == debtId);
    if (idx < 0) return false;

    final record = _debts[idx];
    final repIdx = record.repayments.indexWhere((r) => r.id == repaymentId);
    if (repIdx < 0) return false;

    final removedRep = record.repayments[repIdx];
    final updatedRepayments = List<RepaymentRecord>.from(record.repayments)
      ..removeAt(repIdx);

    final syncedRecord = record.copyWith(
      repayments: updatedRepayments,
      updatedAt: DateTime.now(),
    );
    _debts[idx] = syncedRecord;

    final repTxId = 'tx_rep_$repaymentId';
    final txIdx = _transactions.indexWhere((t) => t.id == repTxId);
    if (txIdx >= 0) {
      final tx = _transactions.removeAt(txIdx);
      if (tx.isCashOutflow) _balance += tx.amount;
      if (tx.isCashInflow) _balance -= tx.amount;
      SyncService.instance.deleteTransactionRemote(repTxId);
    } else {
      if (record.type == DebtType.lent) {
        _balance -= removedRep.amount;
      } else {
        _balance += removedRep.amount;
      }
    }

    notifyListeners();
    await saveDebtsToStorage();
    await saveTransactionsToStorage();
    SyncService.instance.syncDebt(syncedRecord);
    return true;
  }


  // ─── Categories State & Persistence ────────────────────────────────────────
  static List<CategoryItem> get defaultCategories => [
    // Default Expense
    CategoryItem(
      id: 'cat_food',
      name: 'Food & Drinks',
      isExpense: true,
      isCustom: false,
      icon: Icons.restaurant_rounded,
      color: AppTheme.accentPink,
    ),
    CategoryItem(
      id: 'cat_transport',
      name: 'Transport',
      isExpense: true,
      isCustom: false,
      icon: Icons.directions_car_rounded,
      color: AppTheme.accentCyan,
    ),
    CategoryItem(
      id: 'cat_shopping',
      name: 'Shopping',
      isExpense: true,
      isCustom: false,
      icon: Icons.shopping_bag_rounded,
      color: AppTheme.accentPurple,
    ),
    CategoryItem(
      id: 'cat_bills',
      name: 'Bills & Utilities',
      isExpense: true,
      isCustom: false,
      icon: Icons.receipt_long_rounded,
      color: AppTheme.accentOrange,
    ),
    CategoryItem(
      id: 'cat_ent',
      name: 'Entertainment',
      isExpense: true,
      isCustom: false,
      icon: Icons.sports_esports_rounded,
      color: AppTheme.accentBlue,
    ),
    CategoryItem(
      id: 'cat_groc',
      name: 'Groceries',
      isExpense: true,
      isCustom: false,
      icon: Icons.local_grocery_store_rounded,
      color: const Color(0xFF10B981),
    ),
    CategoryItem(
      id: 'cat_health',
      name: 'Health & Care',
      isExpense: true,
      isCustom: false,
      icon: Icons.medical_services_rounded,
      color: const Color(0xFFEF4444),
    ),
    CategoryItem(
      id: 'cat_others',
      name: 'Others',
      isExpense: true,
      isCustom: false,
      icon: Icons.more_horiz_rounded,
      color: AppTheme.textGrey,
    ),
    // Default Income
    CategoryItem(
      id: 'cat_salary',
      name: 'Salary',
      isExpense: false,
      isCustom: false,
      icon: Icons.account_balance_wallet_rounded,
      color: AppTheme.primaryMint,
    ),
    CategoryItem(
      id: 'cat_freelance',
      name: 'Freelance',
      isExpense: false,
      isCustom: false,
      icon: Icons.laptop_mac_rounded,
      color: AppTheme.accentCyan,
    ),
    CategoryItem(
      id: 'cat_invest',
      name: 'Investments',
      isExpense: false,
      isCustom: false,
      icon: Icons.trending_up_rounded,
      color: AppTheme.accentPurple,
    ),
    CategoryItem(
      id: 'cat_gift',
      name: 'Gift / Bonus',
      isExpense: false,
      isCustom: false,
      icon: Icons.card_giftcard_rounded,
      color: AppTheme.accentOrange,
    ),
  ];

  late final List<CategoryItem> _customCategories = List.from(defaultCategories);
  final Map<String, CategoryItem> _deletedCategoryTombstones = {};

  void _resetCategoriesToDefaults() {
    _customCategories.clear();
    _customCategories.addAll(defaultCategories);
    _deletedCategoryTombstones.clear();
  }

  List<CategoryItem> get customCategories => List.unmodifiable(_customCategories);

  /// Resolves the canonical [CategoryItem] (for live icon, color, and display
  /// name) from active [customCategories], then deleted-category tombstones,
  /// falling back to supplied [fallbackIcon]/[fallbackColor] or built-in maps.
  CategoryItem resolveCategoryVisual(
    String categoryName, {
    bool? isExpense,
    IconData? fallbackIcon,
    Color? fallbackColor,
  }) {
    final norm = Budget.normalizeCategory(categoryName);
    CategoryItem? nameFallback;
    for (final c in _customCategories) {
      if (Budget.normalizeCategory(c.name) == norm) {
        if (isExpense == null || c.isExpense == isExpense) {
          return c;
        }
        nameFallback ??= c;
      }
    }
    if (nameFallback != null) return nameFallback;

    for (final c in _deletedCategoryTombstones.values) {
      if (Budget.normalizeCategory(c.name) == norm) {
        if (isExpense == null || c.isExpense == isExpense) {
          return c;
        }
        nameFallback ??= c;
      }
    }
    if (nameFallback != null) return nameFallback;

    return CategoryItem(
      id: 'cat_resolved_${norm.replaceAll(' ', '_')}',
      name: categoryName.trim().isEmpty ? 'Others' : categoryName.trim(),
      isExpense: isExpense ?? true,
      isCustom: false,
      icon: fallbackIcon ?? Transaction.iconForCategory(categoryName),
      color: fallbackColor ?? Transaction.colorForCategory(categoryName),
    );
  }

  Future<File?> _getCategoriesFile() async {
    try {
      final dir = await _getAppStorageDirectory();
      if (dir == null) return null;

      if (_userUid.isNotEmpty) {
        final userFile = File('${dir.path}/spentee_categories_$_userUid.json');
        if (await userFile.exists()) {
          return userFile;
        }
        final legacyFile = File('${dir.path}/spentee_categories.json');
        if (await legacyFile.exists() && _legacyUserUids.contains(_userUid)) {
          return legacyFile;
        }
        return userFile;
      }

      final guestFile = File('${dir.path}/spentee_categories_guest.json');
      return guestFile;
    } catch (e) {
      debugPrint('Categories storage lookup error: $e');
      return null;
    }
  }

  Future<void> saveCategoriesToStorage() async {
    try {
      final file = await _getCategoriesFile();
      if (file == null) return;
      final data = [
        ..._customCategories.map((c) => c.toJson()),
        ..._deletedCategoryTombstones.values.map((c) => c.toJson()),
      ];
      await file.writeAsString(jsonEncode(data));
    } catch (e) {
      debugPrint('Error saving categories to storage: $e');
    }
  }

  Future<void> loadCategoriesFromStorage() async {
    try {
      // 1. Reset in-memory categories to defaults first to avoid cross-session contamination
      _resetCategoriesToDefaults();

      final file = await _getCategoriesFile();
      if (file != null && await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final data = jsonDecode(content);
          if (data is List) {
            final loaded = <CategoryItem>[];
            for (final item in data) {
              if (item is Map<String, dynamic>) {
                final cat = CategoryItem.fromJson(item);
                if (!cat.isCustom) {
                  if (!cat.isDeleted) {
                    loaded.add(cat);
                  }
                } else {
                  final belongsToUser = _userUid.isEmpty
                      ? (cat.userId == null || cat.userId!.startsWith('local_'))
                      : (cat.userId == null || cat.userId == _userUid);
                  if (!belongsToUser) continue;

                  final scopedCat = (_userUid.isNotEmpty && cat.userId == null)
                      ? cat.copyWith(userId: _userUid)
                      : cat;
                  if (scopedCat.isDeleted) {
                    _deletedCategoryTombstones[scopedCat.id] = scopedCat;
                  } else {
                    loaded.add(scopedCat);
                  }
                }
              }
            }
            if (loaded.isNotEmpty) {
              final loadedMap = <String, CategoryItem>{for (final c in loaded) c.id: c};
              final merged = <CategoryItem>[];
              for (final def in defaultCategories) {
                if (loadedMap.containsKey(def.id)) {
                  merged.add(loadedMap.remove(def.id)!);
                } else {
                  merged.add(def);
                }
              }
              merged.addAll(loadedMap.values);
              _customCategories.clear();
              _customCategories.addAll(merged);
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error loading categories from storage: $e');
    }
  }

  Future<void> addCustomCategory(CategoryItem cat) async {
    final trimmedName = cat.name.trim();
    if (trimmedName.length < 2) return;
    // Avoid duplicate names (case-insensitive) for the same transaction type
    final exists = _customCategories.any(
      (c) =>
          c.name.toLowerCase().trim() == trimmedName.toLowerCase() &&
          c.isExpense == cat.isExpense,
    );
    if (exists) return;

    final targetUserId = _userUid.isNotEmpty ? _userUid : cat.userId;
    final syncedCat = cat.copyWith(
      id: cat.id.isEmpty ? 'cat_${_nowProvider().millisecondsSinceEpoch}' : cat.id,
      name: trimmedName,
      userId: targetUserId,
      updatedAt: _nowProvider(),
      isDeleted: false,
    );
    _deletedCategoryTombstones.remove(syncedCat.id);
    _customCategories.add(syncedCat);
    notifyListeners();
    await saveCategoriesToStorage();
    if (_userUid.isNotEmpty && !_userUid.startsWith('local_')) {
      SyncService.instance.syncCategory(syncedCat);
    }
  }

  /// Updates an existing custom category's name, icon, and/or accent color,
  /// safely propagating changes to matching transactions (without losing fields)
  /// and current/historical monthly budgets.
  Future<bool> updateCategory({
    required String id,
    String? name,
    IconData? icon,
    Color? color,
  }) async {
    final idx = _customCategories.indexWhere((c) => c.id == id);
    if (idx < 0) return false;

    final existing = _customCategories[idx];
    final oldName = existing.name;
    final trimmedNewName = (name ?? oldName).trim();
    if (trimmedNewName.length < 2) return false;

    final normNew = Budget.normalizeCategory(trimmedNewName);
    final normOld = Budget.normalizeCategory(oldName);

    // Block renaming into a duplicate name of the same transaction type
    final isDuplicate = _customCategories.any(
      (c) =>
          c.id != id &&
          c.isExpense == existing.isExpense &&
          Budget.normalizeCategory(c.name) == normNew,
    );
    if (isDuplicate) return false;

    final now = _nowProvider();
    final syncedCat = existing.copyWith(
      name: trimmedNewName,
      icon: icon ?? existing.icon,
      color: color ?? existing.color,
      updatedAt: now,
      userId: _userUid.isNotEmpty ? _userUid : existing.userId,
    );
    _customCategories[idx] = syncedCat;

    // Update historical transactions matching this category & type safely via copyWith
    bool txsUpdated = false;
    final updatedTxsToSync = <Transaction>[];
    for (int i = 0; i < _transactions.length; i++) {
      final tx = _transactions[i];
      final matchesType = existing.isExpense
          ? tx.type == TransactionType.expense
          : tx.type == TransactionType.income;
      if (matchesType && Budget.normalizeCategory(tx.category) == normOld) {
        final titleWasCategoryDerived = tx.title.trim().isEmpty ||
            Budget.normalizeCategory(tx.title) == normOld;
        final updatedTx = tx.copyWith(
          title: titleWasCategoryDerived ? trimmedNewName : tx.title,
          category: trimmedNewName,
          icon: syncedCat.icon,
          categoryColor: syncedCat.color,
          updatedAt: now,
        );
        _transactions[i] = updatedTx;
        updatedTxsToSync.add(updatedTx);
        txsUpdated = true;
      }
    }

    // Update matching current & historical expense budgets so spent totals stay accurate
    bool budgetsUpdated = false;
    bool cyclesUpdated = false;
    final updatedBudgetsToSync = <Budget>[];
    final deletedBudgetIds = <String>[];
    if (existing.isExpense && normOld != normNew) {
      for (int i = 0; i < _budgets.length; i++) {
        final b = _budgets[i];
        if (!b.isDeleted && Budget.normalizeCategory(b.category) == normOld) {
          final collisionIdx = _budgets.indexWhere(
            (other) =>
                other.id != b.id &&
                !other.isDeleted &&
                other.year == b.year &&
                other.month == b.month &&
                Budget.normalizeCategory(other.category) == normNew,
          );
          if (collisionIdx >= 0) {
            final targetBudget = _budgets[collisionIdx];
            final mergedLimit = targetBudget.limitAmount + b.limitAmount;
            final safeLimit = mergedLimit > AmountValidation.maxAmount
                ? (targetBudget.limitAmount > AmountValidation.maxAmount
                    ? targetBudget.limitAmount
                    : AmountValidation.maxAmount)
                : mergedLimit;
            final merged = targetBudget.copyWith(
              limitAmount: safeLimit,
              updatedAt: now,
            );
            _budgets[collisionIdx] = merged;
            updatedBudgetsToSync.add(merged);
            deletedBudgetIds.add(b.id);
            _budgets[i] = b.copyWith(isDeleted: true, updatedAt: now);
          } else {
            final updatedBudget = b.copyWith(
              category: trimmedNewName,
              updatedAt: now,
            );
            _budgets[i] = updatedBudget;
            updatedBudgetsToSync.add(updatedBudget);
          }
          if (_initializedBudgetMonths.add(Budget.monthKey(b.year, b.month))) {
            cyclesUpdated = true;
          }
          budgetsUpdated = true;
        }
      }
      if (deletedBudgetIds.isNotEmpty) {
        _budgets.removeWhere((b) => deletedBudgetIds.contains(b.id));
      }
      _deduplicateBudgets();
    }

    refreshRoast();
    if (budgetsUpdated) {
      rescheduleNotifications();
    }
    notifyListeners();

    await saveCategoriesToStorage();
    if (syncedCat.isCustom &&
        (_userUid.isEmpty || !_userUid.startsWith('local_'))) {
      SyncService.instance.syncCategory(syncedCat);
    }
    if (txsUpdated) {
      await saveTransactionsToStorage();
      if (_userUid.isNotEmpty && !_userUid.startsWith('local_')) {
        SyncService.instance.syncAllTransactions(updatedTxsToSync);
      }
    }
    if (cyclesUpdated) {
      await saveBudgetCyclesToStorage();
    }
    if (budgetsUpdated) {
      await saveBudgetsToStorage();
      for (final b in updatedBudgetsToSync) {
        SyncService.instance.syncBudget(b);
      }
      for (final delId in deletedBudgetIds) {
        SyncService.instance.deleteBudgetRemote(delId);
      }
    }
    return true;
  }

  Future<bool> renameCategory(String id, String newName) {
    return updateCategory(id: id, name: newName);
  }

  /// Deletes a custom category from pickers for new entries while safely
  /// preserving historical transactions (category, title, icon, color) and
  /// historical monthly budget calculations.
  Future<void> deleteCategory(String id) async {
    final idx = _customCategories.indexWhere((c) => c.id == id && c.isCustom);
    if (idx < 0) return;

    final removed = _customCategories.removeAt(idx);
    final now = _nowProvider();
    _deletedCategoryTombstones[removed.id] = removed.copyWith(
      isDeleted: true,
      updatedAt: now,
      userId: _userUid.isNotEmpty ? _userUid : removed.userId,
    );

    notifyListeners();
    await saveCategoriesToStorage();
    SyncService.instance.deleteCategoryRemote(id);
  }

  // Dynamic Roasts State
  RoastIntensity _roastIntensity = RoastIntensity.savage;
  RoastIntensity get roastIntensity => _roastIntensity;

  void setRoastIntensity(RoastIntensity intensity) {
    if (_roastIntensity != intensity) {
      _roastIntensity = intensity;
      _roastCycleIndex = 0;
      if (_userUid.isNotEmpty) {
        _saveUserPrefsToProfile(_userUid);
      }
      refreshRoast();
      rescheduleNotifications();
      notifyListeners();
      saveToStorage();
    }
  }

  RoastItem? _cachedRoast;
  int _roastCycleIndex = 0;
  final List<String> _recentRoastIds = [];
  List<String> get recentRoastIds => List.unmodifiable(_recentRoastIds);

  void _recordRecentRoastId(String? id) {
    if (!_isAuthenticated || id == null || id.isEmpty || id == 'r_onboarding') {
      return;
    }
    _recentRoastIds.remove(id);
    _recentRoastIds.add(id);
    if (_recentRoastIds.length > 20) {
      _recentRoastIds.removeAt(0);
    }
    if (_userUid.isNotEmpty) {
      _saveUserPrefsToProfile(_userUid);
    }
    saveToStorage();
  }

  RoastItem get currentRoast {
    if (_cachedRoast == null ||
        _cachedRoast!.intensity != _roastIntensity ||
        (_cachedRoast!.language.isNotEmpty &&
            RoastLibrary.normalizeLanguage(_cachedRoast!.language) !=
                RoastLibrary.normalizeLanguage(_selectedLanguage))) {
      _cachedRoast = DynamicRoastEngine.generateRoast(
        transactions: _transactions,
        budgets: _budgets,
        savingsGoals: _savingsGoals,
        intensity: _roastIntensity,
        language: _selectedLanguage,
        currencySymbol: currencySymbol,
        recentRoastIds: _recentRoastIds,
        referenceDate: _nowProvider(),
      );
      _recordRecentRoastId(_cachedRoast?.id);
    }
    return _cachedRoast!;
  }

  void refreshRoast() {
    _cachedRoast = DynamicRoastEngine.generateRoast(
      transactions: _transactions,
      budgets: _budgets,
      savingsGoals: _savingsGoals,
      intensity: _roastIntensity,
      previousRoastText: _cachedRoast?.text,
      previousRoastId: _cachedRoast?.id,
      language: _selectedLanguage,
      currencySymbol: currencySymbol,
      recentRoastIds: _recentRoastIds,
      referenceDate: _nowProvider(),
    );
    _recordRecentRoastId(_cachedRoast?.id);
    notifyListeners();
  }

  void nextRoast() {
    final matching = DynamicRoastEngine.getMatchingRoasts(
      transactions: _transactions,
      budgets: _budgets,
      savingsGoals: _savingsGoals,
      intensity: _roastIntensity,
      language: _selectedLanguage,
      currencySymbol: currencySymbol,
      referenceDate: _nowProvider(),
    );
    if (matching.isNotEmpty) {
      int nextIdx = (_roastCycleIndex + 1) % matching.length;
      if (matching.length > 1 && _cachedRoast != null) {
        for (int step = 1; step <= matching.length; step++) {
          final candidateIdx = (_roastCycleIndex + step) % matching.length;
          final candidate = matching[candidateIdx];
          final sameId =
              candidate.id.isNotEmpty && candidate.id == _cachedRoast!.id;
          final sameText = candidate.text.trim().toLowerCase() ==
              _cachedRoast!.text.trim().toLowerCase();
          if (!sameId && !sameText) {
            nextIdx = candidateIdx;
            break;
          }
        }
      }
      _roastCycleIndex = nextIdx;
      _cachedRoast = matching[_roastCycleIndex];
      _recordRecentRoastId(_cachedRoast?.id);
    } else {
      _cachedRoast = RoastLibrary.getOnboardingRoast(_selectedLanguage, intensity: _roastIntensity);
    }
    notifyListeners();
  }

  // AI Chat Messages & Session Management
  final List<ChatMessage> _chatMessages = [];
  List<ChatMessage> get chatMessages => List.unmodifiable(_chatMessages);

  bool _isAiResponding = false;
  bool get isAiResponding => _isAiResponding;

  void _resetAiAndConsentState() {
    _syncRescheduleTimer?.cancel();
    _syncRescheduleTimer = null;
    _chatMessages.clear();
    _chatHistorySessions.clear();
    _pendingConsentQuery = null;
    _isAiResponding = false;
    _userConsentedToDataAnalysis = false;
    _currentSessionId = 'session_${DateTime.now().millisecondsSinceEpoch}';
  }

  bool _userConsentedToDataAnalysis = false;
  bool get userConsentedToDataAnalysis => _userConsentedToDataAnalysis;

  String? _pendingConsentQuery;
  String? get pendingConsentQuery => _pendingConsentQuery;

  void setConsentForAnalysis(bool consented) {
    _userConsentedToDataAnalysis = consented;
    if (!consented) {
      _pendingConsentQuery = null;
    }
    if (_userUid.isNotEmpty) {
      final existing = _userProfiles[_userUid] is Map
          ? Map<String, dynamic>.from(_userProfiles[_userUid])
          : <String, dynamic>{};
      existing['userConsentedToDataAnalysis'] = consented;
      _userProfiles[_userUid] = existing;
    }
    notifyListeners();
    saveToStorage();
  }

  Future<void> grantConsentAndReanalyze() async {
    final retryQuery = _pendingConsentQuery;
    _pendingConsentQuery = null;
    setConsentForAnalysis(true);
    await sendUserChatMessage(
      (retryQuery != null && retryQuery.trim().isNotEmpty)
          ? retryQuery
          : 'Review my spending this month',
    );
  }

  String _currentSessionId = 'session_${DateTime.now().millisecondsSinceEpoch}';
  String get currentSessionId => _currentSessionId;

  List<ChatSession> _chatHistorySessions = [];
  List<ChatSession> get chatHistorySessions =>
      List.unmodifiable(_chatHistorySessions);

  Future<void> loadChatSessionsFromDisk() async {
    final sessions = await AiChatService.instance.loadSessions(uid: _userUid);
    _chatHistorySessions = sessions;
    notifyListeners();
  }

  Future<void> saveCurrentSessionToDisk() async {
    if (_chatMessages.isEmpty) return;

    // Use first user message as session title
    String title = 'Financial Conversation';
    for (final m in _chatMessages) {
      if (m.isUser && m.text.isNotEmpty) {
        title = m.text.length > 32 ? '${m.text.substring(0, 32)}...' : m.text;
        break;
      }
    }

    final session = ChatSession(
      id: _currentSessionId,
      title: title,
      createdAt: _chatMessages.first.timestamp,
      updatedAt: DateTime.now(),
      messages: List.from(_chatMessages),
    );

    final index = _chatHistorySessions.indexWhere((s) => s.id == _currentSessionId);
    if (index >= 0) {
      _chatHistorySessions[index] = session;
    } else {
      _chatHistorySessions.insert(0, session);
    }

    await AiChatService.instance.saveSessions(
      _chatHistorySessions,
      uid: _userUid,
    );
    notifyListeners();
  }

  Future<void> sendUserChatMessage(String userQuery, {String? attachment}) async {
    final trimmed = userQuery.trim();
    if (trimmed.isEmpty && attachment == null) return;
    if (_isAiResponding) return;

    final userMsg = ChatMessage(
      id: 'user_${DateTime.now().millisecondsSinceEpoch}',
      text: trimmed,
      isUser: true,
      timestamp: DateTime.now(),
      attachmentName: attachment,
    );

    _chatMessages.add(userMsg);
    _isAiResponding = true;
    notifyListeners();

    try {
      final aiMsg = await AiChatService.instance.generateResponse(
        query: trimmed,
        transactions: _transactions,
        budgets: _budgets,
        savingsGoals: _savingsGoals,
        debts: _debts,
        availableBalance: _balance,
        recentRoastIds: _recentRoastIds,
        language: _selectedLanguage,
        roastIntensity: _roastIntensity,
        onRoastGenerated: _recordRecentRoastId,
        referenceDate: _nowProvider(),
        userConsentedToDataAnalysis: _userConsentedToDataAnalysis,
        userMascot: _selectedMascot,
        conversationHistory: _chatMessages,
        currency: selectedCurrency,
      );
      if ((aiMsg.actionButtons ?? const [])
          .contains('Grant Permission & Analyze')) {
        _pendingConsentQuery = trimmed;
      }
      _chatMessages.add(aiMsg);
    } catch (e) {
      _chatMessages.add(
        ChatMessage(
          id: 'err_${DateTime.now().millisecondsSinceEpoch}',
          text:
              '⚠️ Unable to process request. Please check connection and retry.',
          isUser: false,
          timestamp: DateTime.now(),
          isError: true,
        ),
      );
    } finally {
      _isAiResponding = false;
      notifyListeners();
      await saveCurrentSessionToDisk();
    }
  }

  void toggleMessageHelpful(String messageId) {
    final idx = _chatMessages.indexWhere((m) => m.id == messageId);
    if (idx != -1) {
      final current = _chatMessages[idx];
      final newHelpful = !(current.isHelpful ?? false);
      _chatMessages[idx] = current.copyWith(
        isHelpful: newHelpful,
        isUnhelpful: false,
      );
      notifyListeners();
      saveCurrentSessionToDisk();
    }
  }

  void toggleMessageUnhelpful(String messageId) {
    final idx = _chatMessages.indexWhere((m) => m.id == messageId);
    if (idx != -1) {
      final current = _chatMessages[idx];
      final newUnhelpful = !(current.isUnhelpful ?? false);
      _chatMessages[idx] = current.copyWith(
        isUnhelpful: newUnhelpful,
        isHelpful: false,
      );
      notifyListeners();
      saveCurrentSessionToDisk();
    }
  }

  Future<void> regenerateLastResponse() async {
    if (_isAiResponding) return;
    String? lastUserQuery;
    for (int i = _chatMessages.length - 1; i >= 0; i--) {
      if (_chatMessages[i].isUser) {
        lastUserQuery = _chatMessages[i].text;
        break;
      }
    }
    if (lastUserQuery == null) return;

    // Remove last AI message if present
    if (_chatMessages.isNotEmpty && !_chatMessages.last.isUser) {
      _chatMessages.removeLast();
    }

    _isAiResponding = true;
    notifyListeners();

    try {
      final aiMsg = await AiChatService.instance.generateResponse(
        query: lastUserQuery,
        transactions: _transactions,
        budgets: _budgets,
        savingsGoals: _savingsGoals,
        debts: _debts,
        availableBalance: _balance,
        recentRoastIds: _recentRoastIds,
        language: _selectedLanguage,
        roastIntensity: _roastIntensity,
        onRoastGenerated: _recordRecentRoastId,
        referenceDate: _nowProvider(),
        userConsentedToDataAnalysis: _userConsentedToDataAnalysis,
        userMascot: _selectedMascot,
        conversationHistory: _chatMessages,
        currency: selectedCurrency,
      );
      _chatMessages.add(aiMsg);
    } catch (e) {
      _chatMessages.add(
        ChatMessage(
          id: 'err_${DateTime.now().millisecondsSinceEpoch}',
          text: '⚠️ Regeneration failed. Tap to retry.',
          isUser: false,
          timestamp: DateTime.now(),
          isError: true,
        ),
      );
    } finally {
      _isAiResponding = false;
      notifyListeners();
      await saveCurrentSessionToDisk();
    }
  }

  void startNewChat() {
    _currentSessionId = 'session_${DateTime.now().millisecondsSinceEpoch}';
    _chatMessages.clear();
    _isAiResponding = false;
    notifyListeners();
  }

  void loadSession(ChatSession session) {
    _currentSessionId = session.id;
    _chatMessages.clear();
    _chatMessages.addAll(session.messages);
    _isAiResponding = false;
    notifyListeners();
  }

  Future<void> deleteChatSession(String sessionId) async {
    _chatHistorySessions.removeWhere((s) => s.id == sessionId);
    await AiChatService.instance.saveSessions(
      _chatHistorySessions,
      uid: _userUid,
    );
    if (_currentSessionId == sessionId) {
      startNewChat();
    }
    notifyListeners();
  }

  Future<void> clearAllChatHistory() async {
    _chatHistorySessions.clear();
    await AiChatService.instance.saveSessions([], uid: _userUid);
    startNewChat();
  }

  // Leaderboard data
  final List<LeaderboardEntry> dailyLeaderboard = const [
    LeaderboardEntry(rank: 1, username: 'MoneyMaster', time: '00:28', avatarPath: 'Assets/extracted/avatar_win.png', medalColor: AppTheme.accentYellow),
    LeaderboardEntry(rank: 2, username: 'PuzzlePro', time: '00:31', avatarPath: 'Assets/extracted/avatar_happy.png', medalColor: Color(0xFFC0C0C0)),
    LeaderboardEntry(rank: 3, username: 'BrainyBuddy', time: '00:33', avatarPath: 'Assets/extracted/avatar_think.png', medalColor: Color(0xFFCD7F32)),
    LeaderboardEntry(rank: 4, username: 'SmartSpender', time: '00:36', avatarPath: 'Assets/extracted/avatar_chill.png'),
    LeaderboardEntry(rank: 5, username: 'GameGuru', time: '00:39', avatarPath: 'Assets/extracted/avatar_roast.png'),
    LeaderboardEntry(rank: 6, username: 'You', time: '00:42', avatarPath: 'Assets/extracted/mascot_main.png', isCurrentUser: true),
    LeaderboardEntry(rank: 7, username: 'CashNinja', time: '00:45', avatarPath: 'Assets/extracted/avatar_ai.png'),
    LeaderboardEntry(rank: 8, username: 'MindMaster', time: '00:47', avatarPath: 'Assets/extracted/avatar_happy.png'),
  ];

  final List<LeaderboardEntry> weeklyLeaderboard = const [
    LeaderboardEntry(rank: 1, username: 'SaverQueen', time: '00:24', avatarPath: 'Assets/extracted/female_main.png', medalColor: AppTheme.accentYellow),
    LeaderboardEntry(rank: 2, username: 'MoneyMaster', time: '00:27', avatarPath: 'Assets/extracted/avatar_win.png', medalColor: Color(0xFFC0C0C0)),
    LeaderboardEntry(rank: 3, username: 'PuzzlePro', time: '00:29', avatarPath: 'Assets/extracted/avatar_happy.png', medalColor: Color(0xFFCD7F32)),
    LeaderboardEntry(rank: 4, username: 'You', time: '00:34', avatarPath: 'Assets/extracted/mascot_main.png', isCurrentUser: true),
    LeaderboardEntry(rank: 5, username: 'BrainyBuddy', time: '00:35', avatarPath: 'Assets/extracted/avatar_think.png'),
    LeaderboardEntry(rank: 6, username: 'CashNinja', time: '00:38', avatarPath: 'Assets/extracted/avatar_ai.png'),
  ];
}

/// An InheritedNotifier providing AppState down the Flutter widget tree.
class AppStateScope extends InheritedNotifier<AppState> {
  const AppStateScope({
    super.key,
    required AppState state,
    required super.child,
  }) : super(notifier: state);

  static AppState of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppStateScope>()!.notifier!;
  }

  static AppState? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppStateScope>()?.notifier;
  }
}
