import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' hide AppState;
import 'package:spentee/games/connect/connect_controller.dart';
import 'package:spentee/games/connect/connect_generator.dart';
import 'package:spentee/games/connect/connect_models.dart';
import 'package:spentee/screens/connect/connect_intro_screen.dart';
import 'package:spentee/screens/connect/connect_leaderboard_screen.dart';
import 'package:spentee/screens/connect/connect_play_screen.dart';
import 'package:spentee/screens/connect/connect_result_screen.dart';
import 'package:spentee/screens/connect/connect_tutorial_screen.dart';
import 'package:spentee/screens/games_screen.dart';
import 'package:spentee/screens/main_shell.dart';
import 'package:spentee/screens/profile_screen.dart';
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

class _FakeConnectBackend {
  final int baseNowMs;
  final Map<String, Map<int, List<GridPoint>>> solutionsByDate = {};
  final Map<String, ConnectPuzzle> puzzlesByDate = {};
  final Map<String, Map<String, dynamic>> profiles = {
    'uid_friend': {
      'uid': 'uid_friend',
      'spenteeId': '7654321',
      'displayName': 'Rohan',
      'avatarInitial': 'R',
      'tutorialCompleted': true,
      'bestTimeMs': 21000,
      'completedCount': 3,
      'currentStreak': 3,
      'longestStreak': 3,
    },
  };
  final Map<String, Map<String, dynamic>> attempts = {};
  final Map<String, List<Map<String, dynamic>>> resultsByDate = {};
  final List<Map<String, dynamic>> friendRequests = [];
  final Map<String, Set<String>> friendsByUid = {};
  int startCalls = 0;

  _FakeConnectBackend({required this.baseNowMs}) {
    const activeDate = '2026-12-21'; // Monday -> Easy 4x4
    final bundle = ConnectPuzzleGenerator.generateForDateKey(dateKey: activeDate);
    puzzlesByDate[activeDate] = bundle.puzzle;
    solutionsByDate[activeDate] = bundle.solution;
    resultsByDate[activeDate] = [
      {
        'uid': 'uid_friend',
        'displayName': 'Rohan',
        'avatarInitial': 'R',
        'spenteeId': '7654321',
        'completionTimeMs': 21000,
        'completedAtMs': baseNowMs + 25000,
      },
      {
        'uid': 'uid_stranger',
        'displayName': 'Meera',
        'avatarInitial': 'M',
        'spenteeId': '8881112',
        'completionTimeMs': 29000,
        'completedAtMs': baseNowMs + 31000,
      },
    ];
  }

  String _idForUid(String uid) =>
      uid == 'uid_a' ? '1234567' : (uid == 'uid_b' ? '2345678' : '9990001');

  Map<String, dynamic> _ensureProfile(String uid, String displayName) {
    return profiles.putIfAbsent(uid, () {
      return {
        'uid': uid,
        'spenteeId': _idForUid(uid),
        'displayName': displayName,
        'avatarInitial': displayName.isNotEmpty ? displayName[0].toUpperCase() : 'S',
        'tutorialCompleted': false,
        'bestTimeMs': null,
        'completedCount': 0,
        'currentStreak': 0,
        'longestStreak': 0,
        'weeklyCompleted': {'Mon': false},
      };
    });
  }

