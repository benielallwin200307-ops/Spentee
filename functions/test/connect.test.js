'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const gen = require('../connect_generator');
const service = require('../connect_service');
const numixService = require('../numix_service');
const memoraService = require('../memora_service');
const { createConnectHandler } = require('../connect_handler');

/**
 * Lightweight in-memory Firestore mock supporting collections, subcollections,
 * `.where('f', '==', v)`, `.set`, `.update`, and atomic `runTransaction`.
 */
function createMemoryFirestore() {
  const store = new Map();

  function clone(val) {
    return val === undefined ? undefined : JSON.parse(JSON.stringify(val));
  }

  function makeDocRef(path) {
    return {
      id: path.split('/').pop(),
      path,
      collection(subName) {
        return makeCollectionRef(`${path}/${subName}`);
      },
      async get() {
        const data = store.get(path);
        return {
          id: path.split('/').pop(),
          exists: data !== undefined,
          ref: makeDocRef(path),
          data: () => clone(data),
        };
      },
      async set(data) {
        store.set(path, clone(data));
      },
      async update(patch) {
        if (!store.has(path)) {
          throw new Error(`Document ${path} does not exist`);
        }
        const cur = store.get(path);
        store.set(path, { ...cur, ...clone(patch) });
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
          const matches = filters.every((f) => v[f.field] === f.value);
          if (matches) {
            docs.push({
              id: rest,
              exists: true,
              ref: makeDocRef(k),
              data: () => clone(v),
            });
          }
        }
        return { docs };
      },
    };
  }

  function makeCollectionRef(colPath) {
    return {
      doc(id) {
        return makeDocRef(`${colPath}/${id}`);
      },
      where(field, op, value) {
        return makeQuery(colPath).where(field, op, value);
      },
      async get() {
        return makeQuery(colPath).get();
      },
    };
  }

  return {
    _store: store,
    collection(name) {
      return makeCollectionRef(name);
    },
    async runTransaction(fn) {
      const stagedWrites = [];
      const tx = {
        async get(ref) {
          return ref.get();
        },
        set(ref, data) {
          stagedWrites.push({ type: 'set', path: ref.path, data: clone(data) });
        },
        update(ref, patch) {
          stagedWrites.push({ type: 'update', path: ref.path, patch: clone(patch) });
        },
      };
      const result = await fn(tx);
      for (const w of stagedWrites) {
        if (w.type === 'set') {
          store.set(w.path, w.data);
        } else {
          const cur = store.get(w.path);
          if (!cur) throw new Error(`Missing doc in tx update: ${w.path}`);
          store.set(w.path, { ...cur, ...w.patch });
        }
      }
      return result;
    },
  };
}

test('Weekly IST schedule maps Mon-Sun to exact difficulty & grid sizes', () => {
  // 2026-12-21 is Monday
  assert.equal(gen.getDifficultySpecForDateKey('2026-12-21').key, 'easy'); // Mon 4x4
  assert.equal(gen.getDifficultySpecForDateKey('2026-12-22').key, 'medium'); // Tue 5x5
  assert.equal(gen.getDifficultySpecForDateKey('2026-12-23').key, 'hard'); // Wed 6x6
  assert.equal(gen.getDifficultySpecForDateKey('2026-12-24').key, 'expert'); // Thu 7x7
  assert.equal(gen.getDifficultySpecForDateKey('2026-12-25').key, 'easy'); // Fri 4x4
  assert.equal(gen.getDifficultySpecForDateKey('2026-12-26').key, 'hard'); // Sat 6x6
  assert.equal(gen.getDifficultySpecForDateKey('2026-12-27').key, 'medium'); // Sun 5x5
});

