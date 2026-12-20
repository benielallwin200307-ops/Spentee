import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../games/connect/connect_models.dart';
import '../../games/memora/memora_models.dart';
import '../../theme/app_theme.dart';
import '../connect/connect_ui_shared.dart';
import 'memora_leaderboard_screen.dart';

class MemoraResultScreen extends StatefulWidget {
  final String uid;
  final String displayName;
  final MemoraDailyState dailyState;
  final MemoraResultSummary result;

  const MemoraResultScreen({
    super.key,
    required this.uid,
    required this.displayName,
    required this.dailyState,
    required this.result,
  });

  @override
  State<MemoraResultScreen> createState() => _MemoraResultScreenState();
}

class _MemoraResultScreenState extends State<MemoraResultScreen> {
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
    final text =
        '${prefix}Spentee Memora (${ConnectSchedule.formatShortDateLabel(r.dateKey)})\n'
        'Difficulty: ${r.difficulty.label} (${r.gridLabel})\n'
        'Pairs: ${r.matchedPairsCount}/${r.matchedPairsCount}\n'
        'Moves: ${r.movesCount}\n'
        'Time: ${ConnectSchedule.formatDurationClock(r.completionTimeMs)}\n'
        'Global Rank: $rankLabel';

    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Memora result copied to clipboard!'),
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
                        color: const Color(0xFF14112E),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFA855F7).withValues(alpha: 0.6),
                        ),
                      ),
                      child: Text(
                        'Memora • ${r.difficulty.label} (${r.gridLabel})',
                        style: const TextStyle(
                          color: Color(0xFFC084FC),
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
                    color: const Color(0xFF1F1D0E),
                    border: Border.all(
                      color: AppTheme.accentYellow.withValues(alpha: 0.65),
                      width: 1.5,
                    ),
                  ),
                  child: const Icon(
                    Icons.emoji_events_rounded,
                    color: AppTheme.accentYellow,
                    size: 46,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  r.isLocalPreview
                      ? 'Local Test Result (Dev Preview)'
                      : 'Memora Challenge Complete!',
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
                      : 'Sharp recall, ${profile.displayName}!',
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
                    color: const Color(0xFF0A1426).withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: const Color(0xFF2B2457),
                      width: 1.3,
                    ),
                  ),
                  child: Column(
                    children: [
                      _MetricLine(
                        label: 'Matched Pairs',
                        value:
                            '${r.matchedPairsCount} / ${r.matchedPairsCount}',
                        valueColor: AppTheme.primaryMint,
                      ),
                      const Divider(color: Color(0xFF1B2344), height: 20),
                      _MetricLine(
                        label: 'Total Moves',
                        value: '${r.movesCount}',
                      ),
                      const Divider(color: Color(0xFF1B2344), height: 20),
                      _MetricLine(
                        label: 'Completion Time',
                        value: ConnectSchedule.formatDurationClock(
                          r.completionTimeMs,
                        ),
                      ),
                      const Divider(color: Color(0xFF1B2344), height: 20),
                      _MetricLine(
                        label: 'Personal Best',
                        value: r.personalBestMs != null
                            ? ConnectSchedule.formatDurationClock(
                                r.personalBestMs!,
                              )
                            : '--:--',
                      ),
                      const Divider(color: Color(0xFF1B2344), height: 20),
                      _MetricLine(
                        label: 'Global Rank',
                        value: r.isLocalPreview
                            ? 'Local Test'
                            : (r.globalRank != null
                                ? '#${r.globalRank}${r.totalPlayers > 0 ? ' / ${r.totalPlayers}' : ''}'
                                : '--'),
                        valueColor: r.isLocalPreview
                            ? AppTheme.accentAmber
                            : AppTheme.primaryMint,
                      ),
                      const Divider(color: Color(0xFF1B2344), height: 20),
                      _MetricLine(
                        label: 'Friends Rank',
                        value: r.isLocalPreview
                            ? 'Local Test'
                            : (r.friendsRank != null
                                ? '#${r.friendsRank}${r.friendsTotal > 0 ? ' / ${r.friendsTotal}' : ''}'
                                : '--'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A1426),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFF202A4B)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.schedule_rounded,
                        color: Color(0xFFC084FC),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Next Memora Challenge in ${ConnectSchedule.formatCountdown(_untilNext)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton.icon(
                    key: const ValueKey('memora_view_leaderboard_btn'),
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
                          builder: (_) => MemoraLeaderboardScreen(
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
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFF2E3861)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onPressed: _shareResult,
                    icon: const Icon(Icons.share_outlined, size: 18),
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
  final Color? valueColor;

  const _MetricLine({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppTheme.textGrey,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            color: valueColor ?? Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
