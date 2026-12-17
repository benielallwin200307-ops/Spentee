import 'dart:math';
import '../models/budget.dart';
import '../models/roast.dart';
import '../models/savings_goal.dart';
import '../models/transaction.dart';
import 'financial_calculator.dart';
import 'notification_history_store.dart';
import 'notification_insights_engine.dart';
import 'roast_library.dart';
import 'sensitive_spending_classifier.dart';
import '../utils/app_currency.dart';

/// Computed financial intelligence metrics used to power personalized, rule-based roasts.
class RoastCalculationData {
  final double todayExpense;
  final double thisWeekExpense;
  final double prevWeekExpense;
  final double thisMonthExpense;
  final double prevMonthExpense;
  final double thisMonthIncome;
  final double totalRefunds;

  final Map<String, double> categorySumsMonth;
  final Map<String, double> categorySumsWeek;
  final Map<String, double> categorySumsToday;

  final String topCategoryMonth;
  final double topCategoryMonthAmount;
  final double topCategoryMonthRatio;

  final String topCategoryWeek;
  final double topCategoryWeekAmount;
  final double topCategoryWeekRatio;

  final int smallPurchasesCount;
  final double smallPurchasesAmount;
  final double largestImpulseAmount;

  final Budget? overrunBudget;
  final double overrunRatio;
  final double overrunExcessRatio;
  final double overrunAmount;

  double get overrunExcessPercent => overrunExcessRatio * 100.0;

  final Budget? nearLimitBudget;
  final double nearLimitRatio;
  final double nearLimitRemaining;

  final double totalBudgetRemaining;
  final bool hasBudgets;
  final bool allBudgetsRespected;

  final bool hasGoalReached;
  final int totalTransactionCount;
  final int activeTransactionCount;
  final int validExpenseCount;
  final double allTimeIncome;

  const RoastCalculationData({
    required this.todayExpense,
    required this.thisWeekExpense,
    required this.prevWeekExpense,
    required this.thisMonthExpense,
    required this.prevMonthExpense,
    required this.thisMonthIncome,
    required this.totalRefunds,
    required this.categorySumsMonth,
    required this.categorySumsWeek,
    required this.categorySumsToday,
    required this.topCategoryMonth,
    required this.topCategoryMonthAmount,
    required this.topCategoryMonthRatio,
    required this.topCategoryWeek,
    required this.topCategoryWeekAmount,
    required this.topCategoryWeekRatio,
    required this.smallPurchasesCount,
    required this.smallPurchasesAmount,
    required this.largestImpulseAmount,
    this.overrunBudget,
    this.overrunRatio = 0.0,
    this.overrunExcessRatio = 0.0,
    this.overrunAmount = 0.0,
    this.nearLimitBudget,
    this.nearLimitRatio = 0.0,
    this.nearLimitRemaining = 0.0,
    required this.totalBudgetRemaining,
    required this.hasBudgets,
    required this.allBudgetsRespected,
    required this.hasGoalReached,
    required this.totalTransactionCount,
    this.activeTransactionCount = 0,
    required this.validExpenseCount,
    this.allTimeIncome = 0.0,
  });

  /// Formats currency with commas and proper precision (e.g. ₹3,200).
  static String formatCurrency(double amount, {String? symbol}) {
    final active = AppCurrencies.activeCurrency;
    final effectiveSymbol = symbol ?? active.symbol;
    return AppCurrencies.formatAmount(
      amount,
      currency: effectiveSymbol == active.symbol ? active : null,
      symbolOverride: effectiveSymbol,
    );
  }

  /// Identifies transfer transactions that must NOT be counted as expenses or income.
  static bool isTransfer(Transaction tx) => FinancialCalculator.isTransfer(tx);

  /// Checks if a transaction is a refund or reimbursement.
  static bool isRefund(Transaction tx) => FinancialCalculator.isRefund(tx);

  /// Checks if a transaction is money lent out (an asset, not a consumption expense).
  static bool isMoneyLent(Transaction tx) => FinancialCalculator.isMoneyLent(tx);

  /// Checks if a transaction is money borrowed (a liability, not earned income).
  static bool isMoneyBorrowed(Transaction tx) =>
      FinancialCalculator.isMoneyBorrowed(tx);

  /// Checks if an entry is a repayment for lent/borrowed money.
  static bool isRepayment(Transaction tx) => FinancialCalculator.isRepayment(tx);

