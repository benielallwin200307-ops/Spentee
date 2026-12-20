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

  final Map<String, Map<String, dynamic>> _memCacheByUid = {};
  final Map<String, _LocalNumixPreviewRecord> _previewRecordsByUid = {};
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
    _localPreviewActive = false;
    testTransport = null;
    testIdTokenProvider = null;
    testStorageDirOverride = null;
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

  String _resolvePreviewUid() {
    if (Firebase.apps.isNotEmpty) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null && uid.isNotEmpty) return uid;
    }
    return 'dev_preview_user';
  }

  _LocalNumixPreviewRecord _ensurePreviewRecord(
    String uid,
    String displayName,
  ) {
    final safeName =
        displayName.trim().isEmpty ? 'Player' : displayName.trim();
    return _previewRecordsByUid.putIfAbsent(uid, () {
      final dateKey = ConnectSchedule.activeDateKeyAt(DateTime.now().toUtc());
      final bundle = NumixPuzzleGenerator.generateForDateKey(dateKey: dateKey);
      return _LocalNumixPreviewRecord(
        uid: uid,
        spenteeId: '0000001',
        displayName: safeName,
        bundle: bundle,
      );
    });
  }

  Future<Map<String, dynamic>> _handleLocalPreviewAction(
    String action,
    Map<String, dynamic> body,
  ) async {
    assert(!kReleaseMode);
    final uid = _resolvePreviewUid();
    final displayName = (body['displayName'] ?? 'Player').toString();
    final rec = _ensurePreviewRecord(uid, displayName);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final dateKey = rec.bundle.challenge.dateKey;
    final nextPublishMs =
        ConnectSchedule.nextPublishUtc(DateTime.now()).millisecondsSinceEpoch;

    switch (action) {
      case 'getDailyState':
        final tutDone = await loadLocalTutorialCompleted(uid);
        return {
          'challenge': rec.bundle.challenge.toJson(),
          'profile': {
            'uid': uid,
            'spenteeId': rec.spenteeId,
            'displayName': rec.displayName,
            'avatarInitial':
                rec.displayName.isNotEmpty ? rec.displayName[0] : 'P',
            'tutorialCompleted': tutDone,
            'bestTimeMs': rec.bestTimeMs,
            'completedCount': rec.completed ? 1 : 0,
            'currentStreak': rec.completed ? 1 : 0,
          },
          'attempt': rec.toAttemptJson(),
          'result': rec.completed ? rec.toResultJson() : null,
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
        final bool timedOut = body['timedOut'] == true;
        final totalQ = rec.bundle.challenge.questions.length;
        Map<String, dynamic>? fb;

        if (!timedOut) {
          final currentQ = rec.bundle.challenge.questions[rec.currentIndex];
          final correctAns = rec.bundle.answers[currentQ.id]!;
          final chosen = (body['chosenOption'] as num).toInt();
          final isCorrect = chosen == correctAns;
          fb = {
            'questionId': currentQ.id,
            'chosenOption': chosen,
            'correctAnswer': correctAns,
            'isCorrect': isCorrect,
          };
          rec.answersGiven.add(fb);
          rec.currentIndex++;
        } else {
          rec.currentIndex = totalQ;
        }

        final correctCount =
            rec.answersGiven.where((a) => a['isCorrect'] == true).length;
        final isDone = timedOut || rec.answersGiven.length >= totalQ;
        if (!isDone) {
          return {
            'completed': false,
            'answerFeedback': fb,
            'attempt': rec.toAttemptJson(),
            'serverNowMs': nowMs,
          };
        }

        final maxMs = rec.bundle.challenge.timeLimitSec * 1000;
        final elapsedMs = (nowMs - rec.startedAtMs).clamp(1000, maxMs);
        rec.completed = true;
        rec.completionTimeMs = elapsedMs;
        rec.accuracyPercent = ((correctCount / totalQ) * 100).round();
        if (rec.accuracyPercent >= 50) {
          rec.bestTimeMs = elapsedMs;
        }

        return {
          'completed': true,
          'answerFeedback': fb,
          'result': rec.toResultJson(),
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
    });
    return NumixAttemptSnapshot.fromJson(
      Map<String, dynamic>.from(data['attempt'] as Map),
    );
  }

  Future<NumixAnswerSubmitResponse> submitAnswer({
    required String displayName,
    required String dateKey,
    String? questionId,
    int? chosenOption,
    bool timedOut = false,
  }) async {
    final data = await _callBackend('submitAnswer', {
      'displayName': displayName,
      'dateKey': dateKey,
      'questionId': ?questionId,
      'chosenOption': ?chosenOption,
      'timedOut': timedOut,
    });
    return NumixAnswerSubmitResponse.fromJson(data);
  }

  Future<ConnectLeaderboardData> getLeaderboards({
    required String uid,
    String? dateKey,
  }) async {
    final data = await _callBackend('getLeaderboards', {
      'dateKey': ?dateKey,
    });
    return ConnectLeaderboardData.fromJson(data, currentUid: uid);
  }
}

class _NumixHttpResult {
  final int statusCode;
  final Map<String, dynamic> payload;
  const _NumixHttpResult(this.statusCode, this.payload);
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
  int? bestTimeMs;
  bool completed = false;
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
    return {
      'dateKey': bundle.challenge.dateKey,
      'status': completed
          ? 'completed'
          : (startedAtMs > 0 ? 'in_progress' : 'not_started'),
      'startedAtMs': startedAtMs,
      'completionTimeMs': completionTimeMs,
      'currentIndex': currentIndex,
      'correctCount': correctCount,
      'incorrectCount': answersGiven.length - correctCount,
      'answersGiven': answersGiven,
    };
  }

  Map<String, dynamic> toResultJson() {
    final total = bundle.challenge.questions.length;
    final correctCount =
        answersGiven.where((a) => a['isCorrect'] == true).length;
    return {
      'dateKey': bundle.challenge.dateKey,
      'difficulty': bundle.challenge.difficulty.name,
      'totalQuestions': total,
      'correctCount': correctCount,
      'incorrectCount': total - correctCount,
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
