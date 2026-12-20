'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const gen = require('../memora_generator');
const memoraService = require('../memora_service');
const connectService = require('../connect_service');
const numixService = require('../numix_service');
const { createMemoraHandler } = require('../memora_handler');

function createMemoryFirestore() {
  const store = new Map();
  const clone = (v) => (v === undefined ? undefined : JSON.parse(JSON.stringify(v)));

  function makeDocRef(path) {
    return {
      id: path.split('/').pop(),
      path,
      collection: (sub) => makeCollectionRef(`${path}/${sub}`),
      async get() {
        const d = store.get(path);
        return {
          id: path.split('/').pop(),
          exists: d !== undefined,
          ref: makeDocRef(path),
          data: () => clone(d),
        };
      },
      async set(d) {
        store.set(path, clone(d));
      },
      async update(p) {
        if (!store.has(path)) throw new Error(`Missing ${path}`);
        store.set(path, { ...store.get(path), ...clone(p) });
      },
    };
  }

  function makeQuery(colPath, filters = []) {
    return {
      where(field, op, value) {
        assert.equal(op, '==');
        return makeQuery(colPath, [...filters, { field, value }]);
      },
      async get() {
        const prefix = `${colPath}/`;
        const docs = [];
        for (const [k, v] of store.entries()) {
          if (!k.startsWith(prefix)) continue;
          const rest = k.slice(prefix.length);
          if (rest.includes('/')) continue;
          if (filters.every((f) => v[f.field] === f.value)) {
            docs.push({ id: rest, exists: true, ref: makeDocRef(k), data: () => clone(v) });
          }
        }
        return { docs };
      },
    };
  }

  function makeCollectionRef(colPath) {
    return {
      doc: (id) => makeDocRef(`${colPath}/${id}`),
      where: (f, op, v) => makeQuery(colPath).where(f, op, v),
      get: () => makeQuery(colPath).get(),
    };
  }

  return {
    collection: (name) => makeCollectionRef(name),
    async runTransaction(fn) {
      const staged = [];
      const tx = {
        get: (ref) => ref.get(),
        set: (ref, data) => staged.push({ t: 'set', path: ref.path, data: clone(data) }),
        update: (ref, patch) => staged.push({ t: 'upd', path: ref.path, patch: clone(patch) }),
      };
      const out = await fn(tx);
      for (const s of staged) {
        if (s.t === 'set') store.set(s.path, s.data);
        else store.set(s.path, { ...store.get(s.path), ...s.patch });
      }
      return out;
    },
  };
}

test('Memora generator builds exact 3x4, 4x4, 4x5, and 5x6 pair layouts with backup recovery', () => {
  const specs = [
    { key: '2026-12-21', diff: 'easy', gridLabel: '3 × 4', pairs: 6 },
    { key: '2026-12-22', diff: 'medium', gridLabel: '4 × 4', pairs: 8 },
    { key: '2026-12-23', diff: 'hard', gridLabel: '4 × 5', pairs: 10 },
    { key: '2026-12-24', diff: 'expert', gridLabel: '5 × 6', pairs: 15 },
  ];
  for (const s of specs) {
    const bundle = gen.generateMemoraForDateKey({ dateKey: s.key });
    assert.equal(bundle.challenge.difficulty, s.diff);
    assert.equal(bundle.challenge.gridLabel, s.gridLabel);
    assert.equal(bundle.challenge.totalPairs, s.pairs);
    assert.equal(bundle.cards.length, s.pairs * 2);
    const check = gen.validateMemoraChallenge(
      gen.MEMORA_DIFFICULTY_SPECS[s.diff],
      bundle.cards
    );
    assert.equal(check.valid, true, check.reason);
  }
});

