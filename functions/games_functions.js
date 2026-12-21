'use strict';

const { onRequest } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const logger = require('firebase-functions/logger');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');
const connectHandler = require('./connect_handler');
const connectService = require('./connect_service');
const numixHandler = require('./numix_handler');
const numixService = require('./numix_service');
const memoraHandler = require('./memora_handler');
const memoraService = require('./memora_service');

exports.spenteeConnect = onRequest(
  {
    region: 'asia-south1',
    timeoutSeconds: 20,
    memory: '256MiB',
    maxInstances: 20,
    cors: false,
  },
  connectHandler.createConnectHandler({
    verifyIdToken: (token) => getAuth().verifyIdToken(token),
    getDb: () => getFirestore(),
    logger,
  })
);

/**
 * Automatically publishes each day's validated Connect puzzle at 12:00 PM IST
 * and maintains a >= 30-day lookahead queue of unique puzzles.
 */
exports.publishDailyConnectPuzzle = onSchedule(
  {
    schedule: '0 12 * * *',
    timeZone: 'Asia/Kolkata',
    region: 'asia-south1',
    timeoutSeconds: 120,
    memory: '256MiB',
  },
  async () => {
    const db = getFirestore();
    const summary = await connectService.publishDailyPuzzleAtNoonIst({
      db,
      nowMs: Date.now(),
      targetDays: 30,
    });
    logger.info('[publishDailyConnectPuzzle] Published daily Connect puzzle', summary);
  }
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
