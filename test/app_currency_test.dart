import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/home_screen.dart';
import 'package:spentee/screens/profile_screen.dart';
import 'package:spentee/services/financial_intelligence_engine.dart';
import 'package:spentee/services/motivation_engine.dart';
import 'package:spentee/services/notification_insights_engine.dart';
import 'package:spentee/services/roast_engine.dart';
import 'package:spentee/state/app_state.dart';
import 'package:spentee/utils/amount_validation.dart';
import 'package:spentee/utils/app_currency.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    AppCurrencies.activeCurrency = AppCurrencies.inr;
  });

  group('AppCurrencies registry and formatting', () {
    test('Supports all 8 requested currencies with INR selected by default', () {
      expect(AppCurrencies.defaultCode, 'INR');
      expect(AppCurrencies.defaultCurrency.badgeLabel, 'INR · ₹');
      expect(AppCurrencies.supported.length, 8);

      expect(
        AppCurrencies.supported.map((c) => c.pickerLabel).toList(),
        equals([
          'Indian rupee — INR (₹)',
          'US dollar — USD (\$)',
          'British pound — GBP (£)',
          'Euro — EUR (€)',
          'UAE dirham — AED (د.إ)',
          'Canadian dollar — CAD (CA\$)',
          'Australian dollar — AUD (A\$)',
          'Singapore dollar — SGD (S\$)',
        ]),
      );

      expect(
        AppCurrencies.formatAmount(125000, currency: AppCurrencies.inr),
        '₹1,25,000',
      );
      expect(
        AppCurrencies.formatAmount(125000, currency: AppCurrencies.usd),
        '\$125,000',
      );
      expect(
        AppCurrencies.formatAmount(125000, currency: AppCurrencies.gbp),
        '£125,000',
      );
      expect(
        AppCurrencies.formatAmount(125000, currency: AppCurrencies.eur),
        '€125,000',
      );
      expect(
        AppCurrencies.formatAmount(125000, currency: AppCurrencies.aed),
        'د.إ 125,000',
      );
      expect(
        AppCurrencies.formatAmount(125000, currency: AppCurrencies.cad),
        'CA\$125,000',
      );
      expect(
        AppCurrencies.formatAmount(125000, currency: AppCurrencies.aud),
        'A\$125,000',
      );
      expect(
        AppCurrencies.formatAmount(125000, currency: AppCurrencies.sgd),
        'S\$125,000',
      );
    });

    test('Compact axis values respect Lakhs for INR and Millions for other currencies', () {
      expect(
        AppCurrencies.formatCompactValue(150000, currency: AppCurrencies.inr),
        '1.5L',
      );
      expect(
        AppCurrencies.formatCompactValue(150000, currency: AppCurrencies.usd),
        '150K',
      );
      expect(
        AppCurrencies.formatCompactValue(1500000, currency: AppCurrencies.usd),
        '1.5M',
      );
    });
  });

  group('AppState currency persistence & cross-engine integration', () {
    test('Persists selected currency across restarts and isolates accounts on switch/logout', () async {
      final tempDir = await Directory.systemTemp.createTemp('spentee_currency_');
      try {
        final state1 = AppState();
        state1.setStorageDirOverrideForTesting(tempDir);
        await state1.setUserProfile(
          name: 'User A',
          email: 'a@example.com',
          uid: 'uid_currency_a',
        );
        expect(state1.currencyCode, 'INR');
        expect(state1.currencySymbol, '₹');

        await state1.setOpeningBalance(5000);
        state1.setCurrency('EUR');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(state1.currencyCode, 'EUR');
        expect(state1.currencySymbol, '€');
        // Numerical values are preserved directly (no FX conversion).
        expect(state1.openingBalance, 5000);
        expect(AppCurrencies.activeCurrency, AppCurrencies.eur);

        // Cold restart restores persisted EUR for uid_currency_a
        AppCurrencies.activeCurrency = AppCurrencies.inr;
        final restarted = AppState();
        restarted.setStorageDirOverrideForTesting(tempDir);
        await restarted.initFromStorage();
        expect(restarted.currencyCode, 'EUR');
        expect(restarted.currencySymbol, '€');

        // Switching to User B defaults cleanly to INR without leaking A's EUR
        await restarted.setUserProfile(
          name: 'User B',
          email: 'b@example.com',
          uid: 'uid_currency_b',
        );
        expect(restarted.currencyCode, 'INR');
        restarted.setCurrency('AED');
        await Future<void>.delayed(const Duration(milliseconds: 50));

        // Switch back to User A restores EUR
        await restarted.setUserProfile(
          name: 'User A',
          email: 'a@example.com',
          uid: 'uid_currency_a',
        );
        expect(restarted.currencyCode, 'EUR');
        expect(restarted.currencySymbol, '€');

        // Logout resets active session back to INR default
        await restarted.logout();
        expect(restarted.currencyCode, 'INR');
        expect(restarted.currencySymbol, '₹');
      } finally {
        for (int i = 0; i < 5; i++) {
          try {
            if (await tempDir.exists()) {
              await tempDir.delete(recursive: true);
            }
            break;
          } catch (_) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        }
      }
    });

    test('Engines and formatters render selected currency consistently without conversion', () {
      AppCurrencies.activeCurrency = AppCurrencies.sgd;

      final tx = Transaction(
        id: 't1',
        title: 'Lunch',
        amount: 45,
        type: TransactionType.expense,
        category: 'Food & Dining',
        icon: Icons.restaurant,
        categoryColor: Colors.orange,
        date: DateTime(2026, 12, 17, 12, 0),
      );
      expect(tx.formattedAmount, 'S\$45');
      expect(tx.displaySignedAmount, '-S\$45');
      expect(Budget.formatRupees(2500), 'S\$2,500');
      expect(AmountValidation.formatIndianRupees(2500), 'S\$2,500');

      final report = NotificationInsightsEngine.computeWeeklySummary(
        transactions: [tx],
        sundayCutoff: DateTime(2026, 12, 20, 11, 0),
      );
      expect(report.buildBody(currency: AppCurrencies.sgd), contains('S\$45'));
      expect(report.buildBody(currency: AppCurrencies.sgd).contains('₹'), isFalse);

      final roast = DynamicRoastEngine.generateRoast(
        transactions: [tx, tx.copyWith(id: 't2', amount: 1200)],
        currencySymbol: AppCurrencies.sgd.symbol,
        referenceDate: DateTime(2026, 12, 17, 13, 0),
      );
      expect(roast.text.contains('₹'), isFalse);

      final motivation = DynamicMotivationEngine.generateNotificationMotivation(
        transactions: [tx],
        currencySymbol: AppCurrencies.sgd.symbol,
        referenceDate: DateTime(2026, 12, 17, 13, 0),
      );
      expect(motivation.item.text.contains('₹'), isFalse);

      final aiResp = FinancialIntelligenceEngine.instance.evaluateQuery(
        query: 'How much did I spend this month?',
        transactions: [tx],
        budgets: const [],
        savingsGoals: const [],
        userConsented: true,
        referenceDate: DateTime(2026, 12, 17, 13, 0),
        currency: AppCurrencies.sgd,
      );
      expect(aiResp, isNotNull);
      expect(aiResp!.text, contains('S\$45'));
      expect(aiResp.text.contains('₹'), isFalse);
    });
  });

  group('ProfileScreen App currency UI & HomeScreen propagation', () {
    Future<void> pumpFrames(WidgetTester tester, {int count = 6}) async {
      for (int i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('Displays App currency beside Opening Balance, picks new currency, and updates HomeScreen', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final tempDir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('spentee_profile_curr_'),
      );
      try {
        final appState = AppState();
        appState.setStorageDirOverrideForTesting(tempDir);
        await tester.runAsync(() async {
          await appState.setUserProfile(
            name: 'Test User',
            email: 'test@example.com',
            uid: 'uid_ui_curr',
          );
          await appState.setOpeningBalance(1500);
        });

        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: ProfileScreen()),
          ),
        );
        await pumpFrames(tester);

        expect(find.text('Opening Balance'), findsOneWidget);
        expect(find.text('App currency'), findsOneWidget);
        expect(find.text('INR · ₹'), findsOneWidget);
        expect(find.text('₹1,500'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('profile_app_currency_tile')));
        await pumpFrames(tester, count: 10);

        // All 8 options are listed cleanly
        expect(find.text('Indian rupee — INR (₹)'), findsOneWidget);
        expect(find.text('US dollar — USD (\$)'), findsOneWidget);
        expect(find.text('British pound — GBP (£)'), findsOneWidget);
        expect(find.text('Euro — EUR (€)'), findsOneWidget);
        expect(find.text('UAE dirham — AED (د.إ)'), findsOneWidget);
        expect(find.text('Canadian dollar — CAD (CA\$)'), findsOneWidget);
        expect(find.text('Australian dollar — AUD (A\$)'), findsOneWidget);
        expect(find.text('Singapore dollar — SGD (S\$)'), findsOneWidget);

        // Scroll and select CAD (CA$)
        final cadOption = find.byKey(const ValueKey('currency_option_CAD'));
        await tester.ensureVisible(cadOption);
        await tester.runAsync(() async {
          await tester.tap(cadOption);
        });
        await pumpFrames(tester, count: 10);

        expect(appState.currencyCode, 'CAD');
        expect(find.text('CAD · CA\$'), findsOneWidget);
        expect(find.text('CA\$1,500'), findsOneWidget);
        expect(find.text('Opening Balance'), findsOneWidget);

        // Render HomeScreen with same AppState and verify CAD symbol renders everywhere
        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: HomeScreen()),
          ),
        );
        await pumpFrames(tester);
        expect(find.textContaining('CA\$ 1500'), findsOneWidget);
      } finally {
        await tester.runAsync(() async {
          if (tempDir == null) return;
          for (int i = 0; i < 5; i++) {
            try {
              if (await tempDir.exists()) {
                await tempDir.delete(recursive: true);
              }
              break;
            } catch (_) {
              await Future<void>.delayed(const Duration(milliseconds: 50));
            }
          }
        });
      }
    });
  });
}
