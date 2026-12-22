import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import '../config/backend_config.dart';
import '../games/connect/connect_models.dart';
import '../games/numix/numix_generator.dart';
import '../games/numix/numix_models.dart';
import '../utils/storage_directory_resolver.dart';
import 'connect_service.dart';

/// Client service for Spentee Numix daily challenges, strictly independent of Connect
/// and Memora state, with guarded debug-only local preview support (`!kReleaseMode`).
class NumixService {
  NumixService._();
  static final NumixService instance = NumixService._();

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
  final Map<String, _LocalNumixPreviewRecord> _previewRecordsByUid = {};
  final Map<String, _LocalNumixPreviewStats> _previewStatsByUid = {};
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
          message: 'Sign in with a verified Spentee account to play Numix.',
          statusCode: 401,
        );
      }
    } else if (uid.trim().isEmpty) {
      throw const ConnectApiException(
        code: 'unauthenticated',
        message: 'Sign in with a verified Spentee account to play Numix.',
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
  NumixAttemptSnapshot? getPreviewAttemptForTesting(
    String uid,
    String dateKey,
  ) {
    final rec = _previewRecordsByUid['${uid}_$dateKey'];
    if (rec == null) return null;
    return NumixAttemptSnapshot.fromJson(rec.toAttemptJson());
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
    return File('${dir.path}/spentee_numix_${_safeUidKey(uid)}.json');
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
          ? File('${dir.path}/spentee_numix_$key.json')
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
          ? File('${dir.path}/spentee_numix_$key.json')
          : await _getLocalStateFile(uid);
      if (file == null) return;
      file.writeAsStringSync(jsonEncode(state));
    } catch (e) {
      debugPrint('[NumixService] Local cache write failed: $e');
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
        message: 'Sign in with a verified Spentee account to play Numix.',
        statusCode: 401,
      );
    }

    if (isLocalPreviewActive) {
      return _handleLocalPreviewAction(action, body);
    }

    final url = BackendConfig.resolveNumixUrl();
    if (!BackendConfig.isValidForCurrentBuild(url)) {
      throw const ConnectApiException(
        code: 'invalid_backend',
        message: 'Numix backend URL is invalid for this build.',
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
                  ? 'Numix Cloud Function is not deployed yet (HTTP 404).'
                  : 'Unable to reach Spentee Numix server.'))
          .toString(),
      statusCode: response.statusCode,
    );
  }

  Future<_NumixHttpResult> _postJson(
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
                  'Numix Cloud Function is not deployed yet (HTTP 404).',
            };
          } else {
            parsed = {
              'error': 'invalid_response',
              'message': 'Unexpected server response (HTTP ${res.statusCode}).',
            };
          }
        }
      }
      return _NumixHttpResult(res.statusCode, parsed);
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

  _LocalNumixPreviewStats _ensurePreviewStats(String uid, String displayName) {
    final safeName =
        displayName.trim().isEmpty ? 'Player' : displayName.trim();
    return _previewStatsByUid.putIfAbsent(
      uid,
      () => _LocalNumixPreviewStats(
        uid: uid,
        spenteeId: '0000001',
        displayName: safeName,
      ),
    );
  }

  _LocalNumixPreviewRecord _ensurePreviewRecord(
    String uid,
    String displayName, {
    required String dateKey,
  }) {
    final stats = _ensurePreviewStats(uid, displayName);
    final key = '${uid}_$dateKey';
    return _previewRecordsByUid.putIfAbsent(key, () {
      final bundle = NumixPuzzleGenerator.generateForDateKey(dateKey: dateKey);
      return _LocalNumixPreviewRecord(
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
    final useRequestedDateKey =
        action == 'submitAnswer' || action == 'getLeaderboards';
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
        return {
          'challenge': rec.bundle.challenge.toJson(),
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
            message: 'Preview Numix attempt already completed.',
            statusCode: 409,
          );
        }
        final resumed = rec.startedAtMs > 0;
        if (!resumed) {
          rec.startedAtMs = nowMs;
        }
        return {
          'challenge': rec.bundle.challenge.toJson(),
          'attempt': {...rec.toAttemptJson(), 'resumed': resumed},
          'serverNowMs': nowMs,
          'isLocalPreview': true,
        };

      case 'submitAnswer':
        if (rec.completed) {
          throw const ConnectApiException(
            code: 'already_completed',
            message: 'Preview Numix challenge already completed.',
            statusCode: 409,
          );
        }
        if (body['timedOut'] == true) {
          throw const ConnectApiException(
            code: 'timeout_not_supported',
            message: 'Numix has no time limit.',
            statusCode: 400,
          );
        }
        final totalQ = rec.bundle.challenge.questions.length;
        final existingWrong =
            rec.answersGiven.where((a) => a['isCorrect'] != true).length;
        if (existingWrong >= 3) {
          throw const ConnectApiException(
            code: 'no_lives_remaining',
            message: 'All 3 lives have been used.',
            statusCode: 409,
          );
        }

        final currentQ = rec.bundle.challenge.questions[rec.currentIndex];
        final reqQid = (body['questionId'] ?? '').toString();
        if (reqQid.isNotEmpty && reqQid != currentQ.id) {
          throw const ConnectApiException(
            code: 'invalid_question_order',
            message: 'Question out of sync.',
            statusCode: 400,
          );
        }
        final correctAns = rec.bundle.answers[currentQ.id]!;
        final chosen = (body['chosenOption'] as num).toInt();
        final isCorrect = chosen == correctAns;
        final fb = <String, dynamic>{
          'questionId': currentQ.id,
          'chosenOption': chosen,
          'correctAnswer': correctAns,
          'isCorrect': isCorrect,
        };
        rec.answersGiven.add(fb);
        rec.currentIndex = rec.answersGiven.length;

        final correctCount =
            rec.answersGiven.where((a) => a['isCorrect'] == true).length;
        final wrongCount = rec.answersGiven.length - correctCount;
        final livesUsed = wrongCount.clamp(0, 3);
        final livesRemaining = (3 - livesUsed).clamp(0, 3);
        final hasFailed = livesRemaining <= 0;
        final isDone = hasFailed || rec.answersGiven.length >= totalQ;
        if (!isDone) {
          return {
            'completed': false,
            'answerFeedback': fb,
            'attempt': rec.toAttemptJson(),
            'serverNowMs': nowMs,
          };
        }

        final rawElapsed = nowMs - rec.startedAtMs;
        final elapsedMs = rawElapsed < 1000 ? 1000 : rawElapsed;
        rec.completed = true;
        rec.failed = hasFailed;
        rec.completionTimeMs = elapsedMs;
        rec.accuracyPercent = ((correctCount / totalQ) * 100).round();
        if (!hasFailed) {
          stats.recordCompletion(
            dateKey: dateKey,
            elapsedMs: elapsedMs,
            accuracyPercent: rec.accuracyPercent,
          );
        }

        return {
          'completed': true,
          'answerFeedback': fb,
          'result': rec.toResultJson(bestTimeMs: stats.bestTimeMs),
          'serverNowMs': nowMs,
        };

      case 'getLeaderboards':
        final previewCorrect =
            rec.answersGiven.where((a) => a['isCorrect'] == true).length;
        final previewTotal = rec.bundle.challenge.questionCount;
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
            'correctCount': previewCorrect,
            'totalQuestions': previewTotal,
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
                    'gridSize': rec.bundle.challenge.questionCount,
                    'completionTimeMs': rec.completionTimeMs,
                    'correctCount': previewCorrect,
                    'totalQuestions': previewTotal,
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

  Future<NumixDailyState> getDailyState({
    required String uid,
    required String displayName,
  }) async {
    final data = await _callBackend('getDailyState', {
      'displayName': displayName,
      if (Firebase.apps.isEmpty && isLocalPreviewActive) 'uid': uid,
    });
    final daily = NumixDailyState.fromJson(data);
    final localTut = await loadLocalTutorialCompleted(uid);
    final effectiveTut = daily.profile.tutorialCompleted || localTut;
    if (daily.profile.tutorialCompleted && !localTut) {
      await saveLocalTutorialCompleted(uid, true);
    }

    return NumixDailyState(
      challenge: daily.challenge,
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
      debugPrint('[NumixService] Tutorial sync deferred: $e');
    }
  }

  Future<NumixAttemptSnapshot> startAttempt({
    required String uid,
    required String displayName,
  }) async {
    final data = await _callBackend('startAttempt', {
      'displayName': displayName,
      if (Firebase.apps.isEmpty && isLocalPreviewActive) 'uid': uid,
    });
    return NumixAttemptSnapshot.fromJson(
      Map<String, dynamic>.from(data['attempt'] as Map),
    );
  }

  Future<NumixAnswerSubmitResponse> submitAnswer({
    required String displayName,
    required String dateKey,
    required String questionId,
    required int chosenOption,
  }) async {
    final fallbackUid =
        _previewStatsByUid.length == 1 ? _previewStatsByUid.keys.first : null;
    final data = await _callBackend('submitAnswer', {
      'displayName': displayName,
      'dateKey': dateKey,
      'questionId': questionId,
      'chosenOption': chosenOption,
      if (Firebase.apps.isEmpty && isLocalPreviewActive && fallbackUid != null)
        'uid': fallbackUid,
    });
    return NumixAnswerSubmitResponse.fromJson(data);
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
}

class _NumixHttpResult {
  final int statusCode;
  final Map<String, dynamic> payload;
  const _NumixHttpResult(this.statusCode, this.payload);
}

class _LocalNumixPreviewStats {
  final String uid;
  final String spenteeId;
  final String displayName;
  int? bestTimeMs;
  int completedCount = 0;
  int currentStreak = 0;
  String? lastCompletedDateKey;

  _LocalNumixPreviewStats({
    required this.uid,
    required this.spenteeId,
    required this.displayName,
  });

  void recordCompletion({
    required String dateKey,
    required int elapsedMs,
    required int accuracyPercent,
  }) {
    if (accuracyPercent >= 50) {
      bestTimeMs = bestTimeMs == null || elapsedMs < bestTimeMs!
          ? elapsedMs
          : bestTimeMs;
    }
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

class _LocalNumixPreviewRecord {
  final String uid;
  final String spenteeId;
  final String displayName;
  final GeneratedNumixBundle bundle;
  int startedAtMs = 0;
  int currentIndex = 0;
  int completionTimeMs = 0;
  int accuracyPercent = 0;
  bool completed = false;
  bool failed = false;
  final List<Map<String, dynamic>> answersGiven = [];

  _LocalNumixPreviewRecord({
    required this.uid,
    required this.spenteeId,
    required this.displayName,
    required this.bundle,
  });

  Map<String, dynamic> toAttemptJson() {
    final correctCount =
        answersGiven.where((a) => a['isCorrect'] == true).length;
    final wrongCount = answersGiven.length - correctCount;
    final livesUsed = wrongCount.clamp(0, 3);
    final livesRemaining = (3 - livesUsed).clamp(0, 3);
    return {
      'dateKey': bundle.challenge.dateKey,
      'status': completed
          ? (failed ? 'failed' : 'completed')
          : (startedAtMs > 0 ? 'in_progress' : 'not_started'),
      'startedAtMs': startedAtMs,
      'completionTimeMs': completionTimeMs,
      'currentIndex': currentIndex,
      'correctCount': correctCount,
      'incorrectCount': wrongCount,
      'livesUsed': livesUsed,
      'livesRemaining': livesRemaining,
      'maxLives': 3,
      'questionsAttempted': answersGiven.length,
      'answersGiven': answersGiven,
    };
  }

  Map<String, dynamic> toResultJson({int? bestTimeMs}) {
    final total = bundle.challenge.questions.length;
    final correctCount =
        answersGiven.where((a) => a['isCorrect'] == true).length;
    final wrongCount = answersGiven.length - correctCount;
    final livesUsed = wrongCount.clamp(0, 3);
    return {
      'dateKey': bundle.challenge.dateKey,
      'difficulty': bundle.challenge.difficulty.name,
      'status': failed ? 'failed' : 'completed',
      'totalQuestions': total,
      'questionsAttempted': answersGiven.length,
      'correctCount': correctCount,
      'incorrectCount': wrongCount,
      'livesUsed': livesUsed,
      'maxLives': 3,
      'accuracyPercent': accuracyPercent,
      'completionTimeMs': completionTimeMs,
      'globalRank': null,
      'totalPlayers': 0,
      'friendsRank': null,
      'friendsTotal': 0,
      'personalBestMs': bestTimeMs,
      'isLocalPreview': true,
    };
  }
}
