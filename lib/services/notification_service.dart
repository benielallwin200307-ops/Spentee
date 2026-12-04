import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/budget.dart';
import '../models/roast.dart';
import '../models/savings_goal.dart';
import '../models/transaction.dart';
import 'roast_engine.dart';
import 'roast_library.dart';
import 'sensitive_spending_classifier.dart';

/// Notification IDs — keep them stable so cancel works correctly.
class NotifId {
  static const int daily = 1;
  static const int weekly = 2;
  static const int roasts = 3; // Legacy ID / Morning Roast
  static const int roastMorning = 3;
  static const int roastEvening = 4;
  // Legacy schedules to explicitly cancel
  static const int legacyRoast2PM = 14;
  static const int legacyRoast9PM = 21;
  // Budget alerts are fired imperatively via showBudgetAlert(); no fixed ID.
  static const int budgetBase = 100;
}

/// Notification channel IDs.
class _Channel {
  static const String reminders = 'spentee_reminders';
  static const String budget = 'spentee_budget';
  static const String roasts = 'spentee_roasts';
}

/// Snapshot of an active scheduled notification tracked by [NotificationService].
class ScheduledNotificationEntry {
  final int id;
  final String channelId;
  final String title;
  final String body;
  final tz.TZDateTime scheduledAt;
  final String accountUid;
  final String kind;
  final bool repeating;
  final RoastCategory? situation;

  const ScheduledNotificationEntry({
    required this.id,
    required this.channelId,
    required this.title,
    required this.body,
    required this.scheduledAt,
    required this.accountUid,
    required this.kind,
    required this.repeating,
    this.situation,
  });
}

