import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/budget_management_screen.dart';
import 'package:spentee/screens/home_screen.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/services/sync_service.dart';
import 'package:spentee/state/app_state.dart';
import 'package:spentee/utils/date_restriction.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel adsChannel =
      MethodChannel('plugins.flutter.io/google_mobile_ads');

  late Directory tempDir;

  Future<AppState> createUserState({
    required DateTime now,
    required String uid,
    required String name,
    required String email,
  }) async {
    final state = AppState();
    state.setStorageDirOverrideForTesting(tempDir);
    state.setNowProviderForTesting(() => now);
    DateRestriction.setNowProviderForTesting(() => now);
    await state.setUserProfile(
      name: name,
      email: email,
      uid: uid,
    );
    return state;
  }

  Transaction makeTx({
    required String id,
    required double amount,
    required String category,
    required DateTime date,
    TransactionType type = TransactionType.expense,
  }) {
    return Transaction(
      id: id,
      title: category,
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
      } catch (_) {
        await Future.delayed(const Duration(milliseconds: 25));
      }
    }
  }

  setUp(() async {
    NotificationService.instance.setInitialisedForTesting(false, true);
    tempDir = await Directory.systemTemp.createTemp('spentee_budget_home_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(adsChannel, (_) async => null);
    NotificationService.instance.onBudgetAlertForTesting = null;
    SyncService.instance.onBudgetsChanged = null;
    SyncService.instance.onProfileChanged = null;
  });

  tearDown(() async {
    NotificationService.instance.onBudgetAlertForTesting = null;
    SyncService.instance.stopListening();
    SyncService.instance.onBudgetsChanged = null;
    SyncService.instance.onProfileChanged = null;
    DateRestriction.setNowProviderForTesting(null);
    NotificationService.instance.setInitialisedForTesting(false, false);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(adsChannel, null);
    await deleteDirCleanly(tempDir);
  });

  group('Budget Summary Home Card Behavior', () {
    testWidgets(
      'First-time user sees View strip, tapping View marks viewed, opens Budget section, and dismisses from Home',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final decNow = DateTime(2026, 12, 5, 10, 0);
        late AppState state;

        await tester.runAsync(() async {
          state = await createUserState(
            now: decNow,
            uid: 'local_user_view_strip',
            name: 'User One',
            email: 'u1@spentee.local',
          );
          await state.addTransaction(makeTx(
            id: 'tx_inc_nov',
            amount: 30000,
            category: 'Salary',
            type: TransactionType.income,
            date: DateTime(2026, 11, 1),
          ));
          await state.addBudget(Budget(
            id: 'b_nov_food',
            category: 'Food & Drinks',
            limitAmount: 5000,
            year: 2026,
            month: 11,
          ));
          await state.addTransaction(makeTx(
            id: 'tx_exp_nov',
            amount: 3200,
            category: 'Food & Drinks',
            date: DateTime(2026, 11, 12),
          ));
        });

        await tester.pumpWidget(
          AppStateScope(
            state: state,
            child: const MaterialApp(home: HomeScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Unviewed user sees previous month summary strip with View label
        expect(
          find.byKey(const ValueKey('home_prev_month_budget_summary_card')),
          findsOneWidget,
        );
        expect(find.text('November 2026 Summary'), findsOneWidget);
        expect(find.text('View'), findsOneWidget);
        expect(state.hasViewedBudgetSummary(2026, 11), isFalse);

        // 2. Tap View -> opens BudgetManagementScreen and marks 2026-11 viewed
        await tester.tap(find.text('View'));
        await tester.pumpAndSettle();

        expect(find.byType(BudgetManagementScreen), findsOneWidget);
        expect(find.text('November 2026 Budget'), findsOneWidget);
        expect(find.text('Month-End Budget Summary'), findsOneWidget);
        expect(
          find.text(
            'Great job! You stayed within your budget and saved ₹1,800 in November 2026.',
          ),
          findsOneWidget,
        );
        expect(state.hasViewedBudgetSummary(2026, 11), isTrue);

        // 3. Navigate back -> card is dismissed from HomeScreen while budgets & data remain intact
        await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
        await tester.pumpAndSettle();

        expect(find.byType(HomeScreen), findsOneWidget);
        expect(
          find.byKey(const ValueKey('home_prev_month_budget_summary_card')),
          findsNothing,
        );
        expect(find.text('November 2026 Summary'), findsNothing);
        expect(state.budgetsForMonth(2026, 11).length, 1);
        expect(
          state.getMonthlyBudgetSummary(2026, 11).budgetSavings,
          1800.0,
        );
        expect(tester.takeException(), isNull);

        await tester.runAsync(() async {
          await pumpEventQueue(times: 40);
        });
      },
    );

    testWidgets(
      'Tapping month-end Budget Summary card on Home marks it viewed without duplicate pushes and keeps Budget section summary visible',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final novEnd = DateTime(2026, 11, 30, 18, 0);
        late AppState state;

        await tester.runAsync(() async {
          state = await createUserState(
            now: novEnd,
            uid: 'local_user_month_end',
            name: 'MonthEnd User',
            email: 'me@spentee.local',
          );
          await state.addTransaction(makeTx(
            id: 'tx_inc_nov_e',
            amount: 25000,
            category: 'Salary',
            type: TransactionType.income,
            date: DateTime(2026, 11, 1),
          ));
          await state.addBudget(Budget(
            id: 'b_nov_end_food',
            category: 'Food & Drinks',
            limitAmount: 4000,
            year: 2026,
            month: 11,
          ));
          await state.addTransaction(makeTx(
            id: 'tx_exp_nov_e',
            amount: 2500,
            category: 'Food & Drinks',
            date: DateTime(2026, 11, 20),
          ));
        });

        await tester.pumpWidget(
          AppStateScope(
            state: state,
            child: const MaterialApp(home: HomeScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('home_budget_summary_card')),
          findsOneWidget,
        );
        expect(find.text('Month-End Budget Summary'), findsOneWidget);

        // Rapid double tap should only open a single BudgetManagementScreen route
        final cardFinder = find.byKey(const ValueKey('home_budget_summary_card'));
        await tester.tap(cardFinder);
        await tester.tap(cardFinder, warnIfMissed: false);
        await tester.pumpAndSettle();

        expect(find.byType(BudgetManagementScreen), findsOneWidget);
        expect(find.text('Month-End Budget Summary'), findsOneWidget);
        expect(state.hasViewedBudgetSummary(2026, 11), isTrue);

        await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
        await tester.pumpAndSettle();

        // Only back to Home (proving no duplicate route was stacked) and card stays gone
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(
          find.byKey(const ValueKey('home_budget_summary_card')),
          findsNothing,
        );
        expect(find.text('Month-End Budget Summary'), findsNothing);

        await tester.runAsync(() async {
          await pumpEventQueue(times: 40);
        });
      },
    );

    test(
      'Persists viewed state across restart, login/logout, and isolates strictly per user account',
      () async {
        final decNow = DateTime(2026, 12, 3, 12, 0);

        // 1. Account A sets November budget, views summary -> persisted to user A's storage
        final stateA = await createUserState(
          now: decNow,
          uid: 'user_account_a',
          name: 'Account A',
          email: 'a@spentee.local',
        );
        await stateA.addBudget(Budget(
          id: 'b_a_nov',
          category: 'Food & Drinks',
          limitAmount: 5000,
          year: 2026,
          month: 11,
        ));
        expect(stateA.hasViewedBudgetSummary(2026, 11), isFalse);

        await stateA.markBudgetSummaryViewed(2026, 11);
        expect(stateA.hasViewedBudgetSummary(2026, 11), isTrue);

        // 2. Simulated app restart for Account A -> viewed state stays persisted
        final restartedA = AppState();
        restartedA.setStorageDirOverrideForTesting(tempDir);
        restartedA.setNowProviderForTesting(() => decNow);
        await restartedA.initFromStorage();

        expect(restartedA.userUid, 'user_account_a');
        expect(restartedA.hasViewedBudgetSummary(2026, 11), isTrue);
        expect(restartedA.previousMonthBudgetSummary.hasBudgets, isTrue);

        // 3. Account A logs out -> Account B logs in -> Account B must NOT inherit Account A's viewed state
        await restartedA.logout();
        expect(restartedA.hasViewedBudgetSummary(2026, 11), isFalse);

        await restartedA.setUserProfile(
          name: 'Account B',
          email: 'b@spentee.local',
          uid: 'user_account_b',
        );
        await restartedA.addBudget(Budget(
          id: 'b_b_nov',
          category: 'Transport',
          limitAmount: 3000,
          year: 2026,
          month: 11,
        ));
        expect(restartedA.hasViewedBudgetSummary(2026, 11), isFalse);

        // 4. Logout Account B -> Account A logs back in -> Account A's viewed state remains true
        await restartedA.logout();
        await restartedA.setUserProfile(
          name: 'Account A',
          email: 'a@spentee.local',
          uid: 'user_account_a',
        );
        expect(restartedA.hasViewedBudgetSummary(2026, 11), isTrue);
        expect(restartedA.budgetsForMonth(2026, 11).length, 1);

        // 5. Even on a subsequent calendar day after month-end (e.g., Dec 1 after Nov 30 view),
        // Nov 2026 stays viewed and a future month (Dec 2026) remains independent
        expect(restartedA.hasViewedBudgetSummary(2026, 12), isFalse);

        await pumpEventQueue(times: 40);
      },
    );
  });
}
