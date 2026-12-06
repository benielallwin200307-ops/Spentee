import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:spentee/models/roast.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/roast_screen.dart';
import 'package:spentee/services/ai_chat_service.dart';
import 'package:spentee/services/financial_intelligence_engine.dart';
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
    tempDir = await Directory.systemTemp.createTemp('spentee_roast_audit_');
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

  group('AI & Roast Audit Verification Tests', () {
    test('setLanguage reschedules notifications in new language and isolates language per user UID', () async {
      final refNow = DateTime(2026, 12, 7, 9, 0); // Monday
      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);
      state.setNowProviderForTesting(() => refNow);

      // Account A picks Tamil
      await state.setUserProfile(
        name: 'User A',
        email: 'a@example.com',
        uid: 'uid_lang_a',
        onboardingCompleted: true,
      );
      await state.addTransaction(_tx(id: '1', title: 'Dosa', amount: 800, category: 'Food & Dining', date: refNow));
      await state.addTransaction(_tx(id: '2', title: 'Biryani', amount: 1200, category: 'Food & Dining', date: refNow));
      await state.addTransaction(_tx(id: '3', title: 'Cab', amount: 300, category: 'Transport', date: refNow));

      state.setLanguage('Tamil');
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final tamilRoast = NotificationService.instance.scheduledNotificationsForTesting
          .firstWhere((n) => n.id == NotifId.roastMonday);
      expect(tamilRoast.body, isNot(equals(
        DynamicRoastEngine.generateRoast(
          transactions: state.transactions,
          language: 'English',
          intensity: state.roastIntensity,
          referenceDate: refNow,
        ).text,
      )));

      // Switch to brand-new Account B -> must NOT inherit Account A's Tamil language
      await state.setUserProfile(
        name: 'User B',
        email: 'b@example.com',
        uid: 'uid_lang_b',
        onboardingCompleted: true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(state.selectedLanguage, equals('English'));

      // Logout resets to English, and pre-login onboarding choice is preserved on first signup
      await state.logout();
      expect(state.selectedLanguage, equals('English'));
      state.setLanguage('Hindi');
      await state.setUserProfile(
        name: 'User C',
        email: 'c@example.com',
        uid: 'uid_lang_c',
        onboardingCompleted: true,
      );
      expect(state.selectedLanguage, equals('Hindi'));

      // Switching back to Account A restores Tamil
      await state.setUserProfile(
        name: 'User A',
        email: 'a@example.com',
        uid: 'uid_lang_a',
        onboardingCompleted: true,
      );
      expect(state.selectedLanguage, equals('Tamil'));
    });

    test('Spentee AI Chat respects roastIntensity, language, avoids consecutive repeats, and records recentRoastIds', () async {
      final refNow = DateTime(2026, 12, 7, 12, 0);
      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);
      state.setNowProviderForTesting(() => refNow);
      await state.setUserProfile(
        name: 'Chat User',
        email: 'chat@example.com',
        uid: 'uid_chat_roast',
        onboardingCompleted: true,
      );
      await state.addTransaction(_tx(id: 'c1', title: 'Pizza', amount: 1800, category: 'Food & Dining', date: refNow));
      await state.addTransaction(_tx(id: 'c2', title: 'Pasta', amount: 1100, category: 'Food & Dining', date: refNow));
      await state.addTransaction(_tx(id: 'c3', title: 'Jacket', amount: 2600, category: 'Shopping', date: refNow));

      state.setRoastIntensity(RoastIntensity.brutal);
      await state.sendUserChatMessage('Roast my spending');
      final firstReply = state.chatMessages.last.text;

      // Also verify Friendly tone differs from Brutal tone for the exact same query
      final friendlyResp = await AiChatService.instance.generateResponse(
        query: 'Roast my spending',
        transactions: state.transactions,
        budgets: state.budgets,
        roastIntensity: RoastIntensity.friendly,
        language: 'English',
        referenceDate: refNow,
        userConsentedToDataAnalysis: true,
        userMascot: 'male',
      );
      expect(friendlyResp.text, isNot(equals(firstReply)));

      // Follow-up roast must not repeat the previous roast in conversation
      await state.sendUserChatMessage('Another roast please 🔥');
      final secondReply = state.chatMessages.last.text;
      expect(secondReply, isNot(equals(firstReply)));
      expect(state.recentRoastIds, isNotEmpty);
    });

    test('AppState.nextRoast advances immediately to a different roast when multiple candidates exist', () async {
      final refNow = DateTime(2026, 12, 7, 12, 0);
      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);
      state.setNowProviderForTesting(() => refNow);
      await state.setUserProfile(
        name: 'Cycle User',
        email: 'cycle@example.com',
        uid: 'uid_cycle',
        onboardingCompleted: true,
      );
      await state.addTransaction(_tx(id: 'n1', title: 'Burger', amount: 1500, category: 'Food & Dining', date: refNow));
      await state.addTransaction(_tx(id: 'n2', title: 'Fries', amount: 800, category: 'Food & Dining', date: refNow));
      await state.addTransaction(_tx(id: 'n3', title: 'Tee', amount: 1200, category: 'Shopping', date: refNow));

      final initialText = state.currentRoast.text;
      state.nextRoast();
      expect(state.currentRoast.text, isNot(equals(initialText)));
    });

    test('Non-English roasts localize periods and guard against false localized today claims', () {
      final refDate = DateTime(2026, 12, 10, 14, 0);
      final earlierInMonth = DateTime(2026, 12, 4, 18, 0);
      final txs = [
        _tx(id: 'p1', title: 'Small1', amount: 100, category: 'Food & Dining', date: earlierInMonth),
        _tx(id: 'p2', title: 'Small2', amount: 120, category: 'Food & Dining', date: earlierInMonth),
        _tx(id: 'p3', title: 'Small3', amount: 90, category: 'Food & Dining', date: earlierInMonth),
        _tx(id: 'p4', title: 'Shoes', amount: 3000, category: 'Shopping', date: earlierInMonth),
      ];

      for (final lang in ['Tamil', 'Hindi', 'Telugu', 'Malayalam', 'Kannada']) {
        final candidates = DynamicRoastEngine.getMatchingRoasts(
          transactions: txs,
          language: lang,
          intensity: RoastIntensity.savage,
          referenceDate: refDate,
        );
        expect(candidates, isNotEmpty);
        // No leaked English 'this month' / 'this week' in localized roasts
        for (final item in candidates) {
          expect(item.text.toLowerCase(), isNot(contains('this month')));
          expect(item.text.toLowerCase(), isNot(contains('this week')));
        }
      }
    });

    test('Essential-only deficit exceeding income never triggers deficit shaming roasts and masks sensitive AI summary categories', () {
      final now = DateTime(2026, 12, 10, 12, 0);
      final essentialDeficitTxs = [
        _tx(id: 'inc', title: 'Salary', amount: 20000, category: 'Salary', date: now, type: TransactionType.income),
        _tx(id: 'med', title: 'Clinic & Labs', amount: 15000, category: 'Health & Care', date: now),
        _tx(id: 'rent', title: 'House Rent', amount: 14000, category: 'Rent', date: now),
        _tx(id: 'fam', title: 'Parents', amount: 5000, category: 'Family Support', date: now),
      ];

      for (final intensity in RoastIntensity.values) {
        final matches = DynamicRoastEngine.getMatchingRoasts(
          transactions: essentialDeficitTxs,
          intensity: intensity,
          referenceDate: now,
        );
        expect(
          matches.any((r) =>
              r.situation == RoastCategory.deficitSpending ||
              r.situation == RoastCategory.incomeVsExpenses),
          isFalse,
          reason: 'Essential-only deficit must not trigger deficitSpending/incomeVsExpenses roasts',
        );
      }

      // buildMinimalSummary masks sensitive category names as 'Essentials'
      final summary = FinancialIntelligenceEngine.buildMinimalSummary(
        transactions: essentialDeficitTxs,
        budgets: const [],
        userConsented: true,
      );
      expect(summary['highest_category'], equals('Essentials'));
      final shares = summary['top_expense_categories_share'] as Map<String, String>;
      expect(shares.containsKey('Essentials'), isTrue);
      expect(shares.containsKey('Health & Care'), isFalse);
      expect(shares.containsKey('Rent'), isFalse);
    });

    testWidgets('RoastScreen reports weekday-only spending truthfully instead of claiming balanced spending', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime(2026, 12, 10, 12, 0); // Thursday
      final state = AppState();
      state.setStorageDirOverrideForTesting(tempDir);
      state.setNowProviderForTesting(() => now);
      await tester.runAsync(() async {
        await state.addTransaction(_tx(id: 'w1', title: 'Mon Lunch', amount: 400, category: 'Food', date: DateTime(2026, 12, 7)));
        await state.addTransaction(_tx(id: 'w2', title: 'Tue Cab', amount: 300, category: 'Transport', date: DateTime(2026, 12, 8)));
        await state.addTransaction(_tx(id: 'w3', title: 'Wed Tea', amount: 150, category: 'Food', date: DateTime(2026, 12, 9)));
      });

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: RoastScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Your recorded spending this month has been on weekdays (Mon - Thu).'),
        findsOneWidget,
      );
      expect(
        find.text('Your daily spending is balanced between weekdays and weekends.'),
        findsNothing,
      );
    });
  });
}
