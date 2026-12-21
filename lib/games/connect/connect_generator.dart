import 'dart:convert';
import 'dart:math';
import 'connect_models.dart';

class GeneratedConnectBundle {
  final ConnectPuzzle puzzle;
  final Map<int, List<GridPoint>> solution;
  final int totalBends;
  final bool isBackup;

  const GeneratedConnectBundle({
    required this.puzzle,
    required this.solution,
    required this.totalBends,
    this.isBackup = false,
  });
}

/// Pure-Dart constraint & backtracking generator + strict validator for Spentee Connect.
class ConnectPuzzleGenerator {
  ConnectPuzzleGenerator._();

  static const List<GridPoint> _dirs = [
    GridPoint(-1, 0),
    GridPoint(1, 0),
    GridPoint(0, -1),
    GridPoint(0, 1),
  ];

  /// Sample puzzle shown in the first-time "How to Play" screen & info bottom sheet.
  static ConnectPuzzle tutorialSamplePuzzle() {
    return ConnectPuzzle(
      dateKey: 'tutorial-sample',
      size: 4,
      difficulty: ConnectDifficulty.easy,
      obstacles: const [GridPoint(1, 2)],
      pairs: const [
        NumberPairEndpoint(
          number: 1,
          start: GridPoint(0, 0),
          end: GridPoint(2, 1),
        ),
        NumberPairEndpoint(
          number: 2,
          start: GridPoint(0, 3),
          end: GridPoint(3, 2),
        ),
        NumberPairEndpoint(
          number: 3,
          start: GridPoint(1, 0),
          end: GridPoint(3, 0),
        ),
      ],
      signatureHash: 'tutorial-sample-v1',
    );
  }

