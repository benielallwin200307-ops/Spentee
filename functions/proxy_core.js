'use strict';

const MAX_BODY_BYTES = 16 * 1024; // 16 KB
const MAX_MESSAGE_LENGTH = 1500;
const MAX_HISTORY_TURNS = 8;
const MAX_TURN_LENGTH = 1500;
const RATE_LIMIT_WINDOW_MS = 60 * 1000;
const RATE_LIMIT_MAX_REQUESTS = 15;
const DAILY_QUOTA_WINDOW_MS = 24 * 60 * 60 * 1000;
const DAILY_QUOTA_MAX_REQUESTS = 150;

/**
 * In-memory sliding window rate limiter keyed by authenticated UID.
 */
class SlidingWindowRateLimiter {
  constructor({ windowMs, maxRequests }) {
    this.windowMs = windowMs;
    this.maxRequests = maxRequests;
    this.buckets = new Map();
  }

  checkAndConsume(key, now = Date.now()) {
    const timestamps = this.buckets.get(key) || [];
    const recent = timestamps.filter((t) => now - t < this.windowMs);
    if (recent.length >= this.maxRequests) {
      this.buckets.set(key, recent);
      const oldest = recent[0];
      const retryAfterSeconds = Math.max(
        1,
        Math.ceil((oldest + this.windowMs - now) / 1000)
      );
      return { allowed: false, remaining: 0, retryAfterSeconds };
    }
    recent.push(now);
    this.buckets.set(key, recent);
    if (this.buckets.size > 5000) {
      const oldestKey = this.buckets.keys().next().value;
      this.buckets.delete(oldestKey);
    }
    return {
      allowed: true,
      remaining: Math.max(0, this.maxRequests - recent.length),
      retryAfterSeconds: 0,
    };
  }
}

const defaultMinuteLimiter = new SlidingWindowRateLimiter({
  windowMs: RATE_LIMIT_WINDOW_MS,
  maxRequests: RATE_LIMIT_MAX_REQUESTS,
});

const defaultDailyLimiter = new SlidingWindowRateLimiter({
  windowMs: DAILY_QUOTA_WINDOW_MS,
  maxRequests: DAILY_QUOTA_MAX_REQUESTS,
});

function extractBearerToken(authHeader) {
  if (!authHeader || typeof authHeader !== 'string') return null;
  const parts = authHeader.trim().split(/\s+/);
  if (parts.length !== 2 || parts[0].toLowerCase() !== 'bearer') return null;
  const token = parts[1].trim();
  return token.length > 20 ? token : null;
}

function validateChatPayload(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    return { valid: false, error: 'Request payload must be a JSON object.' };
  }

  const { message, summary, history } = body;

  if (typeof message !== 'string' || !message.trim()) {
    return { valid: false, error: 'The "message" field is required and cannot be empty.' };
  }
  const trimmedMessage = message.trim();
  if (trimmedMessage.length > MAX_MESSAGE_LENGTH) {
    return {
      valid: false,
      error: `Message exceeds the ${MAX_MESSAGE_LENGTH}-character limit.`,
    };
  }

  let validatedHistory = [];
  if (history !== undefined) {
    if (!Array.isArray(history)) {
      return { valid: false, error: 'The "history" field must be an array.' };
    }
    if (history.length > 20) {
      return { valid: false, error: 'Too many conversation turns provided.' };
    }
    validatedHistory = history
      .filter((t) => t && typeof t === 'object' && typeof t.text === 'string')
      .map((t) => ({
        role: t.role === 'user' ? 'user' : 'model',
        text: t.text.trim(),
      }))
      .filter((t) => t.text.length > 0 && t.text.length <= MAX_TURN_LENGTH)
      .slice(-MAX_HISTORY_TURNS);
  }

  let sanitizedSummary = null;
  if (summary !== undefined && summary !== null) {
    if (typeof summary !== 'object' || Array.isArray(summary)) {
      return { valid: false, error: 'Invalid summary payload.' };
    }
    if (summary.consent === true && summary.include_in_prompt === true) {
      sanitizedSummary = {
        consent: true,
        include_in_prompt: true,
        month: typeof summary.month === 'string' ? summary.month.slice(0, 32) : 'Current',
        monthly_spend_total: Number.isFinite(Number(summary.monthly_spend_total))
          ? Number(summary.monthly_spend_total)
          : 0,
        monthly_income_total: Number.isFinite(Number(summary.monthly_income_total))
          ? Number(summary.monthly_income_total)
          : 0,
        net_savings: Number.isFinite(Number(summary.net_savings))
          ? Number(summary.net_savings)
          : undefined,
        savings_rate_percent: Number.isFinite(Number(summary.savings_rate_percent))
          ? Number(summary.savings_rate_percent)
          : undefined,
        highest_category:
          typeof summary.highest_category === 'string'
            ? summary.highest_category.slice(0, 50)
            : '',
        top_expense_categories_share:
          summary.top_expense_categories_share &&
          typeof summary.top_expense_categories_share === 'object' &&
          !Array.isArray(summary.top_expense_categories_share)
            ? summary.top_expense_categories_share
            : {},
      };
    }
  }

  return {
    valid: true,
    message: trimmedMessage,
    history: validatedHistory,
    summary: sanitizedSummary,
  };
}

