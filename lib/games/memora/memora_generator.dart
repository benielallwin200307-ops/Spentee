import 'dart:convert';
import 'dart:math';
import '../connect/connect_models.dart';
import 'memora_models.dart';

class MemoraGeneratedBundle {
  final MemoraChallenge challenge;
  final List<MemoraCardItem> cards;

  const MemoraGeneratedBundle({
    required this.challenge,
    required this.cards,
  });
}

class MemoraValidationOutcome {
  final bool isValid;
  final String? reason;

  const MemoraValidationOutcome({
    required this.isValid,
    this.reason,
  });
}

class MemoraPuzzleGenerator {
  const MemoraPuzzleGenerator._();

  static MemoraDifficultySpec specForDateKey(
    String dateKey, {
    ConnectDifficulty? difficultyOverride,
  }) {
    if (difficultyOverride != null) {
      return MemoraDifficultySpec.forDifficulty(difficultyOverride);
    }
    final difficulty = ConnectSchedule.difficultyForDateKey(dateKey);
    return MemoraDifficultySpec.forDifficulty(difficulty);
  }

  static MemoraValidationOutcome validateChallenge(
    MemoraDifficultySpec spec,
    List<MemoraCardItem> cards,
  ) {
    final expectedCount = spec.totalPairs * 2;
    if (spec.rows * spec.cols != expectedCount ||
        cards.length != expectedCount) {
      return const MemoraValidationOutcome(
        isValid: false,
        reason: 'Card count does not match Memora grid dimensions.',
      );
    }

    final counts = <int, int>{};
    for (int i = 0; i < cards.length; i++) {
      if (cards[i].index != i) {
        return const MemoraValidationOutcome(
          isValid: false,
          reason: 'Card index alignment is invalid.',
        );
      }
      counts[cards[i].symbolId] = (counts[cards[i].symbolId] ?? 0) + 1;
    }

    if (counts.length != spec.totalPairs) {
      return const MemoraValidationOutcome(
        isValid: false,
        reason: 'Distinct symbol count does not match pair target.',
      );
    }
    for (final cnt in counts.values) {
      if (cnt != 2) {
        return const MemoraValidationOutcome(
          isValid: false,
          reason: 'Every Memora symbol must appear exactly twice.',
        );
      }
    }
    return const MemoraValidationOutcome(isValid: true);
  }

  static MemoraGeneratedBundle generateForDateKey({
    required String dateKey,
    ConnectDifficulty? difficultyOverride,
    int? seedOverride,
  }) {
    final spec = specForDateKey(
      dateKey,
      difficultyOverride: difficultyOverride,
    );
    final seed = seedOverride ?? _stableSeed('memora|$dateKey|${spec.difficulty.name}');
    final rng = Random(seed);

    final symbolPool = List<int>.generate(kMemoraSymbols.length, (i) => i);
    _shuffle(symbolPool, rng);
    final chosenSymbols = symbolPool.take(spec.totalPairs).toList();

    final flatSymbols = <int>[...chosenSymbols, ...chosenSymbols];
    _shuffle(flatSymbols, rng);

    final cards = List<MemoraCardItem>.generate(
      flatSymbols.length,
      (idx) => MemoraCardItem(index: idx, symbolId: flatSymbols[idx]),
    );

    final sigPayload = jsonEncode({
      'd': spec.difficulty.name,
      'c': cards.map((c) => c.symbolId).toList(),
    });
    final sigHash = _stableHexHash(sigPayload);

    final parsed = ConnectSchedule.parseDateKey(dateKey) ?? DateTime.now().toUtc();
    final noonIstUtc = DateTime.utc(
      parsed.year,
      parsed.month,
      parsed.day,
      12,
    ).subtract(ConnectSchedule.istOffset);

    final challenge = MemoraChallenge(
      dateKey: dateKey,
      difficulty: spec.difficulty,
      rows: spec.rows,
      cols: spec.cols,
      totalPairs: spec.totalPairs,
      gridLabel: spec.gridLabel,
      signatureHash: sigHash,
      opensAtMs: noonIstUtc.millisecondsSinceEpoch,
      closesAtMs: noonIstUtc.add(const Duration(hours: 24)).millisecondsSinceEpoch,
    );

    return MemoraGeneratedBundle(challenge: challenge, cards: cards);
  }

  static int _stableSeed(String input) {
    int hash = 0x811c9dc5;
    for (final byte in utf8.encode(input)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0x7FFFFFFF;
    }
    return hash;
  }

  static String _stableHexHash(String input) {
    int h1 = 0x811c9dc5;
    int h2 = 0x9e3779b9;
    int h3 = 0x85ebca6b;
    for (final byte in utf8.encode(input)) {
      h1 = ((h1 ^ byte) * 0x01000193) & 0xFFFFFFFF;
      h2 = ((h2 ^ (byte + 17)) * 0x27d4eb2d) & 0xFFFFFFFF;
      h3 = ((h3 ^ (byte + 53)) * 0x165667b1) & 0xFFFFFFFF;
    }
    return h1.toRadixString(16).padLeft(8, '0') +
        h2.toRadixString(16).padLeft(8, '0') +
        h3.toRadixString(16).padLeft(8, '0');
  }

  static void _shuffle<T>(List<T> items, Random rng) {
    for (int i = items.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final tmp = items[i];
      items[i] = items[j];
      items[j] = tmp;
    }
  }
}