  Future<Map<String, dynamic>> handle(
    String uid,
    String action,
    Map<String, dynamic> body,
  ) async {
    const dateKey = '2026-12-21';
    final puzzle = puzzlesByDate[dateKey]!;
    final profile = _ensureProfile(uid, (body['displayName'] ?? 'Alex').toString());
    final attemptKey = '${uid}_$dateKey';

    switch (action) {
      case 'getDailyState':
        final att = attempts[attemptKey] ??
            {
              'dateKey': dateKey,
              'status': 'not_started',
              'startedAtMs': 0,
              'completionTimeMs': 0,
              'draftPaths': {},
            };
        Map<String, dynamic>? result;
        if (att['status'] == 'completed') {
          result = _buildResultSummary(uid, dateKey);
        }
        return {
          'puzzle': puzzle.toJson(),
          'profile': profile,
          'attempt': att,
          'result': result,
          'serverNowMs': baseNowMs + 5000,
          'nextPublishAtMs': baseNowMs + 3600000,
          'pendingFriendRequestsCount': 0,
        };

      case 'setTutorialCompleted':
        profile['tutorialCompleted'] = true;
        return profile;

      case 'startAttempt':
        startCalls++;
        final existing = attempts[attemptKey];
        if (existing != null) {
          if (existing['status'] == 'completed') {
            throw const ConnectApiException(
              code: 'already_completed',
              message: 'Already completed today.',
              statusCode: 409,
            );
          }
          return {
            'puzzle': puzzle.toJson(),
            'profile': profile,
            'attempt': {...existing, 'resumed': true},
            'serverNowMs': baseNowMs + 5000,
          };
        }
        final created = {
          'dateKey': dateKey,
          'status': 'in_progress',
          'startedAtMs': baseNowMs,
          'completionTimeMs': 0,
          'draftPaths': <String, dynamic>{},
        };
        attempts[attemptKey] = created;
        return {
          'puzzle': puzzle.toJson(),
          'profile': profile,
          'attempt': {...created, 'resumed': false},
          'serverNowMs': baseNowMs + 5000,
        };

      case 'saveDraft':
        final existing = attempts[attemptKey];
        if (existing != null && existing['status'] == 'in_progress') {
          existing['draftPaths'] = body['paths'] ?? {};
        }
        return {'saved': true};

      case 'submitAttempt':
        final existing = attempts[attemptKey];
        if (existing == null || existing['status'] == 'completed') {
          throw const ConnectApiException(
            code: 'already_completed',
            message: 'One attempt only.',
            statusCode: 409,
          );
        }
        final decodedPaths = ConnectAttemptSnapshot.decodePaths(body['paths']);
        final ctrl = ConnectGameController(puzzle: puzzle, initialPaths: decodedPaths);
        if (!ctrl.validateBoard().isComplete) {
          throw const ConnectApiException(
            code: 'invalid_solution',
            message: 'Grid not solved.',
            statusCode: 400,
          );
        }
        const completionTimeMs = 42000;
        existing['status'] = 'completed';
        existing['completionTimeMs'] = completionTimeMs;
        profile['bestTimeMs'] = completionTimeMs;
        profile['completedCount'] = 1;
        profile['currentStreak'] = 1;
        profile['weeklyCompleted'] = {'Mon': true};
        resultsByDate[dateKey]!.add({
          'uid': uid,
          'displayName': profile['displayName'],
          'avatarInitial': profile['avatarInitial'],
          'spenteeId': profile['spenteeId'],
          'completionTimeMs': completionTimeMs,
          'completedAtMs': baseNowMs + completionTimeMs,
        });
        return {
          'result': _buildResultSummary(uid, dateKey),
        };

      case 'getLeaderboards':
        final entries = _rankedEntries(uid, dateKey);
        final friends = friendsByUid[uid] ?? {};
        final friendEntries =
            entries.where((e) => e['uid'] == uid || friends.contains(e['uid'])).toList();
        return {
          'dateKey': dateKey,
          'globalEntries': entries,
          'friendEntries': friendEntries,
          'currentUserGlobalEntry': entries.where((e) => e['uid'] == uid).firstOrNull,
          'friendsRank': 1,
          'totalPlayers': entries.length,
          'personalHistory': resultsByDate[dateKey]!
              .where((e) => e['uid'] == uid)
              .map(
                (e) => {
                  'dateKey': dateKey,
                  'difficulty': puzzle.difficulty.name,
                  'gridSize': puzzle.size,
                  'completionTimeMs': e['completionTimeMs'],
                  'globalRank': _buildResultSummary(uid, dateKey)['globalRank'],
                  'totalPlayers': entries.length,
                },
              )
              .toList(),
        };

      case 'lookupSpenteeId':
        final id = body['spenteeId']?.toString();
        final match = profiles.values.where((p) => p['spenteeId'] == id).firstOrNull;
        if (match == null) return {'found': false, 'spenteeId': id};
        return {
          'found': true,
          'spenteeId': match['spenteeId'],
          'displayName': match['displayName'],
          'avatarInitial': match['avatarInitial'],
          'isSelf': match['uid'] == uid,
          'isAlreadyFriend': (friendsByUid[uid] ?? {}).contains(match['uid']),
        };

      case 'sendFriendRequest':
        final targetId = body['spenteeId']?.toString();
        final match = profiles.values.where((p) => p['spenteeId'] == targetId).first;
        final targetUid = match['uid'].toString();
        friendsByUid.putIfAbsent(uid, () => {}).add(targetUid);
        friendsByUid.putIfAbsent(targetUid, () => {}).add(uid);
        return {'status': 'accepted'};

      case 'listFriends':
        final friends = (friendsByUid[uid] ?? {})
            .map((fUid) => profiles[fUid]!)
            .map(
              (p) => {
                'friendUid': p['uid'],
                'spenteeId': p['spenteeId'],
                'displayName': p['displayName'],
                'avatarInitial': p['avatarInitial'],
              },
            )
            .toList();
        return {
          'friends': friends,
          'incomingRequests': friendRequests,
          'outgoingRequests': const [],
        };
    }
    return {};
  }

