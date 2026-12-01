'use strict';

const path = require('path');
const crypto = require('crypto');
const express = require('express');
const cors = require('cors');

// Explicitly load .env from the backend directory regardless of cwd
require('dotenv').config({ path: path.join(__dirname, '.env') });

const app = express();
const PORT = process.env.PORT || 3000;
const GEMINI_API_KEY = process.env.GEMINI_API_KEY || '';
const MODEL_NAME = process.env.GEMINI_MODEL || 'gemini-3.8-flash';
const FIREBASE_PROJECT_ID = process.env.FIREBASE_PROJECT_ID || 'spentee-41ec7';
const ALLOW_UNAUTHENTICATED_DEV =
  process.env.ALLOW_UNAUTHENTICATED_DEV === 'true' && process.env.NODE_ENV !== 'production';

const MAX_MESSAGE_LENGTH = 1500;
const MAX_HISTORY_TURNS = 8;
const MAX_TURN_LENGTH = 1500;
const RATE_LIMIT_WINDOW_MS = 60 * 1000;
const RATE_LIMIT_MAX_REQUESTS = 15;
const rateBuckets = new Map();

const FIREBASE_CERTS_URL =
  'https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com';
let cachedCerts = null;
let cachedCertsExpiry = 0;

const allowedOrigins = (process.env.ALLOWED_ORIGINS || '')
  .split(',')
  .map((s) => s.trim())
  .filter(Boolean);

app.disable('x-powered-by');
app.use((req, res, next) => {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Cache-Control', 'no-store');
  next();
});

app.use(
  cors({
    origin: (origin, callback) => {
      // Native mobile apps & curl do not send an Origin header
      if (!origin) return callback(null, true);
      if (allowedOrigins.includes(origin)) return callback(null, true);
      return callback(null, false);
    },
  })
);

app.use(express.json({ limit: '16kb' }));
app.use((err, req, res, next) => {
  if (err && err.type === 'entity.too.large') {
    return res.status(413).json({
      error: 'Payload Too Large',
      message: 'Request exceeds maximum allowed size of 16 KB.',
    });
  }
  if (err instanceof SyntaxError && err.status === 400 && 'body' in err) {
    return res.status(400).json({
      error: 'Bad Request',
      message: 'Malformed JSON body.',
    });
  }
  return next(err);
});

const isConfigured = Boolean(
  GEMINI_API_KEY &&
  GEMINI_API_KEY.trim().length > 10 &&
  !GEMINI_API_KEY.includes('your_') &&
  !GEMINI_API_KEY.includes('here')
);

function decodeBase64UrlJson(segment) {
  const normalized = segment.replace(/-/g, '+').replace(/_/g, '/');
  const padded = normalized + '='.repeat((4 - (normalized.length % 4)) % 4);
  return JSON.parse(Buffer.from(padded, 'base64').toString('utf8'));
}

async function fetchFirebasePublicCerts() {
  const now = Date.now();
  if (cachedCerts && now < cachedCertsExpiry) {
    return cachedCerts;
  }
  const resp = await fetch(FIREBASE_CERTS_URL);
  if (!resp.ok) {
    throw new Error('Failed to fetch Firebase signing certificates');
  }
  const cacheControl = resp.headers.get('cache-control') || '';
  const match = cacheControl.match(/max-age=(\d+)/);
  const maxAgeMs = match ? Number(match[1]) * 1000 : 3600 * 1000;
  cachedCerts = await resp.json();
  cachedCertsExpiry = now + maxAgeMs;
  return cachedCerts;
}

/**
 * Verifies a Firebase Auth RS256 ID Token without leaking credentials or trusting unsigned claims.
 */
async function verifyFirebaseIdToken(idToken) {
  const parts = idToken.split('.');
  if (parts.length !== 3) {
    throw new Error('Malformed token');
  }
  const header = decodeBase64UrlJson(parts[0]);
  const payload = decodeBase64UrlJson(parts[1]);

  if (header.alg !== 'RS256' || !header.kid) {
    throw new Error('Unsupported token signature algorithm');
  }

  const nowSec = Math.floor(Date.now() / 1000);
  if (
    payload.aud !== FIREBASE_PROJECT_ID ||
    payload.iss !== `https://securetoken.google.com/${FIREBASE_PROJECT_ID}` ||
    typeof payload.sub !== 'string' ||
    !payload.sub ||
    typeof payload.exp !== 'number' ||
    payload.exp <= nowSec ||
    typeof payload.iat !== 'number' ||
    payload.iat > nowSec + 300
  ) {
    throw new Error('Invalid token claims');
  }

  const certs = await fetchFirebasePublicCerts();
  const certPem = certs[header.kid];
  if (!certPem) {
    throw new Error('Signing certificate not found');
  }

  const signature = Buffer.from(
    parts[2].replace(/-/g, '+').replace(/_/g, '/'),
    'base64'
  );
  const verifier = crypto.createVerify('RSA-SHA256');
  verifier.update(`${parts[0]}.${parts[1]}`);
  verifier.end();
  if (!verifier.verify(certPem, signature)) {
    throw new Error('Invalid token signature');
  }

  return {
    uid: payload.user_id || payload.sub,
    emailVerified: Boolean(payload.email_verified),
  };
}

