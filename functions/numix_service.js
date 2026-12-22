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
  NUMIX_MAX_LIVES,
  validateNumixChallenge,
  generateNumixForDateKey,
  getBackupNumixForDateKey,
} = require('./numix_generator');

function sanitizeInitial(name) {
  const first = String(name || 'P').trim().charAt(0).toUpperCase();
  return /[A-Z0-9]/.test(first) ? first : 'S';
}

function buildPublicNumixPayload(challenge) {
  return {
    dateKey: challenge.dateKey,
    difficulty: challenge.difficulty,
    questionCount: challenge.questionCount,
    timeLimitSec: 0,
    maxLives: challenge.maxLives || NUMIX_MAX_LIVES,
    questions: challenge.questions,
    signatureHash: challenge.signatureHash,
    opensAtMs: challenge.opensAtMs,
    closesAtMs: challenge.closesAtMs,
    status: challenge.status || 'active',
  };
}

async function setNumixTutorialCompleted({ db, uid, nowMs = Date.now() }) {
  await ensureUserProfile({ db, uid, nowMs });
  const ref = db.collection('game_profiles').doc(uid);
  await ref.update({
    numixTutorialCompleted: true,
    updatedAtMs: nowMs,
  });
  const snap = await ref.get();
  return snap.data();
}

async function loadExistingNumixSignatures(db) {
  const snap = await db.collection('numix_challenge_signatures').get();
  const out = new Set();
  for (const doc of snap.docs) {
    out.add(doc.id);
  }
  return out;
}

async function maintainNumixQueue({
  db,
  fromDateKey,
  targetDays = 30,
  nowMs = Date.now(),
  generatorFn = generateNumixForDateKey,
}) {
  const baseKey = fromDateKey || getActiveDateKeyAt(nowMs);
  const usedSignatures = await loadExistingNumixSignatures(db);
  let generatedCount = 0;
  let backupCount = 0;

  for (let offset = 0; offset <= targetDays; offset += 1) {
    const dateKey = addDaysToDateKey(baseKey, offset);
    if (!dateKey) continue;
    const privRef = db.collection('numix_challenges_private').doc(dateKey);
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

    if (
      !bundle ||
      !bundle.challenge ||
      !validateNumixChallenge(bundle.challenge, bundle.answers).valid
    ) {
      bundle = getBackupNumixForDateKey({ dateKey, usedSignatures });
      backupCount += 1;
    } else if (bundle.isBackup) {
      backupCount += 1;
    } else {
      generatedCount += 1;
    }

    usedSignatures.add(bundle.challenge.signatureHash);
    const { opensAtMs, closesAtMs } = getWindowForDateKey(dateKey);

    await db.collection('numix_challenges_private').doc(dateKey).set({
      ...bundle.challenge,
      opensAtMs,
      closesAtMs,
      answers: bundle.answers,
      rules: bundle.rules,
      isBackup: Boolean(bundle.isBackup),
      status: offset === 0 ? 'ready' : 'scheduled',
      createdAtMs: nowMs,
    });

    await db.collection('numix_challenge_signatures').doc(bundle.challenge.signatureHash).set({
      dateKey,
      createdAtMs: nowMs,
    });
  }

  return { generatedCount, backupCount, queueTargetDays: targetDays };
}

