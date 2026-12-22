'use strict';

/**
 * In-memory sliding window rate limiter keyed by hashed IP or caller key.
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

module.exports = {
  SlidingWindowRateLimiter,
};
