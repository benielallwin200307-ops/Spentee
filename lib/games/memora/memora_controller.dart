import 'package:flutter/foundation.dart';
import 'memora_models.dart';

enum MemoraTapOutcome {
  ignored,
  firstRevealed,
  matched,
  mismatchPendingReset,
  completed,
}

/// Manages card flips, 2-card reveal limits, mismatch locks, move tracking,
/// and pair completion validation for Spentee Memora.
class MemoraGameController extends ChangeNotifier {
  final List<MemoraCardItem> cards;
  final int totalPairs;

  final Set<int> _matchedCardIndices = {};
  final List<List<int>> _matchedPairsHistory = [];
  final List<int> _revealedIndices = [];
  bool _isMismatchLocked = false;
  int _movesCount = 0;

  MemoraGameController({
    required List<MemoraCardItem> cards,
    required this.totalPairs,
  }) : cards = List.unmodifiable(cards);

  Set<int> get matchedCardIndices => Set.unmodifiable(_matchedCardIndices);
  List<List<int>> get matchedPairsHistory =>
      _matchedPairsHistory.map((p) => List<int>.unmodifiable(p)).toList();
  List<int> get revealedIndices => List.unmodifiable(_revealedIndices);
  bool get isMismatchLocked => _isMismatchLocked;
  int get movesCount => _movesCount;
  int get matchedPairsCount => _matchedPairsHistory.length;
  bool get isCompleted => _matchedPairsHistory.length == totalPairs;

  bool isCardMatched(int index) => _matchedCardIndices.contains(index);

  bool isCardRevealed(int index) =>
      _matchedCardIndices.contains(index) || _revealedIndices.contains(index);

  bool isCardPendingMismatch(int index) =>
      _isMismatchLocked && _revealedIndices.contains(index);

  void restoreFromAttempt({
    required List<List<int>> matchedPairs,
    required int movesCount,
  }) {
    _matchedCardIndices.clear();
    _matchedPairsHistory.clear();
    _revealedIndices.clear();
    _isMismatchLocked = false;

    for (final pair in matchedPairs) {
      if (pair.length != 2) continue;
      final a = pair[0];
      final b = pair[1];
      if (a < 0 ||
          b < 0 ||
          a >= cards.length ||
          b >= cards.length ||
          a == b ||
          _matchedCardIndices.contains(a) ||
          _matchedCardIndices.contains(b)) {
        continue;
      }
      if (cards[a].symbolId == cards[b].symbolId) {
        _matchedCardIndices.add(a);
        _matchedCardIndices.add(b);
        _matchedPairsHistory.add([a, b]);
      }
    }

    _movesCount = movesCount < _matchedPairsHistory.length
        ? _matchedPairsHistory.length
        : movesCount;
    notifyListeners();
  }

  MemoraTapOutcome tapCard(int cardIndex) {
    if (cardIndex < 0 || cardIndex >= cards.length) {
      return MemoraTapOutcome.ignored;
    }
    if (isCompleted ||
        _isMismatchLocked ||
        _matchedCardIndices.contains(cardIndex) ||
        _revealedIndices.contains(cardIndex) ||
        _revealedIndices.length >= 2) {
      return MemoraTapOutcome.ignored;
    }

    _revealedIndices.add(cardIndex);
    if (_revealedIndices.length == 1) {
      notifyListeners();
      return MemoraTapOutcome.firstRevealed;
    }

    _movesCount++;
    final firstIdx = _revealedIndices[0];
    final secondIdx = _revealedIndices[1];
    final isMatch = cards[firstIdx].symbolId == cards[secondIdx].symbolId;

    if (isMatch) {
      _matchedCardIndices.add(firstIdx);
      _matchedCardIndices.add(secondIdx);
      _matchedPairsHistory.add([firstIdx, secondIdx]);
      _revealedIndices.clear();
      notifyListeners();
      return isCompleted
          ? MemoraTapOutcome.completed
          : MemoraTapOutcome.matched;
    }

    _isMismatchLocked = true;
    notifyListeners();
    return MemoraTapOutcome.mismatchPendingReset;
  }

  void resolveMismatch() {
    if (!_isMismatchLocked && _revealedIndices.isEmpty) return;
    _revealedIndices.clear();
    _isMismatchLocked = false;
    notifyListeners();
  }
}
