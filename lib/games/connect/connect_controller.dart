import 'package:flutter/foundation.dart';
import 'connect_models.dart';

enum ConnectMoveStatus {
  none,
  started,
  extended,
  backtracked,
  pairConnected,
  cleared,
  undone,
  reset,
  invalidBlockedCell,
  invalidDiagonal,
  invalidCollision,
  invalidLockedEndpoint,
  allPairsNeedFullGrid,
  puzzleSolved,
}

class ConnectMoveFeedback {
  final ConnectMoveStatus status;
  final GridPoint? flashCell;
  final String? message;

  const ConnectMoveFeedback({
    this.status = ConnectMoveStatus.none,
    this.flashCell,
    this.message,
  });

  bool get isError =>
      status == ConnectMoveStatus.invalidBlockedCell ||
      status == ConnectMoveStatus.invalidDiagonal ||
      status == ConnectMoveStatus.invalidCollision ||
      status == ConnectMoveStatus.invalidLockedEndpoint ||
      status == ConnectMoveStatus.allPairsNeedFullGrid;
}

/// Interactive state controller for a single Connect puzzle board.
/// Enforces orthogonal movement, obstacle blocking, zero crossings/overlaps,
/// individual path clearing, Undo, Reset (never resetting elapsed timer), and
/// 100% playable-cell win validation.
class ConnectGameController extends ChangeNotifier {
  final ConnectPuzzle puzzle;
  final Map<int, List<GridPoint>> _paths = {};
  final List<Map<int, List<GridPoint>>> _undoStack = [];
  Map<int, List<GridPoint>>? _dragStartSnapshot;

  int? _activeNumber;
  int? _selectedNumber;
  bool _isDragging = false;
  bool _isSolved = false;
  ConnectMoveFeedback _feedback = const ConnectMoveFeedback();

  ConnectGameController({
    required this.puzzle,
    Map<int, List<GridPoint>>? initialPaths,
  }) {
    if (initialPaths != null) {
      _loadSanitizedPaths(initialPaths);
    }
  }

  Map<int, List<GridPoint>> get paths => {
        for (final e in _paths.entries) e.key: List.unmodifiable(e.value),
      };

  int? get activeNumber => _activeNumber;
  int? get selectedNumber => _selectedNumber;
  bool get isDragging => _isDragging;
  bool get isSolved => _isSolved;
  bool get canUndo => _undoStack.isNotEmpty && !_isSolved;
  bool get hasAnyPath => _paths.values.any((p) => p.isNotEmpty);
  ConnectMoveFeedback get feedback => _feedback;

  void _loadSanitizedPaths(Map<int, List<GridPoint>> initial) {
    final usedCells = <GridPoint>{};
    for (final pair in puzzle.pairs) {
      final raw = initial[pair.number];
      if (raw == null || raw.isEmpty) continue;
      if (!pair.containsEndpoint(raw.first)) continue;
      bool valid = true;
      for (int i = 0; i < raw.length; i++) {
        final cell = raw[i];
        if (!puzzle.isInBounds(cell) || puzzle.isObstacle(cell)) {
          valid = false;
          break;
        }
        final epNum = puzzle.endpointNumberAt(cell);
        if (epNum != null && epNum != pair.number) {
          valid = false;
          break;
        }
        if (usedCells.contains(cell)) {
          valid = false;
          break;
        }
        if (i > 0 && !raw[i - 1].isAdjacentTo(cell)) {
          valid = false;
          break;
        }
        if (i > 0 && i < raw.length - 1 && pair.containsEndpoint(cell)) {
          valid = false;
          break;
        }
      }
      if (valid) {
        _paths[pair.number] = List<GridPoint>.from(raw);
        usedCells.addAll(raw);
      }
    }
    _isSolved = validateBoard().isComplete;
  }

