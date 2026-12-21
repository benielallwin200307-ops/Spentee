import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../games/connect/connect_models.dart';
import '../../games/memora/memora_models.dart';
import '../../services/connect_service.dart';
import '../../services/memora_service.dart';
import '../../services/numix_service.dart';
import '../../theme/app_theme.dart';
import '../connect/connect_ui_shared.dart';
import 'memora_leaderboard_screen.dart';
import 'memora_play_screen.dart';
import 'memora_result_screen.dart';
import 'memora_tutorial_screen.dart';

class MemoraIntroScreen extends StatefulWidget {
  final String uid;
  final String displayName;
  final MemoraDailyState? initialDailyState;

  const MemoraIntroScreen({
    super.key,
    required this.uid,
    required this.displayName,
    this.initialDailyState,
  });

  @override
  State<MemoraIntroScreen> createState() => _MemoraIntroScreenState();
}

class _MemoraIntroScreenState extends State<MemoraIntroScreen> {
  MemoraDailyState? _state;
  bool _loading = true;
  bool _starting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final activeKey = ConnectSchedule.activeDateKeyAt(
      MemoraService.instance.currentTime().toUtc(),
    );
    final initial = widget.initialDailyState;
    _state = (initial != null && initial.challenge.dateKey == activeKey)
        ? initial
        : null;
    _refreshState(silent: _state != null);
  }

  Future<void> _refreshState({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final fresh = await MemoraService.instance.getDailyState(
        uid: widget.uid,
        displayName: widget.displayName,
      );
      if (!mounted) return;
      setState(() {
        _state = fresh;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_state == null) {
          _error = e is ConnectApiException
              ? e.message
              : 'Unable to load Memora Daily Challenge.';
        }
      });
    }
  }

  Future<void> _startOrResume() async {
    final daily = _state;
    if (daily == null || _starting) return;

    if (daily.attempt.isCompleted && daily.result != null) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => MemoraResultScreen(
            uid: widget.uid,
            displayName: widget.displayName,
            dailyState: daily,
            result: daily.result!,
          ),
        ),
      );
      return;
    }

    setState(() => _starting = true);
    try {
      final started = await MemoraService.instance.startAttempt(
        uid: widget.uid,
        displayName: widget.displayName,
      );
      if (!mounted) return;
      final fresh = MemoraDailyState(
        challenge: started.challenge,
        cards: started.cards,
        profile: daily.profile,
        attempt: started.attempt,
        result: daily.result,
        serverNowMs: started.serverNowMs,
        nextPublishAtMs: daily.nextPublishAtMs,
        isLocalPreview: started.isLocalPreview,
      );
      setState(() {
        _state = fresh;
        _starting = false;
      });
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MemoraPlayScreen(
            uid: widget.uid,
            displayName: widget.displayName,
            dailyState: fresh,
            cards: started.cards,
            attempt: started.attempt,
          ),
        ),
      );
      if (mounted) {
        _refreshState();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _starting = false);
      if (e is ConnectApiException && e.code == 'already_completed') {
        _refreshState();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ConnectApiException ? e.message : 'Unable to start Memora.',
          ),
          backgroundColor: AppTheme.accentPink,
        ),
      );
    }
  }

  Future<void> _activateLocalPreview() async {
    if (kReleaseMode) return;
    try {
      final ok = await MemoraService.instance.enableLocalPreviewMode(
        uid: widget.uid,
      );
      if (ok) {
        try {
          await ConnectService.instance.enableLocalPreviewMode(
            uid: widget.uid,
          );
          await NumixService.instance.enableLocalPreviewMode(
            uid: widget.uid,
          );
        } catch (_) {}
      }
      if (mounted) {
        _refreshState();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ConnectApiException
                ? e.message
                : 'Sign in first to open Local Dev Preview.',
          ),
          backgroundColor: AppTheme.accentPink,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: ConnectBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    ConnectSquareIconButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                    ConnectSquareIconButton(
                      icon: Icons.leaderboard_outlined,
                      tooltip: 'Leaderboard',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => MemoraLeaderboardScreen(
                            uid: widget.uid,
                            displayName: widget.displayName,
                            dateKey: _state?.challenge.dateKey,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConnectSquareIconButton(
                      key: const ValueKey('memora_help_button'),
                      icon: Icons.help_outline_rounded,
                      tooltip: 'How to play',
                      onTap: () => showMemoraInstructionsSheet(context),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading && _state == null
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: AppTheme.primaryMint,
                        ),
                      )
                    : _error != null && _state == null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.cloud_off_rounded,
                                    color: AppTheme.textGrey,
                                    size: 46,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  ElevatedButton(
                                    onPressed: _refreshState,
                                    child: const Text('Try Again'),
                                  ),
                                  if (!kReleaseMode) ...[
                                    const SizedBox(height: 10),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppTheme.accentAmber,
                                        side: const BorderSide(
                                          color: AppTheme.accentAmber,
                                        ),
                                      ),
                                      onPressed: _activateLocalPreview,
                                      icon: const Icon(Icons.science_rounded),
                                      label: const Text('Play Local Dev Preview'),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          )
                        : _buildContent(_state!),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(MemoraDailyState daily) {
    final challenge = daily.challenge;
    final attempt = daily.attempt;
    final isCompleted = attempt.isCompleted && daily.result != null;
    final isInProgress = attempt.isInProgress;

    final String buttonLabel;
    final IconData buttonIcon;
    if (isCompleted) {
      buttonLabel = "View Today's Result";
      buttonIcon = Icons.emoji_events_outlined;
    } else if (isInProgress) {
      buttonLabel = 'Resume Challenge';
      buttonIcon = Icons.play_arrow_rounded;
    } else {
      buttonLabel = 'Start Game';
      buttonIcon = Icons.play_arrow_rounded;
    }

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
      child: Column(
        children: [
          if (daily.isLocalPreview || MemoraService.instance.isLocalPreviewActive)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF221A08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.accentAmber),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.science_rounded,
                    color: AppTheme.accentAmber,
                    size: 16,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Local Dev Preview — Local test challenge only',
                      style: TextStyle(
                        color: Color(0xFFFFE082),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const MemoraIconBadge(size: 80),
          const SizedBox(height: 16),
          const Text(
            'Memora',
            style: TextStyle(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Daily Challenge',
            style: TextStyle(
              color: AppTheme.textGrey,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFF10132C),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF2C2A63)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.calendar_today_rounded,
                  size: 15,
                  color: Color(0xFFC084FC),
                ),
                const SizedBox(width: 8),
                Text(
                  'Today, ${ConnectSchedule.formatShortDateLabel(challenge.dateKey)}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
            decoration: BoxDecoration(
              color: const Color(0xFF0A1426).withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFF2B2457), width: 1.2),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      const Icon(
                        Icons.bar_chart_rounded,
                        color: AppTheme.primaryMint,
                        size: 24,
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Difficulty',
                        style: TextStyle(
                          color: AppTheme.textGrey,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        challenge.difficulty.label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 1,
                  height: 56,
                  color: const Color(0xFF1F2A4D),
                ),
                Expanded(
                  child: Column(
                    children: [
                      const Icon(
                        Icons.grid_view_rounded,
                        color: Color(0xFFC084FC),
                        size: 24,
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Grid Size',
                        style: TextStyle(
                          color: AppTheme.textGrey,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        challenge.gridLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF071324),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF1D2C4A)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _MemoraMeta(
                  label: 'Pairs',
                  value: '${challenge.totalPairs} pairs',
                ),
                const _MemoraMeta(label: 'Reveal', value: '2 cards'),
                _MemoraMeta(
                  label: 'Attempts',
                  value: isCompleted ? 'Done' : '1 / day',
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: ElevatedButton.icon(
              key: const ValueKey('memora_start_button'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryMint,
                foregroundColor: AppTheme.bgDark,
                elevation: 8,
                shadowColor: AppTheme.primaryMint.withValues(alpha: 0.45),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              onPressed: _starting ? null : _startOrResume,
              icon: Icon(buttonIcon, size: 22),
              label: Text(
                _starting ? 'Preparing Cards...' : buttonLabel,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            isCompleted
                ? 'Official daily attempt completed. New Memora grid unlocks at 12:00 PM IST.'
                : 'Timer starts when you begin. Matched pairs save automatically if you exit.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.textGrey,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _MemoraMeta extends StatelessWidget {
  final String label;
  final String value;

  const _MemoraMeta({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(color: AppTheme.textGrey, fontSize: 11.5),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
