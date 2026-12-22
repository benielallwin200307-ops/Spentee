import 'dart:convert';
import 'dart:math' as math;

/// Difficulty levels for Spentee Connect matching the weekly IST schedule.
enum ConnectDifficulty {
  easy,
  medium,
  hard,
  expert;

  String get label {
    switch (this) {
      case ConnectDifficulty.easy:
        return 'Easy';
      case ConnectDifficulty.medium:
        return 'Medium';
      case ConnectDifficulty.hard:
        return 'Hard';
      case ConnectDifficulty.expert:
        return 'Expert';
    }
  }

  int get gridSize {
    switch (this) {
      case ConnectDifficulty.easy:
        return 4;
      case ConnectDifficulty.medium:
        return 5;
      case ConnectDifficulty.hard:
        return 6;
      case ConnectDifficulty.expert:
        return 7;
    }
  }

  int get minObstacles {
    switch (this) {
      case ConnectDifficulty.easy:
        return 0;
      case ConnectDifficulty.medium:
        return 1;
      case ConnectDifficulty.hard:
        return 2;
      case ConnectDifficulty.expert:
        return 4;
    }
  }

  int get maxObstacles {
    switch (this) {
      case ConnectDifficulty.easy:
        return 1;
      case ConnectDifficulty.medium:
        return 2;
      case ConnectDifficulty.hard:
        return 4;
      case ConnectDifficulty.expert:
        return 6;
    }
  }

  int get minPairs {
    switch (this) {
      case ConnectDifficulty.easy:
        return 3;
      case ConnectDifficulty.medium:
        return 4;
      case ConnectDifficulty.hard:
        return 5;
      case ConnectDifficulty.expert:
        return 6;
    }
  }

  int get maxPairs {
    switch (this) {
      case ConnectDifficulty.easy:
        return 4;
      case ConnectDifficulty.medium:
        return 5;
      case ConnectDifficulty.hard:
        return 6;
      case ConnectDifficulty.expert:
        return 8;
    }
  }

  /// Minimum total orthogonal bends expected across solution paths for complexity calibration.
  int get minTotalBends {
    switch (this) {
      case ConnectDifficulty.easy:
        return 3;
      case ConnectDifficulty.medium:
        return 6;
      case ConnectDifficulty.hard:
        return 10;
      case ConnectDifficulty.expert:
        return 14;
    }
  }

  static ConnectDifficulty fromString(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'easy':
        return ConnectDifficulty.easy;
      case 'hard':
        return ConnectDifficulty.hard;
      case 'expert':
        return ConnectDifficulty.expert;
      case 'medium':
      default:
        return ConnectDifficulty.medium;
    }
  }
}

/// Schedule specification and Asia/Kolkata (IST) clock helpers.
class ConnectSchedule {
  ConnectSchedule._();

  static const Duration istOffset = Duration(hours: 5, minutes: 30);

  /// Weekly schedule:
  /// Mon: Easy 4x4 | Tue: Medium 5x5 | Wed: Hard 6x6 | Thu: Expert 7x7
  /// Fri: Easy 4x4 | Sat: Hard 6x6   | Sun: Medium 5x5
  static ConnectDifficulty difficultyForWeekday(int weekday) {
    switch (weekday) {
      case DateTime.monday:
        return ConnectDifficulty.easy;
      case DateTime.tuesday:
        return ConnectDifficulty.medium;
      case DateTime.wednesday:
        return ConnectDifficulty.hard;
      case DateTime.thursday:
        return ConnectDifficulty.expert;
      case DateTime.friday:
        return ConnectDifficulty.easy;
      case DateTime.saturday:
        return ConnectDifficulty.hard;
      case DateTime.sunday:
      default:
        return ConnectDifficulty.medium;
    }
  }

  static ConnectDifficulty difficultyForDateKey(String dateKey) {
    final parsed = parseDateKey(dateKey);
    if (parsed == null) return ConnectDifficulty.medium;
    return difficultyForWeekday(parsed.weekday);
  }

  /// Converts a UTC timestamp to IST wall-clock components stored in a DateTime.
  static DateTime toIstWallClock(DateTime dateTime) {
    final utc = dateTime.toUtc();
    return utc.add(istOffset);
  }

