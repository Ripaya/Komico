import test from 'node:test';
import assert from 'node:assert/strict';

import { createKomicoServiceApp } from '../src/app.mjs';
import { loadConfig } from '../src/config.mjs';
import { ServiceDatabase } from '../src/db.mjs';

function makeStubFetch() {
  let anilistCalls = 0;
  let rssCalls = 0;

  const fn = async (url, options = {}) => {
    const u = String(url);

    if (u === 'https://github.com/login/oauth/access_token') {
      const body = JSON.parse(options.body || '{}');
      if (body.code === 'valid_code' && body.client_secret === 'secret_test_value') {
        return {
          ok: true,
          status: 200,
          json: async () => ({ access_token: 'gho_mock_token_123', token_type: 'bearer', scope: 'gist' }),
        };
      }
      return {
        ok: true,
        status: 200,
        json: async () => ({ error: 'bad_verification_code', error_description: 'Invalid code' }),
      };
    }

    if (u === 'https://graphql.anilist.co') {
      anilistCalls += 1;
      return {
        ok: true,
        status: 200,
        json: async () => ({
          data: {
            Media: {
              id: 105398,
              title: { romaji: 'Na Honjaman Level Up', english: 'Solo Leveling', native: '나 혼자만 레벨업' },
              coverImage: { extraLarge: 'https://s4.anilist.co/solo.jpg', large: 'https://s4.anilist.co/solo_l.jpg' },
              description: 'Ten years ago, the Gate appeared.',
              format: 'MANGA',
              genres: ['Action', 'Adventure', 'Fantasy'],
              synonyms: ['Only I Level Up'],
            },
          },
        }),
      };
    }

    if (u.startsWith('https://www.youtube.com/feeds/videos.xml?channel_id=')) {
      rssCalls += 1;
      const xml = `<?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns:yt="http://www.youtube.com/xml/schemas/2015">
          <entry>
            <yt:videoId>vid12345678</yt:videoId>
            <title>Omniscient Reader | Official Trailer #shorts</title>
            <published>2026-11-28T10:00:00Z</published>
          </entry>
          <entry>
            <yt:videoId>vid99999999</yt:videoId>
            <title>Behind the Scenes Interview</title>
            <published>2026-11-27T10:00:00Z</published>
          </entry>
        </feed>`;
      return { ok: true, status: 200, text: async () => xml };
    }

    return { ok: false, status: 404, json: async () => ({}), text: async () => '' };
  };

  fn.stats = () => ({ anilistCalls, rssCalls });
  return fn;
}

async function startTestServer() {
  const stubFetch = makeStubFetch();
  const config = loadConfig({
    KOMICO_DB_PATH: ':memory:',
    KOMICO_PASSKEY_RP_ID: 'komico.app',
    KOMICO_ALLOWED_ORIGINS: 'https://komico.app',
    GITHUB_CLIENT_ID: 'client_test_id',
    GITHUB_CLIENT_SECRET: 'secret_test_value',
    KOMICO_LATEST_STABLE_VERSION: '1.2.0',
    KOMICO_LATEST_STABLE_CODE: '10200999',
  });
  const db = new ServiceDatabase(':memory:');
  const server = createKomicoServiceApp({ config, db, fetchImpl: stubFetch });

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const addr = server.address();
  const baseUrl = `http://127.0.0.1:${addr.port}`;

  return {
    baseUrl,
    stubFetch,
    close: () =>
      new Promise((resolve) => {
        server.close(() => {
          db.close();
          resolve();
        });
      }),
  };
}

test('health endpoint returns ok', async () => {
  const srv = await startTestServer();
  try {
    const res = await fetch(`${srv.baseUrl}/health`);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.status, 'ok');
    assert.equal(body.service, 'komico-service');
  } finally {
    await srv.close();
  }
});

