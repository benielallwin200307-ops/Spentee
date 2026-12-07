'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  buildVerificationEmail,
  buildPasswordResetEmail,
  resolveSenderConfig,
  SENDER_NAME,
  SENDER_EMAIL,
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
  const actionUrl = 'https://spentee-41ec7.firebaseapp.com/__/auth/action?mode=verifyEmail&oobCode=abc123';
  const email = buildVerificationEmail({
    displayName: 'Alex <Admin>',
    actionUrl,
  });

  assert.equal(SENDER_NAME, 'Spentee Support');
  assert.equal(SENDER_EMAIL, 'support@spentee.com');
  assert.equal(SENDER_HEADER, 'Spentee Support <support@spentee.com>');
  assert.equal(SUPPORT_EMAIL, 'support@spentee.com');

  assert.equal(email.from, 'Spentee Support <support@spentee.com>');
  assert.equal(email.replyTo, 'support@spentee.com');
  assert.equal(email.subject, 'Welcome to Spentee. Verify your email');

  assert.ok(email.html.includes('Confirm your email address to secure your Spentee account.'));
  assert.ok(email.html.includes('Welcome to Spentee!'));
  assert.ok(email.html.includes('Hi Alex &lt;Admin&gt;,'));
  assert.equal(email.html.includes('<Admin>'), false);
  assert.ok(email.html.includes('Welcome to Spentee, your AI Money Companion.'));
  assert.ok(email.html.includes('Please verify your email address to confirm your account and help protect your financial information.'));
  assert.ok(email.html.includes('Verify My Email'));
  const escapedActionUrl = actionUrl.replace(/&/g, '&amp;');
  assert.ok(email.html.includes(`href="${escapedActionUrl}"`));
  assert.ok(email.html.includes('action-link rules'));
  assert.ok(email.html.includes('If you didn&#39;t create a Spentee account, you can safely ignore this email.'));
  assert.ok(email.html.includes('Spentee Support'));
  assert.ok(email.html.includes('mailto:support@spentee.com'));
  assert.ok(email.html.includes('Need help? Contact our support team.'));

  assert.ok(email.text.includes('Welcome to Spentee!'));
  assert.ok(email.text.includes('Verify My Email: ' + actionUrl));
  assert.ok(email.text.includes("If you didn't create a Spentee account, you can safely ignore this email."));
  assert.ok(email.text.includes('support@spentee.com'));

  const fallbackGreetingEmail = buildVerificationEmail({ displayName: '   ', actionUrl });
  assert.ok(fallbackGreetingEmail.html.includes('Hi there,'));
  assert.ok(fallbackGreetingEmail.text.includes('Hi there,'));
});

test('resolveSenderConfig supports safe sender overrides and strips header injection', () => {
  const custom = resolveSenderConfig({
    senderName: "Spentee\r\nSupport",
    senderEmail: 'verify@spentee.com',
    replyTo: 'help@spentee.com',
  });
  assert.equal(custom.senderName, 'SpenteeSupport');
  assert.equal(custom.senderEmail, 'verify@spentee.com');
  assert.equal(custom.replyTo, 'help@spentee.com');
  assert.equal(custom.senderHeader, 'SpenteeSupport <verify@spentee.com>');
});

test('buildPasswordResetEmail renders Spentee fintech branding, reset button, and action-link guidance', () => {
  const email = buildPasswordResetEmail({
    displayName: 'Priya',
    actionUrl: 'https://spentee-41ec7.firebaseapp.com/__/auth/action?mode=resetPassword&oobCode=xyz999',
  });

  assert.equal(email.from, SENDER_HEADER);
  assert.equal(email.replyTo, SUPPORT_EMAIL);
  assert.match(email.subject, /Reset your Spentee password/i);
  assert.ok(email.html.includes('Reset My Password'));
  assert.ok(email.html.includes('action-link rules'));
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
  assert.equal(sent[0].from, 'Spentee Support <support@spentee.com>');
  assert.equal(sent[0].replyTo, 'support@spentee.com');
  assert.equal(sent[0].subject, 'Welcome to Spentee. Verify your email');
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

test('auth email handler redacts tokens and verification URLs from error logs', async () => {
  const logged = [];
  const handler = createAuthEmailHandler({
    verifyIdToken: async () => ({ uid: 'uid_log', email: 'log@example.com', email_verified: false }),
    generateVerificationLink: async () =>
      'https://spentee-41ec7.firebaseapp.com/__/auth/action?mode=verifyEmail&oobCode=SECRET_OOB_CODE',
    generateResetLink: async () => 'https://spentee-41ec7.firebaseapp.com/__/auth/action',
    getApiKey: () => 're_live_mock_provider_key_123456',
    sendEmailImpl: async () => {
      throw new Error(
        'SMTP error for https://spentee-41ec7.firebaseapp.com/__/auth/action?oobCode=SECRET_OOB_CODE with Bearer SECRET_BEARER_TOKEN',
      );
    },
    logger: {
      error(msg, meta) {
        logged.push({ msg, meta });
      },
    },
  });

  const res = createMockRes();
  await handler(
    {
      method: 'POST',
      headers: { authorization: 'Bearer valid_jwt_token_with_enough_length' },
      body: { type: 'verification' },
    },
    res,
  );

  assert.equal(res.statusCode, 500);
  assert.equal(logged.length, 1);
  const serialized = JSON.stringify(logged[0]);
  assert.equal(serialized.includes('SECRET_OOB_CODE'), false);
  assert.equal(serialized.includes('SECRET_BEARER_TOKEN'), false);
  assert.equal(serialized.includes('https://'), false);
});
