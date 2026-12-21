import 'dart:convert';
import 'dart:math';
import '../connect/connect_models.dart';
import 'numix_models.dart';

class GeneratedNumixBundle {
  final NumixChallenge challenge;
  final Map<String, int> answers;

  const GeneratedNumixBundle({
    required this.challenge,
    required this.answers,
  });
}

/// Pure-Dart Numix sequence generator & validator used for local dev preview & tutorials.
class NumixPuzzleGenerator {
  NumixPuzzleGenerator._();

  static int timeLimitForDifficulty(ConnectDifficulty d) {
    switch (d) {
      case ConnectDifficulty.easy:
        return 90;
      case ConnectDifficulty.medium:
        return 105;
      case ConnectDifficulty.hard:
        return 120;
      case ConnectDifficulty.expert:
        return 135;
    }
  }

  static NumixQuestion tutorialSampleQuestion() {
    return const NumixQuestion(
      id: 'sample_q1',
      index: 0,
      displaySequence: [2, 4, 6, null, 10],
      missingIndex: 3,
      options: [7, 8, 9, 12],
    );
  }

  static int _stableSeedForDate(String input) {
    int hash = 0x811c9dc5;
    for (final byte in utf8.encode(input)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0x7FFFFFFF;
    }
    return hash;
  }

  static GeneratedNumixBundle generateForDateKey({
    required String dateKey,
    ConnectDifficulty? difficultyOverride,
    int questionCount = 6,
    int? seed,
  }) {
    final difficulty =
        difficultyOverride ?? ConnectSchedule.difficultyForDateKey(dateKey);
    final rng =
        Random(seed ?? _stableSeedForDate('numix|$dateKey|${difficulty.name}'));
    final questions = <NumixQuestion>[];
    final answers = <String, int>{};

    for (int i = 0; i < questionCount; i++) {
      final qPair = _buildQuestion(difficulty, i, rng);
      questions.add(qPair.question);
      answers[qPair.question.id] = qPair.answer;
    }

    final opensIst = ConnectSchedule.parseDateKey(dateKey);
    final opensMs = opensIst == null
        ? 0
        : opensIst
            .add(const Duration(hours: 12))
            .subtract(ConnectSchedule.istOffset)
            .millisecondsSinceEpoch;
    final closesMs =
        opensMs == 0 ? 0 : opensMs + const Duration(hours: 24).inMilliseconds;

    final challenge = NumixChallenge(
      dateKey: dateKey,
      difficulty: difficulty,
      questionCount: questions.length,
      timeLimitSec: 0,
      maxLives: 3,
      questions: questions,
      signatureHash: 'local-numix-$dateKey-${difficulty.name}',
      opensAtMs: opensMs,
      closesAtMs: closesMs,
    );

    return GeneratedNumixBundle(challenge: challenge, answers: answers);
  }

  static bool validateChallenge(
    NumixChallenge challenge,
    Map<String, int> answers,
  ) {
    if (challenge.questions.isEmpty) return false;
    for (final q in challenge.questions) {
      if (q.displaySequence.length != 5) return false;
      if (q.displaySequence.where((v) => v == null).length != 1) return false;
      if (q.options.length != 4 || q.options.toSet().length != 4) return false;
      final ans = answers[q.id];
      if (ans == null || !q.options.contains(ans)) return false;
    }
    return true;
  }

