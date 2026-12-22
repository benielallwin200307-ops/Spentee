'use strict';

const { getActiveDateKeyAt } = require('./connect_generator');
const { ConnectServiceError } = require('./connect_service');

const RESULTS_COLLECTION_BY_GAME = Object.freeze({
  connect: 'game_results',
  numix: 'numix_results',
  memora: 'memora_results',
});

function resolveResultsCollection(game) {
  const cleanGame = String(game || '').trim().toLowerCase();
  const col = RESULTS_COLLECTION_BY_GAME[cleanGame];
  if (!col) {
    throw new ConnectServiceError(400, 'invalid_game', 'Unsupported game type.');
  }
  return { game: cleanGame, collection: col };
}

function isValidDateKey(dateKey) {
  return /^\d{4}-\d{2}-\d{2}$/.test(String(dateKey || '').trim());
}

function isSafeUid(uid) {
  const clean = String(uid || '').trim();
  return clean.length > 0 && clean.length <= 128 && !clean.includes('/');
}

function buildResultId(game, dateKey, targetUid) {
  const { game: cleanGame } = resolveResultsCollection(game);
  const cleanDateKey = String(dateKey || '').trim();
  const cleanUid = String(targetUid || '').trim();
  if (!isValidDateKey(cleanDateKey) || !isSafeUid(cleanUid)) {
    throw new ConnectServiceError(
      400,
      'invalid_result_id',
      'Invalid game result reference.'
    );
  }
  return `${cleanGame}_${cleanDateKey}_${cleanUid}`;
}

function parseResultTarget({ game, resultId, dateKey, targetUid, nowMs = Date.now() }) {
  const resolved = resolveResultsCollection(game);
  let parsedDateKey = dateKey ? String(dateKey).trim() : '';
  let parsedUid = targetUid ? String(targetUid).trim() : '';

  const rawResultId = resultId ? String(resultId).trim() : '';
  if (rawResultId) {
    const match = /^(connect|numix|memora)_(\d{4}-\d{2}-\d{2})_(.+)$/.exec(
      rawResultId
    );
    if (!match) {
      throw new ConnectServiceError(
        400,
        'invalid_result_id',
        'Invalid result ID format.'
      );
    }
    const [, idGame, idDateKey, idUid] = match;
    if (idGame !== resolved.game) {
      throw new ConnectServiceError(
        400,
        'invalid_result_id',
        'Result ID does not match this game.'
      );
    }
    if (parsedDateKey && parsedDateKey !== idDateKey) {
      throw new ConnectServiceError(
        400,
        'invalid_result_id',
        'Result dateKey mismatch.'
      );
    }
    if (parsedUid && parsedUid !== idUid) {
      throw new ConnectServiceError(
        400,
        'invalid_result_id',
        'Result user mismatch.'
      );
    }
    parsedDateKey = idDateKey;
    parsedUid = idUid;
  }

  if (!parsedDateKey) {
    parsedDateKey = getActiveDateKeyAt(nowMs);
  }
  if (!isValidDateKey(parsedDateKey) || !isSafeUid(parsedUid)) {
    throw new ConnectServiceError(
      400,
      'invalid_result_id',
      'Valid targetUid and dateKey are required.'
    );
  }

  return {
    game: resolved.game,
    collection: resolved.collection,
    dateKey: parsedDateKey,
    targetUid: parsedUid,
    resultId: `${resolved.game}_${parsedDateKey}_${parsedUid}`,
  };
}

/**
 * Enriches Friends leaderboard entries with `resultId`, `likeCount`, and
 * `likedByCurrentUser` without scanning the full `likes` subcollections.
 *
 * `likeCount` is already stored on each result document; for friends whose
 * result has `likeCount > 0`, we perform at most one point read on the
 * current user's deterministic like doc (`.../likes/{uid}`).
 */