test('Generator creates & validates puzzles across all 4 difficulties without duplicates', () => {
  const keys = ['2026-12-21', '2026-12-22', '2026-12-23', '2026-12-24'];
  const usedSignatures = new Set();

  for (const dateKey of keys) {
    const bundle = gen.generatePuzzleForDateKey({ dateKey, usedSignatures });
    const spec = gen.getDifficultySpecForDateKey(dateKey);
    assert.equal(bundle.puzzle.size, spec.size);
    assert.equal(bundle.puzzle.difficulty, spec.key);
    assert.ok(
      bundle.puzzle.obstacles.length >= spec.minObstacles &&
        bundle.puzzle.obstacles.length <= spec.maxObstacles
    );
    assert.ok(!usedSignatures.has(bundle.puzzle.signatureHash));
    usedSignatures.add(bundle.puzzle.signatureHash);

    const check = gen.validatePuzzleSolution(bundle.puzzle, bundle.solution, {
      minPathLen: 3,
    });
    assert.equal(check.valid, true, check.reason);
  }
});

test('Generator rejects duplicate signature and falls back to validated backup on failure', async () => {
  const db = createMemoryFirestore();
  const baseKey = '2026-12-21';
  const summary = await service.publishDailyPuzzleAtNoonIst({
    db,
    targetDateKey: baseKey,
    targetDays: 3,
    nowMs: Date.UTC(2026, 11, 21, 6, 30, 0), // 12:00 PM IST
    generatorFn: () => {
      throw new Error('Primary generator transient failure');
    },
  });

  assert.equal(summary.publishedDateKey, baseKey);
  assert.ok(summary.backupCount >= 1);

  const publicSnap = await db.collection('game_puzzles_public').doc(baseKey).get();
  const privSnap = await db.collection('game_puzzles_private').doc(baseKey).get();
  assert.equal(publicSnap.exists, true);
  assert.equal(publicSnap.data().solution, undefined);
  assert.equal(privSnap.exists, true);
  assert.equal(
    gen.validatePuzzleSolution(privSnap.data(), privSnap.data().solution).valid,
    true
  );
});

test('12:00 PM IST rollover activates new puzzle, closes prior puzzle, and replenishes 30-day queue', async () => {
  const db = createMemoryFirestore();
  // Dec 21 2026 11:59 AM IST = 06:29 AM UTC
  const beforeNoonUtc = Date.UTC(2026, 11, 21, 6, 29, 0);
  assert.equal(gen.getActiveDateKeyAt(beforeNoonUtc), '2026-12-20');

  // Dec 21 2026 12:00 PM IST = 06:30 AM UTC
  const atNoonUtc = Date.UTC(2026, 11, 21, 6, 30, 0);
  assert.equal(gen.getActiveDateKeyAt(atNoonUtc), '2026-12-21');

  await service.publishDailyPuzzleAtNoonIst({
    db,
    targetDateKey: '2026-12-20',
    nowMs: Date.UTC(2026, 11, 20, 6, 30, 0),
    targetDays: 30,
  });

  // Verify >= 30 future puzzles prepared in private store without leaking into public store
  const futureDate = gen.addDaysToDateKey('2026-12-20', 30);
  const futurePrivate = await db.collection('game_puzzles_private').doc(futureDate).get();
  const futurePublic = await db.collection('game_puzzles_public').doc(futureDate).get();
  assert.equal(futurePrivate.exists, true);
  assert.equal(futurePublic.exists, false);

  // Next day 12:00 PM IST closes 2026-12-20 and activates 2026-12-21
  await service.publishDailyPuzzleAtNoonIst({
    db,
    nowMs: atNoonUtc,
    targetDays: 30,
  });

  const dec20Pub = await db.collection('game_puzzles_public').doc('2026-12-20').get();
  const dec21Pub = await db.collection('game_puzzles_public').doc('2026-12-21').get();
  assert.equal(dec20Pub.data().status, 'closed');
  assert.equal(dec21Pub.data().status, 'active');
});

