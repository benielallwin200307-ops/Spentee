import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/app_tour_strings.dart';
import '../theme/app_theme.dart';

/// Interactive spotlight walkthrough overlay rendered directly over the live UI.
/// Highlights the active target widget via an even-odd dimmed cutout and places
/// a responsive tooltip card with Back, Next, Skip Tour, and Finish controls.
class AppTourOverlay extends StatelessWidget {
  final int stepIndex;
  final int totalSteps;
  final Rect? targetRect;
  final String language;
  final AppTourStepSpec stepSpec;
  final VoidCallback onNext;
  final VoidCallback onBack;
  final VoidCallback onSkip;
  final VoidCallback onFinish;

  const AppTourOverlay({
    super.key,
    required this.stepIndex,
    required this.totalSteps,
    required this.targetRect,
    required this.language,
    required this.stepSpec,
    required this.onNext,
    required this.onBack,
    required this.onSkip,
    required this.onFinish,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screenSize = media.size;
    final padding = media.padding;
    final safeTop = padding.top + 8.0;
    final safeBottom = screenSize.height - padding.bottom - 10.0;

    Rect? inflatedSpotlight;
    if (targetRect != null && !targetRect!.isEmpty) {
      final r = targetRect!;
      final clampedLeft = math.max(4.0, r.left - 6.0);
      final clampedTop = math.max(4.0, r.top - 6.0);
      final clampedRight = math.min(screenSize.width - 4.0, r.right + 6.0);
      final clampedBottom = math.min(screenSize.height - 4.0, r.bottom + 6.0);
      if (clampedRight > clampedLeft && clampedBottom > clampedTop) {
        inflatedSpotlight = Rect.fromLTRB(
          clampedLeft,
          clampedTop,
          clampedRight,
          clampedBottom,
        );
      }
    }

    final tooltipMaxWidth = math.min(screenSize.width - 28.0, 360.0);
    final maxTooltipHeight = math.max(160.0, safeBottom - safeTop - 16.0);

    return Positioned.fill(
      child: Material(
        color: Colors.transparent,
        child: Stack(
          children: [
            // Dimmed backdrop with glowing cutout around the active target.
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: CustomPaint(
                  painter: _SpotlightCutoutPainter(
                    spotlightRect: inflatedSpotlight,
                    glowColor: AppTheme.primaryMint,
                  ),
                ),
              ),
            ),

            // Intelligently positioned compact tooltip card.
            CustomSingleChildLayout(
              delegate: _TooltipPositionDelegate(
                spotlightRect: inflatedSpotlight,
                safeTop: safeTop,
                safeBottom: safeBottom,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.max(220.0, tooltipMaxWidth),
                  maxHeight: maxTooltipHeight,
                ),
                child: _AppTourTooltipCard(
                  stepIndex: stepIndex,
                  totalSteps: totalSteps,
                  language: language,
                  stepSpec: stepSpec,
                  onNext: onNext,
                  onBack: onBack,
                  onSkip: onSkip,
                  onFinish: onFinish,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpotlightCutoutPainter extends CustomPainter {
  final Rect? spotlightRect;
  final Color glowColor;

  const _SpotlightCutoutPainter({
    required this.spotlightRect,
    required this.glowColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final screenRect = Offset.zero & size;
    final dimPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.78)
      ..style = PaintingStyle.fill;

    if (spotlightRect == null) {
      canvas.drawRect(screenRect, dimPaint);
      return;
    }

    final radius = math.min(
      18.0,
      math.min(spotlightRect!.width, spotlightRect!.height) / 2.2,
    );
    final rrect = RRect.fromRectAndRadius(
      spotlightRect!,
      Radius.circular(radius),
    );

    final path = Path()
      ..addRect(screenRect)
      ..addRRect(rrect)
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(path, dimPaint);

    final outerGlow = Paint()
      ..color = glowColor.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0;
    canvas.drawRRect(rrect, outerGlow);

    final borderPaint = Paint()
      ..color = glowColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawRRect(rrect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightCutoutPainter oldDelegate) {
    return oldDelegate.spotlightRect != spotlightRect ||
        oldDelegate.glowColor != glowColor;
  }
}

class _TooltipPositionDelegate extends SingleChildLayoutDelegate {
  final Rect? spotlightRect;
  final double safeTop;
  final double safeBottom;

  const _TooltipPositionDelegate({
    required this.spotlightRect,
    required this.safeTop,
    required this.safeBottom,
  });

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      maxWidth: constraints.maxWidth,
      maxHeight: constraints.maxHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final marginX = 14.0;
    final maxX = math.max(marginX, size.width - childSize.width - marginX);

    if (spotlightRect == null) {
      final double centeredX = ((size.width - childSize.width) / 2.0)
          .clamp(marginX, maxX)
          .toDouble();
      final double centeredY = ((safeTop + safeBottom - childSize.height) / 2.0)
          .clamp(safeTop, math.max(safeTop, safeBottom - childSize.height))
          .toDouble();
      return Offset(centeredX, centeredY);
    }

    const gap = 14.0;
    final target = spotlightRect!;
    final desiredX = target.center.dx - (childSize.width / 2.0);
    final double x = desiredX.clamp(marginX, maxX).toDouble();

    final spaceBelow = safeBottom - target.bottom - gap;
    final spaceAbove = target.top - safeTop - gap;
    final maxY = math.max(safeTop, safeBottom - childSize.height);

    double y;
    if (spaceBelow >= childSize.height) {
      y = target.bottom + gap;
    } else if (spaceAbove >= childSize.height) {
      y = target.top - gap - childSize.height;
    } else if (spaceBelow >= spaceAbove) {
      y = (target.bottom + gap).clamp(safeTop, maxY);
    } else {
      y = (target.top - gap - childSize.height).clamp(safeTop, maxY);
    }

    return Offset(x, y);
  }

  @override
  bool shouldRelayout(covariant _TooltipPositionDelegate oldDelegate) {
    return oldDelegate.spotlightRect != spotlightRect ||
        oldDelegate.safeTop != safeTop ||
        oldDelegate.safeBottom != safeBottom;
  }
}

class _AppTourTooltipCard extends StatelessWidget {
  final int stepIndex;
  final int totalSteps;
  final String language;
  final AppTourStepSpec stepSpec;
  final VoidCallback onNext;
  final VoidCallback onBack;
  final VoidCallback onSkip;
  final VoidCallback onFinish;

  const _AppTourTooltipCard({
    required this.stepIndex,
    required this.totalSteps,
    required this.language,
    required this.stepSpec,
    required this.onNext,
    required this.onBack,
    required this.onSkip,
    required this.onFinish,
  });

  @override
  Widget build(BuildContext context) {
    final isFirst = stepIndex <= 0;
    final isLast = stepIndex >= totalSteps - 1;
    final title = AppTourStrings.stepTitle(language, stepSpec.targetId);
    final body = AppTourStrings.stepDescription(language, stepSpec.targetId);
    final stepText =
        AppTourStrings.stepCounter(language, stepIndex + 1, totalSteps);

    return Semantics(
      container: true,
      label: '$stepText. $title. $body',
      child: Container(
        key: const ValueKey('app_tour_tooltip_card'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: const Color(0xFF071B22),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: AppTheme.primaryMint.withValues(alpha: 0.65),
            width: 1.4,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.65),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: AppTheme.primaryMint.withValues(alpha: 0.14),
              blurRadius: 16,
              spreadRadius: 1,
            ),
          ],
        ),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Progress row & Skip control
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: AppTheme.primaryMint.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      stepSpec.icon,
                      color: AppTheme.primaryMint,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      stepText,
                      key: const ValueKey('tour_step_progress_text'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.primaryMint,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('tour_skip_button'),
                    onPressed: onSkip,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF9FB8C3),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      AppTourStrings.skipLabel(language),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),

              // Compact segmented step indicator
              Row(
                children: List.generate(totalSteps, (index) {
                  final active = index == stepIndex;
                  final completed = index < stepIndex;
                  return Expanded(
                    child: Container(
                      height: 3.5,
                      margin: EdgeInsets.only(
                        right: index < totalSteps - 1 ? 4 : 0,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        color: active
                            ? AppTheme.primaryMint
                            : completed
                                ? AppTheme.primaryMint.withValues(alpha: 0.45)
                                : const Color(0xFF173642),
                      ),
                    ),
                  );
                }),
              ),

              const SizedBox(height: 12),

              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                body,
                style: const TextStyle(
                  color: Color(0xFFCFE3EA),
                  fontSize: 13,
                  height: 1.42,
                ),
              ),

              const SizedBox(height: 14),

              // Back / Next / Finish action bar
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (!isFirst) ...[
                    OutlinedButton(
                      key: const ValueKey('tour_back_button'),
                      onPressed: onBack,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Color(0xFF214A59)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        AppTourStrings.backLabel(language),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  ElevatedButton(
                    key: ValueKey(
                      isLast ? 'tour_finish_button' : 'tour_next_button',
                    ),
                    onPressed: isLast ? onFinish : onNext,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryMint,
                      foregroundColor: AppTheme.bgDark,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isLast
                              ? AppTourStrings.finishLabel(language)
                              : AppTourStrings.nextLabel(language),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          isLast
                              ? Icons.check_rounded
                              : Icons.arrow_forward_rounded,
                          size: 16,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
