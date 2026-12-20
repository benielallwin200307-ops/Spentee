'use strict';

const crypto = require('crypto');

const IST_OFFSET_MS = 5.5 * 60 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;

const DIFFICULTY_SPECS = {
  easy: {
    key: 'easy',
    label: 'Easy',
    size: 4,
    minObstacles: 0,
    maxObstacles: 1,
    minPairs: 3,
    maxPairs: 4,
    minTotalBends: 3,
  },
  medium: {
    key: 'medium',
    label: 'Medium',
    size: 5,
    minObstacles: 1,
    maxObstacles: 2,
    minPairs: 4,
    maxPairs: 5,
    minTotalBends: 6,
  },
  hard: {
    key: 'hard',
    label: 'Hard',
    size: 6,
    minObstacles: 2,
    maxObstacles: 4,
    minPairs: 5,
    maxPairs: 6,
    minTotalBends: 10,
  },
  expert: {
    key: 'expert',
    label: 'Expert',
    size: 7,
    minObstacles: 4,
    maxObstacles: 6,
    minPairs: 6,
    maxPairs: 8,
    minTotalBends: 14,
  },
};

// JS Date.getUTCDay(): 0=Sun, 1=Mon, 2=Tue, 3=Wed, 4=Thu, 5=Fri, 6=Sat
const WEEKDAY_DIFFICULTY = {
  1: 'easy', // Mon 4x4
  2: 'medium', // Tue 5x5
  3: 'hard', // Wed 6x6
  4: 'expert', // Thu 7x7
  5: 'easy', // Fri 4x4
  6: 'hard', // Sat 6x6
  0: 'medium', // Sun 5x5
};

const DIRS = [
  [-1, 0],
  [1, 0],
  [0, -1],
  [0, 1],
];

function createSeededRng(seedInput) {
  let state = 2166136261 >>> 0;
  const s = String(seedInput ?? 'spentee');
  for (let i = 0; i < s.length; i += 1) {
    state ^= s.charCodeAt(i);
    state = Math.imul(state, 16777619) >>> 0;
  }
  return () => {
    state = (state + 0x6d2b79f5) >>> 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function shuffleArray(arr, rng) {
  for (let i = arr.length - 1; i > 0; i -= 1) {
    const j = Math.floor(rng() * (i + 1));
    const tmp = arr[i];
    arr[i] = arr[j];
    arr[j] = tmp;
  }
  return arr;
}

function formatDateKeyFromIstMs(istMs) {
  const d = new Date(istMs);
  const y = String(d.getUTCFullYear()).padStart(4, '0');
  const m = String(d.getUTCMonth() + 1).padStart(2, '0');
  const day = String(d.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function parseDateKeyUtcMidnightMs(dateKey) {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(dateKey || '').trim());
  if (!match) return null;
  return Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3]));
}

function addDaysToDateKey(dateKey, deltaDays) {
  const baseMs = parseDateKeyUtcMidnightMs(dateKey);
  if (baseMs === null) return null;
  return formatDateKeyFromIstMs(baseMs + deltaDays * DAY_MS);
}

/**
 * Returns active puzzle dateKey at `nowMs` given daily 12:00 PM IST rollovers.
 * Before 12:00 PM IST, yesterday's 12:00 PM IST puzzle remains active for its 24h window.
 */
function getActiveDateKeyAt(nowMs = Date.now()) {
  const istMs = nowMs + IST_OFFSET_MS;
  const istDate = new Date(istMs);
  const hourIst = istDate.getUTCHours();
  const midnightIstMs = Date.UTC(
    istDate.getUTCFullYear(),
    istDate.getUTCMonth(),
    istDate.getUTCDate()
  );
  const effectiveMs = hourIst < 12 ? midnightIstMs - DAY_MS : midnightIstMs;
  return formatDateKeyFromIstMs(effectiveMs);
}

/**
 * Returns current IST calendar dateKey regardless of hour (used by 12 PM IST scheduler).
 */
function getCurrentIstCalendarDateKey(nowMs = Date.now()) {
  return formatDateKeyFromIstMs(nowMs + IST_OFFSET_MS);
}

