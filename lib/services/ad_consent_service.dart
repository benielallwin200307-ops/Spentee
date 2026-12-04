import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Abstraction over platform UMP & Mobile Ads SDK calls so production uses
/// Google's native SDK while unit/widget tests can supply deterministic fakes.
abstract class AdConsentBackend {
  Future<FormError?> requestConsentInfoUpdate(ConsentRequestParameters params);
  Future<FormError?> loadAndShowConsentFormIfRequired();
  Future<FormError?> showPrivacyOptionsForm();
  Future<bool> canRequestAds();
  Future<PrivacyOptionsRequirementStatus> getPrivacyOptionsRequirementStatus();
  Future<void> initializeMobileAds();
  Future<void> resetConsent();
}

class _GoogleUmpConsentBackend implements AdConsentBackend {
  @override
  Future<FormError?> requestConsentInfoUpdate(ConsentRequestParameters params) {
    final completer = Completer<FormError?>();
    try {
      ConsentInformation.instance.requestConsentInfoUpdate(
        params,
        () {
          if (!completer.isCompleted) completer.complete(null);
        },
        (FormError error) {
          if (!completer.isCompleted) completer.complete(error);
        },
      );
    } catch (e) {
      if (!completer.isCompleted) {
        completer.complete(FormError(errorCode: -1, message: e.toString()));
      }
    }
    return completer.future;
  }

  @override
  Future<FormError?> loadAndShowConsentFormIfRequired() async {
    final completer = Completer<FormError?>();
    try {
      await ConsentForm.loadAndShowConsentFormIfRequired((FormError? error) {
        if (!completer.isCompleted) completer.complete(error);
      });
    } catch (e) {
      if (!completer.isCompleted) {
        completer.complete(FormError(errorCode: -1, message: e.toString()));
      }
    }
    return completer.future;
  }

  @override
  Future<FormError?> showPrivacyOptionsForm() async {
    final completer = Completer<FormError?>();
    try {
      await ConsentForm.showPrivacyOptionsForm((FormError? error) {
        if (!completer.isCompleted) completer.complete(error);
      });
    } catch (e) {
      if (!completer.isCompleted) {
        completer.complete(FormError(errorCode: -1, message: e.toString()));
      }
    }
    return completer.future;
  }

