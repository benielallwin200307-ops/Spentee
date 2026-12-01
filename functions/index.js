'use strict';

const { onRequest } = require('firebase-functions/v2/https');
const { defineSecret, defineString } = require('firebase-functions/params');
const logger = require('firebase-functions/logger');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const core = require('./proxy_core');

if (getApps().length === 0) {
  initializeApp();
}

const geminiApiKey = defineSecret('GEMINI_API_KEY');
const geminiModelParam = defineString('GEMINI_MODEL', {
  default: 'gemini-3.8-flash',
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
