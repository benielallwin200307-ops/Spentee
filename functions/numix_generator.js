'use strict';

const crypto = require('crypto');
const {
  WEEKDAY_DIFFICULTY,
  createSeededRng,
  parseDateKeyUtcMidnightMs,
  getWindowForDateKey,
} = require('./connect_generator');

const NUMIX_MAX_LIVES = 3;

const NUMIX_DIFFICULTY_SPECS = {
  easy: {
    key: 'easy',
    label: 'Easy',
    questionCount: 6,
    timeLimitSec: 0,
    maxLives: NUMIX_MAX_LIVES,
    subtitle: 'Addition & subtraction patterns',
  },
  medium: {
    key: 'medium',
    label: 'Medium',
    questionCount: 6,
    timeLimitSec: 0,
    maxLives: NUMIX_MAX_LIVES,
    subtitle: 'Multiplication, division & mixed sequences',
  },
  hard: {
    key: 'hard',
    label: 'Hard',
    questionCount: 6,
    timeLimitSec: 0,
    maxLives: NUMIX_MAX_LIVES,
    subtitle: 'Alternating & multi-step patterns',
  },
  expert: {
    key: 'expert',
    label: 'Expert',
    questionCount: 6,
    timeLimitSec: 0,
    maxLives: NUMIX_MAX_LIVES,
    subtitle: 'Squares, cubes & complex progressions',
  },
};

function getNumixDifficultySpecForDateKey(dateKey, overrideKey) {
  if (overrideKey && NUMIX_DIFFICULTY_SPECS[overrideKey]) {
    return NUMIX_DIFFICULTY_SPECS[overrideKey];
  }
  const ms = parseDateKeyUtcMidnightMs(dateKey);
  if (ms === null) return NUMIX_DIFFICULTY_SPECS.medium;
  const day = new Date(ms).getUTCDay();
  const key = WEEKDAY_DIFFICULTY[day] || 'medium';
  return NUMIX_DIFFICULTY_SPECS[key];
}

function buildOptions(correct, offsets, rng) {
  const set = new Set([correct]);
  const shuffledOffsets = [...offsets];
  for (let i = shuffledOffsets.length - 1; i > 0; i -= 1) {
    const j = Math.floor(rng() * (i + 1));
    const t = shuffledOffsets[i];
    shuffledOffsets[i] = shuffledOffsets[j];
    shuffledOffsets[j] = t;
  }
  for (const delta of shuffledOffsets) {
    if (set.size >= 4) break;
    const candidate = correct + delta;
    if (Number.isFinite(candidate) && candidate >= 0 && !set.has(candidate)) {
      set.add(candidate);
    }
  }
  let bump = 1;
  while (set.size < 4) {
    const candidate = correct + bump;
    if (!set.has(candidate)) set.add(candidate);
    bump += 1;
  }
  const options = Array.from(set);
  for (let i = options.length - 1; i > 0; i -= 1) {
    const j = Math.floor(rng() * (i + 1));
    const tmp = options[i];
    options[i] = options[j];
    options[j] = tmp;
  }
  return options;
}

function makeEasySequence(rng) {
  const isAdd = rng() < 0.6;
  const step = 2 + Math.floor(rng() * 9); // 2..10
  if (isAdd) {
    const start = 1 + Math.floor(rng() * 20);
    return {
      seq: [0, 1, 2, 3, 4].map((i) => start + i * step),
      rule: `Add ${step} to each term`,
      offsets: [-step, step, -2, 2, -1, 1, 2 * step],
    };
  }
  const endVal = 2 + Math.floor(rng() * 12);
  return {
    seq: [0, 1, 2, 3, 4].map((i) => endVal + (4 - i) * step),
    rule: `Subtract ${step} each step`,
    offsets: [-step, step, -2, 2, 3, -3, 2 * step],
  };
}

function makeMediumSequence(rng, index) {
  const mode = index % 3;
  if (mode === 0) {
    // Multiplication ratio 2 or 3
    const ratio = rng() < 0.7 ? 2 : 3;
    const start = 1 + Math.floor(rng() * 4);
    return {
      seq: [0, 1, 2, 3, 4].map((i) => start * Math.pow(ratio, i)),
      rule: `Multiply by ${ratio} each step`,
      offsets: [-ratio, ratio, -start, start, 4, -4, 6, 8],
    };
  }
  if (mode === 1) {
    // Division by 2 or 3 cleanly backwards
    const div = rng() < 0.75 ? 2 : 3;
    const tail = 2 + Math.floor(rng() * 5);
    const seq = [0, 1, 2, 3, 4].map((i) => tail * Math.pow(div, 4 - i));
    return {
      seq,
      rule: `Divide by ${div} each step`,
      offsets: [-div, div, -tail, tail, 4, -4, 6, 8],
    };
  }
  // Mixed: x2 + k
  const start = 1 + Math.floor(rng() * 4);
  const add = 1 + Math.floor(rng() * 4);
  const seq = [start];
  for (let i = 1; i < 5; i += 1) {
    seq.push(seq[i - 1] * 2 + add);
  }
  return {
    seq,
    rule: `Double previous number and add ${add}`,
    offsets: [-add, add, -2, 2, -4, 4, 6, -6],
  };
}

