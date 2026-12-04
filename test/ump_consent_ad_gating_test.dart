import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' hide AppState;
import 'package:spentee/ads/ad_ids.dart';
import 'package:spentee/ads/adaptive_banner_ad_widget.dart';
import 'package:spentee/screens/auth_screens.dart';
import 'package:spentee/screens/email_verification_screen.dart';
import 'package:spentee/screens/main_shell.dart';
import 'package:spentee/screens/onboarding_screens.dart';
import 'package:spentee/screens/profile_screen.dart';
import 'package:spentee/screens/splash_screen.dart';
import 'package:spentee/services/ad_consent_service.dart';
import 'package:spentee/services/notification_service.dart';
import 'package:spentee/state/app_state.dart';
import 'package:spentee/theme/app_theme.dart';

class _FakeUmpBackend implements AdConsentBackend {
  FormError? nextUpdateError;
  FormError? nextFormError;
  FormError? nextPrivacyOptionsError;
  bool canRequestAdsValue = false;
  PrivacyOptionsRequirementStatus privacyStatus =
      PrivacyOptionsRequirementStatus.notRequired;

  int requestUpdateCalls = 0;
  int loadAndShowFormCalls = 0;
  int showPrivacyOptionsCalls = 0;
  int mobileAdsInitCalls = 0;
  int resetCalls = 0;

  Completer<FormError?>? pendingUpdateCompleter;
  void Function()? onBeforeLoadForm;
  void Function()? onPrivacyOptionsSubmitted;

  @override
  Future<FormError?> requestConsentInfoUpdate(ConsentRequestParameters params) {
    requestUpdateCalls++;
    if (pendingUpdateCompleter != null) {
      return pendingUpdateCompleter!.future;
    }
    return Future<FormError?>.value(nextUpdateError);
  }

  @override
  Future<FormError?> loadAndShowConsentFormIfRequired() async {
    loadAndShowFormCalls++;
    onBeforeLoadForm?.call();
    return nextFormError;
  }

  @override
  Future<FormError?> showPrivacyOptionsForm() async {
    showPrivacyOptionsCalls++;
    onPrivacyOptionsSubmitted?.call();
    return nextPrivacyOptionsError;
  }

  @override
  Future<bool> canRequestAds() async => canRequestAdsValue;

  @override
  Future<PrivacyOptionsRequirementStatus> getPrivacyOptionsRequirementStatus() async =>
      privacyStatus;

  @override
  Future<void> initializeMobileAds() async {
    mobileAdsInitCalls++;
  }

