#!/usr/bin/env node
/**
 * Komico (`ripe.komico`) Automated Semantic Versioning & Release Channel Engine.
 *
 * Format: X.Y.Z
 *   - X (major): Major updates in Stable (or after 10 minor stable updates); resets Y=0, Z=0.
 *   - Y (minor): Minor updates in Stable and updates in Beta; resets Z=0.
 *   - Z (alpha): Automated Alpha build counter; increments per commit on main since last X.Y bump.
 *
 * Monotonic Android versionCode formula:
 *   major * 10_000_000 + minor * 100_000 + Math.min(99, patch) * 1_000 + stageOffset
 *   - alpha  (ripe.komico.a_dev, dedicated Alpha keystore): 1..499
 *   - beta   (ripe.komico, shared Release keystore):        500..998
 *   - stable (ripe.komico, shared Release keystore):        999
 */

import { execSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, '..');
const PUBSPEC_PATH = path.join(REPO_ROOT, 'app', 'pubspec.yaml');
const SERVICE_PKG_PATH = path.join(REPO_ROOT, 'service', 'package.json');

export function parseVersion(raw) {
  const cleaned = String(raw || '').trim().replace(/^v/i, '');
  const [verPart, buildPart] = cleaned.split('+');
  const match = /^(\d+)\.(\d+)\.(\d+)(?:-(alpha|beta)(?:\.(\d+))?)?$/i.exec(verPart);
  if (!match) {
    throw new Error(`Invalid semantic version: "${raw}"`);
  }
  const major = Number(match[1]);
  const minor = Number(match[2]);
  const patch = Number(match[3]);
  const prerelease = match[4] ? match[4].toLowerCase() : null;
  const prereleaseNum = match[5] ? Number(match[5]) : prerelease ? 1 : 0;
  const existingCode = buildPart ? Number(buildPart) : null;

  return { major, minor, patch, prerelease, prereleaseNum, existingCode };
}

export function computeVersionCode({ major, minor, patch, channel, prereleaseNum = 1, runNumber = 1 }) {
  if (major < 0 || major > 200 || minor < 0 || minor > 99 || patch < 0) {
    throw new Error(`Version numbers out of Android versionCode bounds: ${major}.${minor}.${patch}`);
  }
  const clampedPatch = Math.min(99, patch);
  const base = major * 10_000_000 + minor * 100_000 + clampedPatch * 1_000;
  if (channel === 'stable') {
    return base + 999;
  }
  if (channel === 'beta') {
    const n = Math.max(1, Math.min(498, Number(prereleaseNum) || 1));
    return base + 500 + n;
  }
  const offset = Math.max(1, Math.min(499, Number(runNumber || prereleaseNum) || 1));
  return base + offset;
}

export function readBasePubspecVersion(pubspecContent) {
  const match = /^version:\s*([^\s#]+)/m.exec(pubspecContent);
  if (!match) {
    throw new Error('Could not find version: field in app/pubspec.yaml');
  }
  return parseVersion(match[1]);
}

function resolveGitAlphaCount(major, minor, fallbackZ) {
  try {
    const baseCommit = execSync(
      `git log -n 1 --format=%H -S "version: ${major}.${minor}." -- app/pubspec.yaml`,
      { cwd: REPO_ROOT, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] },
    ).trim();
    if (baseCommit) {
      const countStr = execSync(`git rev-list --count ${baseCommit}..HEAD`, {
        cwd: REPO_ROOT,
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'ignore'],
      }).trim();
      const count = Number(countStr);
      if (Number.isFinite(count) && count >= 0) {
        return Math.max(1, count + 1);
      }
    }
  } catch {
    // Ignore git errors in non-git / shallow test environments.
  }
  return Math.max(1, fallbackZ || 1);
}

/**
 * Resolves channel, build flavor, versionName, versionCode, tagName, and Android appId
 * from a Git ref (`refs/tags/v...`, `refs/heads/main`, etc.) or explicit channel override.
 */
