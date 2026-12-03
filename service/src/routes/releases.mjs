import { sendJson } from '../security.mjs';

const VALID_CHANNELS = new Set(['alpha', 'beta', 'stable']);

export function parseSemver(raw) {
  const m = /^v?(\d+)\.(\d+)\.(\d+)(?:-([a-z]+)(?:\.(\d+))?)?$/i.exec((raw || '').trim());
  if (!m) return null;
  const stage = (m[4] || 'stable').toLowerCase();
  const stageRank = stage === 'alpha' ? 0 : stage === 'beta' ? 1 : 2;
  return {
    major: Number(m[1]),
    minor: Number(m[2]),
    patch: Number(m[3]),
    stageRank,
    prereleaseNum: Number(m[5] || 0),
  };
}

export function compareVersions(aRaw, bRaw) {
  const a = parseSemver(aRaw);
  const b = parseSemver(bRaw);
  if (!a || !b) return 0;
  for (const field of ['major', 'minor', 'patch', 'stageRank', 'prereleaseNum']) {
    if (a[field] !== b[field]) return a[field] > b[field] ? 1 : -1;
  }
  return 0;
}

export function computeMonotonicVersionCode(versionRaw, channel = 'stable') {
  const parsed = parseSemver(versionRaw);
  if (!parsed) return null;
  const clampedPatch = Math.min(99, parsed.patch);
  const base = parsed.major * 10_000_000 + parsed.minor * 100_000 + clampedPatch * 1_000;
  if (channel === 'stable') return base + 999;
  if (channel === 'beta') {
    const n = Math.max(1, Math.min(498, parsed.prereleaseNum || 1));
    return base + 500 + n;
  }
  const n = Math.max(1, Math.min(499, parsed.prereleaseNum || 1));
  return base + n;
}

/**
 * Channel-aware Release & Version Update Checker (`/api/v1/releases/check`).
 * Integrates with Komico's Alpha / Beta / Stable GitHub Releases pipeline.
 */
export function createReleaseRoutes({ config, fetchImpl = fetch, cacheTtlMs = 5 * 60 * 1000 }) {
  const cache = new Map();

  async function resolveLatestForChannel(channel) {
    const now = Date.now();
    const cached = cache.get(channel);
    if (cached && cached.expiresAt > now) return cached.data;

    let latest = { ...config.channelFallbackManifest[channel] };

    if (config.githubReleaseRepo && /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(config.githubReleaseRepo)) {
      try {
        const resp = await fetchImpl(
          `https://api.github.com/repos/${config.githubReleaseRepo}/releases?per_page=15`,
          { headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'komico-service' } },
        );
        if (resp.ok) {
          const releases = await resp.json();
          const matched = Array.isArray(releases)
            ? releases.find((r) => {
                if (!r || r.draft) return false;
                const tag = (r.tag_name || '').toLowerCase();
                if (channel === 'alpha') return tag === 'alpha' || tag.includes('alpha');
                if (channel === 'beta') return tag.includes('beta');
                return !r.prerelease && !tag.includes('alpha') && !tag.includes('beta');
              })
            : null;
          if (matched) {
            const apkAsset = (matched.assets || []).find((a) =>
              String(a.name || '').toLowerCase().endsWith('.apk'),
            );
            const resolvedVersion = String(matched.tag_name || latest.version).replace(/^v/i, '');
            const computedCode = computeMonotonicVersionCode(resolvedVersion, channel);
            latest = {
              version: resolvedVersion,
              versionCode: computedCode ?? latest.versionCode,
              downloadUrl: apkAsset?.browser_download_url || matched.html_url || latest.downloadUrl,
              releaseNotes: matched.body || latest.releaseNotes,
            };
          }
        }
      } catch {
        // Keep fallback manifest when GitHub API is offline or rate-limited.
      }
    }

    cache.set(channel, { data: latest, expiresAt: now + cacheTtlMs });
    return latest;
  }

  return {
    async check(req, res, url) {
      const channel = (url.searchParams.get('channel') || 'stable').toLowerCase();
      if (!VALID_CHANNELS.has(channel)) {
        return sendJson(res, 400, { error: 'channel must be one of: alpha, beta, stable.' });
      }

      const currentVersion = (url.searchParams.get('currentVersion') || '0.0.0').trim();
      const parsedCode = Number.parseInt(url.searchParams.get('currentVersionCode') || '0', 10);
      const currentVersionCode = Number.isFinite(parsedCode) && parsedCode >= 0 ? parsedCode : 0;

      const latest = await resolveLatestForChannel(channel);
      const updateAvailable =
        latest.versionCode > currentVersionCode || compareVersions(latest.version, currentVersion) > 0;

      return sendJson(res, 200, {
        channel,
        updateAvailable,
        latestVersion: latest.version,
        latestVersionCode: latest.versionCode,
        downloadUrl: latest.downloadUrl,
        releaseNotes: latest.releaseNotes,
      });
    },
  };
}
