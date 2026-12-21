import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' hide AppState;
import 'package:spentee/games/connect/connect_models.dart';
import 'package:spentee/games/memora/memora_controller.dart';
import 'package:spentee/games/memora/memora_generator.dart';
import 'package:spentee/games/memora/memora_models.dart';
import 'package:spentee/games/numix/numix_generator.dart';
import 'package:spentee/screens/games_screen.dart';
import 'package:spentee/screens/memora/memora_intro_screen.dart';
import 'package:spentee/screens/memora/memora_leaderboard_screen.dart';
import 'package:spentee/screens/memora/memora_play_screen.dart';
import 'package:spentee/screens/memora/memora_result_screen.dart';
import 'package:spentee/screens/memora/memora_tutorial_screen.dart';
import 'package:spentee/services/ad_consent_service.dart';
import 'package:spentee/services/connect_service.dart';
import 'package:spentee/services/memora_service.dart';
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

class _FakeMemoraBackend {
  final int baseNowMs;
  late MemoraGeneratedBundle bundle;
  final Map<String, Map<String, dynamic>> attempts = {};
  final Map<String, bool> tutorialDone = {};
  int draftSaves = 0;

  _FakeMemoraBackend({
    required this.baseNowMs,
    ConnectDifficulty difficulty = ConnectDifficulty.easy,
  }) {
    bundle = MemoraPuzzleGenerator.generateForDateKey(
      dateKey: '2026-12-21',
      difficultyOverride: difficulty,
    );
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
        'movesCount': 0,
        'matchedPairs': <List<int>>[],
      },
    );

    switch (action) {
      case 'getDailyState':
        final completed = att['status'] == 'completed';
        final inProgress = att['status'] == 'in_progress';
        return {
          'challenge': bundle.challenge.toJson(),
          'cards': inProgress
              ? bundle.cards.map((c) => c.toJson()).toList()
              : null,
          'profile': {
            'uid': uid,
            'spenteeId': '4567890',
            'displayName': body['displayName'] ?? 'Alex',
            'avatarInitial': 'A',
            'tutorialCompleted': tutorialDone[uid] == true,
            'bestTimeMs': completed ? att['completionTimeMs'] : null,
            'completedCount': completed ? 1 : 0,
            'currentStreak': completed ? 1 : 0,
          },
          'attempt': att,
          'result': completed ? _buildResult(att) : null,
          'serverNowMs': baseNowMs + 5000,
          'nextPublishAtMs': baseNowMs + 3600000,
        };

      case 'setTutorialCompleted':
        tutorialDone[uid] = true;
        return {'tutorialCompleted': true};

      case 'startAttempt':
        if (att['status'] == 'completed') {
          throw const ConnectApiException(
            code: 'already_completed',
            message: 'You have already completed today’s official Memora challenge.',
            statusCode: 409,
          );
        }
        final resumed = att['status'] == 'in_progress';
        if (!resumed) {
          att['status'] = 'in_progress';
          att['startedAtMs'] = baseNowMs;
        }
        return {
          'challenge': bundle.challenge.toJson(),
          'cards': bundle.cards.map((c) => c.toJson()).toList(),
          'attempt': {...att, 'resumed': resumed},
          'serverNowMs': baseNowMs + 1000,
        };

      case 'saveDraft':
        if (att['status'] == 'completed') {
          throw const ConnectApiException(
            code: 'already_completed',
            message: 'Completed attempts cannot be modified.',
            statusCode: 409,
          );
        }
        draftSaves++;
        att['matchedPairs'] = body['matchedPairs'] ?? [];
        att['movesCount'] = body['movesCount'] ?? 0;
        return {'saved': true, 'serverNowMs': baseNowMs + 2000};

      case 'submitAttempt':
        if (att['status'] == 'completed') {
          throw const ConnectApiException(
            code: 'already_completed',
            message: 'Only one official Memora attempt is allowed per day.',
            statusCode: 409,
          );
        }
        att['status'] = 'completed';
        att['matchedPairs'] = body['matchedPairs'] ?? [];
        att['movesCount'] = body['movesCount'] ?? bundle.challenge.totalPairs;
        att['completionTimeMs'] = 18400;
        return {
          'result': _buildResult(att),
          'serverNowMs': baseNowMs + 18400,
        };

      case 'getLeaderboards':
        final completed = att['status'] == 'completed';
        final entries = completed
            ? [
                {
                  'uid': uid,
                  'displayName': 'Alex',
                  'avatarInitial': 'A',
                  'spenteeId': '4567890',
                  'globalRank': 2,
                  'completionTimeMs': att['completionTimeMs'],
                  'movesCount': att['movesCount'],
                  'matchedPairsCount': bundle.challenge.totalPairs,
                  'isCurrentUser': true,
                },
              ]
            : <Map<String, dynamic>>[];
        return {
          'dateKey': dateKey,
          'globalEntries': entries,
          'friendEntries': entries,
          'currentUserGlobalEntry': entries.isEmpty ? null : entries.first,
          'friendsRank': entries.isEmpty ? null : 1,
          'totalPlayers': entries.length + 1,
          'personalHistory': completed
              ? [
                  {
                    'dateKey': dateKey,
                    'difficulty': bundle.challenge.difficulty.name,
                    'gridLabel': bundle.challenge.gridLabel,
                    'movesCount': att['movesCount'],
                    'completionTimeMs': att['completionTimeMs'],
                    'globalRank': 2,
                    'totalPlayers': 2,
                  },
                ]
              : <Map<String, dynamic>>[],
        };

      default:
        return {};
    }
  }

  Map<String, dynamic> _buildResult(Map<String, dynamic> att) => {
        'dateKey': bundle.challenge.dateKey,
        'difficulty': bundle.challenge.difficulty.name,
        'gridLabel': bundle.challenge.gridLabel,
        'matchedPairsCount': bundle.challenge.totalPairs,
        'movesCount': att['movesCount'],
        'completionTimeMs': att['completionTimeMs'],
        'globalRank': 2,
        'totalPlayers': 14,
        'friendsRank': 1,
        'friendsTotal': 3,
        'personalBestMs': att['completionTimeMs'],
      };
}

