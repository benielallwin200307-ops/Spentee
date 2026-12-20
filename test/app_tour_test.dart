import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/models/budget.dart';
import 'package:spentee/models/transaction.dart';
import 'package:spentee/screens/auth_screens.dart';
import 'package:spentee/screens/email_verification_screen.dart';
import 'package:spentee/screens/help_support_screen.dart';
import 'package:spentee/screens/main_shell.dart';
import 'package:spentee/services/app_tour_strings.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/services/sync_service.dart';
import 'package:spentee/state/app_state.dart';
import 'package:spentee/utils/date_restriction.dart';
import 'package:spentee/widgets/app_tour_overlay.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel adsChannel =
      MethodChannel('plugins.flutter.io/google_mobile_ads');

  late Directory tempDir;

  Future<AppState> createAuthenticatedUser({
    required String uid,
    String name = 'Tour Tester',
    String email = 'tour@spentee.local',
    bool onboardingCompleted = true,
    bool emailVerificationPending = false,
  }) async {
    final state = AppState();
    state.setStorageDirOverrideForTesting(tempDir);
    final now = DateTime(2026, 12, 3, 10, 0);
    state.setNowProviderForTesting(() => now);
    DateRestriction.setNowProviderForTesting(() => now);
    await state.setUserProfile(
      name: name,
      email: email,
      uid: uid,
      emailVerificationPending: emailVerificationPending,
      onboardingCompleted: onboardingCompleted,
    );
    return state;
  }

  Future<void> deleteDirCleanly(Directory dir) async {
    if (!await dir.exists()) return;
    for (int attempt = 0; attempt < 10; attempt++) {
      try {
        await dir.delete(recursive: true);
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
  }

  setUp(() async {
    NotificationService.instance.setInitialisedForTesting(false, true);
    tempDir = await Directory.systemTemp.createTemp('spentee_app_tour_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(adsChannel, (_) async => null);
    SyncService.instance.onBudgetsChanged = null;
    SyncService.instance.onProfileChanged = null;
  });

  tearDown(() async {
    SyncService.instance.stopListening();
    SyncService.instance.onBudgetsChanged = null;
    SyncService.instance.onProfileChanged = null;
    DateRestriction.setNowProviderForTesting(null);
    NotificationService.instance.setInitialisedForTesting(false, false);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(adsChannel, null);
    await deleteDirCleanly(tempDir);
  });

  group('Interactive In-App Guided Tour', () {
    testWidgets(
      'Does not trigger on Login or EmailVerification screens',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late AppState state;
        await tester.runAsync(() async {
          state = await createAuthenticatedUser(
            uid: 'local_unverified_tour_user',
            emailVerificationPending: true,
            onboardingCompleted: true,
          );
        });

        await tester.pumpWidget(
          AppStateScope(
            state: state,
            child: const MaterialApp(home: LoginScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AppTourOverlay), findsNothing);

        await tester.pumpWidget(
          AppStateScope(
            state: state,
            child: MaterialApp(
              key: UniqueKey(),
              home: const EmailVerificationScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(AppTourOverlay), findsNothing);

        await tester.runAsync(() async => pumpEventQueue(times: 30));
      },
    );

    testWidgets(
      'First successful login launches 7-step tour, supports Next/Back/Finish without data side effects, and does not repeat',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late AppState state;
        await tester.runAsync(() async {
          state = await createAuthenticatedUser(
            uid: 'local_first_tour_user',
            onboardingCompleted: true,
          );
          await state.addTransaction(Transaction(
            id: 'tx_seed_inc',
            title: 'Salary',
            amount: 10000,
            type: TransactionType.income,
            category: 'Salary',
            icon: Icons.account_balance_wallet_rounded,
            categoryColor: Colors.green,
            date: DateTime(2026, 12, 1),
          ));
          await state.addBudget(Budget(
            id: 'b_seed_food',
            category: 'Food & Drinks',
            limitAmount: 2500,
            year: 2026,
            month: 12,
          ));
        });

        await tester.pumpWidget(
          AppStateScope(
            state: state,
            child: const MaterialApp(home: MainShell()),
          ),
        );
        await tester.pumpAndSettle();

        // Single overlay, Step 1 of 7 (Home Dashboard)
        expect(find.byType(AppTourOverlay), findsOneWidget);
        expect(find.text('Step 1 of 7'), findsOneWidget);
        expect(find.text('Your Home Dashboard'), findsOneWidget);
        expect(find.byKey(const ValueKey('tour_back_button')), findsNothing);

        // Step 2: Add Transaction
        await tester.tap(find.byKey(const ValueKey('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 2 of 7'), findsOneWidget);
        expect(find.text('Add Transaction'), findsOneWidget);

        // Step 3: Budgets (scrolls Profile -> Manage Budget into view)
        await tester.tap(find.byKey(const ValueKey('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 3 of 7'), findsOneWidget);
        expect(find.text('Monthly Budgets'), findsOneWidget);

        // Verify Back works from Step 3 -> Step 2 and returns to Step 3 cleanly
        await tester.tap(find.byKey(const ValueKey('tour_back_button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 2 of 7'), findsOneWidget);
        expect(find.text('Add Transaction'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 3 of 7'), findsOneWidget);

        // Step 4: Analytics
        await tester.tap(find.byKey(const ValueKey('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 4 of 7'), findsOneWidget);
        expect(find.text('Analytics & Insights'), findsOneWidget);

        // Step 5: Spentee AI
        await tester.tap(find.byKey(const ValueKey('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 5 of 7'), findsOneWidget);
        expect(find.text('Spentee AI Assistant'), findsOneWidget);

        // Step 6: Categories
        await tester.tap(find.byKey(const ValueKey('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 6 of 7'), findsOneWidget);
        expect(find.text('Custom Categories'), findsOneWidget);

        // Step 7: Opening Balance (scrolls Profile -> Opening Balance into view, Finish instead of Next)
        await tester.tap(find.byKey(const ValueKey('tour_next_button')));
        await tester.pumpAndSettle();
        final step7Card = find.byKey(const ValueKey('app_tour_tooltip_card'));
        expect(find.text('Step 7 of 7'), findsOneWidget);
        expect(
          find.descendant(of: step7Card, matching: find.text('Opening Balance')),
          findsOneWidget,
        );
        expect(
          find.text(
            'Add the balance you have today so Spentee can track how much money you have as you record income and expenses.',
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: step7Card,
            matching: find.byKey(const ValueKey('tour_back_button')),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('tour_next_button')), findsNothing);
        expect(find.byKey(const ValueKey('tour_finish_button')), findsOneWidget);

        // Spotlight targets the specific Opening Balance row on Profile (not whole screen)
        final step7Overlay =
            tester.widget<AppTourOverlay>(find.byType(AppTourOverlay));
        expect(step7Overlay.targetRect, isNotNull);
        expect(step7Overlay.targetRect!.height, lessThan(120.0));

        // Verify Back works from Step 7 -> Step 6 and Next returns to Step 7
        await tester.tap(find.byKey(const ValueKey('tour_back_button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 6 of 7'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 7 of 7'), findsOneWidget);

        // Finish restores Home tab, marks tour completed, leaves data & AI chat untouched
        await tester.tap(find.byKey(const ValueKey('tour_finish_button')));
        await tester.pumpAndSettle();

        expect(find.byType(AppTourOverlay), findsNothing);
        expect(state.hasCompletedAppTour, isTrue);
        expect(state.transactions.length, 1);
        expect(state.budgets.length, 1);
        expect(state.availableBalance, 10000.0);
        expect(state.chatMessages, isEmpty);
        expect(tester.takeException(), isNull);

        // Remounting MainShell for the same user must NOT auto-show the tour again
        await tester.pumpWidget(
          AppStateScope(
            state: state,
            child: MaterialApp(key: UniqueKey(), home: const MainShell()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AppTourOverlay), findsNothing);

        await tester.runAsync(() async => pumpEventQueue(times: 40));
      },
    );

    testWidgets(
      'Skip Tour dismisses immediately, persists completion, allows normal usage, and Replay from Profile/Help preserves settings',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late AppState state;
        await tester.runAsync(() async {
          state = await createAuthenticatedUser(
            uid: 'local_skip_replay_user',
            onboardingCompleted: true,
          );
          state.setLanguage('Tamil');
          await state.addTransaction(Transaction(
            id: 'tx_replay_check',
            title: 'Lunch',
            amount: 250,
            type: TransactionType.expense,
            category: 'Food & Drinks',
            icon: Icons.restaurant_rounded,
            categoryColor: Colors.orange,
            date: DateTime(2026, 12, 2),
          ));
        });

        await tester.pumpWidget(
          AppStateScope(
            state: state,
            child: const MaterialApp(home: MainShell()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppTourOverlay), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
        await tester.pumpAndSettle();

        expect(find.byType(AppTourOverlay), findsNothing);
        expect(state.hasCompletedAppTour, isTrue);

        // Open Profile from the top-right avatar after skipping
        await tester.tap(find.byKey(const ValueKey('top_right_profile_button')));
        await tester.pumpAndSettle();

        // Scroll to and tap Replay App Tour inside Profile -> Support
        final replayTile =
            find.byKey(const ValueKey('profile_replay_tour_tile'));
        await tester.ensureVisible(replayTile);
        await tester.pumpAndSettle();
        await tester.tap(replayTile);
        await tester.pumpAndSettle();

        expect(find.byType(AppTourOverlay), findsOneWidget);
        // Selected roast language stays Tamil, while App Tour remains English-only
        expect(find.text('Step 1 of 7'), findsOneWidget);
        expect(find.text('Your Home Dashboard'), findsOneWidget);
        expect(find.text('Skip Tour'), findsOneWidget);
        expect(find.text('Next'), findsOneWidget);
        expect(state.selectedLanguage, 'Tamil');
        expect(state.transactions.length, 1);
        expect(state.hasCompletedOnboarding, isTrue);

        // Skip replay -> dismisses tour cleanly without altering settings
        await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
        await tester.pumpAndSettle();
        expect(find.byType(AppTourOverlay), findsNothing);
        expect(state.selectedLanguage, 'Tamil');

        // Re-open Profile from top-right avatar to verify Replay tile and Help & Support flow
        await tester.tap(
          find.byKey(const ValueKey('top_right_profile_button')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('profile_replay_tour_tile')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('profile_replay_tour_tile')),
            findsOneWidget);
        expect(find.text('Replay App Tour'), findsOneWidget);

        // Replay from Help & Support screen also shows English button and triggers tour on return
        await tester.tap(find.text('Help & Support'));
        await tester.pumpAndSettle();
        expect(find.byType(HelpSupportScreen), findsOneWidget);

        final helpReplayBtn =
            find.byKey(const ValueKey('help_replay_tour_button'));
        await tester.ensureVisible(helpReplayBtn);
        await tester.pumpAndSettle();
        expect(find.text('Replay App Tour'), findsOneWidget);
        await tester.tap(helpReplayBtn);
        await tester.pumpAndSettle();

        expect(find.byType(HelpSupportScreen), findsNothing);
        expect(find.byType(AppTourOverlay), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.runAsync(() async => pumpEventQueue(times: 40));
      },
    );

    testWidgets(
      'Backgrounding mid-tour saves resume step, resumes seamlessly on relaunch, and isolates tour state across accounts',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Account A starts tour and reaches Step 3 (Budgets) before app pauses/closes
        late AppState stateA;
        await tester.runAsync(() async {
          stateA = await createAuthenticatedUser(
            uid: 'user_tour_account_a',
            name: 'Account A',
            email: 'a@spentee.local',
            onboardingCompleted: true,
          );
        });

        await tester.pumpWidget(
          AppStateScope(
            key: UniqueKey(),
            state: stateA,
            child: MaterialApp(key: UniqueKey(), home: const MainShell()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('tour_next_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 3 of 7'), findsOneWidget);

        // Simulate standard OS lifecycle pause (resumed -> inactive -> hidden -> paused)
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(stateA.appTourResumeStep, 2);
        await tester.runAsync(() async {
          await pumpEventQueue(times: 20);
          await stateA.saveAppTourToStorage();
          await stateA.saveToStorage();
          await pumpEventQueue(times: 20);
        });
        // Restore foreground lifecycle cleanly (paused -> hidden -> inactive -> resumed)
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();

        // Simulate cold restart for Account A -> resumes cleanly at Step 3 of 7
        late AppState restartedA;
        await tester.runAsync(() async {
          restartedA = AppState();
          restartedA.setStorageDirOverrideForTesting(tempDir);
          await restartedA.initFromStorage();
        });

        expect(restartedA.userUid, 'user_tour_account_a');
        expect(restartedA.hasCompletedAppTour, isFalse);
        expect(restartedA.appTourResumeStep, 2);

        await tester.pumpWidget(
          AppStateScope(
            key: UniqueKey(),
            state: restartedA,
            child: MaterialApp(key: UniqueKey(), home: const MainShell()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppTourOverlay), findsOneWidget);
        expect(find.text('Step 3 of 7'), findsOneWidget);

        // Complete Account A's tour
        await tester.tap(find.byKey(const ValueKey('tour_skip_button')));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await restartedA.completeAppTour();
          await pumpEventQueue(times: 40);
        });
        expect(restartedA.hasCompletedAppTour, isTrue);

        // Verify Account A stays completed after another restart
        late AppState restartedAAgain;
        await tester.runAsync(() async {
          restartedAAgain = AppState();
          restartedAAgain.setStorageDirOverrideForTesting(tempDir);
          await restartedAAgain.initFromStorage();
        });
        expect(restartedAAgain.hasCompletedAppTour, isTrue);
        expect(restartedAAgain.shouldShowInitialAppTour, isFalse);

        // Logout Account A -> Account B logs in -> Account B must see first-time tour!
        await tester.runAsync(() async {
          await restartedAAgain.logout();
          await restartedAAgain.setUserProfile(
            name: 'Account B',
            email: 'b@spentee.local',
            uid: 'user_tour_account_b',
            onboardingCompleted: true,
          );
        });
        expect(restartedAAgain.hasCompletedAppTour, isFalse);
        expect(restartedAAgain.shouldShowInitialAppTour, isTrue);

        await tester.pumpWidget(
          AppStateScope(
            key: UniqueKey(),
            state: restartedAAgain,
            child: MaterialApp(key: UniqueKey(), home: const MainShell()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AppTourOverlay), findsOneWidget);
        expect(find.text('Step 1 of 7'), findsOneWidget);

        await tester.runAsync(() async => pumpEventQueue(times: 40));
      },
    );

    testWidgets(
      'Renders responsively with zero overflow on compact 320x568 viewport across steps',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late AppState state;
        await tester.runAsync(() async {
          state = await createAuthenticatedUser(
            uid: 'local_compact_tour_user',
            onboardingCompleted: true,
          );
        });

        await tester.pumpWidget(
          AppStateScope(
            state: state,
            child: const MaterialApp(home: MainShell()),
          ),
        );
        await tester.pumpAndSettle();

        for (int step = 0; step < 6; step++) {
          expect(find.byType(AppTourOverlay), findsOneWidget);
          final cardBox = tester.getRect(
            find.byKey(const ValueKey('app_tour_tooltip_card')),
          );
          expect(cardBox.left, greaterThanOrEqualTo(0));
          expect(cardBox.right, lessThanOrEqualTo(320));
          expect(cardBox.top, greaterThanOrEqualTo(0));
          expect(cardBox.bottom, lessThanOrEqualTo(568));
          expect(tester.takeException(), isNull);

          await tester.tap(find.byKey(const ValueKey('tour_next_button')));
          await tester.pumpAndSettle();
        }

        expect(find.text('Step 7 of 7'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.runAsync(() async => pumpEventQueue(times: 40));
      },
    );

    testWidgets(
      'App Tour & Replay entries stay strictly English across all non-English languages without changing user language',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const expectedTitles = [
          'Your Home Dashboard',
          'Add Transaction',
          'Monthly Budgets',
          'Analytics & Insights',
          'Spentee AI Assistant',
          'Custom Categories',
          'Opening Balance',
        ];

        for (final lang in [
          'Tamil',
          'Hindi',
          'Telugu',
          'Kannada',
          'Malayalam',
        ]) {
          late AppState state;
          await tester.runAsync(() async {
            state = await createAuthenticatedUser(
              uid: 'local_lang_${lang.toLowerCase()}',
              onboardingCompleted: true,
            );
            state.setLanguage(lang);
          });

          await tester.pumpWidget(
            AppStateScope(
              key: UniqueKey(),
              state: state,
              child: MaterialApp(key: UniqueKey(), home: const MainShell()),
            ),
          );
          await tester.pumpAndSettle();

          final cardFinder = find.byKey(const ValueKey('app_tour_tooltip_card'));
          for (int i = 0; i < expectedTitles.length; i++) {
            expect(find.byType(AppTourOverlay), findsOneWidget);
            expect(
              find.descendant(
                of: cardFinder,
                matching: find.text('Step ${i + 1} of 7'),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: cardFinder,
                matching: find.text(expectedTitles[i]),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: cardFinder,
                matching: find.text('Skip Tour'),
              ),
              findsOneWidget,
            );
            if (i > 0) {
              expect(
                find.descendant(of: cardFinder, matching: find.text('Back')),
                findsOneWidget,
              );
            }
            if (i < expectedTitles.length - 1) {
              expect(
                find.descendant(of: cardFinder, matching: find.text('Next')),
                findsOneWidget,
              );
              await tester.tap(find.byKey(const ValueKey('tour_next_button')));
            } else {
              expect(
                find.descendant(of: cardFinder, matching: find.text('Finish')),
                findsOneWidget,
              );
              await tester.tap(find.byKey(const ValueKey('tour_finish_button')));
            }
            await tester.pumpAndSettle();
          }

          // Language preference must remain unchanged and Profile Replay stays English
          expect(state.selectedLanguage, lang);
          await tester.tap(
            find.byKey(const ValueKey('top_right_profile_button')),
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const ValueKey('profile_replay_tour_tile')),
          );
          await tester.pumpAndSettle();
          expect(find.text('Replay App Tour'), findsOneWidget);
          expect(
            find.text('Take a quick guided walkthrough of Spentee'),
            findsOneWidget,
          );
        }

        await tester.runAsync(() async => pumpEventQueue(times: 40));
      },
    );

    testWidgets(
      'Step 7 AppTourOverlay handles unavailable target rect gracefully without crashing',
      (tester) async {
        bool finished = false;
        bool wentBack = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  AppTourOverlay(
                    stepIndex: 6,
                    totalSteps: AppTourStrings.steps.length,
                    targetRect: null,
                    stepSpec: AppTourStrings.steps[6],
                    onNext: () {},
                    onBack: () => wentBack = true,
                    onSkip: () {},
                    onFinish: () => finished = true,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Step 7 of 7'), findsOneWidget);
        expect(find.text('Opening Balance'), findsOneWidget);
        expect(
          find.text(
            'Add the balance you have today so Spentee can track how much money you have as you record income and expenses.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('tour_back_button')));
        await tester.pump();
        expect(wentBack, isTrue);

        await tester.tap(find.byKey(const ValueKey('tour_finish_button')));
        await tester.pump();
        expect(finished, isTrue);
      },
    );
  });
}
