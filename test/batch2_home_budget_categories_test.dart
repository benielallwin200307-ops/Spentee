import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/category_model.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/add_transaction_screen.dart';
import 'package:spentee/screens/analytics_screen.dart';
import 'package:spentee/screens/budget_management_screen.dart';
import 'package:spentee/screens/category_management_screen.dart';
import 'package:spentee/screens/edit_transaction_screen.dart';
import 'package:spentee/screens/home_screen.dart';
import 'package:spentee/screens/insights_screen.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/services/sync_service.dart';
import 'package:spentee/state/app_state.dart';
import 'package:spentee/utils/date_restriction.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel adsChannel =
      MethodChannel('plugins.flutter.io/google_mobile_ads');

  late Directory tempDir;

  AppState createIsolatedState(DateTime now) {
    final state = AppState();
    state.setStorageDirOverrideForTesting(tempDir);
    state.setNowProviderForTesting(() => now);
    DateRestriction.setNowProviderForTesting(() => now);
    return state;
  }

  Future<void> deleteDirCleanly(Directory dir) async {
    if (!await dir.exists()) return;
    for (int attempt = 0; attempt < 15; attempt++) {
      try {
        await dir.delete(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 35));
      }
    }
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } on FileSystemException {
      // Transient Windows file handle lock during test teardown
    }
  }

  Future<void> pumpFrames(WidgetTester tester, {int maxFrames = 60}) async {
    for (int i = 0; i < maxFrames; i++) {
      await tester.pump(const Duration(milliseconds: 16));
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
    NotificationService.instance.onBudgetAlertForTesting = null;
    NotificationService.instance.onRescheduleForTesting = null;
    SyncService.instance.stopListening();
    SyncService.instance.onBudgetsChanged = null;
    SyncService.instance.onCategoriesChanged = null;
    tempDir = await Directory.systemTemp.createTemp('spentee_batch2_test_');
  });

  tearDown(() async {
    DateRestriction.setNowProviderForTesting(null);
    NotificationService.instance.onBudgetAlertForTesting = null;
    NotificationService.instance.onRescheduleForTesting = null;
    NotificationService.instance.setInitialisedForTesting(false, false);
    SyncService.instance.stopListening();
    SyncService.instance.onBudgetsChanged = null;
    SyncService.instance.onCategoriesChanged = null;
    await pumpEventQueue(times: 50);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await deleteDirCleanly(tempDir);
  });

  group('Issue 1 – Monthly Budget Edge Cases & Category Renaming', () {
    test('Renaming custom category updates current and historical budgets cleanly and blocks duplicates', () async {
      final dec5 = DateTime(2026, 12, 5, 10, 0);
      final state = createIsolatedState(dec5);

      await state.addTransaction(Transaction(
        id: 'tx_inc',
        title: 'Salary',
        amount: 50000.0,
        type: TransactionType.income,
        category: 'Salary',
        icon: Icons.account_balance_wallet_rounded,
        categoryColor: Colors.green,
        date: DateTime(2026, 11, 1),
      ));

      final petCat = CategoryItem(
        id: 'cat_pet',
        name: 'Pet Care',
        isExpense: true,
        isCustom: true,
        icon: Icons.pets_rounded,
        color: const Color(0xFFFF9100),
      );
      await state.addCustomCategory(petCat);

      // Historical (Nov) + Current (Dec) budgets and transactions
      await state.addBudget(Budget(
        id: 'b_nov_pet',
        category: 'Pet Care',
        limitAmount: 3000.0,
        year: 2026,
        month: 11,
      ));
      await state.addBudget(Budget(
        id: 'b_dec_pet',
        category: 'Pet Care',
        limitAmount: 3500.0,
        year: 2026,
        month: 12,
      ));
      await state.addTransaction(Transaction(
        id: 'tx_nov_pet',
        title: 'Pet Care',
        amount: 1200.0,
        type: TransactionType.expense,
        category: 'Pet Care',
        icon: Icons.pets_rounded,
        categoryColor: const Color(0xFFFF9100),
        date: DateTime(2026, 11, 14),
        note: 'Vaccines',
      ));
      await state.addTransaction(Transaction(
        id: 'tx_dec_pet',
        title: 'Vet Visit', // user custom title must be preserved
        amount: 900.0,
        type: TransactionType.expense,
        category: 'Pet Care',
        icon: Icons.pets_rounded,
        categoryColor: const Color(0xFFFF9100),
        date: DateTime(2026, 12, 3),
        note: 'Checkup',
      ));

      // Duplicate rename into existing default category 'Shopping' must fail
      final dupOk = await state.updateCategory(
        id: 'cat_pet',
        name: 'shopping',
      );
      expect(dupOk, isFalse);
      expect(state.customCategories.any((c) => c.name == 'Pet Care'), isTrue);

      // Valid edit: rename + recolor + new icon
      final ok = await state.updateCategory(
        id: 'cat_pet',
        name: 'Vet & Pets',
        icon: Icons.home_rounded,
        color: const Color(0xFFA855F7),
      );
      expect(ok, isTrue);

      // Budgets in BOTH Nov and Dec stay aligned with renamed category & spent totals
      final novBudgets = state.budgetsForMonth(2026, 11);
      final decBudgets = state.budgetsForMonth(2026, 12);
      expect(novBudgets.single.category, 'Vet & Pets');
      expect(novBudgets.single.calculateSpent(state.transactions), 1200.0);
      expect(decBudgets.single.category, 'Vet & Pets');
      expect(decBudgets.single.calculateSpent(state.transactions), 900.0);

      final novSummary = state.getMonthlyBudgetSummary(2026, 11);
      expect(novSummary.actualSpending, 1200.0);
      expect(novSummary.budgetSavings, 1800.0);

      // Transaction titles & custom visuals updated appropriately
      final novTx = state.transactions.firstWhere((t) => t.id == 'tx_nov_pet');
      final decTx = state.transactions.firstWhere((t) => t.id == 'tx_dec_pet');
      expect(novTx.title, 'Vet & Pets');
      expect(novTx.note, 'Vaccines');
      expect(novTx.icon.codePoint, Icons.home_rounded.codePoint);
      expect(decTx.title, 'Vet Visit');
      expect(decTx.category, 'Vet & Pets');

      // Reload from disk verifies persistence
      final reloaded = createIsolatedState(dec5);
      await reloaded.initFromStorage();
      expect(reloaded.budgetsForMonth(2026, 11).single.category, 'Vet & Pets');
      expect(reloaded.budgetsForMonth(2026, 12).single.category, 'Vet & Pets');
      expect(
        reloaded.transactions.firstWhere((t) => t.id == 'tx_dec_pet').icon.codePoint,
        Icons.home_rounded.codePoint,
      );
    });

    test('deleteBudget reschedules notifications cleanly', () async {
      final state = createIsolatedState(DateTime(2026, 12, 5));
      int rescheduleCount = 0;
      NotificationService.instance.onRescheduleForTesting = () {
        rescheduleCount++;
      };

      await state.addBudget(Budget(
        id: 'b_del_notif',
        category: 'Food & Drinks',
        limitAmount: 2000.0,
        year: 2026,
        month: 12,
      ));
      final afterAdd = rescheduleCount;
      expect(afterAdd, greaterThan(0));

      await state.deleteBudget('b_del_notif');
      expect(rescheduleCount, greaterThan(afterAdd));
    });
  });

  group('Issue 2 – HomeScreen Monthly Period Consistency & Today Label', () {
    testWidgets('HomeScreen displays monthly Income and monthly Spent together, keeping Today spending separately labelled', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final today = DateTime(2026, 12, 10, 14, 0);
      final state = createIsolatedState(today);

      await tester.runAsync(() async {
        // Previous month (must NOT appear in current month figures)
        await state.addTransaction(Transaction(
          id: 'tx_nov_inc',
          title: 'Nov Salary',
          amount: 40000.0,
          type: TransactionType.income,
          category: 'Salary',
          icon: Icons.account_balance_wallet_rounded,
          categoryColor: Colors.green,
          date: DateTime(2026, 11, 25),
        ));
        await state.addTransaction(Transaction(
          id: 'tx_nov_exp',
          title: 'Nov Rent',
          amount: 10000.0,
          type: TransactionType.expense,
          category: 'Bills & Utilities',
          icon: Icons.receipt_long_rounded,
          categoryColor: Colors.orange,
          date: DateTime(2026, 11, 26),
        ));

        // Current month income (Dec 1)
        await state.addTransaction(Transaction(
          id: 'tx_dec_inc',
          title: 'Dec Salary',
          amount: 25000.0,
          type: TransactionType.income,
          category: 'Salary',
          icon: Icons.account_balance_wallet_rounded,
          categoryColor: Colors.green,
          date: DateTime(2026, 12, 1),
        ));
        // Earlier this month expense (Dec 3): ₹1,500
        await state.addTransaction(Transaction(
          id: 'tx_dec_earlier',
          title: 'Groceries',
          amount: 1500.0,
          type: TransactionType.expense,
          category: 'Groceries',
          icon: Icons.local_grocery_store_rounded,
          categoryColor: Colors.teal,
          date: DateTime(2026, 12, 3),
        ));
        // Today expense (Dec 10): ₹500
        await state.addTransaction(Transaction(
          id: 'tx_dec_today',
          title: 'Coffee',
          amount: 500.0,
          type: TransactionType.expense,
          category: 'Food & Drinks',
          icon: Icons.restaurant_rounded,
          categoryColor: Colors.pink,
          date: DateTime(2026, 12, 10, 9, 30),
        ));
        // Investment transfer this month (excluded from monthly expenses)
        await state.addTransaction(Transaction(
          id: 'tx_dec_inv',
          title: 'Gold SIP',
          amount: 3000.0,
          type: TransactionType.transfer,
          category: 'Gold Investment',
          icon: Icons.monetization_on_rounded,
          categoryColor: Colors.amber,
          date: DateTime(2026, 12, 5),
        ));
      });

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await pumpFrames(tester, maxFrames: 20);

      expect(state.monthIncome, 25000.0);
      expect(state.monthExpense, 2000.0);
      expect(state.todaySpending, 500.0);

      expect(find.text('This Month'), findsOneWidget);
      expect(find.text('Income: ₹25000'), findsOneWidget);
      expect(find.text('Spent: ₹2000'), findsOneWidget);
      expect(find.text("Today's spending: ₹500"), findsOneWidget);
      expect(find.text("You've spent ₹500 today."), findsOneWidget);
    });
  });

  group('Issue 4 – Custom Categories Consistency, Edit & Safe Deletion', () {
    test('Deleting custom category offline preserves transaction history & tombstone prevents cloud resurrection', () async {
      final now = DateTime(2026, 12, 5, 11, 0);
      final state = createIsolatedState(now);
      state.initSyncForTesting('user_cat_sync');

      final customCat = CategoryItem(
        id: 'cat_coffee_sub',
        name: 'Specialty Coffee',
        isExpense: true,
        isCustom: true,
        icon: Icons.local_cafe_rounded,
        color: const Color(0xFFFF9100),
        updatedAt: DateTime(2026, 12, 1),
        userId: 'user_cat_sync',
      );
      await state.addCustomCategory(customCat);

      await state.addBudget(Budget(
        id: 'b_coffee_nov',
        category: 'Specialty Coffee',
        limitAmount: 1000.0,
        year: 2026,
        month: 11,
      ));
      await state.addTransaction(Transaction(
        id: 'tx_coffee_1',
        title: 'Specialty Coffee',
        amount: 350.0,
        type: TransactionType.expense,
        category: 'Specialty Coffee',
        icon: Icons.local_cafe_rounded,
        categoryColor: const Color(0xFFFF9100),
        date: DateTime(2026, 11, 20),
      ));

      await state.deleteCategory('cat_coffee_sub');

      // Removed from active pickers
      expect(state.customCategories.any((c) => c.id == 'cat_coffee_sub'), isFalse);

      // Historical transaction & budget remain 100% preserved
      final preservedTx = state.transactions.firstWhere((t) => t.id == 'tx_coffee_1');
      expect(preservedTx.category, 'Specialty Coffee');
      expect(preservedTx.title, 'Specialty Coffee');
      expect(preservedTx.icon.codePoint, Icons.local_cafe_rounded.codePoint);
      expect(
        state.budgetsForMonth(2026, 11).single.calculateSpent(state.transactions),
        350.0,
      );

      // Stale remote snapshot from before deletion must NOT resurrect deleted category
      SyncService.instance.onCategoriesChanged?.call([
        customCat.copyWith(updatedAt: DateTime(2026, 12, 1)),
      ]);
      expect(state.customCategories.any((c) => c.id == 'cat_coffee_sub'), isFalse);

      // Visual resolver still recovers original icon/color for deleted custom category
      final visual = state.resolveCategoryVisual('Specialty Coffee', isExpense: true);
      expect(visual.icon.codePoint, Icons.local_cafe_rounded.codePoint);
      expect(visual.color.toARGB32(), const Color(0xFFFF9100).toARGB32());
    });

    testWidgets('Custom category renders consistently across BudgetManagementScreen, InsightsScreen, CategoryBreakdownScreen, and AnalyticsScreen', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime(2026, 12, 12, 12, 0);
      final state = createIsolatedState(now);

      final customPetFood = CategoryItem(
        id: 'cat_pet_food',
        name: 'Pet Food',
        isExpense: true,
        isCustom: true,
        icon: Icons.pets_rounded,
        color: const Color(0xFFA855F7),
      );

      await tester.runAsync(() async {
        await state.addTransaction(Transaction(
          id: 'tx_sal_b2',
          title: 'Salary',
          amount: 20000.0,
          type: TransactionType.income,
          category: 'Salary',
          icon: Icons.account_balance_wallet_rounded,
          categoryColor: Colors.green,
          date: DateTime(2026, 12, 1),
        ));
        await state.addCustomCategory(customPetFood);
        await state.addBudget(Budget(
          id: 'b_pet_food_dec',
          category: 'Pet Food',
          limitAmount: 2000.0,
          year: 2026,
          month: 12,
        ));
        await state.addTransaction(Transaction(
          id: 'tx_pet_food_1',
          title: 'Dog Kibble',
          amount: 800.0,
          type: TransactionType.expense,
          category: 'Pet Food',
          icon: Icons.pets_rounded,
          categoryColor: const Color(0xFFA855F7),
          date: DateTime(2026, 12, 8),
        ));
        await state.addTransaction(Transaction(
          id: 'tx_food_drinks_1',
          title: 'Lunch',
          amount: 400.0,
          type: TransactionType.expense,
          category: 'Food & Drinks',
          icon: Icons.restaurant_rounded,
          categoryColor: const Color(0xFFFF3366),
          date: DateTime(2026, 12, 9),
        ));
      });

      // 1. BudgetManagementScreen renders custom icon & color on Pet Food card
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: BudgetManagementScreen()),
        ),
      );
      await pumpFrames(tester, maxFrames: 20);
      expect(find.text('Pet Food'), findsOneWidget);
      final budgetPetIcon = tester.widget<Icon>(find.byIcon(Icons.pets_rounded).first);
      expect(budgetPetIcon.color?.toARGB32(), const Color(0xFFA855F7).toARGB32());

      // 2. InsightsScreen shows real custom icon/color AND opens CategoryBreakdownScreen without alias leakage
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(key: UniqueKey(), home: const InsightsScreen()),
        ),
      );
      await pumpFrames(tester, maxFrames: 20);
      expect(find.text('Pet Food'), findsOneWidget);
      expect(find.text('Food & Drinks'), findsOneWidget);
      expect(find.byIcon(Icons.pets_rounded), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('category_breakdown_item_Pet Food')));
      await pumpFrames(tester, maxFrames: 30);

      // CategoryBreakdownScreen for 'Pet Food' MUST only include Dog Kibble (₹800), NOT Lunch ('Food & Drinks')
      expect(find.text('Dog Kibble'), findsOneWidget);
      expect(find.text('Lunch'), findsNothing);
      expect(find.text('₹ 800'), findsWidgets);

      // 3. AnalyticsScreen renders custom icon & color for Pet Food
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(key: UniqueKey(), home: const AnalyticsScreen()),
        ),
      );
      await pumpFrames(tester, maxFrames: 20);
      expect(find.text('Pet Food'), findsOneWidget);
      final analyticsPetIcon = tester.widget<Icon>(find.byIcon(Icons.pets_rounded).first);
      expect(analyticsPetIcon.color?.toARGB32(), const Color(0xFFA855F7).toARGB32());
    });

    testWidgets('CategoryManagementScreen creates, edits, and deletes custom categories without losing history', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime(2026, 12, 12, 12, 0);
      final state = createIsolatedState(now);
      await tester.runAsync(() async {
        await state.addCustomCategory(CategoryItem(
          id: 'cat_ui_gym',
          name: 'Gym',
          isExpense: true,
          isCustom: true,
          icon: Icons.fitness_center_rounded,
          color: const Color(0xFF00E676),
        ));
        await state.addTransaction(Transaction(
          id: 'tx_ui_gym',
          title: 'Gym',
          amount: 1200.0,
          type: TransactionType.expense,
          category: 'Gym',
          icon: Icons.fitness_center_rounded,
          categoryColor: const Color(0xFF00E676),
          date: now,
        ));
      });

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: CategoryManagementScreen()),
        ),
      );
      await pumpFrames(tester, maxFrames: 20);
      expect(find.text('Gym'), findsOneWidget);

      // Edit category name
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await pumpFrames(tester, maxFrames: 20);
      expect(find.text('Edit Category'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Fitness Club');
      await tester.tap(find.text('Save Changes'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await pumpFrames(tester, maxFrames: 20);

      expect(find.text('Fitness Club'), findsOneWidget);
      expect(state.transactions.first.category, 'Fitness Club');

      // Delete category and confirm history stays preserved
      await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
      await pumpFrames(tester, maxFrames: 20);
      expect(find.text('Delete Category?'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await pumpFrames(tester, maxFrames: 20);

      expect(state.customCategories.any((c) => c.id == 'cat_ui_gym'), isFalse);
      expect(state.transactions.first.category, 'Fitness Club');
      expect(state.transactions.first.title, 'Fitness Club');
    });

    testWidgets('AddTransactionScreen & EditTransactionScreen integrate Manage Categories and retain renamed selection', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime(2026, 12, 12, 12, 0);
      final state = createIsolatedState(now);
      await tester.runAsync(() async {
        await state.addCustomCategory(CategoryItem(
          id: 'cat_manage_test',
          name: 'Subscriptions',
          isExpense: true,
          isCustom: true,
          icon: Icons.subscriptions_rounded,
          color: const Color(0xFF00E5FF),
        ));
      });

      // Open AddTransactionScreen, open picker, navigate to Manage, rename 'Subscriptions' -> 'Streaming'
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(
            home: AddTransactionScreen(initialType: TransactionType.expense),
          ),
        ),
      );
      await pumpFrames(tester, maxFrames: 20);

      await tester.ensureVisible(find.text('Category'));
      await tester.tap(find.text('Category'));
      await pumpFrames(tester, maxFrames: 20);
      await tester.tap(find.text('Subscriptions'));
      await pumpFrames(tester, maxFrames: 20);
      expect(find.text('Subscriptions'), findsOneWidget);

      // Re-open picker and tap Manage
      await tester.tap(find.text('Category'));
      await pumpFrames(tester, maxFrames: 20);
      await tester.tap(find.text('Manage'));
      await pumpFrames(tester, maxFrames: 30);

      expect(find.text('Categories'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await pumpFrames(tester, maxFrames: 20);
      await tester.enterText(find.byType(TextField).first, 'Streaming');
      await tester.tap(find.text('Save Changes'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await pumpFrames(tester, maxFrames: 20);

      // Return to AddTransactionScreen -> selected category retains 'Streaming' via ID match!
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
      await pumpFrames(tester, maxFrames: 30);
      expect(find.text('Streaming'), findsOneWidget);

      // Also verify EditTransactionScreen picker exposes Manage button
      final sampleTx = Transaction(
        id: 'tx_edit_manage',
        title: 'Streaming',
        amount: 299.0,
        type: TransactionType.expense,
        category: 'Streaming',
        icon: Icons.subscriptions_rounded,
        categoryColor: const Color(0xFF00E5FF),
        date: now,
      );
      await tester.runAsync(() => state.addTransaction(Transaction(
            id: 'tx_inc_edit_manage',
            title: 'Salary',
            amount: 5000.0,
            type: TransactionType.income,
            category: 'Salary',
            icon: Icons.wallet,
            categoryColor: Colors.green,
            date: now,
          )));
      await tester.runAsync(() => state.addTransaction(sampleTx));

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(home: EditTransactionScreen(transaction: sampleTx)),
        ),
      );
      await pumpFrames(tester, maxFrames: 20);
      await tester.tap(find.text('Streaming').last);
      await pumpFrames(tester, maxFrames: 20);
      expect(find.text('Manage'), findsOneWidget);
    });
  });
}
