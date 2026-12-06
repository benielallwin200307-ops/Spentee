import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../services/notification_service.dart';

/// Screen for managing notifications, daily spending reminders, weekly summaries,
/// budget alerts, and alternating AI Roasts & Spending Motivation.
class RemindersScreen extends StatefulWidget {
  final Future<bool> Function()? checkNotificationsEnabledOverride;
  final Future<bool> Function()? checkExactAlarmsOverride;

  const RemindersScreen({
    super.key,
    this.checkNotificationsEnabledOverride,
    this.checkExactAlarmsOverride,
  });

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen>
    with WidgetsBindingObserver {
  bool _osNotificationsEnabled = true;
  bool _canExactAlarms = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshPermissionStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPermissionStatus();
    }
  }

  Future<void> _refreshPermissionStatus() async {
    final notifsEnabled = await (widget.checkNotificationsEnabledOverride?.call() ??
        NotificationService.instance.areNotificationsEnabled());
    final canExact = await (widget.checkExactAlarmsOverride?.call() ??
        NotificationService.instance.canScheduleExactAlarms());
    if (!mounted) return;
    setState(() {
      _osNotificationsEnabled = notifsEnabled;
      _canExactAlarms = canExact;
    });
  }

  String _formatTime(String timeStr) {
    try {
      final parts = timeStr.split(':');
      if (parts.length >= 2) {
        final hour = int.parse(parts[0]);
        final minute = int.parse(parts[1]);
        final period = hour >= 12 ? 'PM' : 'AM';
        final displayHour = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
        return '$displayHour:${minute.toString().padLeft(2, '0')} $period';
      }
    } catch (_) {}
    return timeStr;
  }

  Future<void> _checkAndPromptPermissions(BuildContext context) async {
    final notifsEnabled = await (widget.checkNotificationsEnabledOverride?.call() ??
        NotificationService.instance.areNotificationsEnabled());
    if (!notifsEnabled) {
      await NotificationService.instance.requestPermission();
    }

    final stillNotifs = await (widget.checkNotificationsEnabledOverride?.call() ??
        NotificationService.instance.areNotificationsEnabled());
    final canExact = await (widget.checkExactAlarmsOverride?.call() ??
        NotificationService.instance.canScheduleExactAlarms());

    if (mounted) {
      setState(() {
        _osNotificationsEnabled = stillNotifs;
        _canExactAlarms = canExact;
      });
    }

    if (!stillNotifs || !canExact) {
      if (context.mounted) {
        _showPermissionGuideDialog(
          context,
          notificationsDenied: !stillNotifs,
          alarmsDenied: !canExact,
        );
      }
    }
  }

  void _showPermissionGuideDialog(
    BuildContext context, {
    required bool notificationsDenied,
    required bool alarmsDenied,
  }) {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF0B1F27),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFF133C47)),
          ),
          title: const Row(
            children: [
              Icon(
                Icons.alarm_on_rounded,
                color: AppTheme.primaryMint,
                size: 24,
              ),
              SizedBox(width: 10),
              Text(
                'Enable Reminders',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'To deliver Spentee reminders reliably, please check these device permissions:',
                style: TextStyle(
                  color: Color(0xFF88A8B4),
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              if (notificationsDenied) ...[
                _buildStepRow(
                  '1',
                  'Allow Notifications',
                  'Tap "Notifications" and switch "Allow notifications" ON.',
                ),
                const SizedBox(height: 12),
              ],
              if (alarmsDenied) ...[
                _buildStepRow(
                  notificationsDenied ? '2' : '1',
                  'Alarms & Reminders',
                  'Tap "Alarms & reminders" and switch "Allow setting alarms" ON for closer timing.',
                ),
                const SizedBox(height: 12),
              ],
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF071922),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF103340)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, size: 16, color: AppTheme.primaryMint),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'If exact alarms or battery optimization remain restricted, Android may deliver scheduled reminders slightly later than the exact minute.',
                        style: TextStyle(
                          color: Color(0xFF6C8C96),
                          fontSize: 11,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Not Now', style: TextStyle(color: AppTheme.textGrey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryMint,
                foregroundColor: const Color(0xFF03161C),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                if (notificationsDenied) {
                  NotificationService.instance.openDeviceAppSettings();
                } else if (alarmsDenied) {
                  NotificationService.instance.openAlarmSettings();
                } else {
                  NotificationService.instance.openDeviceAppSettings();
                }
              },
              child: const Text(
                'Open Settings',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildStepRow(String stepNumber, String title, String description) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppTheme.primaryMint.withValues(alpha: 0.15),
            shape: BoxShape.circle,
            border: Border.all(color: AppTheme.primaryMint, width: 1.5),
          ),
          child: Text(
            stepNumber,
            style: const TextStyle(
              color: AppTheme.primaryMint,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: const TextStyle(
                  color: Color(0xFF6C8C96),
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _pickTime(BuildContext context, AppState appState) async {
    int initialHour = 22;
    int initialMinute = 0;
    try {
      final parts = appState.notificationTime.split(':');
      if (parts.length >= 2) {
        initialHour = int.parse(parts[0]);
        initialMinute = int.parse(parts[1]);
      }
    } catch (_) {}

    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initialHour, minute: initialMinute),
      builder: (context, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppTheme.primaryMint,
              onPrimary: Color(0xFF03161C),
              surface: Color(0xFF0B1F27),
              onSurface: Colors.white,
            ),
            dialogTheme: const DialogThemeData(
              backgroundColor: Color(0xFF0B1F27),
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );

    if (picked != null) {
      final timeStr =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      appState.setNotificationTime(timeStr);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Daily reminder set to ${_formatTime(timeStr)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            backgroundColor: const Color(0xFF0C2A34),
            behavior: SnackBarBehavior.floating,
          ),
        );
        _checkAndPromptPermissions(context);
      }
    }
  }

  Future<void> _onToggleNotification(
    BuildContext context,
    AppState appState,
    String key,
    bool nextValue,
  ) async {
    if (!_osNotificationsEnabled) {
      // Preserve saved ON preference if user wants delivery, and guide them to OS permission.
      if (!nextValue && (appState.notifications[key] ?? true)) {
        appState.setNotification(key, false);
        return;
      }
      appState.setNotification(key, true);
      await _checkAndPromptPermissions(context);
      return;
    }

    appState.setNotification(key, nextValue);
    if (nextValue && context.mounted) {
      await _checkAndPromptPermissions(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final notifs = appState.notifications;

    final savedDaily = notifs['daily'] ?? true;
    final savedWeekly = notifs['weekly'] ?? true;
    final savedBudget = notifs['budget'] ?? true;
    final savedRoasts = notifs['roasts'] ?? true;

    // Never display a misleading ON switch when OS permission blocks delivery.
    final isDailyEffective = _osNotificationsEnabled && savedDaily;
    final isWeeklyEffective = _osNotificationsEnabled && savedWeekly;
    final isBudgetEffective = _osNotificationsEnabled && savedBudget;
    final isRoastsEffective = _osNotificationsEnabled && savedRoasts;

    return Scaffold(
      backgroundColor: const Color(0xFF030D11),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF092027),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF133C47)),
            ),
            child: const Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 16,
              color: Colors.white,
            ),
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Reminders',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Stay on Track',
                style: TextStyle(
                  color: AppTheme.textGrey,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Configure notifications to build healthy spending habits effortlessly.',
                style: TextStyle(
                  color: Color(0xFF6C8C96),
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),

              if (!_osNotificationsEnabled) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2C1418),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFFF5252).withValues(alpha: 0.45)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.notifications_off_rounded,
                            color: Color(0xFFFF6B6B),
                            size: 20,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Notifications Disabled in Device Settings',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Android notification permission is currently off, so no reminders or alerts can be delivered. Switches are paused until permission is enabled.',
                        style: TextStyle(
                          color: Color(0xFFD6B4B8),
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => _checkAndPromptPermissions(context),
                          icon: const Icon(Icons.settings_rounded, size: 16, color: AppTheme.primaryMint),
                          label: const Text(
                            'Enable Notifications',
                            style: TextStyle(
                              color: AppTheme.primaryMint,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ] else if (!_canExactAlarms) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A2210),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFFB300).withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.schedule_rounded, size: 18, color: Color(0xFFFFB300)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Battery / exact alarm limits active',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Scheduled reminders (such as 11:00 AM or your daily time) still deliver via Android inexact alarms, though timing may vary slightly.',
                              style: TextStyle(
                                color: Color(0xFFB5C39E),
                                fontSize: 11.5,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 4),
                            GestureDetector(
                              onTap: () => NotificationService.instance.openAlarmSettings(),
                              child: const Text(
                                'Allow exact alarms →',
                                style: TextStyle(
                                  color: AppTheme.primaryMint,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Section 1: Daily Reminder Card
              _ReminderCard(
                icon: Icons.notifications_active_rounded,
                iconColor: const Color(0xFFFFB300),
                iconBg: const Color(0xFF2C220E),
                title: 'Daily Spending Log',
                subtitle: !_osNotificationsEnabled && savedDaily
                    ? 'Paused — enable device notifications to deliver at ${_formatTime(appState.notificationTime)}.'
                    : 'Every day at your chosen time (default 10:00 PM) to log today\'s expenses.',
                value: isDailyEffective,
                onChanged: (val) =>
                    _onToggleNotification(context, appState, 'daily', val),
                child: savedDaily
                    ? Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: InkWell(
                          onTap: () => _pickTime(context, appState),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF061B22),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppTheme.primaryMint.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Row(
                                  children: [
                                    Icon(
                                      Icons.access_time_filled_rounded,
                                      size: 18,
                                      color: AppTheme.primaryMint,
                                    ),
                                    SizedBox(width: 10),
                                    Text(
                                      'Reminder Time',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    Text(
                                      _formatTime(appState.notificationTime),
                                      style: const TextStyle(
                                        color: AppTheme.primaryMint,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    const Icon(
                                      Icons.edit_rounded,
                                      size: 16,
                                      color: AppTheme.textGrey,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    : null,
              ),

              const SizedBox(height: 16),

              // Section 2: Weekly Summary
              _ReminderCard(
                icon: Icons.calendar_view_week_rounded,
                iconColor: const Color(0xFF00E5FF),
                iconBg: const Color(0xFF082C38),
                title: 'Weekly Spending Summary',
                subtitle: !_osNotificationsEnabled && savedWeekly
                    ? 'Paused — enable device notifications for your Sunday 11:00 AM summary.'
                    : 'Every Sunday at 11:00 AM with your Mon–Sun spending total and top categories.',
                value: isWeeklyEffective,
                onChanged: (val) =>
                    _onToggleNotification(context, appState, 'weekly', val),
              ),

              const SizedBox(height: 16),

              // Section 3: Budget Alert
              _ReminderCard(
                icon: Icons.warning_amber_rounded,
                iconColor: const Color(0xFFFF5252),
                iconBg: const Color(0xFF331418),
                title: 'Budget Threshold Warnings',
                subtitle: !_osNotificationsEnabled && savedBudget
                    ? 'Paused — enable device notifications for instant 80% & 100% budget alerts.'
                    : 'Instant alert when any category reaches 80% or 100% of its budget limit.',
                value: isBudgetEffective,
                onChanged: (val) =>
                    _onToggleNotification(context, appState, 'budget', val),
              ),

              const SizedBox(height: 16),

              // Section 4: Alternating AI Roast & Spending Motivation
              _ReminderCard(
                icon: Icons.auto_awesome_rounded,
                iconColor: AppTheme.primaryMint,
                iconBg: const Color(0xFF0B2E28),
                title: 'AI Roast & Spending Motivation',
                subtitle: !_osNotificationsEnabled && savedRoasts
                    ? 'Paused — enable device notifications for Mon–Sat 11:00 AM roasts & motivation.'
                    : '11:00 AM alternating: AI Roasts (Mon/Wed/Fri) & Spending Motivation (Tue/Thu/Sat). Pauses Sunday.',
                value: isRoastsEffective,
                onChanged: (val) =>
                    _onToggleNotification(context, appState, 'roasts', val),
              ),

              const SizedBox(height: 28),

              // Info Note
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF071922),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFF133642)),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      size: 20,
                      color: AppTheme.primaryMint,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Your notification preferences and history are securely saved per account on your device and respect Android system Do Not Disturb settings.',
                        style: TextStyle(
                          color: Color(0xFF88A8B4),
                          fontSize: 12,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReminderCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Widget? child;

  const _ReminderCard({
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF081820),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: value
              ? AppTheme.primaryMint.withValues(alpha: 0.25)
              : const Color(0xFF122C38),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: iconColor, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Color(0xFF7C9BA6),
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                value: value,
                activeThumbColor: AppTheme.primaryMint,
                activeTrackColor: AppTheme.primaryMint.withValues(alpha: 0.35),
                inactiveThumbColor: const Color(0xFF6A8691),
                inactiveTrackColor: const Color(0xFF0E232B),
                onChanged: onChanged,
              ),
            ],
          ),
          ?child,
        ],
      ),
    );
  }
}