export function resolveBuildMetadata({
  gitRef = '',
  explicitChannel = '',
  runNumber = 1,
  alphaCount = null,
  baseVersion = '0.0.1',
}) {
  const base = parseVersion(baseVersion);
  const tagMatch = /^refs\/tags\/(v.+)$/.exec(gitRef);

  if (tagMatch && !explicitChannel) {
    const tag = tagMatch[1];
    const parsed = parseVersion(tag);
    if (parsed.prerelease === 'beta') {
      const versionName = `${parsed.major}.${parsed.minor}.${parsed.patch}-beta.${parsed.prereleaseNum}`;
      return {
        channel: 'beta',
        flavor: 'beta',
        versionName,
        versionCode: computeVersionCode({ ...parsed, channel: 'beta' }),
        tagName: tag,
        isPrerelease: true,
        isRollingAlpha: false,
        appId: 'ripe.komico',
        signingProfile: 'release',
      };
    }

    if (parsed.prerelease === 'alpha') {
      const versionName = `${parsed.major}.${parsed.minor}.${parsed.patch}`;
      return {
        channel: 'alpha',
        flavor: 'debug',
        versionName,
        versionCode: computeVersionCode({ ...parsed, channel: 'alpha', runNumber }),
        tagName: 'alpha',
        isPrerelease: true,
        isRollingAlpha: true,
        appId: 'ripe.komico.a_dev',
        signingProfile: 'alpha',
      };
    }

    const versionName = `${parsed.major}.${parsed.minor}.${parsed.patch}`;
    return {
      channel: 'stable',
      flavor: 'release',
      versionName,
      versionCode: computeVersionCode({ ...parsed, channel: 'stable' }),
      tagName: tag,
      isPrerelease: false,
      isRollingAlpha: false,
      appId: 'ripe.komico',
      signingProfile: 'release',
    };
  }

  const channel = ['alpha', 'beta', 'stable'].includes(explicitChannel.toLowerCase())
    ? explicitChannel.toLowerCase()
    : 'alpha';

  if (channel === 'stable') {
    const versionName = `${base.major}.${base.minor}.${base.patch}`;
    return {
      channel: 'stable',
      flavor: 'release',
      versionName,
      versionCode: computeVersionCode({ ...base, channel: 'stable' }),
      tagName: `v${versionName}`,
      isPrerelease: false,
      isRollingAlpha: false,
      appId: 'ripe.komico',
      signingProfile: 'release',
    };
  }

  if (channel === 'beta') {
    const betaNum = base.prerelease === 'beta' ? base.prereleaseNum : 1;
    const versionName = `${base.major}.${base.minor}.${base.patch}-beta.${betaNum}`;
    return {
      channel: 'beta',
      flavor: 'beta',
      versionName,
      versionCode: computeVersionCode({ ...base, channel: 'beta', prereleaseNum: betaNum }),
      tagName: `v${versionName}`,
      isPrerelease: true,
      isRollingAlpha: false,
      appId: 'ripe.komico',
      signingProfile: 'release',
    };
  }

  // Automated rolling Alpha channel: X.Y.Z where Z increments per commit since last X.Y bump
  const z = alphaCount != null ? Math.max(1, Number(alphaCount)) : Math.max(1, base.patch || 1);
  const versionName = `${base.major}.${base.minor}.${z}`;
  return {
    channel: 'alpha',
    flavor: 'debug',
    versionName,
    versionCode: computeVersionCode({ major: base.major, minor: base.minor, patch: z, channel: 'alpha', runNumber }),
    tagName: 'alpha',
    isPrerelease: true,
    isRollingAlpha: true,
    appId: 'ripe.komico.a_dev',
    signingProfile: 'alpha',
  };
}

