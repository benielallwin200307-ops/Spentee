// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'ad_ids.dart';

/// Reusable anchored adaptive banner ad widget.
///
/// Validates unit configuration before loading, computes width-matched
/// adaptive dimensions, disposes ads cleanly on unmount/rotation, and
/// collapses without layout shift if ad loading fails or unit IDs are unset.
class AdaptiveBannerAdWidget extends StatefulWidget {
  const AdaptiveBannerAdWidget({required this.adUnitId, super.key});

  final String adUnitId;

  @override
  State<AdaptiveBannerAdWidget> createState() => _AdaptiveBannerAdWidgetState();
}

class _AdaptiveBannerAdWidgetState extends State<AdaptiveBannerAdWidget> {
  BannerAd? _bannerAd;
  bool _isLoaded = false;
  bool _hasFailed = false;
  double _lastWidth = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeLoadAd();
  }

  @override
  void dispose() {
    _bannerAd?.dispose();
    super.dispose();
  }

  Future<void> _maybeLoadAd() async {
    if (!mounted) return;
    if (!AdIds.isValidAdUnitForLoad(widget.adUnitId)) {
      if (mounted && !_hasFailed) {
        setState(() => _hasFailed = true);
      }
      return;
    }

    final double width = MediaQuery.of(context).size.width;
    if (width <= 0) return;
    if (_bannerAd != null && (width - _lastWidth).abs() < 1) {
      return;
    }

    _bannerAd?.dispose();
    _bannerAd = null;
    _isLoaded = false;
    _hasFailed = false;
    _lastWidth = width;

    try {
      final AnchoredAdaptiveBannerAdSize? adaptiveSize =
          await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(
        width.truncate(),
      );
      if (!mounted || adaptiveSize == null) {
        return;
      }

      final ad = BannerAd(
        adUnitId: widget.adUnitId,
        size: adaptiveSize,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (_) {
            if (mounted) {
              setState(() {
                _isLoaded = true;
                _hasFailed = false;
              });
            }
          },
          onAdFailedToLoad: (failedAd, err) {
            debugPrint('Adaptive banner failed to load: $err');
            failedAd.dispose();
            if (mounted) {
              setState(() {
                _bannerAd = null;
                _isLoaded = false;
                _hasFailed = true;
              });
            }
          },
        ),
      );
      _bannerAd = ad;
      await ad.load();
    } catch (e) {
      debugPrint('Adaptive banner initialization skipped: $e');
      if (mounted) {
        setState(() {
          _bannerAd = null;
          _isLoaded = false;
          _hasFailed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_hasFailed || !AdIds.isValidAdUnitForLoad(widget.adUnitId)) {
      return const SizedBox.shrink();
    }
    if (!_isLoaded || _bannerAd == null) {
      // Reserve fixed banner space briefly while initial load completes
      return const SizedBox(height: 50);
    }
    return Center(
      child: SizedBox(
        width: _bannerAd!.size.width.toDouble(),
        height: _bannerAd!.size.height.toDouble(),
        child: AdWidget(ad: _bannerAd!),
      ),
    );
  }
}
