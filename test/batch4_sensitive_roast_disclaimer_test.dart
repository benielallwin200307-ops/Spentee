import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/config/app_config.dart';
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/category_model.dart';
import 'package:spentee/models/roast.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/chat_screen.dart';
import 'package:spentee/screens/insights_screen.dart';
import 'package:spentee/screens/roast_screen.dart';
import 'package:spentee/services/financial_intelligence_engine.dart';
import 'package:spentee/services/roast_engine.dart';
import 'package:spentee/services/sensitive_spending_classifier.dart';
import 'package:spentee/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 4 – Issues 14 & 15: Sensitive Spending Protection & Disclaimers', () {
    test('SensitiveSpendingClassifier protects family, parents, health, rent, bills, EMI, and ambiguous custom categories without blocking restaurant', () {
      expect(SensitiveSpendingClassifier.isSensitiveCategory('Health & Care'), isTrue);
      expect(SensitiveSpendingClassifier.isSensitiveCategory('Family Support'), isTrue);
      expect(SensitiveSpendingClassifier.isSensitiveCategory("Parents' Expenses"), isTrue);
      expect(SensitiveSpendingClassifier.isSensitiveCategory('Rent'), isTrue);
      expect(SensitiveSpendingClassifier.isSensitiveCategory('Bills & Utilities'), isTrue);
      expect(SensitiveSpendingClassifier.isSensitiveCategory('Home Loan EMI'), isTrue);

      // Word-boundary protection: "Restaurant" contains substring "rent" but must NOT falsely match Rent
      expect(SensitiveSpendingClassifier.isSensitiveCategory('Restaurant'), isFalse);
      expect(SensitiveSpendingClassifier.isRoastSafeCategory('Restaurant'), isTrue);
      expect(SensitiveSpendingClassifier.isRoastSafeCategory('Shopping'), isTrue);

      // Ambiguous unknown custom category is NOT roast-safe
      expect(SensitiveSpendingClassifier.isRoastSafeCategory('Personal Envelope'), isFalse);

      // Custom category named benignly but holding sensitive medical/rent transactions
      final customMedicalTxs = [
        Transaction(
          id: 't1',
          title: 'Hospital Pharmacy Checkup',
          amount: 4500,
          date: DateTime(2026, 12, 1),
          category: 'Monthly Extras',
          icon: Icons.medical_services_rounded,
          categoryColor: Colors.red,
          type: TransactionType.expense,
        ),
      ];
      expect(
        SensitiveSpendingClassifier.isSensitiveCategory(
          'Monthly Extras',
          transactions: customMedicalTxs,
        ),
        isTrue,
      );
      expect(
        SensitiveSpendingClassifier.isSensitiveCategory(
          'Envelope X',
          categoryItem: CategoryItem(
            id: 'c1',
            name: 'Envelope X',
            isExpense: true,
            isCustom: true,
            icon: Icons.family_restroom_rounded,
            color: Colors.teal,
          ),
        ),
        isTrue,
      );
    });

    test('DynamicRoastEngine never mocks sensitive categories or sensitive budget overruns', () {
      final now = DateTime(2026, 12, 10, 12, 0);
      final sensitiveTxs = [
        Transaction(
          id: 's1',
          title: 'Hospital Surgery Bill',
          amount: 25000,
          date: now,
          category: 'Health & Care',
          icon: Icons.medical_services_rounded,
          categoryColor: Colors.red,
          type: TransactionType.expense,
        ),
        Transaction(
          id: 's2',
          title: 'Sent money to parents',
          amount: 15000,
          date: now,
          category: 'Family Support',
          icon: Icons.family_restroom_rounded,
          categoryColor: Colors.blue,
          type: TransactionType.expense,
        ),
        Transaction(
          id: 's3',
          title: 'House Rent',
          amount: 18000,
          date: now,
          category: 'Rent',
          icon: Icons.home_rounded,
          categoryColor: Colors.orange,
          type: TransactionType.expense,
        ),
      ];

      final sensitiveBudgets = [
        Budget(
          id: 'b_health',
          category: 'Health & Care',
          limitAmount: 5000,
          period: 'Monthly',
          year: 2026,
          month: 12,
        ),
      ];

      for (final intensity in RoastIntensity.values) {
        final roast = DynamicRoastEngine.generateRoast(
          transactions: sensitiveTxs,
          budgets: sensitiveBudgets,
          intensity: intensity,
          referenceDate: now,
        );
        expect(roast.situation, isNot(RoastCategory.budgetOverrun));
        expect(roast.situation, isNot(RoastCategory.budgetOverspending));
        expect(roast.situation, isNot(RoastCategory.lifestyle));
        expect(roast.situation, isNot(RoastCategory.categoryHeavy));
        expect(roast.text.toLowerCase(), isNot(contains('health & care')));
        expect(roast.text.toLowerCase(), isNot(contains('family support')));
        expect(roast.text.toLowerCase(), isNot(contains('rent')));
      }
    });

    test('FinancialIntelligenceEngine excludes sensitive categories from savings trim recommendations', () {
      final now = DateTime(2026, 12, 10, 12, 0);
      final txs = [
        Transaction(
          id: 'e1',
          title: 'Medicine',
          amount: 12000,
          date: now,
          category: 'Health & Care',
          icon: Icons.medical_services_rounded,
          categoryColor: Colors.red,
          type: TransactionType.expense,
        ),
        Transaction(
          id: 'e2',
          title: 'Parents Transfer',
          amount: 10000,
          date: now,
          category: 'Parents Support',
          icon: Icons.family_restroom_rounded,
          categoryColor: Colors.blue,
          type: TransactionType.expense,
        ),
        Transaction(
          id: 'd1',
          title: 'Sneakers & Jacket',
          amount: 4000,
          date: now,
          category: 'Shopping',
          icon: Icons.shopping_bag,
          categoryColor: Colors.purple,
          type: TransactionType.expense,
        ),
      ];

      final res = FinancialIntelligenceEngine.instance.evaluateQuery(
        query: 'How can I save ₹1000 this month?',
        transactions: txs,
        budgets: const [],
        savingsGoals: const [],
        userConsented: true,
        referenceDate: now,
      );

      expect(res, isNotNull);
      expect(res!.text, contains('Shopping'));
      expect(res.text, isNot(contains('Health & Care')));
      expect(res.text, isNot(contains('Parents Support')));
      expect(res.text, contains(AppConfig.financialDisclaimer));
    });

    testWidgets('RoastScreen, InsightsScreen, ChatScreen, and SuggestedPlanCard render non-advisory disclaimer cleanly', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final appState = AppState();
      final fixedNow = DateTime(2026, 12, 12, 12, 0);
      appState.setNowProviderForTesting(() => fixedNow);
      await tester.runAsync(() async {
        await appState.addTransaction(Transaction(
          id: 'tx_h1',
          title: 'Clinic Bill',
          amount: 6000,
          date: fixedNow,
          category: 'Health & Care',
          icon: Icons.medical_services_rounded,
          categoryColor: Colors.red,
          type: TransactionType.expense,
        ));
      });

      // RoastScreen protects sensitive category & shows disclaimer
      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: RoastScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Trimming 15% off your Health & Care'), findsNothing);
      expect(find.textContaining(AppConfig.financialDisclaimer), findsOneWidget);

      // InsightsScreen AI card shows disclaimer
      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: InsightsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(AppConfig.financialDisclaimer), findsOneWidget);

      // ChatScreen welcome banner shows disclaimer
      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: ChatScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(AppConfig.financialDisclaimer), findsOneWidget);

      // SuggestedPlanCard shows disclaimer
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SuggestedPlanCard(
              planData: {
                'total': '₹5,000',
                'needs': {'label': 'Needs (50%)', 'amount': '₹2,500', 'percent': 0.5},
                'wants': {'label': 'Wants (30%)', 'amount': '₹1,500', 'percent': 0.3},
                'savings': {'label': 'Savings (20%)', 'amount': '₹1,000', 'percent': 0.2},
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(AppConfig.financialDisclaimer), findsOneWidget);
    });
  });
}