test('passkey registration + single-use replay protection + username uniqueness + authenticated release', async () => {
  const srv = await startTestServer();
  try {
    // 1. Reserved & invalid handles are rejected cleanly
    const reservedRes = await fetch(`${srv.baseUrl}/api/v1/usernames/check?username=admin`);
    const reservedBody = await reservedRes.json();
    assert.equal(reservedBody.available, false);

    // 2. Fresh username is available
    const availRes = await fetch(`${srv.baseUrl}/api/v1/usernames/check?username=koma_reader`);
    const availBody = await availRes.json();
    assert.equal(availBody.valid, true);
    assert.equal(availBody.available, true);

    // 3. Request passkey registration options
    const optRes = await fetch(`${srv.baseUrl}/api/v1/passkeys/register/options`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: 'koma_reader', displayName: 'Koma' }),
    });
    assert.equal(optRes.status, 200);
    const { challengeId, publicKey } = await optRes.json();
    assert.ok(challengeId);
    assert.equal(publicKey.rp.id, 'komico.app');

    // 4. Verify registration with matching clientDataJSON challenge
    const clientDataJSON = Buffer.from(JSON.stringify({ challenge: publicKey.challenge })).toString('base64url');
    const verifyPayload = {
      challengeId,
      username: 'koma_reader',
      credentialId: 'cred_abc_123',
      registrationResponse: { id: 'cred_abc_123', response: { clientDataJSON } },
    };
    const verifyRes = await fetch(`${srv.baseUrl}/api/v1/passkeys/register/verify`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(verifyPayload),
    });
    assert.equal(verifyRes.status, 200);
    const verifyBody = await verifyRes.json();
    assert.equal(verifyBody.verified, true);
    assert.ok(verifyBody.sessionToken);

    // 5. Replay attack on same challengeId is rejected
    const replayRes = await fetch(`${srv.baseUrl}/api/v1/passkeys/register/verify`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(verifyPayload),
    });
    assert.equal(replayRes.status, 400);

    // 6. Username is now unavailable
    const takenRes = await fetch(`${srv.baseUrl}/api/v1/usernames/check?username=koma_reader`);
    const takenBody = await takenRes.json();
    assert.equal(takenBody.available, false);

    // 7. Passkey auth roundtrip succeeds
    const authOptRes = await fetch(`${srv.baseUrl}/api/v1/passkeys/auth/options`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: 'koma_reader' }),
    });
    const authOpt = await authOptRes.json();
    const authClientData = Buffer.from(JSON.stringify({ challenge: authOpt.publicKey.challenge })).toString('base64url');
    const authVerifyRes = await fetch(`${srv.baseUrl}/api/v1/passkeys/auth/verify`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        challengeId: authOpt.challengeId,
        username: 'koma_reader',
        authenticationResponse: { id: 'cred_abc_123', response: { clientDataJSON: authClientData } },
      }),
    });
    assert.equal(authVerifyRes.status, 200);

    // 8. Unauthenticated delete fails; authenticated delete succeeds
    const unauthDel = await fetch(`${srv.baseUrl}/api/v1/usernames/koma_reader`, { method: 'DELETE' });
    assert.equal(unauthDel.status, 401);

    const authDel = await fetch(`${srv.baseUrl}/api/v1/usernames/koma_reader`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${verifyBody.sessionToken}` },
    });
    assert.equal(authDel.status, 200);
  } finally {
    await srv.close();
  }
});

test('GitHub OAuth token exchange validates redirectUri and keeps client secret server-side', async () => {
  const srv = await startTestServer();
  try {
    const badRedirect = await fetch(`${srv.baseUrl}/api/v1/oauth/github/token`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ code: 'valid_code', redirectUri: 'https://evil.example/cb' }),
    });
    assert.equal(badRedirect.status, 400);

    const goodRes = await fetch(`${srv.baseUrl}/api/v1/oauth/github/token`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ code: 'valid_code', redirectUri: 'ripe.komico://oauth-callback' }),
    });
    assert.equal(goodRes.status, 200);
    const body = await goodRes.json();
    assert.equal(body.accessToken, 'gho_mock_token_123');
    assert.equal(goodRes.headers.get('cache-control'), 'no-store');
  } finally {
    await srv.close();
  }
});

test('AniList metadata cache, Clips RSS aggregator, and Release channel check work end-to-end', async () => {
  const srv = await startTestServer();
  try {
    // AniList cache hit on second call
    const m1 = await (await fetch(`${srv.baseUrl}/api/v1/metadata/anilist?q=Solo+Leveling`)).json();
    const m2 = await (await fetch(`${srv.baseUrl}/api/v1/metadata/anilist?q=Solo+Leveling`)).json();
    assert.equal(m1.cached, false);
    assert.equal(m2.cached, true);
    assert.equal(m2.media.title.english, 'Solo Leveling');
    assert.equal(srv.stubFetch.stats().anilistCalls, 1);

    // Clips RSS allowlisted channels + promo filtering
    const chRes = await (await fetch(`${srv.baseUrl}/api/v1/clips/channels`)).json();
    assert.equal(chRes.count, 14);

    const clipsRes = await (await fetch(`${srv.baseUrl}/api/v1/clips/feed?formats=webtoon`)).json();
    assert.equal(clipsRes.cached, false);
    assert.ok(clipsRes.clips.length >= 1);
    assert.equal(clipsRes.clips[0].seriesTitle, 'Omniscient Reader');
    assert.ok(clipsRes.clips.every((c) => !c.rawTitle.includes('Interview')));

    // Release channel check detects available update
    const relRes = await (
      await fetch(
        `${srv.baseUrl}/api/v1/releases/check?channel=stable&currentVersion=1.0.0&currentVersionCode=10000999`,
      )
    ).json();
    assert.equal(relRes.updateAvailable, true);
    assert.equal(relRes.latestVersion, '1.2.0');
    assert.equal(relRes.latestVersionCode, 10200999);
  } finally {
    await srv.close();
  }
});

test('root status page renders HTML and malformed URI encoding returns 400', async () => {
  const srv = await startTestServer();
  try {
    const rootRes = await fetch(`${srv.baseUrl}/`);
    assert.equal(rootRes.status, 200);
    assert.match(rootRes.headers.get('content-type') || '', /text\/html/i);
    const html = await rootRes.text();
    assert.match(html, /Komico Companion Service/);

    const badEncode = await fetch(`${srv.baseUrl}/api/v1/usernames/%E0%A4%A`, { method: 'DELETE' });
    assert.equal(badEncode.status, 400);
  } finally {
    await srv.close();
  }
});

test('RateLimiter prunes expired buckets and enforces maxBuckets bound', async () => {
  const { RateLimiter } = await import('../src/security.mjs');
  const limiter = new RateLimiter({ maxRequests: 5, windowMs: 1000, maxBuckets: 3 });
  assert.equal(limiter.allow('ip1', 1000), true);
  assert.equal(limiter.allow('ip2', 1000), true);
  assert.equal(limiter.allow('ip3', 1000), true);
  assert.equal(limiter.buckets.size, 3);

  // After window expires, adding a new IP prunes expired entries.
  assert.equal(limiter.allow('ip4', 2500), true);
  assert.equal(limiter.buckets.size, 1);
  assert.equal(limiter.buckets.has('ip4'), true);
});

test('Clips decodes XML entities without double-decoding and deduplicates videoIds across channels', async () => {
  const { decodeXmlEntities } = await import('../src/routes/clips.mjs');
  assert.equal(
    decodeXmlEntities('A &amp; B &lt;Official&gt; &apos;Trailer&apos; &#x27;PV&#39; &amp;lt;safe&amp;gt;'),
    "A & B <Official> 'Trailer' 'PV' &lt;safe&gt;",
  );

  const srv = await startTestServer();
  try {
    const clipsRes = await (await fetch(`${srv.baseUrl}/api/v1/clips/feed?formats=webtoon`)).json();
    const ids = clipsRes.clips.map((c) => c.videoId);
    assert.equal(ids.length, new Set(ids).size, 'clips should be deduplicated by videoId');
  } finally {
    await srv.close();
  }
});

test('Release checker skips draft GitHub releases and computes dynamic monotonic versionCode', async () => {
  const { computeMonotonicVersionCode } = await import('../src/routes/releases.mjs');
  assert.equal(computeMonotonicVersionCode('1.3.0', 'stable'), 10_300_999);
  assert.equal(computeMonotonicVersionCode('1.3.0-beta.2', 'beta'), 10_300_502);

  const config = loadConfig({
    KOMICO_DB_PATH: ':memory:',
    KOMICO_GITHUB_REPO: 'komico/app',
  });
  const db = new ServiceDatabase(':memory:');
  const mockFetch = async () => ({
    ok: true,
    status: 200,
    json: async () => [
      { tag_name: 'v2.0.0', draft: true, prerelease: false, body: 'Draft release', assets: [] },
      {
        tag_name: 'v1.4.0',
        draft: false,
        prerelease: false,
        body: 'Published release',
        html_url: 'https://github.com/komico/app/releases/tag/v1.4.0',
        assets: [{ name: 'komico-1.4.0.apk', browser_download_url: 'https://github.com/komico/app/releases/download/v1.4.0/komico-1.4.0.apk' }],
      },
    ],
  });
  const server = createKomicoServiceApp({ config, db, fetchImpl: mockFetch });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const addr = server.address();
  try {
    const res = await fetch(
      `http://127.0.0.1:${addr.port}/api/v1/releases/check?channel=stable&currentVersion=1.0.0&currentVersionCode=10000999`,
    );
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.equal(body.latestVersion, '1.4.0');
    assert.equal(body.latestVersionCode, 10_400_999);
    assert.equal(body.updateAvailable, true);
  } finally {
    await new Promise((resolve) => server.close(() => { db.close(); resolve(); }));
  }
});

