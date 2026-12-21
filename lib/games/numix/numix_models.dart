import '../connect/connect_models.dart';

class NumixQuestion {
  final String id;
  final int index;
  final List<int?> displaySequence;
  final int missingIndex;
  final List<int> options;

  const NumixQuestion({
    required this.id,
    required this.index,
    required this.displaySequence,
    required this.missingIndex,
    required this.options,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'index': index,
        'displaySequence': displaySequence,
        'missingIndex': missingIndex,
        'options': options,
      };

  factory NumixQuestion.fromJson(Map<String, dynamic> json) {
    final seqRaw = (json['displaySequence'] as List? ?? const []);
    final optRaw = (json['options'] as List? ?? const []);
    return NumixQuestion(
      id: (json['id'] ?? '').toString(),
      index: (json['index'] as num?)?.toInt() ?? 0,
      displaySequence:
          seqRaw.map((e) => e == null ? null : (e as num).toInt()).toList(),
      missingIndex: (json['missingIndex'] as num?)?.toInt() ?? 2,
      options: optRaw.map((e) => (e as num).toInt()).toList(),
    );
  }
}

class NumixChallenge {
  final String dateKey;
  final ConnectDifficulty difficulty;
  final int questionCount;
  final int timeLimitSec;
  final int maxLives;
  final List<NumixQuestion> questions;
  final String signatureHash;
  final int opensAtMs;
  final int closesAtMs;

  const NumixChallenge({
    required this.dateKey,
    required this.difficulty,
    required this.questionCount,
    this.timeLimitSec = 0,
    this.maxLives = 3,
    required this.questions,
    this.signatureHash = '',
    this.opensAtMs = 0,
    this.closesAtMs = 0,
  });

  Map<String, dynamic> toJson() => {
        'dateKey': dateKey,
        'difficulty': difficulty.name,
        'questionCount': questionCount,
        'timeLimitSec': timeLimitSec,
        'maxLives': maxLives,
        'questions': questions.map((q) => q.toJson()).toList(),
        'signatureHash': signatureHash,
        'opensAtMs': opensAtMs,
        'closesAtMs': closesAtMs,
      };