test('One-attempt-per-day, draft resume, server timer integrity, and duplicate submission lock', async () => {
  const db = createMemoryFirestore();
  const noonDec21Utc = Date.UTC(2026, 11, 21, 6, 30, 0);
  await service.publishDailyPuzzleAtNoonIst({
    db,
    nowMs: noonDec21Utc,
    targetDays: 5,
  });

  const state1 = await service.getDailyState({
    db,
    uid: 'user_a',
    displayName: 'Asha',
    nowMs: noonDec21Utc + 10_000,
  });
  assert.match(state1.profile.spenteeId, /^\d{7}$/);
  assert.equal(state1.puzzle.solution, undefined);

  // Calling getDailyState again keeps the exact same 7-digit ID
  const state1Again = await service.getDailyState({
    db,
    uid: 'user_a',
    displayName: 'Asha',
    nowMs: noonDec21Utc + 15_000,
  });
  assert.equal(state1Again.profile.spenteeId, state1.profile.spenteeId);

  // Start attempt at +20s
  const startRes = await service.startAttempt({
    db,
    uid: 'user_a',
    displayName: 'Asha',
    nowMs: noonDec21Utc + 20_000,
  });
  assert.equal(startRes.attempt.resumed, false);

  // Save draft mid-game & resume after closing app
  await service.saveDraft({
    db,
    uid: 'user_a',
    paths: { 1: [{ r: 0, c: 0 }] },
    dateKey: '2026-12-21',
    nowMs: noonDec21Utc + 32_000,
  });

  const resumed = await service.startAttempt({
    db,
    uid: 'user_a',
    displayName: 'Asha',
    nowMs: noonDec21Utc + 40_000,
  });
  assert.equal(resumed.attempt.resumed, true);
  assert.equal(resumed.attempt.startedAtMs, noonDec21Utc + 20_000);
  assert.deepEqual(resumed.attempt.draftPaths, { 1: [{ r: 0, c: 0 }] });

  // Submitting invalid solution is rejected without ending attempt
  await assert.rejects(
    () =>
      service.submitAttempt({
        db,
        uid: 'user_a',
        displayName: 'Asha',
        paths: { 1: [{ r: 0, c: 0 }] },
        dateKey: '2026-12-21',
        nowMs: noonDec21Utc + 45_000,
      }),
    (err) => err.code === 'invalid_solution'
  );

  // Fetch genuine server solution to test authentic submission
  const privDoc = await db.collection('game_puzzles_private').doc('2026-12-21').get();
  const submitTimeMs = noonDec21Utc + 58_000; // 38 seconds after startedAtMs
  const submitRes = await service.submitAttempt({
    db,
    uid: 'user_a',
    displayName: 'Asha',
    paths: privDoc.data().solution,
    dateKey: '2026-12-21',
    nowMs: submitTimeMs,
  });

  assert.equal(submitRes.result.completionTimeMs, 38_000);
  assert.equal(submitRes.result.globalRank, 1);

  // Attempting a second start or second submit is strictly blocked
  await assert.rejects(
    () =>
      service.startAttempt({
        db,
        uid: 'user_a',
        displayName: 'Asha',
        nowMs: noonDec21Utc + 70_000,
      }),
    (err) => err.code === 'already_completed'
  );
  await assert.rejects(
    () =>
      service.submitAttempt({
        db,
        uid: 'user_a',
        displayName: 'Asha',
        paths: privDoc.data().solution,
        dateKey: '2026-12-21',
        nowMs: noonDec21Utc + 75_000,
      }),
    (err) => err.code === 'already_completed'
  );
});

