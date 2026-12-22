import 'package:flutter/material.dart';
import '../connect/connect_models.dart';

class MemoraSymbolStyle {
  final int id;
  final IconData icon;
  final String label;
  final Color color;

  const MemoraSymbolStyle({
    required this.id,
    required this.icon,
    required this.label,
    required this.color,
  });
}

const List<MemoraSymbolStyle> kMemoraSymbols = [
  MemoraSymbolStyle(
    id: 0,
    icon: Icons.bolt_rounded,
    label: 'Bolt',
    color: Color(0xFF00FFB3),
  ),
  MemoraSymbolStyle(
    id: 1,
    icon: Icons.diamond_outlined,
    label: 'Gem',
    color: Color(0xFF38BDF8),
  ),
  MemoraSymbolStyle(
    id: 2,
    icon: Icons.local_fire_department_rounded,
    label: 'Flame',
    color: Color(0xFFFB923C),
  ),
  MemoraSymbolStyle(
    id: 3,
    icon: Icons.star_rounded,
    label: 'Star',
    color: Color(0xFFFACC15),
  ),
  MemoraSymbolStyle(
    id: 4,
    icon: Icons.favorite_rounded,
    label: 'Heart',
    color: Color(0xFFF472B6),
  ),
  MemoraSymbolStyle(
    id: 5,
    icon: Icons.shield_outlined,
    label: 'Shield',
    color: Color(0xFFA855F7),
  ),
  MemoraSymbolStyle(
    id: 6,
    icon: Icons.eco_rounded,
    label: 'Leaf',
    color: Color(0xFF34D399),
  ),
  MemoraSymbolStyle(
    id: 7,
    icon: Icons.nights_stay_rounded,
    label: 'Moon',
    color: Color(0xFF818CF8),
  ),
  MemoraSymbolStyle(
    id: 8,
    icon: Icons.music_note_rounded,
    label: 'Note',
    color: Color(0xFFF87171),
  ),
  MemoraSymbolStyle(
    id: 9,
    icon: Icons.anchor_rounded,
    label: 'Anchor',
    color: Color(0xFF2DD4BF),
  ),
  MemoraSymbolStyle(
    id: 10,
    icon: Icons.wb_sunny_rounded,
    label: 'Sun',
    color: Color(0xFFFBBF24),
  ),
  MemoraSymbolStyle(
    id: 11,
    icon: Icons.rocket_launch_rounded,
    label: 'Rocket',
    color: Color(0xFF60A5FA),
  ),
  MemoraSymbolStyle(
    id: 12,
    icon: Icons.lock_outline_rounded,
    label: 'Vault',
    color: Color(0xFFC084FC),
  ),
  MemoraSymbolStyle(
    id: 13,
    icon: Icons.savings_rounded,
    label: 'Coin',
    color: Color(0xFF4ADE80),
  ),
  MemoraSymbolStyle(
    id: 14,
    icon: Icons.emoji_events_rounded,
    label: 'Trophy',
    color: Color(0xFFFDE047),
  ),
];

MemoraSymbolStyle memoraSymbolForId(int id) {
  if (id >= 0 && id < kMemoraSymbols.length) {
    return kMemoraSymbols[id];
  }
  return kMemoraSymbols[id.abs() % kMemoraSymbols.length];
}

class MemoraDifficultySpec {
  final ConnectDifficulty difficulty;
  final int rows;
  final int cols;
  final int totalPairs;
  final String gridLabel;

  const MemoraDifficultySpec({
    required this.difficulty,
    required this.rows,
    required this.cols,
    required this.totalPairs,
    required this.gridLabel,
  });

  int get totalCards => rows * cols;

  static MemoraDifficultySpec forDifficulty(ConnectDifficulty difficulty) {
    switch (difficulty) {
      case ConnectDifficulty.easy:
        return const MemoraDifficultySpec(
          difficulty: ConnectDifficulty.easy,
          rows: 4,
          cols: 3,
          totalPairs: 6,
          gridLabel: '3 × 4',
        );
      case ConnectDifficulty.medium:
        return const MemoraDifficultySpec(
          difficulty: ConnectDifficulty.medium,
          rows: 4,
          cols: 4,
          totalPairs: 8,
          gridLabel: '4 × 4',
        );
      case ConnectDifficulty.hard:
        return const MemoraDifficultySpec(
          difficulty: ConnectDifficulty.hard,
          rows: 5,
          cols: 4,
          totalPairs: 10,
          gridLabel: '4 × 5',
        );
      case ConnectDifficulty.expert:
        return const MemoraDifficultySpec(
          difficulty: ConnectDifficulty.expert,
          rows: 6,
          cols: 5,
          totalPairs: 15,
          gridLabel: '5 × 6',
        );
    }
  }
}

