import 'dart:io';
import 'package:flutter/foundation.dart';

/// Central configuration for Spentee AI Backend URL resolution.
/// Separates local development proxy defaults from production HTTPS Cloud Functions.
class BackendConfig {
  BackendConfig._();

  static const String firebaseProjectId = 'spentee-41ec7';

  /// Expected production Firebase Cloud Functions endpoint once deployed.
  /// Configure builds via `--dart-define=SPENTEE_AI_BACKEND_URL=https://...`
  static const String productionCloudFunctionUrlPlaceholder =
      'https://asia-south1-spentee-41ec7.cloudfunctions.net/spenteeAiChat';

  /// Expected Firebase Cloud Functions endpoint for Spentee-branded verification & reset emails.
  /// Configure builds via `--dart-define=SPENTEE_AUTH_EMAIL_URL=https://...`
  static const String productionAuthEmailFunctionUrl =
      'https://asia-south1-spentee-41ec7.cloudfunctions.net/spenteeAuthEmail';

  /// Expected Firebase Cloud Functions endpoint for Spentee Connect daily puzzle backend.
  static const String productionConnectFunctionUrl =
      'https://asia-south1-spentee-41ec7.cloudfunctions.net/spenteeConnect';

  static const String connectEnvUrl =
      String.fromEnvironment('SPENTEE_CONNECT_URL');

  static String? customConnectUrl;

  /// Returns configured Connect Cloud Function URL safely validated for the current build mode.
  static String resolveConnectUrl([String? override]) {
    final candidate = (override != null && override.trim().isNotEmpty)
        ? override.trim()
        : (customConnectUrl != null && customConnectUrl!.trim().isNotEmpty)
            ? customConnectUrl!.trim()
            : (connectEnvUrl.isNotEmpty
                ? connectEnvUrl.trim()
                : productionConnectFunctionUrl);
    if (!isValidForCurrentBuild(candidate)) {
      return productionConnectFunctionUrl;
    }
    return candidate;
  }

  /// Expected Firebase Cloud Functions endpoint for Spentee Numix daily backend.
  static const String productionNumixFunctionUrl =
      'https://asia-south1-spentee-41ec7.cloudfunctions.net/spenteeNumix';

  static const String numixEnvUrl =
      String.fromEnvironment('SPENTEE_NUMIX_URL');

  static String? customNumixUrl;

  static String resolveNumixUrl([String? override]) {
    final candidate = (override != null && override.trim().isNotEmpty)
        ? override.trim()
        : (customNumixUrl != null && customNumixUrl!.trim().isNotEmpty)
            ? customNumixUrl!.trim()
            : (numixEnvUrl.isNotEmpty
                ? numixEnvUrl.trim()
                : productionNumixFunctionUrl);
    if (!isValidForCurrentBuild(candidate)) {
      return productionNumixFunctionUrl;
    }
    return candidate;
  }

  /// Expected Firebase Cloud Functions endpoint for Spentee Memora daily backend.
  static const String productionMemoraFunctionUrl =
      'https://asia-south1-spentee-41ec7.cloudfunctions.net/spenteeMemora';

  static const String memoraEnvUrl =
      String.fromEnvironment('SPENTEE_MEMORA_URL');

  static String? customMemoraUrl;

  static String resolveMemoraUrl([String? override]) {
    final candidate = (override != null && override.trim().isNotEmpty)
        ? override.trim()
        : (customMemoraUrl != null && customMemoraUrl!.trim().isNotEmpty)
            ? customMemoraUrl!.trim()
            : (memoraEnvUrl.isNotEmpty
                ? memoraEnvUrl.trim()
                : productionMemoraFunctionUrl);
    if (!isValidForCurrentBuild(candidate)) {
      return productionMemoraFunctionUrl;
    }
    return candidate;
  }

  /// Compile-time override for custom branded auth emails (disabled unless explicitly configured).
  static const String authEmailEnvUrl =
      String.fromEnvironment('SPENTEE_AUTH_EMAIL_URL');

  /// Runtime URL override for auth email function (testing/staging).
  static String? customAuthEmailUrl;

  /// Returns configured custom auth email endpoint URL, or empty when using Firebase default emails.
  static String getConfiguredAuthEmailUrl([String? override]) {
    if (override != null && override.trim().isNotEmpty) {
      return override.trim();
    }
    if (customAuthEmailUrl != null && customAuthEmailUrl!.trim().isNotEmpty) {
      return customAuthEmailUrl!.trim();
    }
    if (authEmailEnvUrl.isNotEmpty) {
      return authEmailEnvUrl.trim();
    }
    return '';
  }

