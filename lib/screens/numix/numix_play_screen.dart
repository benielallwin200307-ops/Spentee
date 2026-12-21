import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../games/connect/connect_models.dart';
import '../../games/numix/numix_models.dart';
import '../../services/connect_service.dart';
import '../../services/numix_service.dart';
import '../../theme/app_theme.dart';
import '../connect/connect_ui_shared.dart';
import 'numix_result_screen.dart';
import 'numix_tutorial_screen.dart';

/// Live Missing Number Challenge screen with countdown timer, progress tracker,
/// 4 choice buttons, and immediate correctness feedback.
class NumixPlayScreen extends StatefulWidget {
  final String uid;
  final String displayName;
  final NumixDailyState dailyState;
  final NumixAttemptSnapshot attempt;

  const NumixPlayScreen({
    super.key,
    required this.uid,
    required this.displayName,
    required this.dailyState,
    required this.attempt,
  });

  @override
  State<NumixPlayScreen> createState() => _NumixPlayScreenState();
}

class _NumixPlayScreenState extends State<NumixPlayScreen> {
  late int _clockOffsetMs;
  late int _startedAtMs;
  late int _elapsedMs;
  late int _currentIndex;
  late int _correctCount;
  late int _incorrectCount;
  late int _livesRemaining;
  late int _maxLives;