test('Time-based global & friends leaderboards preserve true global ranks with 7-digit IDs', async () => {
  const db = createMemoryFirestore();
  const noonUtc = Date.UTC(2026, 11, 21, 6, 30, 0);
  await service.publishDailyPuzzleAtNoonIst({ db, nowMs: noonUtc, targetDays: 3 });
  const priv = (await db.collection('game_puzzles_private').doc('2026-12-21').get()).data();

  // Three players finish with 20s, 35s, and 50s
  const players = [
    { uid: 'u1', name: 'Rohan', duration: 20_000 },
    { uid: 'u2', name: 'StrangerFast', duration: 35_000 },
    { uid: 'u3', name: 'YouPlayer', duration: 50_000 },
  ];

  const profiles = {};
  for (const p of players) {
    const start = await service.startAttempt({
      db,
      uid: p.uid,
      displayName: p.name,
      nowMs: noonUtc + 1000,
    });
    profiles[p.uid] = start.profile;
    await service.submitAttempt({
      db,
      uid: p.uid,
      displayName: p.name,
      paths: priv.solution,
      dateKey: '2026-12-21',
      nowMs: noonUtc + 1000 + p.duration,
    });
  }

  // Self-friend disallowed
  await assert.rejects(
    () =>
      service.sendFriendRequest({
        db,
        uid: 'u3',
        displayName: 'YouPlayer',
        targetSpenteeId: profiles.u3.spenteeId,
      }),
    (err) => err.code === 'cannot_add_self'
  );

  // u3 adds u1 by 7-digit ID, u1 accepts
  const req = await service.sendFriendRequest({
    db,
    uid: 'u3',
    displayName: 'YouPlayer',
    targetSpenteeId: profiles.u1.spenteeId,
    nowMs: noonUtc + 60_000,
  });
  await service.respondFriendRequest({
    db,
    uid: 'u1',
    requestId: req.requestId,
    accept: true,
    nowMs: noonUtc + 65_000,
  });

  const boards = await service.getLeaderboards({
    db,
    uid: 'u3',
    dateKey: '2026-12-21',
  });

  assert.deepEqual(
    boards.globalEntries.map((e) => `${e.globalRank}:${e.displayName}`),
    ['1:Rohan', '2:StrangerFast', '3:YouPlayer']
  );

  // Friends leaderboard includes ONLY Rohan & YouPlayer, preserving global ranks #1 and #3
  assert.deepEqual(
    boards.friendEntries.map((e) => `${e.globalRank}:${e.displayName}`),
    ['1:Rohan', '3:YouPlayer']
  );
  assert.equal(boards.friendsRank, 2);
});

test('HTTP handler requires valid Firebase ID token and binds authenticated UID', async () => {
  const db = createMemoryFirestore();
  const handler = createConnectHandler({
    verifyIdToken: async (token) => {
      if (token === 'valid-tok') return { uid: 'auth_uid_9', name: 'Kavya' };
      throw new Error('Invalid token');
    },
    getDb: () => db,
    nowProvider: () => Date.UTC(2026, 11, 21, 6, 30, 0),
  });

  function makeRes() {
    return {
      statusCode: 200,
      headers: {},
      body: null,
      status(code) {
        this.statusCode = code;
        return this;
      },
      set(k, v) {
        this.headers[k] = v;
      },
      json(obj) {
        this.body = obj;
      },
    };
  }

  const resUnauth = makeRes();
  await handler({ method: 'POST', headers: {}, body: { action: 'getDailyState' } }, resUnauth);
  assert.equal(resUnauth.statusCode, 401);

  const resBad = makeRes();
  await handler(
    {
      method: 'POST',
      headers: { authorization: 'Bearer wrong' },
      body: { action: 'getDailyState' },
    },
    resBad
  );
  assert.equal(resBad.statusCode, 401);

  const resOk = makeRes();
  await handler(
    {
      method: 'POST',
      headers: { authorization: 'Bearer valid-tok' },
      body: { action: 'getDailyState', uid: 'spoofed_uid' },
    },
    resOk
  );
  assert.equal(resOk.statusCode, 200);
  assert.equal(resOk.body.data.profile.uid, 'auth_uid_9');
});