function getNextPublishAtMs(nowMs = Date.now()) {
  const istMs = nowMs + IST_OFFSET_MS;
  const istDate = new Date(istMs);
  let nextNoonIstMs = Date.UTC(
    istDate.getUTCFullYear(),
    istDate.getUTCMonth(),
    istDate.getUTCDate(),
    12,
    0,
    0
  );
  if (istMs >= nextNoonIstMs) {
    nextNoonIstMs += DAY_MS;
  }
  return nextNoonIstMs - IST_OFFSET_MS;
}

function getWindowForDateKey(dateKey) {
  const utcMidnight = parseDateKeyUtcMidnightMs(dateKey);
  if (utcMidnight === null) {
    return { opensAtMs: 0, closesAtMs: 0 };
  }
  const opensAtMs = utcMidnight + 12 * 60 * 60 * 1000 - IST_OFFSET_MS;
  return {
    opensAtMs,
    closesAtMs: opensAtMs + DAY_MS,
  };
}

function getDifficultySpecForDateKey(dateKey, overrideKey) {
  if (overrideKey && DIFFICULTY_SPECS[overrideKey]) {
    return DIFFICULTY_SPECS[overrideKey];
  }
  const ms = parseDateKeyUtcMidnightMs(dateKey);
  if (ms === null) return DIFFICULTY_SPECS.medium;
  const dayOfWeek = new Date(ms).getUTCDay();
  const key = WEEKDAY_DIFFICULTY[dayOfWeek] || 'medium';
  return DIFFICULTY_SPECS[key];
}

function pointKey(r, c) {
  return `${r},${c}`;
}

function isAdjacent(a, b) {
  return Math.abs(a.r - b.r) + Math.abs(a.c - b.c) === 1;
}

function computeSignatureHash({ size, obstacles, pairs }) {
  const sortedObs = [...obstacles]
    .sort((a, b) => (a.r !== b.r ? a.r - b.r : a.c - b.c))
    .map((o) => `${o.r},${o.c}`);
  const normPairs = pairs
    .map((p) => {
      const aFirst = p.start.r < p.end.r || (p.start.r === p.end.r && p.start.c <= p.end.c);
      const a = aFirst ? p.start : p.end;
      const b = aFirst ? p.end : p.start;
      return `${a.r},${a.c}-${b.r},${b.c}`;
    })
    .sort();
  return crypto
    .createHash('sha256')
    .update(JSON.stringify({ s: size, o: sortedObs, p: normPairs }))
    .digest('hex')
    .slice(0, 24);
}

function isPlayableGraphHealthy(size, obstacleSet) {
  const playable = [];
  for (let r = 0; r < size; r += 1) {
    for (let c = 0; c < size; c += 1) {
      if (!obstacleSet.has(pointKey(r, c))) {
        playable.push({ r, c });
      }
    }
  }
  if (playable.length === 0) return false;

  const visited = new Set([pointKey(playable[0].r, playable[0].c)]);
  const queue = [playable[0]];
  let degreeOneCount = 0;

  while (queue.length > 0) {
    const cur = queue.shift();
    let deg = 0;
    for (const [dr, dc] of DIRS) {
      const nr = cur.r + dr;
      const nc = cur.c + dc;
      if (nr >= 0 && nr < size && nc >= 0 && nc < size) {
        const k = pointKey(nr, nc);
        if (!obstacleSet.has(k)) {
          deg += 1;
          if (!visited.has(k)) {
            visited.add(k);
            queue.push({ r: nr, c: nc });
          }
        }
      }
    }
    if (deg === 0) return false;
    if (deg === 1) degreeOneCount += 1;
  }

  return visited.size === playable.length && degreeOneCount <= 4;
}

function pickValidObstacles(size, count, rng) {
  if (count <= 0) return [];
  const all = [];
  for (let r = 0; r < size; r += 1) {
    for (let c = 0; c < size; c += 1) {
      all.push({ r, c });
    }
  }

  for (let tries = 0; tries < 40; tries += 1) {
    const pool = shuffleArray([...all], rng);
    const chosen = pool.slice(0, count);
    const obsSet = new Set(chosen.map((o) => pointKey(o.r, o.c)));
    if (isPlayableGraphHealthy(size, obsSet)) {
      return chosen;
    }
  }
  return null;
}