class MemoraCardItem {
  final int index;
  final int symbolId;

  const MemoraCardItem({
    required this.index,
    required this.symbolId,
  });

  Map<String, dynamic> toJson() => {
        'index': index,
        'symbolId': symbolId,
      };

  factory MemoraCardItem.fromJson(Map<String, dynamic> json) {
    return MemoraCardItem(
      index: (json['index'] as num?)?.toInt() ?? 0,
      symbolId: (json['symbolId'] as num?)?.toInt() ?? 0,
    );
  }
}

class MemoraChallenge {
  final String dateKey;
  final ConnectDifficulty difficulty;
  final int rows;
  final int cols;
  final int totalPairs;
  final String gridLabel;
  final String signatureHash;
  final int opensAtMs;
  final int closesAtMs;

  const MemoraChallenge({
    required this.dateKey,
    required this.difficulty,
    required this.rows,
    required this.cols,
    required this.totalPairs,
    required this.gridLabel,
    this.signatureHash = '',
    this.opensAtMs = 0,
    this.closesAtMs = 0,
  });

  int get totalCards => rows * cols;

  Map<String, dynamic> toJson() => {
        'dateKey': dateKey,
        'difficulty': difficulty.name,
        'rows': rows,
        'cols': cols,
        'totalPairs': totalPairs,
        'gridLabel': gridLabel,
        'signatureHash': signatureHash,
        'opensAtMs': opensAtMs,
        'closesAtMs': closesAtMs,
      };

