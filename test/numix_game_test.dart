import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' hide AppState;
import 'package:spentee/games/connect/connect_models.dart';
import 'package:spentee/games/numix/numix_generator.dart';
import 'package:spentee/screens/games_screen.dart';
import 'package:spentee/screens/numix/numix_intro_screen.dart';
import 'package:spentee/screens/numix/numix_leaderboard_screen.dart';
import 'package:spentee/screens/numix/numix_play_screen.dart';
import 'package:spentee/screens/numix/numix_result_screen.dart';
import 'package:spentee/screens/numix/numix_tutorial_screen.dart';
import 'package:spentee/services/ad_consent_service.dart';
import 'package:spentee/services/connect_service.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/services/numix_service.dart';
import 'package:spentee/services/sync_service.dart';
import 'package:spentee/state/app_state.dart';

class _NoOpAdConsentBackend implements AdConsentBackend {
  @override
  Future<bool> canRequestAds() async => false;

  @override
  Future<PrivacyOptionsRequirementStatus>
      getPrivacyOptionsRequirementStatus() async =>
          PrivacyOptionsRequirementStatus.notRequired;

  @override
  Future<void> initializeMobileAds() async {}

  @override
  Future<FormError?> loadAndShowConsentFormIfRequired() async => null;

  @override
  Future<FormError?> requestConsentInfoUpdate(
    ConsentRequestParameters params,
  ) async =>
      null;

  @override
  Future<void> resetConsent() async {}

  @override
  Future<FormError?> showPrivacyOptionsForm() async => null;
}

class _FakeNumixBackend {
  final int baseNowMs;
  late GeneratedNumixBundle bundle;
  final Map<String, Map<String, dynamic>> attempts = {};
  final Map<String, bool> tutorialDone = {};
  int startCalls = 0;

  _FakeNumixBackend({required this.baseNowMs}) {
    bundle = NumixPuzzleGenerator.generateForDateKey(dateKey: '2026-12-21');
  }