  @override
  Future<void> resetConsent() async {
    resetCalls++;
    canRequestAdsValue = false;
    privacyStatus = PrivacyOptionsRequirementStatus.unknown;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeUmpBackend fakeBackend;
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spentee_ump_test_');
    fakeBackend = _FakeUmpBackend();
    NotificationService.instance.setInitialisedForTesting(false);
    await AdConsentService.instance.resetForTesting();
    AdConsentService.instance.setBackendForTesting(fakeBackend);
  });

  tearDown(() async {
    await AdConsentService.instance.resetForTesting();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  group('AdConsentService UMP Core Logic', () {
    test('1. Consent gates MobileAds initialization: denied consent never initializes MobileAds', () async {
      fakeBackend.canRequestAdsValue = false;
      fakeBackend.privacyStatus = PrivacyOptionsRequirementStatus.required;

      await AdConsentService.instance.gatherConsentAndInitializeAdsIfPermitted();

      expect(fakeBackend.requestUpdateCalls, equals(1));
      expect(fakeBackend.loadAndShowFormCalls, equals(1));
      expect(fakeBackend.mobileAdsInitCalls, equals(0));
      expect(AdConsentService.instance.canRequestAds, isFalse);
      expect(AdConsentService.instance.isMobileAdsInitialized, isFalse);
      expect(AdConsentService.instance.canLoadAds, isFalse);
      expect(AdConsentService.instance.isPrivacyOptionsRequired, isTrue);
    });

    test('2. Granted/notRequired consent initializes MobileAds strictly after UMP update & form', () async {
      final events = <String>[];
      fakeBackend.onBeforeLoadForm = () {
        events.add('form');
        expect(fakeBackend.mobileAdsInitCalls, equals(0),
            reason: 'MobileAds must not initialize before consent form finishes');
        fakeBackend.canRequestAdsValue = true;
      };

      await AdConsentService.instance.gatherConsentAndInitializeAdsIfPermitted();

      expect(events, equals(['form']));
      expect(fakeBackend.mobileAdsInitCalls, equals(1));
      expect(AdConsentService.instance.canLoadAds, isTrue);
    });

    test('3. Concurrent and repeated initialization calls are strictly idempotent', () async {
      final updateCompleter = Completer<FormError?>();
      fakeBackend.pendingUpdateCompleter = updateCompleter;
      fakeBackend.canRequestAdsValue = true;

      final f1 = AdConsentService.instance.gatherConsentAndInitializeAdsIfPermitted();
      final f2 = AdConsentService.instance.gatherConsentAndInitializeAdsIfPermitted();
      expect(identical(f1, f2), isTrue);

      updateCompleter.complete(null);
      await Future.wait([f1, f2]);

      expect(fakeBackend.requestUpdateCalls, equals(1));
      expect(fakeBackend.mobileAdsInitCalls, equals(1));

      // Subsequent settled call does not re-initialize
      fakeBackend.pendingUpdateCompleter = null;
      await AdConsentService.instance.gatherConsentAndInitializeAdsIfPermitted();
      expect(fakeBackend.requestUpdateCalls, equals(1));
      expect(fakeBackend.mobileAdsInitCalls, equals(1));
    });

    test('4. Offline failure handles error gracefully, respects prior-session cache, and retries on resume', () async {
      // Fresh offline session -> no cached consent -> ads blocked, lastSyncFailed true
      fakeBackend.nextUpdateError = FormError(errorCode: 2, message: 'Network unavailable');
      fakeBackend.canRequestAdsValue = false;

      await AdConsentService.instance.gatherConsentAndInitializeAdsIfPermitted();
      expect(AdConsentService.instance.lastSyncFailed, isTrue);
      expect(AdConsentService.instance.canLoadAds, isFalse);
      expect(fakeBackend.mobileAdsInitCalls, equals(0));

      // Resume back online -> retries consent flow cleanly and initializes MobileAds
      fakeBackend.nextUpdateError = null;
      fakeBackend.canRequestAdsValue = true;
      await AdConsentService.instance.onAppResumed();

      expect(fakeBackend.requestUpdateCalls, equals(2));
      expect(AdConsentService.instance.lastSyncFailed, isFalse);
      expect(AdConsentService.instance.canLoadAds, isTrue);
      expect(fakeBackend.mobileAdsInitCalls, equals(1));

      // Prior-session cached consent still permits ads even if offline at next launch
      await AdConsentService.instance.resetForTesting();
      AdConsentService.instance.setBackendForTesting(fakeBackend);
      fakeBackend.nextUpdateError = FormError(errorCode: 2, message: 'Offline');
      fakeBackend.canRequestAdsValue = true;
      await AdConsentService.instance.gatherConsentAndInitializeAdsIfPermitted();
      expect(AdConsentService.instance.lastSyncFailed, isTrue);
      expect(AdConsentService.instance.canLoadAds, isTrue);
    });

    test('5. Account switching, logout, and deleteAccount preserve UMP device consent and never reset it', () async {
      fakeBackend.canRequestAdsValue = true;
      fakeBackend.privacyStatus = PrivacyOptionsRequirementStatus.required;
      await AdConsentService.instance.gatherConsentAndInitializeAdsIfPermitted();

      final appState = AppState();
      appState.setStorageDirOverrideForTesting(tempDir);

      await appState.setUserProfile(name: 'User A', email: 'a@example.com', uid: 'uid_a');
      appState.setConsentForAnalysis(true);
      expect(appState.userConsentedToDataAnalysis, isTrue);

      await appState.logout();
      expect(appState.userConsentedToDataAnalysis, isFalse);
      expect(fakeBackend.resetCalls, equals(0));
      expect(AdConsentService.instance.canLoadAds, isTrue);
      expect(AdConsentService.instance.isPrivacyOptionsRequired, isTrue);

      await appState.setUserProfile(name: 'User B', email: 'b@example.com', uid: 'uid_b');
      expect(fakeBackend.resetCalls, equals(0));
      expect(AdConsentService.instance.canLoadAds, isTrue);

      await appState.deleteAccount();
      expect(fakeBackend.resetCalls, equals(0));
      expect(AdConsentService.instance.canLoadAds, isTrue);
    });
  });

  group('Banner Request Gating, Privacy Options, Tour & Auth UI', () {
    testWidgets('6. AdaptiveBannerAdWidget collapses to 0px and blocks load until consent grants, then reloads & handles revocation', (tester) async {
      final loadedUnits = <String>[];
      AdConsentService.instance.testAdLoadCallback = (unitId) async {
        loadedUnits.add(unitId);
      };

      fakeBackend.canRequestAdsValue = false;
      await AdConsentService.instance.gatherConsentAndInitializeAdsIfPermitted();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdaptiveBannerAdWidget(adUnitId: AdIds.testBannerUnitId),
          ),
        ),
      );
      await tester.pump();

      expect(loadedUnits, isEmpty, reason: 'No ad load permitted before UMP consent');
      expect(tester.getSize(find.byType(AdaptiveBannerAdWidget)).height, equals(0.0));

      // Grant consent via Privacy Options -> widget automatically loads banner
      fakeBackend.onPrivacyOptionsSubmitted = () {
        fakeBackend.canRequestAdsValue = true;
      };
      await AdConsentService.instance.showPrivacyOptionsForm();
      await tester.pumpAndSettle();

      expect(loadedUnits, equals([AdIds.testBannerUnitId]));

      // Revoke consent via Privacy Options -> collapses cleanly to 0px without loading again
      fakeBackend.onPrivacyOptionsSubmitted = () {
        fakeBackend.canRequestAdsValue = false;
      };
      await AdConsentService.instance.showPrivacyOptionsForm();
      await tester.pumpAndSettle();

      expect(loadedUnits.length, equals(1));
      expect(tester.getSize(find.byType(AdaptiveBannerAdWidget)).height, equals(0.0));
    });

    testWidgets('7. ProfileScreen renders Ad Privacy Settings only when required and keeps it separate from AI Data Access Consent', (tester) async {
      final appState = AppState();
      appState.setStorageDirOverrideForTesting(tempDir);

      fakeBackend.canRequestAdsValue = true;
      fakeBackend.privacyStatus = PrivacyOptionsRequirementStatus.notRequired;
      await AdConsentService.instance.gatherConsentAndInitializeAdsIfPermitted();

      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pump();

      expect(find.text('AI Data Access Consent'), findsOneWidget);
      expect(find.text('Ad Privacy Settings'), findsNothing);

      // Update status to required -> Ad Privacy Settings appears and opens UMP form
      fakeBackend.privacyStatus = PrivacyOptionsRequirementStatus.required;
      fakeBackend.onPrivacyOptionsSubmitted = () {
        fakeBackend.canRequestAdsValue = false;
      };
      await AdConsentService.instance.showPrivacyOptionsForm();
      await tester.pumpAndSettle();

      expect(find.text('Ad Privacy Settings'), findsOneWidget);

      await tester.ensureVisible(find.text('Ad Privacy Settings'));
      await tester.tap(find.text('Ad Privacy Settings'));
      await tester.pumpAndSettle();

      expect(fakeBackend.showPrivacyOptionsCalls, equals(2));
      expect(appState.userConsentedToDataAnalysis, isFalse);
    });

    testWidgets('8. MainShell suppresses all banners during active tour and avoids loading hidden tabs until visited', (tester) async {
      final loadedUnits = <String>[];
      AdConsentService.instance.testAdLoadCallback = (unitId) async {
        loadedUnits.add(unitId);
      };

      fakeBackend.canRequestAdsValue = true;

      late AppState appState;
      await tester.runAsync(() async {
        appState = AppState();
        appState.setStorageDirOverrideForTesting(tempDir);
        await appState.setUserProfile(
          name: 'Tour User',
          email: 'tour@example.com',
          uid: 'local_tour_ump',
          onboardingCompleted: true,
        );
      });

      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        AppStateScope(
          state: appState,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const MainShell(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // App Tour is active on Home: UMP consent form not shown yet & 0 banners loaded
      expect(find.text('Skip Tour'), findsOneWidget);
      expect(loadedUnits, isEmpty);
      expect(fakeBackend.requestUpdateCalls, equals(0));

      // Skip tour -> UMP consent initializes MobileAds -> ONLY active Home tab banner loads (1 call, not 3!)
      await tester.tap(find.text('Skip Tour'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      expect(fakeBackend.requestUpdateCalls, equals(1));
      expect(fakeBackend.mobileAdsInitCalls, equals(1));
      expect(loadedUnits.length, equals(1),
          reason: 'Hidden Insights and Chat tabs must not load ads while unvisited');

      // Switch to Insights tab -> Insights banner loads cleanly on demand
      await tester.tap(find.text('Insights'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(loadedUnits.length, equals(2));
    });

    testWidgets('9. Splash, Onboarding, Login, and EmailVerification screens contain zero banner ads and never trigger MobileAds', (tester) async {
      final appState = AppState();
      appState.setStorageDirOverrideForTesting(tempDir);

      for (final screen in const <Widget>[
        SplashScreen(),
        OnboardingScreen(),
        LoginScreen(),
        EmailVerificationScreen(),
      ]) {
        await tester.pumpWidget(
          AppStateScope(
            state: appState,
            child: MaterialApp(home: screen),
          ),
        );
        await tester.pump();
        expect(find.byType(AdaptiveBannerAdWidget), findsNothing);
      }
      expect(fakeBackend.requestUpdateCalls, equals(0));
      expect(fakeBackend.mobileAdsInitCalls, equals(0));
    });
  });
}
