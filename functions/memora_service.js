'use strict';

const {
  addDaysToDateKey,
  getActiveDateKeyAt,
  getCurrentIstCalendarDateKey,
  getNextPublishAtMs,
  getWindowForDateKey,
} = require('./connect_generator');
const {
  ConnectServiceError,
  ensureUserProfile,
} = require('./connect_service');
const { enrichFriendEntriesWithLikes } = require('./game_likes_service');
const {
  MEMORA_DIFFICULTY_SPECS,
  validateMemoraChallenge,
  validateMemoraSubmission,
  generateMemoraForDateKey,
  getBackupMemoraForDateKey,
} = require('./memora_generator');

function sanitizeInitial(name) {
  const first = String(name || 'P').trim().charAt(0).toUpperCase();
  return /[A-Z0-9]/.test(first) ? first : 'S';
}

// Public metadata NEVER includes the card arrangement array.
function buildPublicMemoraPayload(challenge) {
  return {
    dateKey: challenge.dateKey,
    difficulty: challenge.difficulty,
    rows: challenge.rows,
    cols: challenge.cols,
    totalPairs: challenge.totalPairs,
    gridLabel: challenge.gridLabel,
    signatureHash: challenge.signatureHash,
    opensAtMs: challenge.opensAtMs,
    closesAtMs: challenge.closesAtMs,
    status: challenge.status || 'active',
  };
}

async function setMemoraTutorialCompleted({ db, uid, nowMs = Date.now() }) {
  await ensureUserProfile({ db, uid, nowMs });
  const ref = db.collection('game_profiles').doc(uid);
  await ref.update({
    memoraTutorialCompleted: true,
    updatedAtMs: nowMs,
  });
  const snap = await ref.get();
  return snap.data();
}

async function loadExistingMemoraSignatures(db) {
  const snap = await db.collection('memora_challenge_signatures').get();
  const out = new Set();
  for (const doc of snap.docs) {
    out.add(doc.id);
  }
  return out;
}

async function maintainMemoraQueue({
  db,
  fromDateKey,
  targetDays = 30,
  nowMs = Date.now(),
  generatorFn = generateMemoraForDateKey,
}) {
  const baseKey = fromDateKey || getActiveDateKeyAt(nowMs);
  const usedSignatures = await loadExistingMemoraSignatures(db);
  let generatedCount = 0;
  let backupCount = 0;

  for (let offset = 0; offset <= targetDays; offset += 1) {
    const dateKey = addDaysToDateKey(baseKey, offset);
    if (!dateKey) continue;
    const privRef = db.collection('memora_challenges_private').doc(dateKey);
    const privSnap = await privRef.get();
    if (privSnap.exists) {
      const existing = privSnap.data();
      if (existing && existing.signatureHash) {
        usedSignatures.add(existing.signatureHash);
      }
      continue;
    }

    let bundle;
    try {
      bundle = generatorFn({ dateKey, usedSignatures });
    } catch (_) {
      bundle = null;
    }

    const spec = bundle?.challenge
      ? MEMORA_DIFFICULTY_SPECS[bundle.challenge.difficulty]
      : null;

    if (
      !bundle ||
      !bundle.challenge ||
      !spec ||
      !validateMemoraChallenge(spec, bundle.cards).valid
    ) {
      bundle = getBackupMemoraForDateKey({ dateKey, usedSignatures });
      backupCount += 1;
    } else if (bundle.isBackup) {
      backupCount += 1;
    } else {
      generatedCount += 1;
    }

    usedSignatures.add(bundle.challenge.signatureHash);
    const { opensAtMs, closesAtMs } = getWindowForDateKey(dateKey);

    await db.collection('memora_challenges_private').doc(dateKey).set({
      ...bundle.challenge,
      opensAtMs,
      closesAtMs,
      cards: bundle.cards,
      isBackup: Boolean(bundle.isBackup),
      status: offset === 0 ? 'ready' : 'scheduled',
      createdAtMs: nowMs,
    });

    await db
      .collection('memora_challenge_signatures')
      .doc(bundle.challenge.signatureHash)
      .set({
        dateKey,
        createdAtMs: nowMs,
      });
  }

  return { generatedCount, backupCount, queueTargetDays: targetDays };
}