  static String formatDateKeyFromIst(DateTime istWallClock) {
    final y = istWallClock.year.toString().padLeft(4, '0');
    final m = istWallClock.month.toString().padLeft(2, '0');
    final d = istWallClock.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime? parseDateKey(String dateKey) {
    final parts = dateKey.trim().split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime.utc(y, m, d);
  }

  /// Returns the currently active official daily puzzle dateKey (published at 12:00 PM IST).
  /// Before 12:00 PM IST, yesterday's 12:00 PM puzzle remains active for its 24h window.
  static String activeDateKeyAt(DateTime now) {
    final ist = toIstWallClock(now);
    final effectiveIstDate = ist.hour < 12
        ? DateTime.utc(ist.year, ist.month, ist.day).subtract(const Duration(days: 1))
        : DateTime.utc(ist.year, ist.month, ist.day);
    return formatDateKeyFromIst(effectiveIstDate);
  }

  /// Next 12:00 PM IST publish boundary strictly after [now].
  static DateTime nextPublishUtc(DateTime now) {
    final utc = now.toUtc();
    final ist = utc.add(istOffset);
    DateTime nextNoonIst = DateTime.utc(ist.year, ist.month, ist.day, 12, 0, 0);
    if (!ist.isBefore(nextNoonIst)) {
      nextNoonIst = nextNoonIst.add(const Duration(days: 1));
    }
    return nextNoonIst.subtract(istOffset);
  }

  static String formatShortDateLabel(String dateKey) {
    final parsed = parseDateKey(dateKey);
    if (parsed == null) return dateKey;
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${months[parsed.month - 1]} ${parsed.day}';
  }

  static String formatDurationClock(int totalMs) {
    final safeSeconds = math.max(0, (totalMs / 1000).floor());
    final hours = safeSeconds ~/ 3600;
    final mins = (safeSeconds % 3600) ~/ 60;
    final secs = safeSeconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:'
          '${mins.toString().padLeft(2, '0')}:'
          '${secs.toString().padLeft(2, '0')}';
    }
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  static String formatDurationWords(int totalMs) {
    final safeSeconds = math.max(1, (totalMs / 1000).round());
    final mins = safeSeconds ~/ 60;
    final secs = safeSeconds % 60;
    if (mins <= 0) {
      return '$secs sec';
    }
    if (secs == 0) {
      return '$mins min';
    }
    return '$mins min $secs sec';
  }

  static String formatCountdown(Duration remaining) {
    final safe = remaining.isNegative ? Duration.zero : remaining;
    final hours = safe.inHours.toString().padLeft(2, '0');
    final mins = (safe.inMinutes % 60).toString().padLeft(2, '0');
    final secs = (safe.inSeconds % 60).toString().padLeft(2, '0');
    return '$hours:$mins:$secs';
  }
}

/// Coordinates on the Connect puzzle grid.
class GridPoint {
  final int row;
  final int col;

  const GridPoint(this.row, this.col);

  bool isAdjacentTo(GridPoint other) {
    final dr = (row - other.row).abs();
    final dc = (col - other.col).abs();
    return dr + dc == 1;
  }

  Map<String, dynamic> toJson() => {'r': row, 'c': col};

