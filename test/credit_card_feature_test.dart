import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/add_transaction_screen.dart';
import 'package:spentee/screens/home_screen.dart';
import 'package:spentee/screens/profile_screen.dart';
import 'package:spentee/services/financial_calculator.dart';
import 'package:spentee/state/app_state.dart';
import 'package:spentee/utils/app_currency.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    AppCurrencies.activeCurrency = AppCurrencies.inr;
  });

  Future<void> pumpFrames(WidgetTester tester, {int count = 6}) async {
    for (int i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> deleteTempDirSafely(Directory? dir) async {
    if (dir == null) return;
    for (int i = 0; i < 6; i++) {
      try {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  group('Credit card domain, balances & persistence', () {
    test('Disabled by default, persists per user, and tracks balance rules accurately', () async {
      final tempDir =
          await Directory.systemTemp.createTemp('spentee_credit_card_unit_');
      try {
        final state = AppState();
        state.setStorageDirOverrideForTesting(tempDir);
        state.setNowProviderForTesting(() => DateTime(2026, 6, 15, 12, 0));

        await state.setUserProfile(
          name: 'User A',
          email: 'a@spentee.test',
          uid: 'uid_cc_a',
        );

        expect(state.creditCardEnabled, isFalse);
        expect(state.creditCardBalance, 0.0);

        await state.setOpeningBalance(50000);
        expect(state.cashAndBankBalance, 50000.0);
        expect(state.availableBalance, 50000.0);

        await state.setCreditCardEnabled(true);
        expect(state.creditCardEnabled, isTrue);

        // Purchase 1: ₹5,000 on Credit Card keeps Available Balance at ₹50,000 and Credit Card Balance at -₹5,000
        final ok1 = await state.addTransaction(
          Transaction(
            id: 'tx_cc_1',
            title: 'Dinner',
            amount: 5000,
            type: TransactionType.expense,
            category: 'Food & Drinks',
            icon: Icons.restaurant_rounded,
            categoryColor: Colors.red,
            date: DateTime(2026, 6, 15, 10, 0),
            sourceAccount: Transaction.creditCardAccount,
          ),
          enforceBalanceValidation: true,
        );
        expect(ok1, isTrue);
        expect(state.monthExpense, 5000.0);
        expect(state.monthIncome, 0.0);
        expect(state.creditCardBalance, -5000.0);
        expect(state.cashAndBankBalance, 50000.0);
        expect(state.availableBalance, 50000.0);

        // Purchase 2: ₹5,000 on Credit Card -> -₹10,000 card balance, Available Balance stays ₹50,000
        final ok2 = await state.addTransaction(
          Transaction(
            id: 'tx_cc_2',
            title: 'Shopping',
            amount: 5000,
            type: TransactionType.expense,
            category: 'Shopping',
            icon: Icons.shopping_bag_rounded,
            categoryColor: Colors.purple,
            date: DateTime(2026, 6, 15, 11, 0),
            sourceAccount: Transaction.creditCardAccount,
          ),
          enforceBalanceValidation: true,
        );
        expect(ok2, isTrue);
        expect(state.monthExpense, 10000.0);
        expect(state.creditCardBalance, -10000.0);
        expect(state.cashAndBankBalance, 50000.0);
        expect(state.availableBalance, 50000.0);

        // Payment 1: ₹5,000 from Primary Bank Account -> Available Balance drops to ₹45,000, card moves -₹10,000 -> -₹5,000
        final pay1 = await state.payCreditCard(
          amount: 5000,
          fromAccount: 'Primary Bank Account',
        );
        expect(pay1, isTrue);
        expect(state.cashAndBankBalance, 45000.0);
        expect(state.creditCardBalance, -5000.0);
        expect(state.availableBalance, 45000.0);
        expect(state.getAccountBalance('Primary Bank Account'), -5000.0);
        expect(state.getAccountBalance(Transaction.creditCardAccount), -5000.0);

        // Recorded in activity as transfer, NOT income and NOT another expense
        final calc = FinancialCalculator.compute(transactions: state.transactions);
        expect(calc.totalExpense, 10000.0);
        expect(calc.totalIncome, 0.0);
        expect(calc.totalTransfers, 5000.0);

        // Payment 2: remaining ₹5,000 from Primary Bank Account -> Available Balance ₹40,000, card moves -₹5,000 -> ₹0
        final pay2 = await state.payCreditCard(
          amount: 5000,
          fromAccount: 'Primary Bank Account',
        );
        expect(pay2, isTrue);
        expect(state.cashAndBankBalance, 40000.0);
        expect(state.creditCardBalance, 0.0);
        expect(state.availableBalance, 40000.0);
        expect(state.monthExpense, 10000.0);
        expect(state.monthIncome, 0.0);

        // Reject credit card payment exceeding cash/bank balance
        final tooMuch = await state.payCreditCard(
          amount: 45000,
          fromAccount: 'Primary Bank Account',
        );
        expect(tooMuch, isFalse);

        // Reload in fresh AppState verifies persistence and per-user state
        final reloaded = AppState();
        reloaded.setStorageDirOverrideForTesting(tempDir);
        reloaded.setNowProviderForTesting(() => DateTime(2026, 6, 15, 12, 0));
        await reloaded.initFromStorage();
        expect(reloaded.userUid, 'uid_cc_a');
        expect(reloaded.creditCardEnabled, isTrue);
        expect(reloaded.creditCardBalance, 0.0);
        expect(reloaded.availableBalance, 40000.0);

        // Switching to a second account starts with credit card disabled by default
        await reloaded.setUserProfile(
          name: 'User B',
          email: 'b@spentee.test',
          uid: 'uid_cc_b',
        );
        expect(reloaded.creditCardEnabled, isFalse);

        // Switching back to User A restores User A's enabled setting
        await reloaded.setUserProfile(
          name: 'User A',
          email: 'a@spentee.test',
          uid: 'uid_cc_a',
        );
        expect(reloaded.creditCardEnabled, isTrue);
      } finally {
        await deleteTempDirSafely(tempDir);
      }
    });

    test('Credit card purchase succeeds with zero cash/bank balance and disabling toggle preserves unpaid balance', () async {
      final tempDir =
          await Directory.systemTemp.createTemp('spentee_credit_card_toggle_');
      try {
        final state = AppState();
        state.setStorageDirOverrideForTesting(tempDir);
        state.setNowProviderForTesting(() => DateTime(2026, 6, 15, 12, 0));
        await state.setUserProfile(
          name: 'Toggle User',
          email: 'toggle@spentee.test',
          uid: 'uid_cc_toggle',
        );
        await state.setOpeningBalance(0);
        await state.setCreditCardEnabled(true);

        // Spend ₹5,000 on credit card even with ₹0 cash/bank balance
        final okZero = await state.addTransaction(
          Transaction(
            id: 'tx_cc_zero_cash',
            title: 'Flight',
            amount: 5000,
            type: TransactionType.expense,
            category: 'Transport',
            icon: Icons.directions_car_rounded,
            categoryColor: Colors.cyan,
            date: DateTime(2026, 6, 15, 11, 0),
            sourceAccount: Transaction.creditCardAccount,
          ),
          enforceBalanceValidation: true,
        );
        expect(okZero, isTrue);
        expect(state.cashAndBankBalance, 0.0);
        expect(state.creditCardBalance, -5000.0);
        expect(state.availableBalance, 0.0);

        // With ₹3,000 opening balance added, Available Balance = ₹3,000 (card stays -₹5,000)
        await state.setOpeningBalance(3000);
        expect(state.cashAndBankBalance, 3000.0);
        expect(state.creditCardBalance, -5000.0);
        expect(state.availableBalance, 3000.0);

        // Turn toggle OFF -> unpaid card debt stays preserved without reducing Available Balance
        await state.setCreditCardEnabled(false);
        expect(state.creditCardEnabled, isFalse);
        expect(state.creditCardBalance, -5000.0);
        expect(state.cashAndBankBalance, 3000.0);
        expect(state.availableBalance, 3000.0);
      } finally {
        await deleteTempDirSafely(tempDir);
      }
    });
  });

  group('Credit card UI flows across Profile, AddTransaction & Home', () {
    testWidgets('Hides credit card UI by default, enables from Profile, records card purchase, and pays from Home', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final tempDir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('spentee_credit_card_ui_'),
      );
      try {
        final appState = AppState();
        appState.setStorageDirOverrideForTesting(tempDir);
        appState.setNowProviderForTesting(() => DateTime(2026, 6, 15, 12, 0));
        await tester.runAsync(() async {
          await appState.setUserProfile(
            name: 'Alex',
            email: 'alex@spentee.test',
            uid: 'uid_cc_ui',
          );
          await appState.setOpeningBalance(50000);
        });

        // 1. Home unchanged & hides credit card section while toggle is off
        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: HomeScreen()),
          ),
        );
        await pumpFrames(tester);

        expect(find.text('Available Balance'), findsOneWidget);
        expect(find.text('Credit Card Balance'), findsNothing);
        expect(find.byKey(const ValueKey('home_credit_card_section')), findsNothing);
        expect(find.text('Pay credit card'), findsNothing);

        // 2. AddTransaction hides Payment Method when toggle is off
        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: AddTransactionScreen()),
          ),
        );
        await pumpFrames(tester);
        expect(find.text('Payment Method'), findsNothing);

        // 3. Profile shows off-by-default toggle with exact copy, and turning it on enables feature
        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: ProfileScreen()),
          ),
        );
        await pumpFrames(tester);

        expect(find.text('I use a credit card.'), findsOneWidget);
        expect(
          find.text('Track card spending and the amount you owe.'),
          findsOneWidget,
        );
        final toggleSwitch = tester.widget<Switch>(
          find.byKey(const ValueKey('profile_credit_card_switch')),
        );
        expect(toggleSwitch.value, isFalse);

        await tester.ensureVisible(
          find.byKey(const ValueKey('profile_credit_card_switch')),
        );
        await tester.runAsync(() async {
          await tester.tap(
            find.byKey(const ValueKey('profile_credit_card_switch')),
          );
        });
        await pumpFrames(tester);
        expect(appState.creditCardEnabled, isTrue);

        // 4. Add ₹5,000 expense using Credit card payment method
        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: AddTransactionScreen()),
          ),
        );
        await pumpFrames(tester);

        expect(find.text('Payment Method'), findsOneWidget);
        expect(find.text('Cash / Bank'), findsOneWidget);

        await tester.ensureVisible(find.text('Payment Method'));
        await tester.tap(find.text('Payment Method'));
        await pumpFrames(tester, count: 10);

        expect(find.text('Select Payment Method'), findsOneWidget);
        expect(find.text('Cash / Bank'), findsNWidgets(2));
        expect(find.text('Credit card'), findsOneWidget);
        expect(find.text('Primary Bank Account'), findsNothing);
        expect(find.text('Savings Account'), findsNothing);
        expect(find.text('Cash / Wallet'), findsNothing);
        expect(find.text('Secondary Bank Account'), findsNothing);

        await tester.tap(find.text('Credit card'));
        await pumpFrames(tester, count: 10);
        expect(find.text('Credit card'), findsOneWidget);

        // Transfer picker only lists Primary Bank Account
        await tester.tap(find.text('Transfer'));
        await pumpFrames(tester);
        await tester.ensureVisible(find.text('From Account'));
        await tester.tap(find.text('From Account'));
        await pumpFrames(tester, count: 10);
        expect(find.text('Select Source Account'), findsOneWidget);
        expect(find.text('Primary Bank Account'), findsAtLeastNWidgets(1));
        expect(find.text('Savings Account'), findsNothing);
        expect(find.text('Cash / Wallet'), findsNothing);
        expect(find.text('Secondary Bank Account'), findsNothing);
        Navigator.of(tester.element(find.text('Select Source Account'))).pop();
        await pumpFrames(tester);

        await tester.runAsync(() async {
          await appState.addTransaction(
            Transaction(
              id: 'tx_ui_cc_1',
              title: 'Electronics',
              amount: 5000,
              type: TransactionType.expense,
              category: 'Shopping',
              icon: Icons.shopping_bag_rounded,
              categoryColor: Colors.purple,
              date: DateTime(2026, 6, 15, 11, 30),
              sourceAccount: Transaction.creditCardAccount,
            ),
            enforceBalanceValidation: true,
          );
        });

        // 5. Home shows Available Balance (₹50,000) and separate negative Credit Card Balance (-₹5,000), NO credit limit
        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: HomeScreen()),
          ),
        );
        await pumpFrames(tester);

        expect(find.text('Available Balance'), findsOneWidget);
        expect(find.text('Credit Card Balance'), findsOneWidget);
        expect(find.textContaining('₹ 50000'), findsOneWidget);
        expect(find.byKey(const ValueKey('home_credit_card_section')), findsOneWidget);
        expect(find.text('-₹5,000'), findsOneWidget);
        expect(find.textContaining('limit', findRichText: true), findsNothing);
        expect(find.textContaining('Available credit', findRichText: true), findsNothing);

        // 6. Pay credit card flow from Home preselects Primary Bank Account only (₹5,000 -> Avail ₹45,000, Card ₹0)
        await tester.tap(find.byKey(const ValueKey('home_pay_credit_card_button')));
        await pumpFrames(tester, count: 10);

        expect(find.byKey(const ValueKey('pay_credit_card_amount_input')), findsOneWidget);
        expect(find.text('Primary Bank Account'), findsOneWidget);
        expect(find.text('Savings Account'), findsNothing);
        expect(find.text('Cash / Wallet'), findsNothing);
        expect(find.text('Secondary Bank Account'), findsNothing);

        await tester.enterText(
          find.byKey(const ValueKey('pay_credit_card_amount_input')),
          '5000',
        );
        await pumpFrames(tester);

        await tester.runAsync(() async {
          await tester.tap(
            find.byKey(const ValueKey('pay_credit_card_confirm_button')),
          );
        });
        await pumpFrames(tester, count: 10);

        expect(appState.creditCardBalance, 0.0);
        expect(appState.cashAndBankBalance, 45000.0);
        expect(appState.availableBalance, 45000.0);
        expect(appState.getAccountBalance('Primary Bank Account'), -5000.0);
        expect(find.textContaining('₹ 45000'), findsOneWidget);
        expect(find.text('₹0'), findsOneWidget);

        // 7. Turning toggle off hides Credit Card section while preserving Available Balance
        await tester.runAsync(() async {
          await appState.setCreditCardEnabled(false);
        });
        await pumpFrames(tester);

        expect(find.byKey(const ValueKey('home_credit_card_section')), findsNothing);
        expect(find.text('Available Balance'), findsOneWidget);
        expect(find.text('Credit Card Balance'), findsNothing);
        expect(find.textContaining('₹ 45000'), findsOneWidget);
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
