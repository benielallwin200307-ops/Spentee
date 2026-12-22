import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import '../config/backend_config.dart';
import '../games/connect/connect_models.dart';
import '../games/memora/memora_generator.dart';
import '../games/memora/memora_models.dart';
import '../utils/storage_directory_resolver.dart';
import 'connect_service.dart';

/// Client service for Spentee Memora daily challenges, strictly independent of
/// Connect and Numix state, with debug-only local preview mode (`!kReleaseMode`).
class MemoraService {
  MemoraService._();
  static final MemoraService instance = MemoraService._();

  @visibleForTesting
  Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
    String? idToken,
  )? testTransport;

  @visibleForTesting
  Future<String?> Function({bool forceRefresh})? testIdTokenProvider;

  @visibleForTesting
  Directory? testStorageDirOverride;

  @visibleForTesting
  DateTime Function()? testClock;

  DateTime currentTime() =>
      testClock?.call() ?? ConnectService.instance.currentTime();

  DateTime _now() => currentTime();

  final Map<String, Map<String, dynamic>> _memCacheByUid = {};
  final Map<String, _LocalMemoraPreviewRecord> _previewRecordsByUid = {};
  final Map<String, _LocalMemoraPreviewStats> _previewStatsByUid = {};
  bool _localPreviewActive = false;

  static bool canEnableLocalPreview({bool isRelease = kReleaseMode}) =>
      !isRelease;

  bool get isLocalPreviewActive =>
      !kReleaseMode &&
      (_localPreviewActive || ConnectService.instance.isLocalPreviewActive);

  Future<bool> enableLocalPreviewMode({
    required String uid,
    bool isRelease = kReleaseMode,
  }) async {
    if (!canEnableLocalPreview(isRelease: isRelease) || kReleaseMode) {
      _localPreviewActive = false;
      return false;
    }

    final token = await _getIdToken(forceRefresh: false);
    if (Firebase.apps.isNotEmpty || testIdTokenProvider != null) {
      if (token == null || token.trim().isEmpty) {
        throw const ConnectApiException(
          code: 'unauthenticated',
          message: 'Sign in with a verified Spentee account to play Memora.',
          statusCode: 401,
        );
      }
    } else if (uid.trim().isEmpty) {
      throw const ConnectApiException(
        code: 'unauthenticated',
        message: 'Sign in with a verified Spentee account to play Memora.',
        statusCode: 401,
      );
    }

    _localPreviewActive = true;
    return true;
  }

  void disableLocalPreviewMode() {
    _localPreviewActive = false;
  }

  @visibleForTesting
  void resetForTesting() {
    _memCacheByUid.clear();
    _previewRecordsByUid.clear();
    _previewStatsByUid.clear();
    _localPreviewActive = false;
    testTransport = null;
    testIdTokenProvider = null;
    testStorageDirOverride = null;
    testClock = null;
  }

  @visibleForTesting
  MemoraAttemptSnapshot? getPreviewAttemptForTesting(
    String uid,
    String dateKey,
  ) {
    final rec = _previewRecordsByUid['${uid}_$dateKey'];
    if (rec == null) return null;
    return MemoraAttemptSnapshot.fromJson(rec.toAttemptJson());
  }

  String _safeUidKey(String uid) {
    final cleaned = uid.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    return cleaned.isEmpty ? 'guest' : cleaned;
  }

  Future<File?> _getLocalStateFile(String uid) async {
    final override = testStorageDirOverride ??
        ConnectService.instance.configuredStorageDirOverride;
    final dir = await StorageDirectoryResolver.resolve(overrideDir: override);
    if (dir == null) return null;
    return File('${dir.path}/spentee_memora_${_safeUidKey(uid)}.json');
  }

  Future<Map<String, dynamic>> _readLocalState(String uid) async {
    final key = _safeUidKey(uid);
    if (_memCacheByUid.containsKey(key)) {
      return Map<String, dynamic>.from(_memCacheByUid[key]!);
    }
    try {
      final dir = testStorageDirOverride ??
          ConnectService.instance.configuredStorageDirOverride;
      final File? file = dir != null
          ? File('${dir.path}/spentee_memora_$key.json')
          : await _getLocalStateFile(uid);
      if (file != null && file.existsSync()) {
        final raw = file.readAsStringSync();
        if (raw.trim().isNotEmpty) {
          final parsed = Map<String, dynamic>.from(jsonDecode(raw) as Map);
          _memCacheByUid[key] = Map<String, dynamic>.from(parsed);
          return parsed;
        }
      }
    } catch (_) {}
    return {};
  }

  Future<void> _writeLocalState(String uid, Map<String, dynamic> state) async {
    final key = _safeUidKey(uid);
    _memCacheByUid[key] = Map<String, dynamic>.from(state);
    try {
      final dir = testStorageDirOverride ??
          ConnectService.instance.configuredStorageDirOverride;
      final File? file = dir != null
          ? File('${dir.path}/spentee_memora_$key.json')
          : await _getLocalStateFile(uid);
      if (file == null) return;
      file.writeAsStringSync(jsonEncode(state));
    } catch (e) {
      debugPrint('[MemoraService] Local cache write failed: $e');
    }
  }

  Future<bool> loadLocalTutorialCompleted(String uid) async {
    final state = await _readLocalState(uid);
    return state['tutorialCompleted'] == true;
  }

  Future<void> saveLocalTutorialCompleted(String uid, bool completed) async {
    final state = await _readLocalState(uid);
    state['tutorialCompleted'] = completed;
    await _writeLocalState(uid, state);
  }

  Future<String?> _getIdToken({bool forceRefresh = false}) async {
    if (testIdTokenProvider != null) {
      return testIdTokenProvider!(forceRefresh: forceRefresh);
    }
    try {
      if (Firebase.apps.isEmpty) return null;
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return null;
      return await user.getIdToken(forceRefresh);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> _callBackend(
    String action,
    Map<String, dynamic> body,
  ) async {
    final token = await _getIdToken(forceRefresh: false);

    if (testTransport != null) {
      return testTransport!(action, body, token);
    }

    if (token == null || token.trim().isEmpty) {
      throw const ConnectApiException(
        code: 'unauthenticated',
        message: 'Sign in with a verified Spentee account to play Memora.',
        statusCode: 401,
      );
    }

    if (isLocalPreviewActive) {
      return _handleLocalPreviewAction(action, body);
    }

    final url = BackendConfig.resolveMemoraUrl();
    if (!BackendConfig.isValidForCurrentBuild(url)) {
      throw const ConnectApiException(
        code: 'invalid_backend',
        message: 'Memora backend URL is invalid for this build.',
        statusCode: 500,
      );
    }

    var response = await _postJson(url, token, {'action': action, ...body});
    if (response.statusCode == 401) {
      final refreshed = await _getIdToken(forceRefresh: true);
      if (refreshed != null && refreshed.isNotEmpty) {
        response =
            await _postJson(url, refreshed, {'action': action, ...body});
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = response.payload['data'];
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      return response.payload;
    }

    throw ConnectApiException(
      code: (response.payload['error'] ??
              (response.statusCode == 404
                  ? 'function_not_deployed'
                  : 'server_error'))
          .toString(),
      message: (response.payload['message'] ??
              (response.statusCode == 404
                  ? 'Memora Cloud Function is not deployed yet (HTTP 404).'
                  : 'Unable to reach Spentee Memora server.'))
          .toString(),
      statusCode: response.statusCode,
    );
  }

  Future<_MemoraHttpResult> _postJson(
    String url,
    String bearerToken,
    Map<String, dynamic> body,
  ) async {
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final req = await client.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearerToken');
      req.write(jsonEncode(body));

      final res = await req.close().timeout(const Duration(seconds: 12));
      final text = await res.transform(utf8.decoder).join();
      Map<String, dynamic> parsed = {};
      if (text.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(text);
          if (decoded is Map) {
            parsed = Map<String, dynamic>.from(decoded);
          }
        } on FormatException {
          if (res.statusCode == 404) {
            parsed = {
              'error': 'function_not_deployed',
              'message':
                  'Memora Cloud Function is not deployed yet (HTTP 404).',
            };
          } else {
            parsed = {
              'error': 'invalid_response',
              'message': 'Unexpected server response (HTTP ${res.statusCode}).',
            };
          }
        }
      }
      return _MemoraHttpResult(res.statusCode, parsed);
    } on ConnectApiException {
      rethrow;
    } on SocketException {
      throw const ConnectApiException(
        code: 'network_error',
        message: 'Check your internet connection and try again.',
        statusCode: 503,
      );
    } on TimeoutException {
      throw const ConnectApiException(
        code: 'network_error',
        message: 'Check your internet connection and try again.',
        statusCode: 503,
      );
    } catch (_) {
      throw const ConnectApiException(
        code: 'network_error',
        message: 'Check your internet connection and try again.',
        statusCode: 503,
      );
    } finally {
      client?.close(force: true);
    }
  }

  String _resolvePreviewUid([String? fallbackUid]) {
    if (Firebase.apps.isNotEmpty) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null && uid.isNotEmpty) return uid;
    }
    if (fallbackUid != null && fallbackUid.trim().isNotEmpty) {
      return fallbackUid.trim();
    }
    return 'dev_preview_user';
  }

  _LocalMemoraPreviewStats _ensurePreviewStats(String uid, String displayName) {
    final safeName = displayName.trim().isEmpty ? 'Player' : displayName.trim();
    return _previewStatsByUid.putIfAbsent(
      uid,
      () => _LocalMemoraPreviewStats(
        uid: uid,
        spenteeId: '0000001',
        displayName: safeName,
      ),
    );
  }

  _LocalMemoraPreviewRecord _ensurePreviewRecord(
    String uid,
    String displayName, {
    required String dateKey,
  }) {
    final stats = _ensurePreviewStats(uid, displayName);
    final key = '${uid}_$dateKey';
    return _previewRecordsByUid.putIfAbsent(key, () {
      final bundle = MemoraPuzzleGenerator.generateForDateKey(dateKey: dateKey);
      return _LocalMemoraPreviewRecord(
        uid: uid,
        spenteeId: stats.spenteeId,
        displayName: stats.displayName,
        bundle: bundle,
      );
    });
  }

  Future<Map<String, dynamic>> _handleLocalPreviewAction(
    String action,
    Map<String, dynamic> body,
  ) async {
    assert(!kReleaseMode);
    final uid = _resolvePreviewUid(body['uid']?.toString());
    final displayName = (body['displayName'] ?? 'Player').toString();
    final now = _now();
    final nowMs = now.millisecondsSinceEpoch;
    final activeDateKey = ConnectSchedule.activeDateKeyAt(now.toUtc());
    final requestedKey = (body['dateKey'] ?? '').toString().trim();
    final useRequestedDateKey = action == 'saveDraft' ||
        action == 'submitAttempt' ||
        action == 'getLeaderboards';
    final targetDateKey = useRequestedDateKey && requestedKey.isNotEmpty
        ? requestedKey
        : activeDateKey;

    final stats = _ensurePreviewStats(uid, displayName);
    final rec = _ensurePreviewRecord(
      uid,
      displayName,
      dateKey: targetDateKey,
    );
    final dateKey = rec.bundle.challenge.dateKey;
    final nextPublishMs =
        ConnectSchedule.nextPublishUtc(now).millisecondsSinceEpoch;

    switch (action) {
      case 'getDailyState':
        final tutDone = await loadLocalTutorialCompleted(uid);
        final exposeCards = rec.startedAtMs > 0 && !rec.completed;
        return {
          'challenge': rec.bundle.challenge.toJson(),
          'cards': exposeCards
              ? rec.bundle.cards.map((c) => c.toJson()).toList()
              : null,
          'profile': {
            'uid': uid,
            'spenteeId': stats.spenteeId,
            'displayName': stats.displayName,
            'avatarInitial':
                stats.displayName.isNotEmpty ? stats.displayName[0] : 'P',
            'tutorialCompleted': tutDone,
            'bestTimeMs': stats.bestTimeMs,
            'completedCount': stats.completedCount,
            'currentStreak': stats.currentStreak,
          },
          'attempt': rec.toAttemptJson(),
          'result': rec.completed ? rec.toResultJson(bestTimeMs: stats.bestTimeMs) : null,
          'serverNowMs': nowMs,
          'nextPublishAtMs': nextPublishMs,
          'isLocalPreview': true,
        };

      case 'setTutorialCompleted':
        return {'tutorialCompleted': true};

      case 'startAttempt':
        if (rec.completed) {
          throw const ConnectApiException(
            code: 'already_completed',
            message: 'Preview Memora attempt already completed.',
            statusCode: 409,
          );
        }
        final resumed = rec.startedAtMs > 0;
        if (!resumed) {
          rec.startedAtMs = nowMs;
        }
        return {
          'challenge': rec.bundle.challenge.toJson(),
          'cards': rec.bundle.cards.map((c) => c.toJson()).toList(),
          'attempt': {...rec.toAttemptJson(), 'resumed': resumed},
          'serverNowMs': nowMs,
          'isLocalPreview': true,
        };

      case 'saveDraft':
        if (!rec.completed && rec.startedAtMs > 0) {
          final rawPairs = (body['matchedPairs'] as List? ?? const []);
          rec.matchedPairs = rawPairs
              .whereType<List>()
              .map((p) => p.map((e) => (e as num).toInt()).toList())
              .toList();
          rec.movesCount = (body['movesCount'] as num?)?.toInt() ?? rec.movesCount;
        }
        return {'saved': true, 'serverNowMs': nowMs};

      case 'submitAttempt':
        if (rec.completed) {
          throw const ConnectApiException(
            code: 'already_completed',
            message: 'Only one official Memora attempt is allowed per day.',
            statusCode: 409,
          );
        }
        final rawPairs = (body['matchedPairs'] as List? ?? const []);
        final pairs = rawPairs
            .whereType<List>()
            .map((p) => p.map((e) => (e as num).toInt()).toList())
            .toList();
        final movesCount = (body['movesCount'] as num?)?.toInt() ?? 0;

        if (!_validatePairsLocally(
          rec.bundle.cards,
          rec.bundle.challenge.totalPairs,
          pairs,
          movesCount,
        )) {
          throw const ConnectApiException(
            code: 'invalid_solution',
            message: 'Match every pair before submitting.',
            statusCode: 400,
          );
        }

        final rawElapsed = nowMs - rec.startedAtMs;
        final elapsed = rawElapsed < 1000 ? 1000 : rawElapsed;
        rec.completed = true;
        rec.matchedPairs = pairs;
        rec.movesCount = movesCount;
        rec.completionTimeMs = elapsed;
        stats.recordCompletion(dateKey: dateKey, elapsedMs: elapsed);
        return {
          'result': rec.toResultJson(bestTimeMs: stats.bestTimeMs),
          'serverNowMs': nowMs,
        };

      case 'getLeaderboards':
        final entries = <Map<String, dynamic>>[];
        if (rec.completed) {
          entries.add({
            'uid': uid,
            'displayName': '${rec.displayName} (Preview)',
            'avatarInitial':
                rec.displayName.isNotEmpty ? rec.displayName[0] : 'P',
            'spenteeId': rec.spenteeId,
            'globalRank': 1,
            'completionTimeMs': rec.completionTimeMs,
            'movesCount': rec.movesCount,
            'matchedPairsCount': rec.bundle.challenge.totalPairs,
            'isCurrentUser': true,
          });
        }
        return {
          'dateKey': dateKey,
          'globalEntries': entries,
          'friendEntries': entries,
          'currentUserGlobalEntry': entries.isEmpty ? null : entries.first,
          'friendsRank': entries.isEmpty ? null : 1,
          'totalPlayers': entries.length,
          'personalHistory': rec.completed
              ? [
                  {
                    'dateKey': dateKey,
                    'difficulty': rec.bundle.challenge.difficulty.name,
                    'gridLabel': rec.bundle.challenge.gridLabel,
                    'movesCount': rec.movesCount,
                    'completionTimeMs': rec.completionTimeMs,
                    'globalRank': 1,
                    'totalPlayers': 1,
                  },
                ]
              : const [],
          'isLocalPreview': true,
        };

      case 'likeResult':
      case 'unlikeResult':
      case 'toggleResultLike':
        final targetUid = (body['targetUid'] ?? '').toString().trim();
        if (targetUid.isEmpty || targetUid == uid) {
          throw const ConnectApiException(
            code: 'self_like_not_allowed',
            message: 'You cannot like your own result.',
            statusCode: 400,
          );
        }
        throw const ConnectApiException(
          code: 'preview_unsupported',
          message:
              'Friends likes require live Firebase Cloud Functions deployment.',
          statusCode: 400,
        );

      default:
        return {};
    }
  }

  bool _validatePairsLocally(
    List<MemoraCardItem> cards,
    int totalPairs,
    List<List<int>> matchedPairs,
    int movesCount,
  ) {
    if (matchedPairs.length != totalPairs || movesCount < totalPairs) {
      return false;
    }
    final seen = <int>{};
    for (final pair in matchedPairs) {
      if (pair.length != 2) return false;
      final a = pair[0];
      final b = pair[1];
      if (a < 0 || b < 0 || a >= cards.length || b >= cards.length || a == b) {
        return false;
      }
      if (seen.contains(a) || seen.contains(b)) return false;
      if (cards[a].symbolId != cards[b].symbolId) return false;
      seen.add(a);
      seen.add(b);
    }
    return seen.length == cards.length;
  }

  Future<MemoraDailyState> getDailyState({
    required String uid,
    required String displayName,
  }) async {
    final data = await _callBackend('getDailyState', {
      'displayName': displayName,
      if (Firebase.apps.isEmpty && isLocalPreviewActive) 'uid': uid,
    });
    final daily = MemoraDailyState.fromJson(data);
    final localTut = await loadLocalTutorialCompleted(uid);
    final effectiveTut = daily.profile.tutorialCompleted || localTut;
    if (daily.profile.tutorialCompleted && !localTut) {
      await saveLocalTutorialCompleted(uid, true);
    }

    return MemoraDailyState(
      challenge: daily.challenge,
      cards: daily.cards,
      profile: ConnectGameProfile(
        uid: daily.profile.uid,
        spenteeId: daily.profile.spenteeId,
        displayName: daily.profile.displayName,
        avatarInitial: daily.profile.avatarInitial,
        tutorialCompleted: effectiveTut,
        bestTimeMs: daily.profile.bestTimeMs,
        completedCount: daily.profile.completedCount,
        currentStreak: daily.profile.currentStreak,
      ),
      attempt: daily.attempt,
      result: daily.result,
      serverNowMs: daily.serverNowMs,
      nextPublishAtMs: daily.nextPublishAtMs,
      isLocalPreview: daily.isLocalPreview,
    );
  }

  Future<void> markTutorialCompleted({required String uid}) async {
    await saveLocalTutorialCompleted(uid, true);
    try {
      await _callBackend('setTutorialCompleted', {});
    } catch (e) {
      debugPrint('[MemoraService] Tutorial sync deferred: $e');
    }
  }

  Future<MemoraStartAttemptResult> startAttempt({
    required String uid,
    required String displayName,
  }) async {
    final data = await _callBackend('startAttempt', {
      'displayName': displayName,
      if (Firebase.apps.isEmpty && isLocalPreviewActive) 'uid': uid,
    });
    final rawCards = (data['cards'] as List? ?? const []);
    final cards = rawCards
        .map((e) => MemoraCardItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    return MemoraStartAttemptResult(
      challenge: MemoraChallenge.fromJson(
        Map<String, dynamic>.from(data['challenge'] as Map),
      ),
      cards: cards,
      attempt: MemoraAttemptSnapshot.fromJson(
        Map<String, dynamic>.from(data['attempt'] as Map),
      ),
      serverNowMs: (data['serverNowMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      isLocalPreview: data['isLocalPreview'] == true || isLocalPreviewActive,
    );
  }

  Future<void> saveDraft({
    required String dateKey,
    required List<List<int>> matchedPairs,
    required int movesCount,
  }) async {
    final fallbackUid =
        _previewStatsByUid.length == 1 ? _previewStatsByUid.keys.first : null;
    await _callBackend('saveDraft', {
      'dateKey': dateKey,
      'matchedPairs': matchedPairs,
      'movesCount': movesCount,
      if (Firebase.apps.isEmpty && isLocalPreviewActive && fallbackUid != null)
        'uid': fallbackUid,
    });
  }

  Future<MemoraResultSummary> submitAttempt({
    required String displayName,
    required String dateKey,
    required List<List<int>> matchedPairs,
    required int movesCount,
  }) async {
    final fallbackUid =
        _previewStatsByUid.length == 1 ? _previewStatsByUid.keys.first : null;
    final data = await _callBackend('submitAttempt', {
      'displayName': displayName,
      'dateKey': dateKey,
      'matchedPairs': matchedPairs,
      'movesCount': movesCount,
      if (Firebase.apps.isEmpty && isLocalPreviewActive && fallbackUid != null)
        'uid': fallbackUid,
    });
    final raw = Map<String, dynamic>.from(data['result'] as Map);
    if (isLocalPreviewActive) {
      raw['isLocalPreview'] = true;
    }
    return MemoraResultSummary.fromJson(raw);
  }

  Future<MemoraLeaderboardData> getLeaderboards({
    required String uid,
    String? dateKey,
  }) async {
    final data = await _callBackend('getLeaderboards', {
      'dateKey': ?dateKey,
      if (Firebase.apps.isEmpty && isLocalPreviewActive) 'uid': uid,
    });
    if (isLocalPreviewActive) {
      data['isLocalPreview'] = true;
    }
    return MemoraLeaderboardData.fromJson(data, currentUid: uid);
  }

  Future<ResultLikeUpdate> toggleFriendResultLike({
    required String uid,
    required String targetUid,
    required String dateKey,
    required bool liked,
    String? resultId,
  }) async {
    if (targetUid.trim().isEmpty || targetUid.trim() == uid) {
      throw const ConnectApiException(
        code: 'self_like_not_allowed',
        message: 'You cannot like your own result.',
        statusCode: 400,
      );
    }
    final data = await _callBackend('toggleResultLike', {
      if (resultId != null && resultId.isNotEmpty) 'resultId': resultId,
      'targetUid': targetUid,
      'dateKey': dateKey,
      'liked': liked,
      if (Firebase.apps.isEmpty && isLocalPreviewActive) 'uid': uid,
    });
    return ResultLikeUpdate.fromJson(data);
  }
}

class MemoraStartAttemptResult {
  final MemoraChallenge challenge;
  final List<MemoraCardItem> cards;
  final MemoraAttemptSnapshot attempt;
  final int serverNowMs;
  final bool isLocalPreview;

  const MemoraStartAttemptResult({
    required this.challenge,
    required this.cards,
    required this.attempt,
    required this.serverNowMs,
    this.isLocalPreview = false,
  });
}

class _MemoraHttpResult {
  final int statusCode;
  final Map<String, dynamic> payload;

  const _MemoraHttpResult(this.statusCode, this.payload);
}

class _LocalMemoraPreviewStats {
  final String uid;
  final String spenteeId;
  final String displayName;
  int? bestTimeMs;
  int completedCount = 0;
  int currentStreak = 0;
  String? lastCompletedDateKey;

  _LocalMemoraPreviewStats({
    required this.uid,
    required this.spenteeId,
    required this.displayName,
  });

  void recordCompletion({required String dateKey, required int elapsedMs}) {
    bestTimeMs = bestTimeMs == null || elapsedMs < bestTimeMs!
        ? elapsedMs
        : bestTimeMs;
    completedCount++;
    final parsed = ConnectSchedule.parseDateKey(dateKey);
    final prevKey = parsed == null
        ? null
        : ConnectSchedule.formatDateKeyFromIst(
            parsed.subtract(const Duration(days: 1)),
          );
    currentStreak =
        (prevKey != null && lastCompletedDateKey == prevKey) ? currentStreak + 1 : 1;
    lastCompletedDateKey = dateKey;
  }
}

class _LocalMemoraPreviewRecord {
  final String uid;
  final String spenteeId;
  final String displayName;
  final MemoraGeneratedBundle bundle;
  int startedAtMs = 0;
  int movesCount = 0;
  List<List<int>> matchedPairs = [];
  bool completed = false;
  int completionTimeMs = 0;

  _LocalMemoraPreviewRecord({
    required this.uid,
    required this.spenteeId,
    required this.displayName,
    required this.bundle,
  });

  Map<String, dynamic> toAttemptJson() => {
        'dateKey': bundle.challenge.dateKey,
        'status': completed
            ? 'completed'
            : (startedAtMs > 0 ? 'in_progress' : 'not_started'),
        'startedAtMs': startedAtMs,
        'completionTimeMs': completionTimeMs,
        'movesCount': movesCount,
        'matchedPairs': matchedPairs,
      };

  Map<String, dynamic> toResultJson({int? bestTimeMs}) => {
        'dateKey': bundle.challenge.dateKey,
        'difficulty': bundle.challenge.difficulty.name,
        'gridLabel': bundle.challenge.gridLabel,
        'matchedPairsCount': bundle.challenge.totalPairs,
        'movesCount': movesCount,
        'completionTimeMs': completionTimeMs,
        'globalRank': 1,
        'totalPlayers': 1,
        'friendsRank': 1,
        'friendsTotal': 1,
        'personalBestMs': bestTimeMs,
        'isLocalPreview': true,
      };
}