async function publishDailyMemoraAtNoonIst({
  db,
  nowMs = Date.now(),
  targetDateKey = null,
  targetDays = 30,
  generatorFn = generateMemoraForDateKey,
}) {
  const activeKey = targetDateKey || getCurrentIstCalendarDateKey(nowMs);

  const activePublicSnap = await db
    .collection('memora_challenges_public')
    .where('status', '==', 'active')
    .get();
  for (const doc of activePublicSnap.docs) {
    if (doc.id !== activeKey) {
      await doc.ref.update({
        status: 'closed',
        closedAtMs: nowMs,
      });
    }
  }

  const privRef = db.collection('memora_challenges_private').doc(activeKey);
  let privSnap = await privRef.get();
  let initialQueue = { generatedCount: 0, backupCount: 0 };
  if (!privSnap.exists) {
    initialQueue = await maintainMemoraQueue({
      db,
      fromDateKey: activeKey,
      targetDays,
      nowMs,
      generatorFn,
    });
    privSnap = await privRef.get();
  }

  const privData = privSnap.data();
  const { opensAtMs, closesAtMs } = getWindowForDateKey(activeKey);
  const publicPayload = buildPublicMemoraPayload({
    ...privData,
    dateKey: activeKey,
    opensAtMs,
    closesAtMs,
    status: 'active',
  });

  await db.collection('memora_challenges_public').doc(activeKey).set({
    ...publicPayload,
    publishedAtMs: nowMs,
  });
  await privRef.update({
    status: 'active',
    publishedAtMs: nowMs,
  });

  const tailQueue = await maintainMemoraQueue({
    db,
    fromDateKey: activeKey,
    targetDays,
    nowMs,
    generatorFn,
  });

  return {
    publishedDateKey: activeKey,
    opensAtMs,
    closesAtMs,
    generatedCount: initialQueue.generatedCount + tailQueue.generatedCount,
    backupCount: initialQueue.backupCount + tailQueue.backupCount,
    queueTargetDays: tailQueue.queueTargetDays,
  };
}

async function ensureActiveMemoraLive({ db, nowMs = Date.now(), targetDays = 30 }) {
  const activeKey = getActiveDateKeyAt(nowMs);
  const publicRef = db.collection('memora_challenges_public').doc(activeKey);
  const publicSnap = await publicRef.get();
  if (publicSnap.exists && publicSnap.data().status === 'active') {
    const futureKey = addDaysToDateKey(activeKey, targetDays);
    if (futureKey) {
      const tail = await db.collection('memora_challenges_private').doc(futureKey).get();
      if (!tail.exists) {
        await maintainMemoraQueue({ db, fromDateKey: activeKey, targetDays, nowMs });
      }
    }
    return publicSnap.data();
  }

  await publishDailyMemoraAtNoonIst({
    db,
    nowMs,
    targetDateKey: activeKey,
    targetDays,
  });
  const updated = await publicRef.get();
  return updated.data();
}

async function computeMemoraRankings({ db, dateKey, uid }) {
  const snap = await db
    .collection('memora_results')
    .doc(dateKey)
    .collection('entries')
    .get();

  const allEntries = snap.docs.map((d) => d.data());
  // Rank primarily by fastest completion time, with fewer moves as tie-breaker
  allEntries.sort((a, b) => {
    if (a.completionTimeMs !== b.completionTimeMs) {
      return a.completionTimeMs - b.completionTimeMs;
    }
    if ((a.movesCount || 0) !== (b.movesCount || 0)) {
      return (a.movesCount || 0) - (b.movesCount || 0);
    }
    return (a.completedAtMs || 0) - (b.completedAtMs || 0);
  });

  const rankedGlobal = allEntries.map((entry, idx) => ({
    uid: entry.uid,
    displayName: entry.displayName || 'Player',
    avatarInitial: entry.avatarInitial || sanitizeInitial(entry.displayName),
    spenteeId: entry.spenteeId || '',
    completionTimeMs: entry.completionTimeMs,
    movesCount: entry.movesCount ?? 0,
    matchedPairsCount: entry.matchedPairsCount ?? 0,
    globalRank: idx + 1,
    isCurrentUser: entry.uid === uid,
  }));

  const currentUserGlobalEntry = rankedGlobal.find((e) => e.uid === uid) || null;
  const friendsSnap = await db.collection('game_friends').doc(uid).collection('list').get();
  const friendUids = new Set([uid]);
  for (const doc of friendsSnap.docs) {
    friendUids.add(doc.id);
  }

  const rawFriendEntries = rankedGlobal.filter((e) => friendUids.has(e.uid));
  const likeCountByUid = new Map(
    allEntries.map((entry) => [
      entry.uid,
      Math.max(0, Number(entry.likeCount) || 0),
    ])
  );
  const friendEntries = await enrichFriendEntriesWithLikes({
    db,
    game: 'memora',
    dateKey,
    uid,
    friendEntries: rawFriendEntries,
    likeCountByUid,
  });
  const myFriendIdx = friendEntries.findIndex((e) => e.uid === uid);

  return {
    dateKey,
    totalPlayers: rankedGlobal.length,
    globalEntries: rankedGlobal.slice(0, 100),
    friendEntries,
    currentUserGlobalEntry,
    friendsRank: myFriendIdx === -1 ? null : myFriendIdx + 1,
    friendsTotal: friendEntries.length,
  };
}

