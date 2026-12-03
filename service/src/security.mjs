import crypto from 'node:crypto';

export const USERNAME_REGEX = /^[a-z0-9_]{3,24}$/;
export const YOUTUBE_CHANNEL_ID_REGEX = /^UC[A-Za-z0-9_-]{10,32}$/;

const RESERVED_USERNAMES = new Set([
  'admin',
  'administrator',
  'komico',
  'moderator',
  'official',
  'root',
  'security',
  'staff',
  'support',
  'system',
]);

export function validateUsername(raw) {
  if (typeof raw !== 'string') {
    return { valid: false, normalized: '', reason: 'Username must be a string.' };
  }
  const normalized = raw.trim().toLowerCase();
  if (!USERNAME_REGEX.test(normalized)) {
    return {
      valid: false,
      normalized,
      reason: 'Use 3–24 lowercase letters, numbers, or underscores.',
    };
  }
  if (RESERVED_USERNAMES.has(normalized)) {
    return {
      valid: false,
      normalized,
      reason: 'This handle is reserved.',
    };
  }
  return { valid: true, normalized, reason: null };
}

/**
 * Signs a short-lived HMAC-SHA256 Bearer session token bound to username + credentialId.
 */
export function signSessionToken({ username, credentialId }, secret, ttlSec = 86400) {
  const payload = Buffer.from(
    JSON.stringify({
      sub: username,
      cid: credentialId,
      exp: Math.floor(Date.now() / 1000) + ttlSec,
    }),
  ).toString('base64url');
  const sig = crypto.createHmac('sha256', secret).update(payload).digest('base64url');
  return `${payload}.${sig}`;
}

export function verifySessionToken(authHeader, secret) {
  if (typeof authHeader !== 'string' || !authHeader.startsWith('Bearer ')) {
    return null;
  }
  const token = authHeader.slice(7).trim();
  const parts = token.split('.');
  if (parts.length !== 2) return null;

  const [payloadB64, providedSig] = parts;
  const expectedSig = crypto.createHmac('sha256', secret).update(payloadB64).digest('base64url');

  const a = Buffer.from(providedSig);
  const b = Buffer.from(expectedSig);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
    return null;
  }

  try {
    const parsed = JSON.parse(Buffer.from(payloadB64, 'base64url').toString('utf8'));
    if (!parsed || typeof parsed.sub !== 'string' || typeof parsed.cid !== 'string') {
      return null;
    }
    if (typeof parsed.exp !== 'number' || parsed.exp < Math.floor(Date.now() / 1000)) {
      return null;
    }
    return { username: parsed.sub, credentialId: parsed.cid };
  } catch {
    return null;
  }
}

/**
 * Sliding-window in-memory rate limiter per client IP.
 */
export class RateLimiter {
  constructor({ maxRequests = 120, windowMs = 60_000, maxBuckets = 2000 } = {}) {
    this.maxRequests = maxRequests;
    this.windowMs = windowMs;
    this.maxBuckets = maxBuckets;
    this.buckets = new Map();
  }

  prune(now = Date.now()) {
    for (const [key, entry] of this.buckets) {
      if (now - entry.windowStart >= this.windowMs) {
        this.buckets.delete(key);
      }
    }
    while (this.buckets.size >= this.maxBuckets) {
      const oldestKey = this.buckets.keys().next().value;
      if (oldestKey === undefined) break;
      this.buckets.delete(oldestKey);
    }
  }

  allow(ip, now = Date.now()) {
    const key = ip || 'unknown';
    let entry = this.buckets.get(key);
    if (!entry || now - entry.windowStart >= this.windowMs) {
      if (!entry && this.buckets.size >= this.maxBuckets) {
        this.prune(now);
      }
      entry = { windowStart: now, count: 0 };
      this.buckets.set(key, entry);
    }
    entry.count += 1;
    return entry.count <= this.maxRequests;
  }
}

export function applySecurityHeaders(
  req,
  res,
  config,
  { isSensitive = false, allowFrame = false } = {},
) {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  if (!allowFrame) {
    res.setHeader('X-Frame-Options', 'DENY');
  }
  res.setHeader('Referrer-Policy', 'no-referrer');
  if (isSensitive) {
    res.setHeader('Cache-Control', 'no-store');
  }

  const origin = req.headers.origin;
  if (origin && config.allowedOrigins.has(origin)) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, DELETE, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
  }
}

export async function readJsonBody(req, maxBytes = 64 * 1024) {
  const chunks = [];
  let total = 0;
  for await (const chunk of req) {
    total += chunk.length;
    if (total > maxBytes) {
      const err = new Error('Request payload exceeds maximum allowed size.');
      err.statusCode = 413;
      throw err;
    }
    chunks.push(chunk);
  }
  if (chunks.length === 0) return {};
  try {
    const parsed = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
      const err = new Error('JSON body must be an object.');
      err.statusCode = 400;
      throw err;
    }
    return parsed;
  } catch (err) {
    if (err.statusCode) throw err;
    const parseErr = new Error('Invalid JSON request body.');
    parseErr.statusCode = 400;
    throw parseErr;
  }
}

export function sendJson(res, statusCode, payload) {
  const body = JSON.stringify(payload);
  res.statusCode = statusCode;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Content-Length', Buffer.byteLength(body));
  res.end(body);
}
