import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/lent_borrowed_record.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/add_transaction_screen.dart';
import 'package:spentee/screens/budget_management_screen.dart';
import 'package:spentee/screens/edit_transaction_screen.dart';
import 'package:spentee/screens/lent_borrowed_screen.dart';
import 'package:spentee/screens/profile_screen.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/state/app_state.dart';
import 'package:spentee/utils/amount_validation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spentee_batch1_test_');
    NotificationService.instance.setInitialisedForTesting(false);
    NotificationService.instance.onBudgetAlertForTesting = null;
    NotificationService.instance.onRescheduleForTesting = null;
  });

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
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  tearDown(() async {
    NotificationService.instance.onBudgetAlertForTesting = null;
    NotificationService.instance.onRescheduleForTesting = null;
    await deleteDirCleanly(tempDir);
  });

  AppState createIsolatedState() {
    final state = AppState();
    state.setStorageDirOverrideForTesting(tempDir);
    return state;
  }

  group('Issue 10 – Amount Validation & Formatter Unit Tests', () {
    test('Boundary amounts: 99,999 vs 1,00,000 vs 1 crore vs above 1 crore', () {
      final underConfirm = AmountValidation.parseAndValidate('99999');
      expect(underConfirm.isValid, isTrue);
      expect(underConfirm.amount, 99999.0);
      expect(underConfirm.requiresConfirmation, isFalse);

      final underConfirmDec = AmountValidation.parseAndValidate('99999.99');
      expect(underConfirmDec.isValid, isTrue);
      expect(underConfirmDec.amount, 99999.99);
      expect(underConfirmDec.requiresConfirmation, isFalse);

      final atConfirm = AmountValidation.parseAndValidate('100000');
      expect(atConfirm.isValid, isTrue);
      expect(atConfirm.amount, 100000.0);
      expect(atConfirm.requiresConfirmation, isTrue);

      final atMax = AmountValidation.parseAndValidate('10000000');
      expect(atMax.isValid, isTrue);
      expect(atMax.amount, 10000000.0);
      expect(atMax.requiresConfirmation, isTrue);

      final overMax1 = AmountValidation.parseAndValidate('10000000.01');
      expect(overMax1.isValid, isFalse);
      expect(overMax1.error, AmountValidationError.exceedsMax);

      final overMax2 = AmountValidation.parseAndValidate('10000001');
      expect(overMax2.isValid, isFalse);
      expect(overMax2.error, AmountValidationError.exceedsMax);
    });

    test('Rejects NaN, Infinity, scientific notation, invalid strings, and > 2 decimals', () {
      for (final bad in [
        '',
        '   ',
        '0',
        '-100',
        'NaN',
        'nan',
        'Infinity',
        '-Infinity',
        'inf',
        '1e5',
        '1E6',
        '1e+7',
        '1.23e4',
        'abc',
        '12..3',
      ]) {
        final res = AmountValidation.parseAndValidate(bad);
        expect(res.isValid, isFalse, reason: 'Expected "$bad" to be rejected');
      }

      // Excess decimals (> 2 decimal places)
      for (final badDec in ['12.345', '0.001', '999.999']) {
        final res = AmountValidation.parseAndValidate(badDec);
        expect(res.isValid, isFalse);
        expect(res.error, AmountValidationError.tooManyDecimals);
      }

      // Valid up to 2 decimal places
      expect(AmountValidation.parseAndValidate('12.3').amount, 12.3);
      expect(AmountValidation.parseAndValidate('12.34').amount, 12.34);
      expect(AmountValidation.parseAndValidate('.50').amount, 0.5);

      // Zero allowed only when allowZero is true (e.g. opening balance)
      expect(AmountValidation.parseAndValidate('0', allowZero: true).isValid, isTrue);
      expect(AmountValidation.parseAndValidate('-5', allowZero: true).isValid, isFalse);
      expect(AmountValidation.isValidAmountValue(double.nan), isFalse);
      expect(AmountValidation.isValidAmountValue(double.infinity), isFalse);
      expect(AmountValidation.isValidAmountValue(10000001.0), isFalse);
    });

    test('AmountTextInputFormatter restricts decimals and non-numeric inputs', () {
      const formatter = AmountTextInputFormatter();
      TextEditingValue apply(String oldStr, String newStr) =>
          formatter.formatEditUpdate(
            TextEditingValue(text: oldStr),
            TextEditingValue(text: newStr),
          );

      expect(apply('10', '10.25').text, '10.25');
      expect(apply('10.25', '10.256').text, '10.25');
      expect(apply('10.2', '10.2.3').text, '10.2');
      expect(apply('10', '1e5').text, '10');
      expect(apply('10', 'NaN').text, '10');
      expect(apply('10', 'Infinity').text, '10');
      expect(apply('10', '-50').text, '10');
      expect(apply('1000000', '10000000').text, '10000000');
      expect(apply('1000000', '').text, '');
    });

    test('Historical amounts > 1 crore remain editable if unchanged, rejected if increased', () {
      final unchanged = AmountValidation.parseAndValidate(
        '15000000',
        historicalAllowedAmount: 15000000.0,
      );
      expect(unchanged.isValid, isTrue);
      expect(unchanged.amount, 15000000.0);
      expect(unchanged.requiresConfirmation, isFalse);

      final changedTooLarge = AmountValidation.parseAndValidate(
        '16000000',
        historicalAllowedAmount: 15000000.0,
      );
      expect(changedTooLarge.isValid, isFalse);
      expect(changedTooLarge.error, AmountValidationError.exceedsMax);

      final lowered = AmountValidation.parseAndValidate(
        '500000',
        historicalAllowedAmount: 15000000.0,
      );
      expect(lowered.isValid, isTrue);
      expect(lowered.requiresConfirmation, isTrue);
    });
  });

  group('Issue 3 – Balance Reconciliation, Opening Balance & Debt Reversal Tests', () {
    test('Income, expense, and investment add/edit/delete reconcile balance cleanly', () async {
      final state = createIsolatedState();
      final now = DateTime.now();

      final incomeTx = Transaction(
        id: 'tx_inc',
        title: 'Salary',
        amount: 50000.0,
        type: TransactionType.income,
        category: 'Salary',
        icon: Icons.wallet,
        categoryColor: Colors.green,
        date: now,
      );
      expect(await state.addTransaction(incomeTx), isTrue);
      expect(state.availableBalance, 50000.0);
      expect(state.monthIncome, 50000.0);

      final expenseTx = Transaction(
        id: 'tx_exp',
        title: 'Food & Drinks',
        amount: 2000.0,
        type: TransactionType.expense,
        category: 'Food & Drinks',
        icon: Icons.restaurant,
        categoryColor: Colors.pink,
        date: now,
      );
      expect(await state.addTransaction(expenseTx, enforceBalanceValidation: true), isTrue);
      expect(state.availableBalance, 48000.0);
      expect(state.monthExpense, 2000.0);

      final invTx = Transaction(
        id: 'tx_inv',
        title: 'Gold Investment',
        amount: 8000.0,
        type: TransactionType.transfer,
        category: 'Gold Investment',
        icon: Icons.monetization_on,
        categoryColor: Colors.amber,
        date: now,
        sourceAccount: 'Primary Bank Account',
      );
      expect(await state.addTransaction(invTx, enforceBalanceValidation: true), isTrue);
      expect(state.availableBalance, 40000.0);
      expect(state.monthInvestments, 8000.0);
      expect(state.monthExpense, 2000.0);

      // Edit income, expense, investment
      expect(await state.updateTransaction(incomeTx.copyWith(amount: 60000.0)), isTrue);
      expect(await state.updateTransaction(expenseTx.copyWith(amount: 3500.0)), isTrue);
      expect(await state.updateTransaction(invTx.copyWith(amount: 10000.0)), isTrue);
      expect(state.availableBalance, 46500.0); // 60000 - 3500 - 10000

      // Delete each and verify exact reconciliation back to 0
      await state.deleteTransaction(invTx.id);
      expect(state.availableBalance, 56500.0);
      await state.deleteTransaction(expenseTx.id);
      expect(state.availableBalance, 60000.0);
      await state.deleteTransaction(incomeTx.id);
      expect(state.availableBalance, 0.0);
    });

    test('Insufficient balance blocks expense, investment transfer, and new lending', () async {
      final state = createIsolatedState();
      final now = DateTime.now();

      await state.addTransaction(Transaction(
        id: 'inc_1',
        title: 'Salary',
        amount: 5000.0,
        type: TransactionType.income,
        category: 'Salary',
        icon: Icons.wallet,
        categoryColor: Colors.green,
        date: now,
      ));

      // Block expense > balance
      final expBlocked = await state.addTransaction(
        Transaction(
          id: 'exp_big',
          title: 'Laptop',
          amount: 5001.0,
          type: TransactionType.expense,
          category: 'Shopping',
          icon: Icons.shopping_bag,
          categoryColor: Colors.purple,
          date: now,
        ),
        enforceBalanceValidation: true,
      );
      expect(expBlocked, isFalse);

      // Block investment transfer > balance
      final invBlocked = await state.addTransaction(
        Transaction(
          id: 'inv_big',
          title: 'Gold Investment',
          amount: 5001.0,
          type: TransactionType.transfer,
          category: 'Gold Investment',
          icon: Icons.monetization_on,
          categoryColor: Colors.amber,
          date: now,
          sourceAccount: 'Primary Bank Account',
        ),
        enforceBalanceValidation: true,
      );
      expect(invBlocked, isFalse);

      // Allow Own Account Transfer even without reducing total balance
      final ownTfOk = await state.addTransaction(
        Transaction(
          id: 'tf_own',
          title: 'Own Account Transfer',
          amount: 2000.0,
          type: TransactionType.transfer,
          category: 'Own Account Transfer',
          icon: Icons.swap_horiz,
          categoryColor: Colors.blue,
          date: now,
          sourceAccount: 'Primary Bank Account',
          destinationAccount: 'Savings Account',
        ),
        enforceBalanceValidation: true,
      );
      expect(ownTfOk, isTrue);

      // Block new lending > available balance
      final lentBlocked = await state.addDebt(
        LentBorrowedRecord(
          id: 'debt_lent_too_much',
          type: DebtType.lent,
          personName: 'Arjun',
          amount: 6000.0,
          date: now,
        ),
        enforceBalanceValidation: true,
      );
      expect(lentBlocked, isFalse);
      expect(state.debts, isEmpty);
      expect(state.availableBalance, 5000.0);

      // Borrowing is allowed and increases available balance
      final borrowOk = await state.addDebt(
        LentBorrowedRecord(
          id: 'debt_borrow_ok',
          type: DebtType.borrowed,
          personName: 'Meera',
          amount: 3000.0,
          date: now,
        ),
        enforceBalanceValidation: true,
      );
      expect(borrowOk, isTrue);
      expect(state.availableBalance, 8000.0);
    });

    test('Deleting lending or borrowing transaction with linked repayments reverses both cleanly', () async {
      final state = createIsolatedState();
      final now = DateTime.now();

      await state.addTransaction(Transaction(
        id: 'tx_salary',
        title: 'Salary',
        amount: 20000.0,
        type: TransactionType.income,
        category: 'Salary',
        icon: Icons.wallet,
        categoryColor: Colors.green,
        date: now,
      ));

      // 1. Lend ₹6,000 -> balance 14,000
      await state.addDebt(
        LentBorrowedRecord(
          id: 'debt_l1',
          type: DebtType.lent,
          personName: 'Karan',
          amount: 6000.0,
          date: now,
        ),
        enforceBalanceValidation: true,
      );
      expect(state.availableBalance, 14000.0);
      expect(state.netWorth, 20000.0);

      // Partial repayments: ₹1,500 + ₹1,000 -> balance 16,500
      await state.recordRepayment(debtId: 'debt_l1', amount: 1500.0, date: now);
      await state.recordRepayment(debtId: 'debt_l1', amount: 1000.0, date: now);
      expect(state.availableBalance, 16500.0);
      expect(state.totalLentOutstanding, 3500.0);
      expect(state.netWorth, 20000.0);

      // Delete the linked Money Lent transaction directly -> must reverse debt AND both repayments!
      await state.deleteTransaction('tx_debt_debt_l1');
      expect(state.debts, isEmpty);
      expect(state.totalLentOutstanding, 0.0);
      expect(state.availableBalance, 20000.0);
      expect(state.netWorth, 20000.0);
      expect(state.transactions.where((t) => t.debtId == 'debt_l1'), isEmpty);

      // 2. Borrow ₹5,000 -> balance 25,000, repay ₹2,000 -> balance 23,000
      await state.addDebt(
        LentBorrowedRecord(
          id: 'debt_b1',
          type: DebtType.borrowed,
          personName: 'Neha',
          amount: 5000.0,
          date: now,
        ),
        enforceBalanceValidation: true,
      );
      expect(state.availableBalance, 25000.0);
      await state.recordRepayment(debtId: 'debt_b1', amount: 2000.0, date: now);
      expect(state.availableBalance, 23000.0);
      expect(state.totalBorrowedOutstanding, 3000.0);

      // Delete linked Money Borrowed transaction -> balance returns to 20,000!
      await state.deleteTransaction('tx_debt_debt_b1');
      expect(state.debts, isEmpty);
      expect(state.totalBorrowedOutstanding, 0.0);
      expect(state.availableBalance, 20000.0);
      expect(state.netWorth, 20000.0);
    });

    test('Opening balance migration preserves stored balance difference and survives sync/recalc', () async {
      final now = DateTime.now();
      // Pre-populate legacy storage file WITHOUT openingBalance key:
      // Transactions net = +7000 income - 2000 expense = +5000
      // Legacy stored balance = 15000 (₹10,000 implicit opening difference)
      final txFile = File('${tempDir.path}/spentee_transactions_guest.json');
      final incomeTx = Transaction(
        id: 'tx_leg_inc',
        title: 'Salary',
        amount: 7000.0,
        type: TransactionType.income,
        category: 'Salary',
        icon: Icons.wallet,
        categoryColor: Colors.green,
        date: now,
      );
      final expenseTx = Transaction(
        id: 'tx_leg_exp',
        title: 'Groceries',
        amount: 2000.0,
        type: TransactionType.expense,
        category: 'Groceries',
        icon: Icons.shopping_basket,
        categoryColor: Colors.green,
        date: now,
      );
      final deletedTx = Transaction(
        id: 'tx_leg_del',
        title: 'Deleted',
        amount: 999.0,
        type: TransactionType.expense,
        category: 'Shopping',
        icon: Icons.shopping_bag,
        categoryColor: Colors.pink,
        date: now,
        isDeleted: true,
      );

      await txFile.writeAsString(jsonEncode({
        'balance': 15000.0,
        'transactions': [
          incomeTx.toJson(),
          expenseTx.toJson(),
          deletedTx.toJson(),
        ],
      }));

      final state = createIsolatedState();
      await state.initFromStorage();

      // Stored balance preserved at ₹15,000 and difference migrated into openingBalance = ₹10,000!
      expect(state.openingBalance, 10000.0);
      expect(state.availableBalance, 15000.0);
      expect(state.monthIncome, 7000.0);
      expect(state.monthExpense, 2000.0);
      // Soft-deleted tx ignored in totalExpense too
      expect(state.totalExpense, 2000.0);

      // Re-reading after migration preserves openingBalance & skips soft-deleted tx
      final rawDecoded = jsonDecode(await txFile.readAsString()) as Map<String, dynamic>;
      expect(rawDecoded['openingBalance'], 10000.0);

      // Adding a new expense reduces from ₹15,000 and cloud sync preserves openingBalance!
      await state.addTransaction(
        Transaction(
          id: 'tx_new_exp',
          title: 'Snack',
          amount: 500.0,
          type: TransactionType.expense,
          category: 'Food & Drinks',
          icon: Icons.restaurant,
          categoryColor: Colors.pink,
          date: now,
        ),
        enforceBalanceValidation: true,
      );
      expect(state.availableBalance, 14500.0);

      // Update opening balance explicitly without altering income/expense totals
      expect(await state.setOpeningBalance(12000.0), isTrue);
      expect(state.openingBalance, 12000.0);
      expect(state.availableBalance, 16500.0);
      expect(state.monthIncome, 7000.0);
      expect(state.monthExpense, 2500.0);

      // Reload from disk verifies persistence
      final reloadedState = createIsolatedState();
      await reloadedState.initFromStorage();
      expect(reloadedState.openingBalance, 12000.0);
      expect(reloadedState.availableBalance, 16500.0);
    });

    test('Legacy historical transaction > 1 crore loads and edits without losing value', () async {
      final now = DateTime.now();
      final txFile = File('${tempDir.path}/spentee_transactions_guest.json');
      final hugeLegacy = Transaction(
        id: 'tx_huge_hist',
        title: 'Property Sale',
        amount: 15000000.0, // ₹1.5 crore > ₹1 crore new cap
        type: TransactionType.income,
        category: 'Salary',
        icon: Icons.account_balance,
        categoryColor: Colors.green,
        date: now,
        note: 'Legacy settlement',
      );
      await txFile.writeAsString(jsonEncode({
        'balance': 15000000.0,
        'transactions': [hugeLegacy.toJson()],
      }));

      final state = createIsolatedState();
      await state.initFromStorage();

      expect(state.availableBalance, 15000000.0);
      expect(state.transactions.first.amount, 15000000.0);

      // Note edit preserving exact historical amount succeeds
      final noteEditOk = await state.updateTransaction(
        hugeLegacy.copyWith(note: 'Verified property settlement'),
      );
      expect(noteEditOk, isTrue);
      expect(state.transactions.first.amount, 15000000.0);

      // Trying to add a brand-new > 1 crore tx via AppState is rejected
      final newTooHuge = await state.addTransaction(
        Transaction(
          id: 'tx_too_huge',
          title: 'Invalid Entry',
          amount: 10000001.0,
          type: TransactionType.income,
          category: 'Salary',
          icon: Icons.wallet,
          categoryColor: Colors.green,
          date: now,
        ),
      );
      expect(newTooHuge, isFalse);
    });
  });

  group('Issue 9 – Edit Transaction Type Conversion, Budget & Notifications Tests', () {
    test('Converting transfer -> expense clears account fields and updates balances', () async {
      final state = createIsolatedState();
      final now = DateTime.now();

      await state.addTransaction(Transaction(
        id: 'tx_inc_base',
        title: 'Salary',
        amount: 30000.0,
        type: TransactionType.income,
        category: 'Salary',
        icon: Icons.wallet,
        categoryColor: Colors.green,
        date: now,
        sourceAccount: 'Primary Bank Account',
      ));

      final tfTx = Transaction(
        id: 'tx_tf_conv',
        title: 'Own Account Transfer',
        amount: 5000.0,
        type: TransactionType.transfer,
        category: 'Own Account Transfer',
        icon: Icons.swap_horiz,
        categoryColor: Colors.blue,
        date: now,
        sourceAccount: 'Primary Bank Account',
        destinationAccount: 'Savings Account',
      );
      await state.addTransaction(tfTx, enforceBalanceValidation: true);
      expect(state.getAccountBalance('Savings Account'), 5000.0);
      expect(state.availableBalance, 30000.0);

      // Convert transfer -> expense while clearing account fields explicitly
      final converted = tfTx.copyWith(
        type: TransactionType.expense,
        title: 'Shopping',
        category: 'Shopping',
        clearSourceAccount: true,
        clearDestinationAccount: true,
      );
      final ok = await state.updateTransaction(converted, enforceBalanceValidation: true);
      expect(ok, isTrue);
      expect(state.availableBalance, 25000.0);
      expect(state.monthExpense, 5000.0);
      expect(state.getAccountBalance('Savings Account'), 0.0);
      expect(state.transactions.firstWhere((t) => t.id == 'tx_tf_conv').sourceAccount, isNull);
      expect(state.transactions.firstWhere((t) => t.id == 'tx_tf_conv').destinationAccount, isNull);
    });

    test('updateTransaction triggers budget threshold alerts and reschedules notifications', () async {
      final state = createIsolatedState();
      final now = DateTime.now();

      final budgetAlerts = <String>[];
      int rescheduleCount = 0;
      NotificationService.instance.onBudgetAlertForTesting = (cat, pct) {
        budgetAlerts.add('$cat:$pct');
      };
      NotificationService.instance.onRescheduleForTesting = () {
        rescheduleCount++;
      };

      await state.addBudget(Budget(
        id: 'b_food_edit',
        category: 'Food & Drinks',
        limitAmount: 1000.0,
        year: now.year,
        month: now.month,
      ));

      final tx = Transaction(
        id: 'tx_edit_alert',
        title: 'Lunch',
        amount: 500.0,
        type: TransactionType.expense,
        category: 'Food & Drinks',
        icon: Icons.restaurant,
        categoryColor: Colors.pink,
        date: now,
      );
      await state.addTransaction(tx);
      expect(budgetAlerts, isEmpty);

      final beforeCount = rescheduleCount;
      // Edit amount from 500 (50%) -> 850 (85%) -> must trigger 80% budget alert & reschedule
      await state.updateTransaction(tx.copyWith(amount: 850.0));
      expect(budgetAlerts, contains('Food & Drinks:80'));
      expect(rescheduleCount, greaterThan(beforeCount));

      // Edit up to 1100 (110%) -> triggers 100% alert
      await state.updateTransaction(tx.copyWith(amount: 1100.0));
      expect(budgetAlerts, contains('Food & Drinks:100'));
    });

    test('Debt-linked transactions reject type conversion and keep LentBorrowedRecord synced', () async {
      final state = createIsolatedState();
      final now = DateTime.now();

      await state.addTransaction(Transaction(
        id: 'tx_base_s',
        title: 'Salary',
        amount: 10000.0,
        type: TransactionType.income,
        category: 'Salary',
        icon: Icons.wallet,
        categoryColor: Colors.green,
        date: now,
      ));

      await state.addDebt(
        LentBorrowedRecord(
          id: 'debt_sync_edit',
          type: DebtType.lent,
          personName: 'Riya',
          amount: 4000.0,
          date: now,
        ),
        enforceBalanceValidation: true,
      );
      await state.recordRepayment(debtId: 'debt_sync_edit', amount: 1000.0, date: now);

      final lentTx = state.transactions.firstWhere((t) => t.id == 'tx_debt_debt_sync_edit');
      // Attempt unsafe type conversion -> rejected!
      final convertBlocked = await state.updateTransaction(
        lentTx.copyWith(type: TransactionType.expense),
        enforceBalanceValidation: true,
      );
      expect(convertBlocked, isFalse);

      // Valid amount increase on lent tx keeps LentBorrowedRecord synced
      final validEdit = await state.updateTransaction(
        lentTx.copyWith(amount: 5000.0),
        enforceBalanceValidation: true,
      );
      expect(validEdit, isTrue);
      expect(state.debts.first.amount, 5000.0);
      expect(state.debts.first.outstandingAmount, 4000.0);
      expect(state.availableBalance, 6000.0); // 10000 - 5000 + 1000
    });
  });

  group('Issues 3, 9 & 10 – UI Widget Tests', () {
    Future<void> tapAndSettleIo(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      // Pump several frames to let dialogs close, navigation pops animate, etc.
      // Avoid pumpAndSettle() here because a Navigator.pop() can keep the
      // parent route animating indefinitely from the test framework's view.
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      // Drive animations for up to ~60 frames (1 second) rather than forever.
      for (int i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    // Bounded pump helper: drives frames for up to [maxFrames] × 16 ms without
    // calling pumpAndSettle(), which can hang on Lottie or continuous animations.
    Future<void> pumpFrames(WidgetTester tester, {int maxFrames = 90}) async {
      for (int i = 0; i < maxFrames; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Future<void> openPushedScreen(
      WidgetTester tester,
      AppState state,
      Widget screen,
    ) async {
      // Wrap the screen in a Navigator so Navigator.pop() inside the screen
      // can safely close it. We mount it as a pushed route so the pop works.
      // Use a GlobalKey on the navigator to control it directly.
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            navigatorKey: navKey,
            home: const SizedBox.shrink(), // minimal initial route
          ),
        ),
      );
      // Push the target screen onto the Navigator directly — no button tap needed.
      navKey.currentState!.push(MaterialPageRoute(builder: (_) => screen));
      // Drive frames to complete the push animation.
      await pumpFrames(tester);
    }

    testWidgets('EditTransactionScreen updates category-derived titles cleanly and preserves custom titles/notes', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createIsolatedState();
      final now = DateTime.now();

      // 1. Transaction with category-derived title ('Food & Drinks')
      final derivedTx = Transaction(
        id: 'tx_derived',
        title: 'Food & Drinks',
        amount: 250.0,
        type: TransactionType.expense,
        category: 'Food & Drinks',
        icon: Icons.restaurant,
        categoryColor: Colors.pink,
        date: now,
        note: 'Team lunch',
      );
      await tester.runAsync(() => state.addTransaction(derivedTx));

      await openPushedScreen(
        tester,
        state,
        EditTransactionScreen(key: UniqueKey(), transaction: derivedTx),
      );

      // Switch to Income -> title should automatically update from stale 'Food & Drinks' to 'Salary', note preserved
      await tester.tap(find.text('Income'));
      await pumpFrames(tester);

      final saveBtn = find.text('Save Changes');
      await tester.ensureVisible(saveBtn);
      await tapAndSettleIo(tester, saveBtn);

      final updatedDerived = state.transactions.firstWhere((t) => t.id == 'tx_derived');
      expect(updatedDerived.type, TransactionType.income);
      expect(updatedDerived.title, 'Salary');
      expect(updatedDerived.note, 'Team lunch');

      // 2. Transaction with user-entered custom title ('Client Coffee')
      final customTitleTx = Transaction(
        id: 'tx_custom_title',
        title: 'Client Coffee',
        amount: 300.0,
        type: TransactionType.expense,
        category: 'Food & Drinks',
        icon: Icons.restaurant,
        categoryColor: Colors.pink,
        date: now,
        note: 'Reimbursed',
      );
      await tester.runAsync(() => state.addTransaction(customTitleTx));

      await openPushedScreen(
        tester,
        state,
        EditTransactionScreen(key: UniqueKey(), transaction: customTitleTx),
      );

      await tester.tap(find.text('Income'));
      await pumpFrames(tester);
      await tester.ensureVisible(find.text('Save Changes'));
      await tapAndSettleIo(tester, find.text('Save Changes'));

      final updatedCustom = state.transactions.firstWhere((t) => t.id == 'tx_custom_title');
      expect(updatedCustom.type, TransactionType.income);
      expect(updatedCustom.title, 'Client Coffee');
      expect(updatedCustom.note, 'Reimbursed');
    });

    testWidgets('EditTransactionScreen locks type switching on debt-linked transactions', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createIsolatedState();
      final now = DateTime.now();
      await tester.runAsync(() => state.addDebt(LentBorrowedRecord(
            id: 'd_lock',
            type: DebtType.lent,
            personName: 'Sonia',
            amount: 1000.0,
            date: now,
          )));
      final debtTx = state.transactions.firstWhere((t) => t.id == 'tx_debt_d_lock');

      await openPushedScreen(
        tester,
        state,
        EditTransactionScreen(key: UniqueKey(), transaction: debtTx),
      );

      expect(find.text('Money Lent (Type Locked)'), findsOneWidget);
      expect(find.text('Expense'), findsNothing);
      expect(find.text('Income'), findsNothing);
      expect(find.text('Transfer'), findsNothing);
    });

    testWidgets('AddTransactionScreen validates <= 2 decimals, blocks unaffordable investment, confirms >= 1L & blocks > 1Cr', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createIsolatedState();

      await openPushedScreen(
        tester,
        state,
        AddTransactionScreen(key: UniqueKey(), initialType: TransactionType.income),
      );

      Future<void> tapDigits(String seq) async {
        for (final ch in seq.split('')) {
          await tester.tap(find.widgetWithText(InkWell, ch));
          await pumpFrames(tester, maxFrames: 4); // just enough to register the tap
        }
      }

      // 1. Keypad enforces max 2 decimal places: 12.345 -> 12.34
      await tapDigits('12.345');
      expect(find.text('12.34'), findsOneWidget);

      // Clear back to '0'
      for (int i = 0; i < 6; i++) {
        await tester.tap(find.byIcon(Icons.backspace_outlined));
        await pumpFrames(tester, maxFrames: 4);
      }

      // 2. Above ₹1 crore (10000001) rejected
      await tapDigits('10000001');
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await pumpFrames(tester);
      expect(find.text(AmountValidation.exceedsMaxMessage), findsOneWidget);
      expect(state.transactions, isEmpty);

      // Clear and enter ₹1,00,000 -> requires confirmation; cancelling Edit aborts save
      for (int i = 0; i < 9; i++) {
        await tester.tap(find.byIcon(Icons.backspace_outlined));
        await pumpFrames(tester, maxFrames: 4);
      }
      await tapDigits('100000');
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await pumpFrames(tester);

      expect(find.text('Confirm Large Amount'), findsOneWidget);
      await tester.tap(find.text('Edit'));
      await pumpFrames(tester);
      expect(state.transactions, isEmpty);

      // Save again and confirm -> saved!
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await pumpFrames(tester);
      await tapAndSettleIo(tester, find.text('Confirm'));
      expect(state.availableBalance, 100000.0);

      // 3. Test investment transfer blocked when balance is insufficient
      await openPushedScreen(
        tester,
        state,
        AddTransactionScreen(key: UniqueKey(), initialType: TransactionType.transfer),
      );
      await tester.tap(find.text('Category'));
      await pumpFrames(tester);
      await tester.tap(find.text('Gold Investment'));
      await pumpFrames(tester);

      await tapDigits('150000');
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await pumpFrames(tester);

      expect(find.text('Insufficient Balance'), findsOneWidget);
      expect(find.text('Investment Amount'), findsOneWidget);
    });

    testWidgets('LentBorrowedScreen blocks insufficient lending and enforces large/max validation', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createIsolatedState();
      await tester.runAsync(() => state.addTransaction(Transaction(
            id: 'tx_s_lend',
            title: 'Salary',
            amount: 2000.0,
            type: TransactionType.income,
            category: 'Salary',
            icon: Icons.wallet,
            categoryColor: Colors.green,
            date: DateTime.now(),
          )));

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(
            home: LentBorrowedScreen(),
          ),
        ),
      );
      await pumpFrames(tester);

      await tester.tap(find.widgetWithText(FloatingActionButton, 'Add Record'));
      await pumpFrames(tester);

      // Name + Lending amount > ₹2,000 balance -> blocked with InsufficientBalanceDialog
      await tester.enterText(find.byType(TextField).at(0), 'Rohan');
      await tester.enterText(find.byType(TextField).at(1), '5000');
      await tester.tap(find.text('Save Record'));
      await pumpFrames(tester);

      expect(find.text('Insufficient Balance'), findsOneWidget);
      expect(find.text('Lending Amount'), findsOneWidget);
      expect(state.debts, isEmpty);

      await tester.tap(find.text('Got it'));
      await pumpFrames(tester);

      // Switch to Money I Borrowed and try > ₹1 crore (10000001) -> rejected
      await tester.tap(find.text('Money I Borrowed'));
      await pumpFrames(tester);
      await tester.enterText(find.byType(TextField).at(1), '10000001');
      await tester.tap(find.text('Save Record'));
      await pumpFrames(tester);
      expect(state.debts, isEmpty);

      // Borrow ₹1,00,000 -> shows confirmation dialog, Confirm saves!
      await tester.enterText(find.byType(TextField).at(1), '100000');
      await tester.tap(find.text('Save Record'));
      await pumpFrames(tester);
      expect(find.text('Confirm Large Amount'), findsOneWidget);
      await tapAndSettleIo(tester, find.text('Confirm'));
      expect(state.debts.length, 1);
      expect(state.debts.first.amount, 100000.0);
    });

    testWidgets('BudgetManagementScreen & ProfileScreen Opening Balance enforce large-amount & cap validation', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createIsolatedState();

      // 1. BudgetManagementScreen rejects > 1 crore and confirms >= 1 lakh
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(
            home: BudgetManagementScreen(),
          ),
        ),
      );
      await pumpFrames(tester);

      await tester.tap(find.text('Add Budget'));
      await pumpFrames(tester);

      await tester.enterText(find.byType(TextField).first, '10000001');
      await tester.tap(find.text('Set Budget'));
      await pumpFrames(tester);
      expect(state.budgets, isEmpty);

      await tester.enterText(find.byType(TextField).first, '10000000'); // ₹1 crore allowed after confirm
      await tester.tap(find.text('Set Budget'));
      await pumpFrames(tester);
      expect(find.text('Confirm Large Amount'), findsOneWidget);
      await tapAndSettleIo(tester, find.text('Confirm'));
      expect(state.budgets.length, 1);
      expect(state.budgets.first.limitAmount, 10000000.0);

      // 2. ProfileScreen Opening Balance modal
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(
            home: ProfileScreen(),
          ),
        ),
      );
      await pumpFrames(tester);

      await tester.tap(find.text('Opening Balance'));
      await pumpFrames(tester);
      await tester.enterText(find.byType(TextField).first, '99999'); // < 1 lakh -> saves directly without dialog
      await tapAndSettleIo(tester, find.text('Save Opening Balance'));
      expect(state.openingBalance, 99999.0);
      expect(state.availableBalance, 99999.0);
    });

    testWidgets('EditTransactionScreen preserves untouched > 1 crore historical amount while blocking new > 1 crore', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime.now();
      final txFile = File('${tempDir.path}/spentee_transactions_guest.json');
      final histTx = Transaction(
        id: 'tx_hist_over_1cr',
        title: 'Legacy Asset',
        amount: 15000000.0,
        type: TransactionType.income,
        category: 'Salary',
        icon: Icons.account_balance,
        categoryColor: Colors.green,
        date: now,
        note: 'Initial note',
      );
      await tester.runAsync(() async {
        await txFile.writeAsString(jsonEncode({
          'balance': 15000000.0,
          'transactions': [histTx.toJson()],
        }));
      });

      final state = createIsolatedState();
      await tester.runAsync(() => state.initFromStorage());

      await openPushedScreen(
        tester,
        state,
        EditTransactionScreen(
          key: UniqueKey(),
          transaction: state.transactions.first,
        ),
      );

      expect(find.text('15000000'), findsOneWidget);

      // Update only Note (leave 15000000 untouched) -> saves cleanly without silently altering 1.5Cr
      await tester.enterText(find.byType(TextField).at(2), 'Verified legacy note');
      await tester.ensureVisible(find.text('Save Changes'));
      await tapAndSettleIo(tester, find.text('Save Changes'));

      expect(state.transactions.first.amount, 15000000.0);
      expect(state.transactions.first.note, 'Verified legacy note');

      // Re-open and attempt changing amount to another > 1 crore value (16000000) -> blocked!
      await openPushedScreen(
        tester,
        state,
        EditTransactionScreen(
          key: UniqueKey(),
          transaction: state.transactions.first,
        ),
      );

      await tester.enterText(find.byType(TextField).first, '16000000');
      await tester.ensureVisible(find.text('Save Changes'));
      await tester.tap(find.text('Save Changes'));
      await pumpFrames(tester);

      expect(find.text(AmountValidation.exceedsMaxMessage), findsOneWidget);
      expect(state.transactions.first.amount, 15000000.0);
    });

    testWidgets('LentBorrowedScreen Repayment Modal confirms >= 1L and enforces <= 1Cr cap', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createIsolatedState();
      await tester.runAsync(() => state.addDebt(
            LentBorrowedRecord(
              id: 'debt_rep_ui',
              type: DebtType.borrowed,
              personName: 'Siddharth',
              amount: 200000.0,
              date: DateTime.now(),
            ),
          ));

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(
            home: LentBorrowedScreen(),
          ),
        ),
      );
      await pumpFrames(tester);

      await tester.tap(find.text('Borrowed'));
      await pumpFrames(tester);

      await tester.tap(find.text('Record My Payment'));
      await pumpFrames(tester);

      // Switch to Partial Repayment and enter ₹1,00,000 -> requires confirmation
      await tester.tap(find.text('Partial Repayment'));
      await pumpFrames(tester);
      await tester.enterText(find.byType(TextField).first, '100000');
      await tester.tap(find.text('Confirm Repayment'));
      await pumpFrames(tester);

      expect(find.text('Confirm Large Amount'), findsOneWidget);
      await tapAndSettleIo(tester, find.text('Confirm'));

      expect(state.debts.first.repaidAmount, 100000.0);
      expect(state.debts.first.outstandingAmount, 100000.0);
      expect(state.availableBalance, 100000.0);
    });
  });
}