  Timer? _tickTimer;
  bool _submittingOption = false;
  bool _finished = false;
  NumixAnswerFeedback? _activeFeedback;
  int? _pendingChosenOption;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    final localNow = NumixService.instance.currentTime().millisecondsSinceEpoch;
    _clockOffsetMs = widget.dailyState.serverNowMs - localNow;
    _startedAtMs = widget.attempt.startedAtMs > 0
        ? widget.attempt.startedAtMs
        : widget.dailyState.serverNowMs;
    _currentIndex = widget.attempt.currentIndex;
    _correctCount = widget.attempt.correctCount;
    _incorrectCount = widget.attempt.incorrectCount;
    _maxLives = widget.attempt.maxLives > 0 ? widget.attempt.maxLives : 3;
    _livesRemaining = widget.attempt.livesRemaining.clamp(0, _maxLives);
    _elapsedMs = _computeElapsedMs();

    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _finished) return;
      setState(() => _elapsedMs = _computeElapsedMs());
    });
  }

  int _computeElapsedMs() {
    final serverNow =
        NumixService.instance.currentTime().millisecondsSinceEpoch +
            _clockOffsetMs;
    return math.max(0, serverNow - _startedAtMs);
  }

  Future<void> _selectOption(int chosenValue) async {
    if (_submittingOption ||
        _finished ||
        _activeFeedback != null ||
        _livesRemaining <= 0) {
      return;
    }
    final questions = widget.dailyState.challenge.questions;
    if (_currentIndex >= questions.length) return;
    final question = questions[_currentIndex];

    setState(() {
      _submittingOption = true;
      _pendingChosenOption = chosenValue;
      _errorMsg = null;
    });

    try {
      final res = await NumixService.instance.submitAnswer(
        displayName: widget.displayName,
        dateKey: widget.dailyState.challenge.dateKey,
        questionId: question.id,
        chosenOption: chosenValue,
      );
      if (!mounted) return;

      final fb = res.answerFeedback;
      setState(() {
        _submittingOption = false;
        _activeFeedback = fb;
        if (fb != null) {
          if (fb.isCorrect) {
            _correctCount = res.attempt?.correctCount ?? (_correctCount + 1);
          } else {
            _incorrectCount =
                res.attempt?.incorrectCount ?? (_incorrectCount + 1);
            _livesRemaining = res.attempt?.livesRemaining ??
                math.max(0, _livesRemaining - 1);
          }
        }
      });

      await Future<void>.delayed(const Duration(milliseconds: 520));
      if (!mounted) return;

      if (res.completed && res.result != null) {
        await _openResult(res.result!);
        return;
      }

      setState(() {
        _currentIndex = res.attempt?.currentIndex ?? (_currentIndex + 1);
        _activeFeedback = null;
        _pendingChosenOption = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submittingOption = false;
        _pendingChosenOption = null;
        _errorMsg = e is ConnectApiException
            ? e.message
            : 'Could not submit answer. Tap to retry.';
      });
    }
  }

  Future<void> _openResult(NumixResultSummary result) async {
    _finished = true;
    _tickTimer?.cancel();
    var refreshed = widget.dailyState;
    try {
      refreshed = await NumixService.instance.getDailyState(
        uid: widget.uid,
        displayName: widget.displayName,
      );
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => NumixResultScreen(
          uid: widget.uid,
          displayName: widget.displayName,
          dailyState: refreshed,
          result: result,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final challenge = widget.dailyState.challenge;
    final questions = challenge.questions;
    final safeIdx = _currentIndex.clamp(0, questions.length - 1);
    final q = questions[safeIdx];

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: ConnectBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            child: Column(
              children: [
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    ConnectSquareIconButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    Column(
                      children: [
                        const Text(
                          'Numix',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          widget.dailyState.isLocalPreview
                              ? '${challenge.difficulty.label} • DEV PREVIEW'
                              : challenge.difficulty.label,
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
                      key: const ValueKey('numix_info_button'),
                      icon: Icons.help_outline_rounded,
                      iconColor: const Color(0xFF38BDF8),
                      tooltip: 'Rules',
                      onTap: () => showNumixInstructionsSheet(context),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // Count-Up Timer + Question Progress
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      key: const ValueKey('numix_timer_pill'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF071D2C),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFF38BDF8).withValues(alpha: 0.7),
                          width: 1.3,
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.timer_outlined,
                            color: Color(0xFF38BDF8),
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            ConnectSchedule.formatDurationClock(_elapsedMs),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      'Question ${safeIdx + 1} of ${questions.length}',
                      key: const ValueKey('numix_progress_text'),
                      style: const TextStyle(
                        color: Color(0xFFB5C7D4),
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Progress Bar + Lives + Score Pills
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: (safeIdx + 1) / questions.length,
                    minHeight: 7,
                    backgroundColor: const Color(0xFF0B2233),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      AppTheme.primaryMint,
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                Row(
                  children: [
                    Container(
                      key: const ValueKey('numix_lives_row'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1020),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _livesRemaining <= 1
                              ? AppTheme.accentPink
                              : const Color(0xFF3F233A),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (int i = 0; i < _maxLives; i++) ...[
                            Icon(
                              i < _livesRemaining
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: i < _livesRemaining
                                  ? AppTheme.accentPink
                                  : const Color(0xFF6B5368),
                              size: 16,
                            ),
                            if (i < _maxLives - 1) const SizedBox(width: 4),
                          ],
                          const SizedBox(width: 6),
                          Text(
                            '$_livesRemaining/$_maxLives',
                            style: const TextStyle(
                              color: Color(0xFFFFC1D3),
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '✓ $_correctCount',
                      style: const TextStyle(
                        color: AppTheme.primaryMint,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '✕ $_incorrectCount',
                      style: const TextStyle(
                        color: AppTheme.accentPink,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),

                const Spacer(),

                // Sequence Display Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 28,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF071B26).withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: const Color(0xFF154E66),
                      width: 1.4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF38BDF8).withValues(alpha: 0.1),
                        blurRadius: 22,
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'FIND THE MISSING NUMBER',
                        style: TextStyle(
                          color: AppTheme.textGrey,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 8,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: q.displaySequence.map((val) {
                          final isMissing = val == null;
                          final revealedAns =
                              isMissing && _activeFeedback != null
                                  ? '${_activeFeedback!.correctAnswer}'
                                  : null;
                          return Container(
                            constraints: const BoxConstraints(minWidth: 52),
                            height: 56,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isMissing
                                  ? AppTheme.primaryMint.withValues(alpha: 0.16)
                                  : const Color(0xFF0B2334),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isMissing
                                    ? AppTheme.primaryMint
                                    : const Color(0xFF1F4B63),
                                width: isMissing ? 1.8 : 1.1,
                              ),
                            ),
                            child: Text(
                              isMissing ? (revealedAns ?? '?') : '$val',
                              style: TextStyle(
                                color: isMissing
                                    ? AppTheme.primaryMint
                                    : Colors.white,
                                fontSize: 21,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 22,
                        child: _activeFeedback != null
                            ? Text(
                                _activeFeedback!.isCorrect
                                    ? 'Correct!'
                                    : 'Incorrect • Answer was ${_activeFeedback!.correctAnswer}',
                                key: const ValueKey('numix_feedback_text'),
                                style: TextStyle(
                                  color: _activeFeedback!.isCorrect
                                      ? AppTheme.primaryMint
                                      : AppTheme.accentPink,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              )
                            : null,
                      ),
                    ],
                  ),
                ),

                const Spacer(),

                if (_errorMsg != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      _errorMsg!,
                      style: const TextStyle(
                        color: AppTheme.accentPink,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],

                // 2x2 Option Buttons
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 2.3,
                  children: q.options.map((opt) {
                    final isSelected = _pendingChosenOption == opt;
                    final fb = _activeFeedback;
                    Color borderColor = const Color(0xFF1A4B5F);
                    Color bgColor = const Color(0xFF071D2C);
                    Color textColor = Colors.white;

                    if (fb != null) {
                      if (opt == fb.correctAnswer) {
                        borderColor = AppTheme.primaryMint;
                        bgColor = AppTheme.primaryMint.withValues(alpha: 0.22);
                        textColor = AppTheme.primaryMint;
                      } else if (isSelected && !fb.isCorrect) {
                        borderColor = AppTheme.accentPink;
                        bgColor = AppTheme.accentPink.withValues(alpha: 0.22);
                        textColor = AppTheme.accentPink;
                      }
                    } else if (isSelected) {
                      borderColor = AppTheme.primaryMint;
                    }

                    return InkWell(
                      key: ValueKey('numix_option_$opt'),
                      onTap: (_submittingOption || fb != null)
                          ? null
                          : () => _selectOption(opt),
                      borderRadius: BorderRadius.circular(18),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: bgColor,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: borderColor, width: 1.6),
                        ),
                        child: Text(
                          '$opt',
                          style: TextStyle(
                            color: textColor,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