function partitionPlayableGrid({ size, obstacleSet, playableCount, pairCount, rng }) {
  const visited = new Set(obstacleSet);
  const paths = [];
  let expansions = 0;
  const maxExpansions = 1800;

  function unvisitedNeighbors(p) {
    const out = [];
    for (const [dr, dc] of DIRS) {
      const nr = p.r + dr;
      const nc = p.c + dc;
      if (nr >= 0 && nr < size && nc >= 0 && nc < size) {
        const k = pointKey(nr, nc);
        if (!visited.has(k)) out.push({ r: nr, c: nc });
      }
    }
    return out;
  }

  function pickNextStartCell() {
    let best = null;
    let bestDeg = 99;
    const candidates = [];
    for (let r = 0; r < size; r += 1) {
      for (let c = 0; c < size; c += 1) {
        const k = pointKey(r, c);
        if (!visited.has(k)) candidates.push({ r, c });
      }
    }
    shuffleArray(candidates, rng);
    for (const c of candidates) {
      const deg = unvisitedNeighbors(c).length;
      if (deg === 0) return null;
      if (deg < bestDeg) {
        bestDeg = deg;
        best = c;
        if (deg === 1) break;
      }
    }
    return best;
  }

  function search(currentPath, remainingCells, pathsRemaining, lastDr, lastDc) {
    expansions += 1;
    if (expansions > maxExpansions) return false;

    if (remainingCells === 0) {
      if (currentPath.length >= 3 && pathsRemaining === 1) {
        paths.push(currentPath.map((p) => ({ r: p.r, c: p.c })));
        return true;
      }
      return false;
    }

    const cur = currentPath[currentPath.length - 1];
    const idealLen = Math.floor((remainingCells + currentPath.length) / pathsRemaining);
    const minCutLen = pathsRemaining === 1 ? remainingCells + currentPath.length : 3;
    const maxCutLen = Math.max(3, Math.min(14, idealLen + 2));

    if (
      pathsRemaining > 1 &&
      currentPath.length >= minCutLen &&
      remainingCells >= (pathsRemaining - 1) * 3
    ) {
      const nextStart = pickNextStartCell();
      if (nextStart) {
        const nk = pointKey(nextStart.r, nextStart.c);
        visited.add(nk);
        paths.push(currentPath.map((p) => ({ r: p.r, c: p.c })));
        const ok = search([nextStart], remainingCells - 1, pathsRemaining - 1, null, null);
        if (ok) return true;
        paths.pop();
        visited.delete(nk);
      }
    }

    if (currentPath.length >= maxCutLen && pathsRemaining > 1) {
      return false;
    }

    const neighbors = unvisitedNeighbors(cur);
    if (neighbors.length === 0) return false;

    neighbors.sort((a, b) => {
      const da = unvisitedNeighbors(a).length;
      const db = unvisitedNeighbors(b).length;
      if (da !== db) return da - db;
      const aTurn = lastDr !== null && (a.r - cur.r !== lastDr || a.c - cur.c !== lastDc);
      const bTurn = lastDr !== null && (b.r - cur.r !== lastDr || b.c - cur.c !== lastDc);
      if (aTurn !== bTurn) return aTurn ? -1 : 1;
      return rng() < 0.5 ? -1 : 1;
    });

    for (const next of neighbors) {
      const nk = pointKey(next.r, next.c);
      visited.add(nk);
      currentPath.push(next);
      const ok = search(
        currentPath,
        remainingCells - 1,
        pathsRemaining,
        next.r - cur.r,
        next.c - cur.c
      );
      if (ok) return true;
      currentPath.pop();
      visited.delete(nk);
    }
    return false;
  }

  const firstStart = pickNextStartCell();
  if (!firstStart) return null;
  visited.add(pointKey(firstStart.r, firstStart.c));
  const ok = search([firstStart], playableCount - 1, pairCount, null, null);
  return ok ? paths : null;
}