async function getDailyState({ db, uid, displayName, nowMs = Date.now() }) {
  const profile = await ensureUserProfile({ db, uid, displayName, nowMs });
  const challenge = await ensureActiveMemoraLive({ db, nowMs });
  const activeKey = challenge.dateKey;

  const attemptSnap = await db.collection('memora_attempts').doc(`${uid}_${activeKey}`).get();
  const attempt = attemptSnap.exists
    ? attemptSnap.data()
    : {
        dateKey: activeKey,
        status: 'not_started',
        startedAtMs: 0,
        completionTimeMs: 0,
        movesCount: 0,
        matchedPairs: [],
      };

  // Expose cards only if attempt has already begun (in_progress) so card positions
  // remain hidden before starting and can resume seamlessly after exit.
  let cards = null;
  if (attempt.status === 'in_progress') {
    const privSnap = await db.collection('memora_challenges_private').doc(activeKey).get();
    if (privSnap.exists) {
      cards = privSnap.data().cards;
    }
  }

  let resultSummary = null;
  if (attempt.status === 'completed') {
    const rankings = await computeMemoraRankings({ db, dateKey: activeKey, uid });
    resultSummary = {
      dateKey: activeKey,
      difficulty: challenge.difficulty,
      gridLabel: challenge.gridLabel,
      matchedPairsCount: challenge.totalPairs,
      movesCount: attempt.movesCount || 0,
      completionTimeMs: attempt.completionTimeMs || 0,
      globalRank: rankings.currentUserGlobalEntry
        ? rankings.currentUserGlobalEntry.globalRank
        : null,
      totalPlayers: rankings.totalPlayers,
      friendsRank: rankings.friendsRank,
      friendsTotal: rankings.friendsTotal,
      personalBestMs: profile.memoraBestTimeMs ?? null,
    };
  }

  return {
    challenge: buildPublicMemoraPayload(challenge),
    cards,
    profile: {
      uid: profile.uid,
      spenteeId: profile.spenteeId,
      displayName: profile.displayName,
      avatarInitial: profile.avatarInitial,
      tutorialCompleted: profile.memoraTutorialCompleted === true,
      bestTimeMs: profile.memoraBestTimeMs ?? null,
      completedCount: profile.memoraCompletedCount || 0,
      currentStreak: profile.memoraCurrentStreak || 0,
    },
    attempt,
    result: resultSummary,
    serverNowMs: nowMs,
    nextPublishAtMs: getNextPublishAtMs(nowMs),
  };
}