function makeHardSequence(rng, index) {
  const mode = index % 3;
  if (mode === 0) {
    // Increasing step: +d, +2d, +3d, +4d
    const start = 2 + Math.floor(rng() * 10);
    const base = 2 + Math.floor(rng() * 4);
    const seq = [start];
    for (let i = 1; i < 5; i += 1) {
      seq.push(seq[i - 1] + i * base);
    }
    return {
      seq,
      rule: `Increments grow by +${base} each step`,
      offsets: [-base, base, -2 * base, 2 * base, 3, -3, 5, -5],
    };
  }
  if (mode === 1) {
    // Alternating +a, -b (with net growth positive)
    const a = 5 + Math.floor(rng() * 6); // 5..10
    const b = 1 + Math.floor(rng() * 4); // 1..4
    const start = 8 + Math.floor(rng() * 15);
    const seq = [start];
    for (let i = 1; i < 5; i += 1) {
      seq.push(i % 2 === 1 ? seq[i - 1] + a : seq[i - 1] - b);
    }
    return {
      seq,
      rule: `Alternate +${a} and -${b}`,
      offsets: [-a, a, -b, b, a - b, -(a - b), 3, -3],
    };
  }
  // Fibonacci-style sum of previous two
  const a = 2 + Math.floor(rng() * 5);
  const b = a + 1 + Math.floor(rng() * 5);
  const seq = [a, b];
  for (let i = 2; i < 5; i += 1) {
    seq.push(seq[i - 1] + seq[i - 2]);
  }
  return {
    seq,
    rule: 'Each number equals the sum of the two before it',
    offsets: [-2, 2, -4, 4, -a, a, -b, b],
  };
}

function makeExpertSequence(rng, index) {
  const mode = index % 3;
  if (mode === 0) {
    // Squares + offset: (n + offset)^2 + c
    const base = 1 + Math.floor(rng() * 4);
    const c = 1 + Math.floor(rng() * 6);
    const seq = [0, 1, 2, 3, 4].map((i) => Math.pow(base + i, 2) + c);
    return {
      seq,
      rule: `Consecutive squares plus ${c}`,
      offsets: [-c, c, -2, 2, -4, 4, 5, -5],
    };
  }
  if (mode === 1) {
    // Cubes minus n: (i+2)^3 - (i+2) or similar
    const shift = 1 + Math.floor(rng() * 2);
    const seq = [0, 1, 2, 3, 4].map((i) => {
      const n = i + shift;
      return n * n * n + n;
    });
    return {
      seq,
      rule: 'n³ + n progression',
      offsets: [-3, 3, -6, 6, -9, 9, 12, -12],
    };
  }
  // Double-then-alternate: x2 + 1, x2 - 1, ...
  const start = 2 + Math.floor(rng() * 4);
  const seq = [start];
  for (let i = 1; i < 5; i += 1) {
    seq.push(i % 2 === 1 ? seq[i - 1] * 2 + 1 : seq[i - 1] * 2 - 1);
  }
  return {
    seq,
    rule: 'Double previous term, alternating +1 and -1',
    offsets: [-2, 2, -4, 4, 1, -1, 6, -6],
  };
}

function computeNumixSignatureHash(difficultyKey, rawQuestions) {
  const canonical = rawQuestions.map((q) => ({
    m: q.missingIndex,
    s: q.fullSequence,
  }));
  return crypto
    .createHash('sha256')
    .update(JSON.stringify({ d: difficultyKey, q: canonical }))
    .digest('hex')
    .slice(0, 24);
}

function buildQuestionAt(difficultyKey, index, rng) {
  let raw;
  switch (difficultyKey) {
    case 'easy':
      raw = makeEasySequence(rng);
      break;
    case 'medium':
      raw = makeMediumSequence(rng, index);
      break;
    case 'hard':
      raw = makeHardSequence(rng, index);
      break;
    case 'expert':
    default:
      raw = makeExpertSequence(rng, index);
      break;
  }

  // Pick missing slot among indices 1, 2, 3 (never trivial index 0)
  const missingIndex = 1 + (Math.floor(rng() * 3) % 3);
  const answer = raw.seq[missingIndex];
  const displaySequence = raw.seq.map((val, idx) =>
    idx === missingIndex ? null : val
  );
  const options = buildOptions(answer, raw.offsets, rng);

  return {
    id: `q${index + 1}`,
    index,
    displaySequence,
    missingIndex,
    options,
    answer,
    fullSequence: raw.seq,
    ruleHint: raw.rule,
  };
}

