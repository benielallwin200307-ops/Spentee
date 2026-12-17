import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'theme/app_theme.dart';
import 'state/app_state.dart';
import 'screens/splash_screen.dart';
import 'screens/email_verification_screen.dart';
import 'screens/main_shell.dart';
import 'services/ad_consent_service.dart';
import 'services/notification_service.dart';
import 'services/auth_service.dart';
import 'widgets/christmas_snow_overlay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } catch (e) {
    debugPrint('Firebase initialization error: $e');
  }

  // Initialize Google Sign-In with Android Credential Manager in the background
  AuthService.instance.init().catchError((e) {
    debugPrint('AuthService init error: $e');
  });

  final appState = AppState();
  try {
    await appState.initFromStorage();
  } catch (e) {
    debugPrint('AppState storage init error: $e');
  }

  // Launch Flutter UI immediately to avoid any black screen or cold-start blocking.
  runApp(SpenteeApp(appState: appState));

  // Initialize notification channels and reschedule saved reminders asynchronously in the background.
  NotificationService.instance.init().then((_) {
    if (appState.isAuthenticated &&
        appState.userUid.isNotEmpty &&
        !appState.requiresEmailVerification) {
      final scheduledUid = appState.userUid;
      NotificationService.instance.rescheduleAll(
        notifications: appState.notifications,
        notificationTime: appState.notificationTime,
        transactions: appState.transactions,
        budgets: appState.budgets,
        savingsGoals: appState.savingsGoals,
        language: appState.selectedLanguage,
        currencySymbol: appState.currencySymbol,
        intensity: appState.roastIntensity,
        recentRoastIds: appState.recentRoastIds,
        notificationHistory: appState.notificationHistory,
        onHistoryUpdated: (updated) =>
            appState.updateNotificationHistoryFromScheduler(scheduledUid, updated),
        isAuthenticated: true,
        accountUid: scheduledUid,
        nowOverride: appState.currentDateTime,
      );
    } else {
      NotificationService.instance.cancelAll();
    }
  }).catchError((e) {
    debugPrint('NotificationService background init error: $e');
  });
}


/// The root widget of Spentee.
class SpenteeApp extends StatefulWidget {
  final AppState? appState;
  const SpenteeApp({super.key, this.appState});

  @override
  State<SpenteeApp> createState() => _SpenteeAppState();
}

class _SpenteeAppState extends State<SpenteeApp> with WidgetsBindingObserver {
  late final AppState _appState;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appState = widget.appState ?? AppState();
    if (widget.appState == null) {
      _appState.initFromStorage();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _appState.checkForNewMonthOnResume();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _appState.checkForNewMonthOnResume();
      _appState.rescheduleNotifications();
      if (_appState.isAuthenticated && !_appState.requiresEmailVerification) {
        AdConsentService.instance.onAppResumed();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _appState.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppStateScope(
      state: _appState,
      child: MaterialApp(
        title: 'Spentee',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        builder: (context, child) {
          if (child == null) return const SizedBox.shrink();
          final appState = AppStateScope.of(context);
          return ChristmasSnowOverlay(
            enabled: appState.snowEffectEnabled,
            child: child,
          );
        },
        home: _appState.isAuthenticated
            ? (_appState.requiresEmailVerification
                ? const EmailVerificationScreen()
                : const MainShell())
            : const SplashScreen(),
      ),
    );
  }
}