function findHamiltonianPath(size, obstacleSet, rng) {
  const total = size * size - obstacleSet.size;
  const visited = new Set(obstacleSet);
  const path = [];
  let steps = 0;

  function unvisitedNeighbors(p) {
    const out = [];
    for (const [dr, dc] of DIRS) {
      const nr = p.r + dr;
      const nc = p.c + dc;
      if (nr >= 0 && nr < size && nc >= 0 && nc < size) {
        const k = pointKey(nr, nc);
        if (!visited.has(k)) out.push({ r: nr, c: nc });
      }
    }
    return out;
  }

  function dfs(cur) {
    steps += 1;
    if (steps > 2500) return false;
    if (path.length === total) return true;

    const neighbors = unvisitedNeighbors(cur).sort((a, b) => {
      const da = unvisitedNeighbors(a).length;
      const db = unvisitedNeighbors(b).length;
      if (da !== db) return da - db;
      return rng() < 0.5 ? -1 : 1;
    });

    for (const n of neighbors) {
      const k = pointKey(n.r, n.c);
      visited.add(k);
      path.push(n);
      if (dfs(n)) return true;
      path.pop();
      visited.delete(k);
    }
    return false;
  }

  const starts = [];
  for (let r = 0; r < size; r += 1) {
    for (let c = 0; c < size; c += 1) {
      const k = pointKey(r, c);
      if (!obstacleSet.has(k)) starts.push({ r, c });
    }
  }
  shuffleArray(starts, rng);
  starts.sort((a, b) => unvisitedNeighbors(a).length - unvisitedNeighbors(b).length);

  for (const s of starts.slice(0, 6)) {
    steps = 0;
    visited.clear();
    obstacleSet.forEach((k) => visited.add(k));
    visited.add(pointKey(s.r, s.c));
    path.length = 0;
    path.push(s);
    if (dfs(s)) return path.map((p) => ({ r: p.r, c: p.c }));
  }
  return null;
}

function countTotalBends(paths) {
  let bends = 0;
  for (const path of paths) {
    for (let i = 2; i < path.length; i += 1) {
      const dr1 = path[i - 1].r - path[i - 2].r;
      const dc1 = path[i - 1].c - path[i - 2].c;
      const dr2 = path[i].r - path[i - 1].r;
      const dc2 = path[i].c - path[i - 1].c;
      if (dr1 !== dr2 || dc1 !== dc2) bends += 1;
    }
  }
  return bends;
}

function buildPuzzleBundle({ dateKey, spec, obstacles, rawPaths, totalBends, rng, isBackup }) {
  const indices = shuffleArray(
    Array.from({ length: rawPaths.length }, (_, i) => i),
    rng
  );
  const pairs = [];
  const solution = {};

  for (let i = 0; i < indices.length; i += 1) {
    const number = i + 1;
    const raw = rawPaths[indices[i]];
    const ordered = rng() < 0.5 ? [...raw] : [...raw].reverse();
    pairs.push({
      number,
      start: ordered[0],
      end: ordered[ordered.length - 1],
    });
    solution[String(number)] = ordered;
  }

  const signatureHash = computeSignatureHash({
    size: spec.size,
    obstacles,
    pairs,
  });
  const { opensAtMs, closesAtMs } = getWindowForDateKey(dateKey);

  return {
    puzzle: {
      dateKey,
      size: spec.size,
      difficulty: spec.key,
      obstacles,
      pairs,
      signatureHash,
      opensAtMs,
      closesAtMs,
    },
    solution,
    totalBends,
    isBackup: Boolean(isBackup),
  };
}

/**
 * Validates any puzzle + solution paths OR user-submitted paths against Connect rules.
 */