  factory GridPoint.fromJson(Map<String, dynamic> json) {
    return GridPoint(
      (json['r'] as num?)?.toInt() ?? (json['row'] as num).toInt(),
      (json['c'] as num?)?.toInt() ?? (json['col'] as num).toInt(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GridPoint && other.row == row && other.col == col;

  @override
  int get hashCode => Object.hash(row, col);

  @override
  String toString() => '($row,$col)';
}

/// Pair of matching number endpoints (e.g., 1 <-> 1).
class NumberPairEndpoint {
  final int number;
  final GridPoint start;
  final GridPoint end;

  const NumberPairEndpoint({
    required this.number,
    required this.start,
    required this.end,
  });

  bool containsEndpoint(GridPoint point) => point == start || point == end;

  GridPoint otherEndpoint(GridPoint point) => point == start ? end : start;

  Map<String, dynamic> toJson() => {
        'number': number,
        'start': start.toJson(),
        'end': end.toJson(),
      };

  factory NumberPairEndpoint.fromJson(Map<String, dynamic> json) {
    return NumberPairEndpoint(
      number: (json['number'] as num).toInt(),
      start: GridPoint.fromJson(Map<String, dynamic>.from(json['start'] as Map)),
      end: GridPoint.fromJson(Map<String, dynamic>.from(json['end'] as Map)),
    );
  }
}

/// Public daily Connect puzzle definition (never exposes solution paths).
class ConnectPuzzle {
  final String dateKey;
  final int size;
  final ConnectDifficulty difficulty;
  final List<GridPoint> obstacles;
  final List<NumberPairEndpoint> pairs;
  final String signatureHash;
  final int opensAtMs;
  final int closesAtMs;

  late final Set<GridPoint> _obstacleSet = obstacles.toSet();
  late final Map<GridPoint, int> _endpointMap = {
    for (final p in pairs) ...{
      p.start: p.number,
      p.end: p.number,
    },
  };
  late final Map<int, NumberPairEndpoint> _pairByNumber = {
    for (final p in pairs) p.number: p,
  };

  ConnectPuzzle({
    required this.dateKey,
    required this.size,
    required this.difficulty,
    required List<GridPoint> obstacles,
    required List<NumberPairEndpoint> pairs,
    this.signatureHash = '',
    this.opensAtMs = 0,
    this.closesAtMs = 0,
  })  : obstacles = List.unmodifiable(obstacles),
        pairs = List.unmodifiable(
          [...pairs]..sort((a, b) => a.number.compareTo(b.number)),
        );

  int get totalCells => size * size;
  int get playableCellCount => totalCells - _obstacleSet.length;

  bool isInBounds(GridPoint point) =>
      point.row >= 0 && point.row < size && point.col >= 0 && point.col < size;

  bool isObstacle(GridPoint point) => _obstacleSet.contains(point);

  int? endpointNumberAt(GridPoint point) => _endpointMap[point];

  NumberPairEndpoint? pairForNumber(int number) => _pairByNumber[number];

  Map<String, dynamic> toJson() => {
        'dateKey': dateKey,
        'size': size,
        'difficulty': difficulty.name,
        'obstacles': obstacles.map((o) => o.toJson()).toList(),
        'pairs': pairs.map((p) => p.toJson()).toList(),
        'signatureHash': signatureHash,
        'opensAtMs': opensAtMs,
        'closesAtMs': closesAtMs,
      };

  factory ConnectPuzzle.fromJson(Map<String, dynamic> json) {
    final size = (json['size'] as num).toInt();
    final obstaclesRaw = (json['obstacles'] as List?) ?? const [];
    final pairsRaw = (json['pairs'] as List?) ?? const [];
    return ConnectPuzzle(
      dateKey: (json['dateKey'] ?? '').toString(),
      size: size,
      difficulty: ConnectDifficulty.fromString(json['difficulty']?.toString()),
      obstacles: obstaclesRaw
          .map((e) => GridPoint.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      pairs: pairsRaw
          .map(
            (e) => NumberPairEndpoint.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(),
      signatureHash: (json['signatureHash'] ?? '').toString(),
      opensAtMs: (json['opensAtMs'] as num?)?.toInt() ?? 0,
      closesAtMs: (json['closesAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Validation result for current Connect board paths.
class ConnectValidationResult {
  final bool isComplete;
  final int connectedPairsCount;
  final int totalPairsCount;
  final int filledPlayableCells;
  final int totalPlayableCells;
  final Set<int> completedNumbers;
  final String? failureReason;

  const ConnectValidationResult({
    required this.isComplete,
    required this.connectedPairsCount,
    required this.totalPairsCount,
    required this.filledPlayableCells,
    required this.totalPlayableCells,
    required this.completedNumbers,
    this.failureReason,
  });

  bool get allPairsConnected => connectedPairsCount == totalPairsCount;
  bool get allPlayableCellsFilled => filledPlayableCells == totalPlayableCells;
}

class ConnectAttemptSnapshot {
  final String dateKey;
  final String status; // 'not_started' | 'in_progress' | 'completed' | 'expired'
  final int startedAtMs;
  final int completionTimeMs;
  final Map<int, List<GridPoint>> draftPaths;

  const ConnectAttemptSnapshot({
    required this.dateKey,
    required this.status,
    this.startedAtMs = 0,
    this.completionTimeMs = 0,
    this.draftPaths = const {},
  });

  bool get isInProgress => status == 'in_progress';
  bool get isCompleted => status == 'completed';

  static Map<int, List<GridPoint>> decodePaths(dynamic raw) {
    if (raw == null) return {};
    Map<String, dynamic> map;
    if (raw is String && raw.trim().isNotEmpty) {
      map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } else if (raw is Map) {
      map = Map<String, dynamic>.from(raw);
    } else {
      return {};
    }
    final out = <int, List<GridPoint>>{};
    for (final entry in map.entries) {
      final numKey = int.tryParse(entry.key.toString());
      if (numKey == null || entry.value is! List) continue;
      final points = (entry.value as List)
          .map((p) => GridPoint.fromJson(Map<String, dynamic>.from(p as Map)))
          .toList();
      if (points.isNotEmpty) {
        out[numKey] = points;
      }
    }
    return out;
  }

  static Map<String, dynamic> encodePaths(Map<int, List<GridPoint>> paths) {
    return {
      for (final entry in paths.entries)
        if (entry.value.isNotEmpty)
          entry.key.toString(): entry.value.map((p) => p.toJson()).toList(),
    };
  }

  factory ConnectAttemptSnapshot.fromJson(Map<String, dynamic> json) {
    return ConnectAttemptSnapshot(
      dateKey: (json['dateKey'] ?? '').toString(),
      status: (json['status'] ?? 'not_started').toString(),
      startedAtMs: (json['startedAtMs'] as num?)?.toInt() ?? 0,
      completionTimeMs: (json['completionTimeMs'] as num?)?.toInt() ?? 0,
      draftPaths: decodePaths(json['draftPaths'] ?? json['draftPathsJson']),
    );
  }
}

class ConnectGameProfile {
  final String uid;
  final String spenteeId;
  final String displayName;
  final String avatarInitial;
  final bool tutorialCompleted;
  final int? bestTimeMs;
  final int completedCount;
  final int currentStreak;
  final int longestStreak;
  final Map<String, bool> weeklyCompleted;

  const ConnectGameProfile({
    required this.uid,
    required this.spenteeId,
    required this.displayName,
    required this.avatarInitial,
    required this.tutorialCompleted,
    this.bestTimeMs,
    this.completedCount = 0,
    this.currentStreak = 0,
    this.longestStreak = 0,
    this.weeklyCompleted = const {},
  });

  factory ConnectGameProfile.fromJson(Map<String, dynamic> json) {
    final rawWeekly = json['weeklyCompleted'];
    final weekly = <String, bool>{};
    if (rawWeekly is Map) {
      for (final entry in rawWeekly.entries) {
        weekly[entry.key.toString()] = entry.value == true;
      }
    }
    final name = (json['displayName'] ?? 'Player').toString().trim();
    final initial = (json['avatarInitial'] ??
            (name.isNotEmpty ? name[0].toUpperCase() : 'S'))
        .toString();
    return ConnectGameProfile(
      uid: (json['uid'] ?? '').toString(),
      spenteeId: (json['spenteeId'] ?? '').toString(),
      displayName: name.isEmpty ? 'Player' : name,
      avatarInitial: initial.isEmpty ? 'S' : initial[0].toUpperCase(),
      tutorialCompleted: json['tutorialCompleted'] == true,
      bestTimeMs: (json['bestTimeMs'] as num?)?.toInt(),
      completedCount: (json['completedCount'] as num?)?.toInt() ?? 0,
      currentStreak: (json['currentStreak'] as num?)?.toInt() ?? 0,
      longestStreak: (json['longestStreak'] as num?)?.toInt() ?? 0,
      weeklyCompleted: weekly,
    );
  }
}

class ConnectResultSummary {
  final String dateKey;
  final ConnectDifficulty difficulty;
  final int gridSize;
  final int completionTimeMs;
  final int? globalRank;
  final int totalPlayers;
  final int? friendsRank;
  final int friendsTotal;
  final int? personalBestMs;
  final bool isLocalPreview;

  const ConnectResultSummary({
    required this.dateKey,
    required this.difficulty,
    required this.gridSize,
    required this.completionTimeMs,
    this.globalRank,
    this.totalPlayers = 0,
    this.friendsRank,
    this.friendsTotal = 0,
    this.personalBestMs,
    this.isLocalPreview = false,
  });

  factory ConnectResultSummary.fromJson(Map<String, dynamic> json) {
    return ConnectResultSummary(
      dateKey: (json['dateKey'] ?? '').toString(),
      difficulty: ConnectDifficulty.fromString(json['difficulty']?.toString()),
      gridSize: (json['gridSize'] as num?)?.toInt() ?? 5,
      completionTimeMs: (json['completionTimeMs'] as num?)?.toInt() ?? 0,
      globalRank: (json['globalRank'] as num?)?.toInt(),
      totalPlayers: (json['totalPlayers'] as num?)?.toInt() ?? 0,
      friendsRank: (json['friendsRank'] as num?)?.toInt(),
      friendsTotal: (json['friendsTotal'] as num?)?.toInt() ?? 0,
      personalBestMs: (json['personalBestMs'] as num?)?.toInt(),
      isLocalPreview: json['isLocalPreview'] == true,
    );
  }
}

class ResultLikeUpdate {
  final String resultId;
  final String targetUid;
  final String dateKey;
  final int likeCount;
  final bool likedByCurrentUser;

  const ResultLikeUpdate({
    required this.resultId,
    required this.targetUid,
    required this.dateKey,
    required this.likeCount,
    required this.likedByCurrentUser,
  });

  factory ResultLikeUpdate.fromJson(Map<String, dynamic> json) {
    return ResultLikeUpdate(
      resultId: (json['resultId'] ?? '').toString(),
      targetUid: (json['targetUid'] ?? '').toString(),
      dateKey: (json['dateKey'] ?? '').toString(),
      likeCount: math.max(0, (json['likeCount'] as num?)?.toInt() ?? 0),
      likedByCurrentUser: json['likedByCurrentUser'] == true,
    );
  }
}

class ConnectLeaderboardEntry {
  final String resultId;
  final String uid;
  final String displayName;
  final String avatarInitial;
  final String spenteeId;
  final int globalRank;
  final int completionTimeMs;
  final int? correctCount;
  final int? totalQuestions;
  final int likeCount;
  final bool likedByCurrentUser;
  final bool isCurrentUser;

  const ConnectLeaderboardEntry({
    this.resultId = '',
    required this.uid,
    required this.displayName,
    required this.avatarInitial,
    required this.spenteeId,
    required this.globalRank,
    required this.completionTimeMs,
    this.correctCount,
    this.totalQuestions,
    this.likeCount = 0,
    this.likedByCurrentUser = false,
    this.isCurrentUser = false,
  });

  ConnectLeaderboardEntry copyWithLikes({
    required int likeCount,
    required bool likedByCurrentUser,
    String? resultId,
  }) {
    return ConnectLeaderboardEntry(
      resultId: resultId ?? this.resultId,
      uid: uid,
      displayName: displayName,
      avatarInitial: avatarInitial,
      spenteeId: spenteeId,
      globalRank: globalRank,
      completionTimeMs: completionTimeMs,
      correctCount: correctCount,
      totalQuestions: totalQuestions,
      likeCount: math.max(0, likeCount),
      likedByCurrentUser: isCurrentUser ? false : likedByCurrentUser,
      isCurrentUser: isCurrentUser,
    );
  }

  factory ConnectLeaderboardEntry.fromJson(
    Map<String, dynamic> json, {
    String? currentUid,
  }) {
    final uid = (json['uid'] ?? '').toString();
    final name = (json['displayName'] ?? 'Player').toString();
    final initial = (json['avatarInitial'] ??
            (name.isNotEmpty ? name[0].toUpperCase() : 'S'))
        .toString();
    final isMe = json['isCurrentUser'] == true ||
        (currentUid != null && currentUid.isNotEmpty && uid == currentUid);
    return ConnectLeaderboardEntry(
      resultId: (json['resultId'] ?? '').toString(),
      uid: uid,
      displayName: name,
      avatarInitial: initial,
      spenteeId: (json['spenteeId'] ?? '').toString(),
      globalRank: (json['globalRank'] as num?)?.toInt() ?? 0,
      completionTimeMs: (json['completionTimeMs'] as num?)?.toInt() ?? 0,
      correctCount: (json['correctCount'] as num?)?.toInt(),
      totalQuestions: (json['totalQuestions'] as num?)?.toInt(),
      likeCount: math.max(0, (json['likeCount'] as num?)?.toInt() ?? 0),
      likedByCurrentUser: !isMe && json['likedByCurrentUser'] == true,
      isCurrentUser: isMe,
    );
  }
}

class ConnectHistoryItem {
  final String dateKey;
  final ConnectDifficulty difficulty;
  final int gridSize;
  final int completionTimeMs;
  final int? correctCount;
  final int? totalQuestions;
  final int? globalRank;
  final int totalPlayers;

  const ConnectHistoryItem({
    required this.dateKey,
    required this.difficulty,
    required this.gridSize,
    required this.completionTimeMs,
    this.correctCount,
    this.totalQuestions,
    this.globalRank,
    this.totalPlayers = 0,
  });

  factory ConnectHistoryItem.fromJson(Map<String, dynamic> json) {
    return ConnectHistoryItem(
      dateKey: (json['dateKey'] ?? '').toString(),
      difficulty: ConnectDifficulty.fromString(json['difficulty']?.toString()),
      gridSize: (json['gridSize'] as num?)?.toInt() ?? 5,
      completionTimeMs: (json['completionTimeMs'] as num?)?.toInt() ?? 0,
      correctCount: (json['correctCount'] as num?)?.toInt(),
      totalQuestions: (json['totalQuestions'] as num?)?.toInt(),
      globalRank: (json['globalRank'] as num?)?.toInt(),
      totalPlayers: (json['totalPlayers'] as num?)?.toInt() ?? 0,
    );
  }
}

class ConnectFriendRequestItem {
  final String requestId;
  final String fromUid;
  final String fromSpenteeId;
  final String fromDisplayName;
  final String toUid;
  final String toSpenteeId;
  final String toDisplayName;
  final String status;

  const ConnectFriendRequestItem({
    required this.requestId,
    required this.fromUid,
    required this.fromSpenteeId,
    required this.fromDisplayName,
    required this.toUid,
    required this.toSpenteeId,
    required this.toDisplayName,
    required this.status,
  });

  factory ConnectFriendRequestItem.fromJson(Map<String, dynamic> json) {
    return ConnectFriendRequestItem(
      requestId: (json['requestId'] ?? '').toString(),
      fromUid: (json['fromUid'] ?? '').toString(),
      fromSpenteeId: (json['fromSpenteeId'] ?? '').toString(),
      fromDisplayName: (json['fromDisplayName'] ?? 'Player').toString(),
      toUid: (json['toUid'] ?? '').toString(),
      toSpenteeId: (json['toSpenteeId'] ?? '').toString(),
      toDisplayName: (json['toDisplayName'] ?? 'Player').toString(),
      status: (json['status'] ?? 'pending').toString(),
    );
  }
}

class ConnectFriendItem {
  final String uid;
  final String spenteeId;
  final String displayName;
  final String avatarInitial;

  const ConnectFriendItem({
    required this.uid,
    required this.spenteeId,
    required this.displayName,
    required this.avatarInitial,
  });

  factory ConnectFriendItem.fromJson(Map<String, dynamic> json) {
    final name = (json['displayName'] ?? 'Player').toString();
    final initial = (json['avatarInitial'] ??
            (name.isNotEmpty ? name[0].toUpperCase() : 'S'))
        .toString();
    return ConnectFriendItem(
      uid: (json['uid'] ?? json['friendUid'] ?? '').toString(),
      spenteeId: (json['spenteeId'] ?? '').toString(),
      displayName: name,
      avatarInitial: initial,
    );
  }
}

class ConnectDailyState {
  final ConnectPuzzle puzzle;
  final ConnectGameProfile profile;
  final ConnectAttemptSnapshot attempt;
  final ConnectResultSummary? result;
  final int serverNowMs;
  final int nextPublishAtMs;
  final int pendingFriendRequestsCount;
  final bool isLocalPreview;

  const ConnectDailyState({
    required this.puzzle,
    required this.profile,
    required this.attempt,
    required this.serverNowMs,
    required this.nextPublishAtMs,
    this.result,
    this.pendingFriendRequestsCount = 0,
    this.isLocalPreview = false,
  });

  factory ConnectDailyState.fromJson(Map<String, dynamic> json) {
    return ConnectDailyState(
      puzzle: ConnectPuzzle.fromJson(
        Map<String, dynamic>.from(json['puzzle'] as Map),
      ),
      profile: ConnectGameProfile.fromJson(
        Map<String, dynamic>.from(json['profile'] as Map),
      ),
      attempt: ConnectAttemptSnapshot.fromJson(
        Map<String, dynamic>.from(json['attempt'] as Map),
      ),
      result: json['result'] is Map
          ? ConnectResultSummary.fromJson(
              Map<String, dynamic>.from(json['result'] as Map),
            )
          : null,
      serverNowMs: (json['serverNowMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      nextPublishAtMs: (json['nextPublishAtMs'] as num?)?.toInt() ??
          ConnectSchedule.nextPublishUtc(DateTime.now()).millisecondsSinceEpoch,
      pendingFriendRequestsCount:
          (json['pendingFriendRequestsCount'] as num?)?.toInt() ?? 0,
      isLocalPreview: json['isLocalPreview'] == true,
    );
  }
}

class ConnectLeaderboardData {
  final String dateKey;
  final List<ConnectLeaderboardEntry> globalEntries;
  final List<ConnectLeaderboardEntry> friendEntries;
  final ConnectLeaderboardEntry? currentUserGlobalEntry;
  final int? friendsRank;
  final int totalPlayers;
  final List<ConnectHistoryItem> personalHistory;
  final bool isLocalPreview;

  const ConnectLeaderboardData({
    required this.dateKey,
    required this.globalEntries,
    required this.friendEntries,
    this.currentUserGlobalEntry,
    this.friendsRank,
    this.totalPlayers = 0,
    this.personalHistory = const [],
    this.isLocalPreview = false,
  });

  ConnectLeaderboardData withUpdatedFriendLike({
    required String targetUid,
    required int likeCount,
    required bool likedByCurrentUser,
    String? resultId,
  }) {
    final updatedFriends = friendEntries
        .map(
          (entry) => entry.uid == targetUid
              ? entry.copyWithLikes(
                  likeCount: likeCount,
                  likedByCurrentUser: likedByCurrentUser,
                  resultId: resultId,
                )
              : entry,
        )
        .toList();
    return ConnectLeaderboardData(
      dateKey: dateKey,
      globalEntries: globalEntries,
      friendEntries: updatedFriends,
      currentUserGlobalEntry: currentUserGlobalEntry,
      friendsRank: friendsRank,
      totalPlayers: totalPlayers,
      personalHistory: personalHistory,
      isLocalPreview: isLocalPreview,
    );
  }

  factory ConnectLeaderboardData.fromJson(
    Map<String, dynamic> json, {
    String? currentUid,
  }) {
    final globalList = (json['globalEntries'] as List? ?? const [])
        .map(
          (e) => ConnectLeaderboardEntry.fromJson(
            Map<String, dynamic>.from(e as Map),
            currentUid: currentUid,
          ),
        )
        .toList();
    final friendList = (json['friendEntries'] as List? ?? const [])
        .map(
          (e) => ConnectLeaderboardEntry.fromJson(
            Map<String, dynamic>.from(e as Map),
            currentUid: currentUid,
          ),
        )
        .toList();
    final historyList = (json['personalHistory'] as List? ?? const [])
        .map(
          (e) => ConnectHistoryItem.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
    return ConnectLeaderboardData(
      dateKey: (json['dateKey'] ?? '').toString(),
      globalEntries: globalList,
      friendEntries: friendList,
      currentUserGlobalEntry: json['currentUserGlobalEntry'] is Map
          ? ConnectLeaderboardEntry.fromJson(
              Map<String, dynamic>.from(json['currentUserGlobalEntry'] as Map),
              currentUid: currentUid,
            )
          : null,
      friendsRank: (json['friendsRank'] as num?)?.toInt(),
      totalPlayers: (json['totalPlayers'] as num?)?.toInt() ?? globalList.length,
      personalHistory: historyList,
      isLocalPreview: json['isLocalPreview'] == true,
    );
  }
}
