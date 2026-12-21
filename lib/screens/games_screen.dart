import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../games/connect/connect_models.dart';
import '../games/memora/memora_models.dart';
import '../games/numix/numix_models.dart';
import '../services/connect_service.dart';
import '../services/memora_service.dart';
import '../services/numix_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common_widgets.dart';
import 'connect/connect_intro_screen.dart';
import 'connect/connect_leaderboard_screen.dart';
import 'connect/connect_tutorial_screen.dart';
import 'connect/connect_ui_shared.dart';
import 'memora/memora_intro_screen.dart';
import 'memora/memora_tutorial_screen.dart';
import 'numix/numix_intro_screen.dart';
import 'numix/numix_tutorial_screen.dart';
import 'profile_screen.dart';

/// Spentee Games Hub (Bottom Nav Tab 4) featuring Daily Connect, Numix & Memora.
class GamesScreen extends StatefulWidget {
  final VoidCallback? onOpenProfile;

  const GamesScreen({super.key, this.onOpenProfile});

  @override
  State<GamesScreen> createState() => _GamesScreenState();
}

class _GamesScreenState extends State<GamesScreen> with WidgetsBindingObserver {
  String _loadedUid = '';
  AppState? _loadedAppState;
  ConnectDailyState? _dailyState;
  NumixDailyState? _numixState;
  MemoraDailyState? _memoraState;
  bool _localTutorialDone = false;
  bool _numixTutorialDone = false;
  bool _memoraTutorialDone = false;
  bool _loading = false;
  String? _errorMessage;
  int? _lastTriggeredRolloverTargetMs;

  Timer? _countdownTimer;
  Duration _nextPuzzleCountdown = Duration.zero;

