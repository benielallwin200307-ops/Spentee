'use strict';

const {
  addDaysToDateKey,
  getActiveDateKeyAt,
  getCurrentIstCalendarDateKey,
  getNextPublishAtMs,
  getWindowForDateKey,
  validatePuzzleSolution,
  generatePuzzleForDateKey,
  getBackupPuzzleForDateKey,
} = require('./connect_generator');

class ConnectServiceError extends Error {
  constructor(statusCode, code, message) {
    super(message);
    this.statusCode = statusCode;
    this.code = code;
  }
}

function sanitizeDisplayName(name) {
  const cleaned = String(name || '')
    .replace(/[\r\n\t]+/g, ' ')
    .trim();
  if (!cleaned) return 'Player';
  return cleaned.slice(0, 32);
}

function sanitizeInitial(displayName) {
  const first = sanitizeDisplayName(displayName).charAt(0).toUpperCase();
  return /[A-Z0-9]/.test(first) ? first : 'S';
}

function buildPublicPuzzlePayload(puzzle) {
  return {
    dateKey: puzzle.dateKey,
    size: puzzle.size,
    difficulty: puzzle.difficulty,
    obstacles: puzzle.obstacles,
    pairs: puzzle.pairs,
    signatureHash: puzzle.signatureHash,
    opensAtMs: puzzle.opensAtMs,
    closesAtMs: puzzle.closesAtMs,
    status: puzzle.status || 'active',
  };
}

function randomSevenDigitId() {
  return String(1000000 + Math.floor(Math.random() * 9000000));
}

async function ensureUserProfile({
  db,
  uid,
  displayName,
  nowMs = Date.now(),
  idGenerator = randomSevenDigitId,
}) {
  if (!uid || typeof uid !== 'string') {
    throw new ConnectServiceError(401, 'unauthenticated', 'Valid user ID required.');
  }
  const safeName = displayName ? sanitizeDisplayName(displayName) : null;
  const profileRef = db.collection('game_profiles').doc(uid);

  return db.runTransaction(async (tx) => {
    const profileSnap = await tx.get(profileRef);
    if (profileSnap.exists) {
      const data = profileSnap.data();
      if (safeName && safeName !== 'Player' && safeName !== data.displayName) {
        const avatarInitial = sanitizeInitial(safeName);
        tx.update(profileRef, {
          displayName: safeName,
          avatarInitial,
          updatedAtMs: nowMs,
        });
        return {
          ...data,
          displayName: safeName,
          avatarInitial,
        };
      }
      return data;
    }

    // Allocate guaranteed unique 7-digit Spentee ID once per account
    let allocatedId = null;
    for (let attempt = 0; attempt < 25; attempt += 1) {
      const candidate = String(idGenerator(attempt));
      if (!/^\d{7}$/.test(candidate)) continue;
      const claimRef = db.collection('game_id_claims').doc(candidate);
      const claimSnap = await tx.get(claimRef);
      if (!claimSnap.exists) {
        tx.set(claimRef, {
          spenteeId: candidate,
          uid,
          createdAtMs: nowMs,
        });
        allocatedId = candidate;
        break;
      }
    }

    if (!allocatedId) {
      throw new ConnectServiceError(
        503,
        'id_allocation_failed',
        'Unable to allocate unique 7-digit Spentee ID.'
      );
    }

    const finalName = safeName || 'Player';
    const profileData = {
      uid,
      spenteeId: allocatedId,
      displayName: finalName,
      avatarInitial: sanitizeInitial(finalName),
      tutorialCompleted: false,
      bestTimeMs: null,
      completedCount: 0,
      currentStreak: 0,
      longestStreak: 0,
      lastCompletedDateKey: null,
      createdAtMs: nowMs,
      updatedAtMs: nowMs,
    };
    tx.set(profileRef, profileData);
    return profileData;
  });
}

async function setTutorialCompleted({ db, uid, nowMs = Date.now() }) {
  await ensureUserProfile({ db, uid, nowMs });
  const profileRef = db.collection('game_profiles').doc(uid);
  await profileRef.update({
    tutorialCompleted: true,
    updatedAtMs: nowMs,
  });
  const snap = await profileRef.get();
  return snap.data();
}