  List<Map<String, dynamic>> _rankedEntries(String uid, String dateKey) {
    final list = [...resultsByDate[dateKey]!];
    list.sort(
      (a, b) => (a['completionTimeMs'] as int).compareTo(b['completionTimeMs'] as int),
    );
    return [
      for (int i = 0; i < list.length; i++)
        {
          ...list[i],
          'globalRank': i + 1,
          'isCurrentUser': list[i]['uid'] == uid,
        },
    ];
  }

  Map<String, dynamic> _buildResultSummary(String uid, String dateKey) {
    final ranked = _rankedEntries(uid, dateKey);
    final me = ranked.where((e) => e['uid'] == uid).first;
    final friends = friendsByUid[uid] ?? {};
    final friendEntries =
        ranked.where((e) => e['uid'] == uid || friends.contains(e['uid'])).toList();
    final fIdx = friendEntries.indexWhere((e) => e['uid'] == uid);
    final puz = puzzlesByDate[dateKey]!;
    return {
      'dateKey': dateKey,
      'difficulty': puz.difficulty.name,
      'gridSize': puz.size,
      'completionTimeMs': me['completionTimeMs'],
      'globalRank': me['globalRank'],
      'totalPlayers': ranked.length,
      'friendsRank': fIdx == -1 ? null : fIdx + 1,
      'friendsTotal': friendEntries.length,
      'personalBestMs': me['completionTimeMs'],
    };
  }
}

