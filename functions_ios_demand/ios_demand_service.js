'use strict';

const crypto = require('node:crypto');

const COUNTER_COLLECTION = 'public_metrics';
const COUNTER_DOC_ID = 'ios_demand';
const VOTERS_COLLECTION = 'ios_demand_voters';

const VISITOR_ID_REGEX = /^[a-zA-Z0-9_-]{20,64}$/;

function isValidVisitorId(visitorId) {
  return typeof visitorId === 'string' && VISITOR_ID_REGEX.test(visitorId.trim());
}

function hashValue(raw) {
  return crypto.createHash('sha256').update(String(raw)).digest('hex');
}

/**
 * Reads the genuine recorded total vote count from `public_metrics/ios_demand`.
 * Optionally checks whether [visitorId] has already cast a unique vote.
 */
async function getDemandState({ db, visitorId }) {
  const counterRef = db.collection(COUNTER_COLLECTION).doc(COUNTER_DOC_ID);
  const counterSnap = await counterRef.get();
  const rawTotal = counterSnap.exists ? counterSnap.data()?.totalVotes : 0;
  const totalVotes =
    typeof rawTotal === 'number' && Number.isFinite(rawTotal) && rawTotal >= 0
      ? Math.floor(rawTotal)
      : 0;

  let hasVoted = false;
  if (isValidVisitorId(visitorId)) {
    const voterHash = hashValue(visitorId.trim());
    const voterSnap = await db.collection(VOTERS_COLLECTION).doc(voterHash).get();
    hasVoted = voterSnap.exists;
  }

  return {
    totalVotes,
    hasVoted,
  };
}

/**
 * Atomically records at most one unique vote per persistent anonymous visitorId.
 * Uses a Firestore transaction so concurrent clicks or retries cannot double-count.
 */
async function recordDemandVote({ db, visitorId, nowMs = Date.now() }) {
  if (!isValidVisitorId(visitorId)) {
    const err = new Error('A valid anonymous visitor identifier is required.');
    err.statusCode = 400;
    err.code = 'invalid_visitor_id';
    throw err;
  }

  const normalizedId = visitorId.trim();
  const voterHash = hashValue(normalizedId);
  const voterRef = db.collection(VOTERS_COLLECTION).doc(voterHash);
  const counterRef = db.collection(COUNTER_COLLECTION).doc(COUNTER_DOC_ID);

  return db.runTransaction(async (tx) => {
    const [voterSnap, counterSnap] = await Promise.all([
      tx.get(voterRef),
      tx.get(counterRef),
    ]);

    const rawTotal = counterSnap.exists ? counterSnap.data()?.totalVotes : 0;
    const currentTotal =
      typeof rawTotal === 'number' && Number.isFinite(rawTotal) && rawTotal >= 0
        ? Math.floor(rawTotal)
        : 0;

    if (voterSnap.exists) {
      return {
        voted: false,
        alreadyVoted: true,
        totalVotes: currentTotal,
      };
    }

    const nextTotal = currentTotal + 1;

    tx.set(voterRef, {
      createdAtMs: nowMs,
    });

    tx.set(
      counterRef,
      {
        totalVotes: nextTotal,
        updatedAtMs: nowMs,
      },
      { merge: true }
    );

    return {
      voted: true,
      alreadyVoted: false,
      totalVotes: nextTotal,
    };
  });
}

module.exports = {
  COUNTER_COLLECTION,
  COUNTER_DOC_ID,
  VOTERS_COLLECTION,
  isValidVisitorId,
  hashValue,
  getDemandState,
  recordDemandVote,
};
