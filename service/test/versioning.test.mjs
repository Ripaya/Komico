import test from 'node:test';
import assert from 'node:assert/strict';

import {
  bumpVersion,
  computeVersionCode,
  parseVersion,
  resolveBuildMetadata,
} from '../../scripts/version.mjs';

test('monotonic versionCode guarantees alpha < beta < stable for identical semver', () => {
  const alpha1 = computeVersionCode({ major: 0, minor: 1, patch: 0, channel: 'alpha', runNumber: 1 });
  const alpha42 = computeVersionCode({ major: 0, minor: 1, patch: 0, channel: 'alpha', runNumber: 42 });
  const beta1 = computeVersionCode({ major: 0, minor: 1, patch: 0, channel: 'beta', prereleaseNum: 1 });
  const stable = computeVersionCode({ major: 0, minor: 1, patch: 0, channel: 'stable' });
  const nextAlpha = computeVersionCode({ major: 0, minor: 1, patch: 1, channel: 'alpha', runNumber: 1 });

  assert.ok(alpha1 < alpha42);
  assert.ok(alpha42 < beta1);
  assert.ok(beta1 < stable);
  assert.ok(stable < nextAlpha);
});

test('resolveBuildMetadata maps main branch (0.0.Z), beta tags, and stable tags with proper signing isolation', () => {
  const alpha = resolveBuildMetadata({
    gitRef: 'refs/heads/main',
    runNumber: 15,
    alphaCount: 3,
    baseVersion: '0.0.1',
  });
  assert.equal(alpha.channel, 'alpha');
  assert.equal(alpha.flavor, 'debug');
  assert.equal(alpha.versionName, '0.0.3');
  assert.equal(alpha.appId, 'ripe.komico.a_dev');
  assert.equal(alpha.signingProfile, 'alpha');
  assert.equal(alpha.tagName, 'alpha');
  assert.equal(alpha.isRollingAlpha, true);

  const beta = resolveBuildMetadata({
    gitRef: 'refs/tags/v0.1.0-beta',
    baseVersion: '0.1.0',
  });
  assert.equal(beta.channel, 'beta');
  assert.equal(beta.flavor, 'beta');
  assert.equal(beta.versionName, '0.1.0');
  assert.equal(beta.appId, 'ripe.komico');
  assert.equal(beta.signingProfile, 'release');
  assert.equal(beta.versionCode, 100_501);
  assert.equal(beta.isPrerelease, true);

  const stable = resolveBuildMetadata({
    gitRef: 'refs/tags/v0.2.0',
    baseVersion: '0.2.0',
  });
  assert.equal(stable.channel, 'stable');
  assert.equal(stable.flavor, 'release');
  assert.equal(stable.versionName, '0.2.0');
  assert.equal(stable.appId, 'ripe.komico');
  assert.equal(stable.signingProfile, 'release');
  assert.equal(stable.versionCode, 200_999);
  assert.equal(stable.isPrerelease, false);
});

test('bumpVersion enforces X.Y.Z rules: beta increments Y (resets Z=0), stable promotes X after 10 minor stable releases', () => {
  const b1 = bumpVersion('0.0.5', 'beta');
  assert.equal(b1.versionName, '0.1.0');
  assert.equal(b1.tagName, 'v0.1.0-beta');

  const b2 = bumpVersion(b1.versionName, 'beta');
  assert.equal(b2.versionName, '0.2.0');
  assert.equal(b2.tagName, 'v0.2.0-beta');
  assert.ok(b1.versionCode < b2.versionCode);

  const s1 = bumpVersion('0.2.4', 'stable', { stableMinorCount: 0 });
  assert.equal(s1.versionName, '0.3.0');
  assert.equal(s1.tagName, 'v0.3.0');

  // After 10 minor stable releases, stable auto-promotes to major (X+1, Y=0, Z=0).
  const sMajorAuto = bumpVersion('0.10.3', 'stable', { stableMinorCount: 10 });
  assert.equal(sMajorAuto.versionName, '1.0.0');
  assert.equal(sMajorAuto.tagName, 'v1.0.0');

  // Manual major/minor overrides work regardless of count.
  assert.equal(bumpVersion('0.3.7', 'stable_major').versionName, '1.0.0');
  assert.equal(bumpVersion('0.10.2', 'stable_minor').versionName, '0.11.0');
  assert.equal(bumpVersion('0.0.1', 'alpha').versionName, '0.0.2');

  assert.throws(() => parseVersion('not-a-version'));
});
