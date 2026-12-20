import 'package:flutter/material.dart';
import '../games/connect/connect_controller.dart';
import '../games/connect/connect_models.dart';

/// Color palette for matching number pairs (1..8) matching Spentee's neon aesthetic.
class ConnectColors {
  ConnectColors._();

  static const List<Color> palette = [
    Color(0xFF9333EA), // 1 - Neon Purple
    Color(0xFF00E676), // 2 - Spentee Neon Mint
    Color(0xFFFACC15), // 3 - Vivid Gold
    Color(0xFFFF7A18), // 4 - Glowing Orange
    Color(0xFF00E5FF), // 5 - Electric Cyan
    Color(0xFFEC4899), // 6 - Hot Pink
    Color(0xFF38BDF8), // 7 - Sky Blue
    Color(0xFFA3E635), // 8 - Electric Lime
  ];

  static Color forNumber(int number) {
    if (number <= 0) return palette.first;
    return palette[(number - 1) % palette.length];
  }
}

/// Interactive or preview Connect grid with glowing neon paths, number badges,
/// black blocked obstacle cells, and smooth drag/tap controls.
class ConnectBoardWidget extends StatelessWidget {
  final ConnectPuzzle puzzle;
  final Map<int, List<GridPoint>> paths;
  final ConnectGameController? controller;
  final int? activeNumber;
  final GridPoint? flashErrorCell;
  final bool interactive;
  final double maxBoardSize;

  const ConnectBoardWidget({
    super.key,
    required this.puzzle,
    required this.paths,
    this.controller,
    this.activeNumber,
    this.flashErrorCell,
    this.interactive = true,
    this.maxBoardSize = 360,
  });

  GridPoint? _offsetToCell(Offset local, double boardPx) {
    if (local.dx < 0 || local.dy < 0 || local.dx >= boardPx || local.dy >= boardPx) {
      return null;
    }
    final cellSize = boardPx / puzzle.size;
    final col = (local.dx / cellSize).floor().clamp(0, puzzle.size - 1);
    final row = (local.dy / cellSize).floor().clamp(0, puzzle.size - 1);
    return GridPoint(row, col);
  }

  void _handlePointerMove(Offset local, double boardPx) {
    final ctrl = controller;
    if (!interactive || ctrl == null) return;
    final cell = _offsetToCell(local, boardPx);
    if (cell == null) return;

    final activeNum = ctrl.activeNumber;
    if (activeNum != null) {
      final path = ctrl.paths[activeNum];
      if (path != null && path.isNotEmpty) {
        final tail = path.last;
        // If finger swept cleanly along a straight row/col faster than 1 frame, step cell-by-cell
        if (tail.row == cell.row && (tail.col - cell.col).abs() > 1) {
          final step = cell.col > tail.col ? 1 : -1;
          for (int c = tail.col + step; c != cell.col + step; c += step) {
            ctrl.dragTo(GridPoint(cell.row, c));
            if (ctrl.feedback.isError || !ctrl.isDragging) break;
          }
          return;
        }
        if (tail.col == cell.col && (tail.row - cell.row).abs() > 1) {
          final step = cell.row > tail.row ? 1 : -1;
          for (int r = tail.row + step; r != cell.row + step; r += step) {
            ctrl.dragTo(GridPoint(r, cell.col));
            if (ctrl.feedback.isError || !ctrl.isDragging) break;
          }
          return;
        }
      }
    }

    ctrl.dragTo(cell);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : maxBoardSize;
        final availH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : maxBoardSize;
        final boardPx =
            availW.clamp(160.0, maxBoardSize).clamp(160.0, availH);

        final boardContainer = Container(
          width: boardPx,
          height: boardPx,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFF061622),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: const Color(0xFF0E4A4B),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF00E676).withValues(alpha: 0.08),
                blurRadius: 24,
                spreadRadius: 1,
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (ctx, innerConstraints) {
              final gridPx = innerConstraints.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: interactive && controller != null
                    ? (details) {
                        final cell = _offsetToCell(details.localPosition, gridPx);
                        if (cell != null) controller!.startDragAt(cell);
                      }
                    : null,
                onPanUpdate: interactive && controller != null
                    ? (details) =>
                        _handlePointerMove(details.localPosition, gridPx)
                    : null,
                onPanEnd: interactive && controller != null
                    ? (_) => controller!.endDrag()
                    : null,
                onPanCancel: interactive && controller != null
                    ? () => controller!.endDrag()
                    : null,
                onTapUp: interactive && controller != null
                    ? (details) {
                        final cell = _offsetToCell(details.localPosition, gridPx);
                        if (cell == null) return;
                        final ep = puzzle.endpointNumberAt(cell);
                        final owner = controller!.pathOwnerAt(cell);
                        final targetNum = ep ?? owner;
                        if (targetNum != null) {
                          controller!.selectNumber(targetNum);
                        }
                      }
                    : null,
                child: CustomPaint(
                  size: Size(gridPx, gridPx),
                  painter: _ConnectBoardPainter(
                    puzzle: puzzle,
                    paths: paths,
                    activeNumber: activeNumber,
                    flashErrorCell: flashErrorCell,
                  ),
                ),
              );
            },
          ),
        );

        return Center(child: boardContainer);
      },
    );
  }
}

class _ConnectBoardPainter extends CustomPainter {
  final ConnectPuzzle puzzle;
  final Map<int, List<GridPoint>> paths;
  final int? activeNumber;
  final GridPoint? flashErrorCell;

