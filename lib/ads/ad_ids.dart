import 'package:flutter/foundation.dart';

/// AdMob IDs and build-mode configuration for Spentee.
///
/// Debug/profile builds strictly use Google's official test App ID and banner
/// unit IDs. Release builds use Spentee's verified production AdMob IDs (and
/// still support `--dart-define` overrides while rejecting missing, test,
/// placeholder, or malformed IDs).
class AdIds {
  AdIds._();

  /// Google-provided official AdMob test IDs for development & testing only.
  static const String testAppId = 'ca-app-pub-3940256099942544~3347511713';
  static const String testBannerUnitId = 'ca-app-pub-3940256099942544/6300978111';

  /// Verified Spentee production AdMob IDs (overrideable via `--dart-define`).
  static const String productionAppId = 'ca-app-pub-9526005860341067~7604632541';
  static const String productionBannerHome =
      'ca-app-pub-9526005860341067/7221489161';
  static const String productionBannerInsights =
      'ca-app-pub-9526005860341067/2678797822';
  static const String productionBannerChat =
      'ca-app-pub-9526005860341067/9052634485';

  /// Explicit placeholder constants retained for negative validation tests.
  static const String productionAppIdPlaceholder = 'YOUR_PRODUCTION_ADMOB_APP_ID';
  static const String productionBannerHomePlaceholder =
      'YOUR_PRODUCTION_BANNER_HOME_AD_UNIT_ID';
  static const String productionBannerInsightsPlaceholder =
      'YOUR_PRODUCTION_BANNER_INSIGHTS_AD_UNIT_ID';
  static const String productionBannerChatPlaceholder =
      'YOUR_PRODUCTION_BANNER_CHAT_AD_UNIT_ID';

  static const String _prodAppId = String.fromEnvironment(
    'ADMOB_PROD_APP_ID',
    defaultValue: productionAppId,
  );
  static const String _prodBannerHome = String.fromEnvironment(
    'ADMOB_BANNER_HOME',
    defaultValue: productionBannerHome,
  );
  static const String _prodBannerInsights = String.fromEnvironment(
    'ADMOB_BANNER_INSIGHTS',
    defaultValue: productionBannerInsights,
  );
  static const String _prodBannerChat = String.fromEnvironment(
    'ADMOB_BANNER_CHAT',
    defaultValue: productionBannerChat,
  );

  /// True in release builds unless overridden for testing.
  static bool get useProductionAds => kReleaseMode;

  static bool isTestAdId(String id) => id.contains('3940256099942544');

  static bool isPlaceholderAdId(String id) =>
      id.trim().isEmpty || id.startsWith('YOUR_PRODUCTION_');

  /// Validates whether an AdMob App ID is safe for the target build mode.
  static bool isValidAppIdForLoad(
    String appId, {
    bool isRelease = kReleaseMode,
  }) {
    final trimmed = appId.trim();
    if (isPlaceholderAdId(trimmed)) return false;
    if (isRelease && isTestAdId(trimmed)) return false;
    return RegExp(r'^ca-app-pub-\d+~\d+$').hasMatch(trimmed);
  }

  /// Validates whether an ad unit ID should be passed to the MobileAds SDK.
  static bool isValidAdUnitForLoad(
    String adUnitId, {
    bool isRelease = kReleaseMode,
  }) {
    final trimmed = adUnitId.trim();
    if (isPlaceholderAdId(trimmed)) return false;
    if (isRelease && isTestAdId(trimmed)) return false;
    return RegExp(r'^ca-app-pub-\d+/\d+$').hasMatch(trimmed);
  }

  static String getAppId({bool isRelease = kReleaseMode}) =>
      isRelease ? _prodAppId : testAppId;

  static String getBannerAdUnitIdHome({bool isRelease = kReleaseMode}) =>
      isRelease ? _prodBannerHome : testBannerUnitId;

  static String getBannerAdUnitIdInsights({bool isRelease = kReleaseMode}) =>
      isRelease ? _prodBannerInsights : testBannerUnitId;

  static String getBannerAdUnitIdChat({bool isRelease = kReleaseMode}) =>
      isRelease ? _prodBannerChat : testBannerUnitId;
}

const String kTestAppId = AdIds.testAppId;
const String kTestBannerHome = AdIds.testBannerUnitId;
const String kTestBannerInsights = AdIds.testBannerUnitId;
const String kTestBannerChat = AdIds.testBannerUnitId;

String getAppId() => AdIds.getAppId();
String getBannerAdUnitIdHome() => AdIds.getBannerAdUnitIdHome();
String getBannerAdUnitIdInsights() => AdIds.getBannerAdUnitIdInsights();
String getBannerAdUnitIdChat() => AdIds.getBannerAdUnitIdChat();
