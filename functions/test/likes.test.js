'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const connectService = require('../connect_service');
const numixService = require('../numix_service');
const memoraService = require('../memora_service');
const likesService = require('../game_likes_service');
const { createConnectHandler } = require('../connect_handler');
const { createNumixHandler } = require('../numix_handler');
const { createMemoraHandler } = require('../memora_handler');

function createLikesMemoryFirestore() {
  const store = new Map();
  let likesCollectionScans = 0;

  const clone = (val) =>
    val === undefined ? undefined : JSON.parse(JSON.stringify(val));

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
        if (!store.has(path)) throw new Error(`Missing doc: ${path}`);
        store.set(path, { ...store.get(path), ...clone(patch) });
      },
      async delete() {
        store.delete(path);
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
        if (colPath.endsWith('/likes')) {
          likesCollectionScans += 1;
        }
        const prefix = `${colPath}/`;
        const docs = [];
        for (const [k, v] of store.entries()) {
          if (!k.startsWith(prefix)) continue;
          const rest = k.slice(prefix.length);
          if (rest.includes('/')) continue;
          if (filters.every((f) => v[f.field] === f.value)) {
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
      doc: (id) => makeDocRef(`${colPath}/${id}`),
      where: (f, op, v) => makeQuery(colPath).where(f, op, v),
      get: () => makeQuery(colPath).get(),
    };
  }

  return {
    _store: store,
    getLikesCollectionScans: () => likesCollectionScans,
    collection: (name) => makeCollectionRef(name),
    async getAll(...refs) {
      return Promise.all(refs.map((r) => r.get()));
    },
    async runTransaction(fn) {
      const staged = [];
      const tx = {
        get: (ref) => ref.get(),
        set: (ref, data) =>
          staged.push({ type: 'set', path: ref.path, data: clone(data) }),
        update: (ref, patch) =>
          staged.push({ type: 'update', path: ref.path, patch: clone(patch) }),
        delete: (ref) => staged.push({ type: 'delete', path: ref.path }),
      };
      const out = await fn(tx);
      for (const s of staged) {
        if (s.type === 'set') {
          store.set(s.path, s.data);
        } else if (s.type === 'update') {
          const cur = store.get(s.path);
          if (!cur) throw new Error(`Missing doc in tx update: ${s.path}`);
          store.set(s.path, { ...cur, ...s.patch });
        } else if (s.type === 'delete') {
          store.delete(s.path);
        }
      }
      return out;
    },
  };
}

async function makeFriends(db, uidA, uidB) {
  await db
    .collection('game_friends')
    .doc(uidA)
    .collection('list')
    .doc(uidB)
    .set({ uid: uidB, createdAtMs: 1000 });
  await db
    .collection('game_friends')
    .doc(uidB)
    .collection('list')
    .doc(uidA)
    .set({ uid: uidA, createdAtMs: 1000 });
}

async function seedAllThreeGameResults(db, dateKey) {
  // Friends: u_alice <-> u_bob <-> u_carol (u_stranger is NOT a friend)
  await makeFriends(db, 'u_alice', 'u_bob');
  await makeFriends(db, 'u_alice', 'u_carol');
  await makeFriends(db, 'u_carol', 'u_bob');

  for (const [uid, name, init, sId] of [
    ['u_alice', 'Alice', 'A', '1000001'],
    ['u_bob', 'Bob', 'B', '1000002'],
    ['u_carol', 'Carol', 'C', '1000003'],
    ['u_stranger', 'Stranger', 'S', '1000004'],
  ]) {
    await db.collection('game_profiles').doc(uid).set({
      uid,
      displayName: name,
      avatarInitial: init,
      spenteeId: sId,
    });
  }

  // Connect results (Bob faster than Alice)
  await db.collection('game_results').doc(dateKey).collection('entries').doc('u_bob').set({
    uid: 'u_bob',
    displayName: 'Bob',
    avatarInitial: 'B',
    spenteeId: '1000002',
    completionTimeMs: 25000,
    completedAtMs: 100,
    likeCount: 0,
  });
  await db.collection('game_results').doc(dateKey).collection('entries').doc('u_alice').set({
    uid: 'u_alice',
    displayName: 'Alice',
    avatarInitial: 'A',
    spenteeId: '1000001',
    completionTimeMs: 32000,
    completedAtMs: 200,
    likeCount: 0,
  });
  await db.collection('game_results').doc(dateKey).collection('entries').doc('u_stranger').set({
    uid: 'u_stranger',
    displayName: 'Stranger',
    avatarInitial: 'S',
    spenteeId: '1000004',
    completionTimeMs: 19000,
    completedAtMs: 50,
    likeCount: 0,
  });

  // Numix results (Bob 6/6, Carol 5/6, Alice 4/6)
  await db.collection('numix_results').doc(dateKey).collection('entries').doc('u_bob').set({
    uid: 'u_bob',
    displayName: 'Bob',
    avatarInitial: 'B',
    spenteeId: '1000002',
    correctCount: 6,
    totalQuestions: 6,
    completionTimeMs: 40000,
    completedAtMs: 100,
    likeCount: 0,
  });
  await db.collection('numix_results').doc(dateKey).collection('entries').doc('u_carol').set({
    uid: 'u_carol',
    displayName: 'Carol',
    avatarInitial: 'C',
    spenteeId: '1000003',
    correctCount: 5,
    totalQuestions: 6,
    completionTimeMs: 35000,
    completedAtMs: 150,
    likeCount: 0,
  });
  await db.collection('numix_results').doc(dateKey).collection('entries').doc('u_alice').set({
    uid: 'u_alice',
    displayName: 'Alice',
    avatarInitial: 'A',
    spenteeId: '1000001',
    correctCount: 4,
    totalQuestions: 6,
    completionTimeMs: 30000,
    completedAtMs: 200,
    likeCount: 0,
  });

  // Memora results (Carol faster & fewer moves than Alice & Bob)
  await db.collection('memora_results').doc(dateKey).collection('entries').doc('u_carol').set({
    uid: 'u_carol',
    displayName: 'Carol',
    avatarInitial: 'C',
    spenteeId: '1000003',
    completionTimeMs: 22000,
    movesCount: 10,
    matchedPairsCount: 6,
    completedAtMs: 100,
    likeCount: 0,
  });
  await db.collection('memora_results').doc(dateKey).collection('entries').doc('u_bob').set({
    uid: 'u_bob',
    displayName: 'Bob',
    avatarInitial: 'B',
    spenteeId: '1000002',
    completionTimeMs: 28000,
    movesCount: 12,
    matchedPairsCount: 6,
    completedAtMs: 150,
    likeCount: 0,
  });
  await db.collection('memora_results').doc(dateKey).collection('entries').doc('u_alice').set({
    uid: 'u_alice',
    displayName: 'Alice',
    avatarInitial: 'A',
    spenteeId: '1000001',
    completionTimeMs: 35000,
    movesCount: 14,
    matchedPairsCount: 6,
    completedAtMs: 200,
    likeCount: 0,
  });
}