  /// Deterministically computes all financial situation metrics from transactions
  /// using the shared [FinancialCalculator] rules.
  static RoastCalculationData compute({
    required List<Transaction> transactions,
    List<Budget> budgets = const [],
    List<SavingsGoal> savingsGoals = const [],
    DateTime? referenceDate,
  }) {
    final now = referenceDate ?? DateTime.now();
    final currentYear = now.year;
    final currentMonth = now.month;
    final prevMonth = currentMonth == 1 ? 12 : currentMonth - 1;
    final prevYear = currentMonth == 1 ? currentYear - 1 : currentYear;

    final todayStart = DateTime(now.year, now.month, now.day);
    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
    final thisWeekStart = todayStart.subtract(const Duration(days: 6));
    final prevWeekStart = todayStart.subtract(const Duration(days: 13));
    final prevWeekEnd =
        thisWeekStart.subtract(const Duration(milliseconds: 1));

    final todayCalc = FinancialCalculator.forDay(transactions, now);
    final thisWeekCalc = FinancialCalculator.compute(
      transactions: transactions,
      startDate: thisWeekStart,
      endDate: todayEnd,
    );
    final prevWeekCalc = FinancialCalculator.compute(
      transactions: transactions,
      startDate: prevWeekStart,
      endDate: prevWeekEnd,
    );
    final thisMonthCalc =
        FinancialCalculator.forMonth(transactions, currentYear, currentMonth);
    final prevMonthCalc =
        FinancialCalculator.forMonth(transactions, prevYear, prevMonth);
    final allCalc = FinancialCalculator.compute(transactions: transactions);

    final double todayExpense = todayCalc.totalExpense;
    final double thisWeekExpense = thisWeekCalc.totalExpense;
    final double prevWeekExpense = prevWeekCalc.totalExpense;
    final double thisMonthExpense = thisMonthCalc.totalExpense;
    final double prevMonthExpense = prevMonthCalc.totalExpense;
    final double thisMonthIncome = thisMonthCalc.totalIncome;
    final double totalRefunds = thisMonthCalc.totalRefunds;

    final categorySumsMonth =
        Map<String, double>.from(thisMonthCalc.categoryExpenses);
    final categorySumsWeek =
        Map<String, double>.from(thisWeekCalc.categoryExpenses);
    final categorySumsToday =
        Map<String, double>.from(todayCalc.categoryExpenses);

    // Build normalized lookup so budget checks stay reconciled with refunds.
    final Map<String, double> normMonthCategorySums = {};
    categorySumsMonth.forEach((cat, amt) {
      final norm = Budget.normalizeCategory(cat);
      normMonthCategorySums[norm] = (normMonthCategorySums[norm] ?? 0.0) + amt;
    });

    double netBudgetSpentForMonth(Budget b) {
      if (thisMonthExpense <= 0.000001) return 0.0;
      return normMonthCategorySums[Budget.normalizeCategory(b.category)] ?? 0.0;
    }

    int smallPurchasesCount = 0;
    double smallPurchasesAmount = 0.0;
    double largestImpulse = 0.0;

    for (final tx in transactions) {
      if (!FinancialCalculator.isConsumptionExpense(tx)) continue;
      if (SensitiveSpendingClassifier.isSensitiveCategory(
        tx.category,
        transactions: [tx],
      )) {
        continue;
      }
      if (tx.date.year == currentYear && tx.date.month == currentMonth) {
        if (tx.amount <= 150) {
          smallPurchasesCount++;
          smallPurchasesAmount += tx.amount;
        }
        if (tx.amount >= 2500 && tx.amount > largestImpulse) {
          largestImpulse = tx.amount;
        }
      }
    }

    // Compute top category in month (ratio safely clamped to 0..1)
    String topCatMonth = '';
    double topCatMonthAmt = 0.0;
    categorySumsMonth.forEach((cat, amt) {
      if (amt > topCatMonthAmt) {
        topCatMonthAmt = amt;
        topCatMonth = cat;
      }
    });
    final topCatMonthRatio = thisMonthExpense > 0
        ? (topCatMonthAmt / thisMonthExpense).clamp(0.0, 1.0)
        : 0.0;

    // Compute top category in week (ratio safely clamped to 0..1)
    String topCatWeek = '';
    double topCatWeekAmt = 0.0;
    categorySumsWeek.forEach((cat, amt) {
      if (amt > topCatWeekAmt) {
        topCatWeekAmt = amt;
        topCatWeek = cat;
      }
    });
    final topCatWeekRatio = thisWeekExpense > 0
        ? (topCatWeekAmt / thisWeekExpense).clamp(0.0, 1.0)
        : 0.0;

    // Budget evaluation strictly scoped to the active calendar month & year
    final activeBudgets = budgets
        .where((b) =>
            !b.isDeleted && b.year == currentYear && b.month == currentMonth)
        .toList();

    Budget? worstOverrunBudget;
    double worstOverrunAmount = 0.0;
    double worstOverrunRatio = 0.0;
    double worstOverrunExcessRatio = 0.0;

    Budget? worstNearLimitBudget;
    double worstNearLimitRatio = 0.0;
    double worstNearLimitRemaining = 0.0;

    double totalRemainingBudget = 0.0;
    bool hasBudgetOverrun = false;

    for (final b in activeBudgets) {
      final spent = netBudgetSpentForMonth(b);
      if (b.limitAmount > 0) {
        final ratio = spent / b.limitAmount;
        if (spent > b.limitAmount) {
          hasBudgetOverrun = true;
          final diff = spent - b.limitAmount;
          if (diff > worstOverrunAmount) {
            worstOverrunAmount = diff;
            worstOverrunRatio = ratio;
            worstOverrunExcessRatio = diff / b.limitAmount;
            worstOverrunBudget = b;
          }
        } else if (ratio >= 0.8) {
          if (ratio > worstNearLimitRatio) {
            worstNearLimitRatio = ratio;
            worstNearLimitRemaining = b.limitAmount - spent;
            worstNearLimitBudget = b;
          }
        }
        totalRemainingBudget += max(0.0, b.limitAmount - spent);
      }
    }

    // Savings goals evaluation
    bool goalReached = false;
    for (final g in savingsGoals) {
      if (g.currentAmount >= g.targetAmount && g.targetAmount > 0) {
        goalReached = true;
        break;
      }
    }

    return RoastCalculationData(
      todayExpense: todayExpense,
      thisWeekExpense: thisWeekExpense,
      prevWeekExpense: prevWeekExpense,
      thisMonthExpense: thisMonthExpense,
      prevMonthExpense: prevMonthExpense,
      thisMonthIncome: thisMonthIncome,
      totalRefunds: totalRefunds,
      categorySumsMonth: categorySumsMonth,
      categorySumsWeek: categorySumsWeek,
      categorySumsToday: categorySumsToday,
      topCategoryMonth: topCatMonth,
      topCategoryMonthAmount: topCatMonthAmt,
      topCategoryMonthRatio: topCatMonthRatio,
      topCategoryWeek: topCatWeek,
      topCategoryWeekAmount: topCatWeekAmt,
      topCategoryWeekRatio: topCatWeekRatio,
      smallPurchasesCount: smallPurchasesCount,
      smallPurchasesAmount: smallPurchasesAmount,
      largestImpulseAmount: largestImpulse,
      overrunBudget: worstOverrunBudget,
      overrunRatio: worstOverrunRatio,
      overrunExcessRatio: worstOverrunExcessRatio,
      overrunAmount: worstOverrunAmount,
      nearLimitBudget: worstNearLimitBudget,
      nearLimitRatio: worstNearLimitRatio,
      nearLimitRemaining: worstNearLimitRemaining,
      totalBudgetRemaining: totalRemainingBudget,
      hasBudgets: activeBudgets.isNotEmpty,
      allBudgetsRespected: activeBudgets.isNotEmpty && !hasBudgetOverrun,
      hasGoalReached: goalReached,
      totalTransactionCount: allCalc.activeTransactionCount,
      activeTransactionCount: allCalc.activeTransactionCount,
      validExpenseCount: allCalc.validExpenseCount,
      allTimeIncome: allCalc.totalIncome,
    );
  }
}

