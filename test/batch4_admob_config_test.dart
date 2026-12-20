import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' hide AppState;
import 'package:spentee/ads/ad_ids.dart';
import 'package:spentee/ads/adaptive_banner_ad_widget.dart';
import 'package:spentee/screens/games_screen.dart';
import 'package:spentee/services/ad_consent_service.dart';
import 'package:spentee/services/connect_service.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/services/sync_service.dart';
import 'package:spentee/state/app_state.dart';

class _AllowAllConsentBackend implements AdConsentBackend {
  @override
  Future<bool> canRequestAds() async => true;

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

  group('Batch 4 – Issue 11: AdMob Debug/Release Separation & Safe Banner', () {
    test('Debug mode uses official Google test IDs while release uses verified production IDs with strict validation', () {
      expect(AdIds.getAppId(isRelease: false), 'ca-app-pub-3940256099942544~3347511713');
      expect(
        AdIds.getBannerAdUnitIdHome(isRelease: false),
        'ca-app-pub-3940256099942544/6300978111',
      );
      expect(
        AdIds.getBannerAdUnitIdInsights(isRelease: false),
        'ca-app-pub-3940256099942544/6300978111',
      );
      expect(
        AdIds.getBannerAdUnitIdChat(isRelease: false),
        'ca-app-pub-3940256099942544/6300978111',
      );

      final releaseAppId = AdIds.getAppId(isRelease: true);
      final releaseHome = AdIds.getBannerAdUnitIdHome(isRelease: true);
      final releaseInsights = AdIds.getBannerAdUnitIdInsights(isRelease: true);
      final releaseChat = AdIds.getBannerAdUnitIdChat(isRelease: true);

      expect(releaseAppId, 'ca-app-pub-9526005860341067~7604632541');
      expect(releaseHome, 'ca-app-pub-9526005860341067/7221489161');
      expect(releaseInsights, 'ca-app-pub-9526005860341067/2678797822');
      expect(releaseChat, 'ca-app-pub-9526005860341067/9052634485');

      expect(AdIds.isTestAdId(releaseAppId), isFalse);
      expect(AdIds.isTestAdId(releaseHome), isFalse);
      expect(AdIds.isTestAdId(releaseInsights), isFalse);
      expect(AdIds.isTestAdId(releaseChat), isFalse);

      // Configured release IDs pass strict validation checks
      expect(AdIds.isValidAppIdForLoad(releaseAppId, isRelease: true), isTrue);
      expect(AdIds.isValidAdUnitForLoad(releaseHome, isRelease: true), isTrue);
      expect(AdIds.isValidAdUnitForLoad(releaseInsights, isRelease: true), isTrue);
      expect(AdIds.isValidAdUnitForLoad(releaseChat, isRelease: true), isTrue);

      // Release validation strictly rejects missing, test, placeholder, and malformed IDs
      expect(AdIds.isValidAppIdForLoad('', isRelease: true), isFalse);
      expect(AdIds.isValidAppIdForLoad(AdIds.productionAppIdPlaceholder, isRelease: true), isFalse);
      expect(AdIds.isValidAppIdForLoad(AdIds.testAppId, isRelease: true), isFalse);
      expect(AdIds.isValidAppIdForLoad(AdIds.testAppId, isRelease: false), isTrue);
      expect(
        AdIds.isValidAppIdForLoad('ca-app-pub-9526005860341067/7604632541', isRelease: true),
        isFalse,
      );
      expect(AdIds.isValidAdUnitForLoad('', isRelease: true), isFalse);
      expect(AdIds.isValidAdUnitForLoad(AdIds.productionBannerHomePlaceholder, isRelease: true), isFalse);
      expect(AdIds.isValidAdUnitForLoad(AdIds.testBannerUnitId, isRelease: true), isFalse);
      expect(
        AdIds.isValidAdUnitForLoad('ca-app-pub-9526005860341067~7221489161', isRelease: true),
        isFalse,
      );
      expect(
        AdIds.isValidAdUnitForLoad(AdIds.testBannerUnitId, isRelease: false),
        isTrue,
      );
    });

    test('Android Gradle, gradle.properties & Manifest separate debug and release ADMOB_APP_ID and fail fast on invalid IDs', () {
      final gradleProps = File('android/gradle.properties').readAsStringSync();
      expect(
        gradleProps,
        contains('ADMOB_RELEASE_APP_ID=ca-app-pub-9526005860341067~7604632541'),
      );

      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, contains('manifestPlaceholders["ADMOB_APP_ID"]'));
      expect(gradle, contains('ADMOB_RELEASE_APP_ID'));
      expect(gradle, contains('validateProductionAdmobAppId'));
      expect(gradle, contains('gradle.taskGraph.whenReady'));
      expect(gradle, isNot(contains('?: "YOUR_PRODUCTION_ADMOB_APP_ID"')));

      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains(r'${ADMOB_APP_ID}'));
      expect(manifest, isNot(contains('ca-app-pub-')));
    });

