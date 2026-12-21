import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../games/connect/connect_models.dart';
import '../../games/numix/numix_models.dart';
import '../../theme/app_theme.dart';
import '../connect/connect_ui_shared.dart';
import 'numix_leaderboard_screen.dart';

class NumixResultScreen extends StatefulWidget {
  final String uid;
  final String displayName;
  final NumixDailyState dailyState;
  final NumixResultSummary result;

  const NumixResultScreen({
    super.key,
    required this.uid,
    required this.displayName,
    required this.dailyState,
    required this.result,
  });

  @override
  State<NumixResultScreen> createState() => _NumixResultScreenState();
}

class _NumixResultScreenState extends State<NumixResultScreen> {
  Timer? _timer;
  late Duration _untilNext;

  @override
  void initState() {
    super.initState();
    _untilNext = _computeRemaining();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _untilNext = _computeRemaining());
    });
  }

  Duration _computeRemaining() {
    final diff =
        widget.dailyState.nextPublishAtMs - DateTime.now().millisecondsSinceEpoch;
    return diff > 0 ? Duration(milliseconds: diff) : Duration.zero;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _shareResult() async {
    final r = widget.result;
    final prefix =
        r.isLocalPreview ? '[LOCAL TEST RESULT — DEV PREVIEW]\n' : '';
    final rankLabel = r.isLocalPreview
        ? 'Local Preview'
        : (r.globalRank != null ? '#${r.globalRank}' : 'Ranked');
    final statusText = r.isFailed ? 'Failed' : 'Completed';
    final text = '${prefix}Spentee Numix (${ConnectSchedule.formatShortDateLabel(r.dateKey)})\n'
        'Difficulty: ${r.difficulty.label}\n'
        'Status: $statusText\n'
        'Score: ${r.correctCount}/${r.totalQuestions} (Wrong: ${r.incorrectCount}, Lives used: ${r.livesUsed}/${r.maxLives})\n'
        'Time: ${ConnectSchedule.formatDurationClock(r.completionTimeMs)}\n'
        'Global Rank: $rankLabel';

    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Numix result copied to clipboard!'),
        backgroundColor: Color(0xFF0A2A28),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final profile = widget.dailyState.profile;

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
                          color: const Color(0xFF38BDF8).withValues(alpha: 0.6),
                        ),
                      ),
                      child: Text(
                        'Numix • ${r.difficulty.label}',
                        style: const TextStyle(
                          color: Color(0xFF38BDF8),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: r.isFailed
                        ? const Color(0xFF28121C)
                        : const Color(0xFF1F1D0E),
                    border: Border.all(
                      color: (r.isFailed
                              ? AppTheme.accentPink
                              : AppTheme.accentYellow)
                          .withValues(alpha: 0.65),
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    r.isFailed
                        ? Icons.heart_broken_rounded
                        : Icons.emoji_events_rounded,
                    color: r.isFailed
                        ? AppTheme.accentPink
                        : AppTheme.accentYellow,
                    size: 44,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  r.isLocalPreview
                      ? 'Local Test Result (Dev Preview)'
                      : (r.isFailed
                          ? 'Numix Challenge Failed'
                          : 'Numix Challenge Complete!'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  r.isLocalPreview
                      ? 'Completed locally on device. Official ranking starts after Firebase deploy.'
                      : (r.isFailed
                          ? 'All ${r.maxLives} lives used, ${profile.displayName}. Your score is recorded!'
                          : 'Great math focus, ${profile.displayName}!'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppTheme.textGrey,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 18),

                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF071B26).withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: const Color(0xFF154E66),
                      width: 1.3,
                    ),
                  ),
                  child: Column(
                    children: [
                      _MetricLine(
                        label: 'Challenge Status',
                        value: r.isFailed ? 'Failed' : 'Completed',
                        valueColor: r.isFailed
                            ? AppTheme.accentPink
                            : AppTheme.primaryMint,
                      ),
                      const Divider(color: Color(0xFF123042), height: 20),
                      _MetricLine(
                        label: 'Correct Answers',
                        value: '${r.correctCount}/${r.totalQuestions}',
                        valueColor: AppTheme.primaryMint,
                      ),
                      const Divider(color: Color(0xFF123042), height: 20),
                      _MetricLine(
                        label: 'Wrong Answers',
                        value: '${r.incorrectCount}',
                        valueColor: r.incorrectCount > 0
                            ? AppTheme.accentPink
                            : Colors.white,
                      ),
                      const Divider(color: Color(0xFF123042), height: 20),
                      _MetricLine(
                        label: 'Lives Used',
                        value: '${r.livesUsed} / ${r.maxLives}',
                        valueColor: r.livesUsed >= r.maxLives
                            ? AppTheme.accentPink
                            : Colors.white,
                      ),
                      const Divider(color: Color(0xFF123042), height: 20),
                      _MetricLine(
                        label: 'Time Taken',
                        value: ConnectSchedule.formatDurationClock(
                          r.completionTimeMs,
                        ),
                      ),
                      const Divider(color: Color(0xFF123042), height: 20),
                      _MetricLine(
                        label: 'Global Rank',
                        value: r.isLocalPreview
                            ? 'Local Test'
                            : (r.globalRank != null
                                ? '#${r.globalRank}${r.totalPlayers > 0 ? ' / ${r.totalPlayers}' : ''}'
                                : '—'),
                      ),
                      const Divider(color: Color(0xFF123042), height: 20),
                      _MetricLine(
                        label: 'Friends Rank',
                        value: r.isLocalPreview
                            ? 'Local Test'
                            : (r.friendsRank != null
                                ? '#${r.friendsRank}'
                                : 'No friends ranked'),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                Text(
                  'Next Numix at 12:00 PM IST • ${ConnectSchedule.formatCountdown(_untilNext)}',
                  style: const TextStyle(
                    color: AppTheme.primaryMint,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),

                const SizedBox(height: 18),

                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton.icon(
                    key: const ValueKey('numix_view_leaderboard_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryMint,
                      foregroundColor: AppTheme.bgDark,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => NumixLeaderboardScreen(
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
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: OutlinedButton.icon(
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

class _MetricLine extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _MetricLine({
    required this.label,
    required this.value,
    this.valueColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: Color(0xFFCCDBE6),
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontSize: 17,
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