async function loadExistingSignatures(db) {
  const snap = await db.collection('game_puzzle_signatures').get();
  const out = new Set();
  for (const doc of snap.docs) {
    out.add(doc.id);
  }
  return out;
}

/**
 * Ensures at least `targetDays` scheduled/validated puzzles exist ahead of `fromDateKey`.
 */
async function maintainPuzzleQueue({
  db,
  fromDateKey,
  targetDays = 30,
  nowMs = Date.now(),
  generatorFn = generatePuzzleForDateKey,
}) {
  const baseKey = fromDateKey || getActiveDateKeyAt(nowMs);
  const usedSignatures = await loadExistingSignatures(db);
  let generatedCount = 0;
  let backupCount = 0;

  for (let offset = 0; offset <= targetDays; offset += 1) {
    const dateKey = addDaysToDateKey(baseKey, offset);
    if (!dateKey) continue;
    const privRef = db.collection('game_puzzles_private').doc(dateKey);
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
      bundle = generatorFn({
        dateKey,
        usedSignatures,
      });
    } catch (_) {
      bundle = null;
    }

    if (
      !bundle ||
      !bundle.puzzle ||
      !validatePuzzleSolution(bundle.puzzle, bundle.solution, { minPathLen: 3 }).valid
    ) {
      bundle = getBackupPuzzleForDateKey({
        dateKey,
        usedSignatures,
      });
      backupCount += 1;
    } else if (bundle.isBackup) {
      backupCount += 1;
    } else {
      generatedCount += 1;
    }

    usedSignatures.add(bundle.puzzle.signatureHash);
    const { opensAtMs, closesAtMs } = getWindowForDateKey(dateKey);

    await db.collection('game_puzzles_private').doc(dateKey).set({
      ...bundle.puzzle,
      opensAtMs,
      closesAtMs,
      solution: bundle.solution,
      totalBends: bundle.totalBends,
      isBackup: Boolean(bundle.isBackup),
      status: offset === 0 ? 'ready' : 'scheduled',
      createdAtMs: nowMs,
    });

    await db.collection('game_puzzle_signatures').doc(bundle.puzzle.signatureHash).set({
      dateKey,
      createdAtMs: nowMs,
    });
  }

  return { generatedCount, backupCount, queueTargetDays: targetDays };
}

/**
 * Publishes `todayDateKey` puzzle at 12:00 PM IST, closes prior active puzzles,
 * and replenishes the >= 30-day queue automatically.
 */
