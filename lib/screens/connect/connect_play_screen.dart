import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../games/connect/connect_controller.dart';
import '../../games/connect/connect_models.dart';
import '../../services/connect_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/connect_board_widget.dart';
import 'connect_result_screen.dart';
import 'connect_ui_shared.dart';

/// Live official daily Connect puzzle gameplay screen.
class ConnectPlayScreen extends StatefulWidget {
  final String uid;
  final String displayName;
  final ConnectDailyState dailyState;
  final ConnectAttemptSnapshot attempt;

  const ConnectPlayScreen({
    super.key,
    required this.uid,
    required this.displayName,
    required this.dailyState,
    required this.attempt,
  });

  @override
  State<ConnectPlayScreen> createState() => _ConnectPlayScreenState();
}

class _ConnectPlayScreenState extends State<ConnectPlayScreen>
    with WidgetsBindingObserver {
  late ConnectGameController _controller;
  late int _clockOffsetMs;
  late int _startedAtMs;
  int _elapsedMs = 0;

  Timer? _tickTimer;
  Timer? _draftDebounce;
  bool _submitting = false;
  bool _submitted = false;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final localNow = ConnectService.instance.currentTime().millisecondsSinceEpoch;
    _clockOffsetMs = widget.dailyState.serverNowMs - localNow;
    _startedAtMs = widget.attempt.startedAtMs > 0
        ? widget.attempt.startedAtMs
        : widget.dailyState.serverNowMs;
    _elapsedMs = _computeElapsedMs();

    _controller = ConnectGameController(
      puzzle: widget.dailyState.puzzle,
      initialPaths: widget.attempt.draftPaths,
    )..addListener(_onBoardChanged);

    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _submitted) return;
      setState(() {
        _elapsedMs = _computeElapsedMs();
      });
    });

    // Edge case: resumed solved board that hadn't finished submitting yet
    if (_controller.isSolved) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _submitSolution());
    }
  }

  int _computeElapsedMs() {
    final serverNow =
        ConnectService.instance.currentTime().millisecondsSinceEpoch +
            _clockOffsetMs;
    return math.max(0, serverNow - _startedAtMs);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _flushDraftNow();
    }
  }

  void _onBoardChanged() {
    if (!mounted) return;
    setState(() {});

    // Always persist draft locally immediately & debounce server sync
    ConnectService.instance.saveLocalDraftPaths(
      widget.uid,
      widget.dailyState.puzzle.dateKey,
      _controller.paths,
    );

    if (_controller.isSolved && !_submitted && !_submitting) {
      _submitSolution();
      return;
    }

    _draftDebounce?.cancel();
    _draftDebounce = Timer(const Duration(milliseconds: 650), () {
      _flushDraftNow();
    });
  }

  Future<void> _flushDraftNow() async {
    if (_submitted || _controller.isSolved) return;
    try {
      await ConnectService.instance.saveDraft(
        uid: widget.uid,
        dateKey: widget.dailyState.puzzle.dateKey,
        paths: _controller.paths,
      );
    } catch (_) {
      // Local draft remains safely persisted for resume even offline.
    }
  }

  Future<void> _submitSolution() async {
    if (_submitting || _submitted) return;
    setState(() {
      _submitting = true;
      _submitError = null;
    });

    try {
      final result = await ConnectService.instance.submitAttempt(
        uid: widget.uid,
        displayName: widget.displayName,
        dateKey: widget.dailyState.puzzle.dateKey,
        paths: _controller.paths,
      );
      if (!mounted) return;
      _submitted = true;
      _tickTimer?.cancel();
      _draftDebounce?.cancel();

      ConnectDailyState refreshedDaily = widget.dailyState;
      try {
        refreshedDaily = await ConnectService.instance.getDailyState(
          uid: widget.uid,
          displayName: widget.displayName,
        );
      } catch (_) {}

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ConnectResultScreen(
            uid: widget.uid,
            displayName: widget.displayName,
            dailyState: refreshedDaily,
            result: result,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = e is ConnectApiException
            ? e.message
            : 'Unable to submit result. Check connection and retry.';
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tickTimer?.cancel();
    _draftDebounce?.cancel();
    _controller.removeListener(_onBoardChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final validation = _controller.validateBoard();
    final feedback = _controller.feedback;
    final puzzle = widget.dailyState.puzzle;

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: ConnectBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              children: [
                // Top Bar
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    ConnectSquareIconButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      onTap: () {
                        _flushDraftNow();
                        Navigator.of(context).pop();
                      },
                    ),
                    Column(
                      children: [
                        const Text(
                          'Connect',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Text(
                          widget.dailyState.isLocalPreview
                              ? '${puzzle.difficulty.label} • ${puzzle.size}×${puzzle.size} • DEV PREVIEW'
                              : '${puzzle.difficulty.label} • ${puzzle.size}×${puzzle.size}',
                          style: TextStyle(
                            color: widget.dailyState.isLocalPreview
                                ? AppTheme.accentAmber
                                : AppTheme.textGrey,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    ConnectSquareIconButton(
                      key: const ValueKey('connect_info_button'),
                      icon: Icons.help_outline_rounded,
                      iconColor: AppTheme.primaryMint,
                      tooltip: 'Rules',
                      onTap: () => showConnectInstructionsSheet(context),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // Stopwatch Timer Pill + Grid Coverage Meter
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      key: const ValueKey('connect_timer_pill'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF061B26),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: AppTheme.primaryMint.withValues(alpha: 0.65),
                          width: 1.3,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.primaryMint.withValues(alpha: 0.14),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.timer_outlined,
                            color: AppTheme.primaryMint,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            ConnectSchedule.formatDurationClock(_elapsedMs),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF061824),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFF153B4E)),
                      ),
                      child: Text(
                        '${validation.filledPlayableCells}/${validation.totalPlayableCells} cells',
                        style: TextStyle(
                          color: validation.allPlayableCellsFilled
                              ? AppTheme.primaryMint
                              : const Color(0xFFB5C7D4),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Inline move feedback strip
                SizedBox(
                  height: 30,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: _buildFeedbackPill(feedback, validation),
                  ),
                ),

                const SizedBox(height: 8),

                // Main Interactive Puzzle Board
                Expanded(
                  child: Center(
                    child: ConnectBoardWidget(
                      key: const ValueKey('connect_interactive_board'),
                      puzzle: puzzle,
                      paths: _controller.paths,
                      controller: _controller,
                      activeNumber:
                          _controller.activeNumber ?? _controller.selectedNumber,
                      flashErrorCell: feedback.flashCell,
                      interactive: !_submitting && !_submitted,
                      maxBoardSize: 380,
                    ),
                  ),
                ),

                if (_submitError != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2B1020),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppTheme.accentPink.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          color: AppTheme.accentPink,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _submitError!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _submitSolution,
                          child: const Text(
                            'Retry',
                            style: TextStyle(
                              color: AppTheme.primaryMint,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 12),

                // Bottom Controls: Undo, Reset, Clear Path
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _BoardActionButton(
                      key: const ValueKey('connect_undo_btn'),
                      icon: Icons.undo_rounded,
                      label: 'Undo',
                      enabled: _controller.canUndo && !_submitting,
                      onTap: _controller.undo,
                    ),
                    _BoardActionButton(
                      key: const ValueKey('connect_reset_btn'),
                      icon: Icons.refresh_rounded,
                      label: 'Reset',
                      enabled: _controller.hasAnyPath && !_submitting,
                      onTap: _controller.resetPuzzle,
                    ),
                    _BoardActionButton(
                      key: const ValueKey('connect_clear_path_btn'),
                      icon: Icons.backspace_outlined,
                      label: _controller.selectedNumber != null
                          ? 'Clear #${_controller.selectedNumber}'
                          : 'Clear Path',
                      enabled: _controller.hasAnyPath && !_submitting,
                      onTap: _controller.clearSelectedOrLastPath,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFeedbackPill(
    ConnectMoveFeedback feedback,
    ConnectValidationResult validation,
  ) {
    if (_submitting) {
      return Container(
        key: const ValueKey('submitting_pill'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFF062A24),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.primaryMint),
        ),
        child: const Text(
          'Verifying solution...',
          style: TextStyle(
            color: AppTheme.primaryMint,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    if (feedback.message != null && feedback.message!.isNotEmpty) {
      final isErr = feedback.isError;
      return Container(
        key: ValueKey('fb_${feedback.status.name}'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: isErr ? const Color(0xFF2B111C) : const Color(0xFF062925),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isErr
                ? AppTheme.accentPink.withValues(alpha: 0.7)
                : AppTheme.primaryMint.withValues(alpha: 0.55),
          ),
        ),
        child: Text(
          feedback.message!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: isErr ? const Color(0xFFFF8AA6) : AppTheme.primaryMint,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    return Text(
      key: const ValueKey('pairs_hint'),
      'Connected ${validation.connectedPairsCount}/${validation.totalPairsCount} pairs',
      style: const TextStyle(
        color: AppTheme.textGrey,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _BoardActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  const _BoardActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = enabled ? Colors.white : const Color(0xFF475C6E);
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: enabled
                    ? const Color(0xFF08202E)
                    : const Color(0xFF05131D),
                shape: BoxShape.circle,
                border: Border.all(
                  color: enabled
                      ? const Color(0xFF1A4B5C)
                      : const Color(0xFF0F2636),
                ),
              ),
              child: Icon(icon, color: fg, size: 20),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