void main() {
  const MethodChannel adsChannel =
      MethodChannel('plugins.flutter.io/google_mobile_ads');

  late Directory tempDir;

  setUp(() {
    NotificationService.instance.setInitialisedForTesting(false, true);
    AdConsentService.instance.setBackendForTesting(_NoOpAdConsentBackend());
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(adsChannel, (_) async => null);
    tempDir = Directory.systemTemp.createTempSync('spentee_connect_test_');
    ConnectService.instance.clearMemoryCacheForTesting();
    ConnectService.instance.testStorageDirOverride = tempDir;
    ConnectService.instance.testTransport = null;
    ConnectService.instance.testIdTokenProvider = null;
    NumixService.instance.resetForTesting();
    MemoraService.instance.resetForTesting();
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
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Connect Engine, Schedule & Generator', () {
    test('Weekly schedule matches Mon-Sun specification and generates valid puzzles across all 4 levels', () {
      final scheduleExpectations = {
        '2026-12-21': ConnectDifficulty.easy,   // Mon 4x4
        '2026-12-22': ConnectDifficulty.medium, // Tue 5x5
        '2026-12-23': ConnectDifficulty.hard,   // Wed 6x6
        '2026-12-24': ConnectDifficulty.expert, // Thu 7x7
        '2026-12-25': ConnectDifficulty.easy,   // Fri 4x4
        '2026-12-26': ConnectDifficulty.hard,   // Sat 6x6
        '2026-12-27': ConnectDifficulty.medium, // Sun 5x5
      };

      final seenSignatures = <String>{};
      for (final entry in scheduleExpectations.entries) {
        expect(
          ConnectSchedule.difficultyForDateKey(entry.key),
          entry.value,
        );
        final bundle = ConnectPuzzleGenerator.generateForDateKey(
          dateKey: entry.key,
          usedSignatures: seenSignatures,
        );
        expect(bundle.puzzle.size, entry.value.gridSize);
        expect(bundle.puzzle.difficulty, entry.value);
        expect(
          bundle.puzzle.obstacles.length,
          inInclusiveRange(entry.value.minObstacles, entry.value.maxObstacles),
        );
        expect(
          ConnectPuzzleGenerator.validatePuzzleAndSolution(
            bundle.puzzle,
            bundle.solution,
          ),
          isTrue,
        );
        expect(seenSignatures.add(bundle.puzzle.signatureHash), isTrue);
      }

      // Backup fallback always produces a valid puzzle
      final backup = ConnectPuzzleGenerator.backupPuzzleForDateKey(
        dateKey: '2026-12-24',
        usedSignatures: seenSignatures,
      );
      expect(backup.isBackup, isTrue);
      expect(
        ConnectPuzzleGenerator.validatePuzzleAndSolution(
          backup.puzzle,
          backup.solution,
        ),
        isTrue,
      );
    });

    test('Controller blocks diagonal moves, black obstacles, crossings, and requires 100% playable cells filled', () {
      // Deterministic 3x4->4x4 style puzzle using 4x4 with 1 obstacle
      final puzzle = ConnectPuzzle(
        dateKey: '2026-12-21',
        size: 4,
        difficulty: ConnectDifficulty.easy,
        obstacles: const [GridPoint(1, 2)],
        pairs: const [
          NumberPairEndpoint(
            number: 1,
            start: GridPoint(0, 0),
            end: GridPoint(0, 3),
          ),
          NumberPairEndpoint(
            number: 2,
            start: GridPoint(1, 0),
            end: GridPoint(1, 1),
          ),
        ],
      );

      final ctrl = ConnectGameController(puzzle: puzzle);

      // Diagonal move blocked
      ctrl.startDragAt(const GridPoint(0, 0));
      ctrl.dragTo(const GridPoint(1, 1));
      expect(ctrl.feedback.status, ConnectMoveStatus.invalidDiagonal);

      ctrl.dragTo(const GridPoint(2, 1)); // Non-adjacent from (0,0)
      expect(ctrl.feedback.status, ConnectMoveStatus.invalidDiagonal);

      // Move right along row 0
      ctrl.dragTo(const GridPoint(0, 1));
      ctrl.dragTo(const GridPoint(0, 2));
      // Attempt stepping onto obstacle (1,2) -> blocked
      ctrl.dragTo(const GridPoint(1, 2));
      expect(ctrl.feedback.status, ConnectMoveStatus.invalidBlockedCell);
      expect(ctrl.feedback.flashCell, const GridPoint(1, 2));

      // Complete Pair 1 directly via (0,3)
      ctrl.dragTo(const GridPoint(0, 3));
      ctrl.endDrag();
      expect(ctrl.isPairConnected(1), isTrue);

      // Pair 2 cannot cross Pair 1 at (0,1)
      ctrl.startDragAt(const GridPoint(1, 0));
      ctrl.dragTo(const GridPoint(0, 0));
      expect(ctrl.feedback.status, ConnectMoveStatus.invalidLockedEndpoint);

      // Connect Pair 2 directly (1,0) -> (1,1): both pairs connected, but rows 2 & 3 are empty -> NOT solved!
      ctrl.dragTo(const GridPoint(1, 1));
      ctrl.endDrag();
      expect(ctrl.isPairConnected(2), isTrue);
      final partialVal = ctrl.validateBoard();
      expect(partialVal.allPairsConnected, isTrue);
      expect(partialVal.allPlayableCellsFilled, isFalse);
      expect(partialVal.isComplete, isFalse);
      expect(ctrl.isSolved, isFalse);

      // Clear individual path, Undo, Reset work cleanly
      expect(ctrl.clearPath(2), isTrue);
      expect(ctrl.isPairConnected(2), isFalse);
      expect(ctrl.isPairConnected(1), isTrue);
      expect(ctrl.undo(), isTrue);
      expect(ctrl.isPairConnected(2), isTrue);
      expect(ctrl.resetPuzzle(), isTrue);
      expect(ctrl.hasAnyPath, isFalse);
    });

    test('Full generated puzzle solution solves controller cleanly via drag gestures', () {
      final bundle = ConnectPuzzleGenerator.generateForDateKey(dateKey: '2026-12-22'); // 5x5 Medium
      final ctrl = ConnectGameController(puzzle: bundle.puzzle);

      for (final entry in bundle.solution.entries) {
        final path = entry.value;
        ctrl.startDragAt(path.first);
        for (int i = 1; i < path.length; i++) {
          ctrl.dragTo(path[i]);
        }
        ctrl.endDrag();
      }

      expect(ctrl.isSolved, isTrue);
      expect(ctrl.validateBoard().isComplete, isTrue);
    });
  });

  Future<void> pumpShort(WidgetTester tester, {int steps = 6}) async {
    for (int i = 0; i < steps; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  group('Navigation, Tutorial, One-Attempt Flow, Results & Leaderboards', () {
    testWidgets('Bottom nav shows Games instead of Profile and opens Profile via top-right icon', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final appState = AppState();
      appState.setStorageDirOverrideForTesting(tempDir);
      await tester.runAsync(() async {
        await appState.setUserProfile(
          name: 'NavUser',
          email: 'nav@example.com',
          uid: 'uid_nav',
          onboardingCompleted: true,
          emailVerificationPending: false,
        );
        await appState.completeAppTour();
      });

      final fakeBackend = _FakeConnectBackend(
        baseNowMs: DateTime.now().millisecondsSinceEpoch,
      );
      ConnectService.instance.testIdTokenProvider = ({bool forceRefresh = false}) async => 'tok';
      ConnectService.instance.testTransport =
          (action, body, tok) => fakeBackend.handle('uid_nav', action, body);

      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: MainShell()),
        ),
      );
      await pumpShort(tester);

      expect(find.byKey(const ValueKey('games_nav_tab')), findsOneWidget);
      expect(find.text('Games'), findsOneWidget);
      // Profile is no longer in the bottom navigation bar
      expect(find.text('Profile'), findsNothing);

      // Tap Games tab
      await tester.tap(find.byKey(const ValueKey('games_nav_tab')));
      await pumpShort(tester);
      expect(find.text('Spentee Games'), findsOneWidget);
      expect(find.text('Connect'), findsOneWidget);
      expect(find.text('Numix'), findsOneWidget);
      expect(find.text('Memora'), findsOneWidget);

      // Tap top-right Profile icon from Games tab -> opens ProfileScreen with Back button
      await tester.tap(
        find.byKey(const ValueKey('top_right_games_profile_button')),
      );
      await pumpShort(tester, steps: 10);
      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('profile_back_button')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('profile_back_button')));
      await pumpShort(tester, steps: 10);
      expect(find.byType(GamesScreen), findsOneWidget);
    });

    testWidgets('First-time tutorial persists per user and Connect one-attempt flow, resume & leaderboard work', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final backend = _FakeConnectBackend(baseNowMs: nowMs);
      String activeUid = 'uid_a';

      ConnectService.instance.testIdTokenProvider = ({bool forceRefresh = false}) async => 'tok';
      ConnectService.instance.testTransport =
          (action, body, tok) => backend.handle(activeUid, action, body);

      final appState = AppState();
      appState.setStorageDirOverrideForTesting(tempDir);
      await tester.runAsync(() async {
        await appState.setUserProfile(
          name: 'Alex',
          email: 'alex@example.com',
          uid: 'uid_a',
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

      // Shows 7-digit ID in Games hub
      expect(find.text('1234567'), findsOneWidget);

      // First launch opens How to Play tutorial
      await tester.tap(find.byKey(const ValueKey('games_connect_card')));
      await pumpShort(tester, steps: 10);
      expect(find.byType(ConnectTutorialScreen), findsOneWidget);
      expect(find.text('Play Daily Challenge'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('connect_tutorial_play_btn')));
      await pumpShort(tester, steps: 10);

      // Lands on ConnectIntroScreen (Daily Challenge)
      expect(find.byType(ConnectIntroScreen), findsOneWidget);
      expect(find.text('Start Game'), findsOneWidget);

      // Tap ? info button opens rules bottom sheet
      await tester.tap(find.byTooltip('How to Play'));
      await pumpShort(tester, steps: 10);
      expect(find.text('Connect Rules'), findsOneWidget);
      await tester.tap(find.text('Got It'));
      await pumpShort(tester, steps: 10);

      // Verify tutorial is skipped for uid_a on subsequent entry
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded).last);
      await pumpShort(tester, steps: 10);
      await tester.tap(find.byKey(const ValueKey('games_connect_card')));
      await pumpShort(tester, steps: 10);
      expect(find.byType(ConnectIntroScreen), findsOneWidget);
      expect(find.byType(ConnectTutorialScreen), findsNothing);

      // Separate user uid_b still sees tutorial cleanly (per-user isolation)
      expect(await ConnectService.instance.loadLocalTutorialCompleted('uid_b'), isFalse);

      // Start Official Daily Attempt
      await tester.tap(find.byKey(const ValueKey('connect_start_button')));
      await pumpShort(tester, steps: 10);
      expect(find.byType(ConnectPlayScreen), findsOneWidget);
      expect(backend.startCalls, 1);

      // Save a mid-game draft and navigate back (simulating leaving midway)
      await ConnectService.instance.saveDraft(
        uid: 'uid_a',
        dateKey: '2026-12-21',
        paths: {
          1: [const GridPoint(0, 0)],
        },
      );
      await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded).last);
      await pumpShort(tester, steps: 10);

      // Reopening Connect offers "Resume Challenge" (does NOT start a 2nd attempt)
      await tester.tap(find.byKey(const ValueKey('games_connect_card')));
      await pumpShort(tester, steps: 10);
      expect(find.textContaining('Resume Challenge'), findsOneWidget);

      // Solve the active puzzle cleanly and verify Result screen
      final solved = backend.solutionsByDate['2026-12-21']!;
      await ConnectService.instance.submitAttempt(
        uid: 'uid_a',
        displayName: 'Alex',
        dateKey: '2026-12-21',
        paths: solved,
      );

      final refreshedState = await ConnectService.instance.getDailyState(
        uid: 'uid_a',
        displayName: 'Alex',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ConnectResultScreen(
            uid: 'uid_a',
            displayName: 'Alex',
            dailyState: refreshedState,
            result: refreshedState.result!,
          ),
        ),
      );
      await pumpShort(tester);

      expect(find.text('Daily Challenge Complete!'), findsOneWidget);
      expect(find.text('Your Time'), findsOneWidget);
      expect(find.text('00:42'), findsWidgets);
      expect(find.text('Global Rank'), findsOneWidget);
      expect(find.text('#3 / 3'), findsOneWidget);
      expect(find.text('Share Result'), findsOneWidget);
      expect(find.text('View Leaderboard'), findsOneWidget);
      // Strictly no Play Again button on official daily result
      expect(find.text('Play Again'), findsNothing);

      // Open Leaderboard & add Rohan by 7-digit ID
      await tester.tap(find.byKey(const ValueKey('connect_view_leaderboard_btn')));
      await pumpShort(tester, steps: 10);
      expect(find.byType(ConnectLeaderboardScreen), findsOneWidget);
      expect(find.text('Rohan'), findsOneWidget);
      expect(find.text('Meera'), findsOneWidget);
      expect(find.text('Alex (You)'), findsOneWidget);

      // Add Rohan (7654321) as friend
      await tester.tap(find.byTooltip('Add Friend'));
      await pumpShort(tester, steps: 10);
      await tester.enterText(
        find.byKey(const ValueKey('friend_id_input')),
        '7654321',
      );
      await tester.tap(find.byKey(const ValueKey('friend_lookup_btn')));
      await pumpShort(tester, steps: 10);
      await tester.tap(find.byKey(const ValueKey('send_friend_request_btn')));
      await pumpShort(tester, steps: 10);

      // Switch to Friends tab -> preserves Rohan #1 & Alex #3 (excludes Meera!)
      await tester.tap(find.text('Friends'));
      await pumpShort(tester, steps: 10);
      expect(find.text('Rohan'), findsOneWidget);
      expect(find.text('Alex (You)'), findsOneWidget);
      expect(find.text('Meera'), findsNothing);
    });

    testWidgets('Debug-only Local Dev Preview respects release & auth guards and clearly labels local test results', (tester) async {
      // 1. Release builds strictly forbid local preview mode
      expect(ConnectService.canEnableLocalPreview(isRelease: true), isFalse);
      final allowedInRelease = await ConnectService.instance.enableLocalPreviewMode(
        uid: 'uid_dev',
        isRelease: true,
      );
      expect(allowedInRelease, isFalse);
      expect(ConnectService.instance.isLocalPreviewActive, isFalse);

      // 2. Does not bypass Firebase authentication check
      ConnectService.instance.testIdTokenProvider = ({bool forceRefresh = false}) async => null;
      await expectLater(
        () => ConnectService.instance.enableLocalPreviewMode(uid: 'uid_dev'),
        throwsA(isA<ConnectApiException>()),
      );
      expect(ConnectService.instance.isLocalPreviewActive, isFalse);

      // 3. With valid auth in debug mode, undeployed HTTP 404 shows Dev Preview CTA and completes locally
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        ConnectService.instance.resetLocalPreviewForTesting();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      ConnectService.instance.testIdTokenProvider = ({bool forceRefresh = false}) async => 'valid_dev_token';
      // First call simulates undeployed Cloud Function (404)
      ConnectService.instance.testTransport = (action, body, tok) async {
        throw const ConnectApiException(
          code: 'function_not_deployed',
          message: 'Connect Cloud Function is not deployed yet (HTTP 404).',
          statusCode: 404,
        );
      };

      final appState = AppState();
      appState.setStorageDirOverrideForTesting(tempDir);
      await tester.runAsync(() async {
        await appState.setUserProfile(
          name: 'DevTester',
          email: 'dev@spentee.test',
          uid: 'uid_dev',
          onboardingCompleted: true,
          emailVerificationPending: false,
        );
        await appState.completeAppTour();
        await ConnectService.instance.saveLocalTutorialCompleted('uid_dev', true);
      });

      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: GamesScreen()),
        ),
      );
      await pumpShort(tester);

      expect(
        find.text('Connect Cloud Function is not deployed yet (HTTP 404).'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('games_dev_preview_btn')), findsOneWidget);

      // Switch off mock transport once user activates real debug-only local preview path
      ConnectService.instance.testTransport = null;
      await tester.tap(find.byKey(const ValueKey('games_dev_preview_btn')));
      await pumpShort(tester, steps: 10);

      expect(ConnectService.instance.isLocalPreviewActive, isTrue);
      expect(find.byKey(const ValueKey('games_dev_preview_banner')), findsOneWidget);

      // Open Connect -> Intro -> Start Game
      await tester.tap(find.byKey(const ValueKey('games_connect_card')));
      await pumpShort(tester, steps: 10);
      expect(find.byType(ConnectIntroScreen), findsOneWidget);
      expect(find.text('DEV PREVIEW • LOCAL TEST PUZZLE'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('connect_start_button')));
      await pumpShort(tester, steps: 10);
      expect(find.byType(ConnectPlayScreen), findsOneWidget);
      expect(find.textContaining('DEV PREVIEW'), findsOneWidget);

      // Solve locally generated puzzle and submit -> displays clear Local Test Result
      final daily = await ConnectService.instance.getDailyState(
        uid: 'uid_dev',
        displayName: 'DevTester',
      );
      final solvedBundle = ConnectPuzzleGenerator.generateForDateKey(
        dateKey: daily.puzzle.dateKey,
      );
      final localResult = await ConnectService.instance.submitAttempt(
        uid: 'uid_dev',
        displayName: 'DevTester',
        dateKey: daily.puzzle.dateKey,
        paths: solvedBundle.solution,
      );
      expect(localResult.isLocalPreview, isTrue);

      final postState = await ConnectService.instance.getDailyState(
        uid: 'uid_dev',
        displayName: 'DevTester',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ConnectResultScreen(
            uid: 'uid_dev',
            displayName: 'DevTester',
            dailyState: postState,
            result: localResult,
          ),
        ),
      );
      await pumpShort(tester);
      expect(find.text('Local Test Result (Dev Preview)'), findsOneWidget);
      expect(find.text('Local Test'), findsNWidgets(2));
    });

    testWidgets(
      'Games dashboard banner state: preview hides HTTP 404, exit clears stale 404 & restores backend, and all 3 games stay consistent',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          ConnectService.instance.resetLocalPreviewForTesting();
          NumixService.instance.resetForTesting();
          MemoraService.instance.resetForTesting();
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        NumixService.instance.testStorageDirOverride = tempDir;
        MemoraService.instance.testStorageDirOverride = tempDir;

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final fakeBackend = _FakeConnectBackend(baseNowMs: nowMs);
        bool simulate404 = true;

        ConnectService.instance.testIdTokenProvider =
            ({bool forceRefresh = false}) async => 'valid_dev_token';
        NumixService.instance.testIdTokenProvider =
            ({bool forceRefresh = false}) async => 'valid_dev_token';
        MemoraService.instance.testIdTokenProvider =
            ({bool forceRefresh = false}) async => 'valid_dev_token';

        Future<Map<String, dynamic>> liveOr404Transport(
          String action,
          Map<String, dynamic> body,
          String? tok,
        ) async {
          if (simulate404) {
            throw const ConnectApiException(
              code: 'function_not_deployed',
              message: 'Connect Cloud Function is not deployed yet (HTTP 404).',
              statusCode: 404,
            );
          }
          return fakeBackend.handle('uid_banner', action, body);
        }

        ConnectService.instance.testTransport = liveOr404Transport;

        final appState = AppState();
        appState.setStorageDirOverrideForTesting(tempDir);
        await tester.runAsync(() async {
          await appState.setUserProfile(
            name: 'BannerTester',
            email: 'banner@spentee.test',
            uid: 'uid_banner',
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
        await pumpShort(tester, steps: 8);

        // 1. Preview inactive + HTTP 404 -> connection warning visible, no DEV PREVIEW banner
        expect(find.byKey(const ValueKey('games_connection_error_banner')), findsOneWidget);
        expect(find.text('Connect Cloud Function is not deployed yet (HTTP 404).'), findsOneWidget);
        expect(find.byKey(const ValueKey('games_dev_preview_banner')), findsNothing);

        // 2. Activate Local Dev Preview -> only yellow DEV PREVIEW banner shows; HTTP 404 banner is hidden
        ConnectService.instance.testTransport = null;
        await tester.tap(find.byKey(const ValueKey('games_dev_preview_btn')));
        await pumpShort(tester, steps: 10);

        expect(find.byKey(const ValueKey('games_dev_preview_banner')), findsOneWidget);
        expect(find.byKey(const ValueKey('games_connection_error_banner')), findsNothing);
        expect(find.text('Connect Cloud Function is not deployed yet (HTTP 404).'), findsNothing);
        expect(ConnectService.instance.isLocalPreviewActive, isTrue);
        expect(NumixService.instance.isLocalPreviewActive, isTrue);
        expect(MemoraService.instance.isLocalPreviewActive, isTrue);
        expect(find.byKey(const ValueKey('games_connect_card')), findsOneWidget);
        expect(find.byKey(const ValueKey('games_numix_card')), findsOneWidget);
        expect(find.byKey(const ValueKey('games_memora_card')), findsOneWidget);

        // Verify all 3 preview services produce valid daily state
        final cDaily = await ConnectService.instance.getDailyState(
          uid: 'uid_banner',
          displayName: 'BannerTester',
        );
        final nDaily = await NumixService.instance.getDailyState(
          uid: 'uid_banner',
          displayName: 'BannerTester',
        );
        final mDaily = await MemoraService.instance.getDailyState(
          uid: 'uid_banner',
          displayName: 'BannerTester',
        );
        expect(cDaily.isLocalPreview, isTrue);
        expect(nDaily.isLocalPreview, isTrue);
        expect(mDaily.isLocalPreview, isTrue);

        // 3. Exit preview when backend succeeds -> yellow banner disappears, NO stale 404 banner!
        simulate404 = false;
        ConnectService.instance.testTransport = liveOr404Transport;
        await tester.tap(find.byKey(const ValueKey('games_dev_preview_exit_btn')));
        await pumpShort(tester, steps: 10);

        expect(ConnectService.instance.isLocalPreviewActive, isFalse);
        expect(NumixService.instance.isLocalPreviewActive, isFalse);
        expect(MemoraService.instance.isLocalPreviewActive, isFalse);
        expect(find.byKey(const ValueKey('games_dev_preview_banner')), findsNothing);
        expect(find.byKey(const ValueKey('games_connection_error_banner')), findsNothing);
        expect(find.text('Connect Cloud Function is not deployed yet (HTTP 404).'), findsNothing);

        // 4. Enter preview again cleanly -> then exit when a NEW backend failure occurs -> Retry works
        ConnectService.instance.testTransport = null;
        await ConnectService.instance.enableLocalPreviewMode(uid: 'uid_banner');
        await NumixService.instance.enableLocalPreviewMode(uid: 'uid_banner');
        await MemoraService.instance.enableLocalPreviewMode(uid: 'uid_banner');
        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: GamesScreen()),
          ),
        );
        await pumpShort(tester, steps: 8);
        expect(find.byKey(const ValueKey('games_dev_preview_banner')), findsOneWidget);
        expect(find.byKey(const ValueKey('games_connection_error_banner')), findsNothing);

        simulate404 = true;
        ConnectService.instance.testTransport = liveOr404Transport;
        await tester.tap(find.byKey(const ValueKey('games_dev_preview_exit_btn')));
        // Immediately on Exit (before async failure), no stale error is shown
        await tester.pump();
        expect(find.byKey(const ValueKey('games_dev_preview_banner')), findsNothing);
        // After new backend failure completes -> warning appears with Retry button
        await pumpShort(tester, steps: 8);
        expect(find.byKey(const ValueKey('games_connection_error_banner')), findsOneWidget);
        expect(find.byKey(const ValueKey('games_connection_retry_btn')), findsOneWidget);

        // Tapping Retry after backend recovers clears the error banner
        simulate404 = false;
        await tester.tap(find.byKey(const ValueKey('games_connection_retry_btn')));
        await pumpShort(tester, steps: 8);
        expect(find.byKey(const ValueKey('games_connection_error_banner')), findsNothing);
      },
    );

    testWidgets(
      'Connect count-up timer formats MM:SS and HH:MM:SS, has no timeout, and records final time only after completion',
      (tester) async {
        expect(ConnectSchedule.formatDurationClock(0), '00:00');
        expect(ConnectSchedule.formatDurationClock(165000), '02:45');
        expect(ConnectSchedule.formatDurationClock(3665000), '01:01:05');

        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          ConnectService.instance.resetLocalPreviewForTesting();
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        DateTime fakeNow = DateTime.utc(2026, 12, 21, 6, 30, 0);
        ConnectService.instance.testClock = () => fakeNow;
        ConnectService.instance.testIdTokenProvider =
            ({bool forceRefresh = false}) async => 'valid_tok';
        await ConnectService.instance.enableLocalPreviewMode(uid: 'u_timer_c');

        final attempt = await ConnectService.instance.startAttempt(
          uid: 'u_timer_c',
          displayName: 'TimerUser',
        );
        final daily = await ConnectService.instance.getDailyState(
          uid: 'u_timer_c',
          displayName: 'TimerUser',
        );

        // Before completion, no final result or completion time is recorded
        expect(attempt.isInProgress, isTrue);
        expect(attempt.completionTimeMs, 0);
        expect(daily.result, isNull);

        await tester.pumpWidget(
          MaterialApp(
            home: ConnectPlayScreen(
              uid: 'u_timer_c',
              displayName: 'TimerUser',
              dailyState: daily,
              attempt: attempt,
            ),
          ),
        );
        await pumpShort(tester, steps: 2);
        expect(find.text('00:00'), findsOneWidget);

        // Count up past 1 hour: timer does not time out and preserves startedAtMs
        fakeNow = fakeNow.add(const Duration(seconds: 3));
        await tester.pump(const Duration(seconds: 3));
        expect(find.text('00:03'), findsOneWidget);

        fakeNow = fakeNow.add(const Duration(minutes: 62, seconds: 2));
        final bundle = ConnectPuzzleGenerator.generateForDateKey(
          dateKey: daily.puzzle.dateKey,
        );
        final result = await ConnectService.instance.submitAttempt(
          uid: 'u_timer_c',
          displayName: 'TimerUser',
          dateKey: daily.puzzle.dateKey,
          paths: bundle.solution,
        );
        expect(result.completionTimeMs, const Duration(minutes: 62, seconds: 5).inMilliseconds);
      },
    );
  });
}
