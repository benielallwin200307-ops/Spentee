'use strict';

const service = require('./connect_service');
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

/**
 * Creates the HTTP request handler for Spentee Connect game actions.
 */
function createConnectHandler({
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
    const preferredDisplayName =
      body.displayName || decoded.name || 'Player';
    const nowMs = nowProvider();
    const db = getDb();

    try {
      let data;
      switch (action) {
        case 'getDailyState':
          data = await service.getDailyState({
            db,
            uid,
            displayName: preferredDisplayName,
            nowMs,
          });
          break;

        case 'setTutorialCompleted':
          data = await service.setTutorialCompleted({
            db,
            uid,
            nowMs,
          });
          break;

        case 'startAttempt':
          data = await service.startAttempt({
            db,
            uid,
            displayName: preferredDisplayName,
            nowMs,
          });
          break;

        case 'saveDraft':
          data = await service.saveDraft({
            db,
            uid,
            paths: body.paths,
            dateKey: body.dateKey,
            nowMs,
          });
          break;

        case 'submitAttempt':
          data = await service.submitAttempt({
            db,
            uid,
            displayName: preferredDisplayName,
            paths: body.paths,
            dateKey: body.dateKey,
            nowMs,
          });
          break;

        case 'getLeaderboards':
          data = await service.getLeaderboards({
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
            game: 'connect',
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

        case 'lookupSpenteeId':
          data = await service.lookupBySpenteeId({
            db,
            uid,
            spenteeId: body.spenteeId,
          });
          break;

        case 'sendFriendRequest':
          data = await service.sendFriendRequest({
            db,
            uid,
            displayName: preferredDisplayName,
            targetSpenteeId: body.spenteeId,
            nowMs,
          });
          break;

        case 'respondFriendRequest':
          data = await service.respondFriendRequest({
            db,
            uid,
            requestId: body.requestId,
            accept: Boolean(body.accept),
            nowMs,
          });
          break;

        case 'listFriends':
          data = await service.listFriendsAndRequests({
            db,
            uid,
          });
          break;

        default:
          return sendJson(res, 400, {
            error: 'unknown_action',
            message: 'Unsupported Connect action.',
          });
      }

      return sendJson(res, 200, { ok: true, data });
    } catch (err) {
      if (err instanceof service.ConnectServiceError) {
        return sendJson(res, err.statusCode, {
          error: err.code,
          message: err.message,
        });
      }
      if (logger && typeof logger.error === 'function') {
        logger.error('[spenteeConnect] Unexpected error', {
          action,
          code: err?.code || 'internal',
        });
      }
      return sendJson(res, 500, {
        error: 'internal_error',
        message: 'Connect service temporarily unavailable.',
      });
    }
  };
}

module.exports = {
  createConnectHandler,
};
