import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/screens/connect/connect_leaderboard_screen.dart';
import 'package:spentee/screens/memora/memora_leaderboard_screen.dart';
import 'package:spentee/screens/numix/numix_leaderboard_screen.dart';
import 'package:spentee/services/connect_service.dart';
import 'package:spentee/services/memora_service.dart';
import 'package:spentee/services/numix_service.dart';

class _InMemoryGameLikeBackend {
  final String dateKey = '2026-12-22';
  final Map<String, Map<String, dynamic>> _entriesByKey = {};
  final Map<String, Set<String>> _likesByResultKey = {};

  _InMemoryGameLikeBackend() {
    _seedGame('connect');
    _seedGame('numix');
    _seedGame('memora');
  }

  void _seedGame(String game) {
    _entriesByKey['${game}_u_me'] = {
      'uid': 'u_me',
      'displayName': 'Alice',
      'avatarInitial': 'A',
      'spenteeId': '1000001',
      'globalRank': 3,
      'completionTimeMs': 35000,
      if (game == 'numix') ...{'correctCount': 4, 'totalQuestions': 6},
      if (game == 'memora') ...{'movesCount': 14, 'matchedPairsCount': 6},
    };
    _entriesByKey['${game}_u_friend'] = {
      'uid': 'u_friend',
      'displayName': 'Bob',
      'avatarInitial': 'B',
      'spenteeId': '1000002',
      'globalRank': 2,
      'completionTimeMs': 24000,
      if (game == 'numix') ...{'correctCount': 6, 'totalQuestions': 6},
      if (game == 'memora') ...{'movesCount': 10, 'matchedPairsCount': 6},
    };
    _entriesByKey['${game}_u_stranger'] = {
      'uid': 'u_stranger',
      'displayName': 'Stranger',
      'avatarInitial': 'S',
      'spenteeId': '1000009',
      'globalRank': 1,
      'completionTimeMs': 18000,
      if (game == 'numix') ...{'correctCount': 6, 'totalQuestions': 6},
      if (game == 'memora') ...{'movesCount': 8, 'matchedPairsCount': 6},
    };
    _likesByResultKey['${game}_${dateKey}_u_friend'] = <String>{};
    _likesByResultKey['${game}_${dateKey}_u_me'] = <String>{};
  }

  void seedExternalFriendLike(String game, String targetUid, String likerUid) {
    final key = '${game}_${dateKey}_$targetUid';
    _likesByResultKey.putIfAbsent(key, () => <String>{}).add(likerUid);
  }

  Future<Map<String, dynamic>> handle(
    String game,
    String viewerUid,
    String action,
    Map<String, dynamic> body,
  ) async {
    if (action == 'listFriends') {
      return {
        'friends': [
          {
            'uid': 'u_friend',
            'spenteeId': '1000002',
            'displayName': 'Bob',
            'avatarInitial': 'B',
          },
        ],
        'incomingRequests': const [],
        'outgoingRequests': const [],
      };
    }

    if (action == 'getLeaderboards') {
      final stranger = Map<String, dynamic>.from(_entriesByKey['${game}_u_stranger']!);
      final friendRaw = Map<String, dynamic>.from(_entriesByKey['${game}_u_friend']!);
      final meRaw = Map<String, dynamic>.from(_entriesByKey['${game}_u_me']!);

      // Global entries must contain zero Like metadata
      final globalEntries = [
        stranger,
        {...friendRaw, 'isCurrentUser': viewerUid == 'u_friend'},
        {...meRaw, 'isCurrentUser': viewerUid == 'u_me'},
      ];

      Map<String, dynamic> enrichFriend(Map<String, dynamic> raw) {
        final targetUid = raw['uid'].toString();
        final resultId = '${game}_${dateKey}_$targetUid';
        final likers = _likesByResultKey[resultId] ?? const <String>{};
        final isMe = targetUid == viewerUid;
        return {
          ...raw,
          'resultId': resultId,
          'likeCount': likers.length,
          'likedByCurrentUser': !isMe && likers.contains(viewerUid),
          'isCurrentUser': isMe,
        };
      }

      return {
        'dateKey': dateKey,
        'globalEntries': globalEntries,
        'friendEntries': [enrichFriend(friendRaw), enrichFriend(meRaw)],
        'currentUserGlobalEntry': {...meRaw, 'isCurrentUser': true},
        'friendsRank': 2,
        'totalPlayers': 3,
        'personalHistory': const [],
      };
    }

    if (action == 'toggleResultLike' || action == 'likeResult' || action == 'unlikeResult') {
      final targetUid = (body['targetUid'] ?? '').toString();
      if (targetUid == viewerUid) {
        throw const ConnectApiException(
          code: 'self_like_not_allowed',
          message: 'You cannot like your own result.',
          statusCode: 400,
        );
      }
      if (targetUid != 'u_friend') {
        throw const ConnectApiException(
          code: 'not_friends',
          message: 'You can only like friends results.',
          statusCode: 403,
        );
      }
      final resultId = '${game}_${dateKey}_$targetUid';
      final likers = _likesByResultKey.putIfAbsent(resultId, () => <String>{});
      final wantLike = body['liked'] == null
          ? !likers.contains(viewerUid)
          : body['liked'] == true;
      if (wantLike) {
        if (likers.contains(viewerUid)) {
          throw const ConnectApiException(
            code: 'already_liked',
            message: 'You have already liked this result.',
            statusCode: 409,
          );
        }
        likers.add(viewerUid);
      } else {
        likers.remove(viewerUid);
      }
      return {
        'resultId': resultId,
        'game': game,
        'dateKey': dateKey,
        'targetUid': targetUid,
        'likeCount': likers.length,
        'likedByCurrentUser': likers.contains(viewerUid),
      };
    }

    return {};
  }
}

