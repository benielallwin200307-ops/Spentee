'use strict';

const { ConnectServiceError } = require('./connect_service');
const memoraService = require('./memora_service');
const likesService = require('./game_likes_service');

function extractBearerToken(req) {
  const authHeader =
    req.headers?.authorization || req.headers?.Authorization || '';
  if (typeof authHeader !== 'string') return '';
  const match = /^Bearer\s+(.+)$/i.exec(authHeader.trim());
  return match ? match[1].trim() : '';
}

function sendJson(res, statusCode, payload) {
  res.status(statusCode);
  if (typeof res.set === 'function') {
    res.set('Content-Type', 'application/json');
    res.set('Cache-Control', 'no-store');
  }
  res.json(payload);
}

function createMemoraHandler({
  verifyIdToken,
  getDb,
  nowProvider = () => Date.now(),
  logger = console,
}) {
  return async (req, res) => {
    if (req.method !== 'POST') {
      return sendJson(res, 405, {
        error: 'method_not_allowed',
        message: 'Use POST.',
      });
    }

    const token = extractBearerToken(req);
    if (!token) {
      return sendJson(res, 401, {
        error: 'missing_auth',
        message: 'Authorization Bearer token required.',
      });
    }

    let decoded;
    try {
      decoded = await verifyIdToken(token);
    } catch (_) {
      return sendJson(res, 401, {
        error: 'invalid_auth',
        message: 'Authentication failed or expired.',
      });
    }

    if (!decoded || !decoded.uid) {
      return sendJson(res, 401, {
        error: 'invalid_auth',
        message: 'Authenticated user UID unavailable.',
      });
    }

    const body = req.body && typeof req.body === 'object' ? req.body : {};
    const action = String(body.action || '').trim();
    const uid = String(decoded.uid);
    const displayName = body.displayName || decoded.name || 'Player';
    const nowMs = nowProvider();
    const db = getDb();

    try {
      let data;
      switch (action) {
        case 'getDailyState':
          data = await memoraService.getDailyState({
            db,
            uid,
            displayName,
            nowMs,
          });
          break;
        case 'setTutorialCompleted':
          data = await memoraService.setMemoraTutorialCompleted({ db, uid, nowMs });
          break;
        case 'startAttempt':
          data = await memoraService.startAttempt({
            db,
            uid,
            displayName,
            nowMs,
          });
          break;
        case 'saveDraft':
          data = await memoraService.saveDraft({
            db,
            uid,
            matchedPairs: body.matchedPairs,
            movesCount: body.movesCount,
            dateKey: body.dateKey,
            nowMs,
          });
          break;
        case 'submitAttempt':
          data = await memoraService.submitAttempt({
            db,
            uid,
            displayName,
            matchedPairs: body.matchedPairs,
            movesCount: body.movesCount,
            dateKey: body.dateKey,
            nowMs,
          });
          break;
        case 'getLeaderboards':
          data = await memoraService.getLeaderboards({
            db,
            uid,
            dateKey: body.dateKey,
            nowMs,
          });
          break;
        case 'likeResult':
        case 'unlikeResult':
        case 'toggleResultLike':
          data = await likesService.setResultLike({
            db,
            game: 'memora',
            uid,
            resultId: body.resultId,
            dateKey: body.dateKey,
            targetUid: body.targetUid,
            liked:
              action === 'likeResult'
                ? true
                : action === 'unlikeResult'
                  ? false
                  : body.liked,
            nowMs,
          });
          break;
        default:
          return sendJson(res, 400, {
            error: 'unknown_action',
            message: 'Unsupported Memora action.',
          });
      }
      return sendJson(res, 200, { ok: true, data });
    } catch (err) {
      if (err instanceof ConnectServiceError) {
        return sendJson(res, err.statusCode, {
          error: err.code,
          message: err.message,
        });
      }
      if (logger && typeof logger.error === 'function') {
        logger.error('[spenteeMemora] Unexpected error', {
          action,
          code: err?.code || 'internal',
        });
      }
      return sendJson(res, 500, {
        error: 'internal_error',
        message: 'Memora service temporarily unavailable.',
      });
    }
  };
}

module.exports = {
  createMemoraHandler,
};
