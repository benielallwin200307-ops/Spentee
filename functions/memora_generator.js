'use strict';

const crypto = require('crypto');
const {
  WEEKDAY_DIFFICULTY,
  createSeededRng,
  parseDateKeyUtcMidnightMs,
  getWindowForDateKey,
} = require('./connect_generator');

const MEMORA_DIFFICULTY_SPECS = {
  easy: {
    key: 'easy',
    label: 'Easy',
    rows: 4,
    cols: 3,
    totalPairs: 6,
    gridLabel: '3 × 4',
  },
  medium: {
    key: 'medium',
    label: 'Medium',
    rows: 4,
    cols: 4,
    totalPairs: 8,
    gridLabel: '4 × 4',
  },
  hard: {
    key: 'hard',
    label: 'Hard',
    rows: 5,
    cols: 4,
    totalPairs: 10,
    gridLabel: '4 × 5',
  },
  expert: {
    key: 'expert',
    label: 'Expert',
    rows: 6,
    cols: 5,
    totalPairs: 15,
    gridLabel: '5 × 6',
  },
};

function getMemoraDifficultySpecForDateKey(dateKey, overrideKey) {
  if (overrideKey && MEMORA_DIFFICULTY_SPECS[overrideKey]) {
    return MEMORA_DIFFICULTY_SPECS[overrideKey];
  }
  const ms = parseDateKeyUtcMidnightMs(dateKey);
  if (ms === null) return MEMORA_DIFFICULTY_SPECS.medium;
  const day = new Date(ms).getUTCDay();
  const key = WEEKDAY_DIFFICULTY[day] || 'medium';
  return MEMORA_DIFFICULTY_SPECS[key];
}

function shuffleCards(arr, rng) {
  for (let i = arr.length - 1; i > 0; i -= 1) {
    const j = Math.floor(rng() * (i + 1));
    const tmp = arr[i];
    arr[i] = arr[j];
    arr[j] = tmp;
  }
  return arr;
}

function computeMemoraSignatureHash(difficultyKey, cards) {
  const layout = cards.map((c) => c.symbolId);
  return crypto
    .createHash('sha256')
    .update(JSON.stringify({ d: difficultyKey, c: layout }))
    .digest('hex')
    .slice(0, 24);
}

function validateMemoraChallenge(spec, cards) {
  if (!spec || !Array.isArray(cards)) {
    return { valid: false, reason: 'Missing Memora cards.' };
  }
  const expectedCount = spec.totalPairs * 2;
  if (cards.length !== expectedCount || spec.rows * spec.cols !== expectedCount) {
    return { valid: false, reason: 'Card count does not match grid dimensions.' };
  }
  const counts = new Map();
  for (let i = 0; i < cards.length; i += 1) {
    const card = cards[i];
    if (!card || card.index !== i || !Number.isInteger(card.symbolId)) {
      return { valid: false, reason: 'Malformed card entry.' };
    }
    counts.set(card.symbolId, (counts.get(card.symbolId) || 0) + 1);
  }
  if (counts.size !== spec.totalPairs) {
    return { valid: false, reason: 'Incorrect distinct pair count.' };
  }
  for (const cnt of counts.values()) {
    if (cnt !== 2) {
      return { valid: false, reason: 'Each symbol must appear exactly twice.' };
    }
  }
  return { valid: true };
}

function validateMemoraSubmission({ cards, totalPairs, matchedPairs, movesCount }) {
  if (!Array.isArray(cards) || !Array.isArray(matchedPairs)) {
    return { valid: false, reason: 'Missing matched pairs.' };
  }
  if (matchedPairs.length !== totalPairs) {
    return { valid: false, reason: 'Not all pairs are matched.' };
  }
  const usedIndices = new Set();
  for (const pair of matchedPairs) {
    if (!Array.isArray(pair) || pair.length !== 2) {
      return { valid: false, reason: 'Invalid pair structure.' };
    }
    const [a, b] = pair;
    if (
      !Number.isInteger(a) ||
      !Number.isInteger(b) ||
      a === b ||
      a < 0 ||
      b < 0 ||
      a >= cards.length ||
      b >= cards.length
    ) {
      return { valid: false, reason: 'Pair indices out of range.' };
    }
    if (usedIndices.has(a) || usedIndices.has(b)) {
      return { valid: false, reason: 'Duplicate card index in submission.' };
    }
    if (cards[a].symbolId !== cards[b].symbolId) {
      return { valid: false, reason: 'Submitted pair does not match.' };
    }
    usedIndices.add(a);
    usedIndices.add(b);
  }
  if (usedIndices.size !== cards.length) {
    return { valid: false, reason: 'Incomplete board coverage.' };
  }
  if (!Number.isInteger(movesCount) || movesCount < totalPairs) {
    return { valid: false, reason: 'Invalid moves count.' };
  }
  return { valid: true };
}