function validateNumixChallenge(challenge, answersMap) {
  if (!challenge || !Array.isArray(challenge.questions) || challenge.questions.length < 4) {
    return { valid: false, reason: 'Invalid question count.' };
  }
  if (!answersMap || typeof answersMap !== 'object') {
    return { valid: false, reason: 'Missing answers map.' };
  }
  for (const q of challenge.questions) {
    if (!q || !q.id || !Array.isArray(q.displaySequence) || q.displaySequence.length !== 5) {
      return { valid: false, reason: 'Invalid sequence structure.' };
    }
    const nullCount = q.displaySequence.filter((v) => v === null).length;
    if (nullCount !== 1) {
      return { valid: false, reason: 'Exactly one missing value required.' };
    }
    if (!Array.isArray(q.options) || q.options.length !== 4) {
      return { valid: false, reason: 'Exactly 4 distinct options required.' };
    }
    const uniqueOpts = new Set(q.options);
    if (uniqueOpts.size !== 4) {
      return { valid: false, reason: 'Duplicate options found.' };
    }
    const correct = answersMap[q.id];
    if (typeof correct !== 'number' || !uniqueOpts.has(correct)) {
      return { valid: false, reason: 'Correct answer missing from options.' };
    }
  }
  return { valid: true };
}

function buildBundleFromQuestions(dateKey, spec, fullQuestions, isBackup) {
  const publicQuestions = fullQuestions.map((q) => ({
    id: q.id,
    index: q.index,
    displaySequence: q.displaySequence,
    missingIndex: q.missingIndex,
    options: q.options,
  }));
  const answers = {};
  const rules = {};
  for (const q of fullQuestions) {
    answers[q.id] = q.answer;
    rules[q.id] = q.ruleHint;
  }
  const { opensAtMs, closesAtMs } = getWindowForDateKey(dateKey);
  const signatureHash = computeNumixSignatureHash(spec.key, fullQuestions);

  return {
    challenge: {
      dateKey,
      difficulty: spec.key,
      questionCount: publicQuestions.length,
      timeLimitSec: 0,
      maxLives: NUMIX_MAX_LIVES,
      questions: publicQuestions,
      signatureHash,
      opensAtMs,
      closesAtMs,
    },
    answers,
    rules,
    isBackup: Boolean(isBackup),
  };
}

function getBackupNumixForDateKey({
  dateKey,
  difficultyOverride,
  usedSignatures = new Set(),
}) {
  const spec = getNumixDifficultySpecForDateKey(dateKey, difficultyOverride);
  for (let salt = 0; salt < 20; salt += 1) {
    const rng = createSeededRng(`numix-backup-${spec.key}-${salt}`);
    const questions = [];
    for (let i = 0; i < spec.questionCount; i += 1) {
      questions.push(buildQuestionAt(spec.key, i, rng));
    }
    const bundle = buildBundleFromQuestions(dateKey, spec, questions, true);
    if (
      !usedSignatures.has(bundle.challenge.signatureHash) &&
      validateNumixChallenge(bundle.challenge, bundle.answers).valid
    ) {
      return bundle;
    }
  }
  const rng = createSeededRng(`numix-safe-${dateKey}`);
  const questions = Array.from({ length: spec.questionCount }, (_, i) =>
    buildQuestionAt(spec.key, i, rng)
  );
  return buildBundleFromQuestions(dateKey, spec, questions, true);
}

function generateNumixForDateKey({
  dateKey,
  difficultyOverride,
  usedSignatures = new Set(),
  seed,
  forceBackup = false,
}) {
  if (forceBackup) {
    return getBackupNumixForDateKey({ dateKey, difficultyOverride, usedSignatures });
  }
  const spec = getNumixDifficultySpecForDateKey(dateKey, difficultyOverride);
  for (let attempt = 0; attempt < 25; attempt += 1) {
    const rng = createSeededRng(seed ?? `numix-${dateKey}-${spec.key}-${attempt}`);
    const seenSeq = new Set();
    const questions = [];
    for (let i = 0; i < spec.questionCount; i += 1) {
      let q = buildQuestionAt(spec.key, i, rng);
      let tries = 0;
      while (seenSeq.has(q.fullSequence.join(',')) && tries < 8) {
        q = buildQuestionAt(spec.key, i, rng);
        tries += 1;
      }
      seenSeq.add(q.fullSequence.join(','));
      questions.push(q);
    }
    const bundle = buildBundleFromQuestions(dateKey, spec, questions, false);
    if (
      !usedSignatures.has(bundle.challenge.signatureHash) &&
      validateNumixChallenge(bundle.challenge, bundle.answers).valid
    ) {
      return bundle;
    }
  }
  return getBackupNumixForDateKey({ dateKey, difficultyOverride, usedSignatures });
}

module.exports = {
  NUMIX_MAX_LIVES,
  NUMIX_DIFFICULTY_SPECS,
  getNumixDifficultySpecForDateKey,
  validateNumixChallenge,
  generateNumixForDateKey,
  getBackupNumixForDateKey,
};
