import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/ads/ad_ids.dart';
import 'package:spentee/ads/adaptive_banner_ad_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 4 – Issue 11: AdMob Debug/Release Separation & Safe Banner', () {
    test('Debug mode uses official Google test IDs while release uses explicit non-test placeholders', () {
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

      expect(AdIds.isTestAdId(releaseAppId), isFalse);
      expect(AdIds.isTestAdId(releaseHome), isFalse);
      expect(AdIds.isTestAdId(releaseInsights), isFalse);
      expect(AdIds.isTestAdId(releaseChat), isFalse);

      // Default release builds without --dart-define keep explicit non-loadable placeholders
      expect(AdIds.isPlaceholderAdId(releaseAppId), isTrue);
      expect(AdIds.isValidAppIdForLoad(releaseAppId, isRelease: true), isFalse);
      expect(AdIds.isValidAppIdForLoad(AdIds.testAppId, isRelease: true), isFalse);
      expect(AdIds.isValidAppIdForLoad(AdIds.testAppId, isRelease: false), isTrue);
      expect(
        AdIds.isValidAppIdForLoad('ca-app-pub-1234567890123456~1234567890', isRelease: true),
        isTrue,
      );
      expect(
        AdIds.isValidAppIdForLoad('ca-app-pub-1234567890123456/1234567890', isRelease: true),
        isFalse,
      );
      expect(AdIds.isValidAdUnitForLoad(releaseHome, isRelease: true), isFalse);
      expect(
        AdIds.isValidAdUnitForLoad(AdIds.testBannerUnitId, isRelease: true),
        isFalse,
      );
      expect(
        AdIds.isValidAdUnitForLoad(AdIds.testBannerUnitId, isRelease: false),
        isTrue,
      );
    });

    test('Android Gradle & Manifest separate debug and release ADMOB_APP_ID cleanly and fail fast on missing/invalid release ID', () {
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
  });
}
