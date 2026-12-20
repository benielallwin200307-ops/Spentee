import 'package:flutter/material.dart';
import '../models/transaction.dart';
import '../services/ad_consent_service.dart';
import '../services/app_tour_strings.dart';
import '../services/notification_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/app_tour_overlay.dart';
import 'add_transaction_screen.dart';
import 'budget_management_screen.dart';
import 'chat_screen.dart';
import 'games_screen.dart';
import 'home_screen.dart';
import 'insights_screen.dart';
import 'profile_screen.dart';
import 'roast_screen.dart';

/// The Main Shell widget holding the persistent Bottom Navigation Bar and primary screens.
/// Bottom Nav: Home | Insights | + (Add) | Spentee AI | Games
class MainShell extends StatefulWidget {
  final int initialIndex;

  const MainShell({super.key, this.initialIndex = 0});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  late int _currentIndex;
  late AppState _appState;
  bool _hasBoundAppState = false;

  // Stable keys for all 7 interactive tour target widgets
  final GlobalKey _homeDashboardTourKey = GlobalKey(
    debugLabel: 'tour_home_dashboard',
  );
  final GlobalKey _addTransactionTourKey = GlobalKey(
    debugLabel: 'tour_add_transaction',
  );
  final GlobalKey _budgetsEntryTourKey = GlobalKey(
    debugLabel: 'tour_budgets_entry',
  );
  final GlobalKey _analyticsNavTourKey = GlobalKey(
    debugLabel: 'tour_analytics_nav',
  );
  final GlobalKey _spenteeAiNavTourKey = GlobalKey(
    debugLabel: 'tour_spentee_ai_nav',
  );
  final GlobalKey _categoriesEntryTourKey = GlobalKey(
    debugLabel: 'tour_categories_entry',
  );
  final GlobalKey _openingBalanceTourKey = GlobalKey(
    debugLabel: 'tour_opening_balance',
  );