function buildGeminiRequest({ message, summary, history }) {
  const systemInstruction = `You are Spentee AI, a genuine, conversational, witty, and trustworthy AI assistant and personal finance companion.
Your core rules:
1. Direct and Relevant Answers: Always answer the user's specific question directly, accurately, and immediately.
2. Adhere to Constraints: If the user specifies a length or format constraint, comply strictly with it.
3. No Unsolicited Habit Lectures: Answer educational/conceptual finance questions directly without unsolicited spending lectures.
4. Risk & Uncertainty: Never guarantee investment returns or future savings outcomes. State clearly that outputs are general educational information, not certified financial advice.
5. Context Sensitivity: Only reference personal financial totals when the user explicitly consented and asked about their own spending, budgets, or savings.
6. Empathy & Respect: Never mock, shame, or advise cutting essential family support, parents' expenses, healthcare, rent, essential utilities, or debt/EMI obligations.`;

  const contents = [];
  if (Array.isArray(history) && history.length > 0) {
    const slice = [...history];
    if (
      slice.length > 0 &&
      slice[slice.length - 1].role === 'user' &&
      slice[slice.length - 1].text.toLowerCase() === message.toLowerCase()
    ) {
      slice.pop();
    }

    let lastRole = null;
    for (const turn of slice) {
      if (turn.role !== lastRole) {
        contents.push({
          role: turn.role,
          parts: [{ text: turn.text }],
        });
        lastRole = turn.role;
      }
    }
    while (contents.length > 0 && contents[0].role !== 'user') {
      contents.shift();
    }
    while (contents.length > 0 && contents[contents.length - 1].role === 'user') {
      contents.pop();
    }
  }

  let userPrompt = message;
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
    userPrompt = `[User Financial Context: Month: ${summary.month}, Monthly Spend: ₹${summary.monthly_spend_total}, Monthly Income: ₹${summary.monthly_income_total}, ${netSavings}${savingsRate}${highestCat}Top Outflows: ${JSON.stringify(summary.top_expense_categories_share)}]\n\nUser Question: ${userPrompt}`;
  }

  contents.push({
    role: 'user',
    parts: [{ text: userPrompt }],
  });

  return {
    systemInstruction: { parts: [{ text: systemInstruction }] },
    contents,
    generationConfig: {
      temperature: 0.7,
      maxOutputTokens: 800,
      topP: 0.95,
    },
  };
}

function setSecurityHeaders(res) {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Cache-Control', 'no-store');
}

function isApiConfigured(apiKey) {
  return Boolean(
    apiKey &&
      typeof apiKey === 'string' &&
      apiKey.trim().length > 10 &&
      !apiKey.includes('your_') &&
      !apiKey.includes('here')
  );
}

