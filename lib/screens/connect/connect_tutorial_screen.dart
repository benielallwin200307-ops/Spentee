import 'package:flutter/material.dart';
import '../../games/connect/connect_generator.dart';
import '../../games/connect/connect_models.dart';
import '../../services/connect_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/connect_board_widget.dart';
import 'connect_intro_screen.dart';
import 'connect_ui_shared.dart';

/// First-time full-screen "How to Play" screen for Spentee Connect.
class ConnectTutorialScreen extends StatefulWidget {
  final String uid;
  final String displayName;
  final ConnectDailyState? initialDailyState;

  const ConnectTutorialScreen({
    super.key,
    required this.uid,
    required this.displayName,
    this.initialDailyState,
  });

  @override
  State<ConnectTutorialScreen> createState() => _ConnectTutorialScreenState();
}

class _ConnectTutorialScreenState extends State<ConnectTutorialScreen> {
  bool _submitting = false;

  Future<void> _onPlayDailyChallenge() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    await ConnectService.instance.markTutorialCompleted(uid: widget.uid);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ConnectIntroScreen(
          uid: widget.uid,
          displayName: widget.displayName,
          initialDailyState: widget.initialDailyState,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final samplePuzzle = ConnectPuzzleGenerator.tutorialSamplePuzzle();
    const samplePreviewPaths = <int, List<GridPoint>>{
      1: [
        GridPoint(0, 0),
        GridPoint(0, 1),
        GridPoint(1, 1),
        GridPoint(2, 1),
      ],
    };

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
                      const ConnectIconBadge(size: 72),
                      const SizedBox(height: 14),
                      const Text(
                        'Connect',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Connect matching numbers, fill the grid and complete the puzzle.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppTheme.textGrey,
                          fontSize: 14,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 18),
                      // Sample puzzle preview showing pairs, path, and black obstacle
                      Column(
                        children: [
                          ConnectBoardWidget(
                            puzzle: samplePuzzle,
                            paths: samplePreviewPaths,
                            interactive: false,
                            maxBoardSize: 180,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Sample puzzle: avoid black blocked squares and fill every open tile.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppTheme.textGrey,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const ConnectRulesListCard(),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: ElevatedButton.icon(
                          key: const ValueKey('connect_tutorial_play_btn'),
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
                          onPressed: _submitting ? null : _onPlayDailyChallenge,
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