  _ConnectBoardPainter({
    required this.puzzle,
    required this.paths,
    required this.activeNumber,
    required this.flashErrorCell,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = puzzle.size;
    final cellSize = size.width / n;
    final cellGap = (cellSize * 0.08).clamp(2.5, 5.0);
    final cellRadius = (cellSize * 0.2).clamp(6.0, 12.0);

    // Map each occupied cell to its owner number for subtle fill highlight
    final cellOwner = <GridPoint, int>{};
    for (final entry in paths.entries) {
      for (final p in entry.value) {
        cellOwner[p] = entry.key;
      }
    }

    // 1. Draw cells (playable, occupied tint, black blocked obstacles)
    for (int r = 0; r < n; r++) {
      for (int c = 0; c < n; c++) {
        final pt = GridPoint(r, c);
        final rect = Rect.fromLTWH(
          c * cellSize + cellGap / 2,
          r * cellSize + cellGap / 2,
          cellSize - cellGap,
          cellSize - cellGap,
        );
        final rrect = RRect.fromRectAndRadius(rect, Radius.circular(cellRadius));

        if (puzzle.isObstacle(pt)) {
          // Black blocked obstacle cell
          canvas.drawRRect(
            rrect,
            Paint()..color = const Color(0xFF020408),
          );
          canvas.drawRRect(
            rrect,
            Paint()
              ..color = const Color(0xFF1A2530)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2,
          );
          // Subtle X mark inside black obstacle so users recognize it immediately
          final pad = rect.width * 0.34;
          final xPaint = Paint()
            ..color = const Color(0xFF283542)
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(
            Offset(rect.left + pad, rect.top + pad),
            Offset(rect.right - pad, rect.bottom - pad),
            xPaint,
          );
          canvas.drawLine(
            Offset(rect.right - pad, rect.top + pad),
            Offset(rect.left + pad, rect.bottom - pad),
            xPaint,
          );
        } else {
          final owner = cellOwner[pt];
          final fillColor = owner != null
              ? ConnectColors.forNumber(owner).withValues(alpha: 0.14)
              : const Color(0xFF0B1F2E);
          canvas.drawRRect(rrect, Paint()..color = fillColor);

          final borderColor = flashErrorCell == pt
              ? const Color(0xFFFF3B5C)
              : (owner != null
                  ? ConnectColors.forNumber(owner).withValues(alpha: 0.35)
                  : const Color(0xFF153245));
          canvas.drawRRect(
            rrect,
            Paint()
              ..color = borderColor
              ..style = PaintingStyle.stroke
              ..strokeWidth = flashErrorCell == pt ? 2.0 : 1.0,
          );
        }
      }
    }

    // 2. Draw orthogonal glowing paths
    for (final entry in paths.entries) {
      final path = entry.value;
      if (path.length < 2) continue;
      final color = ConnectColors.forNumber(entry.key);
      final strokeW = (cellSize * 0.34).clamp(10.0, 22.0);

      final uiPath = Path();
      final firstCenter = _centerOf(path.first, cellSize);
      uiPath.moveTo(firstCenter.dx, firstCenter.dy);
      for (int i = 1; i < path.length; i++) {
        final c = _centerOf(path[i], cellSize);
        uiPath.lineTo(c.dx, c.dy);
      }

      // Soft outer glow
      canvas.drawPath(
        uiPath,
        Paint()
          ..color = color.withValues(alpha: 0.32)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW * 1.45
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );

      // Solid vibrant neon core tube
      canvas.drawPath(
        uiPath,
        Paint()
          ..color = color.withValues(alpha: 0.92)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // 3. Draw Number endpoint badges
    for (final pair in puzzle.pairs) {
      final color = ConnectColors.forNumber(pair.number);
      final isHighlighted = activeNumber == pair.number;
      final path = paths[pair.number];
      final isConnected = path != null &&
          path.length >= 2 &&
          ((path.first == pair.start && path.last == pair.end) ||
              (path.first == pair.end && path.last == pair.start));

      for (final endpoint in [pair.start, pair.end]) {
        final center = _centerOf(endpoint, cellSize);
        final badgeSize = cellSize * (isHighlighted ? 0.72 : 0.66);
        final rect = Rect.fromCenter(
          center: center,
          width: badgeSize,
          height: badgeSize,
        );
        final rrect = RRect.fromRectAndRadius(
          rect,
          Radius.circular((badgeSize * 0.28).clamp(6.0, 12.0)),
        );

        // Glow under badge
        canvas.drawRRect(
          rrect,
          Paint()
            ..color = color.withValues(alpha: isConnected || isHighlighted ? 0.6 : 0.32)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );

        canvas.drawRRect(rrect, Paint()..color = color);

        if (isConnected) {
          canvas.drawRRect(
            rrect,
            Paint()
              ..color = Colors.white.withValues(alpha: 0.85)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6,
          );
        }

        // Crisp centered number label
        final useDarkText = color.computeLuminance() > 0.58;
        final textPainter = TextPainter(
          text: TextSpan(
            text: '${pair.number}',
            style: TextStyle(
              color: useDarkText ? const Color(0xFF04121D) : Colors.white,
              fontSize: (cellSize * 0.38).clamp(13.0, 24.0),
              fontWeight: FontWeight.w900,
              height: 1.0,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(
          canvas,
          Offset(
            center.dx - textPainter.width / 2,
            center.dy - textPainter.height / 2,
          ),
        );
      }
    }
  }

  Offset _centerOf(GridPoint p, double cellSize) {
    return Offset(
      (p.col + 0.5) * cellSize,
      (p.row + 0.5) * cellSize,
    );
  }

  @override
  bool shouldRepaint(covariant _ConnectBoardPainter oldDelegate) {
    return oldDelegate.puzzle != puzzle ||
        oldDelegate.paths != paths ||
        oldDelegate.activeNumber != activeNumber ||
        oldDelegate.flashErrorCell != flashErrorCell;
  }
}