  factory NumixChallenge.fromJson(Map<String, dynamic> json) {
    final qRaw = (json['questions'] as List? ?? const []);
    return NumixChallenge(
      dateKey: (json['dateKey'] ?? '').toString(),
      difficulty: ConnectDifficulty.fromString(json['difficulty']?.toString()),
      questionCount: (json['questionCount'] as num?)?.toInt() ?? qRaw.length,
      timeLimitSec: (json['timeLimitSec'] as num?)?.toInt() ?? 0,
      maxLives: (json['maxLives'] as num?)?.toInt() ?? 3,
      questions: qRaw
          .map(
            (e) => NumixQuestion.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
      signatureHash: (json['signatureHash'] ?? '').toString(),
      opensAtMs: (json['opensAtMs'] as num?)?.toInt() ?? 0,
      closesAtMs: (json['closesAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class NumixAnswerFeedback {
  final String questionId;
  final int chosenOption;
  final int correctAnswer;
  final bool isCorrect;

  const NumixAnswerFeedback({
    required this.questionId,
    required this.chosenOption,
    required this.correctAnswer,
    required this.isCorrect,
  });

  factory NumixAnswerFeedback.fromJson(Map<String, dynamic> json) {
    return NumixAnswerFeedback(
      questionId: (json['questionId'] ?? '').toString(),
      chosenOption: (json['chosenOption'] as num?)?.toInt() ?? 0,
      correctAnswer: (json['correctAnswer'] as num?)?.toInt() ?? 0,
      isCorrect: json['isCorrect'] == true,
    );
  }
}

class NumixAttemptSnapshot {
  final String dateKey;
  final String status; // not_started | in_progress | completed | failed
  final int startedAtMs;
  final int completionTimeMs;
  final int currentIndex;
  final int correctCount;
  final int incorrectCount;
  final int livesRemaining;
  final int livesUsed;
  final int maxLives;
  final int questionsAttempted;
  final List<NumixAnswerFeedback> answersGiven;

  const NumixAttemptSnapshot({
    required this.dateKey,
    required this.status,
    this.startedAtMs = 0,
    this.completionTimeMs = 0,
    this.currentIndex = 0,
    this.correctCount = 0,
    this.incorrectCount = 0,
    this.livesRemaining = 3,
    this.livesUsed = 0,
    this.maxLives = 3,
    this.questionsAttempted = 0,
    this.answersGiven = const [],
  });

  bool get isInProgress => status == 'in_progress';
  bool get isFailed => status == 'failed';
  bool get isCompleted => status == 'completed' || status == 'failed';

  factory NumixAttemptSnapshot.fromJson(Map<String, dynamic> json) {
    final rawAns = (json['answersGiven'] as List? ?? const []);
    final parsedAnswers = rawAns
        .map(
          (e) => NumixAnswerFeedback.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList();
    final derivedWrong = parsedAnswers.where((a) => !a.isCorrect).length;
    final maxLives = (json['maxLives'] as num?)?.toInt() ?? 3;
    final livesUsed =
        (json['livesUsed'] as num?)?.toInt() ?? derivedWrong.clamp(0, maxLives);
    final livesRemaining = (json['livesRemaining'] as num?)?.toInt() ??
        (maxLives - livesUsed).clamp(0, maxLives);
    return NumixAttemptSnapshot(
      dateKey: (json['dateKey'] ?? '').toString(),
      status: (json['status'] ?? 'not_started').toString(),
      startedAtMs: (json['startedAtMs'] as num?)?.toInt() ?? 0,
      completionTimeMs: (json['completionTimeMs'] as num?)?.toInt() ?? 0,
      currentIndex: (json['currentIndex'] as num?)?.toInt() ?? 0,
      correctCount: (json['correctCount'] as num?)?.toInt() ?? 0,
      incorrectCount: (json['incorrectCount'] as num?)?.toInt() ?? derivedWrong,
      livesRemaining: livesRemaining,
      livesUsed: livesUsed,
      maxLives: maxLives,
      questionsAttempted:
          (json['questionsAttempted'] as num?)?.toInt() ?? parsedAnswers.length,
      answersGiven: parsedAnswers,
    );
  }
}

class NumixResultSummary {
  final String dateKey;
  final ConnectDifficulty difficulty;
  final String status; // completed | failed
  final int totalQuestions;
  final int questionsAttempted;
  final int correctCount;
  final int incorrectCount;
  final int livesUsed;
  final int maxLives;
  final int accuracyPercent;
  final int completionTimeMs;
  final int? globalRank;
  final int totalPlayers;
  final int? friendsRank;
  final int friendsTotal;
  final int? personalBestMs;
  final bool isLocalPreview;

  const NumixResultSummary({
    required this.dateKey,
    required this.difficulty,
    this.status = 'completed',
    required this.totalQuestions,
    this.questionsAttempted = 0,
    required this.correctCount,
    required this.incorrectCount,
    this.livesUsed = 0,
    this.maxLives = 3,
    required this.accuracyPercent,
    required this.completionTimeMs,
    this.globalRank,
    this.totalPlayers = 0,
    this.friendsRank,
    this.friendsTotal = 0,
    this.personalBestMs,
    this.isLocalPreview = false,
  });

  bool get isFailed => status == 'failed';

  factory NumixResultSummary.fromJson(Map<String, dynamic> json) {
    final totalQ = (json['totalQuestions'] as num?)?.toInt() ?? 6;
    final incorrect = (json['incorrectCount'] as num?)?.toInt() ?? 0;
    final maxLives = (json['maxLives'] as num?)?.toInt() ?? 3;
    final livesUsed =
        (json['livesUsed'] as num?)?.toInt() ?? incorrect.clamp(0, maxLives);
    final rawStatus = (json['status'] ?? '').toString().trim();
    final effectiveStatus =
        rawStatus.isNotEmpty ? rawStatus : (livesUsed >= maxLives ? 'failed' : 'completed');
    return NumixResultSummary(
      dateKey: (json['dateKey'] ?? '').toString(),
      difficulty: ConnectDifficulty.fromString(json['difficulty']?.toString()),
      status: effectiveStatus,
      totalQuestions: totalQ,
      questionsAttempted:
          (json['questionsAttempted'] as num?)?.toInt() ?? totalQ,
      correctCount: (json['correctCount'] as num?)?.toInt() ?? 0,
      incorrectCount: incorrect,
      livesUsed: livesUsed,
      maxLives: maxLives,
      accuracyPercent: (json['accuracyPercent'] as num?)?.toInt() ?? 0,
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

class NumixAnswerSubmitResponse {
  final bool completed;
  final NumixAnswerFeedback? answerFeedback;
  final NumixAttemptSnapshot? attempt;
  final NumixResultSummary? result;
  final int serverNowMs;

  const NumixAnswerSubmitResponse({
    required this.completed,
    this.answerFeedback,
    this.attempt,
    this.result,
    required this.serverNowMs,
  });

  factory NumixAnswerSubmitResponse.fromJson(Map<String, dynamic> json) {
    return NumixAnswerSubmitResponse(
      completed: json['completed'] == true,
      answerFeedback: json['answerFeedback'] is Map
          ? NumixAnswerFeedback.fromJson(
              Map<String, dynamic>.from(json['answerFeedback'] as Map),
            )
          : null,
      attempt: json['attempt'] is Map
          ? NumixAttemptSnapshot.fromJson(
              Map<String, dynamic>.from(json['attempt'] as Map),
            )
          : null,
      result: json['result'] is Map
          ? NumixResultSummary.fromJson(
              Map<String, dynamic>.from(json['result'] as Map),
            )
          : null,
      serverNowMs: (json['serverNowMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

class NumixDailyState {
  final NumixChallenge challenge;
  final ConnectGameProfile profile;
  final NumixAttemptSnapshot attempt;
  final NumixResultSummary? result;
  final int serverNowMs;
  final int nextPublishAtMs;
  final bool isLocalPreview;

  const NumixDailyState({
    required this.challenge,
    required this.profile,
    required this.attempt,
    required this.serverNowMs,
    required this.nextPublishAtMs,
    this.result,
    this.isLocalPreview = false,
  });

  factory NumixDailyState.fromJson(Map<String, dynamic> json) {
    return NumixDailyState(
      challenge: NumixChallenge.fromJson(
        Map<String, dynamic>.from(json['challenge'] as Map),
      ),
      profile: ConnectGameProfile.fromJson(
        Map<String, dynamic>.from(json['profile'] as Map),
      ),
      attempt: NumixAttemptSnapshot.fromJson(
        Map<String, dynamic>.from(json['attempt'] as Map),
      ),
      result: json['result'] is Map
          ? NumixResultSummary.fromJson(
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