test('Passkey endpoints reject mismatched WebAuthn ceremony types and map DB conflict races to 409', async () => {
  const srv = await startTestServer();
  try {
    const optRes = await fetch(`${srv.baseUrl}/api/v1/passkeys/register/options`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: 'ceremony_user' }),
    });
    const { challengeId, publicKey } = await optRes.json();

    // Wrong ceremony type during registration must be rejected with 400.
    const wrongTypeData = Buffer.from(
      JSON.stringify({ type: 'webauthn.get', challenge: publicKey.challenge }),
    ).toString('base64url');
    const badVerify = await fetch(`${srv.baseUrl}/api/v1/passkeys/register/verify`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        challengeId,
        username: 'ceremony_user',
        credentialId: 'cred_ceremony_1',
        registrationResponse: { id: 'cred_ceremony_1', response: { clientDataJSON: wrongTypeData } },
      }),
    });
    assert.equal(badVerify.status, 400);

    // Concurrent registration: two options issued before either completes; second verify gets 409.
    const opt1 = await (await fetch(`${srv.baseUrl}/api/v1/passkeys/register/options`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: 'race_user' }),
    })).json();
    const opt2 = await (await fetch(`${srv.baseUrl}/api/v1/passkeys/register/options`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: 'race_user' }),
    })).json();

    const cd1 = Buffer.from(JSON.stringify({ type: 'webauthn.create', challenge: opt1.publicKey.challenge })).toString('base64url');
    const cd2 = Buffer.from(JSON.stringify({ type: 'webauthn.create', challenge: opt2.publicKey.challenge })).toString('base64url');

    const v1 = await fetch(`${srv.baseUrl}/api/v1/passkeys/register/verify`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        challengeId: opt1.challengeId,
        username: 'race_user',
        credentialId: 'cred_race_1',
        registrationResponse: { id: 'cred_race_1', response: { clientDataJSON: cd1 } },
      }),
    });
    assert.equal(v1.status, 200);

    const v2 = await fetch(`${srv.baseUrl}/api/v1/passkeys/register/verify`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        challengeId: opt2.challengeId,
        username: 'race_user',
        credentialId: 'cred_race_2',
        registrationResponse: { id: 'cred_race_2', response: { clientDataJSON: cd2 } },
      }),
    });
    assert.equal(v2.status, 409);
  } finally {
    await srv.close();
  }
});