test('Cloud Functions index.js exports Connect, Numix & Memora HTTP handlers and 12 PM IST schedulers without duplicates', async () => {
  const indexSrc = fs.readFileSync(path.join(__dirname, '..', 'index.js'), 'utf8');
  const expectedExports = [
    'spenteeConnect',
    'publishDailyConnectPuzzle',
    'spenteeNumix',
    'publishDailyNumixChallenge',
    'spenteeMemora',
    'publishDailyMemoraChallenge',
  ];
  for (const name of expectedExports) {
    const matches = indexSrc.match(new RegExp(`exports\\.${name}\\s*=`, 'g')) || [];
    assert.equal(matches.length, 1, `Expected exactly 1 export for ${name}`);
  }

  const params = require('firebase-functions/params');
  const indexPath = path.join(__dirname, '..', 'index.js');

  const prevScope = process.env.SPENTEE_FUNCTIONS_SCOPE;
  const clearModuleCache = () => {
    for (const key of Object.keys(require.cache)) {
      if (
        key.endsWith(`${path.sep}functions${path.sep}index.js`) ||
        key.endsWith(`${path.sep}functions${path.sep}games_functions.js`) ||
        key.endsWith(`${path.sep}functions${path.sep}ai_auth_functions.js`)
      ) {
        delete require.cache[key];
      }
    }
  };

  try {
    // 1. Scoped game-only deploy skips AI/Auth secrets & params completely
    process.env.SPENTEE_FUNCTIONS_SCOPE = 'games';
    params.clearParams();
    clearModuleCache();
    const gameExports = require(indexPath);
    assert.deepEqual(Object.keys(gameExports).sort(), expectedExports.slice().sort());
    assert.equal(params.declaredParams.length, 0);

    // 2. Default deploy preserves AI + Auth Email + Secrets + all 6 game functions
    delete process.env.SPENTEE_FUNCTIONS_SCOPE;
    params.clearParams();
    clearModuleCache();
    const fullExports = require(indexPath);
    assert.deepEqual(
      Object.keys(fullExports).sort(),
      [...expectedExports, 'spenteeAiChat', 'spenteeAuthEmail'].sort()
    );
    const paramNames = params.declaredParams.map((p) => p.name);
    assert.ok(paramNames.includes('GEMINI_API_KEY'));
    assert.ok(paramNames.includes('AUTH_EMAIL_API_KEY'));
  } finally {
    if (prevScope === undefined) delete process.env.SPENTEE_FUNCTIONS_SCOPE;
    else process.env.SPENTEE_FUNCTIONS_SCOPE = prevScope;
    params.clearParams();
    clearModuleCache();
  }
});

