'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { createIosDemandHandler } = require('../ios_demand_handler');
const { SlidingWindowRateLimiter } = require('../rate_limiter');

function createMockFirestore() {
  const store = new Map();

  function makeDocRef(collectionName, docId) {
    const pathKey = `${collectionName}/${docId}`;
    return {
      path: pathKey,
      async get() {
        const data = store.get(pathKey);
        return {
          exists: data !== undefined,
          data: () => (data ? { ...data } : undefined),
        };
      },
    };
  }

  return {
    collection(collectionName) {
      return {
        doc(docId) {
          return makeDocRef(collectionName, docId);
        },
      };
    },
    async runTransaction(fn) {
      const staged = new Map();
      const tx = {
        async get(ref) {
          const data = staged.has(ref.path)
            ? staged.get(ref.path)
            : store.get(ref.path);
          return {
            exists: data !== undefined,
            data: () => (data ? { ...data } : undefined),
          };
        },
        set(ref, data, opts = {}) {
          const prev = staged.has(ref.path)
            ? staged.get(ref.path)
            : store.get(ref.path);
          if (opts.merge && prev) {
            staged.set(ref.path, { ...prev, ...data });
          } else {
            staged.set(ref.path, { ...data });
          }
        },
      };
      const result = await fn(tx);
      for (const [k, v] of staged.entries()) {
        store.set(k, v);
      }
      return result;
    },
  };
}

function createMockRes() {
  const headers = {};
  let statusCode = 200;
  let body = null;
  return {
    set(k, v) {
      headers[k.toLowerCase()] = v;
    },
    status(code) {
      statusCode = code;
      return this;
    },
    json(payload) {
      body = payload;
      return this;
    },
    send(payload) {
      body = payload;
      return this;
    },
    get statusCode() {
      return statusCode;
    },
    get body() {
      return body;
    },
    get headers() {
      return headers;
    },
  };
}

test('Isolated ios-demand codebase exports only spenteeIosDemand with zero secret params or Gemini dependencies', () => {
  const params = require('firebase-functions/params');
  params.clearParams();

  const indexExports = require('../index');
  assert.deepEqual(Object.keys(indexExports), ['spenteeIosDemand']);
  assert.equal(params.declaredParams.length, 0);

  const rootDir = path.join(__dirname, '..');
  const jsFiles = [
    'index.js',
    'ios_demand_functions.js',
    'ios_demand_handler.js',
    'ios_demand_service.js',
    'rate_limiter.js',
  ];
  for (const file of jsFiles) {
    const src = fs.readFileSync(path.join(rootDir, file), 'utf8');
    assert.equal(/GEMINI|AUTH_EMAIL_API_KEY|defineSecret|ai_auth_functions|proxy_core/i.test(src), false, `Unexpected secret or AI dependency in ${file}`);
  }
});

test('GET returns 0 initially and POST increments unique votes with duplicate protection', async () => {
  const db = createMockFirestore();
  const handler = createIosDemandHandler({
    getDb: () => db,
    enforceAppCheck: () => false,
    enforceOriginCheck: () => true,
  });

  // 1. Initial GET -> 0 votes
  const res0 = createMockRes();
  await handler(
    {
      method: 'GET',
      headers: { origin: 'https://spentee.com', 'x-forwarded-for': '1.2.3.4' },
      query: { visitorId: 'visitor_uuid_1234567890123' },
    },
    res0
  );
  assert.equal(res0.statusCode, 200);
  assert.equal(res0.body.totalVotes, 0);
  assert.equal(res0.body.hasVoted, false);

  // 2. First POST from visitor A -> 1 vote
  const res1 = createMockRes();
  await handler(
    {
      method: 'POST',
      headers: { origin: 'https://spentee.com', 'x-forwarded-for': '1.2.3.4' },
      body: { visitorId: 'visitor_uuid_1234567890123' },
    },
    res1
  );
  assert.equal(res1.statusCode, 200);
  assert.equal(res1.body.voted, true);
  assert.equal(res1.body.alreadyVoted, false);
  assert.equal(res1.body.totalVotes, 1);

  // 3. Duplicate POST from visitor A -> still 1 vote
  const resDup = createMockRes();
  await handler(
    {
      method: 'POST',
      headers: { origin: 'https://spentee.com', 'x-forwarded-for': '1.2.3.4' },
      body: { visitorId: 'visitor_uuid_1234567890123' },
    },
    resDup
  );
  assert.equal(resDup.statusCode, 200);
  assert.equal(resDup.body.voted, false);
  assert.equal(resDup.body.alreadyVoted, true);
  assert.equal(resDup.body.totalVotes, 1);

  // 4. Second POST from visitor B -> 2 votes
  const res2 = createMockRes();
  await handler(
    {
      method: 'POST',
      headers: { origin: 'https://spentee.com', 'x-forwarded-for': '5.6.7.8' },
      body: { visitorId: 'visitor_uuid_9999999999999' },
    },
    res2
  );
  assert.equal(res2.statusCode, 200);
  assert.equal(res2.body.voted, true);
  assert.equal(res2.body.totalVotes, 2);

  // 5. GET with visitor A confirms hasVoted=true and totalVotes=2
  const resCheck = createMockRes();
  await handler(
    {
      method: 'GET',
      headers: { origin: 'https://spentee.com', 'x-forwarded-for': '1.2.3.4' },
      query: { visitorId: 'visitor_uuid_1234567890123' },
    },
    resCheck
  );
  assert.equal(resCheck.statusCode, 200);
  assert.equal(resCheck.body.totalVotes, 2);
  assert.equal(resCheck.body.hasVoted, true);
});

test('POST enforces App Check when enabled, validates visitorId, and rate-limits floods', async () => {
  const db = createMockFirestore();
  const handler = createIosDemandHandler({
    getDb: () => db,
    enforceAppCheck: () => true,
    verifyAppCheckToken: async (token) => {
      if (token !== 'valid-app-check-token') {
        throw new Error('invalid');
      }
      return { appId: 'web-app' };
    },
    postMinuteLimiter: new SlidingWindowRateLimiter({
      windowMs: 60 * 1000,
      maxRequests: 2,
    }),
  });

  // Missing App Check -> 401
  const resNoAc = createMockRes();
  await handler(
    {
      method: 'POST',
      headers: { origin: 'https://spentee.com', 'x-forwarded-for': '9.9.9.9' },
      body: { visitorId: 'visitor_uuid_1234567890123' },
    },
    resNoAc
  );
  assert.equal(resNoAc.statusCode, 401);

  // Invalid App Check -> 401
  const resBadAc = createMockRes();
  await handler(
    {
      method: 'POST',
      headers: {
        origin: 'https://spentee.com',
        'x-forwarded-for': '9.9.9.9',
        'x-firebase-appcheck': 'bad-token',
      },
      body: { visitorId: 'visitor_uuid_1234567890123' },
    },
    resBadAc
  );
  assert.equal(resBadAc.statusCode, 401);

  // Third POST from same IP exceeds maxRequests=2 -> 429
  const resLimit = createMockRes();
  await handler(
    {
      method: 'POST',
      headers: {
        origin: 'https://spentee.com',
        'x-forwarded-for': '9.9.9.9',
        'x-firebase-appcheck': 'valid-app-check-token',
      },
      body: { visitorId: 'visitor_uuid_1234567890123' },
    },
    resLimit
  );
  assert.equal(resLimit.statusCode, 429);
});
