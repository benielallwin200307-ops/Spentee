'use strict';

const { SlidingWindowRateLimiter, extractBearerToken } = require('./proxy_core');
const {
  buildVerificationEmail,
  buildPasswordResetEmail,
} = require('./email_templates');

const MAX_AUTH_EMAIL_BODY_BYTES = 8 * 1024;
const EMAIL_REGEX = /^[\w.-]+@[\w.-]+\.\w{2,}$/;

const defaultVerificationLimiter = new SlidingWindowRateLimiter({
  windowMs: 5 * 60 * 1000,
  maxRequests: 3,
});

const defaultVerificationDailyLimiter = new SlidingWindowRateLimiter({
  windowMs: 24 * 60 * 60 * 1000,
  maxRequests: 10,
});

const defaultResetLimiter = new SlidingWindowRateLimiter({
  windowMs: 10 * 60 * 1000,
  maxRequests: 3,
});

function isConfiguredEmailApiKey(key) {
  if (!key || typeof key !== 'string') return false;
  const trimmed = key.trim();
  return (
    trimmed.length > 10 &&
    !trimmed.includes('your_') &&
    !trimmed.includes('YOUR_') &&
    !trimmed.includes('placeholder')
  );
}

async function sendViaResend({ apiKey, to, emailContent, fetchImpl = fetch }) {
  const resp = await fetchImpl('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${apiKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      from: emailContent.from,
      reply_to: emailContent.replyTo,
      to: [to],
      subject: emailContent.subject,
      html: emailContent.html,
      text: emailContent.text,
    }),
  });
  if (!resp.ok) {
    throw new Error(`Email provider rejected request (${resp.status}).`);
  }
}

function sanitizeErrorMessage(err) {
  const raw = String(err?.message || 'Unknown error');
  return raw
    .replace(/https?:\/\/\S+/gi, '[redacted-url]')
    .replace(/Bearer\s+\S+/gi, 'Bearer [redacted]');
}