/// Pure on-device, data-driven financial roast engine for Spentee.
/// Evaluates verified calculations for today, this week, this month, category totals,
/// budget utilisation, and period comparisons to select hilarious, personalized roasts
/// populated with real data without fabricating figures.
class DynamicRoastEngine {
  DynamicRoastEngine._();

  /// Default friendly onboarding roast when user has insufficient transaction history.
  static const String onboardingRoastText =
      "Your wallet is looking suspiciously peaceful. Add a few transactions and let's see your money story!";

  /// Returns true when the account has sufficient verified transaction context
  /// to schedule spending-aware AI roast notifications without fabricating data.
  static bool hasValidTransactionContext(
    List<Transaction> transactions, {
    DateTime? referenceDate,
  }) {
    if (transactions.isEmpty) return false;
    final allCalc = FinancialCalculator.compute(transactions: transactions);
    return allCalc.activeTransactionCount >= 3 && allCalc.validExpenseCount > 0;
  }

  /// Generates a roast intended for a scheduled notification firing at
  /// [referenceDate]. Returns `null` when transaction context is missing or
  /// insufficient so misleading notifications are never scheduled.
  static RoastItem? generateNotificationRoast({
    required List<Transaction> transactions,
    List<Budget> budgets = const [],
    List<SavingsGoal> savingsGoals = const [],
    String? previousRoastText,
    String? previousRoastId,
    List<String>? recentRoastIds,
    List<NotificationHistoryEntry> history = const [],
    NotificationRepetitionPolicy policy = NotificationRepetitionPolicy.standard,
    String language = 'English',
    String? currencySymbol,
    RoastIntensity intensity = RoastIntensity.savage,
    DateTime? referenceDate,
  }) {
    if (!hasValidTransactionContext(transactions, referenceDate: referenceDate)) {
      return null;
    }
    final now = referenceDate ?? DateTime.now();
    final canonLang = RoastLibrary.normalizeLanguage(language);
    final effectiveSymbol = currencySymbol ?? AppCurrencies.activeCurrency.symbol;

    if (history.isNotEmpty) {
      final candidates = getMatchingRoasts(
        transactions: transactions,
        budgets: budgets,
        savingsGoals: savingsGoals,
        language: canonLang,
        currencySymbol: effectiveSymbol,
        intensity: intensity,
        referenceDate: now,
      );
      if (candidates.isNotEmpty) {
        final filtered = candidates.where((r) {
          if (previousRoastId != null && r.id == previousRoastId) return false;
          if (previousRoastText != null &&
              r.text.trim().toLowerCase() ==
                  previousRoastText.trim().toLowerCase()) {
            return false;
          }
          return true;
        }).toList();
        final pool = filtered.isNotEmpty ? filtered : candidates;
        return NotificationHistoryStore.selectWithCooldown<RoastItem>(
          candidates: pool,
          kind: 'roast',
          history: history,
          referenceDate: now,
          idOf: (r) => r.id,
          themeOf: (r) => (r.situation?.name ?? r.category),
          observationOf: (r) => '${r.situation?.name ?? r.category}:${r.category}',
          policy: policy,
        );
      }
    }

    return generateRoast(
      transactions: transactions,
      budgets: budgets,
      savingsGoals: savingsGoals,
      previousRoastText: previousRoastText,
      previousRoastId: previousRoastId,
      recentRoastIds: recentRoastIds,
      language: canonLang,
      currencySymbol: effectiveSymbol,
      intensity: intensity,
      referenceDate: now,
    );
  }

