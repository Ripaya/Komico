import http from 'node:http';

import { createClipsRoutes } from './routes/clips.mjs';
import { createMetadataRoutes } from './routes/metadata.mjs';
import { createOAuthRoutes } from './routes/oauth.mjs';
import { createPasskeyRoutes } from './routes/passkeys.mjs';
import { createReleaseRoutes } from './routes/releases.mjs';
import { createUsernameRoutes } from './routes/usernames.mjs';
import { RateLimiter, applySecurityHeaders, sendJson } from './security.mjs';

export function createKomicoServiceApp({ config, db, fetchImpl = fetch }) {
  const rateLimiter = new RateLimiter({ maxRequests: 120, windowMs: 60_000 });
  const usernames = createUsernameRoutes({ db, config });
  const passkeys = createPasskeyRoutes({ db, config });
  const oauth = createOAuthRoutes({ config, fetchImpl });
  const metadata = createMetadataRoutes({ fetchImpl });
  const clips = createClipsRoutes({ config, fetchImpl });
  const releases = createReleaseRoutes({ config, fetchImpl });

  async function handler(req, res) {
    const url = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
    const pathname = url.pathname;
    const isSensitive =
      pathname.startsWith('/api/v1/oauth/') ||
      pathname.startsWith('/api/v1/passkeys/') ||
      pathname.startsWith('/api/v1/usernames/');

    applySecurityHeaders(req, res, config, { isSensitive });

    if (req.method === 'OPTIONS') {
      res.statusCode = 204;
      return res.end();
    }

    const clientIp = req.socket?.remoteAddress || 'local';
    if (!rateLimiter.allow(clientIp)) {
      return sendJson(res, 429, { error: 'Too many requests. Please slow down.' });
    }

    try {
      // Health & readiness probe
      if (req.method === 'GET' && pathname === '/health') {
        return sendJson(res, 200, {
          status: 'ok',
          service: 'komico-service',
          timestamp: new Date().toISOString(),
        });
      }

      // Unique username registry
      if (req.method === 'GET' && pathname === '/api/v1/usernames/check') {
        return await usernames.check(req, res, url);
      }
      if (req.method === 'POST' && pathname === '/api/v1/usernames/claim') {
        return await usernames.claim(req, res);
      }
      if (req.method === 'DELETE' && pathname.startsWith('/api/v1/usernames/')) {
        const handle = decodeURIComponent(pathname.slice('/api/v1/usernames/'.length));
        return await usernames.release(req, res, handle);
      }

      // WebAuthn / Android Credential Manager passkey endpoints
      if (req.method === 'POST' && pathname === '/api/v1/passkeys/register/options') {
        return await passkeys.registerOptions(req, res);
      }
      if (req.method === 'POST' && pathname === '/api/v1/passkeys/register/verify') {
        return await passkeys.registerVerify(req, res);
      }
      if (req.method === 'POST' && pathname === '/api/v1/passkeys/auth/options') {
        return await passkeys.authOptions(req, res);
      }
      if (req.method === 'POST' && pathname === '/api/v1/passkeys/auth/verify') {
        return await passkeys.authVerify(req, res);
      }

      // Server-side GitHub OAuth code exchange proxy
      if (req.method === 'POST' && pathname === '/api/v1/oauth/github/token') {
        return await oauth.exchangeGitHubToken(req, res);
      }

      // Read-only AniList metadata fallback cache
      if (req.method === 'GET' && pathname === '/api/v1/metadata/anilist') {
        return await metadata.searchAniList(req, res, url);
      }

      // Curated official Clips RSS feed aggregator
      if (req.method === 'GET' && pathname === '/api/v1/clips/channels') {
        return clips.listChannels(req, res);
      }
      if (req.method === 'GET' && pathname === '/api/v1/clips/feed') {
        return await clips.feed(req, res, url);
      }

      // Release channel version update check
      if (req.method === 'GET' && pathname === '/api/v1/releases/check') {
        return await releases.check(req, res, url);
      }

      return sendJson(res, 404, { error: 'Not Found' });
    } catch (err) {
      const status = err?.statusCode || 500;
      return sendJson(res, status, {
        error: status >= 500 ? 'Internal server error' : err.message,
      });
    }
  }

  return http.createServer(handler);
}