function createAuthEmailHandler({
  verifyIdToken,
  generateVerificationLink,
  generateResetLink,
  getApiKey,
  getSenderConfig,
  fetchImpl = fetch,
  sendEmailImpl,
  verificationLimiter = defaultVerificationLimiter,
  verificationDailyLimiter = defaultVerificationDailyLimiter,
  resetLimiter = defaultResetLimiter,
  logger = console,
}) {
  return async (req, res) => {
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Cache-Control', 'no-store');

    if (req.method !== 'POST') {
      return res.status(405).json({ error: 'Method Not Allowed' });
    }

    const rawLength = Number(req.headers?.['content-length'] || 0);
    if (
      (Number.isFinite(rawLength) && rawLength > MAX_AUTH_EMAIL_BODY_BYTES) ||
      (req.rawBody && req.rawBody.length > MAX_AUTH_EMAIL_BODY_BYTES)
    ) {
      return res.status(413).json({
        error: 'Payload Too Large',
        message: 'Request exceeds maximum allowed size.',
      });
    }

    const body = req.body;
    if (!body || typeof body !== 'object' || Array.isArray(body)) {
      return res.status(400).json({ error: 'Bad Request', message: 'Invalid JSON object.' });
    }

    const type = String(body.type || '').trim();
    if (type !== 'verification' && type !== 'password_reset') {
      return res.status(400).json({
        error: 'Bad Request',
        message: 'Email type must be verification or password_reset.',
      });
    }

    const apiKey = typeof getApiKey === 'function' ? getApiKey() : '';
    if (!isConfiguredEmailApiKey(apiKey) && typeof sendEmailImpl !== 'function') {
      return res.status(501).json({
        error: 'custom_email_not_configured',
        message: 'Custom SMTP/email provider key is not configured yet.',
      });
    }

    try {
      const dispatchEmail = async (to, emailContent) => {
        if (typeof sendEmailImpl === 'function') {
          await sendEmailImpl({ to, ...emailContent });
        } else {
          await sendViaResend({ apiKey, to, emailContent, fetchImpl });
        }
      };

      if (type === 'verification') {
        const token = extractBearerToken(req.headers?.authorization);
        if (!token) {
          return res.status(401).json({
            error: 'Unauthorized',
            message: 'Sign in required before requesting a verification email.',
          });
        }

        let decoded;
        try {
          decoded = await verifyIdToken(token);
        } catch (_) {
          return res.status(401).json({
            error: 'Unauthorized',
            message: 'Authentication token is invalid or expired.',
          });
        }

        if (!decoded?.uid || !decoded?.email) {
          return res.status(400).json({
            error: 'Bad Request',
            message: 'Authenticated account has no email address.',
          });
        }

        if (decoded.email_verified === true) {
          return res.status(200).json({
            sent: false,
            alreadyVerified: true,
            message: 'Email is already verified.',
          });
        }

        const shortRate = verificationLimiter.checkAndConsume(decoded.uid);
        if (!shortRate.allowed) {
          return res.status(429).json({
            error: 'Too Many Requests',
            message: `Please wait ${shortRate.retryAfterSeconds}s before requesting another verification email.`,
          });
        }

        const dailyRate = verificationDailyLimiter.checkAndConsume(decoded.uid);
        if (!dailyRate.allowed) {
          return res.status(429).json({
            error: 'Daily Limit Reached',
            message: 'Daily verification email limit reached. Please try again tomorrow.',
          });
        }

        const actionUrl = await generateVerificationLink(decoded.email);
        const senderConfig = typeof getSenderConfig === 'function' ? getSenderConfig() : undefined;
        const emailContent = buildVerificationEmail({
          displayName: body.displayName || decoded.name || '',
          actionUrl,
          senderConfig,
        });
        await dispatchEmail(decoded.email, emailContent);
        return res.status(200).json({ sent: true });
      }

      // password_reset flow: never leak whether an account exists
      const email = String(body.email || '').trim().toLowerCase();
      if (!EMAIL_REGEX.test(email) || email.length > 254) {
        return res.status(400).json({
          error: 'Bad Request',
          message: 'Please provide a valid email address.',
        });
      }

      const clientIp =
        String(req.headers?.['x-forwarded-for'] || req.ip || 'unknown')
          .split(',')[0]
          .trim() || 'unknown';
      const rateCheck = resetLimiter.checkAndConsume(`${clientIp}:${email}`);
      if (!rateCheck.allowed) {
        return res.status(429).json({
          error: 'Too Many Requests',
          message: `Please wait ${rateCheck.retryAfterSeconds}s before requesting another reset email.`,
        });
      }

      try {
        const actionUrl = await generateResetLink(email);
        const senderConfig = typeof getSenderConfig === 'function' ? getSenderConfig() : undefined;
        const emailContent = buildPasswordResetEmail({
          displayName: body.displayName || '',
          actionUrl,
          senderConfig,
        });
        await dispatchEmail(email, emailContent);
      } catch (linkErr) {
        const code = linkErr?.code || '';
        if (code !== 'auth/user-not-found') {
          throw linkErr;
        }
      }

      return res.status(200).json({
        sent: true,
        message: 'If an email/password account matches, a reset email has been sent.',
      });
    } catch (err) {
      if (logger && typeof logger.error === 'function') {
        logger.error('spenteeAuthEmail failed', {
          code: typeof err?.code === 'string' ? err.code : 'email_dispatch_error',
          message: sanitizeErrorMessage(err),
        });
      }
      return res.status(500).json({
        error: 'Email Dispatch Failed',
        message: 'Unable to send authentication email right now.',
      });
    }
  };
}

module.exports = {
  createAuthEmailHandler,
  isConfiguredEmailApiKey,
  MAX_AUTH_EMAIL_BODY_BYTES,
};