  @override
  Future<bool> canRequestAds() async {
    try {
      return await ConsentInformation.instance.canRequestAds();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<PrivacyOptionsRequirementStatus> getPrivacyOptionsRequirementStatus() async {
    try {
      return await ConsentInformation.instance.getPrivacyOptionsRequirementStatus();
    } catch (_) {
      return PrivacyOptionsRequirementStatus.unknown;
    }
  }

  @override
  Future<void> initializeMobileAds() async {
    await MobileAds.instance.initialize();
  }

  @override
  Future<void> resetConsent() async {
    await ConsentInformation.instance.reset();
  }
}

/// Centralized Google User Messaging Platform (UMP) consent & MobileAds gate.
///
/// Device-level UMP state is intentionally independent of Firebase account
/// authentication, account switching, logout, and Spentee AI data consent.
class AdConsentService extends ChangeNotifier {
  AdConsentService._();
  static final AdConsentService instance = AdConsentService._();

  AdConsentBackend _backend = _GoogleUmpConsentBackend();

  bool _hasStartedConsentFlow = false;
  bool _isConsentGatheringComplete = false;
  bool _canRequestAds = false;
  bool _isMobileAdsInitialized = false;
  bool _lastSyncFailed = false;
  PrivacyOptionsRequirementStatus _privacyOptionsStatus =
      PrivacyOptionsRequirementStatus.unknown;

  Future<void>? _consentInFlight;
  Future<void>? _mobileAdsInitInFlight;
  Future<void> Function(String adUnitId)? testAdLoadCallback;

  /// Whether UMP currently permits requesting ads.
  bool get canRequestAds => _canRequestAds;

  /// Whether MobileAds SDK initialization has finished after consent.
  bool get isMobileAdsInitialized => _isMobileAdsInitialized;

  /// True only when UMP permits ad requests AND MobileAds SDK has initialized.
  bool get canLoadAds => _canRequestAds && _isMobileAdsInitialized;

  /// Whether the initial consent sync attempt has finished.
  bool get isConsentGatheringComplete => _isConsentGatheringComplete;

  /// True when the last UMP consent update failed (e.g. offline) and should retry.
  bool get lastSyncFailed => _lastSyncFailed;

  PrivacyOptionsRequirementStatus get privacyOptionsStatus => _privacyOptionsStatus;

  /// True only when UMP reports that an Ad Privacy Settings entry is required.
  bool get isPrivacyOptionsRequired =>
      _privacyOptionsStatus == PrivacyOptionsRequirementStatus.required;

  @visibleForTesting
  void setBackendForTesting(AdConsentBackend backend) {
    _backend = backend;
  }

  @visibleForTesting
  Future<void> resetForTesting({bool resetPlatform = false}) async {
    _consentInFlight = null;
    _mobileAdsInitInFlight = null;
    _hasStartedConsentFlow = false;
    _isConsentGatheringComplete = false;
    _canRequestAds = false;
    _isMobileAdsInitialized = false;
    _lastSyncFailed = false;
    _privacyOptionsStatus = PrivacyOptionsRequirementStatus.unknown;
    testAdLoadCallback = null;
    if (resetPlatform) {
      await _backend.resetConsent();
    } else {
      _backend = _GoogleUmpConsentBackend();
    }
    notifyListeners();
  }

  /// Refreshes UMP consent information, displays a required consent form if
  /// needed, and initializes MobileAds ONLY when UMP permits ad requests.
  ///
  /// Concurrent or repeated calls are idempotent and share in-flight work.
  Future<void> gatherConsentAndInitializeAdsIfPermitted({
    ConsentRequestParameters? params,
  }) {
    _hasStartedConsentFlow = true;
    if (_isConsentGatheringComplete &&
        !_lastSyncFailed &&
        (!_canRequestAds || _isMobileAdsInitialized)) {
      return Future<void>.value();
    }
    _consentInFlight ??= _runConsentFlow(
      params ?? ConsentRequestParameters(),
    ).whenComplete(() {
      _consentInFlight = null;
    });
    return _consentInFlight!;
  }

  Future<void> _runConsentFlow(ConsentRequestParameters params) async {
    try {
      debugPrint('AdConsentService: requesting UMP consent update');
      // Read any cached consent status from a prior session first.
      final cachedCanRequest = await _safeCanRequestAds();
      final cachedPrivacyStatus = await _safePrivacyOptionsStatus();
      _canRequestAds = cachedCanRequest;
      _privacyOptionsStatus = cachedPrivacyStatus;

      final updateError = await _backend.requestConsentInfoUpdate(params);
      if (updateError != null) {
        _lastSyncFailed = true;
        debugPrint(
          'AdConsentService: consent info update failed (${updateError.errorCode}: ${updateError.message})',
        );
      } else {
        _lastSyncFailed = false;
        debugPrint('AdConsentService: consent info update succeeded; checking form if required');
        final formError = await _backend.loadAndShowConsentFormIfRequired();
        if (formError != null) {
          _lastSyncFailed = true;
          debugPrint(
            'AdConsentService: consent form error (${formError.errorCode}: ${formError.message})',
          );
        }
      }

      await _refreshCachedStatuses();
      _isConsentGatheringComplete = true;
      debugPrint(
        'AdConsentService: status updated canRequestAds=$_canRequestAds, privacyOptions=$_privacyOptionsStatus',
      );

      if (_canRequestAds) {
        await _ensureMobileAdsInitialized();
      }
    } catch (e) {
      _lastSyncFailed = true;
      _isConsentGatheringComplete = true;
      debugPrint('AdConsentService: unexpected consent flow error: $e');
      await _refreshCachedStatuses();
      if (_canRequestAds) {
        await _ensureMobileAdsInitialized();
      }
    } finally {
      notifyListeners();
    }
  }

  /// Retries consent update on app foreground resume if a prior sync failed or
  /// if consent was started after onboarding/authentication.
  Future<void> onAppResumed() async {
    if (!_hasStartedConsentFlow) return;
    if (_lastSyncFailed || !_isConsentGatheringComplete) {
      await gatherConsentAndInitializeAdsIfPermitted();
    }
  }

  /// Presents Google's UMP Privacy Options form and refreshes consent state
  /// afterwards. Returns an error message if presentation fails.
  Future<String?> showPrivacyOptionsForm() async {
    try {
      final formError = await _backend.showPrivacyOptionsForm();
      await _refreshCachedStatuses();
      if (_canRequestAds) {
        await _ensureMobileAdsInitialized();
      }
      notifyListeners();
      if (formError != null) {
        debugPrint(
          'AdConsentService: privacy options error (${formError.errorCode}: ${formError.message})',
        );
        return formError.message.isNotEmpty
            ? formError.message
            : 'Unable to display ad privacy options right now.';
      }
      return null;
    } catch (e) {
      debugPrint('AdConsentService: privacy options unexpected error: $e');
      return 'Unable to display ad privacy options right now.';
    }
  }

  Future<void> _refreshCachedStatuses() async {
    _canRequestAds = await _safeCanRequestAds();
    _privacyOptionsStatus = await _safePrivacyOptionsStatus();
  }

  Future<bool> _safeCanRequestAds() async {
    try {
      return await _backend.canRequestAds();
    } catch (_) {
      return false;
    }
  }

  Future<PrivacyOptionsRequirementStatus> _safePrivacyOptionsStatus() async {
    try {
      return await _backend.getPrivacyOptionsRequirementStatus();
    } catch (_) {
      return PrivacyOptionsRequirementStatus.unknown;
    }
  }

  Future<void> _ensureMobileAdsInitialized() {
    if (_isMobileAdsInitialized) return Future<void>.value();
    _mobileAdsInitInFlight ??= () async {
      try {
        debugPrint('AdConsentService: initializing MobileAds SDK (canRequestAds=$_canRequestAds)');
        await _backend.initializeMobileAds();
        _isMobileAdsInitialized = true;
        debugPrint('AdConsentService: MobileAds SDK initialized');
      } catch (e) {
        debugPrint('AdConsentService: MobileAds initialization error: $e');
      } finally {
        _mobileAdsInitInFlight = null;
      }
    }();
    return _mobileAdsInitInFlight!;
  }
}
