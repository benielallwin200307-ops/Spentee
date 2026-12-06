import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/motivation.dart';
import 'package:spentee/models/roast.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/reminders_screen.dart';
import 'package:spentee/services/motivation_engine.dart';
import 'package:spentee/services/motivation_library.dart';
import 'package:spentee/services/notification_history_store.dart';
import 'package:spentee/services/notification_insights_engine.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/services/roast_engine.dart';
import 'package:spentee/state/app_state.dart';

Transaction _tx({
  required String id,
  required String title,
  required double amount,
  required String category,
  required DateTime date,
  TransactionType type = TransactionType.expense,
  bool isDeleted = false,
  String note = '',
}) {
  return Transaction(
    id: id,
    title: title,
    amount: amount,
    type: type,
    category: category,
    date: date,
    icon: Icons.receipt_long,
    categoryColor: Colors.teal,
    isDeleted: isDeleted,
    note: note,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spentee_notif_upgrade_test_');
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
    NotificationService.instance.setUseFakePluginForTesting(true);
  });

  tearDown(() async {
    NotificationService.instance.resetForTesting();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  group('Phase 3: Daily Reminder Tests', () {
    test('Default 10 PM, user-selected time changes, disable/cancel, and timezone boundaries', () async {
      final svc = NotificationService.instance;
      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);
      final mondayMorning = DateTime(2026, 12, 7, 9, 0);
      state.setNowProviderForTesting(() => mondayMorning);
      await state.setUserProfile(
        name: 'Asha',
        email: 'asha@example.com',
        uid: 'uid_daily_1',
        onboardingCompleted: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      var daily = svc.scheduledNotificationsForTesting
          .where((n) => n.kind == 'daily')
          .toList();
      expect(daily.length, 1);
      expect(daily.first.id, NotifId.daily);
      expect(daily.first.title, 'Daily Reminder');
      expect(daily.first.body, 'Have you added all your expenses for today?');
      expect(daily.first.scheduledAt.hour, 22);
      expect(daily.first.scheduledAt.minute, 0);
      expect(daily.first.repeating, isTrue);

      // Update time to 8:15 AM -> before 9 AM so next instance is tomorrow
      state.setNotificationTime('08:15');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      daily = svc.scheduledNotificationsForTesting
          .where((n) => n.kind == 'daily')
          .toList();
      expect(daily.length, 1);
      expect(daily.first.scheduledAt.hour, 8);
      expect(daily.first.scheduledAt.minute, 15);
      expect(daily.first.scheduledAt.day, 8);

      // Respects Tokyo timezone
      tz.setLocalLocation(tz.getLocation('Asia/Tokyo'));
      await svc.scheduleDailyReminder('21:45', DateTime(2026, 12, 7, 10, 0), 'uid_daily_1');
      daily = svc.scheduledNotificationsForTesting
          .where((n) => n.kind == 'daily')
          .toList();
      expect(daily.first.scheduledAt.location.name, 'Asia/Tokyo');
      expect(daily.first.scheduledAt.hour, 21);
      expect(daily.first.scheduledAt.minute, 45);

      // Disable cancels daily without dropping weekly/weekday slots
      state.setNotification('daily', false);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(svc.scheduledNotificationsForTesting.where((n) => n.kind == 'daily'), isEmpty);
    });
  });

  group('Phase 4: Real Weekly Spending Summary Tests', () {
    test('Sunday 11 AM scheduling, Mon-Sun 11 AM cutoff, Indian formatting, classification & privacy masking', () async {
      final svc = NotificationService.instance;
      // Wednesday 2026-12-09 14:00 -> upcoming Sunday is 2026-12-13 11:00 AM
      final wednesday = DateTime(2026, 12, 9, 14, 0);
      final mondayStart = DateTime(2026, 12, 7, 8, 30);
      final sundayBeforeCutoff = DateTime(2026, 12, 13, 10, 45);
      final sundayAfterCutoff = DateTime(2026, 12, 13, 11, 5);
      final prevWeekSunday = DateTime(2026, 12, 6, 20, 0);

      final txs = [
        _tx(id: 'w1', title: 'Swiggy', amount: 1650, category: 'Food', date: mondayStart),
        _tx(id: 'w2', title: 'Mall', amount: 1200, category: 'Shopping', date: wednesday),
        _tx(id: 'w3', title: 'Uber', amount: 650, category: 'Transport', date: sundayBeforeCutoff),
        _tx(id: 'w4', title: 'Apollo Clinic', amount: 1350, category: 'Medical', date: wednesday),
        // Excluded entries:
        _tx(id: 'ex_after', title: 'Sunday Lunch', amount: 900, category: 'Food', date: sundayAfterCutoff),
        _tx(id: 'ex_prev', title: 'Old Dinner', amount: 2500, category: 'Food', date: prevWeekSunday),
        _tx(id: 'ex_inc', title: 'Freelance', amount: 15000, category: 'Salary', date: wednesday, type: TransactionType.income),
        _tx(id: 'ex_tr', title: 'SIP', amount: 5000, category: 'Investment', date: wednesday, type: TransactionType.transfer),
        _tx(id: 'ex_lent', title: 'Lent Friend', amount: 2000, category: 'Loans', date: wednesday, type: TransactionType.lent),
        _tx(id: 'ex_del', title: 'Mistake', amount: 9999, category: 'Shopping', date: wednesday, isDeleted: true),
      ];

      final report = NotificationInsightsEngine.computeWeeklySummary(
        transactions: txs,
        sundayCutoff: DateTime(2026, 12, 13, 11, 0),
      );
      // 1650 + 1200 + 650 + 1350 = 4850
      expect(report.totalExpense, equals(4850.0));
      expect(report.periodStart, equals(DateTime(2026, 12, 7, 0, 0)));
      expect(report.periodEnd, equals(DateTime(2026, 12, 13, 11, 0)));
      expect(report.topCategories.map((c) => c.category), containsAll(['Food', 'Essentials', 'Shopping']));
      // Sensitive category 'Medical' is masked to 'Essentials' and never exposed literally
      final body = report.buildBody(language: 'English');
      expect(body, contains('₹4,850'));
      expect(body, contains('Mon'));
      expect(body, contains('Sun 11 AM'));
      expect(body, isNot(contains('Medical')));
      expect(body, isNot(contains('Apollo Clinic')));

      // Scheduling puts exactly 1 weekly summary at Sunday 11:00 AM
      await svc.scheduleWeeklyReminder(
        transactions: txs,
        language: 'English',
        nowOverride: wednesday,
        accountUid: 'uid_week',
      );
      final weekly = svc.scheduledNotificationsForTesting
          .where((n) => n.kind == 'weekly')
          .toList();
      expect(weekly.length, 1);
      expect(weekly.first.id, NotifId.weekly);
      expect(weekly.first.title, '📊 Your Weekly Spending Summary');
      expect(weekly.first.scheduledAt.weekday, DateTime.sunday);
      expect(weekly.first.scheduledAt.hour, 11);
      expect(weekly.first.scheduledAt.minute, 0);
      expect(weekly.first.body, contains('₹4,850'));
    });

    test('Empty spending context produces truthful zero-spend summary without fabricating categories', () async {
      final svc = NotificationService.instance;
      final friday = DateTime(2026, 12, 11, 10, 0);

      await svc.scheduleWeeklyReminder(
        transactions: const [],
        language: 'English',
        nowOverride: friday,
        accountUid: 'uid_zero_week',
      );
      final weekly = svc.scheduledNotificationsForTesting
          .where((n) => n.kind == 'weekly')
          .single;
      expect(weekly.body, contains('₹0'));
      expect(weekly.body, contains('Mon'));
      expect(weekly.body, contains('Sun 11 AM'));
      expect(weekly.body, isNot(contains('Food')));
      expect(weekly.body, isNot(contains('Shopping')));
    });

    test('Weekly summary respects timezone boundaries cleanly (New York Sunday morning)', () async {
      final ny = tz.getLocation('America/New_York');
      tz.setLocalLocation(ny);
      final svc = NotificationService.instance;
      // Sunday 09:30 AM New York -> schedules THIS Sunday at 11:00 AM New York
      final sundayMorning = tz.TZDateTime(ny, 2026, 12, 13, 9, 30);
      await svc.scheduleWeeklyReminder(
        transactions: const [],
        nowOverride: sundayMorning,
        accountUid: 'uid_ny',
      );
      var weekly = svc.scheduledNotificationsForTesting.singleWhere((n) => n.kind == 'weekly');
      expect(weekly.scheduledAt.day, 13);
      expect(weekly.scheduledAt.hour, 11);
      expect(weekly.scheduledAt.location.name, 'America/New_York');

      // Sunday 11:30 AM New York -> next Sunday is Dec 20 at 11:00 AM
      await svc.scheduleWeeklyReminder(
        transactions: const [],
        nowOverride: tz.TZDateTime(ny, 2026, 12, 13, 11, 30),
        accountUid: 'uid_ny',
      );
      weekly = svc.scheduledNotificationsForTesting.singleWhere((n) => n.kind == 'weekly');
      expect(weekly.scheduledAt.day, 20);
      expect(weekly.scheduledAt.hour, 11);
    });
  });

  group('Phase 2 & 10: Weekday Alternation & Week-Boundary Tests', () {
    test('Mon/Wed/Fri = Roast, Tue/Thu/Sat = Motivation, Sun = Weekly Summary only across week boundaries', () async {
      final svc = NotificationService.instance;
      // Start on Saturday 2026-12-12 09:00 AM so rolling 7 days crosses Sunday into next week Mon..Fri!
      final saturday = DateTime(2026, 12, 12, 9, 0);
      final txs = [
        _tx(id: 't1', title: 'Dinner', amount: 900, category: 'Food & Dining', date: saturday),
        _tx(id: 't2', title: 'Snacks', amount: 120, category: 'Food & Dining', date: saturday),
        _tx(id: 't3', title: 'Shirt', amount: 1400, category: 'Shopping', date: saturday),
      ];

      await svc.rescheduleAll(
        notifications: {'daily': true, 'weekly': true, 'roasts': true, 'budget': true},
        notificationTime: '22:00',
        transactions: txs,
        accountUid: 'uid_alt',
        nowOverride: saturday,
      );

      final scheduled = svc.scheduledNotificationsForTesting;
      final byId = {for (final e in scheduled) e.id: e};

      expect(byId[NotifId.roastMonday]!.kind, 'roast');
      expect(byId[NotifId.roastMonday]!.scheduledAt.weekday, DateTime.monday);
      expect(byId[NotifId.motivationTuesday]!.kind, 'motivation');
      expect(byId[NotifId.motivationTuesday]!.scheduledAt.weekday, DateTime.tuesday);
      expect(byId[NotifId.roastWednesday]!.kind, 'roast');
      expect(byId[NotifId.roastWednesday]!.scheduledAt.weekday, DateTime.wednesday);
      expect(byId[NotifId.motivationThursday]!.kind, 'motivation');
      expect(byId[NotifId.motivationThursday]!.scheduledAt.weekday, DateTime.thursday);
      expect(byId[NotifId.roastFriday]!.kind, 'roast');
      expect(byId[NotifId.roastFriday]!.scheduledAt.weekday, DateTime.friday);
      expect(byId[NotifId.motivationSaturday]!.kind, 'motivation');
      expect(byId[NotifId.motivationSaturday]!.scheduledAt.weekday, DateTime.saturday);
      expect(byId[NotifId.weekly]!.kind, 'weekly');
      expect(byId[NotifId.weekly]!.scheduledAt.weekday, DateTime.sunday);

      // No Roast or Motivation scheduled on Sunday, all 11 AM slots at 11:00
      final sundayEntries = scheduled.where((e) => e.scheduledAt.weekday == DateTime.sunday).toList();
      expect(sundayEntries.every((e) => e.kind == 'weekly' || e.kind == 'daily'), isTrue);
      expect(
        scheduled.where((e) => e.kind == 'roast' || e.kind == 'motivation').every((e) => e.scheduledAt.hour == 11 && e.scheduledAt.minute == 0),
        isTrue,
      );

      // When 'roasts' disabled, all Mon-Sat slots cancel while weekly & daily remain
      await svc.rescheduleAll(
        notifications: {'daily': true, 'weekly': true, 'roasts': false, 'budget': true},
        notificationTime: '22:00',
        transactions: txs,
        accountUid: 'uid_alt',
        nowOverride: saturday,
      );
      expect(svc.scheduledNotificationsForTesting.where((e) => e.kind == 'roast' || e.kind == 'motivation'), isEmpty);
      expect(svc.scheduledNotificationsForTesting.where((e) => e.kind == 'weekly').length, 1);
      expect(svc.scheduledNotificationsForTesting.where((e) => e.kind == 'daily').length, 1);
    });
  });

  group('Phase 5, 6, 7 & 8: Motivation Variety, Insights Engine & Repetition Prevention Tests', () {
    test('MotivationLibrary has >= 150 unique messages spanning all 20 themes and 6 languages', () {
      expect(MotivationLibrary.allDefinitions.length, greaterThanOrEqualTo(150));

      final themesCovered = MotivationLibrary.allDefinitions.map((d) => d.theme).toSet();
      expect(themesCovered.length, equals(MotivationTheme.values.length),
          reason: 'All 20 MotivationTheme values must be covered');

      final uniqueIds = MotivationLibrary.allDefinitions.map((d) => d.id).toSet();
      expect(uniqueIds.length, equals(MotivationLibrary.allDefinitions.length));

      final englishTexts = MotivationLibrary.allDefinitions
          .map((d) => d.translations['English']!.trim())
          .toSet();
      expect(englishTexts.length, equals(MotivationLibrary.allDefinitions.length),
          reason: 'Every motivation message must be unique');

      const langs = ['English', 'Tamil', 'Telugu', 'Hindi', 'Malayalam', 'Kannada'];
      for (final lang in langs) {
        final items = MotivationLibrary.getAllForLanguage(lang);
        expect(items.length, equals(MotivationLibrary.allDefinitions.length));
        for (final item in items) {
          expect(item.text.trim(), isNotEmpty);
        }
      }
    });

    test('Account-based motivation selection & general fallback without fabricated claims', () {
      final now = DateTime(2026, 12, 10, 11, 0);
      // Empty history -> strictly general motivation
      final emptyRes = DynamicMotivationEngine.generateNotificationMotivation(
        transactions: const [],
        language: 'English',
        referenceDate: now,
      );
      expect(emptyRes.item.contextType, MotivationContextType.general);
      expect(emptyRes.observationKey, 'general_no_context');

      // Spending decreased compared to previous week -> triggers spendingDecreased context
      final decreasingTxs = [
        _tx(id: 'p1', title: 'Shop', amount: 3000, category: 'Shopping', date: now.subtract(const Duration(days: 9))),
        _tx(id: 'p2', title: 'Food', amount: 2000, category: 'Food', date: now.subtract(const Duration(days: 8))),
        _tx(id: 'c1', title: 'Lunch', amount: 400, category: 'Food', date: now.subtract(const Duration(days: 1))),
      ];
      final decRes = DynamicMotivationEngine.generateNotificationMotivation(
        transactions: decreasingTxs,
        language: 'Hindi',
        referenceDate: now,
      );
      expect(decRes.item.language, 'Hindi');
      expect(decRes.item.contextType, MotivationContextType.spendingDecreased);
    });

    test('Repetition cooldown prevents consecutive repeats of message IDs, themes, and observations', () {
      final txs = [
        _tx(id: '1', title: 'Dinner', amount: 1800, category: 'Food & Dining', date: DateTime(2026, 12, 1, 19, 0)),
        _tx(id: '2', title: 'Burger', amount: 1200, category: 'Food & Dining', date: DateTime(2026, 12, 3, 20, 0)),
        _tx(id: '3', title: 'Sneakers', amount: 3500, category: 'Shopping', date: DateTime(2026, 12, 5, 16, 0)),
        _tx(id: '4', title: 'Coffee', amount: 120, category: 'Food & Dining', date: DateTime(2026, 12, 6, 10, 0)),
        _tx(id: '5', title: 'Tea', amount: 80, category: 'Food & Dining', date: DateTime(2026, 12, 6, 17, 0)),
        _tx(id: '6', title: 'Snacks', amount: 100, category: 'Food & Dining', date: DateTime(2026, 12, 7, 10, 0)),
      ];
      final budgets = [
        Budget(id: 'b1', category: 'Food & Dining', limitAmount: 2000, year: 2026, month: 12),
      ];

      var history = <NotificationHistoryEntry>[];
      final chosenIds = <String>[];
      final chosenThemes = <String>[];
      for (int i = 0; i < 4; i++) {
        final day = DateTime(2026, 12, 7 + i * 2, 11, 0); // Mon, Wed, Fri, Sun+1
        final roast = DynamicRoastEngine.generateNotificationRoast(
          transactions: txs,
          budgets: budgets,
          language: 'English',
          intensity: RoastIntensity.savage,
          history: history,
          referenceDate: day,
        );
        expect(roast, isNotNull);
        if (chosenIds.isNotEmpty) {
          expect(roast!.id, isNot(equals(chosenIds.last)));
        }
        chosenIds.add(roast!.id);
        chosenThemes.add(roast.situation?.name ?? roast.category);
        history = NotificationHistoryStore.upsertEntry(
          history,
          NotificationHistoryEntry(
            messageId: roast.id,
            kind: 'roast',
            theme: roast.situation?.name ?? roast.category,
            observation: '${roast.situation?.name ?? roast.category}:${roast.category}',
            dateKey: NotificationHistoryEntry.formatDateKey(day),
            scheduledFor: day,
          ),
        );
      }
      expect(chosenIds.toSet().length, greaterThanOrEqualTo(3));

      // Motivation consecutive selection never repeats same ID or theme back-to-back
      var motHistory = <NotificationHistoryEntry>[];
      String? prevMotId;
      String? prevMotTheme;
      for (int i = 0; i < 6; i++) {
        final day = DateTime(2026, 12, 8 + i * 2, 11, 0);
        final res = DynamicMotivationEngine.generateNotificationMotivation(
          transactions: txs,
          budgets: budgets,
          history: motHistory,
          referenceDate: day,
        );
        if (prevMotId != null) {
          expect(res.item.id, isNot(equals(prevMotId)));
          expect(res.item.theme.name, isNot(equals(prevMotTheme)));
        }
        prevMotId = res.item.id;
        prevMotTheme = res.item.theme.name;
        motHistory = NotificationHistoryStore.upsertEntry(
          motHistory,
          NotificationHistoryEntry(
            messageId: res.item.id,
            kind: 'motivation',
            theme: res.item.theme.name,
            observation: res.observationKey,
            dateKey: NotificationHistoryEntry.formatDateKey(day),
            scheduledFor: day,
          ),
        );
      }
    });

    test('AppState isolates notification history strictly per account UID', () async {
      final refNow = DateTime(2026, 12, 7, 9, 0);
      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);
      state.setNowProviderForTesting(() => refNow);

      await state.setUserProfile(name: 'User A', email: 'a@example.com', uid: 'hist_a', onboardingCompleted: true);
      await state.addTransaction(_tx(id: 'a1', title: 'Sushi', amount: 1500, category: 'Food', date: refNow));
      await state.addTransaction(_tx(id: 'a2', title: 'Pizza', amount: 900, category: 'Food', date: refNow));
      await state.addTransaction(_tx(id: 'a3', title: 'Cab', amount: 300, category: 'Transport', date: refNow));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(state.notificationHistory, isNotEmpty);

      // Switch to User B -> User A history must never bleed into User B
      await state.setUserProfile(name: 'User B', email: 'b@example.com', uid: 'hist_b', onboardingCompleted: true);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(state.notificationHistory.where((e) => e.kind == 'roast'), isEmpty);

      // Logout clears in-memory history & scheduled notifications
      await state.logout();
      expect(state.notificationHistory, isEmpty);
      expect(NotificationService.instance.scheduledNotificationsForTesting, isEmpty);
    });
  });

  group('Phase 9: RemindersScreen Permission & Settings Reflection Tests', () {
    testWidgets('Denied OS notification permission shows warning banner and avoids misleading ON switches', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            home: RemindersScreen(
              checkNotificationsEnabledOverride: () async => false,
              checkExactAlarmsOverride: () async => false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Notifications Disabled in Device Settings'), findsOneWidget);
      final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
      expect(switches.length, 4);
      for (final sw in switches) {
        expect(sw.value, isFalse,
            reason: 'Switches must not appear ON when OS permission blocks notifications');
      }
    });

    testWidgets('Granted OS permission with restricted exact alarms displays informational warning and honors saved ON switches', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            home: RemindersScreen(
              checkNotificationsEnabledOverride: () async => true,
              checkExactAlarmsOverride: () async => false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Notifications Disabled in Device Settings'), findsNothing);
      expect(find.text('Battery / exact alarm limits active'), findsOneWidget);
      final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
      expect(switches.length, 4);
      for (final sw in switches) {
        expect(sw.value, isTrue);
      }
    });
  });
}
