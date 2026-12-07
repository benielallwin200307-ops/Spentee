'use strict';

const { onRequest } = require('firebase-functions/v2/https');
const { defineSecret, defineString } = require('firebase-functions/params');
const logger = require('firebase-functions/logger');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const core = require('./proxy_core');
const emailService = require('./email_service');

if (getApps().length === 0) {
  initializeApp();
}

const geminiApiKey = defineSecret('GEMINI_API_KEY');
const authEmailApiKey = defineSecret('AUTH_EMAIL_API_KEY');
const geminiModelParam = defineString('GEMINI_MODEL', {
  default: 'gemini-3.8-flash',
});
const authEmailSenderNameParam = defineString('AUTH_EMAIL_SENDER_NAME', {
  default: 'Spentee Support',
});
const authEmailSenderAddressParam = defineString('AUTH_EMAIL_SENDER_EMAIL', {
  default: 'support@spentee.com',
});
const authEmailReplyToParam = defineString('AUTH_EMAIL_REPLY_TO', {
  default: 'support@spentee.com',
});

exports.spenteeAiChat = onRequest(
  {
    region: 'asia-south1',
    secrets: [geminiApiKey],
    timeoutSeconds: 30,
    memory: '256MiB',
    maxInstances: 20,
    cors: false,
  },
  core.createChatHandler({
    verifyIdToken: (token) => getAuth().verifyIdToken(token),
    getApiKey: () => geminiApiKey.value(),
    getModelName: () => geminiModelParam.value(),
    logger,
  })
);

exports.spenteeAuthEmail = onRequest(
  {
    region: 'asia-south1',
    secrets: [authEmailApiKey],
    timeoutSeconds: 20,
    memory: '256MiB',
    maxInstances: 10,
    cors: false,
  },
  emailService.createAuthEmailHandler({
    verifyIdToken: (token) => getAuth().verifyIdToken(token),
    generateVerificationLink: (email) =>
      getAuth().generateEmailVerificationLink(email),
    generateResetLink: (email) => getAuth().generatePasswordResetLink(email),
    getApiKey: () => authEmailApiKey.value(),
    getSenderConfig: () => ({
      senderName: authEmailSenderNameParam.value(),
      senderEmail: authEmailSenderAddressParam.value(),
      replyTo: authEmailReplyToParam.value(),
    }),
    logger,
  })
);