function createChatHandler({
  verifyIdToken,
  getApiKey,
  getModelName = () => 'gemini-3.8-flash',
  fetchImpl = fetch,
  logger = console,
  perMinuteLimiter = defaultMinuteLimiter,
  perDayLimiter = defaultDailyLimiter,
}) {
  return async (req, res) => {
    setSecurityHeaders(res);

    if (req.method === 'GET' && (req.path === '/health' || req.path === '/')) {
      return res.status(200).json({
        status: 'ok',
        service: 'Spentee AI Cloud Function Proxy',
        model: getModelName() || 'gemini-3.8-flash',
        timestamp: new Date().toISOString(),
      });
    }

    if (req.method !== 'POST') {
      return res.status(405).json({
        error: 'Method Not Allowed',
        message: 'Only POST requests are permitted.',
      });
    }

    const contentLength = Number(req.headers['content-length'] || 0);
    if (contentLength > MAX_BODY_BYTES) {
      return res.status(413).json({
        error: 'Payload Too Large',
        message: 'Request exceeds maximum allowed size of 16 KB.',
      });
    }

    if (req.rawBody && Buffer.byteLength(req.rawBody) > MAX_BODY_BYTES) {
      return res.status(413).json({
        error: 'Payload Too Large',
        message: 'Request exceeds maximum allowed size of 16 KB.',
      });
    }

    const token = extractBearerToken(req.headers.authorization);
    if (!token) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Authentication required. Sign in to use Spentee AI.',
      });
    }

    let decodedToken;
    try {
      decodedToken = await verifyIdToken(token);
      if (!decodedToken || !decodedToken.uid) {
        return res.status(401).json({
          error: 'Unauthorized',
          message: 'Invalid authentication credentials.',
        });
      }
    } catch (_) {
      return res.status(401).json({
        error: 'Unauthorized',
        message: 'Session expired or invalid authentication token.',
      });
    }

    const uid = decodedToken.uid;
    if (req.body && typeof req.body === 'object' && req.body.uid && req.body.uid !== uid) {
      return res.status(403).json({
        error: 'Forbidden',
        message: 'User identity mismatch.',
      });
    }

    const minLimit = perMinuteLimiter.checkAndConsume(uid);
    if (!minLimit.allowed) {
      res.setHeader('Retry-After', String(minLimit.retryAfterSeconds));
      return res.status(429).json({
        error: 'Rate Limit Exceeded',
        message: 'Too many AI requests. Please wait a moment before trying again.',
      });
    }

    const dayLimit = perDayLimiter.checkAndConsume(uid);
    if (!dayLimit.allowed) {
      res.setHeader('Retry-After', String(dayLimit.retryAfterSeconds));
      return res.status(429).json({
        error: 'Rate Limit Exceeded',
        message: 'Daily AI request quota reached. Please try again tomorrow.',
      });
    }

    const validation = validateChatPayload(req.body);
    if (!validation.valid) {
      return res.status(400).json({
        error: 'Bad Request',
        message: validation.error,
      });
    }

    const apiKey = getApiKey();
    if (!isApiConfigured(apiKey)) {
      logger.error('Spentee AI proxy missing valid GEMINI_API_KEY secret.');
      return res.status(503).json({
        error: 'Service Unavailable',
        message: 'Spentee AI cloud service is temporarily unavailable.',
      });
    }

    const modelName = getModelName() || 'gemini-3.8-flash';
    const candidateModels = [
      modelName,
      'gemini-3.5-flash',
      'gemini-3.7-flash',
      'gemini-3.1-flash-lite',
    ].filter((v, i, a) => Boolean(v) && a.indexOf(v) === i);

    const requestBody = buildGeminiRequest(validation);

    for (const activeModel of candidateModels) {
      const endpointUrl = `https://generativelanguage.googleapis.com/v1beta/models/${activeModel}:generateContent`;
      const abortController = new AbortController();
      const timeoutHandle = setTimeout(() => abortController.abort(), 20000);

      try {
        const apiResponse = await fetchImpl(endpointUrl, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': apiKey,
          },
          body: JSON.stringify(requestBody),
          signal: abortController.signal,
        });

        if (apiResponse.ok) {
          const data = await apiResponse.json();
          const parts = data?.candidates?.[0]?.content?.parts;
          const extracted = Array.isArray(parts)
            ? parts
                .filter((p) => p && typeof p.text === 'string')
                .map((p) => p.text)
                .join('')
                .trim()
            : '';
          const reply =
            extracted ||
            'I processed your query, but could not produce a response at this time.';
          return res.status(200).json({
            reply,
            model: activeModel,
            status: 'ok',
          });
        }

        if (apiResponse.status === 429) {
          return res.status(429).json({
            error: 'Rate Limit Exceeded',
            message: 'AI provider rate limit reached. Please retry shortly.',
          });
        }

        logger.warn(`Upstream model ${activeModel} returned status ${apiResponse.status}`);
      } catch (err) {
        if (err && err.name === 'AbortError') {
          logger.warn(`Upstream model ${activeModel} timed out.`);
          return res.status(504).json({
            error: 'Gateway Timeout',
            message: 'The AI service took too long to respond. Please retry.',
          });
        }
        logger.warn(`Upstream request failed for model ${activeModel}.`);
      } finally {
        clearTimeout(timeoutHandle);
      }
    }

    return res.status(502).json({
      error: 'AI Provider Error',
      message: 'Spentee AI could not complete your request right now. Please try again later.',
    });
  };
}

module.exports = {
  MAX_BODY_BYTES,
  MAX_MESSAGE_LENGTH,
  MAX_HISTORY_TURNS,
  MAX_TURN_LENGTH,
  SlidingWindowRateLimiter,
  extractBearerToken,
  validateChatPayload,
  buildGeminiRequest,
  isApiConfigured,
  createChatHandler,
};