Future<AppState> _buildTestAppState(
  WidgetTester tester,
  Directory tempDir, {
  String uid = 'memora-user-1',
}) async {
  final state = AppState();
  state.setStorageDirOverrideForTesting(tempDir);
  await tester.runAsync(() async {
    await state.setUserProfile(
      name: 'Alex',
      email: 'alex@example.com',
      uid: uid,
      onboardingCompleted: true,
      emailVerificationPending: false,
    );
    await state.completeAppTour();
  });
  return state;
}

Future<void> _pumpShort(WidgetTester tester, {int steps = 6}) async {
  for (int i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  const MethodChannel adsChannel =
      MethodChannel('plugins.flutter.io/google_mobile_ads');

  late Directory tempDir;

  setUp(() async {
    NotificationService.instance.setInitialisedForTesting(false, true);
    AdConsentService.instance.setBackendForTesting(_NoOpAdConsentBackend());
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(adsChannel, (_) async => null);
    tempDir = await Directory.systemTemp.createTemp('spentee_memora_test_');
    ConnectService.instance.clearMemoryCacheForTesting();
    ConnectService.instance.testStorageDirOverride = tempDir;
    ConnectService.instance.testTransport = null;
    ConnectService.instance.testIdTokenProvider = null;
    NumixService.instance.resetForTesting();
    NumixService.instance.testStorageDirOverride = tempDir;
    MemoraService.instance.resetForTesting();
    MemoraService.instance.testStorageDirOverride = tempDir;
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
    MemoraService.instance.resetForTesting();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'Memora generator produces valid 3x4, 4x4, 4x5, and 5x6 grids across all 4 difficulties',
    () {
      const expected = {
        ConnectDifficulty.easy: (rows: 4, cols: 3, pairs: 6, label: '3 × 4'),
        ConnectDifficulty.medium: (rows: 4, cols: 4, pairs: 8, label: '4 × 4'),
        ConnectDifficulty.hard: (rows: 5, cols: 4, pairs: 10, label: '4 × 5'),
        ConnectDifficulty.expert: (rows: 6, cols: 5, pairs: 15, label: '5 × 6'),
      };

      for (final entry in expected.entries) {
        final bundle = MemoraPuzzleGenerator.generateForDateKey(
          dateKey: '2026-12-21',
          difficultyOverride: entry.key,
        );
        expect(bundle.challenge.difficulty, entry.key);
        expect(bundle.challenge.rows, entry.value.rows);
        expect(bundle.challenge.cols, entry.value.cols);
        expect(bundle.challenge.totalPairs, entry.value.pairs);
        expect(bundle.challenge.gridLabel, entry.value.label);
        expect(bundle.cards.length, entry.value.pairs * 2);

        final validation = MemoraPuzzleGenerator.validateChallenge(
          MemoraDifficultySpec.forDifficulty(entry.key),
          bundle.cards,
        );
        expect(validation.isValid, isTrue, reason: validation.reason);
      }
    },
  );

  test(
    'MemoraGameController enforces 2-card limit, mismatch lock, move counter, resume, and completion',
    () {
      final cards = const [
        MemoraCardItem(index: 0, symbolId: 1),
        MemoraCardItem(index: 1, symbolId: 2),
        MemoraCardItem(index: 2, symbolId: 1),
        MemoraCardItem(index: 3, symbolId: 2),
      ];
      final ctrl = MemoraGameController(cards: cards, totalPairs: 2);

      // Mismatch pair (0 & 1)
      expect(ctrl.tapCard(0), MemoraTapOutcome.firstRevealed);
      // Tapping same card twice is ignored
      expect(ctrl.tapCard(0), MemoraTapOutcome.ignored);
      expect(ctrl.tapCard(1), MemoraTapOutcome.mismatchPendingReset);
      expect(ctrl.isMismatchLocked, isTrue);
      expect(ctrl.movesCount, 1);

      // Third card tap during mismatch lock is strictly ignored
      expect(ctrl.tapCard(2), MemoraTapOutcome.ignored);

      // Resolve mismatch hides them again
      ctrl.resolveMismatch();
      expect(ctrl.isMismatchLocked, isFalse);
      expect(ctrl.isCardRevealed(0), isFalse);
      expect(ctrl.isCardRevealed(1), isFalse);

      // Match pair 1 (0 & 2)
      expect(ctrl.tapCard(0), MemoraTapOutcome.firstRevealed);
      expect(ctrl.tapCard(2), MemoraTapOutcome.matched);
      expect(ctrl.matchedPairsCount, 1);
      expect(ctrl.movesCount, 2);
      expect(ctrl.isCompleted, isFalse);

      // Resume restoration test on a fresh controller
      final resumed = MemoraGameController(cards: cards, totalPairs: 2);
      resumed.restoreFromAttempt(
        matchedPairs: ctrl.matchedPairsHistory,
        movesCount: ctrl.movesCount,
      );
      expect(resumed.matchedPairsCount, 1);
      expect(resumed.movesCount, 2);
      expect(resumed.isCardMatched(0), isTrue);
      expect(resumed.isCardMatched(2), isTrue);

      // Complete final pair (1 & 3)
      expect(resumed.tapCard(1), MemoraTapOutcome.firstRevealed);
      expect(resumed.tapCard(3), MemoraTapOutcome.completed);
      expect(resumed.isCompleted, isTrue);
      expect(resumed.movesCount, 3);
      expect(resumed.matchedPairsCount, 2);

      // Cannot tap further once completed
      expect(resumed.tapCard(0), MemoraTapOutcome.ignored);
    },
  );

  testWidgets(
    'MemoraPlayScreen plays mismatch flip-back, completes all pairs, prevents duplicate attempt, and opens Leaderboard',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final backend = _FakeMemoraBackend(
        baseNowMs: nowMs,
        difficulty: ConnectDifficulty.easy,
      );

      MemoraService.instance.testIdTokenProvider = ({
        bool forceRefresh = false,
      }) async =>
          'valid-token';
      MemoraService.instance.testTransport = (action, body, token) =>
          backend.handle('memora-user-1', action, body);

      final startRes = await MemoraService.instance.startAttempt(
        uid: 'memora-user-1',
        displayName: 'Alex',
      );
      final dailyState = await MemoraService.instance.getDailyState(
        uid: 'memora-user-1',
        displayName: 'Alex',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MemoraPlayScreen(
            uid: 'memora-user-1',
            displayName: 'Alex',
            dailyState: dailyState,
            cards: startRes.cards,
            attempt: startRes.attempt,
            mismatchDisplayDuration: const Duration(milliseconds: 120),
          ),
        ),
      );
      await _pumpShort(tester);

      // Verify all 12 cards (3x4 grid) render face-down initially
      expect(find.byKey(const ValueKey('memora_card_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('memora_card_11')), findsOneWidget);
      expect(find.text('0 moves'), findsOneWidget);
      expect(find.text('0/6'), findsOneWidget);

      // Group indices by symbolId so we can trigger one mismatch then all matches
      final bySymbol = <int, List<int>>{};
      for (final card in startRes.cards) {
        bySymbol.putIfAbsent(card.symbolId, () => []).add(card.index);
      }
      final symbolLists = bySymbol.values.toList();
      final mismatchA = symbolLists[0][0];
      final mismatchB = symbolLists[1][0];

      // Trigger mismatch
      await tester.tap(find.byKey(ValueKey('memora_card_$mismatchA')));
      await tester.pump();
      await tester.tap(find.byKey(ValueKey('memora_card_$mismatchB')));
      await tester.pump();
      expect(find.text('1 moves'), findsOneWidget);

      // Third tap during mismatch lock must not reveal card or count as a move
      await tester.tap(find.byKey(ValueKey('memora_card_${symbolLists[2][0]}')));
      await tester.pump();
      expect(find.text('1 moves'), findsOneWidget);

      // Wait for mismatch reset timer to turn both cards face-down again
      await tester.pump(const Duration(milliseconds: 180));

      // Now match all 6 pairs
      for (int p = 0; p < symbolLists.length; p++) {
        await tester.tap(find.byKey(ValueKey('memora_card_${symbolLists[p][0]}')));
        await tester.pump();
        await tester.tap(find.byKey(ValueKey('memora_card_${symbolLists[p][1]}')));
        await _pumpShort(tester);
      }

      // Should navigate to MemoraResultScreen with moves, pairs, time, and ranks
      expect(find.byType(MemoraResultScreen), findsOneWidget);
      expect(find.text('Memora Challenge Complete!'), findsOneWidget);
      expect(find.text('6 / 6'), findsOneWidget);
      expect(find.text('7'), findsOneWidget); // 1 mismatch + 6 matches = 7 moves
      expect(find.text('#2 / 14'), findsOneWidget);
      expect(find.text('#1 / 3'), findsOneWidget);

      // Duplicate submission attempt rejected server-side
      expect(
        () => MemoraService.instance.startAttempt(
          uid: 'memora-user-1',
          displayName: 'Alex',
        ),
        throwsA(
          isA<ConnectApiException>().having(
            (e) => e.code,
            'code',
            'already_completed',
          ),
        ),
      );

      // Open Memora Leaderboard
      await tester.tap(find.byKey(const ValueKey('memora_view_leaderboard_btn')));
      await _pumpShort(tester);
      expect(find.byType(MemoraLeaderboardScreen), findsOneWidget);
      expect(find.text('Memora Leaderboard'), findsOneWidget);
      expect(find.text('You (Alex)'), findsOneWidget);
      expect(find.text('7 moves'), findsOneWidget);
    },
  );

  test(
    'Memora tutorial persistence is isolated per UID and Local Dev Preview is blocked in release mode',
    () async {
      await MemoraService.instance.saveLocalTutorialCompleted('uid_a', true);
      expect(
        await MemoraService.instance.loadLocalTutorialCompleted('uid_a'),
        isTrue,
      );
      expect(
        await MemoraService.instance.loadLocalTutorialCompleted('uid_b'),
        isFalse,
      );

      expect(MemoraService.canEnableLocalPreview(isRelease: true), isFalse);
      final allowedInRelease = await MemoraService.instance.enableLocalPreviewMode(
        uid: 'uid_a',
        isRelease: true,
      );
      expect(allowedInRelease, isFalse);
      expect(MemoraService.instance.isLocalPreviewActive, isFalse);
    },
  );

  testWidgets(
    'Memora Local Dev Preview plays locally and labels result clearly without touching live backend',
    (WidgetTester tester) async {
      MemoraService.instance.testIdTokenProvider = ({
        bool forceRefresh = false,
      }) async =>
          'preview-token';
      final enabled = await MemoraService.instance.enableLocalPreviewMode(
        uid: 'preview-user',
        isRelease: false,
      );
      expect(enabled, isTrue);

      final startRes = await MemoraService.instance.startAttempt(
        uid: 'preview-user',
        displayName: 'Tester',
      );
      final dailyState = await MemoraService.instance.getDailyState(
        uid: 'preview-user',
        displayName: 'Tester',
      );

      expect(dailyState.isLocalPreview, isTrue);

      final bySymbol = <int, List<int>>{};
      for (final card in startRes.cards) {
        bySymbol.putIfAbsent(card.symbolId, () => []).add(card.index);
      }
      final pairs = bySymbol.values.map((l) => [l[0], l[1]]).toList();

      final result = await MemoraService.instance.submitAttempt(
        displayName: 'Tester',
        dateKey: dailyState.challenge.dateKey,
        matchedPairs: pairs,
        movesCount: pairs.length,
      );
      expect(result.isLocalPreview, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: MemoraResultScreen(
            uid: 'preview-user',
            displayName: 'Tester',
            dailyState: dailyState,
            result: result,
          ),
        ),
      );
      await _pumpShort(tester);

      expect(find.text('Local Test Result (Dev Preview)'), findsOneWidget);
      expect(find.text('Local Test'), findsNWidgets(2));
    },
  );

  testWidgets(
    'GamesScreen displays live Connect, Numix & Memora cards and keeps game states isolated',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final memoraBackend = _FakeMemoraBackend(
        baseNowMs: nowMs,
        difficulty: ConnectDifficulty.medium,
      );

      ConnectService.instance.testIdTokenProvider = ({
        bool forceRefresh = false,
      }) async =>
          'valid-token';
      ConnectService.instance.testTransport = (action, body, token) async {
        final puzzle = ConnectPuzzle(
          dateKey: '2026-12-21',
          size: 4,
          difficulty: ConnectDifficulty.easy,
          obstacles: const [],
          pairs: const [
            NumberPairEndpoint(
              number: 1,
              start: GridPoint(0, 0),
              end: GridPoint(0, 3),
            ),
          ],
        );
        return {
          'puzzle': puzzle.toJson(),
          'profile': {
            'uid': 'memora-user-1',
            'spenteeId': '1112223',
            'displayName': 'Alex',
            'avatarInitial': 'A',
            'tutorialCompleted': true,
          },
          'attempt': {
            'dateKey': '2026-12-21',
            'status': 'completed',
            'startedAtMs': nowMs,
            'completionTimeMs': 15000,
          },
          'result': {
            'dateKey': '2026-12-21',
            'difficulty': 'easy',
            'gridSize': 4,
            'completionTimeMs': 15000,
            'globalRank': 1,
            'totalPlayers': 5,
            'friendsRank': 1,
            'friendsTotal': 2,
          },
          'serverNowMs': nowMs,
          'nextPublishAtMs': nowMs + 3600000,
          'pendingFriendRequestsCount': 0,
        };
      };

      NumixService.instance.testIdTokenProvider = ({
        bool forceRefresh = false,
      }) async =>
          'valid-token';
      NumixService.instance.testTransport = (action, body, token) async {
        final numixBundle = NumixPuzzleGenerator.generateForDateKey(
          dateKey: '2026-12-21',
          difficultyOverride: ConnectDifficulty.easy,
        );
        return {
          'challenge': numixBundle.challenge.toJson(),
          'profile': {
            'uid': 'memora-user-1',
            'spenteeId': '1112223',
            'displayName': 'Alex',
            'avatarInitial': 'A',
            'tutorialCompleted': true,
          },
          'attempt': {
            'dateKey': '2026-12-21',
            'status': 'not_started',
            'startedAtMs': 0,
            'completionTimeMs': 0,
            'currentIndex': 0,
            'correctCount': 0,
            'incorrectCount': 0,
            'answersGiven': const [],
          },
          'result': null,
          'serverNowMs': nowMs,
          'nextPublishAtMs': nowMs + 3600000,
        };
      };

      MemoraService.instance.testIdTokenProvider = ({
        bool forceRefresh = false,
      }) async =>
          'valid-token';
      MemoraService.instance.testTransport = (action, body, token) =>
          memoraBackend.handle('memora-user-1', action, body);

      final appState = await _buildTestAppState(
        tester,
        tempDir,
        uid: 'memora-user-1',
      );

      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: GamesScreen()),
        ),
      );
      await _pumpShort(tester, steps: 10);

      // Connect is completed (00:15), Numix & Memora are live & independent
      expect(find.byKey(const ValueKey('games_connect_card')), findsOneWidget);
      expect(find.byKey(const ValueKey('games_numix_card')), findsOneWidget);
      expect(find.byKey(const ValueKey('games_memora_card')), findsOneWidget);
      expect(find.text('Coming Soon'), findsNothing);
      expect(find.text('Solved • 00:15'), findsOneWidget);
      expect(find.text('Daily • 4 × 4'), findsOneWidget);

      // First tap on Memora opens MemoraTutorialScreen
      await tester.ensureVisible(find.byKey(const ValueKey('games_memora_card')));
      await tester.tap(find.byKey(const ValueKey('games_memora_card')));
      await _pumpShort(tester);
      expect(find.byType(MemoraTutorialScreen), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('memora_tutorial_play_button')),
      );
      await tester.tap(find.byKey(const ValueKey('memora_tutorial_play_button')));
      await _pumpShort(tester);

      expect(find.byType(MemoraIntroScreen), findsOneWidget);
      expect(find.text('4 × 4'), findsOneWidget);
      expect(find.text('8 pairs'), findsOneWidget);
      expect(find.byKey(const ValueKey('memora_start_button')), findsOneWidget);
    },
  );

  testWidgets(
    'Memora count-up timer has no timeout, persists startedAtMs on resume, and records final time only after completion',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      DateTime fakeNow = DateTime.utc(2026, 12, 21, 6, 30, 0);
      MemoraService.instance.testClock = () => fakeNow;
      MemoraService.instance.testIdTokenProvider =
          ({bool forceRefresh = false}) async => 'tok';
      await MemoraService.instance.enableLocalPreviewMode(uid: 'u_mem_timer');

      final startRes = await MemoraService.instance.startAttempt(
        uid: 'u_mem_timer',
        displayName: 'TimerUser',
      );
      final beforeFinish = await MemoraService.instance.getDailyState(
        uid: 'u_mem_timer',
        displayName: 'TimerUser',
      );

      // Final time must not be recorded before all pairs are matched
      expect(beforeFinish.attempt.isInProgress, isTrue);
      expect(beforeFinish.attempt.completionTimeMs, 0);
      expect(beforeFinish.result, isNull);

      await tester.pumpWidget(
        MaterialApp(
          home: MemoraPlayScreen(
            uid: 'u_mem_timer',
            displayName: 'TimerUser',
            dailyState: beforeFinish,
            cards: startRes.cards,
            attempt: startRes.attempt,
          ),
        ),
      );
      await _pumpShort(tester, steps: 2);
      expect(find.text('00:00'), findsOneWidget);

      fakeNow = fakeNow.add(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('00:04'), findsOneWidget);

      // Leaving and resuming after 10 minutes preserves original startedAtMs
      fakeNow = fakeNow.add(const Duration(minutes: 9, seconds: 56));
      final resumedRes = await MemoraService.instance.startAttempt(
        uid: 'u_mem_timer',
        displayName: 'TimerUser',
      );
      expect(resumedRes.attempt.resumed, isTrue);
      expect(resumedRes.attempt.startedAtMs, startRes.attempt.startedAtMs);

      final bySymbol = <int, List<int>>{};
      for (final c in resumedRes.cards) {
        bySymbol.putIfAbsent(c.symbolId, () => []).add(c.index);
      }
      final result = await MemoraService.instance.submitAttempt(
        displayName: 'TimerUser',
        dateKey: beforeFinish.challenge.dateKey,
        matchedPairs: bySymbol.values.map((l) => [l[0], l[1]]).toList(),
        movesCount: bySymbol.length,
      );
      expect(result.completionTimeMs, const Duration(minutes: 10).inMilliseconds);
    },
  );
}