function checkRateLimit(uid) {
  const now = Date.now();
  const timestamps = (rateBuckets.get(uid) || []).filter(
    (t) => now - t < RATE_LIMIT_WINDOW_MS
  );
  if (timestamps.length >= RATE_LIMIT_MAX_REQUESTS) {
    rateBuckets.set(uid, timestamps);
    return {
      allowed: false,
      retryAfterSeconds: Math.max(
        1,
        Math.ceil((timestamps[0] + RATE_LIMIT_WINDOW_MS - now) / 1000)
      ),
    };
  }
  timestamps.push(now);
  rateBuckets.set(uid, timestamps);
  return { allowed: true, retryAfterSeconds: 0 };
}

// Health check endpoint (minimal status only, never exposes internal paths/keys)
app.get('/health', (req, res) => {
  res.json({
    status: 'ok',
    service: 'Spentee AI Secure Proxy',
    configured: isConfigured,
    model: MODEL_NAME,
    timestamp: new Date().toISOString(),
  });
});

// Chat endpoint protected by Firebase ID token authentication
app.post('/api/chat', async (req, res) => {
  try {
    const authHeader = req.headers.authorization || '';
    const bearerParts = authHeader.trim().split(/\s+/);
    const idToken =
      bearerParts.length === 2 && bearerParts[0].toLowerCase() === 'bearer'
        ? bearerParts[1].trim()
        : null;

    let verifiedUid;
    if (idToken && idToken.length > 20) {
      try {
        const decoded = await verifyFirebaseIdToken(idToken);
        verifiedUid = decoded.uid;
      } catch (_) {
        return res.status(401).json({
          error: 'Unauthorized',
          message: 'Session expired or invalid authentication token.',
        });
      }
    } else if (ALLOW_UNAUTHENTICATED_DEV) {
      verifiedUid = `dev_${req.ip || 'local'}`;
    } else {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Authentication required. Please sign in to use Spentee AI.',
      });
    }

    if (req.body && req.body.uid && req.body.uid !== verifiedUid) {
      return res.status(403).json({
        error: 'Forbidden',
        message: 'User identity mismatch.',
      });
    }

    const rateResult = checkRateLimit(verifiedUid);
    if (!rateResult.allowed) {
      res.setHeader('Retry-After', String(rateResult.retryAfterSeconds));
      return res.status(429).json({
        error: 'Rate Limit Exceeded',
        message: 'Too many AI requests. Please wait a moment before trying again.',
      });
    }

    const { message, summary, history } = req.body || {};
    if (!message || typeof message !== 'string' || !message.trim()) {
      return res.status(400).json({
        error: 'Bad Request',
        message: 'The "message" field is required and cannot be empty.',
      });
    }
    if (message.trim().length > MAX_MESSAGE_LENGTH) {
      return res.status(400).json({
        error: 'Bad Request',
        message: `Message exceeds the ${MAX_MESSAGE_LENGTH}-character limit.`,
      });
    }

    if (!isConfigured) {
      return res.status(503).json({
        error: 'Service Unavailable',
        message: 'Spentee AI service is currently unavailable.',
        setupRequired: true,
      });
    }

    const systemInstruction = `You are Spentee AI, a genuine, conversational, witty, and trustworthy AI assistant and personal finance companion.
Your core rules:
1. Direct and Relevant Answers: Always answer the user's specific question directly, accurately, and immediately.
2. Adhere to Constraints: If the user specifies a length or format constraint (e.g. "Explain in one sentence", "in 3 bullets", "short summary"), you MUST strictly comply with that exact constraint.
3. No Unsolicited Habit Lectures: When asked a conceptual, educational, or general question, explain the concept directly without unsolicited spending habit lectures.
4. Risk & Uncertainty: Clearly communicate uncertainty on investment topics and NEVER guarantee returns.
5. Context Sensitivity: Only reference personal financial figures if the user explicitly consented and asked about their own finances.
6. Empathy & Respect: Never mock, shame, or suggest reducing essential family support, parents' expenses, healthcare, rent, utilities, or debt repayments.`;

    const contents = [];
    if (Array.isArray(history) && history.length > 0) {
      const pastTurns = history.filter(
        (t) =>
          t &&
          t.text &&
          typeof t.text === 'string' &&
          t.text.trim().length > 0 &&
          t.text.trim().length <= MAX_TURN_LENGTH
      );

      const slice = pastTurns.slice(-MAX_HISTORY_TURNS);
      if (
        slice.length > 0 &&
        slice[slice.length - 1].role === 'user' &&
        slice[slice.length - 1].text.trim().toLowerCase() === message.trim().toLowerCase()
      ) {
        slice.pop();
      }

      let lastRole = null;
      for (const turn of slice) {
        const role = turn.role === 'user' ? 'user' : 'model';
        if (role !== lastRole) {
          contents.push({
            role: role,
            parts: [{ text: turn.text.trim() }],
          });
          lastRole = role;
        }
      }

      while (contents.length > 0 && contents[0].role !== 'user') {
        contents.shift();
      }
      while (contents.length > 0 && contents[contents.length - 1].role === 'user') {
        contents.pop();
      }
    }

    let userPrompt = message.trim();
    if (summary && summary.consent === true && summary.include_in_prompt === true) {
      const netSavings =
        summary.net_savings !== undefined ? `Net Savings: ₹${summary.net_savings}, ` : '';
      const savingsRate =
        summary.savings_rate_percent !== undefined
          ? `Savings Rate: ${summary.savings_rate_percent}%, `
          : '';
      const highestCat = summary.highest_category
        ? `Highest Spending Category: ${summary.highest_category}, `
        : '';
      userPrompt = `[User Financial Context: Month: ${summary.month || 'Current'}, Monthly Spend: ₹${summary.monthly_spend_total || '0'}, Monthly Income: ₹${summary.monthly_income_total || '0'}, ${netSavings}${savingsRate}${highestCat}Top Outflows: ${JSON.stringify(summary.top_expense_categories_share || {})}]\n\nUser Question: ${userPrompt}`;
    }

    contents.push({
      role: 'user',
      parts: [{ text: userPrompt }],
    });

    const candidateModels = [
      MODEL_NAME,
      'gemini-3.5-flash',
      'gemini-3.7-flash',
      'gemini-3.1-flash-lite',
    ].filter((v, i, a) => Boolean(v) && a.indexOf(v) === i);

    let succeededReply = null;
    let succeededModel = null;
    let lastErrorStatus = 500;

    for (const activeModel of candidateModels) {
      const endpointUrl = `https://generativelanguage.googleapis.com/v1beta/models/${activeModel}:generateContent`;
      const abortController = new AbortController();
      const timeoutHandle = setTimeout(() => abortController.abort(), 20000);

      try {
        const apiResponse = await fetch(endpointUrl, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': GEMINI_API_KEY,
          },
          body: JSON.stringify({
            systemInstruction: { parts: [{ text: systemInstruction }] },
            contents: contents,
            generationConfig: {
              temperature: 0.7,
              maxOutputTokens: 800,
              topP: 0.95,
            },
          }),
          signal: abortController.signal,
        });

        if (apiResponse.ok) {
          const data = await apiResponse.json();
          const candidate = data.candidates?.[0];
          succeededReply =
            candidate?.content?.parts?.[0]?.text ||
            'I processed your query, but could not produce a response at this time. Please try asking again.';
          succeededModel = activeModel;
          break;
        }

        lastErrorStatus = apiResponse.status;
        console.warn(`Upstream model ${activeModel} returned status ${apiResponse.status}`);

        if (apiResponse.status === 429) {
          return res.status(429).json({
            error: 'Rate Limit Exceeded',
            message: 'Spentee AI reached its upstream rate limit. Please retry in a moment.',
          });
        }
      } catch (callErr) {
        if (callErr.name === 'AbortError') {
          lastErrorStatus = 504;
          console.warn(`Upstream model ${activeModel} timed out after 20s`);
        } else {
          console.warn(`Upstream network error on ${activeModel}`);
        }
      } finally {
        clearTimeout(timeoutHandle);
      }
    }

    if (succeededReply != null) {
      return res.json({
        reply: succeededReply.trim(),
        model: succeededModel,
        status: 'ok',
      });
    }

    if (lastErrorStatus === 504) {
      return res.status(504).json({
        error: 'Gateway Timeout',
        message: 'The AI model took too long to respond. Please retry your question.',
      });
    }

    return res.status(502).json({
      error: 'AI Provider Error',
      message: 'Spentee AI could not complete your request right now. Please try again later.',
    });
  } catch (err) {
    console.error('Unhandled error in /api/chat');
    return res.status(500).json({
      error: 'Internal Server Error',
      message: 'Failed to process AI chat query. Please try again.',
    });
  }
});

if (require.main === module) {
  const server = app.listen(PORT, '0.0.0.0', () => {
    console.log(`Spentee AI Secure Proxy running on port ${PORT}`);
    console.log(`API Key Status: ${isConfigured ? 'Configured' : 'Missing'}`);
    console.log(`Configured Model: ${MODEL_NAME}`);
  });

  process.on('SIGINT', () => {
    server.close(() => process.exit(0));
  });
  process.on('SIGTERM', () => {
    server.close(() => process.exit(0));
  });
}

module.exports = { app, verifyFirebaseIdToken };
