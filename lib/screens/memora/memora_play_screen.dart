import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../games/connect/connect_models.dart';
import '../../games/memora/memora_controller.dart';
import '../../games/memora/memora_models.dart';
import '../../services/connect_service.dart';
import '../../services/memora_service.dart';
import '../../theme/app_theme.dart';
import '../connect/connect_ui_shared.dart';
import 'memora_result_screen.dart';
import 'memora_tutorial_screen.dart';

/// Interactive Memora Memory Match challenge board with 2-card reveal limit,
/// mismatch flip-back delay, live timer, move counter, and auto-saved resume state.
class MemoraPlayScreen extends StatefulWidget {
  final String uid;
  final String displayName;
  final MemoraDailyState dailyState;
  final List<MemoraCardItem> cards;
  final MemoraAttemptSnapshot attempt;

  /// Exposed for fast deterministic widget testing.
  final Duration mismatchDisplayDuration;

  const MemoraPlayScreen({
    super.key,
    required this.uid,
    required this.displayName,
    required this.dailyState,
    required this.cards,
    required this.attempt,
    this.mismatchDisplayDuration = const Duration(milliseconds: 650),
  });

  @override
  State<MemoraPlayScreen> createState() => _MemoraPlayScreenState();
}

class _MemoraPlayScreenState extends State<MemoraPlayScreen> {
  late final MemoraGameController _controller;
  late int _clockOffsetMs;
  late int _startedAtMs;
  late int _elapsedMs;
  Timer? _tickTimer;
  Timer? _mismatchTimer;

  bool _submitting = false;
  bool _completed = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _controller = MemoraGameController(
      cards: widget.cards,
      totalPairs: widget.dailyState.challenge.totalPairs,
    );
    if (widget.attempt.matchedPairs.isNotEmpty || widget.attempt.movesCount > 0) {
      _controller.restoreFromAttempt(
        matchedPairs: widget.attempt.matchedPairs,
        movesCount: widget.attempt.movesCount,
      );
    }