async function startAttempt({ db, uid, displayName, nowMs = Date.now() }) {
  const profile = await ensureUserProfile({ db, uid, displayName, nowMs });
  const challenge = await ensureActiveMemoraLive({ db, nowMs });
  const activeKey = challenge.dateKey;

  if (nowMs >= challenge.closesAtMs) {
    throw new ConnectServiceError(
      409,
      'challenge_closed',
      'Today’s Memora challenge window has closed.'
    );
  }

  const privSnap = await db.collection('memora_challenges_private').doc(activeKey).get();
  if (!privSnap.exists) {
    throw new ConnectServiceError(404, 'challenge_not_found', 'Memora cards not found.');
  }

  const attemptRef = db.collection('memora_attempts').doc(`${uid}_${activeKey}`);
  const attempt = await db.runTransaction(async (tx) => {
    const snap = await tx.get(attemptRef);
    if (snap.exists) {
      const existing = snap.data();
      if (existing.status === 'completed') {
        throw new ConnectServiceError(
          409,
          'already_completed',
          'You have already completed today’s official Memora challenge.'
        );
      }
      return { ...existing, resumed: true };
    }

    const created = {
      uid,
      dateKey: activeKey,
      startedAtMs: nowMs,
      updatedAtMs: nowMs,
      status: 'in_progress',
      movesCount: 0,
      matchedPairs: [],
      completionTimeMs: 0,
    };
    tx.set(attemptRef, created);
    return { ...created, resumed: false };
  });

  return {
    challenge: buildPublicMemoraPayload(challenge),
    cards: privSnap.data().cards,
    profile,
    attempt,
    serverNowMs: nowMs,
  };
}

async function saveDraft({
  db,
  uid,
  matchedPairs,
  movesCount,
  dateKey,
  nowMs = Date.now(),
}) {
  const activeKey = dateKey || getActiveDateKeyAt(nowMs);
  const pubSnap = await db.collection('memora_challenges_public').doc(activeKey).get();
  if (!pubSnap.exists) {
    throw new ConnectServiceError(404, 'challenge_not_found', 'Memora challenge not found.');
  }
  if (nowMs >= pubSnap.data().closesAtMs) {
    throw new ConnectServiceError(409, 'challenge_closed', 'Daily challenge window closed.');
  }

  const attemptRef = db.collection('memora_attempts').doc(`${uid}_${activeKey}`);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(attemptRef);
    if (!snap.exists) {
      throw new ConnectServiceError(404, 'attempt_not_started', 'Start the challenge first.');
    }
    const existing = snap.data();
    if (existing.status === 'completed') {
      throw new ConnectServiceError(
        409,
        'already_completed',
        'Completed attempts cannot be modified.'
      );
    }
    tx.update(attemptRef, {
      matchedPairs: Array.isArray(matchedPairs) ? matchedPairs : [],
      movesCount: Math.max(0, Number(movesCount) || 0),
      updatedAtMs: nowMs,
    });
  });

  return { saved: true, serverNowMs: nowMs };
}