  /// Computes a canonical signature string preventing duplicate puzzle layouts.
  static String computeSignatureHash({
    required int size,
    required List<GridPoint> obstacles,
    required List<NumberPairEndpoint> pairs,
  }) {
    final sortedObs = [...obstacles]
      ..sort((a, b) => a.row != b.row ? a.row.compareTo(b.row) : a.col.compareTo(b.col));
    final normalizedPairs = pairs.map((p) {
      final firstFirst = p.start.row < p.end.row ||
          (p.start.row == p.end.row && p.start.col <= p.end.col);
      final a = firstFirst ? p.start : p.end;
      final b = firstFirst ? p.end : p.start;
      return '${a.row},${a.col}-${b.row},${b.col}';
    }).toList()
      ..sort();

    final canonical = jsonEncode({
      's': size,
      'o': sortedObs.map((e) => '${e.row},${e.col}').toList(),
      'p': normalizedPairs,
    });
    // Deterministic FNV-1a 64-bit style hex fingerprint without extra crypto dependencies
    int h1 = 0x811c9dc5;
    int h2 = 0x9e3779b9;
    for (int i = 0; i < canonical.length; i++) {
      final c = canonical.codeUnitAt(i);
      h1 ^= c;
      h1 = (h1 * 0x01000193) & 0xFFFFFFFF;
      h2 ^= (c + i);
      h2 = (h2 * 0x85ebca6b) & 0xFFFFFFFF;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  }

  static int _stableSeedForDate(String input) {
    int hash = 0x811c9dc5;
    for (final byte in utf8.encode(input)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0x7FFFFFFF;
    }
    return hash;
  }

  /// Generates a validated puzzle calibrated to [difficulty] (or weekday schedule for [dateKey]).
  static GeneratedConnectBundle generateForDateKey({
    required String dateKey,
    ConnectDifficulty? difficultyOverride,
    Set<String> usedSignatures = const {},
    int? seed,
  }) {
    final difficulty =
        difficultyOverride ?? ConnectSchedule.difficultyForDateKey(dateKey);
    final rng = Random(seed ?? _stableSeedForDate('connect|$dateKey|${difficulty.name}'));

    for (int attempt = 0; attempt < 80; attempt++) {
      final candidate = _tryGenerateCandidate(
        dateKey: dateKey,
        difficulty: difficulty,
        rng: rng,
      );
      if (candidate == null) continue;
      if (usedSignatures.contains(candidate.puzzle.signatureHash)) continue;
      if (validatePuzzleAndSolution(candidate.puzzle, candidate.solution)) {
        return candidate;
      }
    }

    return backupPuzzleForDateKey(
      dateKey: dateKey,
      difficultyOverride: difficulty,
      usedSignatures: usedSignatures,
    );
  }

  /// Pre-validated deterministic fallback puzzle when random attempts exhaust retries.
  static GeneratedConnectBundle backupPuzzleForDateKey({
    required String dateKey,
    ConnectDifficulty? difficultyOverride,
    Set<String> usedSignatures = const {},
  }) {
    final difficulty =
        difficultyOverride ?? ConnectSchedule.difficultyForDateKey(dateKey);

    for (int salt = 0; salt < 20; salt++) {
      final bundle = _deterministicSnakePartition(
        dateKey: dateKey,
        difficulty: difficulty,
        seed: 7919 + salt * 131 + difficulty.index * 997,
      );
      if (bundle != null &&
          !usedSignatures.contains(bundle.puzzle.signatureHash) &&
          validatePuzzleAndSolution(bundle.puzzle, bundle.solution)) {
        return GeneratedConnectBundle(
          puzzle: bundle.puzzle,
          solution: bundle.solution,
          totalBends: bundle.totalBends,
          isBackup: true,
        );
      }
    }

    // Guaranteed valid minimal fallback for any difficulty
    final fallback = _deterministicSnakePartition(
      dateKey: dateKey,
      difficulty: difficulty,
      seed: 101,
      minBendsOverride: 0,
      obstacleOverride: 0,
    )!;
    return GeneratedConnectBundle(
      puzzle: fallback.puzzle,
      solution: fallback.solution,
      totalBends: fallback.totalBends,
      isBackup: true,
    );
  }

  /// Validates every structural and gameplay invariant of a generated puzzle & solution.
  static bool validatePuzzleAndSolution(
    ConnectPuzzle puzzle,
    Map<int, List<GridPoint>> solution,
  ) {
    final size = puzzle.size;
    if (size < 4 || size > 8) return false;
    if (puzzle.pairs.length < 3) return false;

    final obstacleSet = puzzle.obstacles.toSet();
    if (obstacleSet.length != puzzle.obstacles.length) return false;
    for (final obs in obstacleSet) {
      if (!puzzle.isInBounds(obs)) return false;
      if (puzzle.endpointNumberAt(obs) != null) return false;
    }

    final seenNumbers = <int>{};
    final usedCells = <GridPoint>{};

    for (final pair in puzzle.pairs) {
      if (!seenNumbers.add(pair.number)) return false;
      if (!puzzle.isInBounds(pair.start) || !puzzle.isInBounds(pair.end)) {
        return false;
      }
      if (pair.start == pair.end) return false;

      final path = solution[pair.number];
      if (path == null || path.length < 3) return false;
      final matchesEnds =
          (path.first == pair.start && path.last == pair.end) ||
              (path.first == pair.end && path.last == pair.start);
      if (!matchesEnds) return false;

      for (int i = 0; i < path.length; i++) {
        final cell = path[i];
        if (!puzzle.isInBounds(cell) || obstacleSet.contains(cell)) {
          return false;
        }
        if (!usedCells.add(cell)) return false;
        if (i > 0 && !path[i - 1].isAdjacentTo(cell)) return false;
      }
    }

    if (solution.length != puzzle.pairs.length) return false;
    if (usedCells.length != puzzle.playableCellCount) return false;
    return true;
  }

  static GeneratedConnectBundle? _tryGenerateCandidate({
    required String dateKey,
    required ConnectDifficulty difficulty,
    required Random rng,
  }) {
    final size = difficulty.gridSize;
    final obstacleTarget = difficulty.minObstacles +
        rng.nextInt(difficulty.maxObstacles - difficulty.minObstacles + 1);
    final obstacles = _pickValidObstacles(size, obstacleTarget, rng);
    if (obstacles == null) return null;

    final obstacleSet = obstacles.toSet();
    final playableCount = size * size - obstacleSet.length;
    final pairTarget = difficulty.minPairs +
        rng.nextInt(difficulty.maxPairs - difficulty.minPairs + 1);

    // Build partitioned paths via randomized Warnsdorff + backtracking
    final paths = _partitionPlayableGrid(
      size: size,
      obstacles: obstacleSet,
      playableCount: playableCount,
      pairCount: pairTarget,
      rng: rng,
    );
    if (paths == null || paths.length < difficulty.minPairs) {
      return null;
    }

    final totalBends = _countTotalBends(paths);
    if (totalBends < difficulty.minTotalBends) {
      return null;
    }

    return _buildBundle(
      dateKey: dateKey,
      size: size,
      difficulty: difficulty,
      obstacles: obstacles,
      rawPaths: paths,
      totalBends: totalBends,
      rng: rng,
    );
  }

  static GeneratedConnectBundle? _deterministicSnakePartition({
    required String dateKey,
    required ConnectDifficulty difficulty,
    required int seed,
    int? minBendsOverride,
    int? obstacleOverride,
  }) {
    final rng = Random(seed);
    final size = difficulty.gridSize;
    final obsCount = obstacleOverride ?? difficulty.minObstacles;
    final obstacles = _pickValidObstacles(size, obsCount, rng) ?? const <GridPoint>[];
    final obstacleSet = obstacles.toSet();
    final playableCount = size * size - obstacleSet.length;

    // Build full Hamiltonian walk over playable cells using Warnsdorff backtracking
    final hamiltonian = _findHamiltonianPath(size, obstacleSet, rng);
    if (hamiltonian == null || hamiltonian.length != playableCount) {
      return null;
    }

    final pairCount = difficulty.minPairs.clamp(3, playableCount ~/ 3);
    final baseLen = playableCount ~/ pairCount;
    final rem = playableCount % pairCount;
    final rawPaths = <List<GridPoint>>[];
    int cursor = 0;
    for (int i = 0; i < pairCount; i++) {
      final take = baseLen + (i < rem ? 1 : 0);
      rawPaths.add(hamiltonian.sublist(cursor, cursor + take));
      cursor += take;
    }

    final totalBends = _countTotalBends(rawPaths);
    final minBends = minBendsOverride ?? (difficulty.minTotalBends ~/ 2);
    if (totalBends < minBends) return null;

    return _buildBundle(
      dateKey: dateKey,
      size: size,
      difficulty: difficulty,
      obstacles: obstacles,
      rawPaths: rawPaths,
      totalBends: totalBends,
      rng: rng,
    );
  }

  static GeneratedConnectBundle _buildBundle({
    required String dateKey,
    required int size,
    required ConnectDifficulty difficulty,
    required List<GridPoint> obstacles,
    required List<List<GridPoint>> rawPaths,
    required int totalBends,
    required Random rng,
  }) {
    final indices = List<int>.generate(rawPaths.length, (i) => i)..shuffle(rng);
    final pairs = <NumberPairEndpoint>[];
    final solution = <int, List<GridPoint>>{};

    for (int i = 0; i < indices.length; i++) {
      final number = i + 1;
      final path = rawPaths[indices[i]];
      final ordered = rng.nextBool() ? path : path.reversed.toList();
      pairs.add(
        NumberPairEndpoint(
          number: number,
          start: ordered.first,
          end: ordered.last,
        ),
      );
      solution[number] = List<GridPoint>.from(ordered);
    }

    final sig = computeSignatureHash(
      size: size,
      obstacles: obstacles,
      pairs: pairs,
    );
    final opensIst = ConnectSchedule.parseDateKey(dateKey);
    final opensMs = opensIst == null
        ? 0
        : opensIst
            .add(const Duration(hours: 12))
            .subtract(ConnectSchedule.istOffset)
            .millisecondsSinceEpoch;
    final closesMs = opensMs == 0 ? 0 : opensMs + const Duration(hours: 24).inMilliseconds;

    final puzzle = ConnectPuzzle(
      dateKey: dateKey,
      size: size,
      difficulty: difficulty,
      obstacles: obstacles,
      pairs: pairs,
      signatureHash: sig,
      opensAtMs: opensMs,
      closesAtMs: closesMs,
    );
    return GeneratedConnectBundle(
      puzzle: puzzle,
      solution: solution,
      totalBends: totalBends,
    );
  }

  static List<GridPoint>? _pickValidObstacles(
    int size,
    int count,
    Random rng,
  ) {
    if (count <= 0) return const [];
    final allCells = <GridPoint>[
      for (int r = 0; r < size; r++)
        for (int c = 0; c < size; c++) GridPoint(r, c),
    ];

    for (int tries = 0; tries < 40; tries++) {
      final candidatePool = List<GridPoint>.from(allCells)..shuffle(rng);
      final chosen = candidatePool.take(count).toList();
      final obsSet = chosen.toSet();
      if (_isPlayableGraphHealthy(size, obsSet)) {
        return chosen;
      }
    }
    return null;
  }

  static bool _isPlayableGraphHealthy(int size, Set<GridPoint> obstacles) {
    final playable = <GridPoint>[];
    for (int r = 0; r < size; r++) {
      for (int c = 0; c < size; c++) {
        final p = GridPoint(r, c);
        if (!obstacles.contains(p)) playable.add(p);
      }
    }
    if (playable.isEmpty) return false;

    // BFS connectivity check
    final visited = <GridPoint>{playable.first};
    final queue = <GridPoint>[playable.first];
    int degreeOneCount = 0;

    while (queue.isNotEmpty) {
      final cur = queue.removeAt(0);
      int deg = 0;
      for (final d in _dirs) {
        final next = GridPoint(cur.row + d.row, cur.col + d.col);
        if (next.row >= 0 &&
            next.row < size &&
            next.col >= 0 &&
            next.col < size &&
            !obstacles.contains(next)) {
          deg++;
          if (visited.add(next)) {
            queue.add(next);
          }
        }
      }
      if (deg == 0) return false;
      if (deg == 1) degreeOneCount++;
    }

    return visited.length == playable.length && degreeOneCount <= 4;
  }

  static List<List<GridPoint>>? _partitionPlayableGrid({
    required int size,
    required Set<GridPoint> obstacles,
    required int playableCount,
    required int pairCount,
    required Random rng,
  }) {
    final visited = Set<GridPoint>.from(obstacles);
    final paths = <List<GridPoint>>[];
    int expansions = 0;
    const maxExpansions = 1500;

    List<GridPoint> unvisitedNeighbors(GridPoint p) {
      final list = <GridPoint>[];
      for (final d in _dirs) {
        final nr = p.row + d.row;
        final nc = p.col + d.col;
        if (nr >= 0 && nr < size && nc >= 0 && nc < size) {
          final np = GridPoint(nr, nc);
          if (!visited.contains(np)) list.add(np);
        }
      }
      return list;
    }

    GridPoint? pickNextStartCell() {
      GridPoint? best;
      int bestDeg = 99;
      final candidates = <GridPoint>[];
      for (int r = 0; r < size; r++) {
        for (int c = 0; c < size; c++) {
          final p = GridPoint(r, c);
          if (!visited.contains(p)) candidates.add(p);
        }
      }
      candidates.shuffle(rng);
      for (final c in candidates) {
        final deg = unvisitedNeighbors(c).length;
        if (deg == 0) return null;
        if (deg < bestDeg) {
          bestDeg = deg;
          best = c;
          if (deg == 1) break;
        }
      }
      return best;
    }

    bool search(
      List<GridPoint> currentPath,
      int remainingCells,
      int pathsRemaining,
      int? lastDr,
      int? lastDc,
    ) {
      expansions++;
      if (expansions > maxExpansions) return false;

      if (remainingCells == 0) {
        if (currentPath.length >= 3 && pathsRemaining == 1) {
          paths.add(List<GridPoint>.from(currentPath));
          return true;
        }
        return false;
      }

      final cur = currentPath.last;
      final idealLen = (remainingCells + currentPath.length) ~/ pathsRemaining;
      final minCutLen = pathsRemaining == 1 ? remainingCells + currentPath.length : 3;
      final maxCutLen = (idealLen + 2).clamp(3, 14);

      // Option 1: close current path and begin next pair if remaining graph stays valid
      if (pathsRemaining > 1 &&
          currentPath.length >= minCutLen &&
          remainingCells >= (pathsRemaining - 1) * 3) {
        final nextStart = pickNextStartCell();
        if (nextStart != null) {
          visited.add(nextStart);
          paths.add(List<GridPoint>.from(currentPath));
          final ok = search([nextStart], remainingCells - 1, pathsRemaining - 1, null, null);
          if (ok) return true;
          paths.removeLast();
          visited.remove(nextStart);
        }
      }

      if (currentPath.length >= maxCutLen && pathsRemaining > 1) {
        return false;
      }

      // Option 2: extend current path using Warnsdorff + turn preference
      final neighbors = unvisitedNeighbors(cur);
      if (neighbors.isEmpty) return false;

      neighbors.sort((a, b) {
        final degA = unvisitedNeighbors(a).length;
        final degB = unvisitedNeighbors(b).length;
        if (degA != degB) return degA.compareTo(degB);
        final aIsTurn =
            lastDr != null && (a.row - cur.row != lastDr || a.col - cur.col != lastDc);
        final bIsTurn =
            lastDr != null && (b.row - cur.row != lastDr || b.col - cur.col != lastDc);
        if (aIsTurn != bIsTurn) return aIsTurn ? -1 : 1;
        return rng.nextInt(3) - 1;
      });

      for (final next in neighbors) {
        visited.add(next);
        currentPath.add(next);
        final ok = search(
          currentPath,
          remainingCells - 1,
          pathsRemaining,
          next.row - cur.row,
          next.col - cur.col,
        );
        if (ok) return true;
        currentPath.removeLast();
        visited.remove(next);
      }
      return false;
    }

    final firstStart = pickNextStartCell();
    if (firstStart == null) return null;
    visited.add(firstStart);
    final success = search([firstStart], playableCount - 1, pairCount, null, null);
    if (!success) return null;
    return paths;
  }

  static List<GridPoint>? _findHamiltonianPath(
    int size,
    Set<GridPoint> obstacles,
    Random rng,
  ) {
    final total = size * size - obstacles.length;
    final visited = Set<GridPoint>.from(obstacles);
    final path = <GridPoint>[];
    int steps = 0;

    List<GridPoint> unvisitedNeighbors(GridPoint p) {
      final list = <GridPoint>[];
      for (final d in _dirs) {
        final nr = p.row + d.row;
        final nc = p.col + d.col;
        if (nr >= 0 && nr < size && nc >= 0 && nc < size) {
          final np = GridPoint(nr, nc);
          if (!visited.contains(np)) list.add(np);
        }
      }
      return list;
    }

    bool dfs(GridPoint cur) {
      steps++;
      if (steps > 2500) return false;
      if (path.length == total) return true;

      final neighbors = unvisitedNeighbors(cur)
        ..sort((a, b) {
          final da = unvisitedNeighbors(a).length;
          final db = unvisitedNeighbors(b).length;
          if (da != db) return da.compareTo(db);
          return rng.nextInt(3) - 1;
        });

      for (final n in neighbors) {
        visited.add(n);
        path.add(n);
        if (dfs(n)) return true;
        path.removeLast();
        visited.remove(n);
      }
      return false;
    }

    final starts = <GridPoint>[
      for (int r = 0; r < size; r++)
        for (int c = 0; c < size; c++)
          if (!obstacles.contains(GridPoint(r, c))) GridPoint(r, c),
    ]..shuffle(rng);

    // Prioritize any degree-1 start cells first
    starts.sort(
      (a, b) => unvisitedNeighbors(a).length.compareTo(unvisitedNeighbors(b).length),
    );

    for (final s in starts.take(6)) {
      steps = 0;
      visited
        ..clear()
        ..addAll(obstacles)
        ..add(s);
      path
        ..clear()
        ..add(s);
      if (dfs(s)) return List<GridPoint>.from(path);
    }
    return null;
  }

  static int _countTotalBends(List<List<GridPoint>> paths) {
    int bends = 0;
    for (final path in paths) {
      for (int i = 2; i < path.length; i++) {
        final dr1 = path[i - 1].row - path[i - 2].row;
        final dc1 = path[i - 1].col - path[i - 2].col;
        final dr2 = path[i].row - path[i - 1].row;
        final dc2 = path[i].col - path[i - 1].col;
        if (dr1 != dr2 || dc1 != dc2) {
          bends++;
        }
      }
    }
    return bends;
  }
}
