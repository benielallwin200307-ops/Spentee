import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../games/connect/connect_models.dart';
import '../../theme/app_theme.dart';
import 'connect_leaderboard_screen.dart';
import 'connect_ui_shared.dart';

/// Official daily completion screen showing verified time, global & friends ranks,
/// personal best, streak progress, and share action (one official attempt only).
class ConnectResultScreen extends StatefulWidget {
  final String uid;
  final String displayName;
  final ConnectDailyState dailyState;
  final ConnectResultSummary result;

  const ConnectResultScreen({
    super.key,
    required this.uid,
    required this.displayName,
    required this.dailyState,
    required this.result,
  });

  @override
  State<ConnectResultScreen> createState() => _ConnectResultScreenState();
}

class _ConnectResultScreenState extends State<ConnectResultScreen> {
  Timer? _countdownTimer;
  late Duration _untilNext;

  @override
  void initState() {
    super.initState();
    _untilNext = _computeRemaining();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _untilNext = _computeRemaining();
      });
    });
  }

  Duration _computeRemaining() {
    final nextMs = widget.dailyState.nextPublishAtMs;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final diff = nextMs - nowMs;
    return diff > 0 ? Duration(milliseconds: diff) : Duration.zero;
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  Future<void> _shareResult() async {
    final r = widget.result;
    final prefix = r.isLocalPreview
        ? '[LOCAL TEST RESULT — DEV PREVIEW]\n'
        : '';
    final rankLabel = r.isLocalPreview
        ? 'Local Preview'
        : (r.globalRank != null ? '#${r.globalRank}' : 'Ranked');
    final friendLabel = r.friendsRank != null && !r.isLocalPreview
        ? ' | Friends #${r.friendsRank}'
        : '';
    final text = '${prefix}Spentee Connect (${ConnectSchedule.formatShortDateLabel(r.dateKey)})\n'
        'Difficulty: ${r.difficulty.label} (${r.gridSize}x${r.gridSize})\n'
        'Time: ${ConnectSchedule.formatDurationClock(r.completionTimeMs)}\n'
        'Global Rank: $rankLabel$friendLabel\n'
        'Spentee ID: ${widget.dailyState.profile.spenteeId}';

    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Result summary copied! Ready to share with friends.'),
        backgroundColor: Color(0xFF0A2A28),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final profile = widget.dailyState.profile;
    final streak = profile.currentStreak;
    final days = const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: ConnectBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 26),
            child: Column(
              children: [
                Row(
                  children: [
                    ConnectSquareIconButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF062524),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppTheme.primaryMint.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        '${r.difficulty.label} • ${r.gridSize}×${r.gridSize}',
                        style: const TextStyle(
                          color: AppTheme.primaryMint,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // Trophy Badge
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF1F1D0E),
                    border: Border.all(
                      color: AppTheme.accentYellow.withValues(alpha: 0.65),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.accentYellow.withValues(alpha: 0.25),
                        blurRadius: 24,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.emoji_events_rounded,
                    color: AppTheme.accentYellow,
                    size: 48,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  r.isLocalPreview
                      ? 'Local Test Result (Dev Preview)'
                      : 'Daily Challenge Complete!',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  r.isLocalPreview
                      ? 'Solved locally on device. Official ranking begins once Cloud Functions are deployed.'
                      : 'Well played, ${profile.displayName}! Official time locked in.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppTheme.textGrey,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 18),

                // Stats card matching mockup
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 18,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF071B26).withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: const Color(0xFF105249),
                      width: 1.3,
                    ),
                  ),
                  child: Column(
                    children: [
                      _ResultMetricRow(
                        icon: Icons.timer_outlined,
                        iconColor: AppTheme.primaryMint,
                        label: 'Your Time',
                        value: ConnectSchedule.formatDurationClock(
                          r.completionTimeMs,
                        ),
                      ),
                      const Divider(color: Color(0xFF123042), height: 22),
                      _ResultMetricRow(
                        icon: Icons.bar_chart_rounded,
                        iconColor: AppTheme.primaryMint,
                        label: 'Global Rank',
                        value: r.isLocalPreview
                            ? 'Local Test'
                            : (r.globalRank != null
                                ? '#${r.globalRank}${r.totalPlayers > 0 ? ' / ${r.totalPlayers}' : ''}'
                                : '—'),
                      ),
                      const Divider(color: Color(0xFF123042), height: 22),
                      _ResultMetricRow(
                        icon: Icons.groups_rounded,
                        iconColor: AppTheme.accentCyan,
                        label: 'Friends Rank',
                        value: r.isLocalPreview
                            ? 'Local Test'
                            : (r.friendsRank != null
                                ? '#${r.friendsRank}'
                                : 'No friends ranked'),
                      ),
                      const Divider(color: Color(0xFF123042), height: 22),
                      _ResultMetricRow(
                        icon: Icons.star_outline_rounded,
                        iconColor: AppTheme.accentYellow,
                        label: 'Personal Best',
                        value: r.personalBestMs != null
                            ? ConnectSchedule.formatDurationClock(
                                r.personalBestMs!,
                              )
                            : ConnectSchedule.formatDurationClock(
                                r.completionTimeMs,
                              ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // Streak + Weekly Mon..Sun + Next Challenge Countdown
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF061622),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF123447)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.local_fire_department_rounded,
                            color: AppTheme.accentOrange,
                            size: 22,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '$streak Day Streak',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: days.map((day) {
                          final done = profile.weeklyCompleted[day] == true;
                          return Column(
                            children: [
                              Text(
                                day,
                                style: const TextStyle(
                                  color: AppTheme.textGrey,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: done
                                      ? AppTheme.primaryMint
                                      : const Color(0xFF0A1E2D),
                                  border: Border.all(
                                    color: done
                                        ? AppTheme.primaryMint
                                        : const Color(0xFF1B3A4E),
                                  ),
                                ),
                                child: done
                                    ? const Icon(
                                        Icons.check_rounded,
                                        color: AppTheme.bgDark,
                                        size: 16,
                                      )
                                    : null,
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Next Challenge at 12:00 PM IST • ${ConnectSchedule.formatCountdown(_untilNext)}',
                        style: const TextStyle(
                          color: AppTheme.primaryMint,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // Primary CTA: View Leaderboard
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton.icon(
                    key: const ValueKey('connect_view_leaderboard_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryMint,
                      foregroundColor: AppTheme.bgDark,
                      elevation: 6,
                      shadowColor: AppTheme.primaryMint.withValues(alpha: 0.45),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ConnectLeaderboardScreen(
                            uid: widget.uid,
                            displayName: widget.displayName,
                            dateKey: r.dateKey,
                            spenteeId: profile.spenteeId,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.leaderboard_rounded),
                    label: const Text(
                      'View Leaderboard',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                // Secondary CTA: Share Result (No Play Again - 1 attempt per day!)
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: OutlinedButton.icon(
                    key: const ValueKey('connect_share_result_btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFF19534B)),
                      backgroundColor: const Color(0xFF071A27),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: _shareResult,
                    icon: const Icon(Icons.share_rounded, size: 19),
                    label: const Text(
                      'Share Result',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultMetricRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;

  const _ResultMetricRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: iconColor, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: Color(0xFFCCDBE6),
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
