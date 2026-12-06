'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  createChatHandler,
  validateChatPayload,
  extractBearerToken,
  SlidingWindowRateLimiter,
  buildGeminiRequest,
  MAX_MESSAGE_LENGTH,
} = require('../proxy_core');

function createMockRes() {
  const headers = {};
  return {
    statusCode: 200,
    body: null,
    headers,
    setHeader(name, value) {
      headers[name.toLowerCase()] = value;
    },
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(payload) {
      this.body = payload;
      return this;
    },
  };
}

test('extractBearerToken validates Bearer syntax and rejects short/malformed tokens', () => {
  assert.equal(extractBearerToken(undefined), null);
  assert.equal(extractBearerToken('Basic abc12345678901234567890'), null);
  assert.equal(extractBearerToken('Bearer short'), null);
  const validToken = 'eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9.validtokenpayload';
  assert.equal(extractBearerToken(`Bearer ${validToken}`), validToken);
});

test('validateChatPayload enforces length caps and strips financial summary when consent is false', () => {
  const tooLong = 'a'.repeat(MAX_MESSAGE_LENGTH + 1);
  assert.equal(validateChatPayload({ message: tooLong }).valid, false);
  assert.equal(validateChatPayload({ message: '   ' }).valid, false);

  const withoutConsent = validateChatPayload({
    message: 'What is inflation?',
    summary: {
      consent: false,
      include_in_prompt: true,
      monthly_spend_total: 99999,
    },
    history: [{ role: 'user', text: 'Hi' }],
  });
  assert.equal(withoutConsent.valid, true);
  assert.equal(withoutConsent.summary, null);

  const built = buildGeminiRequest(withoutConsent);
  const serialized = JSON.stringify(built);
  assert.equal(serialized.includes('99999'), false);
});

test('proxy handler rejects unauthenticated calls with 401 before touching Gemini', async () => {
  let fetchCalled = false;
  const handler = createChatHandler({
    verifyIdToken: async () => ({ uid: 'user_1' }),
    getApiKey: () => 'AIza_mock_test_secret_key_not_real_12345',
    fetchImpl: async () => {
      fetchCalled = true;
      return { ok: true, json: async () => ({}) };
    },
  });

  const req = {
    method: 'POST',
    path: '/api/chat',
    headers: {},
    body: { message: 'Hello' },
  };
  const res = createMockRes();
  await handler(req, res);

  assert.equal(res.statusCode, 401);
  assert.equal(fetchCalled, false);
});

test('proxy handler rejects UID spoofing mismatch with 403', async () => {
  let fetchCalled = false;
  const handler = createChatHandler({
    verifyIdToken: async () => ({ uid: 'real_firebase_uid' }),
    getApiKey: () => 'AIza_mock_test_secret_key_not_real_12345',
    fetchImpl: async () => {
      fetchCalled = true;
      return { ok: true, json: async () => ({}) };
    },
  });

  const req = {
    method: 'POST',
    path: '/api/chat',
    headers: { authorization: 'Bearer valid_token_long_enough_for_check_12345' },
    body: { uid: 'victim_uid', message: 'Hello' },
  };
  const res = createMockRes();
  await handler(req, res);

  assert.equal(res.statusCode, 403);
  assert.equal(fetchCalled, false);
});