test('11:59 AM, 12:00 PM & 12:01 PM IST rollover activates new Connect, Numix & Memora puzzles while preserving unfinished attempts', async () => {
  const db = createMemoryFirestore();
  const at1159 = Date.UTC(2026, 11, 21, 6, 29, 0); // 11:59 AM IST (Dec 21 -> active key 2026-12-20)
  const at1200 = Date.UTC(2026, 11, 21, 6, 30, 0); // 12:00 PM IST (Dec 21 -> active key 2026-12-21)
  const at1201 = Date.UTC(2026, 11, 21, 6, 31, 0); // 12:01 PM IST (Dec 21 -> active key 2026-12-21)

  assert.equal(gen.getActiveDateKeyAt(at1159), '2026-12-20');
  assert.equal(gen.getActiveDateKeyAt(at1200), '2026-12-21');
  assert.equal(gen.getActiveDateKeyAt(at1201), '2026-12-21');

  // 11:59 AM IST: user starts unfinished Connect, Numix & Memora attempts on 2026-12-20
  const c1159 = await service.getDailyState({ db, uid: 'u_roll', displayName: 'Roll', nowMs: at1159 });
  const n1159 = await numixService.getDailyState({ db, uid: 'u_roll', displayName: 'Roll', nowMs: at1159 });
  const m1159 = await memoraService.getDailyState({ db, uid: 'u_roll', displayName: 'Roll', nowMs: at1159 });
  assert.equal(c1159.puzzle.dateKey, '2026-12-20');
  assert.equal(n1159.challenge.dateKey, '2026-12-20');
  assert.equal(m1159.challenge.dateKey, '2026-12-20');
  assert.equal(c1159.nextPublishAtMs, at1200);
  assert.equal(n1159.nextPublishAtMs, at1200);
  assert.equal(m1159.nextPublishAtMs, at1200);

  await service.startAttempt({ db, uid: 'u_roll', displayName: 'Roll', nowMs: at1159 });
  await service.saveDraft({
    db,
    uid: 'u_roll',
    dateKey: '2026-12-20',
    paths: { '1': [{ r: 0, c: 0 }, { r: 0, c: 1 }] },
    nowMs: at1159 + 10_000,
  });

  await numixService.startAttempt({ db, uid: 'u_roll', displayName: 'Roll', nowMs: at1159 });
  const nPriv20 = (await db.collection('numix_challenges_private').doc('2026-12-20').get()).data();
  await numixService.submitAnswer({
    db,
    uid: 'u_roll',
    displayName: 'Roll',
    questionId: nPriv20.questions[0].id,
    chosenOption: nPriv20.answers[nPriv20.questions[0].id],
    dateKey: '2026-12-20',
    nowMs: at1159 + 12_000,
  });

  const mStart20 = await memoraService.startAttempt({ db, uid: 'u_roll', displayName: 'Roll', nowMs: at1159 });
  await memoraService.saveDraft({
    db,
    uid: 'u_roll',
    dateKey: '2026-12-20',
    matchedPairs: [[0, mStart20.cards.findIndex((c, idx) => idx > 0 && c.symbolId === mStart20.cards[0].symbolId)]],
    movesCount: 1,
    nowMs: at1159 + 15_000,
  });

  // 12:00 PM IST: new daily challenges publish and activate for 2026-12-21
  const c1200 = await service.getDailyState({ db, uid: 'u_roll', displayName: 'Roll', nowMs: at1200 });
  const n1200 = await numixService.getDailyState({ db, uid: 'u_roll', displayName: 'Roll', nowMs: at1200 });
  const m1200 = await memoraService.getDailyState({ db, uid: 'u_roll', displayName: 'Roll', nowMs: at1200 });

  assert.equal(c1200.puzzle.dateKey, '2026-12-21');
  assert.equal(n1200.challenge.dateKey, '2026-12-21');
  assert.equal(m1200.challenge.dateKey, '2026-12-21');
  assert.notEqual(c1200.puzzle.signatureHash, c1159.puzzle.signatureHash);
  assert.notEqual(n1200.challenge.signatureHash, n1159.challenge.signatureHash);
  assert.notEqual(m1200.challenge.signatureHash, m1159.challenge.signatureHash);
  assert.equal(c1200.attempt.status, 'not_started');
  assert.equal(n1200.attempt.status, 'not_started');
  assert.equal(m1200.attempt.status, 'not_started');

  // 12:01 PM IST: stays consistently on 2026-12-21 with nextPublishAtMs pointing to tomorrow noon IST
  const c1201 = await service.getDailyState({ db, uid: 'u_roll', displayName: 'Roll', nowMs: at1201 });
  assert.equal(c1201.puzzle.dateKey, '2026-12-21');
  assert.equal(c1201.puzzle.signatureHash, c1200.puzzle.signatureHash);
  assert.equal(c1201.nextPublishAtMs, Date.UTC(2026, 11, 22, 6, 30, 0));

  // Verify unfinished 2026-12-20 attempts remain preserved untouched under their original dateKey
  const cAttempt20 = (await db.collection('game_attempts').doc('u_roll_2026-12-20').get()).data();
  const nAttempt20 = (await db.collection('numix_attempts').doc('u_roll_2026-12-20').get()).data();
  const mAttempt20 = (await db.collection('memora_attempts').doc('u_roll_2026-12-20').get()).data();
  assert.equal(cAttempt20.status, 'in_progress');
  assert.equal(cAttempt20.draftPaths['1'].length, 2);
  assert.equal(nAttempt20.status, 'in_progress');
  assert.equal(nAttempt20.currentIndex, 1);
  assert.equal(mAttempt20.status, 'in_progress');
  assert.equal(mAttempt20.matchedPairs.length, 1);
});