    final localNow = MemoraService.instance.currentTime().millisecondsSinceEpoch;
    _clockOffsetMs = widget.dailyState.serverNowMs - localNow;
    _startedAtMs = widget.attempt.startedAtMs > 0
        ? widget.attempt.startedAtMs
        : widget.dailyState.serverNowMs;
    _elapsedMs = _computeElapsedMs();

    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _completed) return;
      setState(() => _elapsedMs = _computeElapsedMs());
    });
  }

  int _computeElapsedMs() {
    final serverNow =
        MemoraService.instance.currentTime().millisecondsSinceEpoch +
            _clockOffsetMs;
    return math.max(0, serverNow - _startedAtMs);
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _mismatchTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _saveDraftSafely() async {
    if (_completed) return;
    try {
      await MemoraService.instance.saveDraft(
        dateKey: widget.dailyState.challenge.dateKey,
        matchedPairs: _controller.matchedPairsHistory,
        movesCount: _controller.movesCount,
      );
    } catch (_) {}
  }

  void _onCardTap(int index) {
    if (_submitting || _completed) return;
    final outcome = _controller.tapCard(index);
    if (outcome == MemoraTapOutcome.ignored) return;

    if (outcome == MemoraTapOutcome.mismatchPendingReset) {
      _mismatchTimer?.cancel();
      _mismatchTimer = Timer(widget.mismatchDisplayDuration, () {
        if (!mounted) return;
        _controller.resolveMismatch();
      });
      return;
    }

    if (outcome == MemoraTapOutcome.matched) {
      unawaited(_saveDraftSafely());
      return;
    }

    if (outcome == MemoraTapOutcome.completed) {
      _submitFinalResult();
    }
  }

  Future<void> _submitFinalResult() async {
    if (_submitting || _completed) return;
    setState(() {
      _submitting = true;
      _errorMsg = null;
    });

    try {
      final result = await MemoraService.instance.submitAttempt(
        displayName: widget.displayName,
        dateKey: widget.dailyState.challenge.dateKey,
        matchedPairs: _controller.matchedPairsHistory,
        movesCount: _controller.movesCount,
      );
      _tickTimer?.cancel();
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _completed = true;
      });
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => MemoraResultScreen(
            uid: widget.uid,
            displayName: widget.displayName,
            dailyState: widget.dailyState,
            result: result,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMsg = e is ConnectApiException
            ? e.message
            : 'Connection error while submitting Memora result.';
      });
    }
  }

  Future<void> _handleExit() async {
    await _saveDraftSafely();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final challenge = widget.dailyState.challenge;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleExit();
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.bgDark,
        body: ConnectBackground(
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Row(
                    children: [
                      ConnectSquareIconButton(
                        icon: Icons.arrow_back_ios_new_rounded,
                        onTap: _handleExit,
                      ),
                      const Expanded(
                        child: Text(
                          'Memora',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      ConnectSquareIconButton(
                        icon: Icons.help_outline_rounded,
                        onTap: () => showMemoraInstructionsSheet(context),
                      ),
                    ],
                  ),
                ),

                // Stats bar: Timer + Moves + Pairs matched
                AnimatedBuilder(
                  animation: _controller,
                  builder: (_, _) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A1426).withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: const Color(0xFF2B2457),
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _StatChip(
                              key: const ValueKey('memora_timer_chip'),
                              icon: Icons.timer_outlined,
                              color: AppTheme.primaryMint,
                              label: ConnectSchedule.formatDurationClock(
                                _elapsedMs,
                              ),
                            ),
                            _StatChip(
                              key: const ValueKey('memora_moves_chip'),
                              icon: Icons.touch_app_rounded,
                              color: const Color(0xFFC084FC),
                              label: '${_controller.movesCount} moves',
                            ),
                            _StatChip(
                              key: const ValueKey('memora_pairs_chip'),
                              icon: Icons.check_circle_outline_rounded,
                              color: const Color(0xFF38BDF8),
                              label:
                                  '${_controller.matchedPairsCount}/${challenge.totalPairs}',
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),

                if (_errorMsg != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(18, 2, 18, 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2F0E1C),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.accentPink),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _errorMsg!,
                            style: const TextStyle(
                              color: Color(0xFFFFB5C9),
                              fontSize: 12,
                            ),
                          ),
                        ),
                        if (_controller.isCompleted)
                          TextButton(
                            onPressed: _submitFinalResult,
                            child: const Text(
                              'Retry',
                              style: TextStyle(color: AppTheme.primaryMint),
                            ),
                          ),
                      ],
                    ),
                  ),

                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        const spacing = 8.0;
                        final cols = challenge.cols;
                        final rows = challenge.rows;
                        final availW = math.max(
                          120.0,
                          constraints.maxWidth - (cols - 1) * spacing,
                        );
                        final availH = math.max(
                          120.0,
                          constraints.maxHeight - (rows - 1) * spacing,
                        );
                        final cardW = availW / cols;
                        final cardH = availH / rows;
                        final tileSide = math.min(cardW, cardH * 0.96);
                        final gridWidth = tileSide * cols + (cols - 1) * spacing;
                        final aspectRatio = (cardW / cardH).clamp(0.68, 1.12);

                        return Center(
                          child: SizedBox(
                            width: math.min(constraints.maxWidth, gridWidth + 16),
                            child: AnimatedBuilder(
                              animation: _controller,
                              builder: (_, _) {
                                return GridView.builder(
                                  physics: const NeverScrollableScrollPhysics(),
                                  shrinkWrap: true,
                                  itemCount: _controller.cards.length,
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: cols,
                                    crossAxisSpacing: spacing,
                                    mainAxisSpacing: spacing,
                                    childAspectRatio: aspectRatio,
                                  ),
                                  itemBuilder: (_, idx) {
                                    final item = _controller.cards[idx];
                                    final isRevealed =
                                        _controller.isCardRevealed(idx);
                                    final isMatched =
                                        _controller.isCardMatched(idx);
                                    final isMismatch =
                                        _controller.isCardPendingMismatch(idx);
                                    final style =
                                        memoraSymbolForId(item.symbolId);

                                    return _MemoraCardTile(
                                      key: ValueKey('memora_card_$idx'),
                                      isRevealed: isRevealed,
                                      isMatched: isMatched,
                                      isMismatch: isMismatch,
                                      style: style,
                                      compact: cols >= 5,
                                      onTap: () => _onCardTap(idx),
                                    );
                                  },
                                );
                              },
                            ),
                          ),
                        );
                      },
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

class _StatChip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;

  const _StatChip({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 16),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

class _MemoraCardTile extends StatelessWidget {
  final bool isRevealed;
  final bool isMatched;
  final bool isMismatch;
  final MemoraSymbolStyle style;
  final bool compact;
  final VoidCallback onTap;

  const _MemoraCardTile({
    super.key,
    required this.isRevealed,
    required this.isMatched,
    required this.isMismatch,
    required this.style,
    required this.compact,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color borderColor;
    final Color bgColor;
    if (isMismatch) {
      borderColor = AppTheme.accentPink;
      bgColor = const Color(0xFF2B1020);
    } else if (isMatched) {
      borderColor = AppTheme.primaryMint;
      bgColor = const Color(0xFF062925);
    } else if (isRevealed) {
      borderColor = style.color;
      bgColor = const Color(0xFF0D2038);
    } else {
      borderColor = const Color(0xFF2B2457);
      bgColor = const Color(0xFF0C142B);
    }

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(compact ? 12 : 16),
          border: Border.all(
            color: borderColor,
            width: isMatched || isRevealed ? 1.8 : 1.1,
          ),
          boxShadow: isMatched || isRevealed
              ? [
                  BoxShadow(
                    color: borderColor.withValues(alpha: 0.22),
                    blurRadius: 10,
                    spreadRadius: 0.5,
                  ),
                ]
              : null,
        ),
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: isRevealed
                ? Icon(
                    style.icon,
                    key: ValueKey('face_${style.id}'),
                    color: style.color,
                    size: compact ? 24 : 30,
                  )
                : Icon(
                    Icons.question_mark_rounded,
                    key: const ValueKey('back'),
                    color: const Color(0xFF6A77A1),
                    size: compact ? 20 : 24,
                  ),
          ),
        ),
      ),
    );
  }
}