test('Memora keeps card layout hidden in public docs, resumes drafts, validates pairs & tie-breaks by moves', async () => {
  const db = createMemoryFirestore();
  const noonUtc = Date.UTC(2026, 11, 21, 6, 30, 0);
  await memoraService.publishDailyMemoraAtNoonIst({ db, nowMs: noonUtc, targetDays: 30 });

  // Public doc must NOT expose card layout before user starts
  const pubSnap = await db.collection('memora_challenges_public').doc('2026-12-21').get();
  assert.equal(pubSnap.exists, true);
  assert.equal(pubSnap.data().cards, undefined);

  const preState = await memoraService.getDailyState({
    db,
    uid: 'm1',
    displayName: 'Maya',
    nowMs: noonUtc + 1000,
  });
  assert.equal(preState.cards, null);

  // Start attempt -> receives cards & saves draft progress mid-game
  const started = await memoraService.startAttempt({
    db,
    uid: 'm1',
    displayName: 'Maya',
    nowMs: noonUtc + 2000,
  });
  assert.equal(started.cards.length, 12);

  // Build authentic matched pairs from cards
  const bySymbol = new Map();
  for (const c of started.cards) {
    if (!bySymbol.has(c.symbolId)) bySymbol.set(c.symbolId, []);
    bySymbol.get(c.symbolId).push(c.index);
  }
  const allPairs = Array.from(bySymbol.values());

  await memoraService.saveDraft({
    db,
    uid: 'm1',
    matchedPairs: allPairs.slice(0, 2),
    movesCount: 4,
    dateKey: '2026-12-21',
    nowMs: noonUtc + 8000,
  });

  // Resume restores saved matchedPairs and original startedAtMs
  const resumed = await memoraService.startAttempt({
    db,
    uid: 'm1',
    displayName: 'Maya',
    nowMs: noonUtc + 12_000,
  });
  assert.equal(resumed.attempt.resumed, true);
  assert.equal(resumed.attempt.startedAtMs, noonUtc + 2000);
  assert.equal(resumed.attempt.matchedPairs.length, 2);
  assert.equal(resumed.attempt.movesCount, 4);

  // Invalid mismatched pair rejected
  await assert.rejects(
    () =>
      memoraService.submitAttempt({
        db,
        uid: 'm1',
        displayName: 'Maya',
        matchedPairs: [[0, 0], ...allPairs.slice(1)],
        movesCount: 10,
        dateKey: '2026-12-21',
        nowMs: noonUtc + 22_000,
      }),
    (err) => err.code === 'invalid_solution'
  );

  // Valid submit at +22s (20s duration, 9 moves)
  const sub1 = await memoraService.submitAttempt({
    db,
    uid: 'm1',
    displayName: 'Maya',
    matchedPairs: allPairs,
    movesCount: 9,
    dateKey: '2026-12-21',
    nowMs: noonUtc + 22_000,
  });
  assert.equal(sub1.result.completionTimeMs, 20_000);
  assert.equal(sub1.result.movesCount, 9);

  // Duplicate attempt rejected
  await assert.rejects(
    () =>
      memoraService.startAttempt({
        db,
        uid: 'm1',
        displayName: 'Maya',
        nowMs: noonUtc + 25_000,
      }),
    (err) => err.code === 'already_completed'
  );

  // Player 2 matches same 20s duration with FEWER moves (7 moves) -> ties time, wins rank #1!
  await memoraService.startAttempt({
    db,
    uid: 'm2',
    displayName: 'Kiran',
    nowMs: noonUtc + 30_000,
  });
  await memoraService.submitAttempt({
    db,
    uid: 'm2',
    displayName: 'Kiran',
    matchedPairs: allPairs,
    movesCount: 7,
    dateKey: '2026-12-21',
    nowMs: noonUtc + 50_000,
  });

  const board = await memoraService.getLeaderboards({
    db,
    uid: 'm1',
    dateKey: '2026-12-21',
  });
  assert.deepEqual(
    board.globalEntries.map((e) => `${e.globalRank}:${e.displayName}:${e.movesCount}`),
    ['1:Kiran:7', '2:Maya:9']
  );

  // Isolated from Connect and Numix leaderboards
  assert.equal((await connectService.getLeaderboards({ db, uid: 'm1', dateKey: '2026-12-21' })).totalPlayers, 0);
  assert.equal((await numixService.getLeaderboards({ db, uid: 'm1', dateKey: '2026-12-21' })).totalPlayers, 0);
});

test('Memora HTTP handler requires valid Bearer token', async () => {
  const db = createMemoryFirestore();
  const handler = createMemoraHandler({
    verifyIdToken: async (t) => {
      if (t === 'tok') return { uid: 'umem', name: 'Dev' };
      throw new Error('bad');
    },
    getDb: () => db,
    nowProvider: () => Date.UTC(2026, 11, 21, 6, 30, 0),
  });
  const makeRes = () => ({
    statusCode: 200,
    body: null,
    status(c) {
      this.statusCode = c;
      return this;
    },
    set() {},
    json(b) {
      this.body = b;
    },
  });

  const r401 = makeRes();
  await handler({ method: 'POST', headers: {}, body: { action: 'getDailyState' } }, r401);
  assert.equal(r401.statusCode, 401);

  const r200 = makeRes();
  await handler(
    {
      method: 'POST',
      headers: { authorization: 'Bearer tok' },
      body: { action: 'getDailyState' },
    },
    r200
  );
  assert.equal(r200.statusCode, 200);
  assert.equal(r200.body.data.profile.uid, 'umem');
});
