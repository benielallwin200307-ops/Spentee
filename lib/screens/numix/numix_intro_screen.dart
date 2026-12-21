import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../games/connect/connect_models.dart';
import '../../games/numix/numix_models.dart';
import '../../services/connect_service.dart';
import '../../services/memora_service.dart';
import '../../services/numix_service.dart';
import '../../theme/app_theme.dart';
import '../connect/connect_ui_shared.dart';
import 'numix_leaderboard_screen.dart';
import 'numix_play_screen.dart';
import 'numix_result_screen.dart';
import 'numix_tutorial_screen.dart';

class NumixIntroScreen extends StatefulWidget {
  final String uid;
  final String displayName;
  final NumixDailyState? initialDailyState;

  const NumixIntroScreen({
    super.key,
    required this.uid,
    required this.displayName,
    this.initialDailyState,
  });

  @override
  State<NumixIntroScreen> createState() => _NumixIntroScreenState();
}

class _NumixIntroScreenState extends State<NumixIntroScreen> {
  NumixDailyState? _state;
  bool _loading = true;
  bool _starting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final activeKey = ConnectSchedule.activeDateKeyAt(
      NumixService.instance.currentTime().toUtc(),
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
      final fresh = await NumixService.instance.getDailyState(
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
              : 'Unable to load Numix Daily Challenge.';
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
          builder: (_) => NumixResultScreen(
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
      final attempt = await NumixService.instance.startAttempt(
        uid: widget.uid,
        displayName: widget.displayName,
      );
      if (!mounted) return;
      final refreshed = await NumixService.instance.getDailyState(
        uid: widget.uid,
        displayName: widget.displayName,
      );
      if (!mounted) return;
      setState(() => _starting = false);
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => NumixPlayScreen(
            uid: widget.uid,
            displayName: widget.displayName,
            dailyState: refreshed,
            attempt: attempt,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _starting = false);
      final msg = e is ConnectApiException
          ? e.message
          : 'Could not start Numix challenge.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppTheme.accentPink,
          behavior: SnackBarBehavior.floating,
        ),
      );
      if (e is ConnectApiException && e.code == 'already_completed') {
        _refreshState(silent: false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final daily = _state;
    final challenge = daily?.challenge;

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: ConnectBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    ConnectSquareIconButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    Row(
                      children: [
                        ConnectSquareIconButton(
                          icon: Icons.leaderboard_rounded,
                          iconColor: AppTheme.primaryMint,
                          tooltip: 'Leaderboard',
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => NumixLeaderboardScreen(
                                  uid: widget.uid,
                                  displayName: widget.displayName,
                                  dateKey: challenge?.dateKey,
                                  spenteeId: daily?.profile.spenteeId,
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(width: 8),
                        ConnectSquareIconButton(
                          icon: Icons.help_outline_rounded,
                          tooltip: 'How to Play',
                          onTap: () => showNumixInstructionsSheet(context),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading && daily == null
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: AppTheme.primaryMint,
                        ),
                      )
                    : _error != null && daily == null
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
                                      color: AppTheme.textGrey,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  ElevatedButton(
                                    onPressed: () =>
                                        _refreshState(silent: false),
                                    child: const Text('Retry'),
                                  ),
                                  if (!kReleaseMode &&
                                      NumixService.canEnableLocalPreview()) ...[
                                    const SizedBox(height: 10),
                                    OutlinedButton.icon(
                                      key: const ValueKey(
                                        'numix_intro_dev_preview_btn',
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppTheme.primaryMint,
                                        side: const BorderSide(
                                          color: AppTheme.primaryMint,
                                        ),
                                      ),
                                      onPressed: () async {
                                        try {
                                          final ok = await NumixService.instance
                                              .enableLocalPreviewMode(
                                            uid: widget.uid,
                                          );
                                          if (ok) {
                                            try {
                                              await ConnectService.instance
                                                  .enableLocalPreviewMode(
                                                uid: widget.uid,
                                              );
                                              await MemoraService.instance
                                                  .enableLocalPreviewMode(
                                                uid: widget.uid,
                                              );
                                            } catch (_) {}
                                          }
                                          if (ok && mounted) {
                                            await _refreshState(silent: false);
                                          }
                                        } catch (e) {
                                          if (!context.mounted) return;
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                e is ConnectApiException
                                                    ? e.message
                                                    : 'Authentication required.',
                                              ),
                                              backgroundColor:
                                                  AppTheme.accentPink,
                                            ),
                                          );
                                        }
                                      },
                                      icon: const Icon(
                                        Icons.science_rounded,
                                        size: 18,
                                      ),
                                      label: const Text(
                                        'Play Local Dev Preview',
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          )
                        : _buildBody(daily!),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(NumixDailyState daily) {
    final challenge = daily.challenge;
    final dateText =
        'Today, ${ConnectSchedule.formatShortDateLabel(challenge.dateKey)}';
    final isCompleted = daily.attempt.isCompleted;
    final isInProgress = daily.attempt.isInProgress;

    String buttonLabel = 'Start Game';
    IconData buttonIcon = Icons.play_arrow_rounded;
    if (isCompleted && daily.result != null) {
      buttonLabel =
          'View Today’s Result (${ConnectSchedule.formatDurationClock(daily.result!.completionTimeMs)})';
      buttonIcon = Icons.emoji_events_rounded;
    } else if (isInProgress) {
      buttonLabel =
          'Resume Challenge (Q${daily.attempt.currentIndex + 1}/${challenge.questionCount})';
      buttonIcon = Icons.play_circle_fill_rounded;
    }

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
      child: Column(
        children: [
          const SizedBox(height: 12),
          const NumixIconBadge(size: 84),
          const SizedBox(height: 18),
          const Text(
            'Numix',
            style: TextStyle(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Missing Number Challenge',
            style: TextStyle(
              color: Color(0xFF9FB4C2),
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (daily.isLocalPreview) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF221A08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.accentAmber),
              ),
              child: const Text(
                'DEV PREVIEW • LOCAL TEST SEQUENCES',
                style: TextStyle(
                  color: Color(0xFFFFE082),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.calendar_today_rounded,
                color: Color(0xFF38BDF8),
                size: 16,
              ),
              const SizedBox(width: 8),
              Text(
                dateText,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            decoration: BoxDecoration(
              color: const Color(0xFF071A26).withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: const Color(0xFF154E66),
                width: 1.2,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      const Icon(
                        Icons.bar_chart_rounded,
                        color: AppTheme.primaryMint,
                        size: 28,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Difficulty',
                        style: TextStyle(
                          color: AppTheme.textGrey,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        challenge.difficulty.label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 1,
                  height: 70,
                  color: const Color(0xFF153848),
                ),
                Expanded(
                  child: Column(
                    children: [
                      const Icon(
                        Icons.favorite_rounded,
                        color: AppTheme.accentPink,
                        size: 28,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Lives',
                        style: TextStyle(
                          color: AppTheme.textGrey,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${challenge.maxLives} Lives',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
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
              color: const Color(0xFF061622),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF123447)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _NumixMeta(
                  label: 'Questions',
                  value: '${challenge.questionCount}',
                ),
                const _NumixMeta(label: 'Options', value: '4 choices'),
                _NumixMeta(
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
              key: const ValueKey('numix_start_button'),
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
                _starting ? 'Preparing Questions...' : buttonLabel,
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
                ? 'Official daily attempt completed. New Numix challenge unlocks at 12:00 PM IST.'
                : 'Timer starts at 00:00 with 3 lives. Your progress saves automatically if you exit early.',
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

class _NumixMeta extends StatelessWidget {
  final String label;
  final String value;

  const _NumixMeta({required this.label, required this.value});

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
