import 'package:flutter/material.dart';
import '../../services/memora_service.dart';
import '../../theme/app_theme.dart';
import '../connect/connect_ui_shared.dart';
import 'memora_intro_screen.dart';

/// Glowing Purple + Mint icon badge for Memora.
class MemoraIconBadge extends StatelessWidget {
  final double size;

  const MemoraIconBadge({super.key, this.size = 76});

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFA855F7);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF170F2B),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(
          color: accent.withValues(alpha: 0.78),
          width: 1.6,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.24),
            blurRadius: 18,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Icon(
        Icons.style_rounded,
        color: accent,
        size: size * 0.48,
      ),
    );
  }
}

class MemoraRulesCard extends StatelessWidget {
  const MemoraRulesCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1426).withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF2B2457), width: 1.2),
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
          _MemoraRuleItem(
            icon: Icons.touch_app_rounded,
            text: 'Tap two face-down cards at a time to reveal their symbols.',
          ),
          SizedBox(height: 12),
          _MemoraRuleItem(
            icon: Icons.auto_awesome_rounded,
            text: 'Matching pairs stay visible. Mismatched cards flip back shortly.',
          ),
          SizedBox(height: 12),
          _MemoraRuleItem(
            icon: Icons.swap_horiz_rounded,
            text: 'Match every pair using as few moves and as little time as possible.',
          ),
          SizedBox(height: 12),
          _MemoraRuleItem(
            icon: Icons.emoji_events_outlined,
            text: 'Ranked by fastest completion time, with fewer moves breaking ties.',
          ),
        ],
      ),
    );
  }
}

class _MemoraRuleItem extends StatelessWidget {
  final IconData icon;
  final String text;

  const _MemoraRuleItem({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: const Color(0xFF151232),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF423175)),
          ),
          child: Icon(icon, color: const Color(0xFFC084FC), size: 17),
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

class _SampleMemoraPreview extends StatelessWidget {
  const _SampleMemoraPreview();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _SampleMiniCard(
          revealed: true,
          matched: true,
          icon: Icons.bolt_rounded,
          color: AppTheme.primaryMint,
        ),
        const SizedBox(width: 10),
        const _SampleMiniCard(
          revealed: false,
          matched: false,
        ),
        const SizedBox(width: 10),
        _SampleMiniCard(
          revealed: true,
          matched: true,
          icon: Icons.bolt_rounded,
          color: AppTheme.primaryMint,
        ),
      ],
    );
  }
}

class _SampleMiniCard extends StatelessWidget {
  final bool revealed;
  final bool matched;
  final IconData? icon;
  final Color? color;

  const _SampleMiniCard({
    required this.revealed,
    required this.matched,
    this.icon,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 54,
      height: 62,
      decoration: BoxDecoration(
        color: revealed ? const Color(0xFF062A27) : const Color(0xFF10192D),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: matched
              ? AppTheme.primaryMint
              : const Color(0xFF283459),
          width: matched ? 1.6 : 1.1,
        ),
      ),
      child: Center(
        child: revealed
            ? Icon(icon, color: color, size: 26)
            : const Text(
                '?',
                style: TextStyle(
                  color: Color(0xFF7E8BB3),
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
      ),
    );
  }
}

Future<void> showMemoraInstructionsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => Container(
      decoration: const BoxDecoration(
        color: Color(0xFF081022),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(
          top: BorderSide(color: Color(0xFF392B68), width: 1.2),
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
                  color: const Color(0xFF342E5C),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Memora Rules',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              const _SampleMemoraPreview(),
              const SizedBox(height: 14),
              const MemoraRulesCard(),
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

class MemoraTutorialScreen extends StatefulWidget {
  final String uid;
  final String displayName;

  const MemoraTutorialScreen({
    super.key,
    required this.uid,
    required this.displayName,
  });

  @override
  State<MemoraTutorialScreen> createState() => _MemoraTutorialScreenState();
}

class _MemoraTutorialScreenState extends State<MemoraTutorialScreen> {
  bool _saving = false;

  Future<void> _completeAndContinue() async {
    if (_saving) return;
    setState(() => _saving = true);
    await MemoraService.instance.markTutorialCompleted(uid: widget.uid);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => MemoraIntroScreen(
          uid: widget.uid,
          displayName: widget.displayName,
        ),
      ),
    );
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
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Column(
                    children: [
                      const MemoraIconBadge(size: 74),
                      const SizedBox(height: 14),
                      const Text(
                        'Memora',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Flip hidden cards, spot pairs,\nand beat the clock with fewer moves.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppTheme.textGrey,
                          fontSize: 13.5,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 18),
                      const _SampleMemoraPreview(),
                      const SizedBox(height: 16),
                      const MemoraRulesCard(),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: ElevatedButton.icon(
                          key: const ValueKey('memora_tutorial_play_button'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primaryMint,
                            foregroundColor: AppTheme.bgDark,
                            elevation: 6,
                            shadowColor:
                                AppTheme.primaryMint.withValues(alpha: 0.4),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          onPressed: _saving ? null : _completeAndContinue,
                          icon: const Icon(Icons.play_arrow_rounded, size: 24),
                          label: Text(
                            _saving ? 'Opening...' : 'Play Daily Challenge',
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
