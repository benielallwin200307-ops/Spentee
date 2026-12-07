import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spentee/ads/ad_ids.dart';
import 'package:spentee/config/app_config.dart';
import 'package:spentee/config/backend_config.dart';

void main() {
  group('Step 4 QA: Play Store Release Configuration & Hardening', () {
    test('AppConfig matches pubspec identity and Play Store placeholders are explicitly flagged', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('version: 1.0.2+11'));
      expect(AppConfig.appName, 'Spentee');
      expect(AppConfig.version, '1.0.2');
      expect(AppConfig.buildNumber, '11');
      expect(
        pubspec.contains('Spentee Neon Swoosh Logo'),
        isFalse,
      );
      expect(pubspec.contains('cupertino_icons'), isFalse);
      expect(pubspec, contains('- Assets/extracted/'));
    });

    test('Android release build enforces signing, shrinking, SYMBOL_TABLE, allowBackup=false, and package com.spentee.spentee', () {
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, contains('applicationId = "com.spentee.spentee"'));
      expect(gradle, contains('isMinifyEnabled = true'));
      expect(gradle, contains('isShrinkResources = true'));
      expect(gradle, contains('debugSymbolLevel = "SYMBOL_TABLE"'));
      expect(gradle, contains('signingConfigs.getByName("release")'));
      expect(gradle, contains('validateProductionAdmobAppId'));

      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:allowBackup="false"'));
      expect(manifest.contains('usesCleartextTraffic="true"'), isFalse);
      expect(manifest, contains('POST_NOTIFICATIONS'));
      expect(manifest, contains('SCHEDULE_EXACT_ALARM'));
      expect(manifest, contains('RECEIVE_BOOT_COMPLETED'));
    });

    test('Production backend & AdMob release config never embeds dev URLs, test ads, or server secrets in client code', () {
      expect(
        BackendConfig.isHttpsUrl(
          BackendConfig.productionCloudFunctionUrlPlaceholder,
        ),
        isTrue,
      );
      expect(
        BackendConfig.isLocalDevUrl(
          BackendConfig.productionCloudFunctionUrlPlaceholder,
        ),
        isFalse,
      );
      expect(AdIds.isTestAdId(AdIds.getAppId(isRelease: true)), isFalse);
      expect(
        AdIds.isValidAppIdForLoad(AdIds.testAppId, isRelease: true),
        isFalse,
      );

      final clientFiles = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      for (final file in clientFiles) {
        final content = file.readAsStringSync();
        expect(content.contains('AIza'), isFalse,
            reason: 'Client file ${file.path} must never embed API keys');
        expect(content.contains('storePassword'), isFalse);
        expect(content.contains('keyPassword'), isFalse);
      }
    });

    test('app-ads.txt and .gitignore protect sensitive credentials and declare publisher line', () {
      final appAds = File('app-ads.txt').readAsStringSync().trim();
      expect(
        appAds,
        'google.com, pub-9526005860341067, DIRECT, f08c47fec0942fa0',
      );

      final gitignore = File('.gitignore').readAsStringSync();
      expect(gitignore, contains('**/key.properties'));
      expect(gitignore, contains('**/*.jks'));
      expect(gitignore, contains('*GEMINI*'));
    });

    test('docs/privacy-policy.html is finalized cleanly for spentee.com/privacy-policy', () {
      final policy = File('docs/privacy-policy.html').readAsStringSync();
      expect(policy, contains('https://spentee.com/privacy-policy'));
      expect(policy, contains('support@spentee.com'));
      expect(policy, contains('User Messaging Platform (UMP)'));
      expect(policy, contains('AI Roast'));
      expect(policy, contains('Essentials'));
      expect(policy, contains('Delete Account'));
      expect(policy.contains('Hosting &amp; Support Verification Notice'), isFalse);
    });
  });
}
