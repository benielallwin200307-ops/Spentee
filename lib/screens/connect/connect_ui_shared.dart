import 'package:flutter/material.dart';
import '../../games/connect/connect_generator.dart';
import '../../games/connect/connect_models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/connect_board_widget.dart';

/// Shared dark-navy + deep-teal radial background matching Spentee & the Connect UI theme.
class ConnectBackground extends StatelessWidget {
  final Widget child;

  const ConnectBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0.0, 1.05),
          radius: 1.35,
          colors: [
            Color(0xFF063B3A),
            Color(0xFF021A26),
            AppTheme.bgDark,
          ],
          stops: [0.0, 0.55, 1.0],
        ),
      ),
      child: child,
    );
  }
}

/// Custom diagonal connected-nodes icon badge for Spentee Connect.
class ConnectIconBadge extends StatelessWidget {
  final double size;

  const ConnectIconBadge({super.key, this.size = 76});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF052424),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(
          color: AppTheme.primaryMint.withValues(alpha: 0.72),
          width: 1.6,
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primaryMint.withValues(alpha: 0.22),
            blurRadius: 18,
            spreadRadius: 1,
          ),
        ],
      ),
      child: CustomPaint(
        painter: _ConnectNodesIconPainter(),
      ),
    );
  }
}

class _ConnectNodesIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p1 = Offset(size.width * 0.30, size.height * 0.70);
    final p2 = Offset(size.width * 0.70, size.height * 0.30);

    canvas.drawLine(
      p1,
      p2,
      Paint()
        ..color = AppTheme.primaryMint.withValues(alpha: 0.38)
        ..strokeWidth = size.width * 0.12
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    canvas.drawLine(
      p1,
      p2,
      Paint()
        ..color = AppTheme.primaryMint
        ..strokeWidth = size.width * 0.085
        ..strokeCap = StrokeCap.round,
    );

    final nodePaint = Paint()..color = AppTheme.primaryMint;
    canvas.drawCircle(p1, size.width * 0.105, nodePaint);
    canvas.drawCircle(p2, size.width * 0.105, nodePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class ConnectSquareIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final Color iconColor;

  const ConnectSquareIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.iconColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    final btn = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: const Color(0xFF071A27),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: const Color(0xFF143C4A),
            width: 1,
          ),
        ),
        child: Icon(icon, color: iconColor, size: 18),
      ),
    );
    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

/// Reusable rules list shared by Tutorial screen and the ? Info bottom sheet.
class ConnectRulesListCard extends StatelessWidget {
  const ConnectRulesListCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF071B26).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF0F4C44), width: 1.2),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'How to play',
            style: TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          SizedBox(height: 14),
          _RuleRow(
            icon: Icons.filter_1_rounded,
            text: 'Connect matching numbers (e.g. 1 to 1, 2 to 2).',
          ),
          SizedBox(height: 12),
          _RuleRow(
            icon: Icons.timeline_rounded,
            text: 'Draw paths horizontally or vertically only. No diagonals.',
          ),
          SizedBox(height: 12),
          _RuleRow(
            icon: Icons.block_rounded,
            text:
                'Black blocked cells cannot be used. Paths cannot cross or overlap.',
          ),
          SizedBox(height: 12),
          _RuleRow(
            icon: Icons.grid_on_rounded,
            text: 'Fill every playable empty cell to complete the puzzle.',
          ),
        ],
      ),
    );
  }
}

class _RuleRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _RuleRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: const Color(0xFF052A26),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF0F5948), width: 1),
          ),
          child: Icon(icon, color: AppTheme.primaryMint, size: 17),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: Color(0xFFCBD9E4),
              fontSize: 13.5,
              height: 1.35,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

/// Bottom sheet displaying Connect rules & sample preview when tapping `?` in-game.
Future<void> showConnectInstructionsSheet(BuildContext context) {
  final sample = ConnectPuzzleGenerator.tutorialSamplePuzzle();
  const samplePaths = {
    1: [GridPoint(0, 0), GridPoint(1, 0)],
  };

  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) {
      return Container(
        decoration: const BoxDecoration(
          color: Color(0xFF061622),
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(
            top: BorderSide(color: Color(0xFF14524A), width: 1.2),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFF28475B),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Connect Rules',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'One official daily challenge at 12:00 PM IST.',
                  style: TextStyle(color: AppTheme.textGrey, fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                ConnectBoardWidget(
                  puzzle: sample,
                  paths: samplePaths,
                  interactive: false,
                  maxBoardSize: 170,
                ),
                const SizedBox(height: 14),
                const ConnectRulesListCard(),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryMint,
                      foregroundColor: AppTheme.bgDark,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text(
                      'Got It',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Compact LinkedIn-style thumbs-up Like control for Friends leaderboard rows.
///
/// Renders only on the Friends leaderboard tab:
/// - For eligible friends (`!isCurrentUser`), renders a compact interactive pill
///   showing a thumbs-up icon and the Like count.
/// - For the current user's own row (`isCurrentUser == true`), tapping/liking is
///   never permitted; if friends have liked their score (`likeCount > 0`), it
///   renders a non-interactive read-only badge (`Icons.thumb_up_alt_outlined`),
///   otherwise nothing.
class FriendResultLikeButton extends StatelessWidget {
  final String targetUid;
  final int likeCount;
  final bool liked;
  final bool isCurrentUser;
  final bool busy;
  final VoidCallback? onTap;

  const FriendResultLikeButton({
    super.key,
    required this.targetUid,
    required this.likeCount,
    required this.liked,
    required this.isCurrentUser,
    this.busy = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final safeCount = likeCount < 0 ? 0 : likeCount;

    if (isCurrentUser) {
      if (safeCount <= 0) {
        return const SizedBox.shrink();
      }
      return Container(
        key: ValueKey('like_received_$targetUid'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF06252E),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: const Color(0xFF13454E)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.thumb_up_alt_outlined,
              size: 13.5,
              color: Color(0xFF9FB4C2),
            ),
            const SizedBox(width: 4),
            Text(
              '$safeCount',
              style: const TextStyle(
                color: Color(0xFF9FB4C2),
                fontSize: 12,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('like_btn_$targetUid'),
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: liked ? const Color(0xFF063B32) : const Color(0xFF082030),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: liked ? AppTheme.primaryMint : const Color(0xFF1B455B),
              width: liked ? 1.2 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                liked
                    ? Icons.thumb_up_alt_rounded
                    : Icons.thumb_up_alt_outlined,
                size: 14,
                color: liked ? AppTheme.primaryMint : const Color(0xFF9FB4C2),
              ),
              const SizedBox(width: 4),
              Text(
                '$safeCount',
                key: ValueKey('like_count_$targetUid'),
                style: TextStyle(
                  color: liked ? AppTheme.primaryMint : const Color(0xFFCBD9E4),
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