  Future<Map<String, dynamic>> handle(
    String uid,
    String action,
    Map<String, dynamic> body,
  ) async {
    final dateKey = bundle.challenge.dateKey;
    final key = '${uid}_$dateKey';
    final att = attempts.putIfAbsent(
      key,
      () => {
        'dateKey': dateKey,
        'status': 'not_started',
        'startedAtMs': 0,
        'completionTimeMs': 0,
        'currentIndex': 0,
        'correctCount': 0,
        'incorrectCount': 0,
        'livesRemaining': 3,
        'livesUsed': 0,
        'maxLives': 3,
        'questionsAttempted': 0,
        'answersGiven': <Map<String, dynamic>>[],
      },
    );

    switch (action) {
      case 'getDailyState':
        final total = bundle.challenge.questionCount;
        final correct = att['correctCount'] as int;
        final incorrect = att['incorrectCount'] as int;
        final livesUsed = att['livesUsed'] as int;
        final completed = att['status'] == 'completed' || att['status'] == 'failed';
        return {
          'challenge': bundle.challenge.toJson(),
          'profile': {
            'uid': uid,
            'spenteeId': '3456789',
            'displayName': body['displayName'] ?? 'Alex',
            'avatarInitial': 'A',
            'tutorialCompleted': tutorialDone[uid] == true,
            'bestTimeMs': att['status'] == 'completed' ? att['completionTimeMs'] : null,
            'completedCount': att['status'] == 'completed' ? 1 : 0,
            'currentStreak': att['status'] == 'completed' ? 1 : 0,
          },
          'attempt': att,
          'result': completed
              ? {
                  'dateKey': dateKey,
                  'difficulty': bundle.challenge.difficulty.name,
                  'status': att['status'],
                  'totalQuestions': total,
                  'questionsAttempted': att['questionsAttempted'],
                  'correctCount': correct,
                  'incorrectCount': incorrect,
                  'livesUsed': livesUsed,
                  'maxLives': 3,
                  'accuracyPercent': ((correct / total) * 100).round(),
                  'completionTimeMs': att['completionTimeMs'],
                  'globalRank': 1,
                  'totalPlayers': 1,
                  'friendsRank': 1,
                  'friendsTotal': 1,
                  'personalBestMs': att['completionTimeMs'],
                }
              : null,
          'serverNowMs': baseNowMs + 5000,
          'nextPublishAtMs': baseNowMs + 3600000,
        };

      case 'setTutorialCompleted':
        tutorialDone[uid] = true;
        return {'tutorialCompleted': true};

      case 'startAttempt':
        startCalls++;
        if (att['status'] == 'completed') {
          throw const ConnectApiException(
            code: 'already_completed',
            message: 'Already completed Numix today.',
            statusCode: 409,
          );
        }
        if (att['status'] == 'not_started') {
          att['status'] = 'in_progress';
          att['startedAtMs'] = baseNowMs;
        }
        return {
          'challenge': bundle.challenge.toJson(),
          'attempt': att,
          'serverNowMs': baseNowMs + 5000,
        };

      case 'submitAnswer':
        if (att['status'] == 'completed' || att['status'] == 'failed') {
          throw const ConnectApiException(
            code: 'already_completed',
            message: 'One attempt only.',
            statusCode: 409,
          );
        }
        final qs = bundle.challenge.questions;
        final given = att['answersGiven'] as List<Map<String, dynamic>>;
        final idx = att['currentIndex'] as int;
        final q = qs[idx];
        final correct = bundle.answers[q.id]!;
        final chosen = (body['chosenOption'] as num).toInt();
        final isCorrect = chosen == correct;
        final fb = {
          'questionId': q.id,
          'chosenOption': chosen,
          'correctAnswer': correct,
          'isCorrect': isCorrect,
        };
        given.add(fb);
        att['currentIndex'] = idx + 1;
        final correctCount = given.where((a) => a['isCorrect'] == true).length;
        final wrongCount = given.length - correctCount;
        final livesUsed = wrongCount.clamp(0, 3);
        final livesRemaining = (3 - livesUsed).clamp(0, 3);
        att['correctCount'] = correctCount;
        att['incorrectCount'] = wrongCount;
        att['livesUsed'] = livesUsed;
        att['livesRemaining'] = livesRemaining;
        att['questionsAttempted'] = given.length;
        final hasFailed = livesRemaining <= 0;
        final done = hasFailed || given.length >= qs.length;
        if (!done) {
          return {
            'completed': false,
            'answerFeedback': fb,
            'attempt': att,
            'serverNowMs': baseNowMs + 10000,
          };
        }
        final finalStatus = hasFailed ? 'failed' : 'completed';
        att['status'] = finalStatus;
        att['completionTimeMs'] = 32000;
        final total = qs.length;
        return {
          'completed': true,
          'answerFeedback': fb,
          'result': {
            'dateKey': dateKey,
            'difficulty': bundle.challenge.difficulty.name,
            'status': finalStatus,
            'totalQuestions': total,
            'questionsAttempted': given.length,
            'correctCount': correctCount,
            'incorrectCount': wrongCount,
            'livesUsed': livesUsed,
            'maxLives': 3,
            'accuracyPercent': ((correctCount / total) * 100).round(),
            'completionTimeMs': 32000,
            'globalRank': 1,
            'totalPlayers': 1,
            'friendsRank': 1,
            'friendsTotal': 1,
            'personalBestMs': hasFailed ? null : 32000,
          },
          'serverNowMs': baseNowMs + 32000,
        };

      case 'getLeaderboards':
        final completed =
            att['status'] == 'completed' || att['status'] == 'failed';
        final entries = completed
            ? [
                {
                  'uid': uid,
                  'displayName': 'Alex',
                  'avatarInitial': 'A',
                  'spenteeId': '3456789',
                  'globalRank': 1,
                  'completionTimeMs': 32000,
                  'correctCount': att['correctCount'] ?? 0,
                  'totalQuestions': bundle.challenge.questionCount,
                  'isCurrentUser': true,
                },
              ]
            : const [];
        return {
          'dateKey': dateKey,
          'globalEntries': entries,
          'friendEntries': entries,
          'currentUserGlobalEntry': entries.isEmpty ? null : entries.first,
          'friendsRank': completed ? 1 : null,
          'totalPlayers': entries.length,
          'personalHistory': const [],
        };
    }
    return {};
  }
}

