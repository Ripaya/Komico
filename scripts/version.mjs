#!/usr/bin/env node
/**
 * Komico (`ripe.komico`) Automated Semantic Versioning & Release Channel Engine.
 *
 * Version Format: X.Y.Z
 *   - X (major): Major updates in Stable (auto-promotes after 10 minor stable releases, or manual major).
 *                Changing X resets Y=0 and Z=0.
 *   - Y (minor): Minor updates in Stable AND any update in Beta.
 *                Changing Y resets Z=0.
 *   - Z (alpha): Automated Alpha updates on `main`; increments automatically per commit since last X.Y change.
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
    const commitsRaw = execSync('git log --format=%H -- app/pubspec.yaml', {
      cwd: REPO_ROOT,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore'],
    }).trim();
    if (!commitsRaw) return Math.max(1, fallbackZ || 1);

    const commits = commitsRaw.split(/\r?\n/).filter(Boolean);
    const prefix = `${major}.${minor}.`;
    let transitionCommit = null;
    let basePatchAtTransition = fallbackZ || 0;

    for (let i = 0; i < commits.length; i++) {
      const hash = commits[i];
      const content = execSync(`git show ${hash}:app/pubspec.yaml`, {
        cwd: REPO_ROOT,
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'ignore'],
      });
      const parsed = readBasePubspecVersion(content);
      const curPrefix = `${parsed.major}.${parsed.minor}.`;
      if (curPrefix !== prefix) break;

      transitionCommit = hash;
      basePatchAtTransition = parsed.patch;
    }

    if (transitionCommit) {
      const countStr = execSync(`git rev-list --count ${transitionCommit}..HEAD`, {
        cwd: REPO_ROOT,
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'ignore'],
      }).trim();
      const count = Number(countStr);
      if (Number.isFinite(count) && count >= 0) {
        return Math.max(1, basePatchAtTransition + count);
      }
    }
  } catch {
    // Fallback cleanly in shallow/non-git environments.
  }
  return Math.max(1, fallbackZ || 1);
}

function countStableMinorTagsForMajor(major) {
  try {
    const tagsRaw = execSync(`git tag -l "v${major}.*"`, {
      cwd: REPO_ROOT,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore'],
    }).trim();
    if (!tagsRaw) return 0;
    let count = 0;
    for (const tag of tagsRaw.split(/\r?\n/)) {
      if (!tag || tag.includes('-alpha') || tag.includes('-beta')) continue;
      const m = /^v(\d+)\.(\d+)\.(\d+)$/.exec(tag.trim());
      if (m && Number(m[1]) === major && Number(m[2]) > 0) {
        count++;
      }
    }
    return count;
  } catch {
    return 0;
  }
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
      const versionName = `${parsed.major}.${parsed.minor}.${parsed.patch}`;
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
    const versionName = `${base.major}.${base.minor}.0`;
    return {
      channel: 'stable',
      flavor: 'release',
      versionName,
      versionCode: computeVersionCode({ major: base.major, minor: base.minor, patch: 0, channel: 'stable' }),
      tagName: `v${versionName}`,
      isPrerelease: false,
      isRollingAlpha: false,
      appId: 'ripe.komico',
      signingProfile: 'release',
    };
  }

  if (channel === 'beta') {
    const versionName = `${base.major}.${base.minor}.0`;
    return {
      channel: 'beta',
      flavor: 'beta',
      versionName,
      versionCode: computeVersionCode({ major: base.major, minor: base.minor, patch: 0, channel: 'beta', prereleaseNum: 1 }),
      tagName: `v${versionName}-beta`,
      isPrerelease: true,
      isRollingAlpha: false,
      appId: 'ripe.komico',
      signingProfile: 'release',
    };
  }

  // Automated rolling Alpha channel: X.Y.Z where Z increments per commit since last X.Y bump.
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

/**
 * Computes the next version according to Komico's X.Y.Z rules:
 * - beta: increments Y, resets Z=0 (tag `vX.Y.0-beta`)
 * - stable / auto: after 10 minor stable releases increments X and resets Y=0, Z=0; else increments Y and resets Z=0
 * - minor / stable_minor: increments Y, resets Z=0
 * - major / stable_major: increments X, resets Y=0, Z=0
 * - patch / alpha: increments Z
 */
export function bumpVersion(currentRaw, bumpType, options = {}) {
  const cur = parseVersion(currentRaw);
  const stableMinorCount = options.stableMinorCount ?? 0;

  switch (bumpType) {
    case 'major':
    case 'stable_major': {
      const next = { major: cur.major + 1, minor: 0, patch: 0, channel: 'stable' };
      const versionName = `${next.major}.0.0`;
      return {
        channel: 'stable',
        versionName,
        versionCode: computeVersionCode(next),
        tagName: `v${versionName}`,
      };
    }
    case 'minor':
    case 'stable_minor': {
      const next = { major: cur.major, minor: cur.minor + 1, patch: 0, channel: 'stable' };
      const versionName = `${next.major}.${next.minor}.0`;
      return {
        channel: 'stable',
        versionName,
        versionCode: computeVersionCode(next),
        tagName: `v${versionName}`,
      };
    }
    case 'patch':
    case 'alpha': {
      const next = { major: cur.major, minor: cur.minor, patch: cur.patch + 1, channel: 'alpha' };
      const versionName = `${next.major}.${next.minor}.${next.patch}`;
      return {
        channel: 'alpha',
        versionName,
        versionCode: computeVersionCode(next),
        tagName: 'alpha',
      };
    }
    case 'beta': {
      // Any update in Beta increments Y and resets Z=0.
      const next = {
        major: cur.major,
        minor: cur.minor + 1,
        patch: 0,
        channel: 'beta',
        prereleaseNum: 1,
      };
      const versionName = `${next.major}.${next.minor}.0`;
      return {
        channel: 'beta',
        versionName,
        versionCode: computeVersionCode(next),
        tagName: `v${versionName}-beta`,
      };
    }
    case 'stable':
    case 'stable_auto': {
      // After 10 minor stable updates, the next stable release promotes to a major (X+1, Y=0, Z=0).
      const shouldPromoteMajor = stableMinorCount >= 10 || cur.minor >= 10;
      const next = shouldPromoteMajor
        ? { major: cur.major + 1, minor: 0, patch: 0, channel: 'stable' }
        : { major: cur.major, minor: cur.minor + 1, patch: 0, channel: 'stable' };
      const versionName = `${next.major}.${next.minor}.0`;
      return {
        channel: 'stable',
        versionName,
        versionCode: computeVersionCode(next),
        tagName: `v${versionName}`,
      };
    }
    default:
      throw new Error(
        `Unsupported bump type "${bumpType}". Use: major, minor, patch, beta, stable, stable_auto, stable_minor, stable_major.`,
      );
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
    const stableMinorCount = countStableMinorTagsForMajor(current.major);
    const next = bumpVersion(currentRaw, bumpType, { stableMinorCount });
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
