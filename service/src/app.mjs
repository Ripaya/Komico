import http from 'node:http';

import { createClipsRoutes } from './routes/clips.mjs';
import { createMetadataRoutes } from './routes/metadata.mjs';
import { createOAuthRoutes } from './routes/oauth.mjs';
import { createPasskeyRoutes } from './routes/passkeys.mjs';
import { createReleaseRoutes } from './routes/releases.mjs';
import { createUsernameRoutes } from './routes/usernames.mjs';
import { RateLimiter, applySecurityHeaders, sendJson } from './security.mjs';

function renderStatusPage(config) {
  const stable = config.channelFallbackManifest?.stable?.version || '1.0.0';
  const beta = config.channelFallbackManifest?.beta?.version || '1.0.0-beta.1';
  const alpha = config.channelFallbackManifest?.alpha?.version || '1.0.0-alpha.1';
  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Komico Companion Service</title>
  <style>
    :root {
      color-scheme: dark;
      --bg: #0c0c10;
      --panel: rgba(255, 255, 255, 0.06);
      --border: rgba(255, 255, 255, 0.14);
      --accent: #7c4dff;
      --accent-soft: rgba(124, 77, 255, 0.18);
      --text: #f4f4f8;
      --muted: #a1a1b5;
      --ok: #34d399;
      --err: #fb7185;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      min-height: 100vh;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background:
        radial-gradient(680px 420px at 14% 8%, rgba(124, 77, 255, 0.22), transparent 65%),
        radial-gradient(560px 380px at 88% 88%, rgba(56, 189, 248, 0.14), transparent 70%),
        var(--bg);
      color: var(--text);
      padding: 32px 20px 56px;
    }
    main { max-width: 940px; margin: 0 auto; display: grid; gap: 20px; }
    header {
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      justify-content: space-between;
      gap: 16px;
      padding: 24px 28px;
      border-radius: 24px;
      background: var(--panel);
      border: 1px solid var(--border);
      backdrop-filter: blur(16px);
    }
    h1 { margin: 0 0 6px; font-size: 1.65rem; letter-spacing: -0.02em; }
    h2 { margin: 0 0 12px; font-size: 1.05rem; letter-spacing: -0.01em; }
    p { margin: 0; color: var(--muted); line-height: 1.5; }
    .status {
      display: inline-flex;
      align-items: center;
      gap: 8px;
      padding: 8px 14px;
      border-radius: 999px;
      background: rgba(52, 211, 153, 0.12);
      border: 1px solid rgba(52, 211, 153, 0.35);
      color: var(--ok);
      font-size: 0.875rem;
      font-weight: 600;
    }
    .dot { width: 8px; height: 8px; border-radius: 50%; background: var(--ok); }
    .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(280px, 1fr)); gap: 18px; }
    .card {
      padding: 22px 24px;
      border-radius: 20px;
      background: var(--panel);
      border: 1px solid var(--border);
    }
    .endpoints { list-style: none; padding: 0; margin: 0; display: grid; gap: 10px; }
    .endpoints li {
      display: flex;
      align-items: baseline;
      gap: 10px;
      font-size: 0.9rem;
      color: var(--muted);
    }
    code {
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 0.84rem;
      color: var(--text);
      background: rgba(255, 255, 255, 0.08);
      padding: 2px 7px;
      border-radius: 6px;
    }
    .row { display: flex; gap: 10px; margin-top: 12px; flex-wrap: wrap; }
    input, select {
      flex: 1;
      min-width: 140px;
      padding: 10px 12px;
      border-radius: 12px;
      border: 1px solid var(--border);
      background: rgba(0, 0, 0, 0.35);
      color: var(--text);
      font-size: 0.92rem;
    }
    button {
      padding: 10px 16px;
      border-radius: 12px;
      border: 1px solid rgba(124, 77, 255, 0.55);
      background: var(--accent);
      color: #fff;
      font-weight: 600;
      font-size: 0.9rem;
      cursor: pointer;
    }
    button:hover { filter: brightness(1.08); }
    .result {
      margin-top: 12px;
      padding: 12px 14px;
      border-radius: 12px;
      background: rgba(0, 0, 0, 0.34);
      border: 1px solid var(--border);
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 0.82rem;
      white-space: pre-wrap;
      word-break: break-word;
      color: var(--text);
      min-height: 44px;
    }
    .meta-row { display: flex; gap: 16px; flex-wrap: wrap; margin-top: 10px; font-size: 0.88rem; color: var(--muted); }
    a { color: #b794ff; text-decoration: none; }
    a:hover { text-decoration: underline; }
  </style>
</head>
<body>
  <main>
    <header>
      <div>
        <h1>Komico Companion Service</h1>
        <p>Zero-dependency Node.js backend for <code>ripe.komico</code> username registry, passkeys, OAuth exchange, AniList metadata, Clips RSS, and release checks.</p>
      </div>
      <div class="status" id="health-badge"><span class="dot"></span><span>Operational</span></div>
    </header>

    <section class="grid">
      <article class="card">
        <h2>Check Username Handle</h2>
        <p>Validate handle rules and check availability in the live SQLite registry.</p>
        <form id="username-form" class="row">
          <label for="username-input" style="position:absolute;left:-9999px;">Username</label>
          <input id="username-input" name="username" type="text" placeholder="komico_reader" value="komico_reader" required />
          <button type="submit">Check Handle</button>
        </form>
        <div class="result" id="username-result" aria-live="polite">Submit a handle to inspect availability.</div>
      </article>

      <article class="card">
        <h2>Release Channel Check</h2>
        <p>Verify update detection across Komico release channels.</p>
        <form id="release-form" class="row">
          <label for="channel-select" style="position:absolute;left:-9999px;">Release channel</label>
          <select id="channel-select" name="channel">
            <option value="stable">Stable (${stable})</option>
            <option value="beta">Beta (${beta})</option>
            <option value="alpha">Alpha (${alpha})</option>
          </select>
          <button type="submit">Check Updates</button>
        </form>
        <div class="result" id="release-result" aria-live="polite">Select a channel to query /api/v1/releases/check.</div>
      </article>
    </section>

    <section class="card">
      <h2>API Endpoints</h2>
      <ul class="endpoints">
        <li><code>GET /health</code><span><a href="/health">Service health probe</a></span></li>
        <li><code>GET /api/v1/usernames/check?username=</code><span>Unique handle availability</span></li>
        <li><code>POST /api/v1/passkeys/register/options</code><span>WebAuthn registration challenge</span></li>
        <li><code>POST /api/v1/oauth/github/token</code><span>Server-side GitHub OAuth exchange</span></li>
        <li><code>GET /api/v1/metadata/anilist?q=</code><span>Read-only AniList metadata cache</span></li>
        <li><code>GET /api/v1/clips/channels</code><span><a href="/api/v1/clips/channels">Allowlisted Clips YouTube channels</a></span></li>
        <li><code>GET /api/v1/releases/check?channel=stable</code><span><a href="/api/v1/releases/check?channel=stable&currentVersion=0.0.1">Channel update check</a></span></li>
      </ul>
      <div class="meta-row">
        <span>RP ID: <code>${config.passkeyRpId}</code></span>
        <span>Database: <code>SQLite WAL</code></span>
      </div>
    </section>
  </main>
  <script>
    const usernameForm = document.getElementById('username-form');
    const usernameInput = document.getElementById('username-input');
    const usernameResult = document.getElementById('username-result');
    usernameForm.addEventListener('submit', async (e) => {
      e.preventDefault();
      usernameResult.textContent = 'Checking...';
      try {
        const res = await fetch('/api/v1/usernames/check?username=' + encodeURIComponent(usernameInput.value));
        const data = await res.json();
        usernameResult.textContent = JSON.stringify(data, null, 2);
      } catch (err) {
        usernameResult.textContent = 'Request failed: ' + err.message;
      }
    });

    const releaseForm = document.getElementById('release-form');
    const channelSelect = document.getElementById('channel-select');
    const releaseResult = document.getElementById('release-result');
    releaseForm.addEventListener('submit', async (e) => {
      e.preventDefault();
      releaseResult.textContent = 'Checking...';
      try {
        const ch = encodeURIComponent(channelSelect.value);
        const res = await fetch('/api/v1/releases/check?channel=' + ch + '&currentVersion=0.0.1&currentVersionCode=1');
        const data = await res.json();
        releaseResult.textContent = JSON.stringify(data, null, 2);
      } catch (err) {
        releaseResult.textContent = 'Request failed: ' + err.message;
      }
    });
  </script>
</body>
</html>`;
}

export function createKomicoServiceApp({ config, db, fetchImpl = fetch }) {
  const rateLimiter = new RateLimiter({ maxRequests: 120, windowMs: 60_000 });
  const usernames = createUsernameRoutes({ db, config });
  const passkeys = createPasskeyRoutes({ db, config });
  const oauth = createOAuthRoutes({ config, fetchImpl });
  const metadata = createMetadataRoutes({ fetchImpl });
  const clips = createClipsRoutes({ config, fetchImpl });
  const releases = createReleaseRoutes({ config, fetchImpl });

  async function handler(req, res) {
    let url;
    try {
      url = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
    } catch {
      applySecurityHeaders(req, res, config, { isSensitive: false });
      return sendJson(res, 400, { error: 'Malformed request URL.' });
    }

    const pathname = url.pathname;
    const isStatusPage = req.method === 'GET' && pathname === '/';
    const isSensitive =
      pathname.startsWith('/api/v1/oauth/') ||
      pathname.startsWith('/api/v1/passkeys/') ||
      pathname.startsWith('/api/v1/usernames/');

    applySecurityHeaders(req, res, config, { isSensitive, allowFrame: isStatusPage });

    if (req.method === 'OPTIONS') {
      res.statusCode = 204;
      return res.end();
    }

    const clientIp = req.socket?.remoteAddress || 'local';
    if (!rateLimiter.allow(clientIp)) {
      return sendJson(res, 429, { error: 'Too many requests. Please slow down.' });
    }

    try {
      // Service status page for root preview
      if (isStatusPage) {
        const html = renderStatusPage(config);
        res.statusCode = 200;
        res.setHeader('Content-Type', 'text/html; charset=utf-8');
        res.setHeader('Content-Length', Buffer.byteLength(html));
        return res.end(html);
      }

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
        let handle;
        try {
          handle = decodeURIComponent(pathname.slice('/api/v1/usernames/'.length));
        } catch {
          return sendJson(res, 400, { error: 'Invalid URL encoding in username.' });
        }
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
