'use strict';

const { initializeApp, getApps } = require('firebase-admin/app');

if (getApps().length === 0) {
  initializeApp();
}

const iosDemandFunctions = require('./ios_demand_functions');

exports.spenteeIosDemand = iosDemandFunctions.spenteeIosDemand;