async function publishDailyNumixAtNoonIst({
  db,
  nowMs = Date.now(),
  targetDateKey = null,
  targetDays = 30,
  generatorFn = generateNumixForDateKey,
}) {
  const activeKey = targetDateKey || getCurrentIstCalendarDateKey(nowMs);

  const activePublicSnap = await db
    .collection('numix_challenges_public')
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

  const privRef = db.collection('numix_challenges_private').doc(activeKey);
  let privSnap = await privRef.get();
  let initialQueue = { generatedCount: 0, backupCount: 0 };
  if (!privSnap.exists) {
    initialQueue = await maintainNumixQueue({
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
  const publicPayload = buildPublicNumixPayload({
    ...privData,
    dateKey: activeKey,
    opensAtMs,
    closesAtMs,
    status: 'active',
  });

  await db.collection('numix_challenges_public').doc(activeKey).set({
    ...publicPayload,
    publishedAtMs: nowMs,
  });
  await privRef.update({
    status: 'active',
    publishedAtMs: nowMs,
  });

  const tailQueue = await maintainNumixQueue({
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

async function ensureActiveNumixLive({ db, nowMs = Date.now(), targetDays = 30 }) {
  const activeKey = getActiveDateKeyAt(nowMs);
  const publicRef = db.collection('numix_challenges_public').doc(activeKey);
  const publicSnap = await publicRef.get();
  if (publicSnap.exists && publicSnap.data().status === 'active') {
    const futureKey = addDaysToDateKey(activeKey, targetDays);
    if (futureKey) {
      const tail = await db.collection('numix_challenges_private').doc(futureKey).get();
      if (!tail.exists) {
        await maintainNumixQueue({ db, fromDateKey: activeKey, targetDays, nowMs });
      }
    }
    return publicSnap.data();
  }

  await publishDailyNumixAtNoonIst({
    db,
    nowMs,
    targetDateKey: activeKey,
    targetDays,
  });
  const updated = await publicRef.get();
  return updated.data();
}

function compareNumixEntries(a, b) {
  const aCorrect = Number(a?.correctCount) || 0;
  const bCorrect = Number(b?.correctCount) || 0;
  if (aCorrect !== bCorrect) {
    return bCorrect - aCorrect;
  }
  const aTime = Number(a?.completionTimeMs) || 0;
  const bTime = Number(b?.completionTimeMs) || 0;
  if (aTime !== bTime) {
    return aTime - bTime;
  }
  const aSubmitted = Number(a?.completedAtMs) || 0;
  const bSubmitted = Number(b?.completedAtMs) || 0;
  if (aSubmitted !== bSubmitted) {
    return aSubmitted - bSubmitted;
  }
  return String(a?.uid || '').localeCompare(String(b?.uid || ''));
}

async function computeNumixRankings({ db, dateKey, uid }) {
  const snap = await db
    .collection('numix_results')
    .doc(dateKey)
    .collection('entries')
    .get();

  const allEntries = snap.docs.map((d) => d.data());
  // Rank primarily by highest correctCount, then lowest completionTimeMs, then earliest completedAtMs
  allEntries.sort(compareNumixEntries);

  const rankedGlobal = allEntries.map((entry, idx) => ({
    uid: entry.uid,
    displayName: entry.displayName || 'Player',
    avatarInitial: entry.avatarInitial || sanitizeInitial(entry.displayName),
    spenteeId: entry.spenteeId || '',
    completionTimeMs: entry.completionTimeMs,
    accuracyPercent: entry.accuracyPercent ?? 0,
    correctCount: entry.correctCount ?? 0,
    totalQuestions: entry.totalQuestions ?? 6,
    livesUsed: entry.livesUsed ?? 0,
    challengeStatus: entry.challengeStatus || 'completed',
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
    game: 'numix',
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
  const challenge = await ensureActiveNumixLive({ db, nowMs });
  const activeKey = challenge.dateKey;

  const attemptSnap = await db.collection('numix_attempts').doc(`${uid}_${activeKey}`).get();
  const rawAttempt = attemptSnap.exists
    ? attemptSnap.data()
    : {
        dateKey: activeKey,
        status: 'not_started',
        startedAtMs: 0,
        completionTimeMs: 0,
        currentIndex: 0,
        answersGiven: [],
        correctCount: 0,
        incorrectCount: 0,
        livesRemaining: NUMIX_MAX_LIVES,
        livesUsed: 0,
        maxLives: NUMIX_MAX_LIVES,
        questionsAttempted: 0,
      };
  const answersLen = Array.isArray(rawAttempt.answersGiven)
    ? rawAttempt.answersGiven.length
    : 0;
  const derivedWrong = Array.isArray(rawAttempt.answersGiven)
    ? rawAttempt.answersGiven.filter((a) => !a.isCorrect).length
    : (rawAttempt.incorrectCount || 0);
  const livesUsed = Number.isInteger(rawAttempt.livesUsed)
    ? rawAttempt.livesUsed
    : Math.min(NUMIX_MAX_LIVES, derivedWrong);
  const livesRemaining = Number.isInteger(rawAttempt.livesRemaining)
    ? rawAttempt.livesRemaining
    : Math.max(0, NUMIX_MAX_LIVES - livesUsed);
  const attempt = {
    ...rawAttempt,
    livesUsed,
    livesRemaining,
    maxLives: rawAttempt.maxLives || NUMIX_MAX_LIVES,
    questionsAttempted: rawAttempt.questionsAttempted ?? answersLen,
  };

  let resultSummary = null;
  if (attempt.status === 'completed' || attempt.status === 'failed') {
    const rankings = await computeNumixRankings({ db, dateKey: activeKey, uid });
    resultSummary = {
      dateKey: activeKey,
      difficulty: challenge.difficulty,
      status: attempt.status,
      totalQuestions: challenge.questionCount,
      questionsAttempted: attempt.questionsAttempted,
      correctCount: attempt.correctCount || 0,
      incorrectCount: attempt.incorrectCount ?? livesUsed,
      livesUsed,
      maxLives: NUMIX_MAX_LIVES,
      accuracyPercent: attempt.accuracyPercent || 0,
      completionTimeMs: attempt.completionTimeMs || 0,
      globalRank: rankings.currentUserGlobalEntry
        ? rankings.currentUserGlobalEntry.globalRank
        : null,
      totalPlayers: rankings.totalPlayers,
      friendsRank: rankings.friendsRank,
      friendsTotal: rankings.friendsTotal,
      personalBestMs: profile.numixBestTimeMs ?? null,
    };
  }

  return {
    challenge: buildPublicNumixPayload(challenge),
    profile: {
      uid: profile.uid,
      spenteeId: profile.spenteeId,
      displayName: profile.displayName,
      avatarInitial: profile.avatarInitial,
      tutorialCompleted: profile.numixTutorialCompleted === true,
      bestTimeMs: profile.numixBestTimeMs ?? null,
      completedCount: profile.numixCompletedCount || 0,
      currentStreak: profile.numixCurrentStreak || 0,
    },
    attempt,
    result: resultSummary,
    serverNowMs: nowMs,
    nextPublishAtMs: getNextPublishAtMs(nowMs),
  };
}

async function startAttempt({ db, uid, displayName, nowMs = Date.now() }) {
  const profile = await ensureUserProfile({ db, uid, displayName, nowMs });
  const challenge = await ensureActiveNumixLive({ db, nowMs });
  const activeKey = challenge.dateKey;

  if (nowMs >= challenge.closesAtMs) {
    throw new ConnectServiceError(
      409,
      'challenge_closed',
      'Today’s Numix daily challenge window has closed.'
    );
  }

  const attemptRef = db.collection('numix_attempts').doc(`${uid}_${activeKey}`);
  const attempt = await db.runTransaction(async (tx) => {
    const snap = await tx.get(attemptRef);
    if (snap.exists) {
      const existing = snap.data();
      if (existing.status === 'completed' || existing.status === 'failed') {
        throw new ConnectServiceError(
          409,
          'already_completed',
          'You have already completed today’s official Numix challenge.'
        );
      }
      return {
        ...existing,
        livesUsed: existing.livesUsed ?? 0,
        livesRemaining: existing.livesRemaining ?? NUMIX_MAX_LIVES,
        maxLives: existing.maxLives || NUMIX_MAX_LIVES,
        questionsAttempted:
          existing.questionsAttempted ??
          (Array.isArray(existing.answersGiven) ? existing.answersGiven.length : 0),
        resumed: true,
      };
    }

    const created = {
      uid,
      dateKey: activeKey,
      startedAtMs: nowMs,
      updatedAtMs: nowMs,
      status: 'in_progress',
      currentIndex: 0,
      answersGiven: [],
      correctCount: 0,
      incorrectCount: 0,
      livesRemaining: NUMIX_MAX_LIVES,
      livesUsed: 0,
      maxLives: NUMIX_MAX_LIVES,
      questionsAttempted: 0,
      completionTimeMs: 0,
      accuracyPercent: 0,
    };
    tx.set(attemptRef, created);
    return { ...created, resumed: false };
  });

  return {
    challenge: buildPublicNumixPayload(challenge),
    profile,
    attempt,
    serverNowMs: nowMs,
  };
}

/**
 * Validates and persists one question answer on the server under the 3-life rule
 * with a server-authoritative count-up timer (no countdown/timeout).
 */
async function submitAnswer({
  db,
  uid,
  displayName,
  questionId,
  chosenOption,
  dateKey,
  nowMs = Date.now(),
}) {
  if (!questionId || chosenOption === undefined || chosenOption === null) {
    throw new ConnectServiceError(
      400,
      'invalid_answer',
      'A questionId and numeric option are required.'
    );
  }
  const numericChoice = Number(chosenOption);
  if (!Number.isFinite(numericChoice)) {
    throw new ConnectServiceError(400, 'invalid_answer', 'Invalid option value.');
  }

  const profile = await ensureUserProfile({ db, uid, displayName, nowMs });
  const activeKey = dateKey || getActiveDateKeyAt(nowMs);
  const privSnap = await db.collection('numix_challenges_private').doc(activeKey).get();
  if (!privSnap.exists) {
    throw new ConnectServiceError(404, 'challenge_not_found', 'Numix challenge not found.');
  }
  const privChallenge = privSnap.data();
  if (nowMs > privChallenge.closesAtMs + 15000) {
    throw new ConnectServiceError(409, 'challenge_closed', 'Submission window closed.');
  }

  const attemptRef = db.collection('numix_attempts').doc(`${uid}_${activeKey}`);
  const resultRef = db
    .collection('numix_results')
    .doc(activeKey)
    .collection('entries')
    .doc(uid);
  const profileRef = db.collection('game_profiles').doc(uid);
  const historyRef = profileRef.collection('numix_history').doc(activeKey);

  const txOut = await db.runTransaction(async (tx) => {
    const [attemptSnap, existingResultSnap, profSnap] = await Promise.all([
      tx.get(attemptRef),
      tx.get(resultRef),
      tx.get(profileRef),
    ]);

    if (!attemptSnap.exists) {
      throw new ConnectServiceError(
        409,
        'attempt_not_started',
        'Start today’s Numix challenge first.'
      );
    }
    const attemptData = attemptSnap.data();
    if (
      attemptData.status === 'completed' ||
      attemptData.status === 'failed' ||
      existingResultSnap.exists
    ) {
      throw new ConnectServiceError(
        409,
        'already_completed',
        'Only one official Numix attempt is allowed per day.'
      );
    }

    const totalQuestions = privChallenge.questions.length;
    const answersGiven = Array.isArray(attemptData.answersGiven)
      ? [...attemptData.answersGiven]
      : [];

    const existingWrong = answersGiven.filter((a) => !a.isCorrect).length;
    const priorLivesRemaining = Number.isInteger(attemptData.livesRemaining)
      ? attemptData.livesRemaining
      : Math.max(0, NUMIX_MAX_LIVES - existingWrong);
    if (existingWrong >= NUMIX_MAX_LIVES || priorLivesRemaining <= 0) {
      throw new ConnectServiceError(
        409,
        'no_lives_remaining',
        'All 3 lives have been used for today’s Numix challenge.'
      );
    }

    if (answersGiven.some((a) => a.questionId === questionId)) {
      throw new ConnectServiceError(
        409,
        'duplicate_question_answer',
        'This question has already been answered.'
      );
    }

    const currentQ = privChallenge.questions[attemptData.currentIndex];
    if (!currentQ || currentQ.id !== questionId) {
      throw new ConnectServiceError(
        400,
        'invalid_question_order',
        'Question out of sync with active attempt.'
      );
    }

    const correctAns = privChallenge.answers[currentQ.id];
    const isCorrect = numericChoice === correctAns;
    const answerFeedback = {
      questionId: currentQ.id,
      chosenOption: numericChoice,
      correctAnswer: correctAns,
      isCorrect,
    };
    answersGiven.push(answerFeedback);

    const correctCount = answersGiven.filter((a) => a.isCorrect).length;
    const wrongCount = answersGiven.filter((a) => !a.isCorrect).length;
    const questionsAttempted = answersGiven.length;
    const livesUsed = Math.min(NUMIX_MAX_LIVES, wrongCount);
    const livesRemaining = Math.max(0, NUMIX_MAX_LIVES - livesUsed);
    const accuracyPercent = Math.round((correctCount / totalQuestions) * 100);

    const hasFailed = livesRemaining <= 0;
    const hasCompletedAll = questionsAttempted >= totalQuestions && !hasFailed;
    const isFinished = hasFailed || hasCompletedAll;
    const finalStatus = hasFailed ? 'failed' : 'completed';

    if (!isFinished) {
      const updatedAttempt = {
        ...attemptData,
        currentIndex: questionsAttempted,
        answersGiven,
        correctCount,
        incorrectCount: wrongCount,
        livesRemaining,
        livesUsed,
        maxLives: NUMIX_MAX_LIVES,
        questionsAttempted,
        updatedAtMs: nowMs,
      };
      tx.update(attemptRef, {
        currentIndex: questionsAttempted,
        answersGiven,
        correctCount,
        incorrectCount: wrongCount,
        livesRemaining,
        livesUsed,
        maxLives: NUMIX_MAX_LIVES,
        questionsAttempted,
        updatedAtMs: nowMs,
      });
      return {
        completed: false,
        answerFeedback,
        attempt: updatedAttempt,
      };
    }

    // Server-authoritative count-up elapsed time (no time limit cap)
    const completionTimeMs = Math.max(1000, nowMs - attemptData.startedAtMs);
    const profData = profSnap.exists ? profSnap.data() : profile;

    const prevBest = profData.numixBestTimeMs;
    const qualifiesForBest = finalStatus === 'completed';
    const nextBest = qualifiesForBest
      ? typeof prevBest === 'number' && prevBest > 0
        ? Math.min(prevBest, completionTimeMs)
        : completionTimeMs
      : prevBest ?? null;

    const yesterdayKey = addDaysToDateKey(activeKey, -1);
    const nextStreak =
      finalStatus === 'completed'
        ? (profData.numixLastCompletedDateKey === yesterdayKey
            ? (profData.numixCurrentStreak || 0) + 1
            : 1)
        : (profData.numixCurrentStreak || 0);

    tx.update(attemptRef, {
      status: finalStatus,
      currentIndex: questionsAttempted,
      answersGiven,
      correctCount,
      incorrectCount: wrongCount,
      livesRemaining,
      livesUsed,
      maxLives: NUMIX_MAX_LIVES,
      questionsAttempted,
      accuracyPercent,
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
      accuracyPercent,
      correctCount,
      incorrectCount: wrongCount,
      livesUsed,
      maxLives: NUMIX_MAX_LIVES,
      questionsAttempted,
      totalQuestions,
      challengeStatus: finalStatus,
      difficulty: privChallenge.difficulty,
      completedAtMs: nowMs,
      likeCount: 0,
      verifiedServerSide: true,
    });

    tx.update(profileRef, {
      numixBestTimeMs: nextBest,
      numixCompletedCount:
        finalStatus === 'completed'
          ? (profData.numixCompletedCount || 0) + 1
          : (profData.numixCompletedCount || 0),
      numixCurrentStreak: nextStreak,
      ...(finalStatus === 'completed'
        ? { numixLastCompletedDateKey: activeKey }
        : {}),
      updatedAtMs: nowMs,
    });

    tx.set(historyRef, {
      dateKey: activeKey,
      difficulty: privChallenge.difficulty,
      status: finalStatus,
      completionTimeMs,
      accuracyPercent,
      correctCount,
      incorrectCount: wrongCount,
      livesUsed,
      questionsAttempted,
      totalQuestions,
      completedAtMs: nowMs,
    });

    return {
      completed: true,
      answerFeedback,
      status: finalStatus,
      completionTimeMs,
      correctCount,
      incorrectCount: wrongCount,
      livesUsed,
      maxLives: NUMIX_MAX_LIVES,
      questionsAttempted,
      totalQuestions,
      accuracyPercent,
      personalBestMs: nextBest,
    };
  });

  if (!txOut.completed) {
    return {
      completed: false,
      answerFeedback: txOut.answerFeedback,
      attempt: txOut.attempt,
      serverNowMs: nowMs,
    };
  }

  const rankings = await computeNumixRankings({ db, dateKey: activeKey, uid });
  const globalRank = rankings.currentUserGlobalEntry
    ? rankings.currentUserGlobalEntry.globalRank
    : null;
  await historyRef.update({
    globalRank,
    totalPlayers: rankings.totalPlayers,
  });

  return {
    completed: true,
    answerFeedback: txOut.answerFeedback,
    result: {
      dateKey: activeKey,
      difficulty: privChallenge.difficulty,
      status: txOut.status,
      totalQuestions: txOut.totalQuestions,
      questionsAttempted: txOut.questionsAttempted,
      correctCount: txOut.correctCount,
      incorrectCount: txOut.incorrectCount,
      livesUsed: txOut.livesUsed,
      maxLives: txOut.maxLives,
      accuracyPercent: txOut.accuracyPercent,
      completionTimeMs: txOut.completionTimeMs,
      globalRank,
      totalPlayers: rankings.totalPlayers,
      friendsRank: rankings.friendsRank,
      friendsTotal: rankings.friendsTotal,
      personalBestMs: txOut.personalBestMs,
    },
    serverNowMs: nowMs,
  };
}

async function getLeaderboards({ db, uid, dateKey, nowMs = Date.now() }) {
  const targetKey = dateKey || getActiveDateKeyAt(nowMs);
  const rankings = await computeNumixRankings({ db, dateKey: targetKey, uid });

  const historySnap = await db
    .collection('game_profiles')
    .doc(uid)
    .collection('numix_history')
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
  setNumixTutorialCompleted,
  maintainNumixQueue,
  publishDailyNumixAtNoonIst,
  ensureActiveNumixLive,
  compareNumixEntries,
  computeNumixRankings,
  getDailyState,
  startAttempt,
  submitAnswer,
  getLeaderboards,
};