Future<void> _pumpSettled(WidgetTester tester) async {
  await tester.pump();
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('Friends Leaderboard Likes across Connect, Numix & Memora', () {
    late _InMemoryGameLikeBackend backend;

    setUp(() {
      backend = _InMemoryGameLikeBackend();
      ConnectService.instance.resetLocalPreviewForTesting();
      NumixService.instance.resetForTesting();
      MemoraService.instance.resetForTesting();

      ConnectService.instance.testIdTokenProvider =
          ({bool forceRefresh = false}) async => 'valid_tok';
      NumixService.instance.testIdTokenProvider =
          ({bool forceRefresh = false}) async => 'valid_tok';
      MemoraService.instance.testIdTokenProvider =
          ({bool forceRefresh = false}) async => 'valid_tok';

      ConnectService.instance.testTransport = (action, body, token) =>
          backend.handle('connect', 'u_me', action, body);
      NumixService.instance.testTransport = (action, body, token) =>
          backend.handle('numix', 'u_me', action, body);
      MemoraService.instance.testTransport = (action, body, token) =>
          backend.handle('memora', 'u_me', action, body);
    });

    tearDown(() {
      ConnectService.instance.testTransport = null;
      ConnectService.instance.testIdTokenProvider = null;
      ConnectService.instance.resetLocalPreviewForTesting();
      NumixService.instance.resetForTesting();
      MemoraService.instance.resetForTesting();
    });

    testWidgets(
      'Connect: Global tab hides Likes, Friends tab likes/unlikes Bob, forbids self-like, and syncs across devices',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: ConnectLeaderboardScreen(
              uid: 'u_me',
              displayName: 'Alice',
              dateKey: '2026-12-22',
              spenteeId: '1000001',
            ),
          ),
        );
        await _pumpSettled(tester);

        // Global tab shows rankings with ZERO Like icons or buttons
        expect(find.text('Stranger'), findsOneWidget);
        expect(find.byIcon(Icons.thumb_up_alt_outlined), findsNothing);
        expect(find.byIcon(Icons.thumb_up_alt_rounded), findsNothing);
        expect(find.byKey(const ValueKey('like_btn_u_friend')), findsNothing);

        // Switch to Friends tab
        await tester.tap(find.text('Friends'));
        await _pumpSettled(tester);

        expect(find.text('Bob'), findsOneWidget);
        expect(find.text('Alice (You)'), findsOneWidget);
        expect(find.byKey(const ValueKey('like_btn_u_friend')), findsOneWidget);
        expect(find.byKey(const ValueKey('like_btn_u_me')), findsNothing);
        expect(find.text('0'), findsOneWidget);

        // Tap Like on Bob -> immediate UI update + persisted on backend
        await tester.tap(find.byKey(const ValueKey('like_btn_u_friend')));
        await _pumpSettled(tester);

        expect(find.byIcon(Icons.thumb_up_alt_rounded), findsOneWidget);
        expect(find.text('1'), findsOneWidget);

        // Simulate second friend also liking Bob from another device
        backend.seedExternalFriendLike('connect', 'u_friend', 'u_carol');

        // Re-open ConnectLeaderboardScreen on Device 2 -> synchronized count 2 & liked state!
        await tester.pumpWidget(
          const MaterialApp(
            home: ConnectLeaderboardScreen(
              key: ValueKey('device_2_leaderboard'),
              uid: 'u_me',
              displayName: 'Alice',
              dateKey: '2026-12-22',
              spenteeId: '1000001',
              initialTab: 1,
            ),
          ),
        );
        await _pumpSettled(tester);

        expect(find.byIcon(Icons.thumb_up_alt_rounded), findsOneWidget);
        expect(find.text('2'), findsOneWidget);

        // Tap again to remove Alice's Like -> count drops to 1
        await tester.tap(find.byKey(const ValueKey('like_btn_u_friend')));
        await _pumpSettled(tester);

        expect(find.byIcon(Icons.thumb_up_alt_outlined), findsOneWidget);
        expect(find.text('1'), findsOneWidget);

        // Service blocks self-like before hitting network
        await expectLater(
          () => ConnectService.instance.toggleFriendResultLike(
            uid: 'u_me',
            targetUid: 'u_me',
            dateKey: '2026-12-22',
            liked: true,
          ),
          throwsA(
            isA<ConnectApiException>().having(
              (e) => e.code,
              'code',
              'self_like_not_allowed',
            ),
          ),
        );
      },
    );

    testWidgets(
      'Numix: Global tab has no Likes; Friends tab keeps score ranking, likes/unlikes Bob, and reconciles duplicate race',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: NumixLeaderboardScreen(
              uid: 'u_me',
              displayName: 'Alice',
              dateKey: '2026-12-22',
            ),
          ),
        );
        await _pumpSettled(tester);

        expect(find.text('6/6 correct'), findsNWidgets(2));
        expect(find.byKey(const ValueKey('like_btn_u_friend')), findsNothing);

        await tester.tap(find.text('Friends'));
        await _pumpSettled(tester);

        expect(find.byKey(const ValueKey('like_btn_u_friend')), findsOneWidget);
        expect(find.byKey(const ValueKey('like_btn_u_me')), findsNothing);

        // Verify ranking order stays intact (Bob #2 above Alice #3)
        final bobY = tester.getTopLeft(find.text('Bob')).dy;
        final aliceY = tester.getTopLeft(find.text('Alice (You)')).dy;
        expect(bobY, lessThan(aliceY));

        // Like Bob, then unlike Bob
        await tester.tap(find.byKey(const ValueKey('like_btn_u_friend')));
        await _pumpSettled(tester);
        expect(find.byIcon(Icons.thumb_up_alt_rounded), findsOneWidget);
        expect(find.text('1'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('like_btn_u_friend')));
        await _pumpSettled(tester);
        expect(find.byIcon(Icons.thumb_up_alt_outlined), findsOneWidget);
        expect(find.text('0'), findsOneWidget);

        // Even if Device A already liked Bob before Device B renders, tapping reconciles cleanly without duplicate
        backend.seedExternalFriendLike('numix', 'u_friend', 'u_me');
        await tester.tap(find.byKey(const ValueKey('like_btn_u_friend')));
        await _pumpSettled(tester);
        expect(find.byIcon(Icons.thumb_up_alt_rounded), findsOneWidget);
        expect(find.text('1'), findsOneWidget);
      },
    );

    testWidgets(
      'Memora: Global tab has no Likes; Friends tab likes/unlikes Bob and displays read-only received count on self',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Bob liked Alice's Memora result
        backend.seedExternalFriendLike('memora', 'u_me', 'u_friend');

        await tester.pumpWidget(
          const MaterialApp(
            home: MemoraLeaderboardScreen(
              uid: 'u_me',
              displayName: 'Alice',
              dateKey: '2026-12-22',
            ),
          ),
        );
        await _pumpSettled(tester);

        expect(find.byKey(const ValueKey('like_btn_u_friend')), findsNothing);
        expect(find.byKey(const ValueKey('like_received_u_me')), findsNothing);

        await tester.tap(find.text('Friends'));
        await _pumpSettled(tester);

        // Friend row has interactive Like button; own row shows read-only received count (not tappable)
        expect(find.byKey(const ValueKey('like_btn_u_friend')), findsOneWidget);
        expect(find.byKey(const ValueKey('like_btn_u_me')), findsNothing);
        expect(find.byKey(const ValueKey('like_received_u_me')), findsOneWidget);

        // Like Bob -> count 1
        await tester.tap(find.byKey(const ValueKey('like_btn_u_friend')));
        await _pumpSettled(tester);
        expect(find.byIcon(Icons.thumb_up_alt_rounded), findsOneWidget);

        // Tap own read-only badge -> nothing changes (cannot like self)
        await tester.tap(find.byKey(const ValueKey('like_received_u_me')));
        await _pumpSettled(tester);
        expect(find.byKey(const ValueKey('like_btn_u_me')), findsNothing);

        // Unlike Bob -> count drops back to 0
        await tester.tap(find.byKey(const ValueKey('like_btn_u_friend')));
        await _pumpSettled(tester);
        expect(find.byIcon(Icons.thumb_up_alt_rounded), findsNothing);
      },
    );
  });
}