/// Singleton service that wraps flutter_local_notifications.
/// Call [NotificationService.init()] once at app start-up.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialised = false;
  bool get isInitialised => _initialised;
  bool _useFakePluginForTesting = false;
  bool get shouldRunReschedule =>
      _initialised || _useFakePluginForTesting || onRescheduleForTesting != null;

  Future<void>? _initFuture;
  bool _preventAutoInitForTesting = false;
  Future<void> _scheduleQueue = Future<void>.value();
  final Map<int, ScheduledNotificationEntry> _trackedScheduled = {};

  @visibleForTesting
  List<ScheduledNotificationEntry> get scheduledNotificationsForTesting =>
      List.unmodifiable(_trackedScheduled.values);

  @visibleForTesting
  void Function(String categoryName, int percent)? onBudgetAlertForTesting;

  @visibleForTesting
  VoidCallback? onRescheduleForTesting;

  @visibleForTesting
  void setInitialisedForTesting([bool val = false, bool preventAutoInit = true]) {
    _initialised = val;
    _initFuture = null;
    _preventAutoInitForTesting = preventAutoInit && !val;
    if (!val && preventAutoInit) {
      _useFakePluginForTesting = false;
    }
  }

  @visibleForTesting
  void setUseFakePluginForTesting(bool val) {
    _useFakePluginForTesting = val;
    _initialised = val;
    _initFuture = null;
    _preventAutoInitForTesting = !val;
    _trackedScheduled.clear();
  }

  @visibleForTesting
  void resetForTesting() {
    _useFakePluginForTesting = false;
    _initialised = false;
    _initFuture = null;
    _preventAutoInitForTesting = true;
    _canScheduleExactAlarmsForTesting = null;
    _trackedScheduled.clear();
    onRescheduleForTesting = null;
    onBudgetAlertForTesting = null;
  }

  @visibleForTesting
  void setInitFutureForTesting(Future<void>? future) {
    _initFuture = future;
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final next = _scheduleQueue.then((_) => action());
    _scheduleQueue = next.then((_) {}, onError: (_, _) {});
    return next;
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Initialisation
  // ──────────────────────────────────────────────────────────────────────────

  /// Initializes timezone data, notification channels, and the notification plugin.
  /// Multiple concurrent callers will await the same initialization task.
  Future<void> init() {
    if (_initialised) return Future.value();
    _initFuture ??= _doInit();
    return _initFuture!;
  }

  Future<void> _doInit() async {
    try {
      // Set up timezone data.
      tz.initializeTimeZones();
      await _configureLocalTimezone();

      // Android initialisation — use the launcher icon.
      const AndroidInitializationSettings androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');

      const InitializationSettings settings =
          InitializationSettings(android: androidSettings);

      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: _onNotificationTap,
      );
      _initialised = true;
      // Create notification channels (Android 8+).
      await _createChannels();
      debugPrint('NotificationService: successfully initialised');
    } catch (e, st) {
      debugPrint('NotificationService init error: $e\n$st');
      _initFuture = null;
    }
  }

  /// Ensures initialization is completed before executing scheduling or cancellation.
  /// If initialization is running, awaits completion. Never silently discards requests.
  Future<bool> _ensureInitialised() async {
    if (_useFakePluginForTesting) return true;
    if (_initialised) return true;
    if (_initFuture != null) {
      await _initFuture;
      return _initialised || _useFakePluginForTesting;
    }
    if (_preventAutoInitForTesting) {
      return false;
    }
    await init();
    return _initialised;
  }

  /// Configures tz.local to the device's actual timezone with resilient offset matching.
  Future<void> _configureLocalTimezone() async {
    bool configured = false;
    try {
      final tzInfo = await FlutterTimezone.getLocalTimezone()
          .timeout(const Duration(seconds: 10));
      final identifier = tzInfo.identifier.trim();
      if (identifier.isNotEmpty && tz.timeZoneDatabase.locations.containsKey(identifier)) {
        tz.setLocalLocation(tz.getLocation(identifier));
        configured = true;
        debugPrint('NotificationService: local timezone configured to $identifier');
      } else if (identifier.isNotEmpty) {
        debugPrint('NotificationService: timezone "$identifier" not in tz database; attempting offset fallback');
      }
    } catch (e) {
      debugPrint('NotificationService: platform timezone detection failed or timed out: $e');
    }

    if (configured) return;

    // Resilient fallback: match by device system timezone offset rather than blindly falling back to UTC
    try {
      final systemOffset = DateTime.now().timeZoneOffset;
      tz.Location? matched;
      for (final loc in tz.timeZoneDatabase.locations.values) {
        if (tz.TZDateTime.now(loc).timeZoneOffset == systemOffset) {
          matched = loc;
          if (loc.name.contains('/') && !loc.name.startsWith('Etc/')) {
            break;
          }
        }
      }
      if (matched != null) {
        tz.setLocalLocation(matched);
        debugPrint('NotificationService: local timezone matched by device system offset $systemOffset -> ${matched.name}');
        return;
      }
    } catch (e) {
      debugPrint('NotificationService: error matching timezone by offset: $e');
    }

    // Last-resort fallback with explicit warning
    debugPrint('NotificationService: WARNING - could not resolve device timezone; falling back to UTC as last resort');
    try {
      tz.setLocalLocation(tz.getLocation('UTC'));
    } catch (_) {}
  }

  /// Request Android 13+ POST_NOTIFICATIONS permission.
  /// Returns true if permission is granted (or not needed).
  Future<bool> requestPermission() async {
    if (!_initialised) {
      if (_initFuture != null) {
        await _initFuture;
      }
      if (!_initialised) return false;
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return true;
    final granted = await android.requestNotificationsPermission();
    return granted ?? false;
  }

  bool? _canScheduleExactAlarmsForTesting;

  @visibleForTesting
  void setCanScheduleExactAlarmsForTesting(bool? val) {
    _canScheduleExactAlarmsForTesting = val;
  }

  /// Check whether exact alarms can be scheduled on this device (Android 12+).
  Future<bool> canScheduleExactAlarms() async {
    if (_canScheduleExactAlarmsForTesting != null) {
      return _canScheduleExactAlarmsForTesting!;
    }
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        final can = await android.canScheduleExactNotifications();
        if (can != null) return can;
      }
    } catch (_) {}
    try {
      final status = await Permission.scheduleExactAlarm.status;
      return status.isGranted;
    } catch (_) {}
    return false;
  }

  /// Check whether notifications are currently enabled in system settings.
  Future<bool> areNotificationsEnabled() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        final enabled = await android.areNotificationsEnabled();
        if (enabled != null) return enabled;
      }
    } catch (_) {}
    try {
      final status = await Permission.notification.status;
      return status.isGranted;
    } catch (_) {}
    return true;
  }

  /// Request exact alarm permission by taking the user to system "Alarms & Reminders" settings.
  Future<bool> requestExactAlarmsPermission() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        await android.requestExactAlarmsPermission();
        return await canScheduleExactAlarms();
      }
    } catch (_) {}
    try {
      final status = await Permission.scheduleExactAlarm.request();
      return status.isGranted;
    } catch (_) {}
    return false;
  }

  /// Open device settings directly for alarms or general app settings.
  Future<void> openAlarmSettings() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        await android.requestExactAlarmsPermission();
        return;
      }
    } catch (_) {}
    await openAppSettings();
  }

  /// Open device general app settings.
  Future<void> openDeviceAppSettings() async {
    await openAppSettings();
  }

  Future<AndroidScheduleMode> _determineScheduleMode() async {
    try {
      final canExact = await canScheduleExactAlarms();
      if (canExact) {
        return AndroidScheduleMode.exactAllowWhileIdle;
      }
    } catch (_) {}
    return AndroidScheduleMode.inexactAllowWhileIdle;
  }

  Future<void> _createChannels() async {
    if (!_initialised) return;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;

    await android.createNotificationChannel(const AndroidNotificationChannel(
      _Channel.reminders,
      'Spending Reminders',
      description: 'Daily and weekly spending log reminders',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      showBadge: true,
    ));

    await android.createNotificationChannel(const AndroidNotificationChannel(
      _Channel.budget,
      'Budget Alerts',
      description: 'Alerts when a budget threshold is reached',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      showBadge: true,
    ));

    await android.createNotificationChannel(const AndroidNotificationChannel(
      _Channel.roasts,
      'AI Roast & Motivation',
      description: 'Daily motivational messages from your Spentee companion',
      importance: Importance.defaultImportance,
      playSound: true,
      enableVibration: true,
      showBadge: true,
    ));
  }

  void _onNotificationTap(NotificationResponse response) {
    // Navigation can be wired up here in future iterations.
    debugPrint('Notification tapped: ${response.id}');
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Schedule helpers
  // ──────────────────────────────────────────────────────────────────────────

  /// Returns the next TZDateTime that matches [hour]:[minute] in local tz.
  /// Optionally accepts [customNow] for unit test verification.
  @visibleForTesting
  tz.TZDateTime nextInstanceOf(int hour, int minute, [tz.TZDateTime? customNow]) {
    final now = customNow ?? tz.TZDateTime.now(tz.local);
    tz.TZDateTime scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  tz.TZDateTime _nextInstanceOf(int hour, int minute, [tz.TZDateTime? customNow]) =>
      nextInstanceOf(hour, minute, customNow);

  /// Returns the next Sunday at [hour]:[minute].
  tz.TZDateTime _nextSundayAt(int hour, int minute, [tz.TZDateTime? customNow]) {
    tz.TZDateTime dt = _nextInstanceOf(hour, minute, customNow);
    // DateTime.sunday == 7
    while (dt.weekday != DateTime.sunday) {
      dt = dt.add(const Duration(days: 1));
    }
    return dt;
  }

  static (int, int) _parseTime(String timeStr, {int defaultHour = 22, int defaultMinute = 0}) {
    final parts = timeStr.split(':');
    final h = (int.tryParse(parts[0]) ?? defaultHour).clamp(0, 23);
    final m = (int.tryParse(parts.length > 1 ? parts[1] : '$defaultMinute') ?? defaultMinute).clamp(0, 59);
    return (h, m);
  }

  /// Resolves the scheduled hour/minute for AI Roasts while avoiding bursts close
  /// to the daily reminder time when both are enabled.
  static (int, int) _resolveRoastSlot({
    String? preferredTime,
    required bool dailyEnabled,
    String? dailyTime,
  }) {
    var (hour, minute) = preferredTime != null && preferredTime.trim().isNotEmpty
        ? _parseTime(preferredTime.trim(), defaultHour: 18, defaultMinute: 0)
        : (18, 0);

    if (dailyEnabled && dailyTime != null && dailyTime.trim().isNotEmpty) {
      final (dailyH, dailyM) = _parseTime(dailyTime.trim());
      final roastMins = hour * 60 + minute;
      final dailyMins = dailyH * 60 + dailyM;
      if ((roastMins - dailyMins).abs() < 90) {
        hour = dailyH >= 12 ? (dailyH - 3).clamp(9, 21) : (dailyH + 3).clamp(9, 21);
      }
    }
    return (hour, minute);
  }

  Future<void> _platformCancel(int id) async {
    _trackedScheduled.remove(id);
    if (_useFakePluginForTesting) return;
    await _plugin.cancel(id);
  }

  Future<void> _platformCancelAll() async {
    _trackedScheduled.clear();
    if (_useFakePluginForTesting) return;
    await _plugin.cancelAll();
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Public schedule / cancel API
  // ──────────────────────────────────────────────────────────────────────────

  /// Schedule the Daily Spending Log reminder.
  /// Scheduled every day at [timeStr] ("HH:MM"), defaulting to 22:00 (10:00 PM).
  /// Notification message: "Have you added all your expenses for today?"
  Future<void> scheduleDailyReminder([
    String timeStr = '22:00',
    DateTime? nowOverride,
    String accountUid = '',
  ]) {
    return _enqueue(() => _scheduleDailyReminderInternal(
          timeStr: timeStr,
          nowOverride: nowOverride,
          accountUid: accountUid,
        ));
  }

  Future<void> _scheduleDailyReminderInternal({
    required String timeStr,
    DateTime? nowOverride,
    String accountUid = '',
  }) async {
    final ready = await _ensureInitialised();
    if (!ready) {
      debugPrint('NotificationService: Cannot schedule daily reminder - initialization incomplete');
      return;
    }
    await _platformCancel(NotifId.daily);
    final (hour, minute) = _parseTime(timeStr);
    final scheduleMode = await _determineScheduleMode();
    final effectiveNow = nowOverride != null
        ? tz.TZDateTime.from(nowOverride, tz.local)
        : tz.TZDateTime.now(tz.local);
    final scheduledAt = _nextInstanceOf(hour, minute, effectiveNow);

    const title = 'Daily Reminder';
    const body = 'Have you added all your expenses for today?';

    const androidDetails = AndroidNotificationDetails(
      _Channel.reminders,
      'Spending Reminders',
      channelDescription: 'Daily spending log reminder',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
      channelShowBadge: true,
      visibility: NotificationVisibility.public,
      category: AndroidNotificationCategory.reminder,
      icon: '@mipmap/ic_launcher',
    );

    if (!_useFakePluginForTesting) {
      try {
        await _plugin.zonedSchedule(
          NotifId.daily,
          title,
          body,
          scheduledAt,
          const NotificationDetails(android: androidDetails),
          androidScheduleMode: scheduleMode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.time,
        );
        debugPrint('NotificationService: daily reminder scheduled at $hour:$minute (mode: $scheduleMode)');
      } catch (e) {
        debugPrint('NotificationService: fallback inexact schedule daily: $e');
        await _plugin.zonedSchedule(
          NotifId.daily,
          title,
          body,
          scheduledAt,
          const NotificationDetails(android: androidDetails),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.time,
        );
      }
    }

    _trackedScheduled[NotifId.daily] = ScheduledNotificationEntry(
      id: NotifId.daily,
      channelId: _Channel.reminders,
      title: title,
      body: body,
      scheduledAt: scheduledAt,
      accountUid: accountUid,
      kind: 'daily',
      repeating: true,
    );
  }

  /// Schedule the Weekly Spending Summary every Sunday at 09:00.
  Future<void> scheduleWeeklyReminder({
    DateTime? nowOverride,
    String accountUid = '',
  }) {
    return _enqueue(() => _scheduleWeeklyReminderInternal(
          nowOverride: nowOverride,
          accountUid: accountUid,
        ));
  }

  Future<void> _scheduleWeeklyReminderInternal({
    DateTime? nowOverride,
    String accountUid = '',
  }) async {
    final ready = await _ensureInitialised();
    if (!ready) {
      debugPrint('NotificationService: Cannot schedule weekly reminder - initialization incomplete');
      return;
    }
    await _platformCancel(NotifId.weekly);
    final scheduleMode = await _determineScheduleMode();
    final effectiveNow = nowOverride != null
        ? tz.TZDateTime.from(nowOverride, tz.local)
        : tz.TZDateTime.now(tz.local);
    final scheduledAt = _nextSundayAt(9, 0, effectiveNow);

    const title = '📊 Weekly Spending Summary';
    const body = 'Your Spentee AI weekly cash-flow breakdown is ready!';

    const androidDetails = AndroidNotificationDetails(
      _Channel.reminders,
      'Spending Reminders',
      channelDescription: 'Weekly summary reminder',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
      channelShowBadge: true,
      visibility: NotificationVisibility.public,
      category: AndroidNotificationCategory.reminder,
      icon: '@mipmap/ic_launcher',
    );

    if (!_useFakePluginForTesting) {
      try {
        await _plugin.zonedSchedule(
          NotifId.weekly,
          title,
          body,
          scheduledAt,
          const NotificationDetails(android: androidDetails),
          androidScheduleMode: scheduleMode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        );
        debugPrint('NotificationService: weekly reminder scheduled (mode: $scheduleMode)');
      } catch (e) {
        debugPrint('NotificationService: fallback inexact schedule weekly: $e');
        await _plugin.zonedSchedule(
          NotifId.weekly,
          title,
          body,
          scheduledAt,
          const NotificationDetails(android: androidDetails),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        );
      }
    }

    _trackedScheduled[NotifId.weekly] = ScheduledNotificationEntry(
      id: NotifId.weekly,
      channelId: _Channel.reminders,
      title: title,
      body: body,
      scheduledAt: scheduledAt,
      accountUid: accountUid,
      kind: 'weekly',
      repeating: true,
    );
  }

  /// Cancel all scheduled roast reminders and legacy schedules (2:00 PM, 9:00 PM).
  Future<void> cancelRoastReminders() {
    return _enqueue(() => _cancelRoastRemindersInternal());
  }

  Future<void> _cancelRoastRemindersInternal() async {
    final ready = await _ensureInitialised();
    if (!ready) return;
    await _platformCancel(NotifId.roastMorning);
    await _platformCancel(NotifId.roastEvening);
    await _platformCancel(NotifId.legacyRoast2PM);
    await _platformCancel(NotifId.legacyRoast9PM);
  }

  /// Backward-compatible single method delegating to roast scheduling.
  Future<void> scheduleRoastReminder({
    List<Transaction> transactions = const [],
    List<Budget> budgets = const [],
    List<SavingsGoal> savingsGoals = const [],
    String language = 'English',
    RoastIntensity intensity = RoastIntensity.savage,
    List<String> recentRoastIds = const [],
    bool enabled = true,
    bool isAuthenticated = true,
    String accountUid = '',
    String? preferredTime,
    bool dailyEnabled = false,
    String? dailyTime,
    DateTime? nowOverride,
  }) async {
    await scheduleRoastReminders(
      transactions: transactions,
      budgets: budgets,
      savingsGoals: savingsGoals,
      language: language,
      intensity: intensity,
      recentRoastIds: recentRoastIds,
      enabled: enabled,
      isAuthenticated: isAuthenticated,
      accountUid: accountUid,
      preferredTime: preferredTime,
      dailyEnabled: dailyEnabled,
      dailyTime: dailyTime,
      nowOverride: nowOverride,
    );
  }

  /// Schedules at most one next upcoming, one-shot, account-scoped AI Roast
  /// notification when roasts are enabled, an account is authenticated, and
  /// verified transaction context exists. Never uses indefinite repeating alarms
  /// that freeze stale spending text across days or accounts.
  Future<void> scheduleRoastReminders({
    List<Transaction> transactions = const [],
    List<Budget> budgets = const [],
    List<SavingsGoal> savingsGoals = const [],
    String language = 'English',
    RoastIntensity intensity = RoastIntensity.savage,
    List<String> recentRoastIds = const [],
    bool enabled = true,
    bool isAuthenticated = true,
    String accountUid = '',
    String? preferredTime,
    bool dailyEnabled = false,
    String? dailyTime,
    DateTime? nowOverride,
  }) {
    return _enqueue(() => _scheduleRoastRemindersInternal(
          transactions: transactions,
          budgets: budgets,
          savingsGoals: savingsGoals,
          language: language,
          intensity: intensity,
          recentRoastIds: recentRoastIds,
          enabled: enabled,
          isAuthenticated: isAuthenticated,
          accountUid: accountUid,
          preferredTime: preferredTime,
          dailyEnabled: dailyEnabled,
          dailyTime: dailyTime,
          nowOverride: nowOverride,
        ));
  }

  Future<void> _scheduleRoastRemindersInternal({
    required List<Transaction> transactions,
    required List<Budget> budgets,
    required List<SavingsGoal> savingsGoals,
    required String language,
    required RoastIntensity intensity,
    required List<String> recentRoastIds,
    required bool enabled,
    required bool isAuthenticated,
    required String accountUid,
    String? preferredTime,
    required bool dailyEnabled,
    String? dailyTime,
    DateTime? nowOverride,
  }) async {
    final ready = await _ensureInitialised();
    if (!ready) {
      debugPrint('NotificationService: Cannot schedule roast reminders - initialization incomplete');
      return;
    }

    if (!enabled || !isAuthenticated) {
      await _cancelRoastRemindersInternal();
      return;
    }

    final (hour, minute) = _resolveRoastSlot(
      preferredTime: preferredTime,
      dailyEnabled: dailyEnabled,
      dailyTime: dailyTime,
    );
    final effectiveNow = nowOverride != null
        ? tz.TZDateTime.from(nowOverride, tz.local)
        : tz.TZDateTime.now(tz.local);
    final scheduledAt = _nextInstanceOf(hour, minute, effectiveNow);
    final canonLang = RoastLibrary.normalizeLanguage(language);

    // Evaluate financial state as of the actual scheduled delivery timestamp
    // so claims about "today" or "this month" stay accurate when delivered.
    final roast = DynamicRoastEngine.generateNotificationRoast(
      transactions: transactions,
      budgets: budgets,
      savingsGoals: savingsGoals,
      language: canonLang,
      intensity: intensity,
      recentRoastIds: recentRoastIds,
      referenceDate: scheduledAt,
    );

    if (roast == null) {
      await _cancelRoastRemindersInternal();
      return;
    }

    const title = '🔥 Spentee AI Roast';
    final existing = _trackedScheduled[NotifId.roasts];
    if (existing != null &&
        existing.accountUid == accountUid &&
        existing.channelId == _Channel.roasts &&
        existing.title == title &&
        existing.body == roast.text &&
        existing.scheduledAt.difference(scheduledAt).inSeconds.abs() < 60 &&
        existing.scheduledAt.isAfter(effectiveNow) &&
        !_trackedScheduled.containsKey(NotifId.roastEvening) &&
        !_trackedScheduled.containsKey(NotifId.legacyRoast2PM) &&
        !_trackedScheduled.containsKey(NotifId.legacyRoast9PM)) {
      return;
    }

    // Cancel stale, legacy, and duplicate slots before scheduling the fresh one-shot roast
    await _cancelRoastRemindersInternal();

    final scheduleMode = await _determineScheduleMode();
    await _scheduleSingleRoast(
      id: NotifId.roasts,
      title: title,
      body: roast.text,
      scheduledAt: scheduledAt,
      accountUid: accountUid,
      situation: roast.situation,
      scheduleMode: scheduleMode,
    );

    debugPrint(
      'NotificationService: scheduled one-shot roast at ${scheduledAt.toIso8601String()} ($canonLang)',
    );
  }

  Future<void> _scheduleSingleRoast({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledAt,
    required String accountUid,
    required RoastCategory? situation,
    required AndroidScheduleMode scheduleMode,
  }) async {
    if (!_useFakePluginForTesting) {
      try {
        await _plugin.zonedSchedule(
          id,
          title,
          body,
          scheduledAt,
          const NotificationDetails(
            android: AndroidNotificationDetails(
              _Channel.roasts,
              'AI Roast & Motivation',
              channelDescription: 'Daily AI roast notification',
              importance: Importance.defaultImportance,
              priority: Priority.defaultPriority,
              icon: '@mipmap/ic_launcher',
            ),
          ),
          androidScheduleMode: scheduleMode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      } catch (e) {
        debugPrint('NotificationService: fallback inexact single roast ($id): $e');
        await _plugin.zonedSchedule(
          id,
          title,
          body,
          scheduledAt,
          const NotificationDetails(
            android: AndroidNotificationDetails(
              _Channel.roasts,
              'AI Roast & Motivation',
              channelDescription: 'Daily AI roast notification',
              importance: Importance.defaultImportance,
              priority: Priority.defaultPriority,
              icon: '@mipmap/ic_launcher',
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      }
    }

    _trackedScheduled[id] = ScheduledNotificationEntry(
      id: id,
      channelId: _Channel.roasts,
      title: title,
      body: body,
      scheduledAt: scheduledAt,
      accountUid: accountUid,
      kind: 'roast',
      repeating: false,
      situation: situation,
    );
  }

  /// Fire an immediate budget threshold alert (not repeating).
  Future<void> showBudgetAlert({
    required String categoryName,
    required int percent,
  }) async {
    onBudgetAlertForTesting?.call(categoryName, percent);
    final ready = await _ensureInitialised();
    if (!ready) {
      debugPrint('NotificationService: Cannot show budget alert - initialization incomplete');
      return;
    }
    final id = NotifId.budgetBase + categoryName.hashCode.abs() % 100;
    final isSensitive =
        SensitiveSpendingClassifier.isSensitiveCategory(categoryName);
    final alertTitle = isSensitive
        ? (percent >= 100
            ? '📌 Essential Budget Reached: $categoryName'
            : '📌 Budget Update: $categoryName')
        : (percent >= 100
            ? '🚨 Budget Exceeded: $categoryName'
            : '⚠️ Budget Warning: $categoryName');
    final alertBody = isSensitive
        ? (percent >= 100
            ? '$categoryName reached $percent% of your planned limit.'
            : 'You have used $percent% of your planned $categoryName budget.')
        : (percent >= 100
            ? 'You have exceeded your $categoryName budget!'
            : 'You have used $percent% of your $categoryName budget.');
    await _plugin.show(
      id,
      alertTitle,
      alertBody,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _Channel.budget,
          'Budget Alerts',
          channelDescription: 'Budget threshold alert',
          importance: Importance.max,
          priority: Priority.max,
          playSound: true,
          enableVibration: true,
          channelShowBadge: true,
          visibility: NotificationVisibility.public,
          category: AndroidNotificationCategory.alarm,
          icon: '@mipmap/ic_launcher',
        ),
      ),
    );
    debugPrint('NotificationService: budget alert for $categoryName at $percent%');
  }

  /// Cancel a single notification by ID.
  Future<void> cancel(int id) {
    return _enqueue(() async {
      final ready = await _ensureInitialised();
      if (!ready) return;
      await _platformCancel(id);
    });
  }

  /// Cancel all Spentee notifications.
  Future<void> cancelAll() {
    return _enqueue(() => _cancelAllInternal());
  }

  Future<void> _cancelAllInternal() async {
    final ready = await _ensureInitialised();
    if (!ready) return;
    await _platformCancelAll();
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Reschedule from saved preferences (called at boot / app start)
  // ──────────────────────────────────────────────────────────────────────────

  /// Re-applies notification schedule from persisted preferences.
  /// Pass the [notifications] map and [notificationTime] from AppState,
  /// along with optional user financial context to personalize roasts.
  Future<void> rescheduleAll({
    required Map<String, bool> notifications,
    required String notificationTime,
    List<Transaction> transactions = const [],
    List<Budget> budgets = const [],
    List<SavingsGoal> savingsGoals = const [],
    String language = 'English',
    RoastIntensity intensity = RoastIntensity.savage,
    List<String> recentRoastIds = const [],
    bool isAuthenticated = true,
    String accountUid = '',
    String? roastTime,
    DateTime? nowOverride,
  }) {
    onRescheduleForTesting?.call();
    return _enqueue(() => _rescheduleAllInternal(
          notifications: notifications,
          notificationTime: notificationTime,
          transactions: transactions,
          budgets: budgets,
          savingsGoals: savingsGoals,
          language: language,
          intensity: intensity,
          recentRoastIds: recentRoastIds,
          isAuthenticated: isAuthenticated,
          accountUid: accountUid,
          roastTime: roastTime,
          nowOverride: nowOverride,
        ));
  }

  Future<void> _rescheduleAllInternal({
    required Map<String, bool> notifications,
    required String notificationTime,
    required List<Transaction> transactions,
    required List<Budget> budgets,
    required List<SavingsGoal> savingsGoals,
    required String language,
    required RoastIntensity intensity,
    required List<String> recentRoastIds,
    required bool isAuthenticated,
    required String accountUid,
    String? roastTime,
    DateTime? nowOverride,
  }) async {
    final ready = await _ensureInitialised();
    if (!ready) {
      debugPrint('NotificationService: Cannot rescheduleAll - initialization incomplete');
      return;
    }

    if (!isAuthenticated) {
      await _cancelAllInternal();
      return;
    }

    final daily = notifications['daily'] ?? false;
    final weekly = notifications['weekly'] ?? false;
    final roasts = notifications['roasts'] ?? false;

    // Explicitly clean up legacy schedules (2:00 PM and 9:00 PM)
    await _platformCancel(NotifId.legacyRoast2PM);
    await _platformCancel(NotifId.legacyRoast9PM);

    if (daily) {
      await _scheduleDailyReminderInternal(
        timeStr: notificationTime,
        nowOverride: nowOverride,
        accountUid: accountUid,
      );
    } else {
      await _platformCancel(NotifId.daily);
    }

    if (weekly) {
      await _scheduleWeeklyReminderInternal(
        nowOverride: nowOverride,
        accountUid: accountUid,
      );
    } else {
      await _platformCancel(NotifId.weekly);
    }

    if (roasts) {
      await _scheduleRoastRemindersInternal(
        transactions: transactions,
        budgets: budgets,
        savingsGoals: savingsGoals,
        language: language,
        intensity: intensity,
        recentRoastIds: recentRoastIds,
        enabled: true,
        isAuthenticated: true,
        accountUid: accountUid,
        preferredTime: roastTime,
        dailyEnabled: daily,
        dailyTime: notificationTime,
        nowOverride: nowOverride,
      );
    } else {
      await _cancelRoastRemindersInternal();
    }

    // Budget alerts are fired imperatively when budgets are checked; no
    // persistent scheduling required here.
    debugPrint('NotificationService: rescheduleAll complete');
  }
}