  /// Selects a personalized roast based on the user's actual on-device financial behavior,
  /// selected intensity level, and selected language, applying anti-repetition guards.
  static RoastItem generateRoast({
    required List<Transaction> transactions,
    List<Budget> budgets = const [],
    List<SavingsGoal> savingsGoals = const [],
    String? previousRoastText,
    String? previousRoastId,
    List<String>? recentRoastIds,
    String language = 'English',
    String? currencySymbol,
    RoastIntensity intensity = RoastIntensity.savage,
    DateTime? referenceDate,
  }) {
    final canonLang = RoastLibrary.normalizeLanguage(language);
    final effectiveSymbol = currencySymbol ?? AppCurrencies.activeCurrency.symbol;

    final candidateRoasts = getMatchingRoasts(
      transactions: transactions,
      budgets: budgets,
      savingsGoals: savingsGoals,
      language: canonLang,
      currencySymbol: effectiveSymbol,
      intensity: intensity,
      referenceDate: referenceDate,
    );

    if (candidateRoasts.isEmpty) {
      return RoastLibrary.getOnboardingRoast(canonLang, intensity: intensity);
    }

    if (candidateRoasts.length == 1) {
      return candidateRoasts.first;
    }

    // 1. Filter out candidates matching the immediately preceding roast
    final differentFromPrevious = candidateRoasts.where((r) {
      if (previousRoastId != null && r.id == previousRoastId) return false;
      if (previousRoastText != null &&
          r.text.trim().toLowerCase() == previousRoastText.trim().toLowerCase()) {
        return false;
      }
      return true;
    }).toList();

    final pool = differentFromPrevious.isNotEmpty
        ? differentFromPrevious
        : candidateRoasts;

    // 2. Prefer roasts not present in recent history
    final history = recentRoastIds ?? const <String>[];
    final unseen = pool.where((r) => !history.contains(r.id)).toList();
    if (unseen.isNotEmpty) {
      return unseen.first;
    }

    return pool.first;
  }

  static String _localizePeriod(String canonLang, String englishPeriod) {
    if (canonLang == 'English') return englishPeriod;
    return switch (englishPeriod) {
      'today' => switch (canonLang) {
          'Tamil' => 'innaiku',
          'Hindi' => 'aaj',
          'Telugu' => 'eeroju',
          'Malayalam' => 'innu',
          'Kannada' => 'ivattu',
          _ => englishPeriod,
        },
      'this week' => switch (canonLang) {
          'Tamil' => 'indha vaaram',
          'Hindi' => 'is hafte',
          'Telugu' => 'ee vaaram',
          'Malayalam' => 'ee aazhcha',
          'Kannada' => 'ee vaara',
          _ => englishPeriod,
        },
      'this month' => switch (canonLang) {
          'Tamil' => 'indha maasam',
          'Hindi' => 'is mahine',
          'Telugu' => 'ee nela',
          'Malayalam' => 'ee maasam',
          'Kannada' => 'ee tingalu',
          _ => englishPeriod,
        },
      _ => englishPeriod,
    };
  }