async function publishDailyPuzzleAtNoonIst({
  db,
  nowMs = Date.now(),
  targetDateKey = null,
  targetDays = 30,
  generatorFn = generatePuzzleForDateKey,
}) {
  const activeKey = targetDateKey || getCurrentIstCalendarDateKey(nowMs);

  // Close previous active puzzles cleanly
  const activePublicSnap = await db
    .collection('game_puzzles_public')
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

  const privRef = db.collection('game_puzzles_private').doc(activeKey);
  let privSnap = await privRef.get();
  let initialQueue = { generatedCount: 0, backupCount: 0 };
  if (!privSnap.exists) {
    initialQueue = await maintainPuzzleQueue({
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
  const publicPayload = buildPublicPuzzlePayload({
    ...privData,
    dateKey: activeKey,
    opensAtMs,
    closesAtMs,
    status: 'active',
  });

  await db.collection('game_puzzles_public').doc(activeKey).set({
    ...publicPayload,
    publishedAtMs: nowMs,
  });
  await privRef.update({
    status: 'active',
    publishedAtMs: nowMs,
  });

  const tailQueue = await maintainPuzzleQueue({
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

/**
 * Ensures there is always an active live daily puzzle for `getActiveDateKeyAt(nowMs)`.
 */
async function ensureActivePuzzleLive({ db, nowMs = Date.now(), targetDays = 30 }) {
  const activeKey = getActiveDateKeyAt(nowMs);
  const publicRef = db.collection('game_puzzles_public').doc(activeKey);
  const publicSnap = await publicRef.get();
  if (publicSnap.exists && publicSnap.data().status === 'active') {
    // Check queue in background safely (keep >= 30 days available)
    const futureCheckKey = addDaysToDateKey(activeKey, targetDays);
    if (futureCheckKey) {
      const tailSnap = await db.collection('game_puzzles_private').doc(futureCheckKey).get();
      if (!tailSnap.exists) {
        await maintainPuzzleQueue({ db, fromDateKey: activeKey, targetDays, nowMs });
      }
    }
    return publicSnap.data();
  }

  await publishDailyPuzzleAtNoonIst({
    db,
    nowMs,
    targetDateKey: activeKey,
    targetDays,
  });
  const updated = await publicRef.get();
  return updated.data();
}

function getCurrentWeekKeysIst(referenceDateKey) {
  // Monday..Sunday of the week containing `referenceDateKey`
  const [y, m, d] = referenceDateKey.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d));
  const day = dt.getUTCDay(); // 0 Sun..6 Sat
  const diffFromMon = day === 0 ? -6 : 1 - day;
  const monKey = addDaysToDateKey(referenceDateKey, diffFromMon);
  const labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const keys = {};
  for (let i = 0; i < 7; i += 1) {
    keys[labels[i]] = addDaysToDateKey(monKey, i);
  }
  return keys;
}

async function computeRankingsForDate({ db, dateKey, uid }) {
  const entriesSnap = await db
    .collection('game_results')
    .doc(dateKey)
    .collection('entries')
    .get();

  const allEntries = entriesSnap.docs.map((d) => d.data());
  allEntries.sort((a, b) => {
    if (a.completionTimeMs !== b.completionTimeMs) {
      return a.completionTimeMs - b.completionTimeMs;
    }
    return (a.completedAtMs || 0) - (b.completedAtMs || 0);
  });

  const rankedGlobal = allEntries.map((entry, idx) => ({
    uid: entry.uid,
    displayName: entry.displayName || 'Player',
    avatarInitial: entry.avatarInitial || sanitizeInitial(entry.displayName),
    spenteeId: entry.spenteeId || '',
    completionTimeMs: entry.completionTimeMs,
    globalRank: idx + 1,
    isCurrentUser: entry.uid === uid,
  }));

  const currentUserGlobalEntry = rankedGlobal.find((e) => e.uid === uid) || null;

  const friendsSnap = await db
    .collection('game_friends')
    .doc(uid)
    .collection('list')
    .get();
  const friendUids = new Set([uid]);
  for (const doc of friendsSnap.docs) {
    friendUids.add(doc.id);
  }

  // Friends leaderboard strictly preserves each friend's real globalRank
  const rawFriendEntries = rankedGlobal.filter((e) => friendUids.has(e.uid));
  const likeCountByUid = new Map(
    allEntries.map((entry) => [
      entry.uid,
      Math.max(0, Number(entry.likeCount) || 0),
    ])
  );
  const { enrichFriendEntriesWithLikes } = require('./game_likes_service');
  const friendEntries = await enrichFriendEntriesWithLikes({
    db,
    game: 'connect',
    dateKey,
    uid,
    friendEntries: rawFriendEntries,
    likeCountByUid,
  });
  const myFriendsIdx = friendEntries.findIndex((e) => e.uid === uid);

  return {
    dateKey,
    totalPlayers: rankedGlobal.length,
    globalEntries: rankedGlobal.slice(0, 100),
    friendEntries,
    currentUserGlobalEntry,
    friendsRank: myFriendsIdx === -1 ? null : myFriendsIdx + 1,
    friendsTotal: friendEntries.length,
  };
}

async function getDailyState({ db, uid, displayName, nowMs = Date.now() }) {
  const profile = await ensureUserProfile({ db, uid, displayName, nowMs });
  const puzzle = await ensureActivePuzzleLive({ db, nowMs });
  const activeKey = puzzle.dateKey;

  const attemptRef = db.collection('game_attempts').doc(`${uid}_${activeKey}`);
  const attemptSnap = await attemptRef.get();
  const attemptData = attemptSnap.exists
    ? attemptSnap.data()
    : {
        dateKey: activeKey,
        status: 'not_started',
        startedAtMs: 0,
        completionTimeMs: 0,
        draftPaths: {},
      };

  let resultSummary = null;
  if (attemptData.status === 'completed') {
    const rankings = await computeRankingsForDate({ db, dateKey: activeKey, uid });
    resultSummary = {
      dateKey: activeKey,
      difficulty: puzzle.difficulty,
      gridSize: puzzle.size,
      completionTimeMs: attemptData.completionTimeMs,
      globalRank: rankings.currentUserGlobalEntry
        ? rankings.currentUserGlobalEntry.globalRank
        : null,
      totalPlayers: rankings.totalPlayers,
      friendsRank: rankings.friendsRank,
      friendsTotal: rankings.friendsTotal,
      personalBestMs: profile.bestTimeMs,
    };
  }

  // Build weekly Mon..Sun completion flags from personal history
  const weekMap = getCurrentWeekKeysIst(activeKey);
  const historySnap = await db
    .collection('game_profiles')
    .doc(uid)
    .collection('history')
    .get();
  const completedKeys = new Set(historySnap.docs.map((d) => d.id));
  const weeklyCompleted = {};
  for (const [dayLabel, k] of Object.entries(weekMap)) {
    weeklyCompleted[dayLabel] = completedKeys.has(k);
  }

  // Count incoming pending friend requests (single-field query avoids composite index requirement)
  const reqSnap = await db
    .collection('friend_requests')
    .where('toUid', '==', uid)
    .get();
  const pendingCount = reqSnap.docs
    .map((d) => d.data())
    .filter((d) => d.status === 'pending').length;

  return {
    puzzle: buildPublicPuzzlePayload(puzzle),
    profile: {
      ...profile,
      weeklyCompleted,
    },
    attempt: {
      dateKey: activeKey,
      status: attemptData.status,
      startedAtMs: attemptData.startedAtMs || 0,
      completionTimeMs: attemptData.completionTimeMs || 0,
      draftPaths: attemptData.draftPaths || {},
    },
    result: resultSummary,
    serverNowMs: nowMs,
    nextPublishAtMs: getNextPublishAtMs(nowMs),
    pendingFriendRequestsCount: pendingCount,
  };
}

async function startAttempt({ db, uid, displayName, nowMs = Date.now() }) {
  const profile = await ensureUserProfile({ db, uid, displayName, nowMs });
  const puzzle = await ensureActivePuzzleLive({ db, nowMs });
  const activeKey = puzzle.dateKey;

  if (nowMs >= puzzle.closesAtMs) {
    throw new ConnectServiceError(
      409,
      'puzzle_closed',
      'Today’s daily challenge window has closed.'
    );
  }

  const attemptRef = db.collection('game_attempts').doc(`${uid}_${activeKey}`);
  const attempt = await db.runTransaction(async (tx) => {
    const snap = await tx.get(attemptRef);
    if (snap.exists) {
      const existing = snap.data();
      if (existing.status === 'completed') {
        throw new ConnectServiceError(
          409,
          'already_completed',
          'You have already completed today’s official challenge.'
        );
      }
      return {
        ...existing,
        resumed: true,
      };
    }

    const created = {
      uid,
      dateKey: activeKey,
      startedAtMs: nowMs,
      updatedAtMs: nowMs,
      status: 'in_progress',
      draftPaths: {},
      completionTimeMs: 0,
    };
    tx.set(attemptRef, created);
    return {
      ...created,
      resumed: false,
    };
  });

  return {
    puzzle: buildPublicPuzzlePayload(puzzle),
    profile,
    attempt,
    serverNowMs: nowMs,
  };
}

async function saveDraft({ db, uid, paths, dateKey, nowMs = Date.now() }) {
  const activeKey = dateKey || getActiveDateKeyAt(nowMs);
  const puzzleSnap = await db.collection('game_puzzles_public').doc(activeKey).get();
  if (!puzzleSnap.exists) {
    throw new ConnectServiceError(404, 'puzzle_not_found', 'Active puzzle not found.');
  }
  const puzzle = puzzleSnap.data();
  if (nowMs >= puzzle.closesAtMs) {
    throw new ConnectServiceError(409, 'puzzle_closed', 'Daily challenge window closed.');
  }

  const attemptRef = db.collection('game_attempts').doc(`${uid}_${activeKey}`);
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
      draftPaths: paths && typeof paths === 'object' ? paths : {},
      updatedAtMs: nowMs,
    });
  });

  return { saved: true, serverNowMs: nowMs };
}

