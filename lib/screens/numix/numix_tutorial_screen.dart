import 'package:flutter/material.dart';
import '../../games/numix/numix_generator.dart';
import '../../services/numix_service.dart';
import '../../theme/app_theme.dart';
import '../connect/connect_ui_shared.dart';
import 'numix_intro_screen.dart';

/// Glowing Sky-Blue + Mint icon badge for Numix.
class NumixIconBadge extends StatelessWidget {
  final double size;

  const NumixIconBadge({super.key, this.size = 76});

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF38BDF8);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF062030),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(
          color: accent.withValues(alpha: 0.78),
          width: 1.6,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.22),
            blurRadius: 18,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Icon(
        Icons.calculate_outlined,
        color: accent,
        size: size * 0.5,
      ),
    );
  }
}

class NumixRulesCard extends StatelessWidget {
  const NumixRulesCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF071B26).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF144E63), width: 1.2),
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
          _NumixRuleItem(
            icon: Icons.pattern_rounded,
            text: 'Study the number sequence and spot the mathematical pattern.',
          ),
          SizedBox(height: 12),
          _NumixRuleItem(
            icon: Icons.touch_app_rounded,
            text: 'Pick the missing ? number from four answer choices.',
          ),
          SizedBox(height: 12),
          _NumixRuleItem(
            icon: Icons.favorite_rounded,
            text:
                'You have 3 shared lives across all 6 sequences. Timer counts up with no limit.',
          ),
          SizedBox(height: 12),
          _NumixRuleItem(
            icon: Icons.emoji_events_outlined,
            text:
                'Most correct answers ranks highest, with completion time breaking ties.',
          ),
        ],
      ),
    );
  }
}

class _NumixRuleItem extends StatelessWidget {
  final IconData icon;
  final String text;

  const _NumixRuleItem({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: const Color(0xFF062536),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF165B75)),
          ),
          child: Icon(icon, color: const Color(0xFF38BDF8), size: 17),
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

Future<void> showNumixInstructionsSheet(BuildContext context) {
  final sample = NumixPuzzleGenerator.tutorialSampleQuestion();
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => Container(
      decoration: const BoxDecoration(
        color: Color(0xFF061622),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(
          top: BorderSide(color: Color(0xFF16556E), width: 1.2),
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
                'Numix Rules',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              _NumixSampleSequenceRow(values: sample.displaySequence),
              const SizedBox(height: 6),
              const Text(
                'Example answer: 8 (+2 each step)',
                style: TextStyle(
                  color: AppTheme.primaryMint,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              const NumixRulesCard(),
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
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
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

class _NumixSampleSequenceRow extends StatelessWidget {
  final List<int?> values;

  const _NumixSampleSequenceRow({required this.values});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: values.map((val) {
        final isMissing = val == null;
        return Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isMissing
                ? AppTheme.primaryMint.withValues(alpha: 0.16)
                : const Color(0xFF0B2334),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isMissing
                  ? AppTheme.primaryMint
                  : const Color(0xFF1D475E),
              width: isMissing ? 1.6 : 1,
            ),
          ),
          child: Text(
            isMissing ? '?' : '$val',
            style: TextStyle(
              color: isMissing ? AppTheme.primaryMint : Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// First-time How-to-Play tutorial screen for Numix, persisted per user UID.
class NumixTutorialScreen extends StatefulWidget {
  final String uid;
  final String displayName;

  const NumixTutorialScreen({
    super.key,
    required this.uid,
    required this.displayName,
  });

  @override
  State<NumixTutorialScreen> createState() => _NumixTutorialScreenState();
}

class _NumixTutorialScreenState extends State<NumixTutorialScreen> {
  bool _submitting = false;

  Future<void> _onStartChallenge() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    await NumixService.instance.markTutorialCompleted(uid: widget.uid);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => NumixIntroScreen(
          uid: widget.uid,
          displayName: widget.displayName,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sample = NumixPuzzleGenerator.tutorialSampleQuestion();

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: ConnectBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                child: Row(
                  children: [
                    ConnectSquareIconButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Column(
                    children: [
                      const NumixIconBadge(size: 72),
                      const SizedBox(height: 14),
                      const Text(
                        'Numix',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Find the missing number in each sequence before time runs out.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppTheme.textGrey,
                          fontSize: 14,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFF071A26),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0xFF15475E)),
                        ),
                        child: Column(
                          children: [
                            const Text(
                              'EXAMPLE SEQUENCE',
                              style: TextStyle(
                                color: AppTheme.textGrey,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.6,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _NumixSampleSequenceRow(
                              values: sample.displaySequence,
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'Answer: 8 (each number increases by +2)',
                              style: TextStyle(
                                color: AppTheme.primaryMint,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const NumixRulesCard(),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: ElevatedButton.icon(
                          key: const ValueKey('numix_tutorial_play_btn'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primaryMint,
                            foregroundColor: AppTheme.bgDark,
                            elevation: 6,
                            shadowColor:
                                AppTheme.primaryMint.withValues(alpha: 0.45),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          onPressed: _submitting ? null : _onStartChallenge,
                          icon: const Icon(Icons.play_arrow_rounded, size: 24),
                          label: Text(
                            _submitting ? 'Opening...' : 'Play Daily Challenge',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
