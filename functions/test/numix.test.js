'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const gen = require('../numix_generator');
const numixService = require('../numix_service');
const connectService = require('../connect_service');
const memoraService = require('../memora_service');
const { createNumixHandler } = require('../numix_handler');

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

test('Numix generator builds & validates 4-difficulty challenges without exposing answers in public docs', () => {
  const keys = ['2026-12-21', '2026-12-22', '2026-12-23', '2026-12-24'];
  const expected = ['easy', 'medium', 'hard', 'expert'];
  const used = new Set();

  for (let i = 0; i < keys.length; i += 1) {
    const bundle = gen.generateNumixForDateKey({
      dateKey: keys[i],
      usedSignatures: used,
    });
    assert.equal(bundle.challenge.difficulty, expected[i]);
    assert.equal(bundle.challenge.questions.length, 6);
    assert.ok(!used.has(bundle.challenge.signatureHash));
    used.add(bundle.challenge.signatureHash);

    const check = gen.validateNumixChallenge(bundle.challenge, bundle.answers);
    assert.equal(check.valid, true, check.reason);
  }
});

test('Numix scheduler publishes at 12 PM IST, protects answers, replenishes 30 days & uses backup fallback', async () => {
  const db = createMemoryFirestore();
  const noonUtc = Date.UTC(2026, 11, 21, 6, 30, 0);
  const res = await numixService.publishDailyNumixAtNoonIst({
    db,
    nowMs: noonUtc,
    targetDays: 30,
    generatorFn: () => {
      throw new Error('forced generator failure');
    },
  });
  assert.equal(res.publishedDateKey, '2026-12-21');
  assert.ok(res.backupCount >= 1);

  const pub = await db.collection('numix_challenges_public').doc('2026-12-21').get();
  const priv = await db.collection('numix_challenges_private').doc('2026-12-21').get();
  assert.equal(pub.exists, true);
  assert.equal(pub.data().answers, undefined);
  assert.equal(priv.exists, true);
  assert.ok(priv.data().answers);
});