function buildBundle({ dateKey, spec, cards, isBackup }) {
  const { opensAtMs, closesAtMs } = getWindowForDateKey(dateKey);
  const signatureHash = computeMemoraSignatureHash(spec.key, cards);
  return {
    challenge: {
      dateKey,
      difficulty: spec.key,
      rows: spec.rows,
      cols: spec.cols,
      totalPairs: spec.totalPairs,
      gridLabel: spec.gridLabel,
      signatureHash,
      opensAtMs,
      closesAtMs,
    },
    cards,
    isBackup: Boolean(isBackup),
  };
}

function getBackupMemoraForDateKey({
  dateKey,
  difficultyOverride,
  usedSignatures = new Set(),
}) {
  const spec = getMemoraDifficultySpecForDateKey(dateKey, difficultyOverride);
  for (let salt = 0; salt < 20; salt += 1) {
    const rng = createSeededRng(`memora-backup-${spec.key}-${salt}`);
    const symbolPool = [];
    for (let s = 0; s < spec.totalPairs; s += 1) {
      symbolPool.push(s, s);
    }
    shuffleCards(symbolPool, rng);
    const cards = symbolPool.map((symbolId, index) => ({ index, symbolId }));
    const bundle = buildBundle({ dateKey, spec, cards, isBackup: true });
    if (
      !usedSignatures.has(bundle.challenge.signatureHash) &&
      validateMemoraChallenge(spec, cards).valid
    ) {
      return bundle;
    }
  }
  const rng = createSeededRng(`memora-safe-${dateKey}`);
  const symbolPool = [];
  for (let s = 0; s < spec.totalPairs; s += 1) symbolPool.push(s, s);
  shuffleCards(symbolPool, rng);
  return buildBundle({
    dateKey,
    spec,
    cards: symbolPool.map((symbolId, index) => ({ index, symbolId })),
    isBackup: true,
  });
}

function generateMemoraForDateKey({
  dateKey,
  difficultyOverride,
  usedSignatures = new Set(),
  seed,
  forceBackup = false,
}) {
  if (forceBackup) {
    return getBackupMemoraForDateKey({ dateKey, difficultyOverride, usedSignatures });
  }
  const spec = getMemoraDifficultySpecForDateKey(dateKey, difficultyOverride);
  for (let attempt = 0; attempt < 25; attempt += 1) {
    const rng = createSeededRng(seed ?? `memora-${dateKey}-${spec.key}-${attempt}`);
    const symbolPool = [];
    for (let s = 0; s < spec.totalPairs; s += 1) {
      symbolPool.push(s, s);
    }
    shuffleCards(symbolPool, rng);
    const cards = symbolPool.map((symbolId, index) => ({ index, symbolId }));
    const bundle = buildBundle({ dateKey, spec, cards, isBackup: false });
    if (
      !usedSignatures.has(bundle.challenge.signatureHash) &&
      validateMemoraChallenge(spec, cards).valid
    ) {
      return bundle;
    }
  }
  return getBackupMemoraForDateKey({ dateKey, difficultyOverride, usedSignatures });
}

module.exports = {
  MEMORA_DIFFICULTY_SPECS,
  getMemoraDifficultySpecForDateKey,
  validateMemoraChallenge,
  validateMemoraSubmission,
  generateMemoraForDateKey,
  getBackupMemoraForDateKey,
};