  static ({NumixQuestion question, int answer}) _buildQuestion(
    ConnectDifficulty difficulty,
    int index,
    Random rng,
  ) {
    late List<int> seq;
    late List<int> offsets;

    switch (difficulty) {
      case ConnectDifficulty.easy:
        final isAdd = rng.nextBool();
        final step = 2 + rng.nextInt(9);
        if (isAdd) {
          final start = 1 + rng.nextInt(20);
          seq = [for (int i = 0; i < 5; i++) start + i * step];
        } else {
          final endVal = 2 + rng.nextInt(12);
          seq = [for (int i = 0; i < 5; i++) endVal + (4 - i) * step];
        }
        offsets = [-step, step, -2, 2, -1, 1, 2 * step];
        break;

      case ConnectDifficulty.medium:
        final mode = index % 3;
        if (mode == 0) {
          final ratio = rng.nextBool() ? 2 : 3;
          final start = 1 + rng.nextInt(4);
          seq = [for (int i = 0; i < 5; i++) start * pow(ratio, i).toInt()];
          offsets = [-ratio, ratio, -start, start, 4, -4, 6];
        } else if (mode == 1) {
          final div = rng.nextBool() ? 2 : 3;
          final tail = 2 + rng.nextInt(5);
          seq = [for (int i = 0; i < 5; i++) tail * pow(div, 4 - i).toInt()];
          offsets = [-div, div, -tail, tail, 4, -4, 6];
        } else {
          final start = 1 + rng.nextInt(4);
          final add = 1 + rng.nextInt(4);
          seq = [start];
          for (int i = 1; i < 5; i++) {
            seq.add(seq[i - 1] * 2 + add);
          }
          offsets = [-add, add, -2, 2, -4, 4, 6];
        }
        break;

      case ConnectDifficulty.hard:
        final mode = index % 3;
        if (mode == 0) {
          final start = 2 + rng.nextInt(10);
          final base = 2 + rng.nextInt(4);
          seq = [start];
          for (int i = 1; i < 5; i++) {
            seq.add(seq[i - 1] + i * base);
          }
          offsets = [-base, base, -2 * base, 2 * base, 3, -3, 5];
        } else if (mode == 1) {
          final a = 5 + rng.nextInt(6);
          final b = 1 + rng.nextInt(4);
          final start = 8 + rng.nextInt(15);
          seq = [start];
          for (int i = 1; i < 5; i++) {
            seq.add(i.isOdd ? seq[i - 1] + a : seq[i - 1] - b);
          }
          offsets = [-a, a, -b, b, a - b, -(a - b), 3];
        } else {
          final a = 2 + rng.nextInt(5);
          final b = a + 1 + rng.nextInt(5);
          seq = [a, b];
          for (int i = 2; i < 5; i++) {
            seq.add(seq[i - 1] + seq[i - 2]);
          }
          offsets = [-2, 2, -4, 4, -a, a, -b];
        }
        break;

      case ConnectDifficulty.expert:
        final mode = index % 3;
        if (mode == 0) {
          final base = 1 + rng.nextInt(4);
          final c = 1 + rng.nextInt(6);
          seq = [for (int i = 0; i < 5; i++) (base + i) * (base + i) + c];
          offsets = [-c, c, -2, 2, -4, 4, 5];
        } else if (mode == 1) {
          final shift = 1 + rng.nextInt(2);
          seq = [
            for (int i = 0; i < 5; i++)
              (i + shift) * (i + shift) * (i + shift) + (i + shift),
          ];
          offsets = [-3, 3, -6, 6, -9, 9, 12];
        } else {
          final start = 2 + rng.nextInt(4);
          seq = [start];
          for (int i = 1; i < 5; i++) {
            seq.add(i.isOdd ? seq[i - 1] * 2 + 1 : seq[i - 1] * 2 - 1);
          }
          offsets = [-2, 2, -4, 4, 1, -1, 6];
        }
        break;
    }

    final missingIndex = 1 + rng.nextInt(3); // 1, 2, or 3
    final answer = seq[missingIndex];
    final display = <int?>[
      for (int i = 0; i < 5; i++) i == missingIndex ? null : seq[i],
    ];
    final opts = _buildOptions(answer, offsets, rng);

    return (
      question: NumixQuestion(
        id: 'q${index + 1}',
        index: index,
        displaySequence: display,
        missingIndex: missingIndex,
        options: opts,
      ),
      answer: answer,
    );
  }

  static List<int> _buildOptions(int answer, List<int> offsets, Random rng) {
    final set = <int>{answer};
    final pool = [...offsets]..shuffle(rng);
    for (final d in pool) {
      if (set.length >= 4) break;
      final val = answer + d;
      if (val >= 0 && !set.contains(val)) set.add(val);
    }
    int bump = 1;
    while (set.length < 4) {
      final val = answer + bump;
      if (!set.contains(val)) set.add(val);
      bump++;
    }
    return set.toList()..shuffle(rng);
  }
}