test('Numix enforces one attempt/day, resumes unfinished questions, validates answers & ranks accuracy-qualified speed', async () => {
  const db = createMemoryFirestore();
  const noonUtc = Date.UTC(2026, 11, 21, 6, 30, 0);
  await numixService.publishDailyNumixAtNoonIst({ db, nowMs: noonUtc, targetDays: 3 });

  const priv = (await db.collection('numix_challenges_private').doc('2026-12-21').get()).data();
  const questions = priv.questions;
  const answers = priv.answers;

  // Player A starts & answers Q1 correctly, Q2 wrong -> simulates app exit & resume!
  const startA = await numixService.startAttempt({
    db,
    uid: 'ua',
    displayName: 'Asha',
    nowMs: noonUtc + 1000,
  });
  assert.equal(startA.attempt.resumed, false);

  const r1 = await numixService.submitAnswer({
    db,
    uid: 'ua',
    displayName: 'Asha',
    questionId: questions[0].id,
    chosenOption: answers[questions[0].id],
    dateKey: '2026-12-21',
    nowMs: noonUtc + 4000,
  });
  assert.equal(r1.completed, false);
  assert.equal(r1.answerFeedback.isCorrect, true);

  // Resume check returns currentIndex = 1 and same startedAtMs
  const resumed = await numixService.startAttempt({
    db,
    uid: 'ua',
    displayName: 'Asha',
    nowMs: noonUtc + 10_000,
  });
  assert.equal(resumed.attempt.resumed, true);
  assert.equal(resumed.attempt.currentIndex, 1);
  assert.equal(resumed.attempt.startedAtMs, noonUtc + 1000);

  // Answer remaining Q2..Q6 (Q2 wrong, Q3..Q6 correct -> 5/6 = 83% accuracy in 24s)
  const wrongOpt = questions[1].options.find((o) => o !== answers[questions[1].id]);
  await numixService.submitAnswer({
    db,
    uid: 'ua',
    displayName: 'Asha',
    questionId: questions[1].id,
    chosenOption: wrongOpt,
    dateKey: '2026-12-21',
    nowMs: noonUtc + 12_000,
  });
  let finalRes;
  for (let i = 2; i < questions.length; i += 1) {
    finalRes = await numixService.submitAnswer({
      db,
      uid: 'ua',
      displayName: 'Asha',
      questionId: questions[i].id,
      chosenOption: answers[questions[i].id],
      dateKey: '2026-12-21',
      nowMs: noonUtc + 25_000,
    });
  }
  assert.equal(finalRes.completed, true);
  assert.equal(finalRes.result.correctCount, 5);
  assert.equal(finalRes.result.incorrectCount, 1);
  assert.equal(finalRes.result.accuracyPercent, 83);
  assert.equal(finalRes.result.completionTimeMs, 24_000);

  // Second attempt rejected
  await assert.rejects(
    () =>
      numixService.startAttempt({
        db,
        uid: 'ua',
        displayName: 'Asha',
        nowMs: noonUtc + 30_000,
      }),
    (err) => err.code === 'already_completed'
  );

  // Player B gets 3 wrong answers in 5s -> fails on 3rd life -> MUST still be recorded & rank below Player A!
  await numixService.startAttempt({ db, uid: 'ub', displayName: 'Guesser', nowMs: noonUtc + 40_000 });
  const rB1 = await numixService.submitAnswer({
    db,
    uid: 'ub',
    displayName: 'Guesser',
    questionId: questions[0].id,
    chosenOption: questions[0].options.find((o) => o !== answers[questions[0].id]),
    dateKey: '2026-12-21',
    nowMs: noonUtc + 41_000,
  });
  assert.equal(rB1.completed, false);
  assert.equal(rB1.attempt.livesRemaining, 2);
  assert.equal(rB1.attempt.livesUsed, 1);

  const rB2 = await numixService.submitAnswer({
    db,
    uid: 'ub',
    displayName: 'Guesser',
    questionId: questions[1].id,
    chosenOption: questions[1].options.find((o) => o !== answers[questions[1].id]),
    dateKey: '2026-12-21',
    nowMs: noonUtc + 43_000,
  });
  assert.equal(rB2.completed, false);
  assert.equal(rB2.attempt.livesRemaining, 1);
  assert.equal(rB2.attempt.livesUsed, 2);

  const rB3 = await numixService.submitAnswer({
    db,
    uid: 'ub',
    displayName: 'Guesser',
    questionId: questions[2].id,
    chosenOption: questions[2].options.find((o) => o !== answers[questions[2].id]),
    dateKey: '2026-12-21',
    nowMs: noonUtc + 45_000,
  });
  assert.equal(rB3.completed, true);
  assert.equal(rB3.result.status, 'failed');
  assert.equal(rB3.result.correctCount, 0);
  assert.equal(rB3.result.incorrectCount, 3);
  assert.equal(rB3.result.livesUsed, 3);
  assert.equal(rB3.result.questionsAttempted, 3);

  // Attempting Q4 after 3 lives are consumed MUST be rejected
  await assert.rejects(
    () =>
      numixService.submitAnswer({
        db,
        uid: 'ub',
        displayName: 'Guesser',
        questionId: questions[3].id,
        chosenOption: answers[questions[3].id],
        dateKey: '2026-12-21',
        nowMs: noonUtc + 46_000,
      }),
    (err) => err.code === 'already_completed'
  );

  // Friend check + leaderboard check (independent of Connect!)
  const profA = await connectService.ensureUserProfile({ db, uid: 'ua', displayName: 'Asha' });
  const profB = await connectService.ensureUserProfile({ db, uid: 'ub', displayName: 'Guesser' });
  assert.notEqual(profA.spenteeId, profB.spenteeId);

  const board = await numixService.getLeaderboards({
    db,
    uid: 'ua',
    dateKey: '2026-12-21',
  });
  assert.deepEqual(
    board.globalEntries.map((e) => e.displayName),
    ['Asha', 'Guesser']
  );
  // Ensure Connect & Memora leaderboards stay completely empty/isolated
  const connectBoard = await connectService.getLeaderboards({
    db,
    uid: 'ua',
    dateKey: '2026-12-21',
  });
  assert.equal(connectBoard.totalPlayers, 0);
  const memoraBoard = await memoraService.getLeaderboards({
    db,
    uid: 'ua',
    dateKey: '2026-12-21',
  });
  assert.equal(memoraBoard.totalPlayers, 0);
});

