// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../services/ad_consent_service.dart';
import 'ad_ids.dart';

/// Reusable anchored adaptive banner ad widget.
///
/// Enforces UMP consent & MobileAds SDK gating via [AdConsentService], validates
/// ad unit configuration before loading, suppresses hidden tabs / active tours
/// via [isActive], disposes ads cleanly on unmount/rotation/revocation, and
/// collapses to [SizedBox.shrink] whenever ads are not permitted or fail.
class AdaptiveBannerAdWidget extends StatefulWidget {
  const AdaptiveBannerAdWidget({
    required this.adUnitId,
    this.isActive = true,
    super.key,
  });

  final String adUnitId;
  final bool isActive;

  @override
  State<AdaptiveBannerAdWidget> createState() => _AdaptiveBannerAdWidgetState();
}

class _AdaptiveBannerAdWidgetState extends State<AdaptiveBannerAdWidget> {
  BannerAd? _loadedBannerAd;
  BannerAd? _pendingBannerAd;
  bool _isLoaded = false;
  bool _isTestLoaded = false;
  bool _isLoading = false;
  bool _hasFailed = false;
  double _lastWidth = 0;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    AdConsentService.instance.addListener(_onConsentChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeLoadAd();
  }

  @override
  void didUpdateWidget(covariant AdaptiveBannerAdWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.adUnitId != widget.adUnitId ||
        oldWidget.isActive != widget.isActive) {
      if (!widget.isActive && _isLoading) {
        _disposePendingAd();
        _isLoading = false;
      }
      if (oldWidget.adUnitId != widget.adUnitId) {
        _disposeCurrentAd();
      }
      _maybeLoadAd();
    }
  }

  @override
  void dispose() {
    AdConsentService.instance.removeListener(_onConsentChanged);
    _loadGeneration++;
    final loaded = _loadedBannerAd;
    final pending = _pendingBannerAd;
    _loadedBannerAd = null;
    _pendingBannerAd = null;
    _isLoaded = false;
    _isTestLoaded = false;
    _isLoading = false;
    loaded?.dispose();
    pending?.dispose();
    super.dispose();
  }

  void _onConsentChanged() {
    if (!mounted) return;
    if (!AdConsentService.instance.canLoadAds) {
      if (_loadedBannerAd != null ||
          _pendingBannerAd != null ||
          _isLoading ||
          _isLoaded ||
          _isTestLoaded ||
          _hasFailed) {
        setState(() {
          _disposeCurrentAd();
        });
      }
      return;
    }
    _maybeLoadAd(fromAsyncListener: true);
  }

  void _disposePendingAd() {
    _loadGeneration++;
    final pending = _pendingBannerAd;
    _pendingBannerAd = null;
    pending?.dispose();
  }

  void _disposeCurrentAd() {
    _loadGeneration++;
    final loaded = _loadedBannerAd;
    final pending = _pendingBannerAd;
    _loadedBannerAd = null;
    _pendingBannerAd = null;
    _isLoaded = false;
    _isTestLoaded = false;
    _isLoading = false;
    _hasFailed = false;
    _lastWidth = 0;
    loaded?.dispose();
    pending?.dispose();
  }

  bool get _canAttemptAdLoad =>
      widget.isActive &&
      AdConsentService.instance.canLoadAds &&
      AdIds.isValidAdUnitForLoad(widget.adUnitId);

  Future<void> _maybeLoadAd({bool fromAsyncListener = false}) async {
    if (!mounted) return;

    if (!AdConsentService.instance.canLoadAds ||
        !AdIds.isValidAdUnitForLoad(widget.adUnitId)) {
      if (_loadedBannerAd != null ||
          _pendingBannerAd != null ||
          _isLoading ||
          _isLoaded ||
          _isTestLoaded) {
        if (fromAsyncListener) {
          setState(_disposeCurrentAd);
        } else {
          _disposeCurrentAd();
        }
      }
      return;
    }

    if (!widget.isActive) {
      return;
    }

    final double width = MediaQuery.of(context).size.width;
    if (width <= 0) return;
    final bool hasActiveOrLoading =
        _loadedBannerAd != null || _isTestLoaded || _isLoading;
    if (hasActiveOrLoading && (width - _lastWidth).abs() < 1) {
      return;
    }

    if (fromAsyncListener) {
      setState(_disposeCurrentAd);
    } else {
      _disposeCurrentAd();
    }
    _lastWidth = width;
    _isLoading = true;
    final int gen = _loadGeneration;

    try {
      final testCallback = AdConsentService.instance.testAdLoadCallback;
      if (testCallback != null) {
        await testCallback(widget.adUnitId);
        if (!mounted || gen != _loadGeneration || !_canAttemptAdLoad) {
          return;
        }
        setState(() {
          _isLoading = false;
          _isTestLoaded = true;
          _hasFailed = false;
        });
        return;
      }

      final AnchoredAdaptiveBannerAdSize? adaptiveSize =
          await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(
        width.truncate(),
      );
      if (!mounted ||
          gen != _loadGeneration ||
          adaptiveSize == null ||
          !_canAttemptAdLoad) {
        if (mounted && gen == _loadGeneration) {
          setState(() => _isLoading = false);
        }
        return;
      }

      late final BannerAd ad;
      ad = BannerAd(
        adUnitId: widget.adUnitId,
        size: adaptiveSize,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (loadedAd) {
            debugPrint('AdaptiveBannerAdWidget(${widget.adUnitId}): banner loaded');
            if (!mounted ||
                gen != _loadGeneration ||
                !_canAttemptAdLoad ||
                !identical(loadedAd, _pendingBannerAd)) {
              loadedAd.dispose();
              return;
            }
            _pendingBannerAd = null;
            setState(() {
              _loadedBannerAd = loadedAd as BannerAd;
              _isLoaded = true;
              _isLoading = false;
              _hasFailed = false;
            });
          },
          onAdFailedToLoad: (failedAd, err) {
            debugPrint('Adaptive banner failed to load: $err');
            if (identical(_pendingBannerAd, failedAd)) {
              _pendingBannerAd = null;
            }
            failedAd.dispose();
            if (mounted && gen == _loadGeneration) {
              setState(() {
                _loadedBannerAd = null;
                _isLoaded = false;
                _isLoading = false;
                _hasFailed = true;
              });
            }
          },
        ),
      );
      _pendingBannerAd = ad;
      debugPrint('AdaptiveBannerAdWidget(${widget.adUnitId}): requesting BannerAd.load (isActive=${widget.isActive})');
      await ad.load();
    } catch (e) {
      debugPrint('Adaptive banner initialization skipped: $e');
      final pending = _pendingBannerAd;
      _pendingBannerAd = null;
      pending?.dispose();
      if (mounted && gen == _loadGeneration) {
        setState(() {
          _loadedBannerAd = null;
          _isLoaded = false;
          _isTestLoaded = false;
          _isLoading = false;
          _hasFailed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_canAttemptAdLoad || _hasFailed) {
      return const SizedBox.shrink();
    }
    if (_isTestLoaded) {
      return const SizedBox(height: 50);
    }
    final BannerAd? readyAd = _loadedBannerAd;
    if (!_isLoaded || readyAd == null) {
      if (_isLoading && _canAttemptAdLoad) {
        return const SizedBox(height: 50);
      }
      return const SizedBox.shrink();
    }
    return Center(
      child: SizedBox(
        width: readyAd.size.width.toDouble(),
        height: readyAd.size.height.toDouble(),
        child: AdWidget(
          key: ObjectKey(readyAd),
          ad: readyAd,
        ),
      ),
    );
  }
}
