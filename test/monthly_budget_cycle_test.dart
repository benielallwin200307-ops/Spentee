import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/main.dart';
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/analytics_screen.dart';
import 'package:spentee/screens/budget_management_screen.dart';
import 'package:spentee/screens/home_screen.dart';
import 'package:spentee/services/auth_service.dart';
import 'package:spentee/services/financial_intelligence_engine.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/services/roast_engine.dart';
import 'package:spentee/services/sync_service.dart';
import 'package:spentee/state/app_state.dart';
import 'package:spentee/utils/date_restriction.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel adsChannel =
      MethodChannel('plugins.flutter.io/google_mobile_ads');

  late Directory tempDir;

  Future<AppState> createIsolatedState(DateTime now) async {
    final state = AppState();
    state.setStorageDirOverrideForTesting(tempDir);
    state.setNowProviderForTesting(() => now);
    DateRestriction.setNowProviderForTesting(() => now);
    await state.setUserProfile(
      name: 'Test User',
      email: 'test@spentee.local',
      uid: 'local_budget_cycle_user',
    );
    return state;
  }

  Transaction makeTx({
    required String id,
    required double amount,
    required String category,
    required DateTime date,
    TransactionType type = TransactionType.expense,
    String title = '',
  }) {
    return Transaction(
      id: id,
      title: title.isEmpty ? category : title,
      amount: amount,
      type: type,
      category: category,
      icon: Transaction.iconForCategory(category),
      categoryColor: Transaction.colorForCategory(category),
      date: date,
    );
  }

  Future<void> deleteDirCleanly(Directory dir) async {
    if (!await dir.exists()) return;
    for (int attempt = 0; attempt < 10; attempt++) {
      try {
        await dir.delete(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(adsChannel, (MethodCall call) async => null);
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(adsChannel, null);
  });

  setUp(() async {
    NotificationService.instance.setInitialisedForTesting(false, true);
    tempDir = await Directory.systemTemp.createTemp('spentee_monthly_cycle_');
  });

  tearDown(() {
    DateRestriction.setNowProviderForTesting(null);
    SyncService.instance.stopListening();
    SyncService.instance.onBudgetsChanged = null;
    NotificationService.instance.setInitialisedForTesting(false, false);
  });

  group('Monthly Budget Cycle Unit & Lifecycle Tests', () {
    tearDown(() async {
      await pumpEventQueue(times: 50);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await deleteDirCleanly(tempDir);
    });

    test('Calendar helpers handle 28/29/30/31-day months, leap years, and year boundaries', () {
      // Non-leap Feb 2026 (28 days)
      expect(Budget.daysInMonth(2026, 2), 28);
      expect(Budget.isLastDayOfMonth(DateTime(2026, 2, 28)), isTrue);

      // Leap Feb 2024 & 2028 (29 days)
      expect(Budget.daysInMonth(2024, 2), 29);
      expect(Budget.isLastDayOfMonth(DateTime(2024, 2, 28)), isFalse);
      expect(Budget.isLastDayOfMonth(DateTime(2024, 2, 29)), isTrue);
      expect(Budget.daysInMonth(2028, 2), 29);
      expect(Budget.isLastDayOfMonth(DateTime(2028, 2, 28)), isFalse);
      expect(Budget.isLastDayOfMonth(DateTime(2028, 2, 29)), isTrue);

      // 30-day & 31-day months
      expect(Budget.daysInMonth(2026, 11), 30);
      expect(Budget.isLastDayOfMonth(DateTime(2026, 11, 29)), isFalse);
      expect(Budget.isLastDayOfMonth(DateTime(2026, 11, 30)), isTrue);
      expect(Budget.daysInMonth(2026, 12), 31);
      expect(Budget.isLastDayOfMonth(DateTime(2026, 12, 30)), isFalse);
      expect(Budget.isLastDayOfMonth(DateTime(2026, 12, 31)), isTrue);
    });

    test('Local-first safety: AuthService & AppState.initFromStorage succeed when Firebase is uninitialized', () async {
      // Firebase has not been initialized in headless unit tests.
      expect(AuthService.instance.currentUser, isNull);
      expect(await AuthService.instance.authStateChanges.isEmpty, isTrue);

      final novDate = DateTime(2026, 11, 15, 10, 0);
      final state = await createIsolatedState(novDate);
      await state.addTransaction(makeTx(
        id: 'tx_offline_inc',
        amount: 10000,
        category: 'Salary',
        type: TransactionType.income,
        date: DateTime(2026, 11, 1),
      ));
      await state.addBudget(Budget(
        id: 'b_offline_food',
        category: 'Food & Drinks',
        limitAmount: 2500,
        year: 2026,
        month: 11,
      ));
      await state.saveToStorage();

      final restored = AppState();
      restored.setStorageDirOverrideForTesting(tempDir);
      restored.setNowProviderForTesting(() => DateTime(2026, 12, 1, 9, 0));
      await restored.initFromStorage();

      expect(restored.isAuthenticated, isTrue);
      expect(restored.userUid, 'local_budget_cycle_user');
      expect(restored.transactions.length, 1);
      expect(restored.budgetsForMonth(2026, 11).length, 1);
      expect(restored.budgetsForMonth(2026, 12).length, 1);
      expect(restored.budgetsForMonth(2026, 12).first.limitAmount, 2500.0);
    });

    test('Scenarios 1 & 2: November budget, spending & Nov 30 savings summary (under, over, exact)', () async {
      final nov30 = DateTime(2026, 11, 30, 19, 0);
      final state = await createIsolatedState(nov30);

      // Income so expense balance check is satisfied
      await state.addTransaction(makeTx(
        id: 'tx_nov_inc',
        amount: 20000,
        category: 'Salary',
        type: TransactionType.income,
        date: DateTime(2026, 11, 1, 9, 0),
      ));

      // November budgets: Food & Drinks ₹3,000 + Bills & Utilities ₹3,000 = ₹6,000
      await state.addBudget(Budget(
        id: 'b_nov_food',
        category: 'Food & Drinks',
        limitAmount: 3000,
        year: 2026,
        month: 11,
      ));
      await state.addBudget(Budget(
        id: 'b_nov_bills',
        category: 'Bills & Utilities',
        limitAmount: 3000,
        year: 2026,
        month: 11,
      ));

      // November spending: ₹2,500 + ₹2,000 = ₹4,500
      await state.addTransaction(makeTx(
        id: 'tx_nov_food',
        amount: 2500,
        category: 'Food & Drinks',
        date: DateTime(2026, 11, 10, 13, 0),
      ));
      await state.addTransaction(makeTx(
        id: 'tx_nov_bills',
        amount: 2000,
        category: 'Bills & Utilities',
        date: DateTime(2026, 11, 18, 10, 0),
      ));
      await state.saveToStorage();

      // Reload cleanly from local JSON storage to confirm persistence
      final reloaded = AppState();
      reloaded.setStorageDirOverrideForTesting(tempDir);
      reloaded.setNowProviderForTesting(() => nov30);
      await reloaded.initFromStorage();

      expect(reloaded.budgetsForMonth(2026, 11).length, 2);
      expect(reloaded.monthExpense, 4500.0);
      expect(reloaded.availableBalance, 15500.0);

      final summary = reloaded.currentMonthBudgetSummary;
      expect(summary.year, 2026);
      expect(summary.month, 11);
      expect(summary.isLastDayOfMonth, isTrue);
      expect(summary.totalBudget, 6000.0);
      expect(summary.actualSpending, 4500.0);
      expect(summary.budgetSavings, 1500.0);
      expect(summary.overspentAmount, 0.0);
      expect(summary.outcome, MonthlyBudgetOutcome.underBudget);
      expect(
        summary.statusMessage(),
        'Great job! You stayed within your budget and saved ₹1,500 this month.',
      );

      // Exact match case: spend another ₹1,500 -> ₹6,000 / ₹6,000
      await reloaded.addTransaction(makeTx(
        id: 'tx_nov_food_2',
        amount: 1500,
        category: 'Food & Drinks',
        date: DateTime(2026, 11, 29, 20, 0),
      ));
      final exactSummary = reloaded.currentMonthBudgetSummary;
      expect(exactSummary.outcome, MonthlyBudgetOutcome.exactBudget);
      expect(exactSummary.budgetSavings, 0.0);
      expect(exactSummary.overspentAmount, 0.0);
      expect(
        exactSummary.statusMessage(),
        'You used your full budget of ₹6,000 this month.',
      );

      // Exceeded case: spend another ₹500 -> ₹6,500 / ₹6,000
      await reloaded.addTransaction(makeTx(
        id: 'tx_nov_food_3',
        amount: 500,
        category: 'Food & Drinks',
        date: DateTime(2026, 11, 30, 12, 0),
      ));
      final overSummary = reloaded.currentMonthBudgetSummary;
      expect(overSummary.outcome, MonthlyBudgetOutcome.overBudget);
      expect(overSummary.budgetSavings, 0.0);
      expect(overSummary.overspentAmount, 500.0);
      expect(
        overSummary.statusMessage(),
        'You exceeded your budget by ₹500 this month.',
      );
    });

    test('Scenarios 3, 4, 5, 6: Dec 1 rollover, ₹0 spend, independent edits, historical summary intact', () async {
      var simulatedNow = DateTime(2026, 11, 30, 23, 50);
      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);
      state.setNowProviderForTesting(() => simulatedNow);
      DateRestriction.setNowProviderForTesting(() => simulatedNow);
      await state.setUserProfile(
        name: 'Test User',
        email: 'test@spentee.local',
        uid: 'local_cycle_dec',
      );

      await state.addTransaction(makeTx(
        id: 'tx_inc',
        amount: 30000,
        category: 'Salary',
        type: TransactionType.income,
        date: DateTime(2026, 11, 1),
      ));
      await state.addBudget(Budget(
        id: 'b_nov_food',
        category: 'Food & Drinks',
        limitAmount: 3000,
        year: 2026,
        month: 11,
      ));
      await state.addBudget(Budget(
        id: 'b_nov_trans',
        category: 'Transport',
        limitAmount: 1500,
        year: 2026,
        month: 11,
      ));
      await state.addTransaction(makeTx(
        id: 'tx_nov_f1',
        amount: 2200,
        category: 'Food & Drinks',
        date: DateTime(2026, 11, 12),
      ));
      await state.addTransaction(makeTx(
        id: 'tx_nov_t1',
        amount: 800,
        category: 'Transport',
        date: DateTime(2026, 11, 20),
      ));

      // Roll calendar to December 1, 2026 and simulate app resume
      simulatedNow = DateTime(2026, 12, 1, 9, 0);
      DateRestriction.setNowProviderForTesting(() => simulatedNow);
      final created = await state.checkForNewMonthOnResume();
      expect(created, isTrue);

      // Scenario 3: December budgets initialized with November limits
      final decBudgets = state.budgetsForMonth(2026, 12);
      expect(decBudgets.length, 2);
      final decFood =
          decBudgets.firstWhere((b) => b.category == 'Food & Drinks');
      final decTrans = decBudgets.firstWhere((b) => b.category == 'Transport');
      expect(decFood.limitAmount, 3000.0);
      expect(decTrans.limitAmount, 1500.0);
      expect(decFood.id, isNot('b_nov_food'));

      // Scenario 4: December spending starts at ₹0 while November txs remain intact
      expect(state.monthExpense, 0.0);
      expect(state.monthIncome, 0.0);
      expect(decFood.calculateSpent(state.transactions), 0.0);
      expect(state.currentMonthBudgetSummary.actualSpending, 0.0);
      expect(state.currentMonthBudgetSummary.totalBudget, 4500.0);
      expect(state.monthExpenseFor(2026, 11), 3000.0);
      expect(state.transactions.length, 3);

      // Verify RoastEngine & IntelligenceEngine don't confuse November spending into December
      final decInsights = FinancialIntelligenceEngine.instance
          .generatePersonalizedInsights(
        transactions: state.transactions,
        budgets: state.budgets,
        referenceDate: simulatedNow,
      );
      expect(decInsights.totalBudgetLimit, 4500.0);
      expect(decInsights.totalBudgetSpent, 0.0);
      final decRoast = RoastCalculationData.compute(
        transactions: state.transactions,
        budgets: state.budgets,
        referenceDate: simulatedNow,
      );
      expect(decRoast.thisMonthExpense, 0.0);
      expect(decRoast.overrunBudget, isNull);

      // Advance simulated date to December 2 before adding a December 2 expense
      simulatedNow = DateTime(2026, 12, 2, 12, 0);
      DateRestriction.setNowProviderForTesting(() => simulatedNow);
      final addedDec = await state.addTransaction(makeTx(
        id: 'tx_dec_f1',
        amount: 600,
        category: 'Food & Drinks',
        date: DateTime(2026, 12, 2),
      ));
      expect(addedDec, isTrue);
      expect(decFood.calculateSpent(state.transactions), 600.0);
      expect(state.monthExpense, 600.0);
      expect(state.monthExpenseFor(2026, 11), 3000.0);

      // Scenario 5: Edit December Food budget to ₹4,000; November stays ₹3,000
      await state.updateBudget(decFood.copyWith(limitAmount: 4000));
      final reloadedDecFood = state
          .budgetsForMonth(2026, 12)
          .firstWhere((b) => b.category == 'Food & Drinks');
      final novFood = state
          .budgetsForMonth(2026, 11)
          .firstWhere((b) => b.category == 'Food & Drinks');
      expect(reloadedDecFood.limitAmount, 4000.0);
      expect(novFood.limitAmount, 3000.0);

      // Scenario 6: Previous month summary remains accurate and accessible
      final prevSummary = state.previousMonthBudgetSummary;
      expect(prevSummary.year, 2026);
      expect(prevSummary.month, 11);
      expect(prevSummary.totalBudget, 4500.0);
      expect(prevSummary.actualSpending, 3000.0);
      expect(prevSummary.budgetSavings, 1500.0);
    });

    test('Scenarios 7 & 8: Late reopen, year rollover Dec->Jan, multi-month gap, zero duplicates & delete respect', () async {
      // User sets up November budgets on Nov 5
      final novDate = DateTime(2026, 11, 5, 10, 0);
      final state = await createIsolatedState(novDate);
      await state.addBudget(Budget(
        id: 'b_nov_food',
        category: 'Food & Drinks',
        limitAmount: 3000,
        year: 2026,
        month: 11,
      ));
      await state.addBudget(Budget(
        id: 'b_nov_shop',
        category: 'Shopping',
        limitAmount: 2000,
        year: 2026,
        month: 11,
      ));
      await state.saveToStorage();

      // Reopen 10 days into December (never opened on Dec 1 at midnight)
      final dec10 = DateTime(2026, 12, 10, 14, 0);
      final appReopenedDec = AppState();
      appReopenedDec.setStorageDirOverrideForTesting(tempDir);
      appReopenedDec.setNowProviderForTesting(() => dec10);
      await appReopenedDec.initFromStorage();

      expect(appReopenedDec.budgetsForMonth(2026, 12).length, 2);

      // Repeated resume/init/sync calls MUST NOT create duplicates.
      // Use a non-local_ UID so _initSync() wires SyncService.onBudgetsChanged.
      await appReopenedDec.ensureMonthlyBudgetsInitialized(dec10);
      await appReopenedDec.checkForNewMonthOnResume(DateTime(2026, 12, 15));
      appReopenedDec.initSyncForTesting('sync_budget_cycle_user');
      final syncApplied = Completer<void>();
      void onSyncNotified() {
        if (!syncApplied.isCompleted) {
          syncApplied.complete();
        }
      }
      appReopenedDec.addListener(onSyncNotified);
      SyncService.instance.onBudgetsChanged?.call([
        Budget(
          id: 'b_remote_dup_dec_food',
          category: 'food & drinks',
          limitAmount: 3000,
          year: 2026,
          month: 12,
          updatedAt: DateTime(2026, 12, 1),
        ),
      ]);
      await syncApplied.future.timeout(const Duration(seconds: 5));
      appReopenedDec.removeListener(onSyncNotified);
      await pumpEventQueue(times: 30);
      expect(appReopenedDec.budgetsForMonth(2026, 12).length, 2);

      // Restore local UID before local storage assertions & delete test.
      await appReopenedDec.setUserProfile(
        name: 'Test User',
        email: 'test@spentee.local',
        uid: 'local_budget_cycle_user',
      );

      // Delete Shopping in December and edit Food to ₹3,500 -> reopening later respects deletion
      final decShop = appReopenedDec
          .budgetsForMonth(2026, 12)
          .firstWhere((b) => b.category == 'Shopping');
      final decFood = appReopenedDec
          .budgetsForMonth(2026, 12)
          .firstWhere((b) => b.category == 'Food & Drinks');
      await appReopenedDec.deleteBudget(decShop.id);
      await appReopenedDec.updateBudget(decFood.copyWith(limitAmount: 3500));
      await appReopenedDec.saveToStorage();

      final appReopenedDec20 = AppState();
      appReopenedDec20.setStorageDirOverrideForTesting(tempDir);
      appReopenedDec20
          .setNowProviderForTesting(() => DateTime(2026, 12, 20, 11, 0));
      await appReopenedDec20.initFromStorage();

      final decBudgetsAfter = appReopenedDec20.budgetsForMonth(2026, 12);
      expect(decBudgetsAfter.length, 1);
      expect(decBudgetsAfter.first.category, 'Food & Drinks');
      expect(decBudgetsAfter.first.limitAmount, 3500.0);

      // Year change + multi-day reopen: open on Feb 4, 2027 (skipped Jan)
      // Must carry forward December's ₹3,500 Food limit (NOT November's deleted Shopping)
      final feb4 = DateTime(2027, 2, 4, 16, 0);
      final appFeb2027 = AppState();
      appFeb2027.setStorageDirOverrideForTesting(tempDir);
      appFeb2027.setNowProviderForTesting(() => feb4);
      await appFeb2027.initFromStorage();

      final febBudgets = appFeb2027.budgetsForMonth(2027, 2);
      expect(febBudgets.length, 1);
      expect(febBudgets.first.category, 'Food & Drinks');
      expect(febBudgets.first.limitAmount, 3500.0);
      expect(appFeb2027.budgetsForMonth(2026, 11).length, 2);

      // Verify raw JSON file on disk has zero duplicates
      final budgetsFile = File(
        '${tempDir.path}/spentee_budgets_local_budget_cycle_user.json',
      );
      final rawList = jsonDecode(await budgetsFile.readAsString()) as List;
      final decFoodJsonCount = rawList
          .where((e) =>
              e['year'] == 2026 &&
              e['month'] == 12 &&
              e['category'] == 'Food & Drinks')
          .length;
      expect(decFoodJsonCount, 1);
    });
  });

  group('Monthly Budget & Savings Summary UI Tests', () {
    testWidgets('HomeScreen displays November 30 savings summary clearly separated from bank balance', (tester) async {
      final nov30 = DateTime(2026, 11, 30, 18, 0);
      late AppState state;
      await tester.runAsync(() async {
        state = await createIsolatedState(nov30);
        await state.addTransaction(makeTx(
          id: 'tx_ui_inc',
          amount: 25000,
          category: 'Salary',
          type: TransactionType.income,
          date: DateTime(2026, 11, 1),
        ));
        await state.addBudget(Budget(
          id: 'b_ui_food',
          category: 'Food & Drinks',
          limitAmount: 6000,
          year: 2026,
          month: 11,
        ));
        await state.addTransaction(makeTx(
          id: 'tx_ui_food',
          amount: 4500,
          category: 'Food & Drinks',
          date: DateTime(2026, 11, 15),
        ));
      });

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Month-End Budget Summary'), findsOneWidget);
      expect(
        find.text(
          'Great job! You stayed within your budget and saved ₹1,500 this month.',
        ),
        findsOneWidget,
      );
      expect(find.text('₹6,000'), findsOneWidget);
      expect(find.text('₹4,500'), findsOneWidget);
      expect(find.text('₹1,500'), findsOneWidget);
      expect(
        find.textContaining('separate from your bank-account savings'),
        findsOneWidget,
      );

      await tester.runAsync(() async {
        await pumpEventQueue(times: 40);
        await deleteDirCleanly(tempDir);
      });
    });

    testWidgets('BudgetManagementScreen updates heading dynamically, handles rollover & shows history', (tester) async {
      var simulatedNow = DateTime(2026, 11, 30, 23, 55);
      late AppState state;
      await tester.runAsync(() async {
        state = AppState();
        state.setStorageDirOverrideForTesting(tempDir);
        state.setNowProviderForTesting(() => simulatedNow);
        DateRestriction.setNowProviderForTesting(() => simulatedNow);
        await state.setUserProfile(
          name: 'UI User',
          email: 'ui@spentee.local',
          uid: 'local_ui_cycle_user',
        );
        await state.addTransaction(makeTx(
          id: 'tx_ui_inc2',
          amount: 50000,
          category: 'Salary',
          type: TransactionType.income,
          date: DateTime(2026, 11, 1),
        ));
        await state.addBudget(Budget(
          id: 'b_nov_food',
          category: 'Food & Drinks',
          limitAmount: 3000,
          year: 2026,
          month: 11,
        ));
        await state.addTransaction(makeTx(
          id: 'tx_nov_f',
          amount: 1200,
          category: 'Food & Drinks',
          date: DateTime(2026, 11, 10),
        ));
      });

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: BudgetManagementScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // Never shows hardcoded October 2026
      expect(find.text('October 2026 Budget'), findsNothing);
      expect(find.text('November 2026 Budget'), findsOneWidget);
      expect(
        find.text(
          'Great job! You stayed within your budget and saved ₹1,800 this month.',
        ),
        findsOneWidget,
      );

      // Simulate midnight -> December 1 resume
      simulatedNow = DateTime(2026, 12, 1, 8, 0);
      DateRestriction.setNowProviderForTesting(() => simulatedNow);
      await tester.runAsync(() => state.checkForNewMonthOnResume());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('December 2026 Budget'), findsOneWidget);
      expect(find.text('₹0 spent'), findsOneWidget);
      expect(find.text('₹3,000 left of ₹3,000'), findsOneWidget);

      // Previous month summary remains accessible & switching back displays November intact
      await tester.tap(find.byKey(const ValueKey('budget_prev_month_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('November 2026 Budget'), findsOneWidget);
      expect(find.text('Historical Record'), findsOneWidget);
      expect(find.text('₹1,200 spent'), findsOneWidget);
      expect(
        find.text(
          'Great job! You stayed within your budget and saved ₹1,800 in November 2026.',
        ),
        findsOneWidget,
      );

      await tester.runAsync(() async {
        await pumpEventQueue(times: 40);
        await deleteDirCleanly(tempDir);
      });
    });

    testWidgets('SpenteeApp checks monthly rollover on AppLifecycleState.resumed', (tester) async {
      var simulatedNow = DateTime(2026, 11, 30, 23, 59);
      late AppState state;
      await tester.runAsync(() async {
        state = AppState();
        state.setStorageDirOverrideForTesting(tempDir);
        state.setNowProviderForTesting(() => simulatedNow);
        DateRestriction.setNowProviderForTesting(() => simulatedNow);
        await state.setUserProfile(
          name: 'Lifecycle User',
          email: 'life@spentee.local',
          uid: 'local_lifecycle_user',
        );
        await state.addBudget(Budget(
          id: 'b_life_food',
          category: 'Food & Drinks',
          limitAmount: 4000,
          year: 2026,
          month: 11,
        ));
      });

      await tester.pumpWidget(SpenteeApp(appState: state));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(state.budgetsForMonth(2026, 12), isEmpty);

      // Advance clock to Dec 1 and simulate valid Flutter lifecycle pause -> resume transitions
      simulatedNow = DateTime(2026, 12, 1, 0, 5);
      await tester.runAsync(() async {
        final rolloverDone = Completer<void>();
        void onStateChanged() {
          if (state.budgetsForMonth(2026, 12).isNotEmpty &&
              !rolloverDone.isCompleted) {
            rolloverDone.complete();
          }
        }
        state.addListener(onStateChanged);
        try {
          tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
          tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
          tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await rolloverDone.future.timeout(const Duration(seconds: 5));
          await pumpEventQueue(times: 40);
        } finally {
          state.removeListener(onStateChanged);
        }
      });
      await tester.pump();

      final decBudgets = state.budgetsForMonth(2026, 12);
      expect(decBudgets.length, 1);
      expect(decBudgets.first.limitAmount, 4000.0);

      await tester.runAsync(() async {
        await pumpEventQueue(times: 40);
        await deleteDirCleanly(tempDir);
      });
    });

    testWidgets('AnalyticsScreen navigates dynamically across year boundary (Jan 2027 <-> Dec 2026)', (tester) async {
      final jan2027 = DateTime(2027, 1, 15);
      late AppState state;
      await tester.runAsync(() async {
        state = await createIsolatedState(jan2027);
        await state.addTransaction(makeTx(
          id: 'tx_dec_analytics',
          amount: 2500,
          category: 'Food & Drinks',
          date: DateTime(2026, 12, 20),
        ));
      });

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: AnalyticsScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('January 2027'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('December 2026'), findsOneWidget);
      expect(find.text('₹2500'), findsNWidgets(2));

      await tester.runAsync(() async {
        await pumpEventQueue(times: 40);
        await deleteDirCleanly(tempDir);
      });
    });
  });
}