  /// Default emulator host alias mapped by QEMU virtual router to host (127.0.0.1)
  static const String emulatorHostUrl = 'http://10.0.2.2:3000';

  /// Default host URL for Desktop, Web, or Physical device via ADB reverse
  static const String localHostUrl = 'http://localhost:3000';

  /// Compile-time environment variable override (e.g. --dart-define=SPENTEE_AI_BACKEND_URL=...)
  static const String envUrl = String.fromEnvironment('SPENTEE_AI_BACKEND_URL');

  /// Runtime URL override (for debugging or unit testing)
  static String? customUrl;

  static bool? _cachedIsAndroidEmulator;

  /// Returns true when [url] uses HTTPS transport.
  static bool isHttpsUrl(String url) {
    final parsed = Uri.tryParse(url.trim());
    return parsed != null && parsed.scheme.toLowerCase() == 'https';
  }

  /// Returns true if [url] points to a local development host (never allowed in release).
  static bool isLocalDevUrl(String url) {
    final parsed = Uri.tryParse(url.trim());
    if (parsed == null) return false;
    final host = parsed.host.toLowerCase();
    return host == 'localhost' || host == '127.0.0.1' || host == '10.0.2.2';
  }

  /// Validates whether a backend URL is safe for release network calls.
  static bool isValidForCurrentBuild(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return false;
    if (kReleaseMode) {
      return isHttpsUrl(trimmed) && !isLocalDevUrl(trimmed);
    }
    final parsed = Uri.tryParse(trimmed);
    return parsed != null && (parsed.scheme == 'http' || parsed.scheme == 'https');
  }

  /// Detects whether the current Android runtime is an emulator.
  static Future<bool> isAndroidEmulator() async {
    if (_cachedIsAndroidEmulator != null) return _cachedIsAndroidEmulator!;
    if (kIsWeb || !Platform.isAndroid) {
      _cachedIsAndroidEmulator = false;
      return false;
    }
    try {
      final qemu = await Process.run('getprop', ['ro.kernel.qemu']);
      if (qemu.stdout.toString().trim() == '1') {
        _cachedIsAndroidEmulator = true;
        return true;
      }
      final chars = await Process.run('getprop', ['ro.build.characteristics']);
      if (chars.stdout.toString().toLowerCase().contains('emulator')) {
        _cachedIsAndroidEmulator = true;
        return true;
      }
      final hardware = await Process.run('getprop', ['ro.hardware']);
      final hw = hardware.stdout.toString().toLowerCase();
      if (hw.contains('goldfish') || hw.contains('ranchu')) {
        _cachedIsAndroidEmulator = true;
        return true;
      }
      final model = await Process.run('getprop', ['ro.product.model']);
      if (model.stdout.toString().toLowerCase().contains('sdk')) {
        _cachedIsAndroidEmulator = true;
        return true;
      }
    } catch (_) {}

    _cachedIsAndroidEmulator = true;
    return true;
  }

  /// Synchronous default URL based on compile-time environment, build mode, and platform.
  static String getDefaultBackendUrl([String? override]) {
    if (override != null && override.trim().isNotEmpty) {
      return override.trim();
    }
    if (customUrl != null && customUrl!.trim().isNotEmpty) {
      return customUrl!.trim();
    }
    if (envUrl.isNotEmpty) {
      return envUrl.trim();
    }
    if (kReleaseMode) {
      return productionCloudFunctionUrlPlaceholder;
    }
    if (!kIsWeb && Platform.isAndroid) {
      return emulatorHostUrl;
    }
    return localHostUrl;
  }

  /// Asynchronously resolves the definitive backend URL with environment & hardware inspection.
  static Future<String> getResolvedBackendUrl([String? override]) async {
    if (override != null && override.trim().isNotEmpty) {
      return override.trim();
    }
    if (customUrl != null && customUrl!.trim().isNotEmpty) {
      return customUrl!.trim();
    }
    if (envUrl.isNotEmpty) {
      return envUrl.trim();
    }
    if (kReleaseMode) {
      return productionCloudFunctionUrlPlaceholder;
    }
    if (kIsWeb) {
      return localHostUrl;
    }
    if (Platform.isAndroid) {
      final isEmu = await isAndroidEmulator();
      if (isEmu) {
        return emulatorHostUrl;
      }
      return localHostUrl;
    }
    return localHostUrl;
  }
}
