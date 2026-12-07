import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/ads/ad_ids.dart';
import 'package:spentee/ads/adaptive_banner_ad_widget.dart';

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
  });
}