  DateTime _now() => ConnectService.instance.currentTime();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _updateCountdown();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && _loadedAppState != null) {
      final now = _now();
      final nowMs = now.millisecondsSinceEpoch;
      final expectedKey = ConnectSchedule.activeDateKeyAt(now.toUtc());
      final needsRefresh = _dailyState == null ||
          nowMs >= _dailyState!.nextPublishAtMs ||
          _dailyState!.puzzle.dateKey != expectedKey;
      if (needsRefresh) {
        _loadGameState(_loadedAppState!, notifyBeforeAwait: false);
      }
    }
  }

  void _updateCountdown() {
    final now = _now();
    final nowMs = now.millisecondsSinceEpoch;
    final expectedKey = ConnectSchedule.activeDateKeyAt(now.toUtc());
    final daily = _dailyState;
    if (daily != null) {
      final crossedBoundary =
          nowMs >= daily.nextPublishAtMs || daily.puzzle.dateKey != expectedKey;
      if (crossedBoundary &&
          _lastTriggeredRolloverTargetMs != daily.nextPublishAtMs) {
        _lastTriggeredRolloverTargetMs = daily.nextPublishAtMs;
        if (_loadedAppState != null) {
          unawaited(_loadGameState(_loadedAppState!, notifyBeforeAwait: false));
        }
      }
    }

    final rawTarget = daily?.nextPublishAtMs;
    final nextNoonMs = ConnectSchedule.nextPublishUtc(now).millisecondsSinceEpoch;
    final effectiveTarget =
        (rawTarget != null && rawTarget > nowMs) ? rawTarget : nextNoonMs;
    final diff = effectiveTarget - nowMs;
    setState(() {
      _nextPuzzleCountdown =
          diff > 0 ? Duration(milliseconds: diff) : Duration.zero;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final appState = AppStateScope.of(context);
    _loadedAppState = appState;
    if (appState.userUid != _loadedUid) {
      _loadedUid = appState.userUid;
      _dailyState = null;
      _numixState = null;
      _memoraState = null;
      _localTutorialDone = false;
      _numixTutorialDone = false;
      _memoraTutorialDone = false;
      _errorMessage = null;
      _lastTriggeredRolloverTargetMs = null;
      _loading = true;
      _loadGameState(appState, notifyBeforeAwait: false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    super.dispose();
  }

  bool get _isPreviewActive =>
      !kReleaseMode &&
      (_dailyState?.isLocalPreview == true ||
          ConnectService.instance.isLocalPreviewActive ||
          NumixService.instance.isLocalPreviewActive ||
          MemoraService.instance.isLocalPreviewActive);

  void _exitPreviewMode(AppState appState) {
    ConnectService.instance.disableLocalPreviewMode();
    NumixService.instance.disableLocalPreviewMode();
    MemoraService.instance.disableLocalPreviewMode();
    setState(() {
      _errorMessage = null;
      _dailyState = null;
      _numixState = null;
      _memoraState = null;
      _lastTriggeredRolloverTargetMs = null;
    });
    _loadGameState(appState);
  }

  Future<void> _activatePreviewMode(AppState appState) async {
    try {
      final enabled = await ConnectService.instance.enableLocalPreviewMode(
        uid: appState.userUid,
      );
      if (enabled) {
        try {
          await NumixService.instance.enableLocalPreviewMode(
            uid: appState.userUid,
          );
          await MemoraService.instance.enableLocalPreviewMode(
            uid: appState.userUid,
          );
        } catch (_) {}
      }
      if (enabled && mounted) {
        setState(() {
          _errorMessage = null;
          _dailyState = null;
        });
        await _loadGameState(appState);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ConnectApiException
                ? e.message
                : 'Sign in required for dev preview.',
          ),
          backgroundColor: AppTheme.accentPink,
        ),
      );
    }
  }

  Future<void> _loadGameState(
    AppState appState, {
    bool notifyBeforeAwait = true,
  }) async {
    final uid = appState.userUid;
    if (notifyBeforeAwait) {
      setState(() {
        _loading = true;
        _errorMessage = null;
      });
    } else {
      _loading = true;
      _errorMessage = null;
    }
    final tutLocal = await ConnectService.instance.loadLocalTutorialCompleted(uid);
    if (!mounted) return;
    setState(() {
      _localTutorialDone = tutLocal;
    });

    try {
      final daily = await ConnectService.instance.getDailyState(
        uid: uid,
        displayName: appState.userName,
      );
      if (!mounted) return;
      setState(() {
        _dailyState = daily;
        _localTutorialDone = daily.profile.tutorialCompleted;
        _loading = false;
        _errorMessage = null;
      });
      _updateCountdown();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = _isPreviewActive
            ? null
            : (e is ConnectApiException
                ? e.message
                : 'Unable to sync daily puzzle right now.');
      });
      _updateCountdown();
    }

    // Load Numix and Memora independently without delaying Connect state
    unawaited(_refreshNumixState(appState));
    unawaited(_refreshMemoraState(appState));
  }

  Future<void> _refreshNumixState(AppState appState) async {
    final uid = appState.userUid;
    try {
      final numixTutLocal =
          await NumixService.instance.loadLocalTutorialCompleted(uid);
      if (mounted) {
        setState(() => _numixTutorialDone = numixTutLocal);
      }
      final numix = await NumixService.instance.getDailyState(
        uid: uid,
        displayName: appState.userName,
      );
      if (!mounted) return;
      setState(() {
        _numixState = numix;
        _numixTutorialDone = numix.profile.tutorialCompleted;
      });
    } catch (_) {}
  }

  Future<void> _openNumix(AppState appState) async {
    final uid = appState.userUid;
    final tutDone = (_numixState?.profile.tutorialCompleted ?? false) ||
        _numixTutorialDone ||
        await NumixService.instance.loadLocalTutorialCompleted(uid);
    if (!mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => tutDone
            ? NumixIntroScreen(
                uid: uid,
                displayName: appState.userName,
                initialDailyState: _numixState,
              )
            : NumixTutorialScreen(
                uid: uid,
                displayName: appState.userName,
              ),
      ),
    );
    if (mounted) {
      _loadGameState(appState);
    }
  }

  Future<void> _openConnect(AppState appState) async {
    final uid = appState.userUid;
    final tutDone = (_dailyState?.profile.tutorialCompleted ?? false) ||
        _localTutorialDone ||
        await ConnectService.instance.loadLocalTutorialCompleted(uid);
    if (!mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => tutDone
            ? ConnectIntroScreen(
                uid: uid,
                displayName: appState.userName,
                initialDailyState: _dailyState,
              )
            : ConnectTutorialScreen(
                uid: uid,
                displayName: appState.userName,
                initialDailyState: _dailyState,
              ),
      ),
    );
    if (mounted) {
      _loadGameState(appState);
    }
  }

  void _openLeaderboard(AppState appState, {int initialTab = 0}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConnectLeaderboardScreen(
          uid: appState.userUid,
          displayName: appState.userName,
          dateKey: _dailyState?.puzzle.dateKey,
          spenteeId: _dailyState?.profile.spenteeId,
          initialTab: initialTab,
        ),
      ),
    ).then((_) {
      if (mounted) _loadGameState(appState);
    });
  }

  Future<void> _refreshMemoraState(AppState appState) async {
    final uid = appState.userUid;
    try {
      final memoraTutLocal =
          await MemoraService.instance.loadLocalTutorialCompleted(uid);
      if (mounted) {
        setState(() => _memoraTutorialDone = memoraTutLocal);
      }
      final memora = await MemoraService.instance.getDailyState(
        uid: uid,
        displayName: appState.userName,
      );
      if (!mounted) return;
      setState(() {
        _memoraState = memora;
        _memoraTutorialDone = memora.profile.tutorialCompleted;
      });
    } catch (_) {}
  }

  Future<void> _openMemora(AppState appState) async {
    final uid = appState.userUid;
    final tutDone = (_memoraState?.profile.tutorialCompleted ?? false) ||
        _memoraTutorialDone ||
        await MemoraService.instance.loadLocalTutorialCompleted(uid);
    if (!mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => tutDone
            ? MemoraIntroScreen(
                uid: uid,
                displayName: appState.userName,
                initialDailyState: _memoraState,
              )
            : MemoraTutorialScreen(
                uid: uid,
                displayName: appState.userName,
              ),
      ),
    );
    if (mounted) _loadGameState(appState);
  }

  String _memoraBadgeText() {
    final att = _memoraState?.attempt;
    final res = _memoraState?.result;
    final ch = _memoraState?.challenge;
    if (att?.isCompleted == true && res != null) {
      return 'Solved • ${res.movesCount} moves';
    }
    if (att?.isInProgress == true && ch != null) {
      return 'Resume ${att!.matchedPairs.length}/${ch.totalPairs} pairs';
    }
    if (ch != null) {
      return 'Daily • ${ch.gridLabel}';
    }
    return 'Daily Challenge';
  }

  String _numixBadgeText() {
    final att = _numixState?.attempt;
    final res = _numixState?.result;
    final ch = _numixState?.challenge;
    if (att?.isCompleted == true && res != null) {
      return 'Solved • ${res.accuracyPercent}%';
    }
    if (att?.isInProgress == true && ch != null) {
      return 'Resume Q${att!.currentIndex + 1}/${ch.questionCount}';
    }
    if (ch != null) {
      return 'Daily • ${ch.difficulty.label}';
    }
    return 'Daily Challenge';
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final profile = _dailyState?.profile;
    final attempt = _dailyState?.attempt;
    final result = _dailyState?.result;
    final puzzle = _dailyState?.puzzle;

    String statusBadge = 'Daily Challenge';
    if (attempt?.isCompleted == true && result != null) {
      statusBadge =
          'Solved • ${ConnectSchedule.formatDurationClock(result.completionTimeMs)}';
    } else if (attempt?.isInProgress == true) {
      statusBadge = 'Resume Challenge';
    } else if (puzzle != null) {
      statusBadge =
          'Daily • ${puzzle.difficulty.label} ${puzzle.size}×${puzzle.size}';
    }

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: ConnectBackground(
        child: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: AppTheme.primaryMint,
            onRefresh: () => _loadGameState(appState),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top row: Top-right Profile Avatar matching other Spentee tabs
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      MascotAvatar(
                        key: const ValueKey('top_right_games_profile_button'),
                        size: 40,
                        initials: appState.userName.isNotEmpty
                            ? appState.userName[0]
                            : 'S',
                        hasGlow: true,
                        onTap: () {
                          if (widget.onOpenProfile != null) {
                            widget.onOpenProfile!();
                          } else {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ProfileScreen(),
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  ),

                  // Glowing Gamepad Icon & Title matching mockup
                  Center(
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF052424),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.primaryMint.withValues(alpha: 0.25),
                            blurRadius: 20,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.sports_esports_outlined,
                        color: AppTheme.primaryMint,
                        size: 36,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Spentee Games',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Quick brain challenges to sharpen your mind and money habits.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF9AB0BF),
                      fontSize: 13.5,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Unique 7-Digit Spentee ID + Friends & Leaderboard Strip
                  if (profile != null && profile.spenteeId.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF071B26).withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFF144252)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'YOUR SPENTEE ID',
                                  style: TextStyle(
                                    color: AppTheme.textGrey,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Text(
                                      profile.spenteeId,
                                      key: const ValueKey('spentee_id_text'),
                                      style: const TextStyle(
                                        color: AppTheme.primaryMint,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    InkWell(
                                      onTap: () {
                                        Clipboard.setData(
                                          ClipboardData(text: profile.spenteeId),
                                        );
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Copied ID ${profile.spenteeId}',
                                            ),
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                      },
                                      child: const Icon(
                                        Icons.copy_rounded,
                                        color: AppTheme.textGrey,
                                        size: 16,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          _MiniHubButton(
                            icon: Icons.group_add_rounded,
                            label: (_dailyState?.pendingFriendRequestsCount ?? 0) > 0
                                ? 'Friends (${_dailyState!.pendingFriendRequestsCount})'
                                : 'Friends',
                            onTap: () => _openLeaderboard(appState, initialTab: 1),
                          ),
                          const SizedBox(width: 8),
                          _MiniHubButton(
                            icon: Icons.leaderboard_rounded,
                            label: 'Ranks',
                            onTap: () => _openLeaderboard(appState, initialTab: 0),
                          ),
                        ],
                      ),
                    ),

                  if (_isPreviewActive)
                    Container(
                      key: const ValueKey('games_dev_preview_banner'),
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF221A08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppTheme.accentAmber.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.science_rounded,
                            color: AppTheme.accentAmber,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'DEV PREVIEW • Local generated puzzle (not live Firebase)',
                              style: TextStyle(
                                color: Color(0xFFFFE082),
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          TextButton(
                            key: const ValueKey('games_dev_preview_exit_btn'),
                            onPressed: () => _exitPreviewMode(appState),
                            child: const Text(
                              'Exit',
                              style: TextStyle(
                                color: AppTheme.primaryMint,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  if (!_isPreviewActive &&
                      _errorMessage != null &&
                      _dailyState == null)
                    Container(
                      key: const ValueKey('games_connection_error_banner'),
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1B2E),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppTheme.accentOrange.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.wifi_off_rounded,
                                color: AppTheme.accentOrange,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _errorMessage!,
                                  style: const TextStyle(
                                    color: Color(0xFFE2ECF3),
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              TextButton(
                                key: const ValueKey('games_connection_retry_btn'),
                                onPressed: _loading
                                    ? null
                                    : () => _loadGameState(appState),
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
                          if (!kReleaseMode &&
                              ConnectService.canEnableLocalPreview()) ...[
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              key: const ValueKey('games_dev_preview_btn'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.primaryMint,
                                side: const BorderSide(
                                  color: AppTheme.primaryMint,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: _loading
                                  ? null
                                  : () => _activatePreviewMode(appState),
                              icon: const Icon(Icons.science_rounded, size: 17),
                              label: const Text(
                                'Play Local Dev Preview',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                  // 1. Connect (Live Daily Challenge Card)
                  InkWell(
                    key: const ValueKey('games_connect_card'),
                    onTap: () => _openConnect(appState),
                    borderRadius: BorderRadius.circular(24),
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: const Color(0xFF062126).withValues(alpha: 0.95),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: AppTheme.primaryMint.withValues(alpha: 0.72),
                          width: 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.primaryMint.withValues(alpha: 0.14),
                            blurRadius: 20,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          const ConnectIconBadge(size: 72),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Connect',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                const Text(
                                  'Match numbers, fill the grid.',
                                  style: TextStyle(
                                    color: Color(0xFFAABCCB),
                                    fontSize: 13.5,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryMint,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Text(
                                    statusBadge,
                                    style: const TextStyle(
                                      color: AppTheme.bgDark,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF04191D),
                              border: Border.all(
                                color: AppTheme.primaryMint,
                                width: 1.5,
                              ),
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: AppTheme.primaryMint,
                              size: 26,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 14),

                  // 2. Numix (Live Missing Number Challenge Card)
                  _PlayableGameHubCard(
                    key: const ValueKey('games_numix_card'),
                    title: 'Numix',
                    subtitle: 'Find the missing number.',
                    badgeText: _numixBadgeText(),
                    accentColor: const Color(0xFF38BDF8),
                    iconWidget: const NumixIconBadge(size: 72),
                    onTap: () => _openNumix(appState),
                  ),

                  const SizedBox(height: 14),

                  // 3. Memora (Live Memory Match Challenge Card)
                  _PlayableGameHubCard(
                    key: const ValueKey('games_memora_card'),
                    title: 'Memora',
                    subtitle: 'Match cards, test your memory.',
                    badgeText: _memoraBadgeText(),
                    accentColor: const Color(0xFFA855F7),
                    iconWidget: const MemoraIconBadge(size: 72),
                    onTap: () => _openMemora(appState),
                  ),

                  const SizedBox(height: 18),

                  // Daily 12:00 PM IST Schedule Countdown Strip
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF061520),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFF103144)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.schedule_rounded,
                          color: AppTheme.primaryMint,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'New daily puzzle at 12:00 PM IST',
                            style: TextStyle(
                              color: AppTheme.textGrey,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          ConnectSchedule.formatCountdown(_nextPuzzleCountdown),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniHubButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _MiniHubButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFF052424),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF12544A)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppTheme.primaryMint, size: 15),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayableGameHubCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String badgeText;
  final Color accentColor;
  final Widget iconWidget;
  final VoidCallback onTap;

  const _PlayableGameHubCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.badgeText,
    required this.accentColor,
    required this.iconWidget,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF062126).withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: accentColor.withValues(alpha: 0.65),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: accentColor.withValues(alpha: 0.14),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            iconWidget,
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFFAABCCB),
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: accentColor,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      badgeText,
                      style: const TextStyle(
                        color: AppTheme.bgDark,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF04191D),
                border: Border.all(color: accentColor, width: 1.5),
              ),
              child: Icon(
                Icons.play_arrow_rounded,
                color: accentColor,
                size: 26,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