  factory MemoraChallenge.fromJson(Map<String, dynamic> json) {
    final diff = ConnectDifficulty.fromString(json['difficulty']?.toString());
    final fallback = MemoraDifficultySpec.forDifficulty(diff);
    return MemoraChallenge(
      dateKey: (json['dateKey'] ?? '').toString(),
      difficulty: diff,
      rows: (json['rows'] as num?)?.toInt() ?? fallback.rows,
      cols: (json['cols'] as num?)?.toInt() ?? fallback.cols,
      totalPairs: (json['totalPairs'] as num?)?.toInt() ?? fallback.totalPairs,
      gridLabel: (json['gridLabel'] ?? fallback.gridLabel).toString(),
      signatureHash: (json['signatureHash'] ?? '').toString(),
      opensAtMs: (json['opensAtMs'] as num?)?.toInt() ?? 0,
      closesAtMs: (json['closesAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class MemoraAttemptSnapshot {
  final String dateKey;
  final String status; // not_started | in_progress | completed
  final int startedAtMs;
  final int completionTimeMs;
  final int movesCount;
  final List<List<int>> matchedPairs;
  final bool resumed;

  const MemoraAttemptSnapshot({
    required this.dateKey,
    required this.status,
    this.startedAtMs = 0,
    this.completionTimeMs = 0,
    this.movesCount = 0,
    this.matchedPairs = const [],
    this.resumed = false,
  });

  bool get isInProgress => status == 'in_progress';
  bool get isCompleted => status == 'completed';

  factory MemoraAttemptSnapshot.fromJson(Map<String, dynamic> json) {
    final rawPairs = (json['matchedPairs'] as List? ?? const []);
    final parsedPairs = <List<int>>[];
    for (final entry in rawPairs) {
      if (entry is List && entry.length == 2) {
        final a = (entry[0] as num?)?.toInt();
        final b = (entry[1] as num?)?.toInt();
        if (a != null && b != null) {
          parsedPairs.add([a, b]);
        }
      }
    }
    return MemoraAttemptSnapshot(
      dateKey: (json['dateKey'] ?? '').toString(),
      status: (json['status'] ?? 'not_started').toString(),
      startedAtMs: (json['startedAtMs'] as num?)?.toInt() ?? 0,
      completionTimeMs: (json['completionTimeMs'] as num?)?.toInt() ?? 0,
      movesCount: (json['movesCount'] as num?)?.toInt() ?? 0,
      matchedPairs: parsedPairs,
      resumed: json['resumed'] == true,
    );
  }
}

class MemoraResultSummary {
  final String dateKey;
  final ConnectDifficulty difficulty;
  final String gridLabel;
  final int matchedPairsCount;
  final int movesCount;
  final int completionTimeMs;
  final int? globalRank;
  final int totalPlayers;
  final int? friendsRank;
  final int friendsTotal;
  final int? personalBestMs;
  final bool isLocalPreview;

  const MemoraResultSummary({
    required this.dateKey,
    required this.difficulty,
    required this.gridLabel,
    required this.matchedPairsCount,
    required this.movesCount,
    required this.completionTimeMs,
    this.globalRank,
    this.totalPlayers = 0,
    this.friendsRank,
    this.friendsTotal = 0,
    this.personalBestMs,
    this.isLocalPreview = false,
  });

  factory MemoraResultSummary.fromJson(Map<String, dynamic> json) {
    final diff = ConnectDifficulty.fromString(json['difficulty']?.toString());
    final spec = MemoraDifficultySpec.forDifficulty(diff);
    return MemoraResultSummary(
      dateKey: (json['dateKey'] ?? '').toString(),
      difficulty: diff,
      gridLabel: (json['gridLabel'] ?? spec.gridLabel).toString(),
      matchedPairsCount:
          (json['matchedPairsCount'] as num?)?.toInt() ?? spec.totalPairs,
      movesCount: (json['movesCount'] as num?)?.toInt() ?? 0,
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

class MemoraDailyState {
  final MemoraChallenge challenge;
  final List<MemoraCardItem>? cards;
  final ConnectGameProfile profile;
  final MemoraAttemptSnapshot attempt;
  final MemoraResultSummary? result;
  final int serverNowMs;
  final int nextPublishAtMs;
  final bool isLocalPreview;

  const MemoraDailyState({
    required this.challenge,
    this.cards,
    required this.profile,
    required this.attempt,
    required this.serverNowMs,
    required this.nextPublishAtMs,
    this.result,
    this.isLocalPreview = false,
  });

  factory MemoraDailyState.fromJson(Map<String, dynamic> json) {
    final rawCards = json['cards'];
    List<MemoraCardItem>? cards;
    if (rawCards is List) {
      cards = rawCards
          .map(
            (e) => MemoraCardItem.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
    }
    return MemoraDailyState(
      challenge: MemoraChallenge.fromJson(
        Map<String, dynamic>.from(json['challenge'] as Map),
      ),
      cards: cards,
      profile: ConnectGameProfile.fromJson(
        Map<String, dynamic>.from(json['profile'] as Map),
      ),
      attempt: MemoraAttemptSnapshot.fromJson(
        Map<String, dynamic>.from(json['attempt'] as Map),
      ),
      result: json['result'] is Map
          ? MemoraResultSummary.fromJson(
              Map<String, dynamic>.from(json['result'] as Map),
            )
          : null,
      serverNowMs: (json['serverNowMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      nextPublishAtMs: (json['nextPublishAtMs'] as num?)?.toInt() ??
          ConnectSchedule.nextPublishUtc(DateTime.now()).millisecondsSinceEpoch,
      isLocalPreview: json['isLocalPreview'] == true,
    );
  }
}

class MemoraLeaderboardEntry {
  final String resultId;
  final String uid;
  final String displayName;
  final String avatarInitial;
  final String spenteeId;
  final int globalRank;
  final int completionTimeMs;
  final int movesCount;
  final int matchedPairsCount;
  final int likeCount;
  final bool likedByCurrentUser;
  final bool isCurrentUser;

  const MemoraLeaderboardEntry({
    this.resultId = '',
    required this.uid,
    required this.displayName,
    required this.avatarInitial,
    required this.spenteeId,
    required this.globalRank,
    required this.completionTimeMs,
    required this.movesCount,
    this.matchedPairsCount = 0,
    this.likeCount = 0,
    this.likedByCurrentUser = false,
    this.isCurrentUser = false,
  });

  MemoraLeaderboardEntry copyWithLikes({
    required int likeCount,
    required bool likedByCurrentUser,
    String? resultId,
  }) {
    return MemoraLeaderboardEntry(
      resultId: resultId ?? this.resultId,
      uid: uid,
      displayName: displayName,
      avatarInitial: avatarInitial,
      spenteeId: spenteeId,
      globalRank: globalRank,
      completionTimeMs: completionTimeMs,
      movesCount: movesCount,
      matchedPairsCount: matchedPairsCount,
      likeCount: likeCount < 0 ? 0 : likeCount,
      likedByCurrentUser: isCurrentUser ? false : likedByCurrentUser,
      isCurrentUser: isCurrentUser,
    );
  }

  factory MemoraLeaderboardEntry.fromJson(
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
    final rawLikes = (json['likeCount'] as num?)?.toInt() ?? 0;
    return MemoraLeaderboardEntry(
      resultId: (json['resultId'] ?? '').toString(),
      uid: uid,
      displayName: name,
      avatarInitial: initial,
      spenteeId: (json['spenteeId'] ?? '').toString(),
      globalRank: (json['globalRank'] as num?)?.toInt() ?? 0,
      completionTimeMs: (json['completionTimeMs'] as num?)?.toInt() ?? 0,
      movesCount: (json['movesCount'] as num?)?.toInt() ?? 0,
      matchedPairsCount: (json['matchedPairsCount'] as num?)?.toInt() ?? 0,
      likeCount: rawLikes < 0 ? 0 : rawLikes,
      likedByCurrentUser: !isMe && json['likedByCurrentUser'] == true,
      isCurrentUser: isMe,
    );
  }
}

class MemoraHistoryItem {
  final String dateKey;
  final ConnectDifficulty difficulty;
  final String gridLabel;
  final int movesCount;
  final int completionTimeMs;
  final int? globalRank;
  final int totalPlayers;

  const MemoraHistoryItem({
    required this.dateKey,
    required this.difficulty,
    required this.gridLabel,
    required this.movesCount,
    required this.completionTimeMs,
    this.globalRank,
    this.totalPlayers = 0,
  });

  factory MemoraHistoryItem.fromJson(Map<String, dynamic> json) {
    final diff = ConnectDifficulty.fromString(json['difficulty']?.toString());
    final spec = MemoraDifficultySpec.forDifficulty(diff);
    return MemoraHistoryItem(
      dateKey: (json['dateKey'] ?? '').toString(),
      difficulty: diff,
      gridLabel: (json['gridLabel'] ?? spec.gridLabel).toString(),
      movesCount: (json['movesCount'] as num?)?.toInt() ?? 0,
      completionTimeMs: (json['completionTimeMs'] as num?)?.toInt() ?? 0,
      globalRank: (json['globalRank'] as num?)?.toInt(),
      totalPlayers: (json['totalPlayers'] as num?)?.toInt() ?? 0,
    );
  }
}

class MemoraLeaderboardData {
  final String dateKey;
  final List<MemoraLeaderboardEntry> globalEntries;
  final List<MemoraLeaderboardEntry> friendEntries;
  final MemoraLeaderboardEntry? currentUserGlobalEntry;
  final int? friendsRank;
  final int totalPlayers;
  final List<MemoraHistoryItem> personalHistory;
  final bool isLocalPreview;

  const MemoraLeaderboardData({
    required this.dateKey,
    required this.globalEntries,
    required this.friendEntries,
    required this.personalHistory,
    this.currentUserGlobalEntry,
    this.friendsRank,
    this.totalPlayers = 0,
    this.isLocalPreview = false,
  });

  MemoraLeaderboardData withUpdatedFriendLike({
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
    return MemoraLeaderboardData(
      dateKey: dateKey,
      globalEntries: globalEntries,
      friendEntries: updatedFriends,
      personalHistory: personalHistory,
      currentUserGlobalEntry: currentUserGlobalEntry,
      friendsRank: friendsRank,
      totalPlayers: totalPlayers,
      isLocalPreview: isLocalPreview,
    );
  }

  factory MemoraLeaderboardData.fromJson(
    Map<String, dynamic> json, {
    String? currentUid,
  }) {
    final gRaw = (json['globalEntries'] as List?) ?? const [];
    final fRaw = (json['friendEntries'] as List?) ?? const [];
    final hRaw = (json['personalHistory'] as List?) ?? const [];

    return MemoraLeaderboardData(
      dateKey: (json['dateKey'] ?? '').toString(),
      globalEntries: gRaw
          .map(
            (e) => MemoraLeaderboardEntry.fromJson(
              Map<String, dynamic>.from(e as Map),
              currentUid: currentUid,
            ),
          )
          .toList(),
      friendEntries: fRaw
          .map(
            (e) => MemoraLeaderboardEntry.fromJson(
              Map<String, dynamic>.from(e as Map),
              currentUid: currentUid,
            ),
          )
          .toList(),
      currentUserGlobalEntry: json['currentUserGlobalEntry'] is Map
          ? MemoraLeaderboardEntry.fromJson(
              Map<String, dynamic>.from(json['currentUserGlobalEntry'] as Map),
              currentUid: currentUid,
            )
          : null,
      friendsRank: (json['friendsRank'] as num?)?.toInt(),
      totalPlayers: (json['totalPlayers'] as num?)?.toInt() ?? gRaw.length,
      personalHistory: hRaw
          .map(
            (e) => MemoraHistoryItem.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(),
      isLocalPreview: json['isLocalPreview'] == true,
    );
  }
}