function validatePuzzleSolution(puzzle, candidatePaths, { minPathLen = 2 } = {}) {
  if (!puzzle || !candidatePaths || typeof candidatePaths !== 'object') {
    return { valid: false, reason: 'Missing puzzle or paths.' };
  }
  const size = Number(puzzle.size);
  if (!Number.isInteger(size) || size < 4 || size > 8) {
    return { valid: false, reason: 'Invalid grid size.' };
  }
  const pairs = Array.isArray(puzzle.pairs) ? puzzle.pairs : [];
  if (pairs.length < 3) {
    return { valid: false, reason: 'Insufficient pairs.' };
  }
  const obstacles = Array.isArray(puzzle.obstacles) ? puzzle.obstacles : [];
  const obstacleSet = new Set();
  for (const o of obstacles) {
    if (!o || o.r < 0 || o.r >= size || o.c < 0 || o.c >= size) {
      return { valid: false, reason: 'Obstacle out of bounds.' };
    }
    const k = pointKey(o.r, o.c);
    if (obstacleSet.has(k)) {
      return { valid: false, reason: 'Duplicate obstacle.' };
    }
    obstacleSet.add(k);
  }

  const endpointMap = new Map();
  for (const pair of pairs) {
    if (!pair || !pair.start || !pair.end) {
      return { valid: false, reason: 'Invalid pair endpoints.' };
    }
    const sk = pointKey(pair.start.r, pair.start.c);
    const ek = pointKey(pair.end.r, pair.end.c);
    if (sk === ek || obstacleSet.has(sk) || obstacleSet.has(ek)) {
      return { valid: false, reason: 'Endpoint overlaps obstacle or self.' };
    }
    if (endpointMap.has(sk) || endpointMap.has(ek)) {
      return { valid: false, reason: 'Duplicate endpoint cell.' };
    }
    endpointMap.set(sk, pair.number);
    endpointMap.set(ek, pair.number);
  }

  const usedCells = new Set();
  for (const pair of pairs) {
    const rawPath = candidatePaths[String(pair.number)] || candidatePaths[pair.number];
    if (!Array.isArray(rawPath) || rawPath.length < minPathLen) {
      return { valid: false, reason: `Pair ${pair.number} path incomplete.` };
    }

    const first = rawPath[0];
    const last = rawPath[rawPath.length - 1];
    const matchesEnds =
      (first.r === pair.start.r &&
        first.c === pair.start.c &&
        last.r === pair.end.r &&
        last.c === pair.end.c) ||
      (first.r === pair.end.r &&
        first.c === pair.end.c &&
        last.r === pair.start.r &&
        last.c === pair.start.c);
    if (!matchesEnds) {
      return { valid: false, reason: `Pair ${pair.number} does not connect endpoints.` };
    }

    for (let i = 0; i < rawPath.length; i += 1) {
      const cell = rawPath[i];
      if (!cell || cell.r < 0 || cell.r >= size || cell.c < 0 || cell.c >= size) {
        return { valid: false, reason: 'Cell out of bounds.' };
      }
      const k = pointKey(cell.r, cell.c);
      if (obstacleSet.has(k)) {
        return { valid: false, reason: 'Path uses blocked obstacle cell.' };
      }
      const epNum = endpointMap.get(k);
      if (epNum !== undefined && epNum !== pair.number) {
        return { valid: false, reason: 'Path touches foreign endpoint.' };
      }
      if (usedCells.has(k)) {
        return { valid: false, reason: 'Paths cross or overlap.' };
      }
      usedCells.add(k);
      if (i > 0 && !isAdjacent(rawPath[i - 1], cell)) {
        return { valid: false, reason: 'Non-orthogonal move detected.' };
      }
    }
  }

  const playableCount = size * size - obstacleSet.size;
  if (usedCells.size !== playableCount) {
    return {
      valid: false,
      reason: `Playable grid not filled (${usedCells.size}/${playableCount}).`,
    };
  }

  return { valid: true };
}

