import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' hide AppState;
import 'package:spentee/games/connect/connect_models.dart';
import 'package:spentee/screens/connect/connect_intro_screen.dart';
import 'package:spentee/screens/games_screen.dart';
import 'package:spentee/screens/memora/memora_intro_screen.dart';
import 'package:spentee/screens/numix/numix_intro_screen.dart';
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

Future<void> _pumpShort(WidgetTester tester, {int steps = 8}) async {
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
    tempDir = await Directory.systemTemp.createTemp('spentee_rollover_test_');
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

  test('ConnectSchedule flips cleanly at exact 12:00 PM IST (11:59 vs 12:00 vs 12:01)', () {
    final t1159 = DateTime.utc(2026, 12, 21, 6, 29, 0); // 11:59 AM IST
    final t115959 = DateTime.utc(2026, 12, 21, 6, 29, 59); // 11:59:59 AM IST
    final t1200 = DateTime.utc(2026, 12, 21, 6, 30, 0); // 12:00:00 PM IST
    final t1201 = DateTime.utc(2026, 12, 21, 6, 31, 0); // 12:01:00 PM IST

    expect(ConnectSchedule.activeDateKeyAt(t1159), '2026-12-20');
    expect(ConnectSchedule.activeDateKeyAt(t115959), '2026-12-20');
    expect(ConnectSchedule.activeDateKeyAt(t1200), '2026-12-21');
    expect(ConnectSchedule.activeDateKeyAt(t1201), '2026-12-21');

    expect(ConnectSchedule.nextPublishUtc(t1159), t1200);
    expect(ConnectSchedule.nextPublishUtc(t1200), DateTime.utc(2026, 12, 22, 6, 30, 0));
    expect(ConnectSchedule.nextPublishUtc(t1201), DateTime.utc(2026, 12, 22, 6, 30, 0));
  });

  test(
    'Local Dev Preview generates new daily puzzles across 11:59 AM -> 12:00 PM -> 12:01 PM IST while preserving unfinished attempts for original dateKey',
    () async {
      DateTime fakeNow = DateTime.utc(2026, 12, 21, 6, 29, 0); // 11:59 AM IST
      DateTime clock() => fakeNow;

      ConnectService.instance.testClock = clock;
      NumixService.instance.testClock = clock;
      MemoraService.instance.testClock = clock;

      ConnectService.instance.testIdTokenProvider = ({bool forceRefresh = false}) async => 'tok';
      NumixService.instance.testIdTokenProvider = ({bool forceRefresh = false}) async => 'tok';
      MemoraService.instance.testIdTokenProvider = ({bool forceRefresh = false}) async => 'tok';

      await ConnectService.instance.enableLocalPreviewMode(uid: 'u_roll');
      await NumixService.instance.enableLocalPreviewMode(uid: 'u_roll');
      await MemoraService.instance.enableLocalPreviewMode(uid: 'u_roll');

      // 11:59 AM IST -> Active day is 2026-12-20 (Sunday Medium)
      final c1159 = await ConnectService.instance.getDailyState(uid: 'u_roll', displayName: 'Alex');
      final n1159 = await NumixService.instance.getDailyState(uid: 'u_roll', displayName: 'Alex');
      final m1159 = await MemoraService.instance.getDailyState(uid: 'u_roll', displayName: 'Alex');

      expect(c1159.puzzle.dateKey, '2026-12-20');
      expect(n1159.challenge.dateKey, '2026-12-20');
      expect(m1159.challenge.dateKey, '2026-12-20');

      // Start unfinished attempts across all 3 games at 11:59 AM IST
      await ConnectService.instance.startAttempt(uid: 'u_roll', displayName: 'Alex');
      await ConnectService.instance.saveDraft(
        uid: 'u_roll',
        dateKey: '2026-12-20',
        paths: {
          1: [c1159.puzzle.pairs.first.start, const GridPoint(0, 1)],
        },
      );

      await NumixService.instance.startAttempt(uid: 'u_roll', displayName: 'Alex');
      await NumixService.instance.submitAnswer(
        displayName: 'Alex',
        dateKey: '2026-12-20',
        questionId: n1159.challenge.questions.first.id,
        chosenOption: n1159.challenge.questions.first.options.first,
      );

      final mStart = await MemoraService.instance.startAttempt(uid: 'u_roll', displayName: 'Alex');
      final matchIdx = mStart.cards.indexWhere(
        (c) => c.index > 0 && c.symbolId == mStart.cards[0].symbolId,
      );
      await MemoraService.instance.saveDraft(
        dateKey: '2026-12-20',
        matchedPairs: [
          [0, matchIdx],
        ],
        movesCount: 1,
      );

      // Roll forward to 12:00:00 PM IST (2026-12-21 Monday Easy)
      fakeNow = DateTime.utc(2026, 12, 21, 6, 30, 0);
      final c1200 = await ConnectService.instance.getDailyState(uid: 'u_roll', displayName: 'Alex');
      final n1200 = await NumixService.instance.getDailyState(uid: 'u_roll', displayName: 'Alex');
      final m1200 = await MemoraService.instance.getDailyState(uid: 'u_roll', displayName: 'Alex');

      expect(c1200.puzzle.dateKey, '2026-12-21');
      expect(n1200.challenge.dateKey, '2026-12-21');
      expect(m1200.challenge.dateKey, '2026-12-21');
      expect(c1200.puzzle.signatureHash, isNot(c1159.puzzle.signatureHash));
      expect(n1200.challenge.signatureHash, isNot(n1159.challenge.signatureHash));
      expect(m1200.challenge.signatureHash, isNot(m1159.challenge.signatureHash));

      // New day opens fresh (`not_started`) with clean draft state
      expect(c1200.attempt.status, 'not_started');
      expect(c1200.attempt.draftPaths, isEmpty);
      expect(n1200.attempt.status, 'not_started');
      expect(n1200.attempt.currentIndex, 0);
      expect(m1200.attempt.status, 'not_started');
      expect(m1200.attempt.matchedPairs, isEmpty);

      // Roll to 12:01 PM IST -> stays on 2026-12-21 with identical puzzle
      fakeNow = DateTime.utc(2026, 12, 21, 6, 31, 0);
      final c1201 = await ConnectService.instance.getDailyState(uid: 'u_roll', displayName: 'Alex');
      expect(c1201.puzzle.dateKey, '2026-12-21');
      expect(c1201.puzzle.signatureHash, c1200.puzzle.signatureHash);

      // Saving a new draft on 2026-12-21 does NOT erase 2026-12-20's unfinished draft
      await ConnectService.instance.startAttempt(uid: 'u_roll', displayName: 'Alex');
      await ConnectService.instance.saveDraft(
        uid: 'u_roll',
        dateKey: '2026-12-21',
        paths: {
          1: [c1201.puzzle.pairs.first.start],
        },
      );

      final preservedConnect = ConnectService.instance.getPreviewAttemptForTesting('u_roll', '2026-12-20');
      final preservedDiskDraft = await ConnectService.instance.loadLocalDraftPaths('u_roll', '2026-12-20');
      final preservedNumix = NumixService.instance.getPreviewAttemptForTesting('u_roll', '2026-12-20');
      final preservedMemora = MemoraService.instance.getPreviewAttemptForTesting('u_roll', '2026-12-20');

      expect(preservedConnect?.isInProgress, isTrue);
      expect(preservedConnect?.draftPaths[1]?.length, 2);
      expect(preservedDiskDraft[1]?.length, 2);
      expect(preservedNumix?.isInProgress, isTrue);
      expect(preservedNumix?.currentIndex, 1);
      expect(preservedMemora?.isInProgress, isTrue);
      expect(preservedMemora?.matchedPairs.length, 1);
    },
  );

  testWidgets(
    'GamesScreen countdown auto-refreshes all 3 games at 12:00 PM IST and Intro screens ignore stale initialDailyState',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // Start at 11:59:58 AM IST -> 2 seconds left until rollover!
      DateTime fakeNow = DateTime.utc(2026, 12, 21, 6, 29, 58);
      DateTime clock() => fakeNow;

      ConnectService.instance.testClock = clock;
      NumixService.instance.testClock = clock;
      MemoraService.instance.testClock = clock;

      ConnectService.instance.testIdTokenProvider = ({bool forceRefresh = false}) async => 'tok';
      NumixService.instance.testIdTokenProvider = ({bool forceRefresh = false}) async => 'tok';
      MemoraService.instance.testIdTokenProvider = ({bool forceRefresh = false}) async => 'tok';

      await ConnectService.instance.enableLocalPreviewMode(uid: 'u_ui_roll');
      await NumixService.instance.enableLocalPreviewMode(uid: 'u_ui_roll');
      await MemoraService.instance.enableLocalPreviewMode(uid: 'u_ui_roll');

      final appState = AppState();
      appState.setStorageDirOverrideForTesting(tempDir);
      await tester.runAsync(() async {
        await appState.setUserProfile(
          name: 'RollUser',
          email: 'roll@spentee.test',
          uid: 'u_ui_roll',
          onboardingCompleted: true,
          emailVerificationPending: false,
        );
        await appState.completeAppTour();
        await ConnectService.instance.saveLocalTutorialCompleted('u_ui_roll', true);
        await NumixService.instance.saveLocalTutorialCompleted('u_ui_roll', true);
        await MemoraService.instance.saveLocalTutorialCompleted('u_ui_roll', true);
      });

      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: GamesScreen()),
        ),
      );
      await _pumpShort(tester, steps: 10);

      // Before 12:00 PM IST: Sunday (2026-12-20 -> Medium 5x5 / Medium / 4x4)
      expect(find.text('Daily • Medium 5×5'), findsOneWidget);
      expect(find.text('Daily • Medium'), findsOneWidget);
      expect(find.text('Daily • 4 × 4'), findsOneWidget);
      expect(find.text('00:00:02'), findsOneWidget);

      // Advance clock past 12:00:00 PM IST (2026-12-21 -> Monday Easy 4x4 / Easy / 3x4)
      fakeNow = DateTime.utc(2026, 12, 21, 6, 30, 1);
      await tester.pump(const Duration(seconds: 1));
      await _pumpShort(tester, steps: 10);

      // Dashboard must have automatically refreshed to Monday's new challenges and new 24h countdown!
      expect(find.text('Daily • Easy 4×4'), findsOneWidget);
      expect(find.text('Daily • Easy'), findsOneWidget);
      expect(find.text('Daily • 3 × 4'), findsOneWidget);
      expect(find.text('23:59:59'), findsOneWidget);

      // Even if a caller passes a stale Sunday initialDailyState at 12:01 PM IST, Intro screens load Monday's challenge
      fakeNow = DateTime.utc(2026, 12, 21, 6, 29, 0);
      final staleConnect = await ConnectService.instance.getDailyState(uid: 'u_ui_roll', displayName: 'RollUser');
      final staleNumix = await NumixService.instance.getDailyState(uid: 'u_ui_roll', displayName: 'RollUser');
      final staleMemora = await MemoraService.instance.getDailyState(uid: 'u_ui_roll', displayName: 'RollUser');
      fakeNow = DateTime.utc(2026, 12, 21, 6, 31, 0);

      await tester.pumpWidget(
        MaterialApp(
          home: ConnectIntroScreen(
            uid: 'u_ui_roll',
            displayName: 'RollUser',
            initialDailyState: staleConnect,
          ),
        ),
      );
      await _pumpShort(tester, steps: 8);
      expect(find.text('Today, Dec 21'), findsOneWidget);
      expect(find.text('Easy'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: NumixIntroScreen(
            uid: 'u_ui_roll',
            displayName: 'RollUser',
            initialDailyState: staleNumix,
          ),
        ),
      );
      await _pumpShort(tester, steps: 8);
      expect(find.text('Today, Dec 21'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: MemoraIntroScreen(
            uid: 'u_ui_roll',
            displayName: 'RollUser',
            initialDailyState: staleMemora,
          ),
        ),
      );
      await _pumpShort(tester, steps: 8);
      expect(find.text('Today, Dec 21'), findsOneWidget);
      expect(find.text('3 × 4'), findsOneWidget);
    },
  );
}
