'use strict';

const service = require('./ios_demand_service');
const { SlidingWindowRateLimiter } = require('./rate_limiter');

const ALLOWED_ORIGINS = new Set([
  'https://spentee.com',
  'https://www.spentee.com',
]);

function isAllowedOrigin(origin) {
  if (!origin || typeof origin !== 'string') return false;
  const trimmed = origin.trim();
  if (ALLOWED_ORIGINS.has(trimmed)) return true;
  if (/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/i.test(trimmed)) {
    return true;
  }
  return false;
}

function setCorsHeaders(req, res) {
  const origin = req.headers?.origin;
  if (typeof res.set === 'function') {
    if (origin && isAllowedOrigin(origin)) {
      res.set('Access-Control-Allow-Origin', origin);
      res.set('Vary', 'Origin');
    } else if (!origin) {
      res.set('Access-Control-Allow-Origin', 'https://spentee.com');
    }
    res.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    res.set(
      'Access-Control-Allow-Headers',
      'Content-Type, X-Firebase-AppCheck'
    );
    res.set('Access-Control-Max-Age', '3600');
  }
}

function sendJson(res, statusCode, payload) {
  res.status(statusCode);
  if (typeof res.set === 'function') {
    res.set('Content-Type', 'application/json');
    res.set('Cache-Control', 'no-store');
  }
  res.json(payload);
}

function extractClientIp(req) {
  const forwarded = req.headers?.['x-forwarded-for'];
  if (typeof forwarded === 'string' && forwarded.trim()) {
    return forwarded.split(',')[0].trim();
  }
  return String(req.ip || req.socket?.remoteAddress || 'unknown');
}

function extractAppCheckToken(req) {
  const header =
    req.headers?.['x-firebase-appcheck'] ||
    req.headers?.['X-Firebase-AppCheck'] ||
    '';
  return typeof header === 'string' ? header.trim() : '';
}

/**
 * Creates the HTTP request handler for the public iOS demand counter.
 *
 * Security controls:
 * - No user accounts, emails, or financial records accessed.
 * - Server-side Firestore transaction enforces 1 unique vote per persistent visitorId.
 * - Sliding-window IP-hashed rate limiting prevents automated vote floods.
 * - Optional/enforced Firebase App Check verification protects against non-app abuse.
 */
function createIosDemandHandler({
  getDb,
  verifyAppCheckToken = null,
  enforceAppCheck = () =>
    String(process.env.ENFORCE_APP_CHECK || '').trim().toLowerCase() === 'true',
  enforceOriginCheck = () =>
    String(process.env.ENFORCE_ORIGIN_CHECK || 'true').trim().toLowerCase() !==
    'false',
  nowProvider = () => Date.now(),
  getLimiter = new SlidingWindowRateLimiter({
    windowMs: 60 * 1000,
    maxRequests: 60,
  }),
  postMinuteLimiter = new SlidingWindowRateLimiter({
    windowMs: 60 * 1000,
    maxRequests: 5,
  }),
  postHourLimiter = new SlidingWindowRateLimiter({
    windowMs: 60 * 60 * 1000,
    maxRequests: 20,
  }),
  logger = console,
}) {
  return async (req, res) => {
    setCorsHeaders(req, res);

    if (req.method === 'OPTIONS') {
      res.status(204);
      if (typeof res.send === 'function') {
        return res.send('');
      }
      return res.json({});
    }

    if (req.method !== 'GET' && req.method !== 'POST') {
      return sendJson(res, 405, {
        error: 'method_not_allowed',
        message: 'Only GET and POST requests are supported.',
      });
    }

    const nowMs = nowProvider();
    const ipHash = service.hashValue(extractClientIp(req));
    const db = getDb();

    if (req.method === 'GET') {
      const rate = getLimiter.checkAndConsume(ipHash, nowMs);
      if (!rate.allowed) {
        if (typeof res.set === 'function') {
          res.set('Retry-After', String(rate.retryAfterSeconds));
        }
        return sendJson(res, 429, {
          error: 'rate_limited',
          message: 'Too many requests. Please wait a moment and try again.',
        });
      }

      const visitorId =
        typeof req.query?.visitorId === 'string' ? req.query.visitorId : '';
      try {
        const state = await service.getDemandState({ db, visitorId });
        return sendJson(res, 200, state);
      } catch (err) {
        logger.error('[spenteeIosDemand] Failed to read count:', err);
        return sendJson(res, 500, {
          error: 'read_failed',
          message: 'Unable to load iOS demand count right now.',
        });
      }
    }

    // POST: Record a unique iOS demand vote
    const origin = req.headers?.origin;
    if (enforceOriginCheck() && origin && !isAllowedOrigin(origin)) {
      return sendJson(res, 403, {
        error: 'forbidden_origin',
        message: 'Origin not permitted.',
      });
    }

    // Rate limit per hashed IP (minute + hourly window)
    const minRate = postMinuteLimiter.checkAndConsume(ipHash, nowMs);
    const hourRate = postHourLimiter.checkAndConsume(ipHash, nowMs);
    if (!minRate.allowed || !hourRate.allowed) {
      const retryAfter = Math.max(
        minRate.retryAfterSeconds || 0,
        hourRate.retryAfterSeconds || 0
      );
      if (typeof res.set === 'function') {
        res.set('Retry-After', String(Math.max(1, retryAfter)));
      }
      return sendJson(res, 429, {
        error: 'rate_limited',
        message: 'Too many vote attempts. Please try again later.',
      });
    }

    // Verify Firebase App Check token if provided or strictly enforced
    const appCheckToken = extractAppCheckToken(req);
    const mustEnforceAppCheck = enforceAppCheck();
    if (mustEnforceAppCheck && !appCheckToken) {
      return sendJson(res, 401, {
        error: 'missing_app_check',
        message: 'App verification required.',
      });
    }
    if (appCheckToken && typeof verifyAppCheckToken === 'function') {
      try {
        await verifyAppCheckToken(appCheckToken);
      } catch (_) {
        return sendJson(res, 401, {
          error: 'invalid_app_check',
          message: 'Invalid app verification token.',
        });
      }
    }

    const body = req.body && typeof req.body === 'object' ? req.body : {};
    const visitorId = body.visitorId;

    if (!service.isValidVisitorId(visitorId)) {
      return sendJson(res, 400, {
        error: 'invalid_visitor_id',
        message: 'Valid anonymous visitor identifier is required.',
      });
    }

    try {
      const result = await service.recordDemandVote({
        db,
        visitorId,
        nowMs,
      });
      return sendJson(res, 200, result);
    } catch (err) {
      const status = err.statusCode || 500;
      logger.error('[spenteeIosDemand] Failed to record vote:', err);
      return sendJson(res, status, {
        error: err.code || 'vote_failed',
        message:
          status === 400
            ? err.message
            : 'Unable to record your vote right now. Please try again.',
      });
    }
  };
}

module.exports = {
  createIosDemandHandler,
  isAllowedOrigin,
};