function getBackupPuzzleForDateKey({
  dateKey,
  difficultyOverride,
  usedSignatures = new Set(),
  seedSalt = 0,
}) {
  const spec = getDifficultySpecForDateKey(dateKey, difficultyOverride);
  for (let salt = seedSalt; salt < seedSalt + 25; salt += 1) {
    const rng = createSeededRng(`backup-${spec.key}-${salt}`);
    const obstacles = pickValidObstacles(spec.size, spec.minObstacles, rng) || [];
    const obsSet = new Set(obstacles.map((o) => pointKey(o.r, o.c)));
    const playableCount = spec.size * spec.size - obsSet.size;
    const hamiltonian = findHamiltonianPath(spec.size, obsSet, rng);
    if (!hamiltonian || hamiltonian.length !== playableCount) continue;

    const pairCount = Math.max(3, Math.min(spec.minPairs, Math.floor(playableCount / 3)));
    const baseLen = Math.floor(playableCount / pairCount);
    const rem = playableCount % pairCount;
    const rawPaths = [];
    let cursor = 0;
    for (let i = 0; i < pairCount; i += 1) {
      const take = baseLen + (i < rem ? 1 : 0);
      rawPaths.push(hamiltonian.slice(cursor, cursor + take));
      cursor += take;
    }

    const totalBends = countTotalBends(rawPaths);
    const bundle = buildPuzzleBundle({
      dateKey,
      spec,
      obstacles,
      rawPaths,
      totalBends,
      rng,
      isBackup: true,
    });
    if (
      !usedSignatures.has(bundle.puzzle.signatureHash) &&
      validatePuzzleSolution(bundle.puzzle, bundle.solution, { minPathLen: 3 }).valid
    ) {
      return bundle;
    }
  }

  // Last-resort guaranteed deterministic 0-obstacle Hamiltonian slice
  const rng = createSeededRng(`backup-safe-${spec.key}-${dateKey}`);
  const obsSet = new Set();
  const playableCount = spec.size * spec.size;
  const hamiltonian = findHamiltonianPath(spec.size, obsSet, rng);
  const pairCount = Math.max(3, Math.min(spec.minPairs, Math.floor(playableCount / 3)));
  const baseLen = Math.floor(playableCount / pairCount);
  const rem = playableCount % pairCount;
  const rawPaths = [];
  let cursor = 0;
  for (let i = 0; i < pairCount; i += 1) {
    const take = baseLen + (i < rem ? 1 : 0);
    rawPaths.push(hamiltonian.slice(cursor, cursor + take));
    cursor += take;
  }
  return buildPuzzleBundle({
    dateKey,
    spec,
    obstacles: [],
    rawPaths,
    totalBends: countTotalBends(rawPaths),
    rng,
    isBackup: true,
  });
}

function generatePuzzleForDateKey({
  dateKey,
  difficultyOverride,
  usedSignatures = new Set(),
  seed,
  forceBackup = false,
}) {
  if (forceBackup) {
    return getBackupPuzzleForDateKey({ dateKey, difficultyOverride, usedSignatures });
  }
  const spec = getDifficultySpecForDateKey(dateKey, difficultyOverride);
  const rng = createSeededRng(seed ?? `connect-${dateKey}-${spec.key}`);

  for (let attempt = 0; attempt < 80; attempt += 1) {
    const obsCount =
      spec.minObstacles +
      Math.floor(rng() * (spec.maxObstacles - spec.minObstacles + 1));
    const obstacles = pickValidObstacles(spec.size, obsCount, rng);
    if (!obstacles) continue;

    const obstacleSet = new Set(obstacles.map((o) => pointKey(o.r, o.c)));
    const playableCount = spec.size * spec.size - obstacleSet.size;
    const pairTarget =
      spec.minPairs + Math.floor(rng() * (spec.maxPairs - spec.minPairs + 1));

    const paths = partitionPlayableGrid({
      size: spec.size,
      obstacleSet,
      playableCount,
      pairCount: pairTarget,
      rng,
    });
    if (!paths || paths.length < spec.minPairs) continue;

    const totalBends = countTotalBends(paths);
    if (totalBends < spec.minTotalBends) continue;

    const bundle = buildPuzzleBundle({
      dateKey,
      spec,
      obstacles,
      rawPaths: paths,
      totalBends,
      rng,
      isBackup: false,
    });

    if (usedSignatures.has(bundle.puzzle.signatureHash)) continue;
    const check = validatePuzzleSolution(bundle.puzzle, bundle.solution, {
      minPathLen: 3,
    });
    if (check.valid) return bundle;
  }

  return getBackupPuzzleForDateKey({
    dateKey,
    difficultyOverride,
    usedSignatures,
  });
}

module.exports = {
  IST_OFFSET_MS,
  DAY_MS,
  DIFFICULTY_SPECS,
  WEEKDAY_DIFFICULTY,
  createSeededRng,
  formatDateKeyFromIstMs,
  parseDateKeyUtcMidnightMs,
  addDaysToDateKey,
  getActiveDateKeyAt,
  getCurrentIstCalendarDateKey,
  getNextPublishAtMs,
  getWindowForDateKey,
  getDifficultySpecForDateKey,
  computeSignatureHash,
  validatePuzzleSolution,
  generatePuzzleForDateKey,
  getBackupPuzzleForDateKey,
};
