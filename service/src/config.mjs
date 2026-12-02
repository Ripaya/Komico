import crypto from 'node:crypto';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '..', '..');

export function loadConfig(env = process.env) {
  const rawOrigins = (env.KOMICO_ALLOWED_ORIGINS || 'https://komico.app,https://api.komico.app')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);

  return {
    port: Number.parseInt(env.PORT || '8787', 10) || 8787,
    host: env.HOST || '0.0.0.0',
    dbPath: env.KOMICO_DB_PATH || path.join(repoRoot, 'service', 'data', 'komico-service.sqlite'),
    clipsChannelsPath:
      env.KOMICO_CLIPS_CHANNELS_PATH ||
      path.join(repoRoot, 'app', 'assets', 'config', 'clips_channels.json'),
    passkeyRpId: env.KOMICO_PASSKEY_RP_ID || 'komico.app',
    passkeyRpName: env.KOMICO_PASSKEY_RP_NAME || 'Komico',
    // Session HMAC key: read from env or generate ephemeral cryptographically strong key in memory.
    sessionSecret: env.KOMICO_SESSION_SECRET || crypto.randomBytes(32).toString('hex'),
    allowedOrigins: new Set(rawOrigins),
    allowedRedirectUris: new Set(['ripe.komico://oauth-callback']),
    githubClientId: env.GITHUB_CLIENT_ID || '',
    githubClientSecret: env.GITHUB_CLIENT_SECRET || '',
    githubRegistryToken: env.GITHUB_REGISTRY_TOKEN || '',
    githubRegistryRepo: env.GITHUB_REGISTRY_REPO || '',
    githubReleaseRepo: env.KOMICO_GITHUB_REPO || '',
    channelFallbackManifest: {
      alpha: {
        version: env.KOMICO_LATEST_ALPHA_VERSION || '1.0.0-alpha.1',
        versionCode: Number.parseInt(env.KOMICO_LATEST_ALPHA_CODE || '10000', 10),
        downloadUrl: env.KOMICO_GITHUB_REPO
          ? `https://github.com/${env.KOMICO_GITHUB_REPO}/releases/tag/alpha`
          : null,
        releaseNotes: 'Rolling Alpha development build.',
      },
      beta: {
        version: env.KOMICO_LATEST_BETA_VERSION || '1.0.0-beta.1',
        versionCode: Number.parseInt(env.KOMICO_LATEST_BETA_CODE || '10001', 10),
        downloadUrl: env.KOMICO_GITHUB_REPO
          ? `https://github.com/${env.KOMICO_GITHUB_REPO}/releases`
          : null,
        releaseNotes: 'Beta prerelease channel with Developer & Diagnostics unlocked.',
      },
      stable: {
        version: env.KOMICO_LATEST_STABLE_VERSION || '1.0.0',
        versionCode: Number.parseInt(env.KOMICO_LATEST_STABLE_CODE || '10002', 10),
        downloadUrl: env.KOMICO_GITHUB_REPO
          ? `https://github.com/${env.KOMICO_GITHUB_REPO}/releases/latest`
          : null,
        releaseNotes: 'Stable Komico release.',
      },
    },
  };
}