function invokeHttpHandler(handler, { token = 'tok_u_alice', body }) {
  return new Promise((resolve) => {
    const req = {
      method: 'POST',
      headers: token ? { authorization: `Bearer ${token}` } : {},
      body,
    };
    const res = {
      statusCode: 200,
      set() {},
      status(code) {
        this.statusCode = code;
        return this;
      },
      json(payload) {
        resolve({ statusCode: this.statusCode, payload });
      },
    };
    handler(req, res);
  });
}

test('Friends likes work across Connect, Numix, Memora without collection scans or rank changes', async () => {
  const db = createLikesMemoryFirestore();
  const dateKey = '2026-12-22';
  await seedAllThreeGameResults(db, dateKey);

  // Baseline Connect rankings before likes
  const beforeConnect = await connectService.getLeaderboards({
    db,
    uid: 'u_alice',
    dateKey,
  });
  assert.deepEqual(
    beforeConnect.globalEntries.map((e) => [e.uid, e.globalRank, e.completionTimeMs]),
    [
      ['u_stranger', 1, 19000],
      ['u_bob', 2, 25000],
      ['u_alice', 3, 32000],
    ]
  );
  // Global leaderboard exposes NO Like fields
  for (const g of beforeConnect.globalEntries) {
    assert.equal(g.likeCount, undefined);
    assert.equal(g.likedByCurrentUser, undefined);
    assert.equal(g.resultId, undefined);
  }
  assert.equal(db.getLikesCollectionScans(), 0);

  // Alice and Carol both like Bob's Connect, Numix, and Memora results
  for (const [game, svc] of [
    ['connect', connectService],
    ['numix', numixService],
    ['memora', memoraService],
  ]) {
    const r1 = await likesService.setResultLike({
      db,
      game,
      uid: 'u_alice',
      targetUid: 'u_bob',
      dateKey,
      liked: true,
      nowMs: 5000,
    });
    assert.equal(r1.likeCount, 1);
    assert.equal(r1.likedByCurrentUser, true);
    assert.equal(r1.resultId, `${game}_${dateKey}_u_bob`);

    // Duplicate like by Alice is blocked atomically
    await assert.rejects(
      () =>
        likesService.setResultLike({
          db,
          game,
          uid: 'u_alice',
          resultId: `${game}_${dateKey}_u_bob`,
          liked: true,
          nowMs: 5100,
        }),
      { code: 'already_liked', statusCode: 409 }
    );

    // Carol (another friend) likes the same result -> count becomes 2
    const r2 = await likesService.setResultLike({
      db,
      game,
      uid: 'u_carol',
      targetUid: 'u_bob',
      dateKey,
      liked: true,
      nowMs: 5200,
    });
    assert.equal(r2.likeCount, 2);
    assert.equal(r2.likedByCurrentUser, true);

    // Multi-device check: Alice's fresh leaderboard load shows count 2 + likedByCurrentUser=true
    const aliceBoard = await svc.getLeaderboards({ db, uid: 'u_alice', dateKey });
    const bobAsAliceSees = aliceBoard.friendEntries.find((e) => e.uid === 'u_bob');
    const selfAsAliceSees = aliceBoard.friendEntries.find((e) => e.uid === 'u_alice');
    assert.equal(bobAsAliceSees.likeCount, 2);
    assert.equal(bobAsAliceSees.likedByCurrentUser, true);
    assert.equal(bobAsAliceSees.resultId, `${game}_${dateKey}_u_bob`);
    assert.equal(selfAsAliceSees.likedByCurrentUser, false);

    // Zero collection scans of `likes` occurred when rendering leaderboards!
    assert.equal(db.getLikesCollectionScans(), 0);
  }

  // Ranking after Likes is 100% unchanged even though Bob has likes and Stranger has 0
  const afterConnect = await connectService.getLeaderboards({
    db,
    uid: 'u_alice',
    dateKey,
  });
  assert.deepEqual(
    afterConnect.globalEntries.map((e) => [e.uid, e.globalRank, e.completionTimeMs]),
    [
      ['u_stranger', 1, 19000],
      ['u_bob', 2, 25000],
      ['u_alice', 3, 32000],
    ]
  );
  assert.deepEqual(
    afterConnect.friendEntries.map((e) => [e.uid, e.globalRank]),
    [
      ['u_bob', 2],
      ['u_alice', 3],
    ]
  );

  // Alice unlikes Bob's Numix result -> count drops from 2 to 1; Carol's like stays intact
  const unlikeRes = await likesService.setResultLike({
    db,
    game: 'numix',
    uid: 'u_alice',
    targetUid: 'u_bob',
    dateKey,
    liked: false,
    nowMs: 6000,
  });
  assert.equal(unlikeRes.likeCount, 1);
  assert.equal(unlikeRes.likedByCurrentUser, false);

  const carolBoard = await numixService.getLeaderboards({
    db,
    uid: 'u_carol',
    dateKey,
  });
  const bobAsCarolSees = carolBoard.friendEntries.find((e) => e.uid === 'u_bob');
  assert.equal(bobAsCarolSees.likeCount, 1);
  assert.equal(bobAsCarolSees.likedByCurrentUser, true);
});

