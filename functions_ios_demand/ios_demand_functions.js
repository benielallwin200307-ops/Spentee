'use strict';

const { onRequest } = require('firebase-functions/v2/https');
const logger = require('firebase-functions/logger');
const { getAppCheck } = require('firebase-admin/app-check');
const { getFirestore } = require('firebase-admin/firestore');
const iosDemandHandler = require('./ios_demand_handler');

exports.spenteeIosDemand = onRequest(
  {
    region: 'asia-south1',
    timeoutSeconds: 15,
    memory: '256MiB',
    maxInstances: 20,
    cors: false,
  },
  iosDemandHandler.createIosDemandHandler({
    getDb: () => getFirestore(),
    verifyAppCheckToken: (token) => getAppCheck().verifyToken(token),
    logger,
  })
);