    testWidgets('AdaptiveBannerAdWidget collapses safely when given a release placeholder ID', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdaptiveBannerAdWidget(
              adUnitId: AdIds.productionBannerHomePlaceholder,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AdaptiveBannerAdWidget), findsOneWidget);
      expect(find.byType(SizedBox), findsOneWidget);
    });

    testWidgets(
      'AdaptiveBannerAdWidget never inserts unloaded AdWidget on load failure or pending load and does not block Games',
      (tester) async {
        const adsChannel = MethodChannel('plugins.flutter.io/google_mobile_ads');
        final tempDir = Directory.systemTemp.createTempSync('spentee_ad_fix_');
        NotificationService.instance.setInitialisedForTesting(false, true);
        await AdConsentService.instance.resetForTesting();
        AdConsentService.instance.setBackendForTesting(_AllowAllConsentBackend());
        await AdConsentService.instance.gatherConsentAndInitializeAdsIfPermitted();

        final methodCalls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(adsChannel, (call) async {
          methodCalls.add(call.method);
          if (call.method == 'AdSize#getAnchoredAdaptiveBannerAdSize') {
            return 50;
          }
          if (call.method == 'loadBannerAd') {
            // Simulate platform failure before onAdLoaded fires
            throw PlatformException(code: 'ad_load_failed', message: 'No fill');
          }
          return null;
        });

        addTearDown(() async {
          SyncService.instance.stopListening();
          NotificationService.instance.setInitialisedForTesting(false, false);
          await AdConsentService.instance.resetForTesting();
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(adsChannel, null);
          ConnectService.instance.testTransport = null;
          ConnectService.instance.testIdTokenProvider = null;
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AdaptiveBannerAdWidget(adUnitId: AdIds.testBannerUnitId),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          methodCalls,
          containsAll(<String>[
            'AdSize#getAnchoredAdaptiveBannerAdSize',
            'disposeAd',
          ]),
        );
        expect(find.byType(AdWidget), findsNothing);
        expect(tester.getSize(find.byType(AdaptiveBannerAdWidget)).height, 0.0);
        expect(tester.takeException(), isNull);

        // Verify load failure via testAdLoadCallback also collapses safely without AdWidget
        AdConsentService.instance.testAdLoadCallback =
            (_) => Future<void>.error(StateError('Simulated load error'));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AdaptiveBannerAdWidget(adUnitId: AdIds.testBannerUnitId),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(AdWidget), findsNothing);
        expect(tester.getSize(find.byType(AdaptiveBannerAdWidget)).height, 0.0);
        expect(tester.takeException(), isNull);

        // Verify pending load via testAdLoadCallback also never inserts AdWidget
        AdConsentService.instance.testAdLoadCallback = (_) =>
            Completer<void>().future; // Stays pending cleanly
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AdaptiveBannerAdWidget(adUnitId: AdIds.testBannerUnitId),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(AdWidget), findsNothing);
        expect(tester.takeException(), isNull);

        // Verify GamesScreen opens cleanly when ads fail to load
        final appState = AppState();
        appState.setStorageDirOverrideForTesting(tempDir);
        await tester.runAsync(() async {
          await appState.setUserProfile(
            name: 'AdSafeUser',
            email: 'adsafe@example.com',
            uid: 'uid_adsafe',
            onboardingCompleted: true,
          );
        });
        ConnectService.instance.testIdTokenProvider =
            ({bool forceRefresh = false}) async => 'tok';
        ConnectService.instance.testTransport = (action, body, tok) async {
          throw const ConnectApiException(
            code: 'network_error',
            message: 'Offline',
            statusCode: 503,
          );
        };

        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: const MaterialApp(home: GamesScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Spentee Games'), findsOneWidget);
        expect(find.text('Connect'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