  /// Returns all eligible candidate roasts in the chosen language and intensity matching the user's real data.
  static List<RoastItem> getMatchingRoasts({
    required List<Transaction> transactions,
    List<Budget> budgets = const [],
    List<SavingsGoal> savingsGoals = const [],
    String language = 'English',
    String? currencySymbol,
    RoastIntensity intensity = RoastIntensity.savage,
    DateTime? referenceDate,
  }) {
    final canonLang = RoastLibrary.normalizeLanguage(language);
    final effectiveSymbol = currencySymbol ?? AppCurrencies.activeCurrency.symbol;
    final effectiveNow = referenceDate ?? DateTime.now();
    final langStaticRoasts = RoastLibrary.getRoastsForLanguage(canonLang, intensity: intensity);
    final templates = RoastLibrary.getDataDrivenTemplates(canonLang, intensity: intensity);

    // 1. True zero-data state: Empty wallet
    if (transactions.isEmpty) {
      return [RoastLibrary.getOnboardingRoast(canonLang, intensity: intensity)];
    }

    final calc = RoastCalculationData.compute(
      transactions: transactions,
      budgets: budgets,
      savingsGoals: savingsGoals,
      referenceDate: referenceDate,
    );

    if (calc.activeTransactionCount == 0) {
      return [RoastLibrary.getOnboardingRoast(canonLang, intensity: intensity)];
    }

    // 2. Income only state: Has recorded income, but no expenses to roast
    if (calc.validExpenseCount == 0 &&
        (calc.thisMonthIncome > 0 || calc.allTimeIncome > 0)) {
      return [RoastLibrary.getIncomeOnlyRoast(canonLang, intensity: intensity)];
    }

    // 3. Insufficient transaction history (< 3 active transactions or 0 valid expenses)
    if (calc.activeTransactionCount < 3) {
      return [
        RoastLibrary.getInsufficientHistoryRoast(canonLang, intensity: intensity)
      ];
    }
    if (calc.validExpenseCount == 0) {
      return [
        RoastLibrary.getZeroMonthSpendRoast(canonLang, intensity: intensity)
      ];
    }

    // Refund-reconciled net spending helper for active month budgets
    final normMonthCategorySums = <String, double>{};
    calc.categorySumsMonth.forEach((cat, amt) {
      final norm = Budget.normalizeCategory(cat);
      normMonthCategorySums[norm] = (normMonthCategorySums[norm] ?? 0.0) + amt;
    });
    double netMonthBudgetSpent(Budget b) {
      if (calc.thisMonthExpense <= 0.000001) return 0.0;
      return normMonthCategorySums[Budget.normalizeCategory(b.category)] ?? 0.0;
    }

    // 4. Evaluate active situations and populate placeholder dictionaries
    final List<MapEntry<RoastCategory, Map<String, String>>> situationContexts = [];

    // Helper to format currency
    String fmt(double amt) =>
        RoastCalculationData.formatCurrency(amt, symbol: effectiveSymbol);

    // ── Priority 1: Budget Overrun & Warnings (Sensitive categories excluded) ──
    final activePeriodBudgets = budgets
        .where((b) =>
            !b.isDeleted &&
            b.year == effectiveNow.year &&
            b.month == effectiveNow.month)
        .where((b) => SensitiveSpendingClassifier.isRoastSafeCategory(
              b.category,
              transactions: transactions,
            ))
        .toList();

    Budget? roastOverrunBudget = calc.overrunBudget != null &&
            SensitiveSpendingClassifier.isRoastSafeCategory(
              calc.overrunBudget!.category,
              transactions: transactions,
            )
        ? calc.overrunBudget
        : null;
    double roastOverrunAmount = calc.overrunAmount;
    double roastOverrunRatio = calc.overrunRatio;
    double roastOverrunExcessRatio = calc.overrunExcessRatio;

    if (roastOverrunBudget == null) {
      double bestDiff = 0.0;
      for (final b in activePeriodBudgets) {
        if (b.limitAmount <= 0) continue;
        final spent = netMonthBudgetSpent(b);
        if (spent > b.limitAmount && (spent - b.limitAmount) > bestDiff) {
          bestDiff = spent - b.limitAmount;
          roastOverrunAmount = bestDiff;
          roastOverrunRatio = spent / b.limitAmount;
          roastOverrunExcessRatio = bestDiff / b.limitAmount;
          roastOverrunBudget = b;
        }
      }
    }

    Budget? roastNearLimitBudget = calc.nearLimitBudget != null &&
            SensitiveSpendingClassifier.isRoastSafeCategory(
              calc.nearLimitBudget!.category,
              transactions: transactions,
            )
        ? calc.nearLimitBudget
        : null;
    double roastNearLimitRatio = calc.nearLimitRatio;
    double roastNearLimitRemaining = calc.nearLimitRemaining;

    if (roastOverrunBudget == null && roastNearLimitBudget == null) {
      double bestRatio = 0.0;
      for (final b in activePeriodBudgets) {
        if (b.limitAmount <= 0) continue;
        final spent = netMonthBudgetSpent(b);
        final ratio = spent / b.limitAmount;
        if (spent <= b.limitAmount && ratio >= 0.8 && ratio > bestRatio) {
          bestRatio = ratio;
          roastNearLimitRatio = ratio;
          roastNearLimitRemaining = b.limitAmount - spent;
          roastNearLimitBudget = b;
        }
      }
    }

    final String periodToday = _localizePeriod(canonLang, 'today');
    final String periodWeek = _localizePeriod(canonLang, 'this week');
    final String periodMonth = _localizePeriod(canonLang, 'this month');

    if (roastOverrunBudget != null) {
      final excessPct = max(1, (roastOverrunExcessRatio * 100).round());
      final placeholders = {
        'category': roastOverrunBudget.category,
        'amount': fmt(roastOverrunAmount),
        'budget': fmt(roastOverrunBudget.limitAmount),
        'percentage': '${(roastOverrunRatio * 100).round()}%',
        'over_percentage': '$excessPct%',
        'budget_remaining': fmt(0.0),
        'period': periodMonth,
      };
      situationContexts.add(MapEntry(RoastCategory.budgetOverrun, placeholders));
      situationContexts.add(MapEntry(RoastCategory.budgetOverspending, placeholders));
    } else if (roastNearLimitBudget != null) {
      final placeholders = {
        'category': roastNearLimitBudget.category,
        'amount': fmt(netMonthBudgetSpent(roastNearLimitBudget)),
        'budget': fmt(roastNearLimitBudget.limitAmount),
        'percentage': '${(roastNearLimitRatio * 100).round()}%',
        'budget_remaining': fmt(roastNearLimitRemaining),
        'period': periodMonth,
      };
      situationContexts.add(MapEntry(RoastCategory.budgetOverrun, placeholders));
      situationContexts.add(MapEntry(RoastCategory.budgetOverspending, placeholders));
    }

    // Zero net spending this month & today (e.g. previous-month history only or
    // expenses completely offset by refunds): return safe zero-spend feedback
    // without claiming categories, amounts, or burn rates.
    if (calc.thisMonthExpense <= 0.000001 &&
        calc.todayExpense <= 0.000001 &&
        situationContexts.isEmpty) {
      return [
        RoastLibrary.getZeroMonthSpendRoast(canonLang, intensity: intensity),
      ];
    }

    // ── Priority 2: Category Dominance (Today first if spent today, else Month/Week) ──
    String pickSafeTopCategory(Map<String, double> sums) {
      String bestCat = '';
      double bestAmt = 0.0;
      sums.forEach((cat, amt) {
        if (amt > bestAmt &&
            SensitiveSpendingClassifier.isRoastSafeCategory(
              cat,
              transactions: transactions,
            )) {
          bestAmt = amt;
          bestCat = cat;
        }
      });
      return bestCat;
    }

    void addCategoryContexts(
      String catName,
      double catAmt,
      double catRatio,
      String periodStr, {
      bool allowAmountOnly = false,
    }) {
      if (catName.isEmpty || catAmt <= 0.000001) return;
      final lowerCat = catName.toLowerCase();

      // Food & Dining
      final isFood = lowerCat.contains('food') ||
          lowerCat.contains('dining') ||
          lowerCat.contains('restaurant') ||
          lowerCat.contains('swiggy') ||
          lowerCat.contains('zomato') ||
          lowerCat.contains('cafe');
      if (isFood &&
          (catRatio >= 0.20 || catAmt >= 1000 || (allowAmountOnly && catAmt > 0))) {
        situationContexts.add(MapEntry(
          RoastCategory.foodDining,
          {'category': 'food', 'amount': fmt(catAmt), 'period': periodStr},
        ));
      }

      // Shopping & Discretionary
      final isShopping = lowerCat.contains('shop') ||
          lowerCat.contains('cloth') ||
          lowerCat.contains('fashion') ||
          lowerCat.contains('retail') ||
          lowerCat.contains('electronics') ||
          lowerCat.contains('apparel');
      if (isShopping &&
          (catRatio >= 0.18 || catAmt >= 1000 || (allowAmountOnly && catAmt > 0))) {
        final placeholders = {
          'category': 'shopping',
          'amount': fmt(catAmt),
          'period': periodStr,
        };
        situationContexts.add(MapEntry(RoastCategory.shopping, placeholders));
        situationContexts.add(
            MapEntry(RoastCategory.shoppingDiscretionary, placeholders));
      }

      // Commute & Transit
      final isTransit = lowerCat.contains('trans') ||
          lowerCat.contains('commute') ||
          lowerCat.contains('cab') ||
          lowerCat.contains('fuel') ||
          lowerCat.contains('travel') ||
          lowerCat.contains('uber') ||
          lowerCat.contains('ola') ||
          lowerCat.contains('metro');
      if (isTransit &&
          (catRatio >= 0.15 || catAmt >= 600 || (allowAmountOnly && catAmt > 0))) {
        final placeholders = {
          'category': 'transport',
          'amount': fmt(catAmt),
          'period': periodStr,
        };
        situationContexts
            .add(MapEntry(RoastCategory.travelTransport, placeholders));
        situationContexts.add(MapEntry(RoastCategory.transitFuel, placeholders));
      }

      // Entertainment & Subscriptions
      final isEntertainment = lowerCat.contains('entert') ||
          lowerCat.contains('movie') ||
          lowerCat.contains('game') ||
          lowerCat.contains('cinema') ||
          lowerCat.contains('concert');
      if (isEntertainment &&
          (catRatio >= 0.12 || catAmt >= 500 || (allowAmountOnly && catAmt > 0))) {
        situationContexts.add(MapEntry(
          RoastCategory.entertainment,
          {
            'category': 'entertainment',
            'amount': fmt(catAmt),
            'period': periodStr,
          },
        ));
      }

      final isSubs = lowerCat.contains('subscript') ||
          lowerCat.contains('stream') ||
          lowerCat.contains('netflix') ||
          lowerCat.contains('prime') ||
          lowerCat.contains('hotstar') ||
          lowerCat.contains('spotify');
      if (isSubs) {
        final placeholders = {
          'category': 'subscriptions',
          'amount': fmt(catAmt),
          'period': periodStr,
        };
        situationContexts
            .add(MapEntry(RoastCategory.subscriptions, placeholders));
        situationContexts
            .add(MapEntry(RoastCategory.recurringSubs, placeholders));
      }

      // Groceries
      final isGroceries = lowerCat.contains('grocer') ||
          lowerCat.contains('supermarket') ||
          lowerCat.contains('vegetable') ||
          lowerCat.contains('market');
      if (isGroceries &&
          (catRatio >= 0.15 || catAmt >= 1000 || (allowAmountOnly && catAmt > 0))) {
        situationContexts.add(MapEntry(
          RoastCategory.groceries,
          {
            'category': 'groceries',
            'amount': fmt(catAmt),
            'period': periodStr,
          },
        ));
      }

      // Lifestyle & Self-care (never match medical/healthcare or sensitive categories)
      final isLifestyle = !SensitiveSpendingClassifier.isSensitiveCategory(
            catName,
            transactions: transactions,
          ) &&
          (lowerCat.contains('life') ||
              lowerCat.contains('spa') ||
              lowerCat.contains('salon') ||
              lowerCat.contains('beauty'));
      if (isLifestyle) {
        situationContexts.add(MapEntry(
          RoastCategory.lifestyle,
          {
            'category': 'lifestyle',
            'amount': fmt(catAmt),
            'period': periodStr,
          },
        ));
      }

      // Online Shopping
      final isOnline = lowerCat.contains('amazon') ||
          lowerCat.contains('flipkart') ||
          lowerCat.contains('myntra') ||
          lowerCat.contains('online');
      if (isOnline) {
        situationContexts.add(MapEntry(
          RoastCategory.onlineShopping,
          {
            'category': 'online shopping',
            'amount': fmt(catAmt),
            'period': periodStr,
          },
        ));
      }

      // Category Heavy (> 30% spent in one category)
      if (catRatio >= 0.30 && (catAmt >= 1000 || allowAmountOnly)) {
        final placeholders = {
          'category': catName,
          'amount': fmt(catAmt),
          'percentage': '${(catRatio * 100).round()}%',
          'period': periodStr,
        };
        situationContexts.add(
            MapEntry(RoastCategory.highSpendingCategories, placeholders));
        situationContexts.add(MapEntry(RoastCategory.categoryHeavy, placeholders));
      }
    }

    // Prioritize today's actual transactions whenever the user spent money today.
    final bool hasTodaySpend = calc.todayExpense > 0.000001;
    if (hasTodaySpend) {
      final safeTopTodayCat = pickSafeTopCategory(calc.categorySumsToday);
      if (safeTopTodayCat.isNotEmpty) {
        final todayCatAmt = calc.categorySumsToday[safeTopTodayCat] ?? 0.0;
        final todayRatio = (todayCatAmt / calc.todayExpense).clamp(0.0, 1.0);
        addCategoryContexts(
          safeTopTodayCat,
          todayCatAmt,
          todayRatio,
          periodToday,
          allowAmountOnly: true,
        );
        if (calc.todayExpense >= 500) {
          situationContexts.add(MapEntry(
            RoastCategory.spendingSpike,
            {'amount': fmt(calc.todayExpense), 'period': periodToday},
          ));
        }
      }
    }

    final safeTopMonthCat = pickSafeTopCategory(calc.categorySumsMonth);
    final safeTopWeekCat = pickSafeTopCategory(calc.categorySumsWeek);
    final activeTopCat =
        safeTopMonthCat.isNotEmpty ? safeTopMonthCat : safeTopWeekCat;
    final activeTopAmt = safeTopMonthCat.isNotEmpty
        ? (calc.categorySumsMonth[safeTopMonthCat] ?? 0.0)
        : (calc.categorySumsWeek[safeTopWeekCat] ?? 0.0);
    final activeTopRatio = safeTopMonthCat.isNotEmpty
        ? (calc.thisMonthExpense > 0
            ? (activeTopAmt / calc.thisMonthExpense).clamp(0.0, 1.0)
            : 0.0)
        : (calc.thisWeekExpense > 0
            ? (activeTopAmt / calc.thisWeekExpense).clamp(0.0, 1.0)
            : 0.0);
    final periodStr = safeTopMonthCat.isNotEmpty ? periodMonth : periodWeek;
    addCategoryContexts(activeTopCat, activeTopAmt, activeTopRatio, periodStr);

    // ── Priority 3: Frequent Small Purchases & Behavioral Patterns ──────────
    final patternSnapshot = NotificationInsightsEngine.analyzePatterns(
      transactions: transactions,
      budgets: budgets,
      savingsGoals: savingsGoals,
      referenceDate: effectiveNow,
    );

    if (calc.smallPurchasesCount >= 3) {
      final placeholders = {
        'count': '${calc.smallPurchasesCount}',
        'amount': fmt(calc.smallPurchasesAmount),
        'period': periodMonth,
      };
      situationContexts.add(MapEntry(RoastCategory.frequentSmallPurchases, placeholders));
      situationContexts.add(MapEntry(RoastCategory.microPurchases, placeholders));
    }

    if (patternSnapshot.hasImpulseDiscretionary && calc.thisMonthExpense > 0.000001) {
      situationContexts.add(MapEntry(
        RoastCategory.impulsePurchases,
        {
          'amount': fmt(calc.largestImpulseAmount),
          'period': periodMonth,
        },
      ));
    }

    if (patternSnapshot.isWeekendSplurge && calc.thisWeekExpense > 0.000001) {
      situationContexts.add(MapEntry(
        RoastCategory.weekendSplurge,
        {
          'amount': fmt(patternSnapshot.weekendExpense),
          'period': periodWeek,
        },
      ));
    }

    if (patternSnapshot.isSpendingIncreasing && calc.thisWeekExpense > 0.000001) {
      situationContexts.add(MapEntry(
        RoastCategory.spendingSpike,
        {
          'amount': fmt(calc.thisWeekExpense),
          'period': periodWeek,
        },
      ));
    }

    if (patternSnapshot.foodTxCountWeek >= 4) {
      final weekFood = calc.categorySumsWeek.entries
          .where((e) => e.key.toLowerCase().contains('food'))
          .fold<double>(0.0, (s, e) => s + e.value);
      if (weekFood > 0) {
        situationContexts.add(MapEntry(
          RoastCategory.foodDining,
          {
            'category': 'food',
            'amount': fmt(weekFood),
            'period': periodWeek,
          },
        ));
      }
    }

    if (patternSnapshot.shoppingTxCountWeek >= 3) {
      final weekShop = calc.categorySumsWeek.entries
          .where((e) => e.key.toLowerCase().contains('shop'))
          .fold<double>(0.0, (s, e) => s + e.value);
      if (weekShop > 0) {
        situationContexts.add(MapEntry(
          RoastCategory.shopping,
          {
            'category': 'shopping',
            'amount': fmt(weekShop),
            'period': periodWeek,
          },
        ));
      }
    }

    // ── Priority 4: Cash Flow, Deficit Spending & Savings Habits ─────────────
    if (calc.prevWeekExpense > 0 && calc.thisWeekExpense < calc.prevWeekExpense) {
      final diff = calc.prevWeekExpense - calc.thisWeekExpense;
      final pct = ((diff / calc.prevWeekExpense) * 100).round();
      situationContexts.add(MapEntry(
        RoastCategory.spendingImproved,
        {
          'amount': fmt(diff),
          'percentage': '$pct%',
          'period': periodWeek,
        },
      ));
    } else if (calc.prevMonthExpense > 0 && calc.thisMonthExpense < calc.prevMonthExpense) {
      final diff = calc.prevMonthExpense - calc.thisMonthExpense;
      final pct = ((diff / calc.prevMonthExpense) * 100).round();
      situationContexts.add(MapEntry(
        RoastCategory.spendingImproved,
        {
          'amount': fmt(diff),
          'percentage': '$pct%',
          'period': periodMonth,
        },
      ));
    }

    if (calc.todayExpense == 0.0 && calc.thisMonthExpense > 0) {
      final frugalPlaceholders = <String, String>{
        'period': periodToday,
        if (calc.hasBudgets) 'budget_remaining': fmt(calc.totalBudgetRemaining),
      };
      situationContexts.add(MapEntry(
        RoastCategory.disciplinedFrugal,
        frugalPlaceholders,
      ));
    }

    if (calc.allBudgetsRespected && calc.thisMonthExpense > 0) {
      situationContexts.add(MapEntry(
        RoastCategory.withinBudget,
        {
          'budget_remaining': fmt(calc.totalBudgetRemaining),
          'period': periodMonth,
        },
      ));
    }

    if (calc.hasGoalReached) {
      situationContexts.add(MapEntry(
        RoastCategory.goalReached,
        {
          'period': periodMonth,
        },
      ));
    }

    if (calc.thisMonthIncome > 0 && calc.thisMonthExpense > 0 && calc.thisMonthIncome > calc.thisMonthExpense) {
      final saved = calc.thisMonthIncome - calc.thisMonthExpense;
      final savingsRate = ((saved / calc.thisMonthIncome) * 100).round();
      if (savingsRate >= 30) {
        situationContexts.add(MapEntry(
          RoastCategory.improvingSavings,
          {
            'amount': fmt(saved),
            'percentage': '$savingsRate%',
            'period': periodMonth,
          },
        ));
      }
    }

    final bool hasRoastSafeMonthSpend = calc.categorySumsMonth.entries.any(
      (e) =>
          e.value > 0.000001 &&
          SensitiveSpendingClassifier.isRoastSafeCategory(
            e.key,
            transactions: transactions,
          ),
    );

    if (hasRoastSafeMonthSpend &&
        calc.thisMonthExpense > calc.thisMonthIncome &&
        calc.thisMonthIncome > 0) {
      final placeholders = {
        'amount': fmt(calc.thisMonthExpense),
        'period': periodMonth,
      };
      situationContexts.add(MapEntry(RoastCategory.incomeVsExpenses, placeholders));
      situationContexts.add(MapEntry(RoastCategory.deficitSpending, placeholders));
    } else if (hasRoastSafeMonthSpend) {
      situationContexts.add(MapEntry(
        RoastCategory.savingsHabits,
        {
          'amount': fmt(calc.thisMonthExpense),
          'period': periodMonth,
        },
      ));
    }

    if (hasRoastSafeMonthSpend) {
      situationContexts.add(MapEntry(
        RoastCategory.monthlySpendingBehaviour,
        {
          'amount': fmt(calc.thisMonthExpense),
          'period': periodMonth,
        },
      ));
    }

    // ── Priority 5: Candidate Assembly ──────────────────────────────────────
    final candidates = <RoastItem>[];
    final englishBaseById = {
      for (final d in RoastLibrary.allBaseRoasts)
        d.id: d.translations['English'] ?? ''
    };
    final dailyOrTodayPattern = RegExp(
      r'\b(today|daily|innaiku|aaj|eeroju|innu|ivattu)\b',
      caseSensitive: false,
    );

    bool isSafeForCurrentSpendState(RoastItem item) {
      if (hasTodaySpend) return true;
      if (item.situation == RoastCategory.disciplinedFrugal ||
          item.id == 'r_zero_today_spend' ||
          item.id == 'r_zero_month_spend') {
        return true;
      }
      final englishText = englishBaseById[item.id] ?? '';
      return !dailyOrTodayPattern.hasMatch(item.text) &&
          !dailyOrTodayPattern.hasMatch(englishText);
    }

    // When the user has not spent money today (but has verified monthly data),
    // include a clear zero-spend-today option alongside month-level summaries.
    if (!hasTodaySpend && calc.thisMonthExpense > 0.000001) {
      candidates.add(
        RoastLibrary.getZeroTodaySpendRoast(canonLang, intensity: intensity),
      );
    }

    for (final entry in situationContexts) {
      final sit = entry.key;
      final placeholders = entry.value;

      // 1. Data-driven templates first (only when all placeholders resolve cleanly)
      final matchingTemplates = templates.where((t) => t.situation == sit).toList();
      for (final tmpl in matchingTemplates) {
        if (tmpl.hasAllPlaceholdersFor(placeholders) &&
            !candidates.any((c) => c.id == tmpl.id)) {
          final populated =
              tmpl.populate(placeholders, currencySymbol: effectiveSymbol);
          if (isSafeForCurrentSpendState(populated)) {
            candidates.add(populated);
          }
        }
      }

      // 2. Static hand-crafted localized roasts
      for (final r in langStaticRoasts) {
        if (r.situation == sit &&
            r.hasAllPlaceholdersFor(placeholders) &&
            !candidates.any((c) => c.id == r.id)) {
          final populated =
              r.populate(placeholders, currencySymbol: effectiveSymbol);
          if (isSafeForCurrentSpendState(populated)) {
            candidates.add(populated);
          }
        }
      }
    }

    // Fallback: When user spending is sensitive or no specific template matched,
    // use only neutral/supportive roasts without mocking protected categories.
    if (candidates.isEmpty) {
      const neutralSituations = {
        RoastCategory.withinBudget,
        RoastCategory.goalReached,
        RoastCategory.disciplinedFrugal,
        RoastCategory.improvingSavings,
        RoastCategory.spendingImproved,
        RoastCategory.savingsHabits,
        RoastCategory.monthlySpendingBehaviour,
      };
      final safeFallbacks = langStaticRoasts
          .where((r) =>
              neutralSituations.contains(r.situation) &&
              isSafeForCurrentSpendState(r))
          .map(
            (r) => r.copyWith(
              text: AppCurrencies.applyCurrencySymbolToText(
                r.text,
                symbolOverride: effectiveSymbol,
              ),
            ),
          )
          .toList();
      if (safeFallbacks.isNotEmpty) {
        candidates.addAll(safeFallbacks);
      } else if (!hasTodaySpend && calc.thisMonthExpense > 0.000001) {
        candidates.add(
          RoastLibrary.getZeroTodaySpendRoast(canonLang, intensity: intensity),
        );
      } else {
        candidates.add(
          RoastLibrary.getZeroMonthSpendRoast(canonLang, intensity: intensity),
        );
      }
    }

    return candidates;
  }
}

