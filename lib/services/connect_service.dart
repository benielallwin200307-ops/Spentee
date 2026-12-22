import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import '../config/backend_config.dart';
import '../games/connect/connect_controller.dart';
import '../games/connect/connect_generator.dart';
import '../games/connect/connect_models.dart';
import '../utils/storage_directory_resolver.dart';

class ConnectApiException implements Exception {
  final String code;
  final String message;
  final int statusCode;

  const ConnectApiException({
    required this.code,
    required this.message,
    this.statusCode = 500,
  });

  @override
  String toString() => 'ConnectApiException($code): $message';
}

/// Client service mediating authenticated calls to `spenteeConnect` Cloud Function
/// and per-user local tutorial + draft attempt persistence.
class ConnectService {
  ConnectService._();
  static final ConnectService instance = ConnectService._();

  /// Test override for Cloud Function transport (returns decoded `data` payload).
  @visibleForTesting
  Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
    String? idToken,
  )? testTransport;

  /// Test override for Firebase ID token retrieval.
  @visibleForTesting
  Future<String?> Function({bool forceRefresh})? testIdTokenProvider;

  /// Test override for per-user local cache directory.
  @visibleForTesting
  Directory? testStorageDirOverride;

  /// Exposes configured test storage override to sibling game services.
  Directory? get configuredStorageDirOverride => testStorageDirOverride;

  /// Optional test clock override to simulate 11:59 AM / 12:00 PM / 12:01 PM IST rollovers.
  @visibleForTesting
  DateTime Function()? testClock;

  DateTime currentTime() => testClock?.call() ?? DateTime.now();

  DateTime _now() => currentTime();

  final Map<String, Map<String, dynamic>> _memCacheByUid = {};

  /// Development-only local preview state. Strictly impossible in release builds.
  bool _localPreviewActive = false;
  final Map<String, _LocalPreviewUserRecord> _previewRecordsByUid = {};
  final Map<String, _LocalConnectPreviewStats> _previewStatsByUid = {};

  /// Returns true only in non-release builds (`!kReleaseMode`).
  static bool canEnableLocalPreview({bool isRelease = kReleaseMode}) =>
      !isRelease;

  /// True only when running a debug/profile build with local dev preview turned on.
  bool get isLocalPreviewActive => !kReleaseMode && _localPreviewActive;

  /// Safely enables local development preview mode in non-release builds only.
  /// Always enforces Firebase Authentication token availability when Firebase is initialized.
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
          message: 'Sign in with a verified Spentee account to play Connect.',
          statusCode: 401,
        );
      }
    } else if (uid.trim().isEmpty) {
      throw const ConnectApiException(
        code: 'unauthenticated',
        message: 'Sign in with a verified Spentee account to play Connect.',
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
  void resetLocalPreviewForTesting() {
    _localPreviewActive = false;
    _previewRecordsByUid.clear();
    _previewStatsByUid.clear();
    testClock = null;
  }

  @visibleForTesting
  void clearMemoryCacheForTesting() {
    _memCacheByUid.clear();
    _localPreviewActive = false;
    _previewRecordsByUid.clear();
    _previewStatsByUid.clear();
    testClock = null;
  }

  @visibleForTesting
  ConnectAttemptSnapshot? getPreviewAttemptForTesting(
    String uid,
    String dateKey,
  ) {
    final rec = _previewRecordsByUid['${uid}_$dateKey'];
    if (rec == null) return null;
    return ConnectAttemptSnapshot(
      dateKey: rec.puzzle.dateKey,
      status: rec.completed
          ? 'completed'
          : (rec.startedAtMs > 0 ? 'in_progress' : 'not_started'),
      startedAtMs: rec.startedAtMs,
      completionTimeMs: rec.completionTimeMs,
      draftPaths: rec.draftPaths,
    );
  }

  String _safeUidKey(String uid) {
    final cleaned = uid.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    return cleaned.isEmpty ? 'guest' : cleaned;
  }

  Future<File?> _getLocalStateFile(String uid) async {
    final dir = await StorageDirectoryResolver.resolve(
      overrideDir: testStorageDirOverride,
    );
    if (dir == null) return null;
    return File('${dir.path}/spentee_connect_${_safeUidKey(uid)}.json');
  }

  Future<Map<String, dynamic>> _readLocalState(String uid) async {
    final key = _safeUidKey(uid);
    if (_memCacheByUid.containsKey(key)) {
      return Map<String, dynamic>.from(_memCacheByUid[key]!);
    }
    try {
      final dir = testStorageDirOverride;
      final File? file = dir != null
          ? File('${dir.path}/spentee_connect_$key.json')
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
      final dir = testStorageDirOverride;
      final File? file = dir != null
          ? File('${dir.path}/spentee_connect_$key.json')
          : await _getLocalStateFile(uid);
      if (file == null) return;
      file.writeAsStringSync(jsonEncode(state));
    } catch (e) {
      debugPrint('[ConnectService] Local cache write failed: $e');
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

  Future<Map<int, List<GridPoint>>> loadLocalDraftPaths(
    String uid,
    String dateKey,
  ) async {
    final state = await _readLocalState(uid);
    final draftsByDate = state['draftsByDate'];
    if (draftsByDate is Map && draftsByDate[dateKey] is Map) {
      final entry = Map<String, dynamic>.from(draftsByDate[dateKey] as Map);
      return ConnectAttemptSnapshot.decodePaths(entry['draftPaths']);
    }
    if (state['draftDateKey']?.toString() != dateKey) {
      return {};
    }
    return ConnectAttemptSnapshot.decodePaths(state['draftPaths']);
  }

  Future<void> saveLocalDraftPaths(
    String uid,
    String dateKey,
    Map<int, List<GridPoint>> paths,
  ) async {
    final state = await _readLocalState(uid);
    final draftsByDate = state['draftsByDate'] is Map
        ? Map<String, dynamic>.from(state['draftsByDate'] as Map)
        : <String, dynamic>{};
    draftsByDate[dateKey] = {
      'draftPaths': ConnectAttemptSnapshot.encodePaths(paths),
      'draftUpdatedAtMs': _now().millisecondsSinceEpoch,
    };
    state['draftsByDate'] = draftsByDate;
    state['draftDateKey'] = dateKey;
    state['draftPaths'] = ConnectAttemptSnapshot.encodePaths(paths);
    state['draftUpdatedAtMs'] = _now().millisecondsSinceEpoch;
    await _writeLocalState(uid, state);
  }

  Future<void> clearLocalDraftPaths(String uid, String dateKey) async {
    final state = await _readLocalState(uid);
    bool modified = false;
    if (state['draftsByDate'] is Map) {
      final draftsByDate =
          Map<String, dynamic>.from(state['draftsByDate'] as Map);
      if (draftsByDate.remove(dateKey) != null) {
        state['draftsByDate'] = draftsByDate;
        modified = true;
      }
    }
    if (state['draftDateKey']?.toString() == dateKey) {
      state.remove('draftDateKey');
      state.remove('draftPaths');
      state.remove('draftUpdatedAtMs');
      modified = true;
    }
    if (modified) {
      await _writeLocalState(uid, state);
    }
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
    final String? token = await _getIdToken(forceRefresh: false);

    if (testTransport != null) {
      return testTransport!(action, body, token);
    }

    if (token == null || token.trim().isEmpty) {
      debugPrint('[ConnectService] Auth check failed for action=$action: no Firebase ID token');
      throw const ConnectApiException(
        code: 'unauthenticated',
        message: 'Sign in with a verified Spentee account to play Connect.',
        statusCode: 401,
      );
    }

    if (isLocalPreviewActive) {
      return _handleLocalPreviewAction(action, body);
    }

    final url = BackendConfig.resolveConnectUrl();
    if (!BackendConfig.isValidForCurrentBuild(url)) {
      throw const ConnectApiException(
        code: 'invalid_backend',
        message: 'Connect backend URL is invalid for this build.',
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

    debugPrint(
      '[ConnectService] Server response action=$action status=${response.statusCode} error=${response.payload['error']}',
    );
    throw ConnectApiException(
      code: (response.payload['error'] ??
              (response.statusCode == 404
                  ? 'function_not_deployed'
                  : 'server_error'))
          .toString(),
      message: (response.payload['message'] ??
              (response.statusCode == 404
                  ? 'Connect Cloud Function is not deployed yet (HTTP 404).'
                  : 'Unable to reach Spentee Connect server.'))
          .toString(),
      statusCode: response.statusCode,
    );
  }

  Future<_HttpJsonResult> _postJson(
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
          debugPrint(
            '[ConnectService] Non-JSON HTTP ${res.statusCode} response from $url',
          );
          if (res.statusCode == 404) {
            parsed = {
              'error': 'function_not_deployed',
              'message':
                  'Connect Cloud Function is not deployed yet (HTTP 404).',
            };
          } else {
            parsed = {
              'error': 'invalid_response',
              'message':
                  'Unexpected server response (HTTP ${res.statusCode}).',
            };
          }
        }
      }
      return _HttpJsonResult(res.statusCode, parsed);
    } on ConnectApiException {
      rethrow;
    } on SocketException catch (e) {
      debugPrint('[ConnectService] Network socket failure: ${e.message}');
      throw const ConnectApiException(
        code: 'network_error',
        message: 'Check your internet connection and try again.',
        statusCode: 503,
      );
    } on TimeoutException {
      debugPrint('[ConnectService] Request timed out reaching Connect backend');
      throw const ConnectApiException(
        code: 'network_error',
        message: 'Check your internet connection and try again.',
        statusCode: 503,
      );
    } catch (e) {
      debugPrint('[ConnectService] Request error: $e');
      throw const ConnectApiException(
        code: 'network_error',
        message: 'Check your internet connection and try again.',
        statusCode: 503,
      );
    } finally {
      client?.close(force: true);
    }
  }

  // ─── Debug-Only Local Preview State Machine ────────────────────────────────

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

  _LocalConnectPreviewStats _ensurePreviewStats(String uid, String displayName) {
    final safeName =
        displayName.trim().isEmpty ? 'Player' : displayName.trim();
    return _previewStatsByUid.putIfAbsent(
      uid,
      () => _LocalConnectPreviewStats(
        uid: uid,
        spenteeId: '0000001',
        displayName: safeName,
      ),
    );
  }

  _LocalPreviewUserRecord _ensurePreviewRecord(
    String uid,
    String displayName, {
    required String dateKey,
  }) {
    final stats = _ensurePreviewStats(uid, displayName);
    final key = '${uid}_$dateKey';
    return _previewRecordsByUid.putIfAbsent(key, () {
      final bundle = ConnectPuzzleGenerator.generateForDateKey(
        dateKey: dateKey,
      );
      return _LocalPreviewUserRecord(
        uid: uid,
        spenteeId: stats.spenteeId,
        displayName: stats.displayName,
        puzzle: bundle.puzzle,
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
    final targetDateKey =
        useRequestedDateKey && requestedKey.isNotEmpty ? requestedKey : activeDateKey;

    final stats = _ensurePreviewStats(uid, displayName);
    final rec = _ensurePreviewRecord(
      uid,
      displayName,
      dateKey: targetDateKey,
    );
    final dateKey = rec.puzzle.dateKey;
    final nextPublishMs =
        ConnectSchedule.nextPublishUtc(now).millisecondsSinceEpoch;

    switch (action) {
      case 'getDailyState':
        final tutDone = await loadLocalTutorialCompleted(uid);
        return {
          'puzzle': rec.puzzle.toJson(),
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
            'longestStreak': stats.longestStreak,
            'weeklyCompleted': const <String, bool>{},
          },
          'attempt': {
            'dateKey': dateKey,
            'status': rec.completed
                ? 'completed'
                : (rec.startedAtMs > 0 ? 'in_progress' : 'not_started'),
            'startedAtMs': rec.startedAtMs,
            'completionTimeMs': rec.completionTimeMs,
            'draftPaths': ConnectAttemptSnapshot.encodePaths(rec.draftPaths),
          },
          'result': rec.completed ? rec.toResultJson(bestTimeMs: stats.bestTimeMs) : null,
          'serverNowMs': nowMs,
          'nextPublishAtMs': nextPublishMs,
          'pendingFriendRequestsCount': 0,
          'isLocalPreview': true,
        };

      case 'setTutorialCompleted':
        return {'tutorialCompleted': true};

      case 'startAttempt':
        if (rec.completed) {
          throw const ConnectApiException(
            code: 'already_completed',
            message:
                'Local preview attempt completed. Reset preview on leaderboard or exit preview to replay.',
            statusCode: 409,
          );
        }
        final resumed = rec.startedAtMs > 0;
        if (!resumed) {
          rec.startedAtMs = nowMs;
        }
        return {
          'puzzle': rec.puzzle.toJson(),
          'attempt': {
            'dateKey': dateKey,
            'status': 'in_progress',
            'startedAtMs': rec.startedAtMs,
            'completionTimeMs': 0,
            'draftPaths': ConnectAttemptSnapshot.encodePaths(rec.draftPaths),
            'resumed': resumed,
          },
          'serverNowMs': nowMs,
          'isLocalPreview': true,
        };

      case 'saveDraft':
        if (!rec.completed && rec.startedAtMs > 0) {
          rec.draftPaths = ConnectAttemptSnapshot.decodePaths(body['paths']);
        }
        return {'saved': true, 'isLocalPreview': true};

      case 'submitAttempt':
        if (rec.completed) {
          throw const ConnectApiException(
            code: 'already_completed',
            message: 'Preview challenge already completed.',
            statusCode: 409,
          );
        }
        final submittedPaths =
            ConnectAttemptSnapshot.decodePaths(body['paths']);
        final validation = ConnectGameController(
          puzzle: rec.puzzle,
          initialPaths: submittedPaths,
        ).validateBoard();
        if (!validation.isComplete) {
          throw ConnectApiException(
            code: 'invalid_solution',
            message: validation.failureReason ??
                'All pairs must connect and every playable cell must be filled.',
            statusCode: 400,
          );
        }
        final rawElapsed = rec.startedAtMs > 0 ? (nowMs - rec.startedAtMs) : 1000;
        final elapsedMs = rawElapsed < 1000 ? 1000 : rawElapsed;
        rec.completed = true;
        rec.completionTimeMs = elapsedMs;
        rec.draftPaths = submittedPaths;
        stats.recordCompletion(dateKey: dateKey, elapsedMs: elapsedMs);
        return {
          'result': rec.toResultJson(bestTimeMs: stats.bestTimeMs),
          'isLocalPreview': true,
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
                    'difficulty': rec.puzzle.difficulty.name,
                    'gridSize': rec.puzzle.size,
                    'completionTimeMs': rec.completionTimeMs,
                    'globalRank': 1,
                    'totalPlayers': 1,
                  },
                ]
              : const [],
          'isLocalPreview': true,
        };

      case 'listFriends':
        return {
          'friends': const [],
          'incomingRequests': const [],
          'outgoingRequests': const [],
        };

      case 'lookupSpenteeId':
      case 'sendFriendRequest':
      case 'respondFriendRequest':
        throw const ConnectApiException(
          code: 'preview_unsupported',
          message:
              'Friends require live Firebase Cloud Functions deployment.',
          statusCode: 400,
        );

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

  Future<ConnectDailyState> getDailyState({
    required String uid,
    required String displayName,
  }) async {
    final data = await _callBackend('getDailyState', {
      'displayName': displayName,
      if (Firebase.apps.isEmpty && isLocalPreviewActive) 'uid': uid,
    });
    final daily = ConnectDailyState.fromJson(data);
    final localTut = await loadLocalTutorialCompleted(uid);
    final effectiveTutorial = daily.profile.tutorialCompleted || localTut;
    if (daily.profile.tutorialCompleted && !localTut) {
      await saveLocalTutorialCompleted(uid, true);
    }

    // Merge richer local draft if attempt is still in progress on the same dateKey
    var attempt = daily.attempt;
    if (attempt.isInProgress) {
      final localDraft = await loadLocalDraftPaths(uid, daily.puzzle.dateKey);
      if (attempt.draftPaths.isEmpty && localDraft.isNotEmpty) {
        attempt = ConnectAttemptSnapshot(
          dateKey: attempt.dateKey,
          status: attempt.status,
          startedAtMs: attempt.startedAtMs,
          completionTimeMs: attempt.completionTimeMs,
          draftPaths: localDraft,
        );
      }
    } else if (attempt.isCompleted) {
      await clearLocalDraftPaths(uid, daily.puzzle.dateKey);
    }

    return ConnectDailyState(
      puzzle: daily.puzzle,
      profile: ConnectGameProfile(
        uid: daily.profile.uid,
        spenteeId: daily.profile.spenteeId,
        displayName: daily.profile.displayName,
        avatarInitial: daily.profile.avatarInitial,
        tutorialCompleted: effectiveTutorial,
        bestTimeMs: daily.profile.bestTimeMs,
        completedCount: daily.profile.completedCount,
        currentStreak: daily.profile.currentStreak,
        longestStreak: daily.profile.longestStreak,
        weeklyCompleted: daily.profile.weeklyCompleted,
      ),
      attempt: attempt,
      result: daily.result,
      serverNowMs: daily.serverNowMs,
      nextPublishAtMs: daily.nextPublishAtMs,
      pendingFriendRequestsCount: daily.pendingFriendRequestsCount,
      isLocalPreview: daily.isLocalPreview,
    );
  }

  Future<void> markTutorialCompleted({required String uid}) async {
    await saveLocalTutorialCompleted(uid, true);
    try {
      await _callBackend('setTutorialCompleted', {});
    } catch (e) {
      debugPrint('[ConnectService] Tutorial sync deferred: $e');
    }
  }

  Future<ConnectAttemptSnapshot> startAttempt({
    required String uid,
    required String displayName,
  }) async {
    final data = await _callBackend('startAttempt', {
      'displayName': displayName,
      if (Firebase.apps.isEmpty && isLocalPreviewActive) 'uid': uid,
    });
    final attempt = ConnectAttemptSnapshot.fromJson(
      Map<String, dynamic>.from(data['attempt'] as Map),
    );
    if (attempt.isInProgress && attempt.draftPaths.isEmpty) {
      final localDraft = await loadLocalDraftPaths(uid, attempt.dateKey);
      if (localDraft.isNotEmpty) {
        return ConnectAttemptSnapshot(
          dateKey: attempt.dateKey,
          status: attempt.status,
          startedAtMs: attempt.startedAtMs,
          completionTimeMs: attempt.completionTimeMs,
          draftPaths: localDraft,
        );
      }
    }
    return attempt;
  }

  Future<void> saveDraft({
    required String uid,
    required String dateKey,
    required Map<int, List<GridPoint>> paths,
  }) async {
    await saveLocalDraftPaths(uid, dateKey, paths);
    await _callBackend('saveDraft', {
      'dateKey': dateKey,
      'paths': ConnectAttemptSnapshot.encodePaths(paths),
      if (Firebase.apps.isEmpty && isLocalPreviewActive) 'uid': uid,
    });
  }

  Future<ConnectResultSummary> submitAttempt({
    required String uid,
    required String displayName,
    required String dateKey,
    required Map<int, List<GridPoint>> paths,
  }) async {
    final data = await _callBackend('submitAttempt', {
      'displayName': displayName,
      'dateKey': dateKey,
      'paths': ConnectAttemptSnapshot.encodePaths(paths),
      if (Firebase.apps.isEmpty && isLocalPreviewActive) 'uid': uid,
    });
    await clearLocalDraftPaths(uid, dateKey);
    return ConnectResultSummary.fromJson(
      Map<String, dynamic>.from(data['result'] as Map),
    );
  }

  Future<ConnectLeaderboardData> getLeaderboards({
    required String uid,
    String? dateKey,
  }) async {
    final data = await _callBackend('getLeaderboards', {
      'dateKey': ?dateKey,
      if (Firebase.apps.isEmpty && isLocalPreviewActive) 'uid': uid,
    });
    return ConnectLeaderboardData.fromJson(data, currentUid: uid);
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

  Future<Map<String, dynamic>> lookupSpenteeId({
    required String spenteeId,
  }) async {
    return _callBackend('lookupSpenteeId', {
      'spenteeId': spenteeId.trim(),
    });
  }

  Future<void> sendFriendRequest({
    required String displayName,
    required String spenteeId,
  }) async {
    await _callBackend('sendFriendRequest', {
      'displayName': displayName,
      'spenteeId': spenteeId.trim(),
    });
  }

  Future<void> respondFriendRequest({
    required String requestId,
    required bool accept,
  }) async {
    await _callBackend('respondFriendRequest', {
      'requestId': requestId,
      'accept': accept,
    });
  }

  Future<({
    List<ConnectFriendItem> friends,
    List<ConnectFriendRequestItem> incoming,
    List<ConnectFriendRequestItem> outgoing,
  })> listFriendsAndRequests() async {
    final data = await _callBackend('listFriends', {});
    final friends = (data['friends'] as List? ?? const [])
        .map(
          (e) => ConnectFriendItem.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
    final incoming = (data['incomingRequests'] as List? ?? const [])
        .map(
          (e) => ConnectFriendRequestItem.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
    final outgoing = (data['outgoingRequests'] as List? ?? const [])
        .map(
          (e) => ConnectFriendRequestItem.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
    return (friends: friends, incoming: incoming, outgoing: outgoing);
  }
}

class _HttpJsonResult {
  final int statusCode;
  final Map<String, dynamic> payload;
  const _HttpJsonResult(this.statusCode, this.payload);
}

class _LocalConnectPreviewStats {
  final String uid;
  final String spenteeId;
  final String displayName;
  int? bestTimeMs;
  int completedCount = 0;
  int currentStreak = 0;
  int longestStreak = 0;
  String? lastCompletedDateKey;

  _LocalConnectPreviewStats({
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
    if (currentStreak > longestStreak) longestStreak = currentStreak;
    lastCompletedDateKey = dateKey;
  }
}

class _LocalPreviewUserRecord {
  final String uid;
  final String spenteeId;
  final String displayName;
  final ConnectPuzzle puzzle;
  int startedAtMs = 0;
  int completionTimeMs = 0;
  bool completed = false;
  Map<int, List<GridPoint>> draftPaths = {};

  _LocalPreviewUserRecord({
    required this.uid,
    required this.spenteeId,
    required this.displayName,
    required this.puzzle,
  });

  Map<String, dynamic> toResultJson({int? bestTimeMs}) => {
        'dateKey': puzzle.dateKey,
        'difficulty': puzzle.difficulty.name,
        'gridSize': puzzle.size,
        'completionTimeMs': completionTimeMs,
        'globalRank': null,
        'totalPlayers': 0,
        'friendsRank': null,
        'friendsTotal': 0,
        'personalBestMs': bestTimeMs,
        'isLocalPreview': true,
      };
}