async function enrichFriendEntriesWithLikes({
  db,
  game,
  dateKey,
  uid,
  friendEntries,
  likeCountByUid = new Map(),
}) {
  if (!Array.isArray(friendEntries) || friendEntries.length === 0) {
    return [];
  }
  const { game: cleanGame, collection } = resolveResultsCollection(game);
  const safeDateKey = String(dateKey || '').trim();
  const entriesCol = db.collection(collection).doc(safeDateKey).collection('entries');

  const checkTargets = [];
  for (const entry of friendEntries) {
    const rawCount = likeCountByUid.has(entry.uid)
      ? likeCountByUid.get(entry.uid)
      : entry.likeCount;
    const likeCount = Math.max(0, Number(rawCount) || 0);
    const isSelf = entry.isCurrentUser === true || entry.uid === uid;
    if (!isSelf && likeCount > 0 && isSafeUid(entry.uid)) {
      checkTargets.push({
        targetUid: entry.uid,
        ref: entriesCol.doc(entry.uid).collection('likes').doc(uid),
      });
    }
  }

  const likedByMeSet = new Set();
  if (checkTargets.length > 0) {
    const snaps =
      typeof db.getAll === 'function'
        ? await db.getAll(...checkTargets.map((t) => t.ref))
        : await Promise.all(checkTargets.map((t) => t.ref.get()));
    for (let i = 0; i < checkTargets.length; i += 1) {
      if (snaps[i] && snaps[i].exists) {
        likedByMeSet.add(checkTargets[i].targetUid);
      }
    }
  }

  return friendEntries.map((entry) => {
    const rawCount = likeCountByUid.has(entry.uid)
      ? likeCountByUid.get(entry.uid)
      : entry.likeCount;
    const likeCount = Math.max(0, Number(rawCount) || 0);
    const isSelf = entry.isCurrentUser === true || entry.uid === uid;
    return {
      ...entry,
      resultId: `${cleanGame}_${safeDateKey}_${entry.uid}`,
      likeCount,
      likedByCurrentUser: !isSelf && likedByMeSet.has(entry.uid),
    };
  });
}

/**
 * Adds, removes, or toggles the authenticated user's Like on a friend's result.
 * Enforces:
 * - Authenticated user
 * - Cannot like own result
 * - Must be accepted friends with result owner (for adding a Like)
 * - Target result must exist
 * - At most one Like document per `(resultId, likerUid)`
 * - Does not touch scores, completion times, or rankings
 */
async function setResultLike({
  db,
  game,
  uid,
  resultId,
  dateKey,
  targetUid,
  liked,
  nowMs = Date.now(),
}) {
  if (!isSafeUid(uid)) {
    throw new ConnectServiceError(401, 'unauthenticated', 'Authentication required.');
  }
  const target = parseResultTarget({ game, resultId, dateKey, targetUid, nowMs });
  if (target.targetUid === uid) {
    throw new ConnectServiceError(
      400,
      'self_like_not_allowed',
      'You cannot like your own result.'
    );
  }

  const resultRef = db
    .collection(target.collection)
    .doc(target.dateKey)
    .collection('entries')
    .doc(target.targetUid);
  const friendRef = db
    .collection('game_friends')
    .doc(uid)
    .collection('list')
    .doc(target.targetUid);
  const likeRef = resultRef.collection('likes').doc(uid);

  return db.runTransaction(async (tx) => {
    const [resultSnap, friendSnap, likeSnap] = await Promise.all([
      tx.get(resultRef),
      tx.get(friendRef),
      tx.get(likeRef),
    ]);

    if (!resultSnap.exists) {
      throw new ConnectServiceError(
        404,
        'result_not_found',
        'Game result not found.'
      );
    }

    const wantLike = liked === undefined ? !likeSnap.exists : Boolean(liked);
    const currentCount = Math.max(0, Number(resultSnap.data()?.likeCount) || 0);

    if (wantLike) {
      if (!friendSnap.exists) {
        throw new ConnectServiceError(
          403,
          'not_friends',
          'You can only like results from your friends.'
        );
      }
      if (likeSnap.exists) {
        throw new ConnectServiceError(
          409,
          'already_liked',
          'You have already liked this result.'
        );
      }

      const nextCount = currentCount + 1;
      tx.set(likeRef, {
        resultId: target.resultId,
        game: target.game,
        dateKey: target.dateKey,
        targetUid: target.targetUid,
        likerUid: uid,
        createdAtMs: nowMs,
      });
      tx.update(resultRef, {
        likeCount: nextCount,
        updatedAtMs: nowMs,
      });
      return {
        resultId: target.resultId,
        game: target.game,
        dateKey: target.dateKey,
        targetUid: target.targetUid,
        likeCount: nextCount,
        likedByCurrentUser: true,
      };
    }

    // Unlike flow
    if (!likeSnap.exists) {
      if (!friendSnap.exists) {
        throw new ConnectServiceError(
          403,
          'not_friends',
          'You can only manage likes on friends\' results.'
        );
      }
      return {
        resultId: target.resultId,
        game: target.game,
        dateKey: target.dateKey,
        targetUid: target.targetUid,
        likeCount: currentCount,
        likedByCurrentUser: false,
      };
    }

    const nextCount = Math.max(0, currentCount - 1);
    tx.delete(likeRef);
    tx.update(resultRef, {
      likeCount: nextCount,
      updatedAtMs: nowMs,
    });
    return {
      resultId: target.resultId,
      game: target.game,
      dateKey: target.dateKey,
      targetUid: target.targetUid,
      likeCount: nextCount,
      likedByCurrentUser: false,
    };
  });
}

module.exports = {
  RESULTS_COLLECTION_BY_GAME,
  resolveResultsCollection,
  buildResultId,
  parseResultTarget,
  enrichFriendEntriesWithLikes,
  setResultLike,
};
