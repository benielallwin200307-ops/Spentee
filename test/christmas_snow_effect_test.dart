import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' hide AppState;
import 'package:spentee/main.dart';
import 'package:spentee/screens/profile_screen.dart';
import 'package:spentee/services/ad_consent_service.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/state/app_state.dart';
import 'package:spentee/widgets/christmas_snow_overlay.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel adsChannel =
      MethodChannel('plugins.flutter.io/google_mobile_ads');

  setUp(() {
    NotificationService.instance.setInitialisedForTesting(false, true);
    AdConsentService.instance.setBackendForTesting(_NoOpAdConsentBackend());
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(adsChannel, (_) async => null);
  });

  tearDown(() async {
    NotificationService.instance.setInitialisedForTesting(false, false);
    await AdConsentService.instance.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(adsChannel, null);
  });

  Future<void> pumpFrames(WidgetTester tester, {int count = 6}) async {
    for (int i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> deleteTempDirSafely(Directory? dir) async {
    if (dir == null) return;
    for (int i = 0; i < 6; i++) {
      try {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  group('SnowFlakeSpec & AppState persistence', () {
    test('Builds subtle small flakes that drift smoothly downward and wrap cleanly', () {
      final flakes = ChristmasSnowOverlay.buildDefaultFlakes();
      expect(flakes.length, 28);
      for (final f in flakes) {
        expect(f.radius, inInclusiveRange(1.0, 2.5));
        expect(f.opacity, inInclusiveRange(0.10, 0.25));
        expect(f.fallSpeedPxPerSec, inInclusiveRange(15.0, 35.0));

        const size = Size(400, 800);
        final p0 = f.positionForSize(size, 0.0);
        final p1 = f.positionForSize(size, 1.0);
        expect(p0.dx, inInclusiveRange(0.0, 400.0));
        expect(p1.dx, inInclusiveRange(0.0, 400.0));
        expect(p1.dy, isNot(equals(p0.dy)));
      }
    });

    test('Persists snowEffectEnabled per user across restarts and isolates accounts', () async {
      final tempDir =
          await Directory.systemTemp.createTemp('spentee_snow_pref_');
      try {
        final state = AppState();
        state.setStorageDirOverrideForTesting(tempDir);
        state.setNowProviderForTesting(() => DateTime(2026, 12, 17, 23, 0));

        await state.setUserProfile(
          name: 'Snow User 1',
          email: 's1@spentee.test',
          uid: 'uid_snow_1',
        );
        expect(state.snowEffectEnabled, isTrue);

        await state.setSnowEffectEnabled(false);
        expect(state.snowEffectEnabled, isFalse);

        final reloaded = AppState();
        reloaded.setStorageDirOverrideForTesting(tempDir);
        reloaded.setNowProviderForTesting(() => DateTime(2026, 12, 17, 23, 0));
        await reloaded.initFromStorage();
        expect(reloaded.userUid, 'uid_snow_1');
        expect(reloaded.snowEffectEnabled, isFalse);

        // Switching accounts starts with default true
        await reloaded.setUserProfile(
          name: 'Snow User 2',
          email: 's2@spentee.test',
          uid: 'uid_snow_2',
        );
        expect(reloaded.snowEffectEnabled, isTrue);

        // Switching back restores Snow User 1's disabled setting
        await reloaded.setUserProfile(
          name: 'Snow User 1',
          email: 's1@spentee.test',
          uid: 'uid_snow_1',
        );
        expect(reloaded.snowEffectEnabled, isFalse);
      } finally {
        await deleteTempDirSafely(tempDir);
      }
    });
  });

  group('Snow overlay visibility, non-blocking taps, navigation continuity & reduced motion', () {
    testWidgets('Stays continuous across routes, never blocks taps/scrolling, and respects toggle', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final tempDir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('spentee_snow_ui_'),
      );
      try {
        final appState = AppState();
        appState.setStorageDirOverrideForTesting(tempDir);
        await tester.runAsync(() async {
          await appState.setUserProfile(
            name: 'Holiday Tester',
            email: 'holiday@spentee.test',
            uid: 'uid_snow_ui',
            onboardingCompleted: true,
          );
          await appState.completeAppTour();
        });

        await tester.pumpWidget(SpenteeApp(appState: appState));
        await pumpFrames(tester);

        // Active on initial screen and wrapped in IgnorePointer + ExcludeSemantics
        final overlayFinder =
            find.byKey(const ValueKey('christmas_snow_overlay'));
        expect(overlayFinder, findsOneWidget);
        expect(tester.widget<IgnorePointer>(overlayFinder).ignoring, isTrue);

        final initialOverlayState =
            tester.state(find.byType(ChristmasSnowOverlay));

        // Tapping works cleanly under the snow overlay (e.g. open Profile from top-right avatar)
        await tester.tap(
          find.byKey(const ValueKey('top_right_profile_button')),
        );
        await pumpFrames(tester, count: 10);

        // Same persistent overlay instance across route/tab changes
        expect(overlayFinder, findsOneWidget);
        expect(
          tester.state(find.byType(ChristmasSnowOverlay)),
          same(initialOverlayState),
        );

        // Scrolling on Profile works and Snow effect toggle is visible & ON
        await tester.ensureVisible(
          find.byKey(const ValueKey('profile_snow_effect_switch')),
        );
        final snowSwitch = tester.widget<Switch>(
          find.byKey(const ValueKey('profile_snow_effect_switch')),
        );
        expect(snowSwitch.value, isTrue);

        // Toggling Snow effect OFF hides the snow overlay while keeping Profile interactive
        await tester.tap(
          find.byKey(const ValueKey('profile_snow_effect_switch')),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await pumpFrames(tester);
        expect(appState.snowEffectEnabled, isFalse);
        expect(overlayFinder, findsNothing);

        // Toggling back ON restores the snow overlay immediately
        await tester.tap(
          find.byKey(const ValueKey('profile_snow_effect_switch')),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await pumpFrames(tester);
        expect(appState.snowEffectEnabled, isTrue);
        expect(overlayFinder, findsOneWidget);
      } finally {
        await tester.runAsync(() => deleteTempDirSafely(tempDir));
      }
    });

    testWidgets('Pauses and hides snow when device reduced-motion preference is enabled', (tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: ChristmasSnowOverlay(
            enabled: true,
            child: MaterialApp(home: Scaffold(body: Text('Content'))),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Content'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('christmas_snow_overlay')),
        findsNothing,
      );
    });

    testWidgets('ProfileScreen renders Snow effect toggle inside App Settings', (tester) async {
      final appState = AppState();
      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await pumpFrames(tester);

      expect(find.text('Snow effect'), findsOneWidget);
      expect(
        find.text('Subtle seasonal snowfall across screens'),
        findsOneWidget,
      );
    });
  });
}
