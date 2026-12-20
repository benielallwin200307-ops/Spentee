'use strict';

const { onRequest } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineSecret, defineString } = require('firebase-functions/params');
const logger = require('firebase-functions/logger');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');
const core = require('./proxy_core');
const emailService = require('./email_service');
const connectHandler = require('./connect_handler');
const connectService = require('./connect_service');
const numixHandler = require('./numix_handler');
const numixService = require('./numix_service');
const memoraHandler = require('./memora_handler');
const memoraService = require('./memora_service');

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

exports.spenteeNumix = onRequest(
  {
    region: 'asia-south1',
    timeoutSeconds: 20,
    memory: '256MiB',
    maxInstances: 20,
    cors: false,
  },
  numixHandler.createNumixHandler({
    verifyIdToken: (token) => getAuth().verifyIdToken(token),
    getDb: () => getFirestore(),
    logger,
  })
);

/**
 * Automatically publishes each day's validated Numix challenge at 12:00 PM IST
 * and maintains a >= 30-day lookahead queue of unique challenges.
 */
exports.publishDailyNumixChallenge = onSchedule(
  {
    schedule: '0 12 * * *',
    timeZone: 'Asia/Kolkata',
    region: 'asia-south1',
    timeoutSeconds: 120,
    memory: '256MiB',
  },
  async () => {
    const db = getFirestore();
    const summary = await numixService.publishDailyNumixAtNoonIst({
      db,
      nowMs: Date.now(),
      targetDays: 30,
    });
    logger.info('[publishDailyNumixChallenge] Published daily Numix challenge', summary);
  }
);

exports.spenteeMemora = onRequest(
  {
    region: 'asia-south1',
    timeoutSeconds: 20,
    memory: '256MiB',
    maxInstances: 20,
    cors: false,
  },
  memoraHandler.createMemoraHandler({
    verifyIdToken: (token) => getAuth().verifyIdToken(token),
    getDb: () => getFirestore(),
    logger,
  })
);

/**
 * Automatically publishes each day's validated Memora challenge at 12:00 PM IST
 * and maintains a >= 30-day lookahead queue of unique layouts.
 */
exports.publishDailyMemoraChallenge = onSchedule(
  {
    schedule: '0 12 * * *',
    timeZone: 'Asia/Kolkata',
    region: 'asia-south1',
    timeoutSeconds: 120,
    memory: '256MiB',
  },
  async () => {
    const db = getFirestore();
    const summary = await memoraService.publishDailyMemoraAtNoonIst({
      db,
      nowMs: Date.now(),
      targetDays: 30,
    });
    logger.info('[publishDailyMemoraChallenge] Published daily Memora challenge', summary);
  }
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

exports.spenteeNumix = onRequest(
  {
    region: 'asia-south1',
    timeoutSeconds: 20,
    memory: '256MiB',
    maxInstances: 20,
    cors: false,
  },
  numixHandler.createNumixHandler({
    verifyIdToken: (token) => getAuth().verifyIdToken(token),
    getDb: () => getFirestore(),
    logger,
  })
);

/**
 * Automatically publishes each day's validated Numix challenge at 12:00 PM IST
 * and maintains a >= 30-day lookahead queue of unique challenges.
 */
exports.publishDailyNumixChallenge = onSchedule(
  {
    schedule: '0 12 * * *',
    timeZone: 'Asia/Kolkata',
    region: 'asia-south1',
    timeoutSeconds: 120,
    memory: '256MiB',
  },
  async () => {
    const db = getFirestore();
    const summary = await numixService.publishDailyNumixAtNoonIst({
      db,
      nowMs: Date.now(),
      targetDays: 30,
    });
    logger.info('[publishDailyNumixChallenge] Published daily Numix challenge', summary);
  }
);

exports.spenteeMemora = onRequest(
  {
    region: 'asia-south1',
    timeoutSeconds: 20,
    memory: '256MiB',
    maxInstances: 20,
    cors: false,
  },
  memoraHandler.createMemoraHandler({
    verifyIdToken: (token) => getAuth().verifyIdToken(token),
    getDb: () => getFirestore(),
    logger,
  })
);

/**
 * Automatically publishes each day's validated Memora challenge at 12:00 PM IST
 * and maintains a >= 30-day lookahead queue of unique layouts.
 */
exports.publishDailyMemoraChallenge = onSchedule(
  {
    schedule: '0 12 * * *',
    timeZone: 'Asia/Kolkata',
    region: 'asia-south1',
    timeoutSeconds: 120,
    memory: '256MiB',
  },
  async () => {
    const db = getFirestore();
    const summary = await memoraService.publishDailyMemoraAtNoonIst({
      db,
      nowMs: Date.now(),
      targetDays: 30,
    });
    logger.info('[publishDailyMemoraChallenge] Published daily Memora challenge', summary);
  }
);