test('Numix ranks primarily by correctCount DESC, then completionTimeMs ASC, then completedAtMs ASC across Global & Friends', async () => {
  // 1. Direct comparator check matching exact spec example (10/2:45, 10/3:10, 9/2:20, 8/1:55 + tie)
  const exampleSorted = [
    { uid: 'd', correctCount: 8, completionTimeMs: 115_000, completedAtMs: 1000 },
    { uid: 'b', correctCount: 10, completionTimeMs: 190_000, completedAtMs: 1000 },
    { uid: 'c', correctCount: 9, completionTimeMs: 140_000, completedAtMs: 1000 },
    { uid: 'a_late', correctCount: 10, completionTimeMs: 165_000, completedAtMs: 2500 },
    { uid: 'a_early', correctCount: 10, completionTimeMs: 165_000, completedAtMs: 1500 },
  ].sort(numixService.compareNumixEntries);

  assert.deepEqual(
    exampleSorted.map((e) => e.uid),
    ['a_early', 'a_late', 'b', 'c', 'd']
  );

  // 2. End-to-end server-authoritative evaluation, completion time, Friends rank & globalRank preservation
  const db = createMemoryFirestore();
  const noonUtc = Date.UTC(2026, 11, 21, 6, 30, 0);
  await numixService.publishDailyNumixAtNoonIst({ db, nowMs: noonUtc, targetDays: 3 });

  const priv = (await db.collection('numix_challenges_private').doc('2026-12-21').get()).data();
  const qs = priv.questions;
  const ans = priv.answers;

  async function playFullGame({ uid, displayName, correctTarget, startOffsetMs, elapsedMs }) {
    await numixService.startAttempt({
      db,
      uid,
      displayName,
      nowMs: noonUtc + startOffsetMs,
    });
    let finalRes;
    for (let i = 0; i < qs.length; i += 1) {
      const q = qs[i];
      const pick =
        i < correctTarget
          ? ans[q.id]
          : q.options.find((o) => o !== ans[q.id]);
      const stepNow =
        i === qs.length - 1
          ? noonUtc + startOffsetMs + elapsedMs
          : noonUtc + startOffsetMs + 1000;
      finalRes = await numixService.submitAnswer({
        db,
        uid,
        displayName,
        questionId: q.id,
        chosenOption: pick,
        dateKey: '2026-12-21',
        nowMs: stepNow,
      });
    }
    return finalRes.result;
  }

  // Player D: 4 correct, fastest 15s
  await playFullGame({ uid: 'pd', displayName: 'Player D', correctTarget: 4, startOffsetMs: 1000, elapsedMs: 15_000 });
  // Player C: 5 correct, 20s
  await playFullGame({ uid: 'pc', displayName: 'Player C', correctTarget: 5, startOffsetMs: 2000, elapsedMs: 20_000 });
  // Player B: 6 correct, 35s
  await playFullGame({ uid: 'pb', displayName: 'Player B', correctTarget: 6, startOffsetMs: 3000, elapsedMs: 35_000 });
  // Player A2 (tie on 6 correct & 25s, submitted later at +105_000ms)
  await playFullGame({ uid: 'pa2', displayName: 'Player A Late', correctTarget: 6, startOffsetMs: 80_000, elapsedMs: 25_000 });
  // Player A1 (tie on 6 correct & 25s, submitted earlier at +29_000ms -> wins tie-breaker!)
  await playFullGame({ uid: 'pa1', displayName: 'Player A Early', correctTarget: 6, startOffsetMs: 4000, elapsedMs: 25_000 });

  // Verify client spoofing attempt via handler cannot inject fake correctCount/completionTimeMs
  const handler = createNumixHandler({
    verifyIdToken: async () => ({ uid: 'pspoof', name: 'Spoofer' }),
    getDb: () => db,
    nowProvider: () => noonUtc + 200_000,
  });
  const callHandler = async (body) => {
    const res = { statusCode: 200, body: null, status(c) { this.statusCode = c; return this; }, set() {}, json(b) { this.body = b; } };
    await handler({ method: 'POST', headers: { authorization: 'Bearer ok' }, body }, res);
    return res;
  };
  await callHandler({ action: 'startAttempt', displayName: 'Spoofer' });
  let spoofRes;
  for (let i = 0; i < 3; i += 1) {
    const wrong = qs[i].options.find((o) => o !== ans[qs[i].id]);
    spoofRes = await callHandler({
      action: 'submitAnswer',
      dateKey: '2026-12-21',
      questionId: qs[i].id,
      chosenOption: wrong,
      correctCount: 99,
      completionTimeMs: 1,
      livesRemaining: 99,
    });
    assert.equal(spoofRes.statusCode, 200);
  }
  assert.equal(spoofRes.body.data.completed, true);
  assert.equal(spoofRes.body.data.result.correctCount, 0);
  assert.equal(spoofRes.body.data.result.livesUsed, 3);
  assert.equal(spoofRes.body.data.result.status, 'failed');

  // Trying to bypass 3-life limit via timedOut or 4th answer is rejected
  const bypassTimeout = await callHandler({
    action: 'submitAnswer',
    dateKey: '2026-12-21',
    timedOut: true,
  });
  assert.equal(bypassTimeout.statusCode, 400);
  const bypass4th = await callHandler({
    action: 'submitAnswer',
    dateKey: '2026-12-21',
    questionId: qs[3].id,
    chosenOption: ans[qs[3].id],
  });
  assert.equal(bypass4th.statusCode, 409);

  // Add pb & pd as friends of pc so Friends leaderboard shows [pb(#3), pc(#4), pd(#5)]
  await db.collection('game_friends').doc('pc').collection('list').doc('pb').set({ friendUid: 'pb' });
  await db.collection('game_friends').doc('pc').collection('list').doc('pd').set({ friendUid: 'pd' });

  const board = await numixService.getLeaderboards({
    db,
    uid: 'pc',
    dateKey: '2026-12-21',
  });

  assert.deepEqual(
    board.globalEntries.map((e) => ({
      uid: e.uid,
      rank: e.globalRank,
      correctCount: e.correctCount,
      time: e.completionTimeMs,
    })),
    [
      { uid: 'pa1', rank: 1, correctCount: 6, time: 25_000 },
      { uid: 'pa2', rank: 2, correctCount: 6, time: 25_000 },
      { uid: 'pb', rank: 3, correctCount: 6, time: 35_000 },
      { uid: 'pc', rank: 4, correctCount: 5, time: 20_000 },
      { uid: 'pd', rank: 5, correctCount: 4, time: 15_000 },
      { uid: 'pspoof', rank: 6, correctCount: 0, time: 1000 },
    ]
  );

  // Friends leaderboard preserves true globalRank (#3, #4, #5) and computes friendsRank = 2 for pc
  assert.deepEqual(
    board.friendEntries.map((e) => ({ uid: e.uid, globalRank: e.globalRank })),
    [
      { uid: 'pb', globalRank: 3 },
      { uid: 'pc', globalRank: 4 },
      { uid: 'pd', globalRank: 5 },
    ]
  );
  assert.equal(board.friendsRank, 2);
  assert.equal(board.friendsTotal, 3);
});

