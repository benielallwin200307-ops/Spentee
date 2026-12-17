import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Deterministic, lightweight snowflake configuration reused across frames.
@visibleForTesting
class SnowFlakeSpec {
  final double xFraction;
  final double initialYFraction;
  final double radius;
  final double fallSpeedPxPerSec;
  final double swayAmplitudePx;
  final double swayFrequencyRadPerSec;
  final double swayPhaseRad;
  final double opacity;

  const SnowFlakeSpec({
    required this.xFraction,
    required this.initialYFraction,
    required this.radius,
    required this.fallSpeedPxPerSec,
    required this.swayAmplitudePx,
    required this.swayFrequencyRadPerSec,
    required this.swayPhaseRad,
    required this.opacity,
  });

  Offset positionForSize(Size size, double elapsedSeconds) {
    final height = size.height;
    final width = size.width;
    if (height <= 0 || width <= 0) return Offset.zero;

    final startY = initialYFraction * height;
    final wrapHeight = height + radius * 4;
    final y = ((startY + elapsedSeconds * fallSpeedPxPerSec) % wrapHeight) -
        radius * 2;
    final baseX = xFraction * width;
    final sway = math.sin(
          elapsedSeconds * swayFrequencyRadPerSec + swayPhaseRad,
        ) *
        swayAmplitudePx;
    final x = (baseX + sway) % width;
    return Offset(x < 0 ? x + width : x, y);
  }
}

/// Renders a subtle, continuous local snowfall effect across the app without
/// blocking taps, gestures, scrolling, or text legibility. Automatically pauses
/// when [enabled] is false, the app is backgrounded, or reduced-motion is set.
class ChristmasSnowOverlay extends StatefulWidget {
  final bool enabled;
  final Widget child;

  const ChristmasSnowOverlay({
    super.key,
    required this.enabled,
    required this.child,
  });

  static List<SnowFlakeSpec> buildDefaultFlakes({int count = 28}) {
    final rng = math.Random(20261225);
    return List<SnowFlakeSpec>.unmodifiable(
      List.generate(count, (_) {
        return SnowFlakeSpec(
          xFraction: rng.nextDouble(),
          initialYFraction: rng.nextDouble(),
          radius: 1.1 + rng.nextDouble() * 1.2,
          fallSpeedPxPerSec: 16.0 + rng.nextDouble() * 18.0,
          swayAmplitudePx: 6.0 + rng.nextDouble() * 8.0,
          swayFrequencyRadPerSec: 0.45 + rng.nextDouble() * 0.65,
          swayPhaseRad: rng.nextDouble() * math.pi * 2,
          opacity: 0.11 + rng.nextDouble() * 0.13,
        );
      }),
    );
  }

  /// Resolves whether the device or ancestor [MediaQuery] requests reduced motion.
  static bool isReducedMotionPreferred(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    return (media?.disableAnimations ?? false) ||
        features.disableAnimations ||
        features.reduceMotion;
  }

  @override
  State<ChristmasSnowOverlay> createState() => _ChristmasSnowOverlayState();
}

class _ChristmasSnowOverlayState extends State<ChristmasSnowOverlay>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  late final List<SnowFlakeSpec> _flakes;
  double _elapsedSeconds = 0.0;
  Duration? _lastElapsed;
  bool _isForeground = true;
  bool _reducedMotion = false;
  bool _tickerEnabled = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _flakes = ChristmasSnowOverlay.buildDefaultFlakes();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    )..addListener(_onTick);
  }

  void _onTick() {
    final elapsed = _controller.lastElapsedDuration;
    if (elapsed == null) return;
    if (_lastElapsed != null) {
      final deltaUs = (elapsed - _lastElapsed!).inMicroseconds;
      if (deltaUs > 0) {
        final deltaSec = (deltaUs / 1000000.0).clamp(0.0, 0.05);
        _elapsedSeconds += deltaSec;
      }
    }
    _lastElapsed = elapsed;
  }

  void _syncPlayback() {
    final shouldAnimate =
        widget.enabled && !_reducedMotion && _isForeground && _tickerEnabled;
    if (shouldAnimate) {
      if (!_controller.isAnimating) {
        _lastElapsed = null;
        _controller.repeat();
      }
    } else if (_controller.isAnimating) {
      _controller.stop();
      _lastElapsed = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = ChristmasSnowOverlay.isReducedMotionPreferred(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant ChristmasSnowOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPlayback();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final nextForeground = state == AppLifecycleState.resumed;
    if (nextForeground != _isForeground) {
      _isForeground = nextForeground;
      _syncPlayback();
    }
  }

  @override
  void didChangeAccessibilityFeatures() {
    if (!mounted) return;
    final nextReduced = ChristmasSnowOverlay.isReducedMotionPreferred(context);
    if (nextReduced != _reducedMotion) {
      setState(() {
        _reducedMotion = nextReduced;
      });
      _syncPlayback();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onTick);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showSnow = widget.enabled && !_reducedMotion;
    if (!showSnow) {
      return widget.child;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            key: const ValueKey('christmas_snow_overlay'),
            child: ExcludeSemantics(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    return CustomPaint(
                      painter: _SnowfallPainter(
                        flakes: _flakes,
                        elapsedSeconds: _elapsedSeconds,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SnowfallPainter extends CustomPainter {
  final List<SnowFlakeSpec> flakes;
  final double elapsedSeconds;

  const _SnowfallPainter({
    required this.flakes,
    required this.elapsedSeconds,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()..style = PaintingStyle.fill;
    for (final flake in flakes) {
      paint.color = Color.fromRGBO(230, 245, 255, flake.opacity);
      final pos = flake.positionForSize(size, elapsedSeconds);
      canvas.drawCircle(pos, flake.radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SnowfallPainter oldDelegate) {
    return oldDelegate.elapsedSeconds != elapsedSeconds ||
        oldDelegate.flakes != flakes;
  }
}
