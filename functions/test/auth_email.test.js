'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  buildVerificationEmail,
  buildPasswordResetEmail,
  SENDER_HEADER,
  SUPPORT_EMAIL,
} = require('../email_templates');
const { createAuthEmailHandler } = require('../email_service');
const { SlidingWindowRateLimiter } = require('../proxy_core');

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

test('buildVerificationEmail renders Spentee fintech branding, sender, CTA button, and escapes HTML', () => {
  const email = buildVerificationEmail({
    displayName: 'Alex <Admin>',
    actionUrl: 'https://spentee-41ec7.firebaseapp.com/__/auth/action?mode=verifyEmail&oobCode=abc123',
  });

  assert.equal(email.from, SENDER_HEADER);
  assert.equal(email.replyTo, SUPPORT_EMAIL);
  assert.match(email.subject, /Verify your email/i);
  assert.ok(email.html.includes('Verify My Email'));
  assert.ok(email.html.includes('Spentee'));
  assert.ok(email.html.includes('no-reply@spentee.com'));
  assert.ok(email.html.includes('support@spentee.com'));
  assert.ok(email.html.includes('Alex &lt;Admin&gt;'));
  assert.equal(email.html.includes('<Admin>'), false);
  assert.ok(email.text.includes('Verify your Spentee email address'));
});

test('buildPasswordResetEmail renders Spentee fintech branding, reset button, and expiry guidance', () => {
  const email = buildPasswordResetEmail({
    displayName: 'Priya',
    actionUrl: 'https://spentee-41ec7.firebaseapp.com/__/auth/action?mode=resetPassword&oobCode=xyz999',
  });

  assert.equal(email.from, SENDER_HEADER);
  assert.equal(email.replyTo, SUPPORT_EMAIL);
  assert.match(email.subject, /Reset your Spentee password/i);
  assert.ok(email.html.includes('Reset My Password'));
  assert.ok(email.html.includes('password reset links expire automatically'));
  assert.ok(email.text.includes('Forgot Password?'));
});

test('auth email handler requires valid Bearer token for verification emails', async () => {
  const sent = [];
  const handler = createAuthEmailHandler({
    verifyIdToken: async () => ({ uid: 'uid_1', email: 'u@example.com', email_verified: false }),
    generateVerificationLink: async (email) => `https://spentee-41ec7.firebaseapp.com/__/auth/action?email=${email}`,
    generateResetLink: async () => 'https://spentee-41ec7.firebaseapp.com/__/auth/action',
    getApiKey: () => 're_live_mock_provider_key_123456',
    sendEmailImpl: async (payload) => sent.push(payload),
  });

  const unauthRes = createMockRes();
  await handler({ method: 'POST', headers: {}, body: { type: 'verification' } }, unauthRes);
  assert.equal(unauthRes.statusCode, 401);
  assert.equal(sent.length, 0);

  const okRes = createMockRes();
  await handler(
    {
      method: 'POST',
      headers: { authorization: 'Bearer valid_jwt_token_with_enough_length' },
      body: { type: 'verification', displayName: 'User One' },
    },
    okRes
  );
  assert.equal(okRes.statusCode, 200);
  assert.equal(okRes.body.sent, true);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].from, 'Spentee <no-reply@spentee.com>');
  assert.equal(sent[0].replyTo, 'support@spentee.com');
});

test('auth email handler enforces verification rate limit and avoids user enumeration on password reset', async () => {
  const sent = [];
  const handler = createAuthEmailHandler({
    verifyIdToken: async () => ({ uid: 'uid_rate', email: 'rate@example.com', email_verified: false }),
    generateVerificationLink: async () => 'https://spentee-41ec7.firebaseapp.com/__/auth/action?oobCode=1',
    generateResetLink: async () => {
      const err = new Error('not found');
      err.code = 'auth/user-not-found';
      throw err;
    },
    getApiKey: () => 're_live_mock_provider_key_123456',
    sendEmailImpl: async (payload) => sent.push(payload),
    verificationLimiter: new SlidingWindowRateLimiter({ windowMs: 60000, maxRequests: 1 }),
  });

  const first = createMockRes();
  await handler(
    {
      method: 'POST',
      headers: { authorization: 'Bearer valid_jwt_token_with_enough_length' },
      body: { type: 'verification' },
    },
    first
  );
  assert.equal(first.statusCode, 200);

  const second = createMockRes();
  await handler(
    {
      method: 'POST',
      headers: { authorization: 'Bearer valid_jwt_token_with_enough_length' },
      body: { type: 'verification' },
    },
    second
  );
  assert.equal(second.statusCode, 429);

  // Unknown password reset email still returns generic 200 without sending email
  const resetRes = createMockRes();
  await handler(
    {
      method: 'POST',
      headers: {},
      ip: '127.0.0.1',
      body: { type: 'password_reset', email: 'nobody@example.com' },
    },
    resetRes
  );
  assert.equal(resetRes.statusCode, 200);
  assert.equal(sent.length, 1);
});

test('auth email handler returns 501 when custom provider API key is not configured yet', async () => {
  const handler = createAuthEmailHandler({
    verifyIdToken: async () => ({ uid: 'uid_1', email: 'a@example.com' }),
    generateVerificationLink: async () => 'https://spentee-41ec7.firebaseapp.com/__/auth/action',
    generateResetLink: async () => 'https://spentee-41ec7.firebaseapp.com/__/auth/action',
    getApiKey: () => '',
  });

  const res = createMockRes();
  await handler(
    {
      method: 'POST',
      headers: { authorization: 'Bearer valid_jwt_token_with_enough_length' },
      body: { type: 'verification' },
    },
    res
  );
  assert.equal(res.statusCode, 501);
  assert.equal(res.body.error, 'custom_email_not_configured');
});