export function bumpVersion(currentRaw, bumpType) {
  const cur = parseVersion(currentRaw);
  switch (bumpType) {
    case 'major': {
      const next = { major: cur.major + 1, minor: 0, patch: 0, channel: 'stable' };
      return {
        versionName: `${next.major}.0.0`,
        versionCode: computeVersionCode(next),
        tagName: `v${next.major}.0.0`,
      };
    }
    case 'minor': {
      const next = { major: cur.major, minor: cur.minor + 1, patch: 0, channel: 'stable' };
      return {
        versionName: `${next.major}.${next.minor}.0`,
        versionCode: computeVersionCode(next),
        tagName: `v${next.major}.${next.minor}.0`,
      };
    }
    case 'patch': {
      const next = { major: cur.major, minor: cur.minor, patch: cur.patch + 1, channel: 'alpha' };
      return {
        versionName: `${next.major}.${next.minor}.${next.patch}`,
        versionCode: computeVersionCode(next),
        tagName: `v${next.major}.${next.minor}.${next.patch}`,
      };
    }
    case 'beta': {
      const isAlreadyBeta = cur.prerelease === 'beta';
      const next = {
        major: cur.major,
        minor: isAlreadyBeta ? cur.minor : cur.minor + 1,
        patch: 0,
        channel: 'beta',
        prereleaseNum: isAlreadyBeta ? cur.prereleaseNum + 1 : 1,
      };
      const versionName = `${next.major}.${next.minor}.0-beta.${next.prereleaseNum}`;
      return {
        versionName,
        versionCode: computeVersionCode(next),
        tagName: `v${versionName}`,
      };
    }
    case 'stable': {
      const isAlreadyBeta = cur.prerelease === 'beta';
      let next;
      if (isAlreadyBeta) {
        next = { major: cur.major, minor: cur.minor, patch: 0, channel: 'stable' };
      } else if (cur.minor >= 10) {
        next = { major: cur.major + 1, minor: 0, patch: 0, channel: 'stable' };
      } else {
        next = { major: cur.major, minor: cur.minor + 1, patch: 0, channel: 'stable' };
      }
      const versionName = `${next.major}.${next.minor}.0`;
      return {
        versionName,
        versionCode: computeVersionCode(next),
        tagName: `v${versionName}`,
      };
    }
    default:
      throw new Error(`Unsupported bump type "${bumpType}". Use: major, minor, patch, beta, stable.`);
  }
}

function writeSyncedVersions({ versionName, versionCode }) {
  const pubspec = fs.readFileSync(PUBSPEC_PATH, 'utf8');
  const updatedPubspec = pubspec.replace(
    /^version:\s*[^\s#]+/m,
    `version: ${versionName}+${versionCode}`,
  );
  fs.writeFileSync(PUBSPEC_PATH, updatedPubspec, 'utf8');

  if (fs.existsSync(SERVICE_PKG_PATH)) {
    const pkg = JSON.parse(fs.readFileSync(SERVICE_PKG_PATH, 'utf8'));
    pkg.version = versionName;
    fs.writeFileSync(SERVICE_PKG_PATH, `${JSON.stringify(pkg, null, 2)}\n`, 'utf8');
  }
}

function writeGithubOutput(record) {
  const outPath = process.env.GITHUB_OUTPUT;
  if (!outPath) return;
  const lines = Object.entries(record).map(([k, v]) => `${k}=${v}`);
  fs.appendFileSync(outPath, `${lines.join('\n')}\n`, 'utf8');
}

function runCli() {
  const args = process.argv.slice(2);
  const cmd = args[0];

  if (cmd === 'resolve') {
    const getArg = (flag, fallback = '') => {
      const idx = args.indexOf(flag);
      return idx >= 0 && args[idx + 1] ? args[idx + 1] : fallback;
    };
    const pubspec = fs.readFileSync(PUBSPEC_PATH, 'utf8');
    const base = readBasePubspecVersion(pubspec);
    const alphaCount = resolveGitAlphaCount(base.major, base.minor, base.patch);
    const meta = resolveBuildMetadata({
      gitRef: getArg('--ref', process.env.GITHUB_REF || ''),
      explicitChannel: getArg('--channel', ''),
      runNumber: Number(getArg('--run-number', process.env.GITHUB_RUN_NUMBER || '1')),
      alphaCount,
      baseVersion: `${base.major}.${base.minor}.${base.patch}${base.prerelease ? `-${base.prerelease}.${base.prereleaseNum}` : ''}`,
    });
    writeGithubOutput(meta);
    console.log(JSON.stringify(meta, null, 2));
    return;
  }

  if (cmd === 'bump') {
    const bumpType = args[1];
    const shouldWrite = args.includes('--write');
    const pubspec = fs.readFileSync(PUBSPEC_PATH, 'utf8');
    const current = readBasePubspecVersion(pubspec);
    const currentRaw = `${current.major}.${current.minor}.${current.patch}${current.prerelease ? `-${current.prerelease}.${current.prereleaseNum}` : ''}`;
    const next = bumpVersion(currentRaw, bumpType);
    if (shouldWrite) {
      writeSyncedVersions(next);
    }
    writeGithubOutput(next);
    console.log(JSON.stringify(next, null, 2));
    return;
  }

  console.error('Usage: node scripts/version.mjs <resolve|bump> [options]');
  process.exit(1);
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  runCli();
}
