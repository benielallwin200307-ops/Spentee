/// Central application configuration for Spentee.
/// Supplies dynamically configured version, legal/support constants, and platform metadata.
class AppConfig {
  AppConfig._();

  /// Application Name.
  static const String appName = 'Spentee';

  /// Application Tagline.
  static const String appTagline = 'Your AI Money Companion';

  /// Transactional email sender identity (configurable at build time; requires DNS/SMTP setup).
  static const String emailSenderName = String.fromEnvironment(
    'SPENTEE_EMAIL_SENDER_NAME',
    defaultValue: 'Spentee Support',
  );
  static const String emailSenderAddress = String.fromEnvironment(
    'SPENTEE_EMAIL_SENDER_ADDRESS',
    defaultValue: 'support@spentee.com',
  );

  /// Official support email address (mailbox/MX setup must be verified externally before Play release).
  static const String supportEmail = 'support@spentee.com';

  /// Privacy Policy URL configurable at build time via `--dart-define=SPENTEE_PRIVACY_POLICY_URL=...`.
  /// Placeholder URL must be replaced with the live hosted policy URL prior to Play Store launch.
  static const String privacyPolicyUrl = String.fromEnvironment(
    'SPENTEE_PRIVACY_POLICY_URL',
    defaultValue: 'https://spentee.example.com/privacy-policy',
  );

  static bool get isPrivacyPolicyUrlPlaceholder =>
      privacyPolicyUrl.contains('spentee.example.com');

  /// Standard educational non-advisory disclaimer for AI insights, roasts, and suggestions.
  static const String financialDisclaimer =
      'Spentee AI provides general financial information and spending insights for educational purposes only, not certified financial, investment, or tax advice.';

  /// Dynamic version string configurable at compile-time via --dart-define=APP_VERSION=...
  /// Defaults to canonical pubspec version 1.0.4.
  static String version = const String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '1.0.4',
  );

  /// Dynamic build number configurable at compile-time via --dart-define=APP_BUILD_NUMBER=...
  /// Defaults to 13 (matching pubspec.yaml version 1.0.4+13).
  static String buildNumber = const String.fromEnvironment(
    'APP_BUILD_NUMBER',
    defaultValue: '13',
  );

  /// Storage architecture.
  static const String storage = 'Local-First Storage';

  /// Cloud Synchronization provider.
  static const String cloudSync = 'Firebase';

  /// Target platform.
  static const String platform = 'Android';

  /// Official copyright statement.
  static const String copyright = '© 2026 Spentee. All rights reserved.';
}
