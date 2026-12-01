import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/roast.dart';
import 'package:spentee/models/savings_goal.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/analytics_screen.dart';
import 'package:spentee/screens/category_breakdown_screen.dart';
import 'package:spentee/screens/chat_screen.dart';
import 'package:spentee/screens/insights_screen.dart';
import 'package:spentee/screens/roast_screen.dart';
import 'package:spentee/services/financial_calculator.dart';
import 'package:spentee/services/financial_intelligence_engine.dart';
import 'package:spentee/services/roast_engine.dart';
import 'package:spentee/services/roast_library.dart';
import 'package:spentee/state/app_state.dart';

Future<void> _seedTransactions(AppState appState, List<Transaction> txs) async {
  final dir = Directory.systemTemp.createTempSync('spentee_batch3_test_');
  appState.setStorageDirOverrideForTesting(dir);
  await appState.setOpeningBalance(500000.0);
  for (final tx in txs) {
    final activeVersion = tx.isDeleted ? tx.copyWith(isDeleted: false) : tx;
    await appState.addTransaction(activeVersion);
    if (tx.isDeleted) {
      await appState.deleteTransaction(tx.id);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 3 - Analytics, Insights & Roast Mathematics Tests', () {
    // ──────────────────────────────────────────────────────────────────────────
    // ISSUE 5: Cross-Engine Financial Calculation Parity
    // ──────────────────────────────────────────────────────────────────────────
    test(
        'Issue 5.1: Cross-engine parity across AppState, FinancialCalculator, RoastCalculationData, and FinancialIntelligenceEngine',
        () async {
      final appState = AppState();
      final fixedNow = DateTime(2026, 11, 20, 14, 0);
      appState.setNowProviderForTesting(() => fixedNow);

      final txs = <Transaction>[
        // Income: ₹60,000
        Transaction(
          id: 'inc_1',
          title: 'Monthly Salary',
          amount: 60000.0,
          type: TransactionType.income,
          category: 'Salary',
          icon: Icons.wallet,
          categoryColor: Colors.green,
          date: DateTime(2026, 11, 1, 9, 0),
        ),
        // Ordinary expense: ₹1,200
        Transaction(
          id: 'exp_food',
          title: 'Lunch Out',
          amount: 1200.0,
          type: TransactionType.expense,
          category: 'Food & Dining',
          icon: Icons.restaurant,
          categoryColor: Colors.orange,
          date: DateTime(2026, 11, 20, 12, 30),
        ),
        // Ordinary expense whose title contains "transfer" — must NOT be hidden as transfer!
        Transaction(
          id: 'exp_title_transfer',
          title: 'Airport transfer cab',
          amount: 800.0,
          type: TransactionType.expense,
          category: 'Transport',
          icon: Icons.local_taxi,
          categoryColor: Colors.blue,
          date: DateTime(2026, 11, 10, 10, 0),
        ),
        // Ordinary expense whose title contains "lend" — must NOT be hidden as lending!
        Transaction(
          id: 'exp_title_lend',
          title: 'Book: Why We Lend',
          amount: 500.0,
          type: TransactionType.expense,
          category: 'Shopping',
          icon: Icons.book,
          categoryColor: Colors.purple,
          date: DateTime(2026, 11, 12, 16, 0),
        ),
        // Soft-deleted expense — MUST be excluded everywhere
        Transaction(
          id: 'exp_deleted',
          title: 'Deleted Laptop',
          amount: 45000.0,
          type: TransactionType.expense,
          category: 'Shopping',
          icon: Icons.laptop,
          categoryColor: Colors.purple,
          date: DateTime(2026, 11, 20, 11, 0),
          isDeleted: true,
        ),
        // Transfer & Investment — excluded from expenses & income
        Transaction(
          id: 'tx_transfer',
          title: 'Own Account Transfer',
          amount: 10000.0,
          type: TransactionType.transfer,
          category: 'Own Account Transfer',
          icon: Icons.swap_horiz,
          categoryColor: Colors.cyan,
          date: DateTime(2026, 11, 5, 9, 0),
        ),
        Transaction(
          id: 'tx_invest',
          title: 'Mutual Fund / SIP',
          amount: 5000.0,
          type: TransactionType.transfer,
          category: 'Mutual Fund / SIP',
          icon: Icons.trending_up,
          categoryColor: Colors.teal,
          date: DateTime(2026, 11, 6, 9, 0),
        ),
        // Lending, borrowing & repayments — excluded from consumption expenses & earned income
        Transaction(
          id: 'tx_lent',
          title: 'Lent to Friend',
          amount: 3000.0,
          type: TransactionType.lent,
          category: 'Money Lent',
          icon: Icons.handshake,
          categoryColor: Colors.amber,
          date: DateTime(2026, 11, 7, 9, 0),
        ),
        Transaction(
          id: 'tx_borrowed',
          title: 'Borrowed Short Term',
          amount: 4000.0,
          type: TransactionType.borrowed,
          category: 'Money Borrowed',
          icon: Icons.handshake,
          categoryColor: Colors.orange,
          date: DateTime(2026, 11, 8, 9, 0),
        ),
        Transaction(
          id: 'tx_repay_rec',
          title: 'Repayment Received',
          amount: 1500.0,
          type: TransactionType.repaymentReceived,
          category: 'Repayment Received',
          icon: Icons.call_received,
          categoryColor: Colors.green,
          date: DateTime(2026, 11, 9, 9, 0),
        ),
        // Period-scoped refund inside November: ₹300 Shopping refund -> Shopping net = ₹200 (500 - 300)
        Transaction(
          id: 'tx_refund_nov',
          title: 'Bookstore Return Refund',
          amount: 300.0,
          type: TransactionType.income,
          category: 'Shopping',
          icon: Icons.replay,
          categoryColor: Colors.green,
          date: DateTime(2026, 11, 15, 11, 0),
        ),
        // Refund from PREVIOUS month (October) — must NOT affect November spending!
        Transaction(
          id: 'tx_refund_oct',
          title: 'October Refund',
          amount: 2000.0,
          type: TransactionType.income,
          category: 'Shopping',
          icon: Icons.replay,
          categoryColor: Colors.green,
          date: DateTime(2026, 10, 15, 11, 0),
        ),
      ];

      await _seedTransactions(appState, txs);

      // Expected November totals:
      // Income = 60,000 (refunds, borrowed, repayments excluded)
      // Gross Expense = 1,200 + 800 + 500 = 2,500
      // November Refunds = 300 -> Net Expense = 2,200
      // Today (Nov 20) Expense = 1,200 (deleted 45,000 excluded)
      const expectedNovIncome = 60000.0;
      const expectedNovExpense = 2200.0;
      const expectedTodayExpense = 1200.0;

      expect(appState.monthIncome, expectedNovIncome);
      expect(appState.monthExpense, expectedNovExpense);
      expect(appState.todaySpending, expectedTodayExpense);

      final calcNov = FinancialCalculator.forMonth(appState.transactions, 2026, 11);
      expect(calcNov.totalIncome, expectedNovIncome);
      expect(calcNov.totalExpense, expectedNovExpense);
      expect(calcNov.totalRefunds, 300.0);

      final roastCalc = RoastCalculationData.compute(
        transactions: appState.transactions,
        referenceDate: fixedNow,
      );
      expect(roastCalc.thisMonthIncome, expectedNovIncome);
      expect(roastCalc.thisMonthExpense, expectedNovExpense);
      expect(roastCalc.todayExpense, expectedTodayExpense);
      expect(roastCalc.totalRefunds, 300.0);

      final aiInsights =
          FinancialIntelligenceEngine.instance.generatePersonalizedInsights(
        transactions: appState.transactions,
        budgets: const [],
        referenceDate: fixedNow,
      );
      expect(aiInsights.totalIncome, expectedNovIncome);
      expect(aiInsights.totalExpense, expectedNovExpense);

      final categorySum = aiInsights.categoryExpenses.values
          .fold<double>(0.0, (sum, v) => sum + v);
      expect(categorySum, closeTo(aiInsights.totalExpense, 0.001));
    });

    // ──────────────────────────────────────────────────────────────────────────
    // ISSUE 6: Roast Math, Formatting, Overspending %, RoastScreen & PlanData
    // ──────────────────────────────────────────────────────────────────────────
    test(
        'Issue 6.1: Roast templates never emit double %%, ₹₹, or unreplaced placeholders & compute 20% overrun on 6000/5000',
        () {
      final fixedNow = DateTime(2026, 11, 15, 18, 0);
      final txs = <Transaction>[
        Transaction(
          id: 'r_food_1',
          title: 'Dinner Feast',
          amount: 4200.0,
          type: TransactionType.expense,
          category: 'Food & Dining',
          icon: Icons.restaurant,
          categoryColor: Colors.orange,
          date: DateTime(2026, 11, 10),
        ),
        Transaction(
          id: 'r_food_2',
          title: 'Weekend Brunch',
          amount: 1800.0,
          type: TransactionType.expense,
          category: 'Food & Dining',
          icon: Icons.restaurant,
          categoryColor: Colors.orange,
          date: DateTime(2026, 11, 12),
        ),
        Transaction(
          id: 'r_trans_1',
          title: 'Metro Pass',
          amount: 500.0,
          type: TransactionType.expense,
          category: 'Transport',
          icon: Icons.subway,
          categoryColor: Colors.blue,
          date: DateTime(2026, 11, 13),
        ),
        Transaction(
          id: 'r_inc_1',
          title: 'Salary',
          amount: 50000.0,
          type: TransactionType.income,
          category: 'Salary',
          icon: Icons.wallet,
          categoryColor: Colors.green,
          date: DateTime(2026, 11, 1),
        ),
      ];
      final budgets = [
        Budget(
          id: 'b_food',
          category: 'Food & Dining',
          limitAmount: 5000.0,
          year: 2026,
          month: 11,
        ),
      ];

      final calc = RoastCalculationData.compute(
        transactions: txs,
        budgets: budgets,
        referenceDate: fixedNow,
      );

      // ₹6,000 spent vs ₹5,000 limit = 120% used, 20% overspent!
      expect(calc.overrunAmount, 1000.0);
      expect(calc.overrunRatio, closeTo(1.2, 0.0001));
      expect(calc.overrunExcessPercent, closeTo(20.0, 0.0001));
      expect(calc.topCategoryMonthRatio, inInclusiveRange(0.0, 1.0));

      for (final intensity in RoastIntensity.values) {
        final candidates = DynamicRoastEngine.getMatchingRoasts(
          transactions: txs,
          budgets: budgets,
          intensity: intensity,
          language: 'English',
          referenceDate: fixedNow,
        );
        expect(candidates, isNotEmpty);
        for (final item in candidates) {
          expect(item.text.contains('%%'), isFalse,
              reason: 'Double % in roast ${item.id}: ${item.text}');
          expect(item.text.contains('₹₹'), isFalse,
              reason: 'Double ₹ in roast ${item.id}: ${item.text}');
          expect(RegExp(r'\{[a-zA-Z_]+\}').hasMatch(item.text), isFalse,
              reason: 'Unreplaced placeholder in ${item.id}: ${item.text}');
          if (item.id == 'tmpl_bud_03') {
            expect(item.text, contains('20%'));
            expect(item.text.contains('120%'), isFalse);
          }
        }
      }
    });

    test(
        'Issue 6.2: All data-driven RoastLibrary templates resolve cleanly for all intensities',
        () {
      for (final intensity in RoastIntensity.values) {
        final templates =
            RoastLibrary.getDataDrivenTemplates('English', intensity: intensity);
        for (final t in templates) {
          expect(t.text.contains('₹{'), isFalse,
              reason: 'Redundant ₹ prefix before placeholder in ${t.id}');
          expect(t.text.contains('{percentage}%'), isFalse,
              reason: 'Redundant % suffix after placeholder in ${t.id}');
        }
      }
    });

    testWidgets(
        'Issue 6.3: RoastScreen monthly suggestion ignores historical months and deleted expenses',
        (tester) async {
      final appState = AppState();
      final fixedNow = DateTime(2026, 11, 20, 10, 0);
      appState.setNowProviderForTesting(() => fixedNow);

      await tester.runAsync(() => _seedTransactions(appState, [
        // Historical October spend (₹1,00,000) must NOT inflate November suggestion
        Transaction(
          id: 'oct_exp',
          title: 'October Car Repair',
          amount: 100000.0,
          type: TransactionType.expense,
          category: 'Transport',
          icon: Icons.directions_car,
          categoryColor: Colors.blue,
          date: DateTime(2026, 10, 15),
        ),
        // Soft-deleted November expense (₹50,000) must be ignored
        Transaction(
          id: 'nov_del',
          title: 'Deleted Watch',
          amount: 50000.0,
          type: TransactionType.expense,
          category: 'Shopping',
          icon: Icons.watch,
          categoryColor: Colors.purple,
          date: DateTime(2026, 11, 5),
          isDeleted: true,
        ),
        // Current month Food expenses = ₹2,000 total -> 15% = ₹300 this month
        Transaction(
          id: 'nov_1',
          title: 'Food A',
          amount: 800.0,
          type: TransactionType.expense,
          category: 'Food & Dining',
          icon: Icons.restaurant,
          categoryColor: Colors.orange,
          date: DateTime(2026, 11, 14),
        ),
        Transaction(
          id: 'nov_2',
          title: 'Food B',
          amount: 700.0,
          type: TransactionType.expense,
          category: 'Food & Dining',
          icon: Icons.restaurant,
          categoryColor: Colors.orange,
          date: DateTime(2026, 11, 16),
        ),
        Transaction(
          id: 'nov_3',
          title: 'Food C',
          amount: 500.0,
          type: TransactionType.expense,
          category: 'Food & Dining',
          icon: Icons.restaurant,
          categoryColor: Colors.orange,
          date: DateTime(2026, 11, 18),
        ),
      ]));

      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: RoastScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
            'Trimming 15% off your Food & Dining spend can save ₹300 this month.'),
        findsOneWidget,
      );
    });

    test(
        'Issue 6.4: FinancialIntelligenceEngine savings plan produces proportional splits summing strictly to targetAmount',
        () {
      final fixedNow = DateTime(2026, 11, 18, 12, 0);
      final txs = <Transaction>[
        Transaction(
          id: 'p_food',
          title: 'Dining',
          amount: 3000.0,
          type: TransactionType.expense,
          category: 'Food & Dining',
          icon: Icons.restaurant,
          categoryColor: Colors.orange,
          date: DateTime(2026, 11, 10),
        ),
        Transaction(
          id: 'p_shop',
          title: 'Shopping',
          amount: 2000.0,
          type: TransactionType.expense,
          category: 'Shopping',
          icon: Icons.shopping_bag,
          categoryColor: Colors.purple,
          date: DateTime(2026, 11, 12),
        ),
        Transaction(
          id: 'p_ent',
          title: 'Movies',
          amount: 1000.0,
          type: TransactionType.expense,
          category: 'Entertainment',
          icon: Icons.movie,
          categoryColor: Colors.blue,
          date: DateTime(2026, 11, 14),
        ),
      ];

      final res = FinancialIntelligenceEngine.instance.evaluateQuery(
        query: 'How can I save ₹1500 this month?',
        transactions: txs,
        budgets: const [],
        savingsGoals: const [],
        userConsented: true,
        referenceDate: fixedNow,
      );

      expect(res, isNotNull);
      expect(res!.hasPlanCard, isTrue);
      final plan = res.planData!;
      final needs = plan['needs'] as Map;
      final wants = plan['wants'] as Map;
      final savings = plan['savings'] as Map;

      double parseRupees(String formatted) =>
          double.parse(formatted.replaceAll(RegExp(r'[₹,]'), ''));

      final sumAmounts = parseRupees(needs['amount'] as String) +
          parseRupees(wants['amount'] as String) +
          parseRupees(savings['amount'] as String);
      expect(sumAmounts, 1500.0);

      final sumPct = (needs['percent'] as num).toDouble() +
          (wants['percent'] as num).toDouble() +
          (savings['percent'] as num).toDouble();
      expect(sumPct, closeTo(1.0, 0.0001));
    });

    // ──────────────────────────────────────────────────────────────────────────
    // ISSUE 7: Insights Category Breakdown Reconciliation & Top 6 + Others
    // ──────────────────────────────────────────────────────────────────────────
    test(
        'Issue 7.1: Largest-remainder percentage allocation sums strictly to 100%',
        () {
      // Equal 3-way split: naive .round() gives 33 + 33 + 33 = 99%!
      final threeWay =
          FinancialCalculator.allocateWholePercentages([1000.0, 1000.0, 1000.0]);
      expect(threeWay.reduce((a, b) => a + b), 100);
      expect(threeWay, [34, 33, 33]);

      // Uneven 7-way split with tiny tail categories
      final sevenWay = FinancialCalculator.allocateWholePercentages(
          [333.0, 333.0, 333.0, 1.0, 1.0, 1.0, 1.0]);
      expect(sevenWay.reduce((a, b) => a + b), 100);
    });

    testWidgets(
        'Issue 7.2: InsightsScreen aggregates Top 6 + Others, reconciles amounts to Total Spent and percentages to 100%, and opens Others breakdown',
        (tester) async {
      final appState = AppState();
      final fixedNow = DateTime(2026, 11, 20, 12, 0);
      appState.setNowProviderForTesting(() => fixedNow);

      // Create 8 distinct categories in November 2026 (equal/non-round amounts)
      final categories = [
        ('Food & Dining', 3000.0),
        ('Shopping', 2500.0),
        ('Transport', 2000.0),
        ('Bills & Utilities', 1500.0),
        ('Groceries', 1000.0),
        ('Entertainment', 800.0),
        ('Health & Care', 400.0),
        ('Education', 300.0),
      ];

      final txs = <Transaction>[
        for (int i = 0; i < categories.length; i++)
          Transaction(
            id: 'cat_tx_$i',
            title: 'Expense $i',
            amount: categories[i].$2,
            type: TransactionType.expense,
            category: categories[i].$1,
            icon: Icons.receipt,
            categoryColor: Colors.blue,
            date: DateTime(2026, 11, 10 + i),
          ),
      ];
      await tester.runAsync(() => _seedTransactions(appState, txs));

      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: InsightsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Total Spent = 3000+2500+2000+1500+1000+800+400+300 = 11,500
      expect(find.textContaining('11,500'), findsWidgets);

      // Top 6 items remain individually listed
      for (int i = 0; i < 6; i++) {
        expect(
          find.byKey(ValueKey('category_breakdown_item_${categories[i].$1}')),
          findsOneWidget,
        );
      }

      // Categories 7 & 8 (400 + 300 = ₹700) roll into 'Others'
      final othersFinder =
          find.byKey(const ValueKey('category_breakdown_item_Others'));
      expect(othersFinder, findsOneWidget);
      expect(find.text('₹700'), findsOneWidget);

      // Tapping 'Others' opens CategoryBreakdownScreen containing both tail transactions
      await tester.ensureVisible(othersFinder);
      await tester.tap(othersFinder);
      await tester.pumpAndSettle();

      expect(find.byType(CategoryBreakdownScreen), findsOneWidget);
      expect(find.text('Transactions (2)'), findsOneWidget);
      expect(find.textContaining('700'), findsWidgets);
    });

    // ──────────────────────────────────────────────────────────────────────────
    // ISSUE 8: Zero-Baseline Comparison Logic Across Insights, Analytics & AI
    // ──────────────────────────────────────────────────────────────────────────
    test(
        'Issue 8.1: FinancialCalculator.comparePeriods handles 0 baselines and -100% drops safely',
        () {
      final bothZero =
          FinancialCalculator.comparePeriods(current: 0.0, previous: 0.0);
      expect(bothZero.isBothZero, isTrue);
      expect(bothZero.roundedPercent, 0);

      final zeroPrev =
          FinancialCalculator.comparePeriods(current: 2500.0, previous: 0.0);
      expect(zeroPrev.isNewActivity, isTrue);
      expect(zeroPrev.roundedPercent, isNull);
      expect(zeroPrev.exactPercent, isNull);

      final fullDrop =
          FinancialCalculator.comparePeriods(current: 0.0, previous: 2500.0);
      expect(fullDrop.isFullDrop, isTrue);
      expect(fullDrop.roundedPercent, -100);
      expect(fullDrop.exactPercent, -100.0);

      final increase =
          FinancialCalculator.comparePeriods(current: 1500.0, previous: 1000.0);
      expect(increase.roundedPercent, 50);
    });

    testWidgets(
        'Issue 8.2: InsightsScreen & AnalyticsScreen never show "+0% from last month" on ₹0 baseline and show -100% on full drop',
        (tester) async {
      final appState = AppState();
      final fixedNow = DateTime(2026, 11, 20, 12, 0);
      appState.setNowProviderForTesting(() => fixedNow);

      // Scenario A: November has spending & income, October has ₹0 baseline
      await tester.runAsync(() => _seedTransactions(appState, [
        Transaction(
          id: 'nov_inc',
          title: 'Salary',
          amount: 40000.0,
          type: TransactionType.income,
          category: 'Salary',
          icon: Icons.wallet,
          categoryColor: Colors.green,
          date: DateTime(2026, 11, 1),
        ),
        Transaction(
          id: 'nov_exp',
          title: 'Rent',
          amount: 12000.0,
          type: TransactionType.expense,
          category: 'Bills & Utilities',
          icon: Icons.home,
          categoryColor: Colors.blue,
          date: DateTime(2026, 11, 5),
        ),
      ]));

      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: InsightsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('+0% from last month'), findsNothing);
      expect(find.text('New income (₹0 last month)'), findsOneWidget);
      expect(find.text('New spending (₹0 last month)'), findsOneWidget);

      // Switch to Day mode -> uses 'yesterday' baseline copy, never 'last month'
      await tester.tap(find.byKey(const ValueKey('period_selector_pill')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tab_day')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cal_today_shortcut')));
      await tester.pumpAndSettle();
      expect(find.textContaining('yesterday'), findsWidgets);

      // Scenario B: AnalyticsScreen on same state displays New spending, not hidden/0%
      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: AnalyticsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('New spending (₹0 last month)'), findsOneWidget);
    });

    testWidgets(
        'Issue 8.3: InsightsScreen shows -100% when previous month had spending and current month has ₹0',
        (tester) async {
      final appState = AppState();
      final fixedNow = DateTime(2026, 11, 20, 12, 0);
      appState.setNowProviderForTesting(() => fixedNow);

      await tester.runAsync(() => _seedTransactions(appState, [
        Transaction(
          id: 'oct_exp',
          title: 'Old Spend',
          amount: 5000.0,
          type: TransactionType.expense,
          category: 'Shopping',
          icon: Icons.shopping_bag,
          categoryColor: Colors.purple,
          date: DateTime(2026, 10, 12),
        ),
      ]));

      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: InsightsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('-100% from last month'), findsOneWidget);
    });

    test(
        'Issue 8.4: Spentee AI comparison query never emits "(+N/A%)" when previous month is ₹0 and computes -100% when current month is ₹0',
        () {
      final fixedNow = DateTime(2026, 11, 15, 12, 0);

      // Case 1: Prev month ₹0, Current month ₹4,500
      final newSpendingRes = FinancialIntelligenceEngine.instance.evaluateQuery(
        query: 'Compare this month with last month',
        transactions: [
          Transaction(
            id: 'c1',
            title: 'Groceries',
            amount: 4500.0,
            type: TransactionType.expense,
            category: 'Groceries',
            icon: Icons.shopping_basket,
            categoryColor: Colors.green,
            date: DateTime(2026, 11, 10),
          ),
        ],
        budgets: const [],
        savingsGoals: const [],
        userConsented: true,
        referenceDate: fixedNow,
      );
      expect(newSpendingRes, isNotNull);
      expect(newSpendingRes!.text.contains('N/A%'), isFalse);
      expect(newSpendingRes.text, contains('New spending'));

      // Case 2: Prev month ₹4,500, Current month ₹0 -> -100.0%
      final dropRes = FinancialIntelligenceEngine.instance.evaluateQuery(
        query: 'Compare this month with last month',
        transactions: [
          Transaction(
            id: 'c2',
            title: 'Last Month Groceries',
            amount: 4500.0,
            type: TransactionType.expense,
            category: 'Groceries',
            icon: Icons.shopping_basket,
            categoryColor: Colors.green,
            date: DateTime(2026, 10, 10),
          ),
        ],
        budgets: const [],
        savingsGoals: const [],
        userConsented: true,
        referenceDate: fixedNow,
      );
      expect(dropRes, isNotNull);
      expect(dropRes!.text, contains('-100.0%'));
    });

    testWidgets(
        'Issue 8.5: SuggestedPlanCard renders normalized proportional plan from FinancialIntelligenceEngine cleanly',
        (tester) async {
      final res = FinancialIntelligenceEngine.instance.evaluateQuery(
        query: 'How can I save ₹1000 this month?',
        transactions: const [],
        budgets: const [],
        savingsGoals: const [],
        userConsented: true,
        referenceDate: DateTime(2026, 11, 20),
      );
      expect(res, isNotNull);
      expect(res!.hasPlanCard, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SuggestedPlanCard(planData: res.planData!),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Suggested Plan for ₹1,000'), findsOneWidget);
      expect(find.text('₹500'), findsOneWidget);
      expect(find.text('₹300'), findsOneWidget);
      expect(find.text('₹200'), findsOneWidget);

      final goal = SavingsGoal(
        id: 'g1',
        title: 'Goal',
        targetAmount: 1000,
        currentAmount: 1000,
        createdAt: DateTime(2026, 11, 1),
      );
      final calc = RoastCalculationData.compute(
        transactions: [
          Transaction(
            id: 'pm_1',
            title: 'Last Month',
            amount: 5000,
            type: TransactionType.expense,
            category: 'Shopping',
            icon: Icons.shopping_bag,
            categoryColor: Colors.purple,
            date: DateTime(2026, 10, 15),
          ),
        ],
        savingsGoals: [goal],
        referenceDate: DateTime(2026, 11, 20),
      );
      expect(calc.prevMonthExpense, 5000.0);
      expect(calc.thisMonthExpense, 0.0);
      expect(calc.hasGoalReached, isTrue);
    });
  });
}