async function submitAttempt({
  db,
  uid,
  displayName,
  paths,
  dateKey,
  nowMs = Date.now(),
}) {
  const profile = await ensureUserProfile({ db, uid, displayName, nowMs });
  const activeKey = dateKey || getActiveDateKeyAt(nowMs);

  const privSnap = await db.collection('game_puzzles_private').doc(activeKey).get();
  if (!privSnap.exists) {
    throw new ConnectServiceError(404, 'puzzle_not_found', 'Daily puzzle not found.');
  }
  const privPuzzle = privSnap.data();
  if (nowMs > privPuzzle.closesAtMs + 15000) {
    throw new ConnectServiceError(
      409,
      'puzzle_closed',
      'Submission window for this puzzle has closed.'
    );
  }

  // Server-authoritative grid & rule validation (never trusting client status)
  const validation = validatePuzzleSolution(privPuzzle, paths, { minPathLen: 2 });
  if (!validation.valid) {
    throw new ConnectServiceError(
      400,
      'invalid_solution',
      validation.reason || 'Submitted solution does not satisfy Connect rules.'
    );
  }

  const attemptRef = db.collection('game_attempts').doc(`${uid}_${activeKey}`);
  const resultRef = db
    .collection('game_results')
    .doc(activeKey)
    .collection('entries')
    .doc(uid);
  const profileRef = db.collection('game_profiles').doc(uid);
  const historyRef = profileRef.collection('history').doc(activeKey);

  const txResult = await db.runTransaction(async (tx) => {
    const attemptSnap = await tx.get(attemptRef);
    if (!attemptSnap.exists) {
      throw new ConnectServiceError(
        409,
        'attempt_not_started',
        'No active official attempt found for today.'
      );
    }
    const attemptData = attemptSnap.data();
    if (attemptData.status === 'completed') {
      throw new ConnectServiceError(
        409,
        'already_completed',
        'Only one official attempt is allowed per daily puzzle.'
      );
    }

    const existingResultSnap = await tx.get(resultRef);
    if (existingResultSnap.exists) {
      throw new ConnectServiceError(
        409,
        'already_completed',
        'Official result already recorded.'
      );
    }

    const profSnap = await tx.get(profileRef);
    const profData = profSnap.exists ? profSnap.data() : profile;

    // Server-authoritative elapsed time (ignores any client-submitted duration!)
    const completionTimeMs = Math.max(1000, nowMs - attemptData.startedAtMs);
    const prevBest = profData.bestTimeMs;
    const nextBest =
      typeof prevBest === 'number' && prevBest > 0
        ? Math.min(prevBest, completionTimeMs)
        : completionTimeMs;

    const yesterdayKey = addDaysToDateKey(activeKey, -1);
    const prevStreak = profData.currentStreak || 0;
    const nextStreak =
      profData.lastCompletedDateKey === yesterdayKey ? prevStreak + 1 : 1;
    const nextLongest = Math.max(profData.longestStreak || 0, nextStreak);
    const nextCompletedCount = (profData.completedCount || 0) + 1;

    tx.update(attemptRef, {
      status: 'completed',
      completionTimeMs,
      completedAtMs: nowMs,
      draftPaths: paths,
      updatedAtMs: nowMs,
    });

    tx.set(resultRef, {
      uid,
      dateKey: activeKey,
      spenteeId: profData.spenteeId,
      displayName: profData.displayName,
      avatarInitial: profData.avatarInitial,
      completionTimeMs,
      difficulty: privPuzzle.difficulty,
      gridSize: privPuzzle.size,
      completedAtMs: nowMs,
      likeCount: 0,
      verifiedServerSide: true,
    });

    tx.update(profileRef, {
      bestTimeMs: nextBest,
      completedCount: nextCompletedCount,
      currentStreak: nextStreak,
      longestStreak: nextLongest,
      lastCompletedDateKey: activeKey,
      updatedAtMs: nowMs,
    });

    tx.set(historyRef, {
      dateKey: activeKey,
      difficulty: privPuzzle.difficulty,
      gridSize: privPuzzle.size,
      completionTimeMs,
      completedAtMs: nowMs,
    });

    return {
      completionTimeMs,
      personalBestMs: nextBest,
      currentStreak: nextStreak,
      longestStreak: nextLongest,
    };
  });

  const rankings = await computeRankingsForDate({ db, dateKey: activeKey, uid });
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
      difficulty: privPuzzle.difficulty,
      gridSize: privPuzzle.size,
      completionTimeMs: txResult.completionTimeMs,
      globalRank,
      totalPlayers: rankings.totalPlayers,
      friendsRank: rankings.friendsRank,
      friendsTotal: rankings.friendsTotal,
      personalBestMs: txResult.personalBestMs,
    },
    currentStreak: txResult.currentStreak,
    longestStreak: txResult.longestStreak,
    serverNowMs: nowMs,
  };
}

