/// Minimal, privacy-safe notification delivery/scheduling metadata.
/// Stores only IDs, theme keys, observation keys, and timestamps—never
/// raw transaction descriptions, credentials, or sensitive balances.
class NotificationHistoryEntry {
  final String messageId;
  final String kind; // 'roast' | 'motivation' | 'weekly'
  final String theme;
  final String observation;
  final String dateKey; // 'YYYY-MM-DD' in local timezone
  final DateTime scheduledFor;

  const NotificationHistoryEntry({
    required this.messageId,
    required this.kind,
    required this.theme,
    required this.observation,
    required this.dateKey,
    required this.scheduledFor,
  });

  Map<String, dynamic> toJson() => {
        'messageId': messageId,
        'kind': kind,
        'theme': theme,
        'observation': observation,
        'dateKey': dateKey,
        'scheduledFor': scheduledFor.toIso8601String(),
      };

  factory NotificationHistoryEntry.fromJson(Map<String, dynamic> json) {
    final parsedDate =
        DateTime.tryParse(json['scheduledFor']?.toString() ?? '') ??
            DateTime.now();
    return NotificationHistoryEntry(
      messageId: json['messageId']?.toString() ?? '',
      kind: json['kind']?.toString() ?? '',
      theme: json['theme']?.toString() ?? '',
      observation: json['observation']?.toString() ?? '',
      dateKey: json['dateKey']?.toString() ?? formatDateKey(parsedDate),
      scheduledFor: parsedDate,
    );
  }

  static String formatDateKey(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';
}

/// Configurable cooldown policy controlling notification diversity and
/// preventing consecutive or overly frequent repeats.
class NotificationRepetitionPolicy {
  final Duration messageCooldown;
  final Duration themeCooldown;
  final Duration observationCooldown;
  final int maxStoredEntries;

  const NotificationRepetitionPolicy({
    this.messageCooldown = const Duration(days: 14),
    this.themeCooldown = const Duration(days: 4),
    this.observationCooldown = const Duration(days: 5),
    this.maxStoredEntries = 80,
  });

  static const NotificationRepetitionPolicy standard =
      NotificationRepetitionPolicy();
}

/// Helper for scoring, filtering, and recording notification history safely
/// per user account.
class NotificationHistoryStore {
  NotificationHistoryStore._();

  /// Selects the best candidate matching diversity and cooldown constraints:
  /// 1. Never repeats the immediately preceding message ID when alternatives exist.
  /// 2. Respects message cooldown, then theme cooldown, then observation cooldown.
  /// 3. Falls back cleanly to least-recently-used candidate when pools are small.
  static T selectWithCooldown<T>({
    required List<T> candidates,
    required String kind,
    required List<NotificationHistoryEntry> history,
    required DateTime referenceDate,
    required String Function(T) idOf,
    required String Function(T) themeOf,
    required String Function(T) observationOf,
    NotificationRepetitionPolicy policy = NotificationRepetitionPolicy.standard,
  }) {
    if (candidates.length == 1) return candidates.first;

    // Exclude any pre-existing entry for the exact same slot date when comparing
    // previous deliveries so idempotent rescheduling stays deterministic.
    final targetDateKey = NotificationHistoryEntry.formatDateKey(referenceDate);
    final relevant = history
        .where((e) =>
            e.kind == kind &&
            e.dateKey != targetDateKey &&
            !e.scheduledFor.isAfter(referenceDate))
        .toList()
      ..sort((a, b) => b.scheduledFor.compareTo(a.scheduledFor));

    final lastEntry = relevant.isNotEmpty ? relevant.first : null;

    DateTime? lastUsedForMessage(String id) {
      for (final e in relevant) {
        if (e.messageId == id) return e.scheduledFor;
      }
      return null;
    }

    DateTime? lastUsedForTheme(String theme) {
      for (final e in relevant) {
        if (e.theme == theme) return e.scheduledFor;
      }
      return null;
    }

    DateTime? lastUsedForObservation(String obs) {
      if (obs.isEmpty) return null;
      for (final e in relevant) {
        if (e.observation == obs) return e.scheduledFor;
      }
      return null;
    }

    bool within(DateTime? usedAt, Duration cooldown) {
      if (usedAt == null) return false;
      return referenceDate.difference(usedAt).abs() < cooldown;
    }

    // Filter out consecutive identical message ID first.
    final nonConsecutiveMsg = lastEntry == null
        ? candidates
        : candidates.where((c) => idOf(c) != lastEntry.messageId).toList();
    final msgSafePool =
        nonConsecutiveMsg.isNotEmpty ? nonConsecutiveMsg : candidates;

    // Tier 1: Outside message, theme, and observation cooldowns + non-consecutive theme.
    final tier1 = msgSafePool.where((c) {
      final msgCooling = within(lastUsedForMessage(idOf(c)), policy.messageCooldown);
      final themeCooling = within(lastUsedForTheme(themeOf(c)), policy.themeCooldown);
      final obsCooling =
          within(lastUsedForObservation(observationOf(c)), policy.observationCooldown);
      final consecutiveTheme = lastEntry != null && themeOf(c) == lastEntry.theme;
      return !msgCooling && !themeCooling && !obsCooling && !consecutiveTheme;
    }).toList();
    if (tier1.isNotEmpty) return tier1.first;

    // Tier 2: Outside message cooldown and non-consecutive theme.
    final tier2 = msgSafePool.where((c) {
      final msgCooling = within(lastUsedForMessage(idOf(c)), policy.messageCooldown);
      final consecutiveTheme = lastEntry != null && themeOf(c) == lastEntry.theme;
      return !msgCooling && !consecutiveTheme;
    }).toList();
    if (tier2.isNotEmpty) return tier2.first;

    // Tier 3: Outside message cooldown only.
    final tier3 = msgSafePool
        .where((c) => !within(lastUsedForMessage(idOf(c)), policy.messageCooldown))
        .toList();
    if (tier3.isNotEmpty) return tier3.first;

    // Tier 4: Least-recently-used message ID across remaining candidates.
    final sorted = List<T>.from(msgSafePool);
    sorted.sort((a, b) {
      final aUsed = lastUsedForMessage(idOf(a));
      final bUsed = lastUsedForMessage(idOf(b));
      if (aUsed == null && bUsed == null) return 0;
      if (aUsed == null) return -1;
      if (bUsed == null) return 1;
      return aUsed.compareTo(bUsed);
    });
    return sorted.first;
  }

  /// Inserts or replaces the history record for `(kind, dateKey)` while
  /// enforcing [policy.maxStoredEntries].
  static List<NotificationHistoryEntry> upsertEntry(
    List<NotificationHistoryEntry> existing,
    NotificationHistoryEntry entry, {
    NotificationRepetitionPolicy policy = NotificationRepetitionPolicy.standard,
  }) {
    final updated = existing
        .where((e) => !(e.kind == entry.kind && e.dateKey == entry.dateKey))
        .toList()
      ..add(entry);
    updated.sort((a, b) => a.scheduledFor.compareTo(b.scheduledFor));
    if (updated.length > policy.maxStoredEntries) {
      return updated.sublist(updated.length - policy.maxStoredEntries);
    }
    return updated;
  }

  /// Removes planned future entries for `(kind, dateKey)` when a slot is
  /// cancelled or skipped before firing.
  static List<NotificationHistoryEntry> removeSlotEntry(
    List<NotificationHistoryEntry> existing, {
    required String kind,
    required String dateKey,
  }) {
    return existing
        .where((e) => !(e.kind == kind && e.dateKey == dateKey))
        .toList();
  }
}
