'use strict';

const { initializeApp, getApps } = require('firebase-admin/app');

if (getApps().length === 0) {
  initializeApp();
}

const gamesFunctions = require('./games_functions');

exports.spenteeConnect = gamesFunctions.spenteeConnect;
exports.publishDailyConnectPuzzle = gamesFunctions.publishDailyConnectPuzzle;
exports.spenteeNumix = gamesFunctions.spenteeNumix;
exports.publishDailyNumixChallenge = gamesFunctions.publishDailyNumixChallenge;
exports.spenteeMemora = gamesFunctions.spenteeMemora;
exports.publishDailyMemoraChallenge = gamesFunctions.publishDailyMemoraChallenge;

// When deploying only game functions (SPENTEE_FUNCTIONS_SCOPE=games), avoid
// loading AI/Auth modules so defineSecret('GEMINI_API_KEY') and
// defineSecret('AUTH_EMAIL_API_KEY') are not registered during CLI discovery.
if (String(process.env.SPENTEE_FUNCTIONS_SCOPE || '').trim() !== 'games') {
  const aiAuthFunctions = require('./ai_auth_functions');
  exports.spenteeAiChat = aiAuthFunctions.spenteeAiChat;
  exports.spenteeAuthEmail = aiAuthFunctions.spenteeAuthEmail;
}