async function getLeaderboards({ db, uid, dateKey, nowMs = Date.now() }) {
  const targetKey = dateKey || getActiveDateKeyAt(nowMs);
  const rankings = await computeRankingsForDate({ db, dateKey: targetKey, uid });

  const historySnap = await db
    .collection('game_profiles')
    .doc(uid)
    .collection('history')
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

async function lookupBySpenteeId({ db, uid, spenteeId }) {
  const cleanId = String(spenteeId || '').trim();
  if (!/^\d{7}$/.test(cleanId)) {
    throw new ConnectServiceError(
      400,
      'invalid_spentee_id',
      'Enter a valid 7-digit Spentee ID.'
    );
  }
  const claimSnap = await db.collection('game_id_claims').doc(cleanId).get();
  if (!claimSnap.exists) {
    return { found: false, spenteeId: cleanId };
  }
  const targetUid = claimSnap.data().uid;
  const profSnap = await db.collection('game_profiles').doc(targetUid).get();
  if (!profSnap.exists) {
    return { found: false, spenteeId: cleanId };
  }
  const prof = profSnap.data();

  if (targetUid === uid) {
    return {
      found: true,
      spenteeId: prof.spenteeId,
      displayName: prof.displayName,
      avatarInitial: prof.avatarInitial,
      isSelf: true,
      isAlreadyFriend: false,
      requestStatus: null,
    };
  }

  const friendSnap = await db
    .collection('game_friends')
    .doc(uid)
    .collection('list')
    .doc(targetUid)
    .get();

  const outgoingSnap = await db
    .collection('friend_requests')
    .doc(`${uid}_${targetUid}`)
    .get();

  return {
    found: true,
    spenteeId: prof.spenteeId,
    displayName: prof.displayName,
    avatarInitial: prof.avatarInitial,
    isSelf: false,
    isAlreadyFriend: friendSnap.exists,
    requestStatus: outgoingSnap.exists ? outgoingSnap.data().status : null,
  };
}

async function sendFriendRequest({
  db,
  uid,
  displayName,
  targetSpenteeId,
  nowMs = Date.now(),
}) {
  const cleanId = String(targetSpenteeId || '').trim();
  if (!/^\d{7}$/.test(cleanId)) {
    throw new ConnectServiceError(
      400,
      'invalid_spentee_id',
      'Please enter a valid 7-digit Spentee ID.'
    );
  }

  const myProfile = await ensureUserProfile({ db, uid, displayName, nowMs });
  const claimSnap = await db.collection('game_id_claims').doc(cleanId).get();
  if (!claimSnap.exists) {
    throw new ConnectServiceError(404, 'user_not_found', 'No player found with that 7-digit ID.');
  }

  const targetUid = claimSnap.data().uid;
  if (targetUid === uid) {
    throw new ConnectServiceError(400, 'cannot_add_self', 'You cannot add your own Spentee ID.');
  }

  const targetSnap = await db.collection('game_profiles').doc(targetUid).get();
  if (!targetSnap.exists) {
    throw new ConnectServiceError(404, 'user_not_found', 'Player profile not available.');
  }
  const targetProf = targetSnap.data();

  const alreadyFriendSnap = await db
    .collection('game_friends')
    .doc(uid)
    .collection('list')
    .doc(targetUid)
    .get();
  if (alreadyFriendSnap.exists) {
    throw new ConnectServiceError(409, 'already_friends', 'Already connected as friends.');
  }

  // If target already sent an incoming request, accept it cleanly
  const reverseReqRef = db.collection('friend_requests').doc(`${targetUid}_${uid}`);
  const reverseReqSnap = await reverseReqRef.get();
  if (reverseReqSnap.exists && reverseReqSnap.data().status === 'pending') {
    return respondFriendRequest({
      db,
      uid,
      requestId: `${targetUid}_${uid}`,
      accept: true,
      nowMs,
    });
  }

  const reqId = `${uid}_${targetUid}`;
  const reqRef = db.collection('friend_requests').doc(reqId);
  const existingReq = await reqRef.get();
  if (existingReq.exists && existingReq.data().status === 'pending') {
    return { status: 'pending', requestId: reqId };
  }

  const payload = {
    requestId: reqId,
    fromUid: uid,
    fromSpenteeId: myProfile.spenteeId,
    fromDisplayName: myProfile.displayName,
    toUid: targetUid,
    toSpenteeId: targetProf.spenteeId,
    toDisplayName: targetProf.displayName,
    status: 'pending',
    createdAtMs: nowMs,
    updatedAtMs: nowMs,
  };
  await reqRef.set(payload);
  return payload;
}

async function respondFriendRequest({ db, uid, requestId, accept, nowMs = Date.now() }) {
  const reqRef = db.collection('friend_requests').doc(String(requestId || '').trim());
  const reqSnap = await reqRef.get();
  if (!reqSnap.exists) {
    throw new ConnectServiceError(404, 'request_not_found', 'Friend request not found.');
  }
  const reqData = reqSnap.data();
  if (reqData.toUid !== uid) {
    throw new ConnectServiceError(
      403,
      'forbidden',
      'Only the recipient can respond to this friend request.'
    );
  }
  if (reqData.status !== 'pending') {
    return reqData;
  }

  const status = accept ? 'accepted' : 'rejected';
  await reqRef.update({
    status,
    updatedAtMs: nowMs,
  });

  if (accept) {
    const [fromSnap, toSnap] = await Promise.all([
      db.collection('game_profiles').doc(reqData.fromUid).get(),
      db.collection('game_profiles').doc(reqData.toUid).get(),
    ]);
    const fromProf = fromSnap.exists ? fromSnap.data() : {};
    const toProf = toSnap.exists ? toSnap.data() : {};

    await Promise.all([
      db
        .collection('game_friends')
        .doc(reqData.toUid)
        .collection('list')
        .doc(reqData.fromUid)
        .set({
          friendUid: reqData.fromUid,
          spenteeId: fromProf.spenteeId || reqData.fromSpenteeId,
          displayName: fromProf.displayName || reqData.fromDisplayName,
          avatarInitial: fromProf.avatarInitial || sanitizeInitial(reqData.fromDisplayName),
          addedAtMs: nowMs,
        }),
      db
        .collection('game_friends')
        .doc(reqData.fromUid)
        .collection('list')
        .doc(reqData.toUid)
        .set({
          friendUid: reqData.toUid,
          spenteeId: toProf.spenteeId || reqData.toSpenteeId,
          displayName: toProf.displayName || reqData.toDisplayName,
          avatarInitial: toProf.avatarInitial || sanitizeInitial(reqData.toDisplayName),
          addedAtMs: nowMs,
        }),
    ]);
  }

  return {
    ...reqData,
    status,
    updatedAtMs: nowMs,
  };
}

async function listFriendsAndRequests({ db, uid }) {
  const [friendsSnap, incomingSnap, outgoingSnap] = await Promise.all([
    db.collection('game_friends').doc(uid).collection('list').get(),
    db.collection('friend_requests').where('toUid', '==', uid).get(),
    db.collection('friend_requests').where('fromUid', '==', uid).get(),
  ]);

  return {
    friends: friendsSnap.docs.map((d) => d.data()),
    incomingRequests: incomingSnap.docs
      .map((d) => d.data())
      .filter((d) => d.status === 'pending'),
    outgoingRequests: outgoingSnap.docs
      .map((d) => d.data())
      .filter((d) => d.status === 'pending'),
  };
}

module.exports = {
  ConnectServiceError,
  ensureUserProfile,
  setTutorialCompleted,
  maintainPuzzleQueue,
  publishDailyPuzzleAtNoonIst,
  ensureActivePuzzleLive,
  getDailyState,
  startAttempt,
  saveDraft,
  submitAttempt,
  getLeaderboards,
  lookupBySpenteeId,
  sendFriendRequest,
  respondFriendRequest,
  listFriendsAndRequests,
};