test('proxy handler enforces per-user rate limit and never leaks API key in responses', async () => {
  const perMinuteLimiter = new SlidingWindowRateLimiter({
    windowMs: 60000,
    maxRequests: 2,
  });
  const perDayLimiter = new SlidingWindowRateLimiter({
    windowMs: 86400000,
    maxRequests: 100,
  });
  const fakeSecret = 'SECRET_GEMINI_TOKEN_DO_NOT_LEAK';
  let capturedUrl = '';
  let capturedHeaders = {};

  const handler = createChatHandler({
    verifyIdToken: async () => ({ uid: 'user_abc' }),
    getApiKey: () => fakeSecret,
    perMinuteLimiter,
    perDayLimiter,
    fetchImpl: async (url, init) => {
      capturedUrl = url;
      capturedHeaders = init.headers;
      return {
        ok: true,
        json: async () => ({
          candidates: [{ content: { parts: [{ text: 'Compound interest grows exponentially.' }] } }],
        }),
      };
    },
  });

  for (let i = 0; i < 2; i++) {
    const res = createMockRes();
    await handler(
      {
        method: 'POST',
        path: '/api/chat',
        headers: { authorization: 'Bearer valid_token_long_enough_for_check_12345' },
        body: { message: 'Explain compound interest' },
      },
      res
    );
    assert.equal(res.statusCode, 200);
    assert.equal(capturedUrl.includes(fakeSecret), false);
    assert.equal(capturedHeaders['x-goog-api-key'], fakeSecret);
    assert.equal(JSON.stringify(res.body).includes(fakeSecret), false);
  }

  const rateLimitedRes = createMockRes();
  await handler(
    {
      method: 'POST',
      path: '/api/chat',
      headers: { authorization: 'Bearer valid_token_long_enough_for_check_12345' },
      body: { message: 'Explain compound interest' },
    },
    rateLimitedRes
  );
  assert.equal(rateLimitedRes.statusCode, 429);
  assert.equal(rateLimitedRes.headers['retry-after'] !== undefined, true);
});

test('proxy handler rejects oversized payloads (>16KB) with 413', async () => {
  const handler = createChatHandler({
    verifyIdToken: async () => ({ uid: 'user_abc' }),
    getApiKey: () => 'AIza_mock_test_secret_key_not_real_12345',
  });

  const res = createMockRes();
  await handler(
    {
      method: 'POST',
      path: '/api/chat',
      headers: {
        authorization: 'Bearer valid_token_long_enough_for_check_12345',
        'content-length': '20000',
      },
      body: { message: 'hi' },
    },
    res
  );
  assert.equal(res.statusCode, 413);
});

test('proxy handler handles expired token 401 and safely joins/falls back on multi-part or blank Gemini replies', async () => {
  const expiredHandler = createChatHandler({
    verifyIdToken: async () => {
      throw new Error('auth/id-token-expired');
    },
    getApiKey: () => 'AIza_mock_test_secret_key_not_real_12345',
  });
  const unauthRes = createMockRes();
  await expiredHandler(
    {
      method: 'POST',
      path: '/api/chat',
      headers: { authorization: 'Bearer expired_token_long_enough_12345' },
      body: { message: 'What is inflation?' },
    },
    unauthRes
  );
  assert.equal(unauthRes.statusCode, 401);

  let mode = 'multipart';
  const replyHandler = createChatHandler({
    verifyIdToken: async () => ({ uid: 'user_multi' }),
    getApiKey: () => 'AIza_mock_test_secret_key_not_real_12345',
    fetchImpl: async () => ({
      ok: true,
      json: async () => ({
        candidates: [
          {
            content: {
              parts:
                mode === 'multipart'
                  ? [{ text: 'First part. ' }, { text: 'Second part.' }]
                  : [{ text: '   \n  ' }],
            },
          },
        ],
      }),
    }),
  });

  const multiRes = createMockRes();
  await replyHandler(
    {
      method: 'POST',
      path: '/api/chat',
      headers: { authorization: 'Bearer valid_token_long_enough_for_check_12345' },
      body: { message: 'Explain diversification' },
    },
    multiRes
  );
  assert.equal(multiRes.statusCode, 200);
  assert.equal(multiRes.body.reply, 'First part. Second part.');

  mode = 'blank';
  const blankRes = createMockRes();
  await replyHandler(
    {
      method: 'POST',
      path: '/api/chat',
      headers: { authorization: 'Bearer valid_token_long_enough_for_check_12345' },
      body: { message: 'Explain index funds' },
    },
    blankRes
  );
  assert.equal(blankRes.statusCode, 200);
  assert.equal(
    blankRes.body.reply,
    'I processed your query, but could not produce a response at this time.'
  );
});