  // Interactive tour runtime state
  bool _isTourActive = false;
  bool _isReplaySession = false;
  int _tourStepIndex = 0;
  int _tabBeforeTour = 0;
  Rect? _activeTargetRect;
  bool _initialTourChecked = false;
  int _tourMeasureGeneration = 0;
  bool _consentScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentIndex = widget.initialIndex;
    // Request Android 13+ POST_NOTIFICATIONS permission after first frame and bind tap handler.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      NotificationService.instance.requestPermission();
      NotificationService.instance.setNotificationTapHandler(_handleNotificationPayload);
    });
  }

  void _handleNotificationPayload(String payload) {
    if (!mounted || _isTourActive) return;
    switch (payload) {
      case 'route:insights':
        setState(() => _currentIndex = 1);
        break;
      case 'route:roast':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const RoastScreen()),
        );
        break;
      case 'route:add_transaction':
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                const AddTransactionScreen(initialType: TransactionType.expense),
          ),
        );
        break;
      case 'route:budgets':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const BudgetManagementScreen()),
        );
        break;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _appState = AppStateScope.of(context);
    _hasBoundAppState = true;

    if (_appState.consumeAppTourReplayRequest()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final shellRoute = ModalRoute.of(context);
        if (shellRoute != null && !shellRoute.isCurrent) {
          Navigator.of(context).popUntil((route) => route == shellRoute);
        }
        _startTour(isReplay: true, startStep: 0);
      });
      return;
    }

    if (!_initialTourChecked && !_isTourActive) {
      _initialTourChecked = true;
      if (_appState.shouldShowInitialAppTour) {
        final resumeStep = _appState.appTourResumeStep;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (_appState.shouldShowInitialAppTour && !_isTourActive) {
            _startTour(isReplay: false, startStep: resumeStep);
          }
        });
      } else {
        _scheduleConsentIfNeeded();
      }
    }
  }

  void _scheduleConsentIfNeeded() {
    if (_consentScheduled || _isTourActive) return;
    _consentScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isTourActive) {
        _consentScheduled = false;
        return;
      }
      AdConsentService.instance.gatherConsentAndInitializeAdsIfPermitted();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_hasBoundAppState || !_isTourActive) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      if (!_isReplaySession) {
        _appState.saveAppTourProgress(_tourStepIndex, forcePersist: true);
      }
    } else if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isTourActive) {
          _measureCurrentStepTarget(_tourMeasureGeneration);
        }
      });
    }
  }

  @override
  void didChangeMetrics() {
    if (!_isTourActive) return;
    final gen = _tourMeasureGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isTourActive && gen == _tourMeasureGeneration) {
        _measureCurrentStepTarget(gen);
      }
    });
  }

  @override
  void dispose() {
    NotificationService.instance.setNotificationTapHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    _tourMeasureGeneration++;
    super.dispose();
  }

  GlobalKey _keyForTarget(AppTourTargetId id) {
    switch (id) {
      case AppTourTargetId.homeDashboard:
        return _homeDashboardTourKey;
      case AppTourTargetId.addTransaction:
        return _addTransactionTourKey;
      case AppTourTargetId.budgets:
        return _budgetsEntryTourKey;
      case AppTourTargetId.analytics:
        return _analyticsNavTourKey;
      case AppTourTargetId.spenteeAi:
        return _spenteeAiNavTourKey;
      case AppTourTargetId.categories:
        return _categoriesEntryTourKey;
      case AppTourTargetId.openingBalance:
        return _openingBalanceTourKey;
    }
  }

  void _startTour({required bool isReplay, required int startStep}) {
    if (_isTourActive && !isReplay) return;
    _tabBeforeTour = _currentIndex;
    _isReplaySession = isReplay;
    final clampedStep = startStep.clamp(0, AppTourStrings.steps.length - 1);
    _activateTourStep(clampedStep, saveProgress: !isReplay);
  }

  void _activateTourStep(int stepIndex, {bool saveProgress = true}) {
    final spec = AppTourStrings.steps[stepIndex];
    final gen = ++_tourMeasureGeneration;
    setState(() {
      _isTourActive = true;
      _tourStepIndex = stepIndex;
      _currentIndex = spec.targetTabIndex;
    });

    if (saveProgress && !_isReplaySession && _hasBoundAppState) {
      _appState.saveAppTourProgress(stepIndex);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !_isTourActive || gen != _tourMeasureGeneration) return;
      final key = _keyForTarget(spec.targetId);
      final targetContext = key.currentContext;
      if (targetContext != null && spec.needsScrollEnsureVisible) {
        try {
          await Scrollable.ensureVisible(
            targetContext,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            alignment: 0.35,
          );
        } catch (_) {
          // Safe fallback if target has no scrollable ancestor.
        }
      }
      if (!mounted || !_isTourActive || gen != _tourMeasureGeneration) return;
      _measureCurrentStepTarget(gen);
    });
  }

  void _measureCurrentStepTarget(int gen) {
    if (!mounted || !_isTourActive || gen != _tourMeasureGeneration) return;
    final spec = AppTourStrings.steps[_tourStepIndex];
    final targetContext = _keyForTarget(spec.targetId).currentContext;
    Rect? nextRect;
    final renderObject = targetContext?.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      final topLeft = renderObject.localToGlobal(Offset.zero);
      nextRect = topLeft & renderObject.size;
    }
    if (nextRect != _activeTargetRect) {
      setState(() {
        _activeTargetRect = nextRect;
      });
    }
  }

  void _onTourNext() {
    if (!_isTourActive) return;
    if (_tourStepIndex < AppTourStrings.steps.length - 1) {
      _activateTourStep(_tourStepIndex + 1);
    }
  }

  void _onTourBack() {
    if (!_isTourActive) return;
    if (_tourStepIndex > 0) {
      _activateTourStep(_tourStepIndex - 1);
    }
  }

  void _endTour({required bool markCompleted}) {
    _tourMeasureGeneration++;
    final restoreTab = _tabBeforeTour;
    setState(() {
      _isTourActive = false;
      _activeTargetRect = null;
      _currentIndex = restoreTab;
    });
    if (markCompleted && _hasBoundAppState) {
      _appState.completeAppTour();
    }
    _scheduleConsentIfNeeded();
  }

  void _onTabSelected(int index) {
    if (index == 2) {
      // Center Add button opens AddTransactionScreen
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              const AddTransactionScreen(initialType: TransactionType.expense),
        ),
      );
      return;
    }
    setState(() {
      _currentIndex = index;
    });
  }

  bool _isProfileTourTarget(AppTourTargetId id) {
    return id == AppTourTargetId.budgets ||
        id == AppTourTargetId.categories ||
        id == AppTourTargetId.openingBalance;
  }

  void _openProfileScreen() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          onReplayTour: () {
            Navigator.of(context).pop();
            _startTour(isReplay: true, startStep: 0);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Map nav indices: 0 Home, 1 Insights, 2 (+), 3 Spentee AI, 4 Games.
    // Index 5 holds ProfileScreen exclusively during Profile-targeted tour steps.
    final screens = [
      HomeScreen(
        dashboardTourKey: _homeDashboardTourKey,
        isAdActive: _currentIndex == 0 && !_isTourActive,
        onOpenInsights: () => setState(() => _currentIndex = 1),
        onOpenChallenges: () => setState(() => _currentIndex = 4),
        onOpenProfile: _openProfileScreen,
      ),
      InsightsScreen(
        isAdActive: _currentIndex == 1 && !_isTourActive,
        onOpenProfile: _openProfileScreen,
      ),
      const SizedBox.shrink(), // Placeholder for center Add button
      ChatScreen(
        isAdActive: _currentIndex == 3 && !_isTourActive,
        onOpenProfile: _openProfileScreen,
      ),
      GamesScreen(onOpenProfile: _openProfileScreen),
      ProfileScreen(
        manageBudgetTourKey: _budgetsEntryTourKey,
        categoriesTourKey: _categoriesEntryTourKey,
        openingBalanceTourKey: _openingBalanceTourKey,
        onReplayTour: () => _startTour(isReplay: true, startStep: 0),
      ),
    ];

    final bool showingProfileForTour = _isTourActive &&
        _isProfileTourTarget(AppTourStrings.steps[_tourStepIndex].targetId);
    final int displayedStackIndex =
        showingProfileForTour ? 5 : _currentIndex;

    final theme = MascotThemeData.of(context);

    return PopScope(
      canPop: !_isTourActive,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isTourActive) {
          if (_tourStepIndex > 0) {
            _onTourBack();
          } else {
            _endTour(markCompleted: true);
          }
        }
      },
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: AppTheme.bgDark,
            body: IndexedStack(
              index: displayedStackIndex,
              children: screens,
            ),
            bottomNavigationBar: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF061220),
                border: const Border(
                  top: BorderSide(color: Color(0x1F38BDF8), width: 1),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 16,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Expanded(
                        child: _NavBarItem(
                          icon: Icons.home_rounded,
                          label: 'Home',
                          isSelected: _currentIndex == 0,
                          onTap: () => _onTabSelected(0),
                        ),
                      ),
                      Expanded(
                        child: _NavBarItem(
                          key: _analyticsNavTourKey,
                          icon: Icons.bar_chart_rounded,
                          label: 'Insights',
                          isSelected: _currentIndex == 1,
                          onTap: () => _onTabSelected(1),
                        ),
                      ),
                      // Raised Center '+' Button with radiant glow
                      GestureDetector(
                        key: _addTransactionTourKey,
                        onTap: () => _onTabSelected(2),
                        child: Container(
                          width: 52,
                          height: 52,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            color: theme.primaryAccent,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color:
                                    theme.primaryAccent.withValues(alpha: 0.5),
                                blurRadius: 16,
                                spreadRadius: 2,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.add_rounded,
                            color: AppTheme.bgDark,
                            size: 32,
                          ),
                        ),
                      ),
                      Expanded(
                        child: _NavBarItem(
                          key: _spenteeAiNavTourKey,
                          icon: Icons.chat_bubble_rounded,
                          label: 'Spentee AI',
                          isSelected: _currentIndex == 3,
                          onTap: () => _onTabSelected(3),
                        ),
                      ),
                      Expanded(
                        child: _NavBarItem(
                          key: const ValueKey('games_nav_tab'),
                          icon: Icons.sports_esports_rounded,
                          label: 'Games',
                          isSelected: _currentIndex == 4,
                          onTap: () => _onTabSelected(4),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          if (_isTourActive)
            AppTourOverlay(
              stepIndex: _tourStepIndex,
              totalSteps: AppTourStrings.steps.length,
              targetRect: _activeTargetRect,
              stepSpec: AppTourStrings.steps[_tourStepIndex],
              onNext: _onTourNext,
              onBack: _onTourBack,
              onSkip: () => _endTour(markCompleted: true),
              onFinish: () => _endTour(markCompleted: true),
            ),
        ],
      ),
    );
  }
}

class _NavBarItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _NavBarItem({
    super.key,
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MascotThemeData.of(context);
    final color = isSelected ? theme.primaryAccent : AppTheme.textGrey;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