async function submitAttempt({
  db,
  uid,
  displayName,
  matchedPairs,
  movesCount,
  dateKey,
  nowMs = Date.now(),
}) {
  const profile = await ensureUserProfile({ db, uid, displayName, nowMs });
  const activeKey = dateKey || getActiveDateKeyAt(nowMs);

  const privSnap = await db.collection('memora_challenges_private').doc(activeKey).get();
  if (!privSnap.exists) {
    throw new ConnectServiceError(404, 'challenge_not_found', 'Memora challenge not found.');
  }
  const privChallenge = privSnap.data();
  if (nowMs > privChallenge.closesAtMs + 15000) {
    throw new ConnectServiceError(409, 'challenge_closed', 'Submission window closed.');
  }

  const numericMoves = Number(movesCount);
  const validation = validateMemoraSubmission({
    cards: privChallenge.cards,
    totalPairs: privChallenge.totalPairs,
    matchedPairs,
    movesCount: numericMoves,
  });
  if (!validation.valid) {
    throw new ConnectServiceError(
      400,
      'invalid_solution',
      validation.reason || 'Submitted Memora solution is invalid.'
    );
  }

  const attemptRef = db.collection('memora_attempts').doc(`${uid}_${activeKey}`);
  const resultRef = db
    .collection('memora_results')
    .doc(activeKey)
    .collection('entries')
    .doc(uid);
  const profileRef = db.collection('game_profiles').doc(uid);
  const historyRef = profileRef.collection('memora_history').doc(activeKey);

  const txResult = await db.runTransaction(async (tx) => {
    const [attemptSnap, existingResultSnap, profSnap] = await Promise.all([
      tx.get(attemptRef),
      tx.get(resultRef),
      tx.get(profileRef),
    ]);

    if (!attemptSnap.exists) {
      throw new ConnectServiceError(409, 'attempt_not_started', 'No active Memora attempt.');
    }
    const attemptData = attemptSnap.data();
    if (attemptData.status === 'completed' || existingResultSnap.exists) {
      throw new ConnectServiceError(
        409,
        'already_completed',
        'Only one official Memora attempt is allowed per day.'
      );
    }

    const profData = profSnap.exists ? profSnap.data() : profile;
    const completionTimeMs = Math.max(1000, nowMs - attemptData.startedAtMs);
    const prevBest = profData.memoraBestTimeMs;
    const nextBest =
      typeof prevBest === 'number' && prevBest > 0
        ? Math.min(prevBest, completionTimeMs)
        : completionTimeMs;

    const yesterdayKey = addDaysToDateKey(activeKey, -1);
    const nextStreak =
      profData.memoraLastCompletedDateKey === yesterdayKey
        ? (profData.memoraCurrentStreak || 0) + 1
        : 1;

    tx.update(attemptRef, {
      status: 'completed',
      matchedPairs,
      movesCount: numericMoves,
      completionTimeMs,
      completedAtMs: nowMs,
      updatedAtMs: nowMs,
    });

    tx.set(resultRef, {
      uid,
      dateKey: activeKey,
      spenteeId: profData.spenteeId,
      displayName: profData.displayName,
      avatarInitial: profData.avatarInitial,
      completionTimeMs,
      movesCount: numericMoves,
      matchedPairsCount: privChallenge.totalPairs,
      difficulty: privChallenge.difficulty,
      completedAtMs: nowMs,
      likeCount: 0,
      verifiedServerSide: true,
    });

    tx.update(profileRef, {
      memoraBestTimeMs: nextBest,
      memoraCompletedCount: (profData.memoraCompletedCount || 0) + 1,
      memoraCurrentStreak: nextStreak,
      memoraLastCompletedDateKey: activeKey,
      updatedAtMs: nowMs,
    });

    tx.set(historyRef, {
      dateKey: activeKey,
      difficulty: privChallenge.difficulty,
      gridLabel: privChallenge.gridLabel,
      movesCount: numericMoves,
      completionTimeMs,
      completedAtMs: nowMs,
    });

    return {
      completionTimeMs,
      personalBestMs: nextBest,
    };
  });

  const rankings = await computeMemoraRankings({ db, dateKey: activeKey, uid });
  const globalRank = rankings.currentUserGlobalEntry
    ? rankings.currentUserGlobalEntry.globalRank
    : null;
  await historyRef.update({
    globalRank,
    totalPlayers: rankings.totalPlayers,
  });

  return {
    result: {
      dateKey: activeKey,
      difficulty: privChallenge.difficulty,
      gridLabel: privChallenge.gridLabel,
      matchedPairsCount: privChallenge.totalPairs,
      movesCount: numericMoves,
      completionTimeMs: txResult.completionTimeMs,
      globalRank,
      totalPlayers: rankings.totalPlayers,
      friendsRank: rankings.friendsRank,
      friendsTotal: rankings.friendsTotal,
      personalBestMs: txResult.personalBestMs,
    },
    serverNowMs: nowMs,
  };
}

async function getLeaderboards({ db, uid, dateKey, nowMs = Date.now() }) {
  const targetKey = dateKey || getActiveDateKeyAt(nowMs);
  const rankings = await computeMemoraRankings({ db, dateKey: targetKey, uid });

  const historySnap = await db
    .collection('game_profiles')
    .doc(uid)
    .collection('memora_history')
    .get();
  const personalHistory = historySnap.docs
    .map((d) => d.data())
    .sort((a, b) => String(b.dateKey).localeCompare(String(a.dateKey)))
    .slice(0, 30);

  return {
    ...rankings,
    personalHistory,
  };
}

module.exports = {
  setMemoraTutorialCompleted,
  maintainMemoraQueue,
  publishDailyMemoraAtNoonIst,
  ensureActiveMemoraLive,
  getDailyState,
  startAttempt,
  saveDraft,
  submitAttempt,
  getLeaderboards,
};