void main() {
  const MethodChannel adsChannel =
      MethodChannel('plugins.flutter.io/google_mobile_ads');

  late Directory tempDir;

  Future<void> pumpShort(WidgetTester tester, {int steps = 8}) async {
    for (int i = 0; i < steps; i++) {
      await tester.pump(const Duration(milliseconds: 65));
    }
  }

  setUp(() {
    NotificationService.instance.setInitialisedForTesting(false, true);
    AdConsentService.instance.setBackendForTesting(_NoOpAdConsentBackend());
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(adsChannel, (_) async => null);
    tempDir = Directory.systemTemp.createTempSync('spentee_numix_test_');
    ConnectService.instance.clearMemoryCacheForTesting();
    ConnectService.instance.testStorageDirOverride = tempDir;
    NumixService.instance.resetForTesting();
    NumixService.instance.testStorageDirOverride = tempDir;
  });

  tearDown(() async {
    SyncService.instance.stopListening();
    NotificationService.instance.setInitialisedForTesting(false, false);
    await AdConsentService.instance.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(adsChannel, null);
    ConnectService.instance.clearMemoryCacheForTesting();
    ConnectService.instance.testStorageDirOverride = null;
    ConnectService.instance.testTransport = null;
    ConnectService.instance.testIdTokenProvider = null;
    NumixService.instance.resetForTesting();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Numix Generator & Validation', () {
    test('Generates & validates sequences across all 4 difficulties', () {
      for (final d in ConnectDifficulty.values) {
        final bundle = NumixPuzzleGenerator.generateForDateKey(
          dateKey: '2026-12-21',
          difficultyOverride: d,
        );
        expect(bundle.challenge.difficulty, d);
        expect(bundle.challenge.questions.length, 6);
        expect(
          NumixPuzzleGenerator.validateChallenge(
            bundle.challenge,
            bundle.answers,
          ),
          isTrue,
        );
      }
    });

    test('Dev preview cannot be enabled in release mode', () async {
      expect(NumixService.canEnableLocalPreview(isRelease: true), isFalse);
      final enabled = await NumixService.instance.enableLocalPreviewMode(
        uid: 'u1',
        isRelease: true,
      );
      expect(enabled, isFalse);
      expect(NumixService.instance.isLocalPreviewActive, isFalse);
    });
  });

  group('Numix Gameplay, Tutorial, Resume & Results UI', () {
    testWidgets(
      'Tutorial persists per UID, answers show feedback, attempt resumes, and results + leaderboard isolate per game',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final numixBackend = _FakeNumixBackend(baseNowMs: nowMs);

        NumixService.instance.testIdTokenProvider =
            ({bool forceRefresh = false}) async => 'tok';
        NumixService.instance.testTransport =
            (action, body, tok) => numixBackend.handle('uid_n', action, body);

        ConnectService.instance.testIdTokenProvider =
            ({bool forceRefresh = false}) async => 'tok';
        ConnectService.instance.testTransport = (action, body, tok) async => {
              'puzzle': {
                'dateKey': '2026-12-21',
                'size': 4,
                'difficulty': 'easy',
                'obstacles': const [],
                'pairs': const [],
              },
              'profile': {
                'uid': 'uid_n',
                'spenteeId': '3456789',
                'displayName': 'Alex',
                'avatarInitial': 'A',
                'tutorialCompleted': false,
              },
              'attempt': {'dateKey': '2026-12-21', 'status': 'not_started'},
              'serverNowMs': nowMs,
              'nextPublishAtMs': nowMs + 3600000,
              'pendingFriendRequestsCount': 0,
            };

        final appState = AppState();
        appState.setStorageDirOverrideForTesting(tempDir);
        await tester.runAsync(() async {
          await appState.setUserProfile(
            name: 'Alex',
            email: 'alex@example.com',
            uid: 'uid_n',
            onboardingCompleted: true,
            emailVerificationPending: false,
          );
          await appState.completeAppTour();
        });

        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: GamesScreen()),
          ),
        );
        await pumpShort(tester);

        expect(find.byKey(const ValueKey('games_numix_card')), findsOneWidget);

        // First open launches Numix Tutorial
        await tester.tap(find.byKey(const ValueKey('games_numix_card')));
        await pumpShort(tester, steps: 10);
        expect(find.byType(NumixTutorialScreen), findsOneWidget);
        expect(find.text('Play Daily Challenge'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('numix_tutorial_play_btn')));
        await pumpShort(tester, steps: 10);
        expect(find.byType(NumixIntroScreen), findsOneWidget);

        // Second user still sees tutorial cleanly
        expect(
          await NumixService.instance.loadLocalTutorialCompleted('uid_other'),
          isFalse,
        );

        // Tap ? button opens rules bottom sheet
        await tester.tap(find.byTooltip('How to Play'));
        await pumpShort(tester, steps: 10);
        expect(find.text('Numix Rules'), findsOneWidget);
        await tester.tap(find.text('Got It'));
        await pumpShort(tester, steps: 10);

        // Start Official Numix Challenge
        await tester.tap(find.byKey(const ValueKey('numix_start_button')));
        await pumpShort(tester, steps: 10);
        expect(find.byType(NumixPlayScreen), findsOneWidget);
        expect(find.text('Question 1 of 6'), findsOneWidget);
        expect(find.byKey(const ValueKey('numix_timer_pill')), findsOneWidget);

        // Answer Q1 correctly and verify immediate feedback
        final qs = numixBackend.bundle.challenge.questions;
        final ans1 = numixBackend.bundle.answers[qs[0].id]!;
        await tester.tap(find.byKey(ValueKey('numix_option_$ans1')));
        await pumpShort(tester, steps: 3);
        expect(find.text('Correct!'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 600));
        await pumpShort(tester, steps: 6);
        expect(find.text('Question 2 of 6'), findsOneWidget);

        // Exit mid-game and reopen -> Resumes at Q2 instead of restarting!
        await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded).last);
        await pumpShort(tester, steps: 10);
        await tester.tap(find.byKey(const ValueKey('games_numix_card')));
        await pumpShort(tester, steps: 10);
        expect(find.text('Resume Challenge (Q2/6)'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('numix_start_button')));
        await pumpShort(tester, steps: 10);
        expect(find.text('Question 2 of 6'), findsOneWidget);

        // Answer Q2 incorrectly and remaining Q3..Q6 correctly
        final wrong2 = qs[1].options.firstWhere(
          (o) => o != numixBackend.bundle.answers[qs[1].id]!,
        );
        await tester.tap(find.byKey(ValueKey('numix_option_$wrong2')));
        await pumpShort(tester, steps: 3);
        expect(find.textContaining('Incorrect'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 600));
        await pumpShort(tester, steps: 6);

        for (int i = 2; i < qs.length; i++) {
          final ans = numixBackend.bundle.answers[qs[i].id]!;
          await tester.tap(find.byKey(ValueKey('numix_option_$ans')));
          await pumpShort(tester, steps: 3);
          await tester.pump(const Duration(milliseconds: 600));
          await pumpShort(tester, steps: 6);
        }

        // Lands on NumixResultScreen with Completed status, 5/6 correct, 1 wrong, 1 / 3 lives used
        expect(find.byType(NumixResultScreen), findsOneWidget);
        expect(find.text('Numix Challenge Complete!'), findsOneWidget);
        expect(find.text('Completed'), findsOneWidget);
        expect(find.text('5/6'), findsOneWidget);
        expect(find.text('1 / 3'), findsOneWidget);
        expect(find.text('00:32'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('numix_view_leaderboard_btn')));
        await pumpShort(tester, steps: 10);
        expect(find.byType(NumixLeaderboardScreen), findsOneWidget);
        expect(find.text('Alex (You)'), findsOneWidget);
        expect(find.text('5/6 correct'), findsOneWidget);
      },
    );

    testWidgets(
      'NumixLeaderboardScreen displays correctCount priority over faster time and preserves global rank in Friends tab',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        NumixService.instance.testIdTokenProvider =
            ({bool forceRefresh = false}) async => 'tok';
        NumixService.instance.testTransport = (action, body, tok) async {
          if (action == 'getLeaderboards') {
            final global = [
              {
                'uid': 'pa',
                'displayName': 'Player A',
                'avatarInitial': 'A',
                'spenteeId': '1000001',
                'globalRank': 1,
                'completionTimeMs': 165000,
                'correctCount': 10,
                'totalQuestions': 10,
                'isCurrentUser': false,
              },
              {
                'uid': 'pb',
                'displayName': 'Player B',
                'avatarInitial': 'B',
                'spenteeId': '1000002',
                'globalRank': 2,
                'completionTimeMs': 190000,
                'correctCount': 10,
                'totalQuestions': 10,
                'isCurrentUser': true,
              },
              {
                'uid': 'pc',
                'displayName': 'Player C',
                'avatarInitial': 'C',
                'spenteeId': '1000003',
                'globalRank': 3,
                'completionTimeMs': 140000,
                'correctCount': 9,
                'totalQuestions': 10,
                'isCurrentUser': false,
              },
              {
                'uid': 'pd',
                'displayName': 'Player D',
                'avatarInitial': 'D',
                'spenteeId': '1000004',
                'globalRank': 4,
                'completionTimeMs': 115000,
                'correctCount': 8,
                'totalQuestions': 10,
                'isCurrentUser': false,
              },
            ];
            return {
              'dateKey': '2026-12-21',
              'globalEntries': global,
              'friendEntries': [global[1], global[3]],
              'currentUserGlobalEntry': global[1],
              'friendsRank': 1,
              'totalPlayers': 4,
              'personalHistory': const [],
            };
          }
          return {};
        };

        await tester.pumpWidget(
          const MaterialApp(
            home: NumixLeaderboardScreen(
              uid: 'pb',
              displayName: 'Player B',
              dateKey: '2026-12-21',
            ),
          ),
        );
        await pumpShort(tester, steps: 8);

        expect(find.text('10/10 correct'), findsNWidgets(2));
        expect(find.text('9/10 correct'), findsOneWidget);
        expect(find.text('8/10 correct'), findsOneWidget);
        expect(find.text('#1'), findsOneWidget);
        expect(find.text('#2'), findsOneWidget);
        expect(find.text('#3'), findsOneWidget);
        expect(find.text('#4'), findsOneWidget);

        // Player A (02:45) renders above Player B (03:10) above Player C (02:20)
        final yA = tester.getTopLeft(find.text('Player A')).dy;
        final yB = tester.getTopLeft(find.text('Player B (You)')).dy;
        final yC = tester.getTopLeft(find.text('Player C')).dy;
        final yD = tester.getTopLeft(find.text('Player D')).dy;
        expect(yA < yB, isTrue);
        expect(yB < yC, isTrue);
        expect(yC < yD, isTrue);

        // Switch to Friends tab and verify actual global ranks (#2 and #4) are preserved
        await tester.tap(find.text('Friends'));
        await pumpShort(tester, steps: 6);
        expect(find.text('Player B (You)'), findsOneWidget);
        expect(find.text('Player D'), findsOneWidget);
        expect(find.text('Player A'), findsNothing);
        expect(find.text('#2'), findsOneWidget);
        expect(find.text('#4'), findsOneWidget);
      },
    );

    testWidgets(
      'Numix count-up timer runs without timeout and 3 incorrect answers consume 3 lives then fail challenge',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        DateTime fakeNow = DateTime.utc(2026, 12, 21, 6, 30, 0);
        NumixService.instance.testClock = () => fakeNow;
        NumixService.instance.testIdTokenProvider =
            ({bool forceRefresh = false}) async => 'tok';
        await NumixService.instance.enableLocalPreviewMode(
          uid: 'u_three_lives',
        );

        final startAtt = await NumixService.instance.startAttempt(
          uid: 'u_three_lives',
          displayName: 'Nila',
        );
        final dailyState = await NumixService.instance.getDailyState(
          uid: 'u_three_lives',
          displayName: 'Nila',
        );
        final qs = dailyState.challenge.questions;
        final previewBundle = NumixPuzzleGenerator.generateForDateKey(
          dateKey: dailyState.challenge.dateKey,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: NumixPlayScreen(
              uid: 'u_three_lives',
              displayName: 'Nila',
              dailyState: dailyState,
              attempt: startAtt,
            ),
          ),
        );
        await pumpShort(tester, steps: 4);

        // Starts at 00:00 and 3/3 lives
        expect(find.text('00:00'), findsOneWidget);
        expect(find.text('3/3'), findsOneWidget);

        // Advance timer by 2s -> counts upward to 00:02 (no countdown)
        fakeNow = fakeNow.add(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('00:02'), findsOneWidget);

        // Q1 correct -> 3/3 lives preserved
        final ans1 = previewBundle.answers[qs[0].id]!;
        await tester.tap(find.byKey(ValueKey('numix_option_$ans1')));
        await pumpShort(tester, steps: 4);
        expect(find.text('3/3'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 600));
        await pumpShort(tester, steps: 4);

        // Q2 incorrect -> reveals answer and drops to 2/3 lives
        final wrong2 = qs[1].options.firstWhere(
          (o) => o != previewBundle.answers[qs[1].id]!,
        );
        await tester.tap(find.byKey(ValueKey('numix_option_$wrong2')));
        await pumpShort(tester, steps: 4);
        expect(
          find.text('Incorrect • Answer was ${previewBundle.answers[qs[1].id]}'),
          findsOneWidget,
        );
        expect(find.text('2/3'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 600));
        await pumpShort(tester, steps: 4);

        // Q3 incorrect -> 1/3 lives remaining
        final wrong3 = qs[2].options.firstWhere(
          (o) => o != previewBundle.answers[qs[2].id]!,
        );
        await tester.tap(find.byKey(ValueKey('numix_option_$wrong3')));
        await pumpShort(tester, steps: 4);
        expect(find.text('1/3'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 600));
        await pumpShort(tester, steps: 4);

        // Advance fake clock 43s (total 45s) -> 3rd incorrect answer on Q4 immediately ends challenge as Failed!
        fakeNow = fakeNow.add(const Duration(seconds: 43));
        final wrong4 = qs[3].options.firstWhere(
          (o) => o != previewBundle.answers[qs[3].id]!,
        );
        await tester.tap(find.byKey(ValueKey('numix_option_$wrong4')));
        await pumpShort(tester, steps: 4);
        await tester.pump(const Duration(milliseconds: 600));
        await pumpShort(tester, steps: 8);

        expect(find.byType(NumixResultScreen), findsOneWidget);
        expect(find.text('Failed'), findsOneWidget);
        expect(find.text('1/6'), findsOneWidget);
        expect(find.text('3'), findsWidgets);
        expect(find.text('3 / 3'), findsOneWidget);
        expect(find.text('00:45'), findsOneWidget);
      },
    );
  });
}