test('Likes block self-likes, non-friends, wrong-game result IDs, and unauthenticated requests', async () => {
  const db = createLikesMemoryFirestore();
  const dateKey = '2026-12-22';
  await seedAllThreeGameResults(db, dateKey);

  // Cannot like own result
  await assert.rejects(
    () =>
      likesService.setResultLike({
        db,
        game: 'connect',
        uid: 'u_alice',
        targetUid: 'u_alice',
        dateKey,
        liked: true,
      }),
    { code: 'self_like_not_allowed', statusCode: 400 }
  );

  // Cannot like non-friend's result (Stranger)
  await assert.rejects(
    () =>
      likesService.setResultLike({
        db,
        game: 'connect',
        uid: 'u_alice',
        targetUid: 'u_stranger',
        dateKey,
        liked: true,
      }),
    { code: 'not_friends', statusCode: 403 }
  );

  // Cannot pass mismatched game resultId
  await assert.rejects(
    () =>
      likesService.setResultLike({
        db,
        game: 'memora',
        uid: 'u_alice',
        resultId: `connect_${dateKey}_u_bob`,
        liked: true,
      }),
    { code: 'invalid_result_id', statusCode: 400 }
  );

  // HTTP handlers enforce auth and execute toggleResultLike cleanly for all 3 games
  for (const [game, createHandler] of [
    ['connect', createConnectHandler],
    ['numix', createNumixHandler],
    ['memora', createMemoraHandler],
  ]) {
    const handler = createHandler({
      verifyIdToken: async (tok) => {
        if (!tok.startsWith('tok_')) throw new Error('Invalid token');
        return { uid: tok.slice(4), name: 'Alice' };
      },
      getDb: () => db,
      logger: { error() {}, warn() {} },
    });

    const unauth = await invokeHttpHandler(handler, {
      token: '',
      body: { action: 'toggleResultLike', targetUid: 'u_bob', dateKey, liked: true },
    });
    assert.equal(unauth.statusCode, 401);

    const selfLike = await invokeHttpHandler(handler, {
      token: 'tok_u_alice',
      body: { action: 'likeResult', targetUid: 'u_alice', dateKey },
    });
    assert.equal(selfLike.statusCode, 400);
    assert.equal(selfLike.payload.error, 'self_like_not_allowed');

    const okLike = await invokeHttpHandler(handler, {
      token: 'tok_u_alice',
      body: {
        action: 'toggleResultLike',
        resultId: `${game}_${dateKey}_u_bob`,
        liked: true,
      },
    });
    assert.equal(okLike.statusCode, 200);
    assert.equal(okLike.payload.data.likeCount, 1);
    assert.equal(okLike.payload.data.likedByCurrentUser, true);

    const okUnlike = await invokeHttpHandler(handler, {
      token: 'tok_u_alice',
      body: {
        action: 'unlikeResult',
        targetUid: 'u_bob',
        dateKey,
      },
    });
    assert.equal(okUnlike.statusCode, 200);
    assert.equal(okUnlike.payload.data.likeCount, 0);
    assert.equal(okUnlike.payload.data.likedByCurrentUser, false);
  }
});