  static Map<int, List<GridPoint>> _clonePaths(
    Map<int, List<GridPoint>> source,
  ) {
    return {
      for (final e in source.entries)
        if (e.value.isNotEmpty) e.key: List<GridPoint>.from(e.value),
    };
  }

  bool _pathsEqual(
    Map<int, List<GridPoint>> a,
    Map<int, List<GridPoint>> b,
  ) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      final other = b[entry.key];
      if (other == null || other.length != entry.value.length) return false;
      for (int i = 0; i < other.length; i++) {
        if (other[i] != entry.value[i]) return false;
      }
    }
    return true;
  }

  /// Returns the number owning [point], if any path currently occupies it.
  int? pathOwnerAt(GridPoint point) {
    for (final entry in _paths.entries) {
      if (entry.value.contains(point)) {
        return entry.key;
      }
    }
    return null;
  }

  /// Whether [number]'s path currently connects both endpoints.
  bool isPairConnected(int number) {
    final pair = puzzle.pairForNumber(number);
    final path = _paths[number];
    if (pair == null || path == null || path.length < 2) return false;
    return (path.first == pair.start && path.last == pair.end) ||
        (path.first == pair.end && path.last == pair.start);
  }

  /// Validates the entire board according to all 10 Connect rules.
  ConnectValidationResult validateBoard() {
    final usedCells = <GridPoint>{};
    final completed = <int>{};
    String? failureReason;

    for (final pair in puzzle.pairs) {
      final path = _paths[pair.number];
      if (path == null || path.isEmpty) continue;

      for (int i = 0; i < path.length; i++) {
        final cell = path[i];
        if (!puzzle.isInBounds(cell)) {
          failureReason ??= 'Path goes outside the grid.';
          continue;
        }
        if (puzzle.isObstacle(cell)) {
          failureReason ??= 'Black blocked cells cannot be used.';
          continue;
        }
        final epNum = puzzle.endpointNumberAt(cell);
        if (epNum != null && epNum != pair.number) {
          failureReason ??= 'Paths cannot occupy another number cell.';
          continue;
        }
        if (!usedCells.add(cell)) {
          failureReason ??= 'Paths cannot cross or overlap.';
          continue;
        }
        if (i > 0 && !path[i - 1].isAdjacentTo(cell)) {
          failureReason ??= 'Only horizontal or vertical movement is allowed.';
        }
      }

      final connectsEnds = path.length >= 2 &&
          ((path.first == pair.start && path.last == pair.end) ||
              (path.first == pair.end && path.last == pair.start));
      if (connectsEnds) {
        completed.add(pair.number);
      }
    }

    final totalPlayable = puzzle.playableCellCount;
    final filledPlayable = usedCells.length;
    final allConnected = completed.length == puzzle.pairs.length;
    final allFilled = filledPlayable == totalPlayable;

    if (allConnected && !allFilled) {
      failureReason ??=
          'All numbers are connected, but ${totalPlayable - filledPlayable} empty cells remain.';
    }

    final isComplete =
        failureReason == null && allConnected && allFilled;

    return ConnectValidationResult(
      isComplete: isComplete,
      connectedPairsCount: completed.length,
      totalPairsCount: puzzle.pairs.length,
      filledPlayableCells: filledPlayable,
      totalPlayableCells: totalPlayable,
      completedNumbers: completed,
      failureReason: failureReason,
    );
  }

  /// Starts a drag interaction at grid coordinate [point].
  void startDragAt(GridPoint point) {
    if (_isSolved || !puzzle.isInBounds(point)) return;

    if (puzzle.isObstacle(point)) {
      _feedback = ConnectMoveFeedback(
        status: ConnectMoveStatus.invalidBlockedCell,
        flashCell: point,
        message: 'Black blocked cells cannot be used.',
      );
      notifyListeners();
      return;
    }

    final endpointNum = puzzle.endpointNumberAt(point);
    final ownerNum = pathOwnerAt(point);

    int? targetNumber;
    List<GridPoint>? newInitialPath;

    if (endpointNum != null) {
      targetNumber = endpointNum;
      newInitialPath = [point];
    } else if (ownerNum != null) {
      final existing = _paths[ownerNum]!;
      final idx = existing.indexOf(point);
      if (idx != -1) {
        targetNumber = ownerNum;
        newInitialPath = existing.sublist(0, idx + 1);
      }
    }

    if (targetNumber == null || newInitialPath == null) {
      return;
    }

    _dragStartSnapshot = _clonePaths(_paths);
    _activeNumber = targetNumber;
    _selectedNumber = targetNumber;
    _isDragging = true;
    _paths[targetNumber] = newInitialPath;
    _feedback = const ConnectMoveFeedback(status: ConnectMoveStatus.started);
    notifyListeners();
  }

  /// Extends or backtracks the active drag path to [point].
  /// Supports single orthogonal steps; rejects diagonals, obstacles, and collisions.
  void dragTo(GridPoint point) {
    if (_isSolved || !_isDragging || _activeNumber == null) return;
    if (!puzzle.isInBounds(point)) return;

    final num = _activeNumber!;
    final currentPath = _paths[num];
    if (currentPath == null || currentPath.isEmpty) return;

    final tail = currentPath.last;
    if (tail == point) return;

    // 1. Blocked obstacle rejection
    if (puzzle.isObstacle(point)) {
      _feedback = ConnectMoveFeedback(
        status: ConnectMoveStatus.invalidBlockedCell,
        flashCell: point,
        message: 'Blocked cell: paths cannot pass here.',
      );
      notifyListeners();
      return;
    }

    // 2. Backtracking onto own path earlier cell trims cleanly
    final selfIndex = currentPath.indexOf(point);
    if (selfIndex != -1) {
      // Only allow direct step back onto adjacent earlier node or trimming along path
      if (currentPath[selfIndex].isAdjacentTo(tail) ||
          selfIndex == currentPath.length - 2) {
        _paths[num] = currentPath.sublist(0, selfIndex + 1);
        _feedback = const ConnectMoveFeedback(
          status: ConnectMoveStatus.backtracked,
        );
        notifyListeners();
        return;
      }
      _feedback = ConnectMoveFeedback(
        status: ConnectMoveStatus.invalidCollision,
        flashCell: point,
        message: 'Paths cannot overlap themselves.',
      );
      notifyListeners();
      return;
    }

    // 3. Do not extend past an already-completed pair target endpoint
    final pair = puzzle.pairForNumber(num)!;
    if (currentPath.length >= 2 &&
        ((currentPath.first == pair.start && tail == pair.end) ||
            (currentPath.first == pair.end && tail == pair.start))) {
      return;
    }

    // 4. Strictly horizontal or vertical step check
    if (!tail.isAdjacentTo(point)) {
      _feedback = ConnectMoveFeedback(
        status: ConnectMoveStatus.invalidDiagonal,
        flashCell: point,
        message: 'Move horizontally or vertically only.',
      );
      notifyListeners();
      return;
    }

    // 5. Endpoint belonging to a different number cannot be occupied
    final epNum = puzzle.endpointNumberAt(point);
    if (epNum != null && epNum != num) {
      _feedback = ConnectMoveFeedback(
        status: ConnectMoveStatus.invalidLockedEndpoint,
        flashCell: point,
        message: 'Cannot pass through another number.',
      );
      notifyListeners();
      return;
    }

    // 6. Paths cannot cross or overlap another path
    final otherOwner = pathOwnerAt(point);
    if (otherOwner != null && otherOwner != num) {
      _feedback = ConnectMoveFeedback(
        status: ConnectMoveStatus.invalidCollision,
        flashCell: point,
        message: 'Paths cannot cross or overlap.',
      );
      notifyListeners();
      return;
    }

    // 7. Valid orthogonal extension
    currentPath.add(point);

    final justConnected = pair.containsEndpoint(point) &&
        point != currentPath.first &&
        currentPath.length >= 2;

    if (justConnected) {
      final validation = validateBoard();
      if (validation.isComplete) {
        _commitDragSnapshot();
        _isDragging = false;
        _activeNumber = null;
        _isSolved = true;
        _feedback = const ConnectMoveFeedback(
          status: ConnectMoveStatus.puzzleSolved,
          message: 'Puzzle Complete!',
        );
        notifyListeners();
        return;
      } else if (validation.allPairsConnected && !validation.allPlayableCellsFilled) {
        _feedback = ConnectMoveFeedback(
          status: ConnectMoveStatus.allPairsNeedFullGrid,
          message:
              'Every empty square must be filled (${validation.filledPlayableCells}/${validation.totalPlayableCells}).',
        );
        notifyListeners();
        return;
      }
      _feedback = ConnectMoveFeedback(
        status: ConnectMoveStatus.pairConnected,
        message: 'Pair $num connected!',
      );
      notifyListeners();
      return;
    }

    _feedback = const ConnectMoveFeedback(status: ConnectMoveStatus.extended);
    notifyListeners();
  }

  /// Finishes the active drag gesture and records an Undo snapshot if state changed.
  void endDrag() {
    if (!_isDragging) return;
    _isDragging = false;
    _activeNumber = null;
    _commitDragSnapshot();
    notifyListeners();
  }

  void _commitDragSnapshot() {
    if (_dragStartSnapshot != null && !_pathsEqual(_dragStartSnapshot!, _paths)) {
      _undoStack.add(_dragStartSnapshot!);
    }
    _dragStartSnapshot = null;
  }

  /// Selects a number (e.g. for highlighting or Clear Path) or clears if tapped directly.
  void selectNumber(int? number) {
    _selectedNumber = number;
    notifyListeners();
  }

  /// Clears a single path for [number] cleanly without affecting other paths or the timer.
  bool clearPath(int number) {
    if (_isSolved) return false;
    final current = _paths[number];
    if (current == null || current.isEmpty) return false;
    _undoStack.add(_clonePaths(_paths));
    _paths.remove(number);
    _selectedNumber = number;
    _feedback = ConnectMoveFeedback(
      status: ConnectMoveStatus.cleared,
      message: 'Cleared path $number.',
    );
    notifyListeners();
    return true;
  }

  /// Clears the currently selected path, or the most recently drawn path if none selected.
  bool clearSelectedOrLastPath() {
    if (_selectedNumber != null && (_paths[_selectedNumber!]?.isNotEmpty ?? false)) {
      return clearPath(_selectedNumber!);
    }
    if (_paths.isEmpty) return false;
    return clearPath(_paths.keys.last);
  }

  /// Undoes the previous board change. Never alters or resets the official timer.
  bool undo() {
    if (_isSolved || _undoStack.isEmpty) return false;
    final prev = _undoStack.removeLast();
    _paths
      ..clear()
      ..addAll(_clonePaths(prev));
    _activeNumber = null;
    _isDragging = false;
    _feedback = const ConnectMoveFeedback(status: ConnectMoveStatus.undone);
    notifyListeners();
    return true;
  }

  /// Resets all paths on the board. Never resets the official timer.
  bool resetPuzzle() {
    if (_isSolved || _paths.isEmpty) return false;
    _undoStack.add(_clonePaths(_paths));
    _paths.clear();
    _activeNumber = null;
    _selectedNumber = null;
    _isDragging = false;
    _feedback = const ConnectMoveFeedback(
      status: ConnectMoveStatus.reset,
      message: 'Board reset. Timer continues running.',
    );
    notifyListeners();
    return true;
  }

  void clearFeedback() {
    if (_feedback.status == ConnectMoveStatus.none) return;
    _feedback = const ConnectMoveFeedback();
    notifyListeners();
  }
}