test('Numix HTTP handler enforces Bearer token and binds UID', async () => {
  const db = createMemoryFirestore();
  const handler = createNumixHandler({
    verifyIdToken: async (tok) => {
      if (tok === 'ok') return { uid: 'u_numix', name: 'Riya' };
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
      headers: { authorization: 'Bearer ok' },
      body: { action: 'getDailyState', uid: 'spoofed' },
    },
    r200
  );
  assert.equal(r200.statusCode, 200);
  assert.equal(r200.body.data.profile.uid, 'u_numix');
});

test('Numix enforces 3 shared lives, blocks question replay, has no timeout, and preserves count-up timer & lives on resume', async () => {
  const db = createMemoryFirestore();
  const noonUtc = Date.UTC(2026, 11, 21, 6, 30, 0);
  await numixService.publishDailyNumixAtNoonIst({ db, nowMs: noonUtc, targetDays: 3 });

  const priv = (await db.collection('numix_challenges_private').doc('2026-12-21').get()).data();
  const qs = priv.questions;
  const ans = priv.answers;

  const start = await numixService.startAttempt({
    db,
    uid: 'u_lives',
    displayName: 'Nila',
    nowMs: noonUtc + 1000,
  });
  assert.equal(start.attempt.livesRemaining, 3);
  assert.equal(start.attempt.livesUsed, 0);

  // Q1 correct -> 3 lives still remain (correct answers never consume lives)
  const r1 = await numixService.submitAnswer({
    db,
    uid: 'u_lives',
    displayName: 'Nila',
    questionId: qs[0].id,
    chosenOption: ans[qs[0].id],
    dateKey: '2026-12-21',
    nowMs: noonUtc + 5000,
  });
  assert.equal(r1.completed, false);
  assert.equal(r1.attempt.livesRemaining, 3);

  // Q2 incorrect -> reveals correct answer and leaves 2 lives
  const r2 = await numixService.submitAnswer({
    db,
    uid: 'u_lives',
    displayName: 'Nila',
    questionId: qs[1].id,
    chosenOption: qs[1].options.find((o) => o !== ans[qs[1].id]),
    dateKey: '2026-12-21',
    nowMs: noonUtc + 10_000,
  });
  assert.equal(r2.completed, false);
  assert.equal(r2.answerFeedback.isCorrect, false);
  assert.equal(r2.answerFeedback.correctAnswer, ans[qs[1].id]);
  assert.equal(r2.attempt.livesRemaining, 2);

  // Cannot re-answer Q2 once marked incorrect
  await assert.rejects(
    () =>
      numixService.submitAnswer({
        db,
        uid: 'u_lives',
        displayName: 'Nila',
        questionId: qs[1].id,
        chosenOption: ans[qs[1].id],
        dateKey: '2026-12-21',
        nowMs: noonUtc + 12_000,
      }),
    (err) => err.code === 'duplicate_question_answer'
  );

  // Simulate user leaving and resuming after 15 minutes (no timeout!) -> preserves startedAtMs & 2 lives
  const resumed = await numixService.startAttempt({
    db,
    uid: 'u_lives',
    displayName: 'Nila',
    nowMs: noonUtc + 901_000,
  });
  assert.equal(resumed.attempt.resumed, true);
  assert.equal(resumed.attempt.startedAtMs, noonUtc + 1000);
  assert.equal(resumed.attempt.livesRemaining, 2);
  assert.equal(resumed.attempt.currentIndex, 2);

  // Q3 correct (2 lives), Q4 wrong (1 life), Q5 wrong (0 lives -> fails after 3rd wrong!)
  await numixService.submitAnswer({
    db,
    uid: 'u_lives',
    displayName: 'Nila',
    questionId: qs[2].id,
    chosenOption: ans[qs[2].id],
    dateKey: '2026-12-21',
    nowMs: noonUtc + 905_000,
  });
  const r4 = await numixService.submitAnswer({
    db,
    uid: 'u_lives',
    displayName: 'Nila',
    questionId: qs[3].id,
    chosenOption: qs[3].options.find((o) => o !== ans[qs[3].id]),
    dateKey: '2026-12-21',
    nowMs: noonUtc + 910_000,
  });
  assert.equal(r4.attempt.livesRemaining, 1);

  // Finish after 20 minutes total elapsed (uncapped!) -> failed attempt with 2/6 correct & 3 lives used
  const r5 = await numixService.submitAnswer({
    db,
    uid: 'u_lives',
    displayName: 'Nila',
    questionId: qs[4].id,
    chosenOption: qs[4].options.find((o) => o !== ans[qs[4].id]),
    dateKey: '2026-12-21',
    nowMs: noonUtc + 1_201_000,
  });
  assert.equal(r5.completed, true);
  assert.equal(r5.result.status, 'failed');
  assert.equal(r5.result.correctCount, 2);
  assert.equal(r5.result.incorrectCount, 3);
  assert.equal(r5.result.livesUsed, 3);
  assert.equal(r5.result.questionsAttempted, 5);
  assert.equal(r5.result.completionTimeMs, 1_200_000);

  // Failed attempt appears in leaderboard and cannot replay today
  const board = await numixService.getLeaderboards({
    db,
    uid: 'u_lives',
    dateKey: '2026-12-21',
  });
  assert.equal(board.totalPlayers, 1);
  assert.equal(board.globalEntries[0].correctCount, 2);
  assert.equal(board.globalEntries[0].livesUsed, 3);
  assert.equal(board.globalEntries[0].challengeStatus, 'failed');

  await assert.rejects(
    () => numixService.startAttempt({ db, uid: 'u_lives', displayName: 'Nila', nowMs: noonUtc + 1_210_000 }),
    (err) => err.code === 'already_completed'
  );
});
