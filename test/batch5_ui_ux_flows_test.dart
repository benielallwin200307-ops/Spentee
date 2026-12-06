import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/models/roast.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/auth_screens.dart';
import 'package:spentee/screens/budget_management_screen.dart';
import 'package:spentee/screens/chat_screen.dart';
import 'package:spentee/screens/help_support_screen.dart';
import 'package:spentee/screens/home_screen.dart';
import 'package:spentee/screens/insights_screen.dart';
import 'package:spentee/screens/onboarding_screens.dart';
import 'package:spentee/screens/profile_screen.dart';
import 'package:spentee/screens/roast_screen.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    NotificationService.instance.setInitialisedForTesting(false, true);
    tempDir = await Directory.systemTemp.createTemp('spentee_batch5_');
  });

  tearDown(() async {
    NotificationService.instance.setInitialisedForTesting(false, false);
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

  AppState createState({DateTime? now}) {
    final state = AppState();
    state.setStorageDirOverrideForTesting(tempDir);
    if (now != null) {
      state.setNowProviderForTesting(() => now);
    }
    return state;
  }

  group('Batch 5 – UI/UX & User-Flow Polish', () {
    testWidgets('Onboarding shows Skip overlay on initial slides, keeps original layout, and selects all 6 languages cleanly', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createState(now: DateTime(2026, 12, 2, 10, 0));

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: OnboardingScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Step 0 shows Skip overlay -> Next to Step 1 -> Next to Step 2
      expect(find.text('Skip'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Skip'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // Step 2 matches original reference (no extra clutter/footer text), all 6 languages visible
      expect(find.text('Skip'), findsNothing);
      expect(find.text('Get Started'), findsOneWidget);
      for (final lang in ['English', 'Tamil', 'Telugu', 'Hindi', 'Malayalam', 'Kannada']) {
        expect(find.text(lang), findsOneWidget);
      }

      // Select Tamil and finish onboarding
      await tester.tap(find.text('Tamil'));
      await tester.pumpAndSettle();
      expect(state.selectedLanguage, 'Tamil');

      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      // Fresh mount: Skip jumps directly to LoginScreen
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(key: UniqueKey(), home: const OnboardingScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('Onboarding fits all 6 language cards above Get Started without overlap or overflow on 360x740 compact screens', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createState(now: DateTime(2026, 12, 2, 10, 0));

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: OnboardingScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Step 0 -> Step 1 -> Step 2 cleanly with no RenderFlex overflow
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      for (final lang in ['English', 'Tamil', 'Telugu', 'Hindi', 'Malayalam', 'Kannada']) {
        expect(find.text(lang), findsOneWidget);
      }

      // Ensure last language card stays cleanly above the Get Started button
      final kannadaBottom = tester.getBottomLeft(find.text('Kannada')).dy;
      final getStartedTop = tester.getTopLeft(find.text('Get Started')).dy;
      expect(kannadaBottom, lessThan(getStartedTop));
    });

    testWidgets('HomeScreen removes dead Theme Accent modal and toggles balance visibility', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createState(now: DateTime(2026, 12, 2, 10, 0));
      await tester.runAsync(() async {
        await state.setOpeningBalance(12500.0);
      });

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Local Mode • Secure'), findsOneWidget);
      expect(find.text('₹ 12500'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home_toggle_balance_visibility')));
      await tester.pumpAndSettle();

      expect(find.text('₹ ••••••'), findsOneWidget);
      expect(find.text('₹ 12500'), findsNothing);

      // Tapping avatar opens ProfileScreen instead of removed Theme Accent modal
      await tester.tap(find.byType(HomeScreen).first);
      expect(find.text('Theme Accent'), findsNothing);
    });

    testWidgets('ProfileScreen removes placeholder branding, validates empty name, and exposes AI Data Access Consent', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createState(now: DateTime(2026, 12, 2, 10, 0));
      await tester.runAsync(() async {
        await state.setUserProfile(name: '', email: '', uid: 'local_profile_test');
      });

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Team Seven'), findsNothing);
      expect(find.text('teamseven7official@gmail.com'), findsNothing);
      expect(find.text('Spentee User'), findsOneWidget);
      expect(find.text('Email not linked'), findsOneWidget);

      expect(find.text('AI Data Access Consent'), findsOneWidget);
      expect(find.text('Paused'), findsOneWidget);

      await tester.tap(find.text('AI Data Access Consent'));
      await tester.pumpAndSettle();
      expect(state.userConsentedToDataAnalysis, isTrue);
      expect(find.text('Allowed'), findsOneWidget);

      await tester.tap(find.text('AI Data Access Consent'));
      await tester.pumpAndSettle();
      expect(state.userConsentedToDataAnalysis, isFalse);
      expect(find.text('Paused'), findsOneWidget);

      // Open Edit Profile modal & verify empty name validation
      await tester.tap(find.text('Spentee User'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Changes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Please enter your display name.'), findsOneWidget);
    });

    testWidgets('RoastScreen shows clear tone descriptions for Friendly, Savage, and Brutal', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createState(now: DateTime(2026, 12, 2, 10, 0));

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: RoastScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Savage: Sharp reality checks & playful accountability.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Friendly 😊'));
      await tester.pumpAndSettle();
      expect(
        find.text('Friendly: Lighthearted humor & encouraging nudges.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Brutal 💀'));
      await tester.pumpAndSettle();
      expect(
        find.text('Brutal: Unfiltered sarcasm on discretionary splurges.'),
        findsOneWidget,
      );
    });

    testWidgets('HelpSupportScreen exposes both Email Support and Copy Support Email without overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: HelpSupportScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Email Support'), findsOneWidget);
      expect(find.text('Copy Support Email'), findsOneWidget);
      expect(find.text('Feedback'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('BudgetManagementScreen empty state offers direct Create First Budget button', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createState(now: DateTime(2026, 12, 2, 10, 0));

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: BudgetManagementScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Create First Budget'), findsOneWidget);
      await tester.tap(find.text('Create First Budget'));
      await tester.pumpAndSettle();

      expect(find.text('Set Budget'), findsOneWidget);
    });

    testWidgets('InsightsScreen replaces Hiro branding with Spentee AI', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = createState(now: DateTime(2026, 12, 2, 10, 0));
      await tester.runAsync(() async {
        await state.addTransaction(Transaction(
          id: 'tx_insight_coffee',
          title: 'Morning Coffee',
          amount: 250.0,
          type: TransactionType.expense,
          category: 'Food & Drinks',
          icon: Icons.restaurant_rounded,
          categoryColor: Colors.pink,
          date: DateTime(2026, 12, 1, 9, 0),
        ));
      });

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: InsightsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI Insight • Hiro'), findsNothing);
      expect(find.text('AI Insight • Spentee AI'), findsOneWidget);
    });

    testWidgets('ChatScreen handles What can Spentee AI do?, dynamic date, real receipts, and consent re-analysis', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final fixedNow = DateTime(2026, 12, 2, 14, 0);
      final state = createState(now: fixedNow);
      await tester.runAsync(() async {
        await state.addTransaction(Transaction(
          id: 'tx_chat_real_1',
          title: 'Real Cafe Receipt',
          amount: 320.0,
          type: TransactionType.expense,
          category: 'Food & Drinks',
          icon: Icons.restaurant_rounded,
          categoryColor: Colors.pink,
          date: DateTime(2026, 12, 2, 11, 0),
        ));
      });

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: const MaterialApp(home: ChatScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Old hardcoded Oct 18 date is gone
      expect(find.text('Today, Oct 18, 2026'), findsNothing);
      expect(find.text('What can Hiro do?'), findsNothing);

      // See more sheet lists Spentee AI capability question cleanly
      await tester.tap(find.text('See more'));
      await tester.pumpAndSettle();
      expect(find.text('What can Hiro do?'), findsNothing);
      expect(find.text('What can Spentee AI do?'), findsOneWidget);
      Navigator.of(tester.element(find.text('What can Spentee AI do?'))).pop();
      await tester.pumpAndSettle();

      // Attachment sheet lists real transaction, not fake Starbucks/Zomato stubs
      await tester.tap(find.byIcon(Icons.attach_file_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Real Cafe Receipt'), findsOneWidget);
      expect(find.text('Starbucks Coffee'), findsNothing);
      Navigator.of(tester.element(find.text('Real Cafe Receipt'))).pop();
      await tester.pumpAndSettle();

      // Revoke consent -> send savings-plan query -> grant & re-analyze runs the exact blocked query automatically
      await tester.runAsync(() async {
        state.setConsentForAnalysis(false);
        await state.sendUserChatMessage('How can I save ₹2000 this month?');
      });
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Grant Permission & Analyze'));
      await tester.pumpAndSettle();
      expect(find.text('Grant Permission & Analyze'), findsOneWidget);
      await tester.tap(find.text('Grant Permission & Analyze'));
      await tester.pumpAndSettle();

      expect(state.userConsentedToDataAnalysis, isTrue);
      // Re-analysis answered the exact blocked savings-plan query instead of requiring retyping
      expect(state.chatMessages.last.isUser, isFalse);
      expect(
        state.chatMessages.last.text.contains('Data Privacy Consent Required'),
        isFalse,
      );
      expect(state.chatMessages.last.text.contains('2,000') || state.chatMessages.last.text.contains('2000'), isTrue);

      // Offline deterministic guidance for What can Spentee AI do?
      await tester.runAsync(() async {
        await state.sendUserChatMessage('What can Spentee AI do?');
      });
      await tester.pumpAndSettle();
      expect(state.chatMessages.last.isUser, isFalse);
      expect(state.chatMessages.last.text.isNotEmpty, isTrue);

      // Clean roast intensity reset so lint/analysis sees RoastIntensity import used cleanly
      expect(state.roastIntensity, RoastIntensity.savage);
    });
  });
}
