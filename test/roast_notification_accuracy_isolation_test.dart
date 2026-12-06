import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/roast.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/services/roast_engine.dart';
import 'package:spentee/services/roast_library.dart';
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
    tempDir = await Directory.systemTemp.createTemp('spentee_roast_notif_test_');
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

  group('AI Roast Financial Accuracy', () {
    test('1. User with actual today spending prioritizes today transactions & category accurately', () {
      final refDate = DateTime(2026, 11, 18, 12, 0);
      final earlierInMonth = DateTime(2026, 11, 5, 19, 0);

      // Earlier this month: high Shopping, Today: Dining out
      final txs = [
        _tx(id: 'old_1', title: 'Online Haul', amount: 2500, category: 'Shopping', date: earlierInMonth),
        _tx(id: 'old_2', title: 'Shoes', amount: 2000, category: 'Shopping', date: earlierInMonth),
        _tx(id: 'today_1', title: 'Swiggy Dinner', amount: 850, category: 'Food & Dining', date: refDate),
        _tx(id: 'today_2', title: 'Cafe Coffee', amount: 350, category: 'Food & Dining', date: refDate),
      ];

      final roast = DynamicRoastEngine.generateRoast(
        transactions: txs,
        intensity: RoastIntensity.savage,
        language: 'English',
        referenceDate: refDate,
      );

      expect(roast.situation, anyOf(RoastCategory.foodDining, RoastCategory.spendingSpike, RoastCategory.categoryHeavy, RoastCategory.highSpendingCategories));
      expect(roast.text.toLowerCase(), contains('today'));
      expect(roast.text, isNot(contains('Shopping')));
      expect(roast.text, isNot(contains('4,500')));
    });

    test('2. User with spending earlier this month and ₹0 today NEVER gets false "spent today" roast', () {
      final refDate = DateTime(2026, 11, 18, 14, 0);
      final sixDaysAgo = DateTime(2026, 11, 12, 19, 0);
      final tenDaysAgo = DateTime(2026, 11, 8, 13, 0);

      final txs = [
        _tx(id: 'm1', title: 'Zomato', amount: 1500, category: 'Food & Dining', date: sixDaysAgo),
        _tx(id: 'm2', title: 'Lunch', amount: 1200, category: 'Food & Dining', date: tenDaysAgo),
        _tx(id: 'm3', title: 'Snacks', amount: 900, category: 'Food & Dining', date: tenDaysAgo),
      ];

      final matches = DynamicRoastEngine.getMatchingRoasts(
        transactions: txs,
        intensity: RoastIntensity.savage,
        language: 'English',
        referenceDate: refDate,
      );

      expect(matches, isNotEmpty);
      for (final item in matches) {
        final lower = item.text.toLowerCase();
        // Only zero-spend-today encouraging roasts may say "today" (explicitly noting 0 spend today)
        if (lower.contains('today') || lower.contains('daily')) {
          expect(
            item.situation == RoastCategory.disciplinedFrugal ||
                item.id == 'r_zero_today_spend',
            isTrue,
            reason: 'False today/daily claim found in roast ${item.id}: "${item.text}"',
          );
        }
      }

      // First generated roast should accurately reflect zero spend today or month summary
      final generated = DynamicRoastEngine.generateRoast(
        transactions: txs,
        intensity: RoastIntensity.savage,
        language: 'English',
        referenceDate: refDate,
      );
      expect(
        generated.id == 'r_zero_today_spend' ||
            generated.text.toLowerCase().contains('this month') ||
            !generated.text.toLowerCase().contains('today'),
        isTrue,
      );
    });

    test('3. User with zero spending this month (only old-month history) does NOT get false category or amount claims', () {
      final refDate = DateTime(2026, 12, 4, 15, 0);
      final lastMonth = DateTime(2026, 11, 14, 18, 0);

      final txs = [
        _tx(id: 'nov1', title: 'Pizza', amount: 1800, category: 'Food & Dining', date: lastMonth),
        _tx(id: 'nov2', title: 'Mall', amount: 4200, category: 'Shopping', date: lastMonth),
        _tx(id: 'nov3', title: 'Cab', amount: 650, category: 'Transport', date: lastMonth),
      ];

      final matches = DynamicRoastEngine.getMatchingRoasts(
        transactions: txs,
        intensity: RoastIntensity.brutal,
        language: 'English',
        referenceDate: refDate,
      );

      expect(matches.length, equals(1));
      expect(matches.first.id, equals('r_zero_month_spend'));
      expect(matches.first.situation, equals(RoastCategory.disciplinedFrugal));
      expect(matches.first.text, isNot(contains('Food')));
      expect(matches.first.text, isNot(contains('Shopping')));
      expect(matches.first.text, isNot(contains('4,200')));
    });

    test('4. Refunds and deleted transactions are accurately excluded/reconciled', () {
      final refDate = DateTime(2026, 11, 20, 12, 0);
      final earlierInMonth = DateTime(2026, 11, 10, 12, 0);

      // Deleted Shopping expense + refunded Food expense => net ₹0 spending this month
      final txs = [
        _tx(id: 'del1', title: 'Deleted Watch', amount: 9000, category: 'Shopping', date: refDate, isDeleted: true),
        _tx(id: 'f1', title: 'Catering Order', amount: 2000, category: 'Food & Dining', date: earlierInMonth),
        _tx(id: 'f2', title: 'Cancelled Refund', amount: 2500, category: 'Refund', date: refDate, type: TransactionType.income),
        _tx(id: 'tr1', title: 'Bank Transfer', amount: 5000, category: 'Transfer', date: refDate, type: TransactionType.transfer),
        _tx(id: 'f3', title: 'Tea', amount: 200, category: 'Food & Dining', date: refDate),
      ];

      final budgets = [
        Budget(
          id: 'b_food',
          category: 'Food & Dining',
          limitAmount: 1000,
          year: refDate.year,
          month: refDate.month,
        ),
      ];

      final roast = DynamicRoastEngine.generateRoast(
        transactions: txs,
        budgets: budgets,
        intensity: RoastIntensity.savage,
        language: 'English',
        referenceDate: refDate,
      );

      // Net month expense: 2000 + 200 - 2500 -> clamped to ₹0; deleted ₹9,000 ignored
      expect(roast.id, equals('r_zero_month_spend'));
      expect(roast.situation, equals(RoastCategory.disciplinedFrugal));
      expect(roast.text, isNot(contains('Shopping')));
      expect(roast.text, isNot(contains('9,000')));
      expect(roast.text, isNot(contains('Budget')));
    });

    test('5. Unavailable / insufficient transaction history skips spending roast scheduling & uses general motivation only', () async {
      final refDate = DateTime(2026, 11, 20, 10, 0);

      // Case A: Empty history -> notification roast returns null & 0 roast notifications scheduled
      expect(DynamicRoastEngine.generateNotificationRoast(transactions: [], referenceDate: refDate), isNull);
      await NotificationService.instance.scheduleRoastReminders(
        transactions: const [],
        language: 'English',
        enabled: true,
        isAuthenticated: true,
        accountUid: 'uid_empty',
        nowOverride: refDate,
      );
      final scheduledEmpty = NotificationService.instance.scheduledNotificationsForTesting;
      expect(scheduledEmpty.where((n) => n.kind == 'roast'), isEmpty);
      final emptyMotivations = scheduledEmpty.where((n) => n.kind == 'motivation').toList();
      expect(emptyMotivations.length, equals(3));
      for (final m in emptyMotivations) {
        expect(m.body, isNot(contains('₹')));
        expect(m.body.toLowerCase(), isNot(contains('last week')));
      }

      // Case B: Fewer than 3 active txs (ignoring deleted) -> skips roast scheduling
      final insufficient = [
        _tx(id: 'a1', title: 'Coffee', amount: 150, category: 'Food & Dining', date: refDate),
        _tx(id: 'a2', title: 'Bus', amount: 60, category: 'Transport', date: refDate),
        _tx(id: 'del', title: 'Deleted', amount: 5000, category: 'Shopping', date: refDate, isDeleted: true),
      ];
      expect(DynamicRoastEngine.generateNotificationRoast(transactions: insufficient, referenceDate: refDate), isNull);
      await NotificationService.instance.scheduleRoastReminders(
        transactions: insufficient,
        language: 'English',
        enabled: true,
        isAuthenticated: true,
        accountUid: 'uid_insufficient',
        nowOverride: refDate,
      );
      expect(
        NotificationService.instance.scheduledNotificationsForTesting
            .where((n) => n.kind == 'roast'),
        isEmpty,
      );
    });

    test('6. Friendly / Savage / Brutal modes and all 6 languages work accurately for zero-today and zero-month states', () {
      const langs = ['English', 'Tamil', 'Telugu', 'Hindi', 'Malayalam', 'Kannada'];
      for (final lang in langs) {
        final canonical = RoastLibrary.normalizeLanguage(lang);
        for (final mode in RoastIntensity.values) {
          final zeroMonth = RoastLibrary.getZeroMonthSpendRoast(lang, intensity: mode);
          final zeroToday = RoastLibrary.getZeroTodaySpendRoast(lang, intensity: mode);
          expect(zeroMonth.language, equals(canonical));
          expect(zeroMonth.intensity, equals(mode));
          expect(zeroMonth.text, isNotEmpty);
          expect(zeroToday.language, equals(canonical));
          expect(zeroToday.intensity, equals(mode));
          expect(zeroToday.text, isNotEmpty);
        }
      }
    });
  });

  group('Intelligent Scheduling & Anti-Burst / Timezone Guarantees', () {
    test('7. One-shot alternating Mon/Wed/Fri Roasts & Tue/Thu/Sat Motivations at 11 AM with accurate future-date context & zero duplicates', () async {
      final svc = NotificationService.instance;
      // Friday 2026-11-20 10:00 AM -> Today 11 AM is Friday (Roast), Sat (Motivation), Sun (Weekly), Mon/Wed (Roast), Tue/Thu (Motivation)
      final fridayMorning = DateTime(2026, 11, 20, 10, 0);
      final txsToday = [
        _tx(id: 't1', title: 'Sushi', amount: 1600, category: 'Food & Dining', date: fridayMorning),
        _tx(id: 't2', title: 'Boba', amount: 400, category: 'Food & Dining', date: fridayMorning),
        _tx(id: 't3', title: 'Uber', amount: 300, category: 'Transport', date: fridayMorning),
      ];

      // Rapid/duplicate calls (including concurrent) must NOT create duplicate weekday slots or legacy IDs
      await Future.wait([
        svc.rescheduleAll(
          notifications: {'daily': true, 'weekly': true, 'roasts': true, 'budget': true},
          notificationTime: '22:00',
          transactions: txsToday,
          accountUid: 'user_1',
          nowOverride: fridayMorning,
        ),
        svc.rescheduleAll(
          notifications: {'daily': true, 'weekly': true, 'roasts': true, 'budget': true},
          notificationTime: '22:00',
          transactions: txsToday,
          accountUid: 'user_1',
          nowOverride: fridayMorning,
        ),
      ]);

      final allScheduled = svc.scheduledNotificationsForTesting;
      final roastSchedules = allScheduled.where((n) => n.kind == 'roast').toList();
      final motSchedules = allScheduled.where((n) => n.kind == 'motivation').toList();
      final weeklySchedules = allScheduled.where((n) => n.kind == 'weekly').toList();

      expect(roastSchedules.length, equals(3),
          reason: 'Must schedule Mon, Wed, Fri one-shot AI Roasts');
      expect(motSchedules.length, equals(3),
          reason: 'Must schedule Tue, Thu, Sat one-shot Motivations');
      expect(weeklySchedules.length, equals(1),
          reason: 'Sunday is reserved exclusively for Weekly Spending Summary');
      expect(
        roastSchedules.map((n) => n.id).toSet(),
        equals({NotifId.roastMonday, NotifId.roastWednesday, NotifId.roastFriday}),
      );
      expect(
        allScheduled.any((n) => NotifId.legacyRoastIds.contains(n.id)),
        isFalse,
        reason: 'Legacy roast IDs (3, 4, 14, 21) must be cleaned up',
      );
      for (final r in roastSchedules) {
        expect(r.repeating, isFalse,
            reason: 'Roast notifications must be one-shot so stale spending never repeats forever');
        expect(r.scheduledAt.hour, equals(11));
        expect(r.scheduledAt.minute, equals(0));
      }

      // Friday's 11 AM roast can reference today; future Mon/Wed roasts must NOT falsely claim "today" spend!
      final fridayRoast = roastSchedules.firstWhere((n) => n.id == NotifId.roastFriday);
      expect(fridayRoast.scheduledAt.day, equals(20));
      expect(fridayRoast.body.toLowerCase(), contains('today'));

      final mondayRoast = roastSchedules.firstWhere((n) => n.id == NotifId.roastMonday);
      expect(mondayRoast.scheduledAt.weekday, equals(DateTime.monday));
      if (mondayRoast.body.toLowerCase().contains('today')) {
        expect(mondayRoast.situation, equals(RoastCategory.disciplinedFrugal));
      }

      // 20:00 (8 PM) Friday -> next Friday roast is Nov 27 (future), so it must NOT claim "today" spend!
      final lateEveningNow = DateTime(2026, 11, 20, 20, 0);
      await svc.rescheduleAll(
        notifications: {'daily': true, 'weekly': false, 'roasts': true, 'budget': true},
        notificationTime: '22:00',
        transactions: txsToday,
        accountUid: 'user_1',
        nowOverride: lateEveningNow,
      );

      final nextFriRoast = svc.scheduledNotificationsForTesting
          .firstWhere((n) => n.id == NotifId.roastFriday);
      expect(nextFriRoast.scheduledAt.day, equals(27));
      expect(nextFriRoast.scheduledAt.hour, equals(11));
      if (nextFriRoast.body.toLowerCase().contains('today')) {
        expect(nextFriRoast.situation, equals(RoastCategory.disciplinedFrugal));
      }
    });

    test('8. Respects user schedule preferences, disabled state, fixed 11 AM weekday slot, and local timezone', () async {
      final svc = NotificationService.instance;
      tz.setLocalLocation(tz.getLocation('America/New_York'));
      final now = DateTime(2026, 11, 20, 10, 0);
      final txs = [
        _tx(id: 'n1', title: 'Dinner', amount: 1200, category: 'Food & Dining', date: now),
        _tx(id: 'n2', title: 'Coffee', amount: 250, category: 'Food & Dining', date: now),
        _tx(id: 'n3', title: 'Cab', amount: 300, category: 'Transport', date: now),
      ];

      await svc.rescheduleAll(
        notifications: {'daily': true, 'weekly': true, 'roasts': true, 'budget': true},
        notificationTime: '22:00',
        transactions: txs,
        accountUid: 'user_tz',
        nowOverride: now,
      );

      final scheduled = svc.scheduledNotificationsForTesting;
      final dailyEntry = scheduled.firstWhere((n) => n.kind == 'daily');
      final roastEntries = scheduled.where((n) => n.kind == 'roast').toList();
      final motEntries = scheduled.where((n) => n.kind == 'motivation').toList();
      expect(dailyEntry.scheduledAt.location.name, equals('America/New_York'));
      expect(dailyEntry.scheduledAt.hour, equals(22));
      for (final entry in [...roastEntries, ...motEntries]) {
        expect(entry.scheduledAt.location.name, equals('America/New_York'));
        expect(entry.scheduledAt.hour, equals(11));
        expect(entry.scheduledAt.minute, equals(0));
      }

      // Disabling roasts cancels all roast and motivation schedules while leaving daily active
      await svc.rescheduleAll(
        notifications: {'daily': true, 'weekly': false, 'roasts': false, 'budget': true},
        notificationTime: '22:00',
        transactions: txs,
        accountUid: 'user_tz',
        nowOverride: now,
      );
      expect(svc.scheduledNotificationsForTesting.any((n) => n.kind == 'roast'), isFalse);
      expect(svc.scheduledNotificationsForTesting.any((n) => n.kind == 'motivation'), isFalse);
      expect(svc.scheduledNotificationsForTesting.any((n) => n.kind == 'daily'), isTrue);
    });
  });

  group('Account Isolation, Logout Cancellation & Persistence', () {
    test('9. Account logout & email verification pending clear all notifications and isolate roast/notif prefs', () async {
      final refNow = DateTime(2026, 11, 20, 11, 0);
      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);
      state.setNowProviderForTesting(() => refNow);

      // Login Account A (unverified email first -> no notifications scheduled)
      await state.setUserProfile(
        name: 'Alice',
        email: 'alice@example.com',
        uid: 'uid_alice',
        emailVerificationPending: true,
        onboardingCompleted: true,
      );
      await state.addTransaction(
        _tx(id: 'a1', title: 'Sushi', amount: 1500, category: 'Food & Dining', date: refNow),
      );
      await state.addTransaction(
        _tx(id: 'a2', title: 'Ramen', amount: 900, category: 'Food & Dining', date: refNow),
      );
      await state.addTransaction(
        _tx(id: 'a3', title: 'Taxi', amount: 400, category: 'Transport', date: refNow),
      );
      await Future<void>.delayed(Duration.zero);
      expect(NotificationService.instance.scheduledNotificationsForTesting, isEmpty,
          reason: 'Pending email verification must not schedule notifications');

      // Re-login / verify Alice
      await state.setUserProfile(
        name: 'Alice',
        email: 'alice@example.com',
        uid: 'uid_alice',
        emailVerificationPending: false,
        onboardingCompleted: true,
      );
      state.setNotificationTime('21:15');
      state.setRoastIntensity(RoastIntensity.brutal);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final aliceScheduled = NotificationService.instance.scheduledNotificationsForTesting;
      expect(aliceScheduled, isNotEmpty);
      expect(aliceScheduled.every((n) => n.accountUid == 'uid_alice'), isTrue);
      final aliceRoastId = state.currentRoast.id;
      expect(state.recentRoastIds, contains(aliceRoastId));

      // Logout cancels all scheduled notifications and resets transient roast/notification state
      await state.logout();
      expect(NotificationService.instance.scheduledNotificationsForTesting, isEmpty);
      expect(state.recentRoastIds, isEmpty);
      expect(state.notificationTime, equals('22:00'));
      expect(state.roastIntensity, equals(RoastIntensity.savage));
      expect(state.currentRoast.situation, equals(RoastCategory.newUserEmpty));
    });

    test('10. Switching from Account A to Account B isolates roast state, prefs, and scheduled notifications (including restart)', () async {
      final refNow = DateTime(2026, 11, 20, 11, 0);
      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);
      state.setNowProviderForTesting(() => refNow);

      // Account A with Food transactions, roasts ON, custom 20:45 time, Brutal mode
      await state.setUserProfile(
        name: 'Account A',
        email: 'a@example.com',
        uid: 'user_a',
        onboardingCompleted: true,
      );
      state.setNotificationTime('20:45');
      state.setRoastIntensity(RoastIntensity.brutal);
      await state.addTransaction(_tx(id: 'a1', title: 'Pizza', amount: 2200, category: 'Food & Dining', date: refNow));
      await state.addTransaction(_tx(id: 'a2', title: 'Burger', amount: 1100, category: 'Food & Dining', date: refNow));
      await state.addTransaction(_tx(id: 'a3', title: 'Dessert', amount: 600, category: 'Food & Dining', date: refNow));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(NotificationService.instance.scheduledNotificationsForTesting.any((n) => n.accountUid == 'user_a' && n.kind == 'roast'), isTrue);

      // Switch directly to Account B (no transactions yet, disables roasts)
      await state.setUserProfile(
        name: 'Account B',
        email: 'b@example.com',
        uid: 'user_b',
        onboardingCompleted: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(state.notificationTime, equals('22:00'), reason: 'User A time must not leak to User B');
      expect(state.roastIntensity, equals(RoastIntensity.savage));
      expect(state.recentRoastIds, isEmpty);
      expect(state.currentRoast.situation, equals(RoastCategory.newUserEmpty));
      // User A's roast notification must be gone and NOT replaced by a fake roast for empty User B
      expect(
        NotificationService.instance.scheduledNotificationsForTesting.any((n) => n.accountUid == 'user_a'),
        isFalse,
      );
      expect(
        NotificationService.instance.scheduledNotificationsForTesting.any((n) => n.kind == 'roast'),
        isFalse,
      );

      // Give User B Shopping transactions & disable roast notifications
      state.setNotification('roasts', false);
      state.setNotificationTime('19:30');
      await state.addTransaction(_tx(id: 'b1', title: 'Shoes', amount: 4000, category: 'Shopping', date: refNow));
      await state.addTransaction(_tx(id: 'b2', title: 'Jacket', amount: 3000, category: 'Shopping', date: refNow));
      await state.addTransaction(_tx(id: 'b3', title: 'Watch', amount: 2500, category: 'Shopping', date: refNow));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(
        NotificationService.instance.scheduledNotificationsForTesting.any((n) => n.kind == 'roast'),
        isFalse,
      );

      // Simulate cold restart and log back into Account A -> restores Account A prefs & schedules ONLY Account A data
      final restarted = AppState();
      restarted.setStorageDirOverrideForTesting(tempDir);
      restarted.setNowProviderForTesting(() => refNow);
      await restarted.initFromStorage();
      await restarted.setUserProfile(
        name: 'Account A',
        email: 'a@example.com',
        uid: 'user_a',
        onboardingCompleted: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(restarted.notificationTime, equals('20:45'));
      expect(restarted.roastIntensity, equals(RoastIntensity.brutal));
      expect(restarted.notifications['roasts'], isTrue);
      final scheduledAfterRestart = NotificationService.instance.scheduledNotificationsForTesting;
      expect(scheduledAfterRestart.every((n) => n.accountUid == 'user_a'), isTrue);
      final roastEntry = scheduledAfterRestart.firstWhere((n) => n.kind == 'roast');
      expect(roastEntry.body, isNot(contains('Shopping')));
    });

    test('11. Guest / local account remains functional and isolated from cloud account', () async {
      final refNow = DateTime(2026, 11, 20, 11, 0);
      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);
      state.setNowProviderForTesting(() => refNow);

      await state.setUserProfile(
        name: 'Guest',
        email: '',
        uid: 'local_guest_1',
        onboardingCompleted: true,
      );
      await state.addTransaction(_tx(id: 'g1', title: 'Snacks', amount: 600, category: 'Food & Dining', date: refNow));
      await state.addTransaction(_tx(id: 'g2', title: 'Tea', amount: 500, category: 'Food & Dining', date: refNow));
      await state.addTransaction(_tx(id: 'g3', title: 'Juice', amount: 400, category: 'Food & Dining', date: refNow));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final guestNotifs = NotificationService.instance.scheduledNotificationsForTesting;
      expect(guestNotifs.any((n) => n.kind == 'roast' && n.accountUid == 'local_guest_1'), isTrue);

      await state.logout();
      expect(NotificationService.instance.scheduledNotificationsForTesting, isEmpty);
    });
  });
}
