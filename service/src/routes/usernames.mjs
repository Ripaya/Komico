import { readJsonBody, sendJson, validateUsername, verifySessionToken } from '../security.mjs';

export function createUsernameRoutes({ db, config }) {
  return {
    async check(req, res, url) {
      const raw = url.searchParams.get('username') || '';
      const check = validateUsername(raw);
      if (!check.valid) {
        return sendJson(res, 200, {
          username: check.normalized,
          valid: false,
          available: false,
          reason: check.reason,
        });
      }

      const existing = db.getUsername(check.normalized);
      return sendJson(res, 200, {
        username: check.normalized,
        valid: true,
        available: existing === null,
        reason: existing === null ? null : 'Username is already claimed.',
      });
    },

    async claim(req, res) {
      const session = verifySessionToken(req.headers.authorization, config.sessionSecret);
      if (!session) {
        return sendJson(res, 401, { error: 'Valid passkey session token required.' });
      }

      const body = await readJsonBody(req);
      const check = validateUsername(body.username || session.username);
      if (!check.valid) {
        return sendJson(res, 400, { error: check.reason });
      }
      if (check.normalized !== session.username) {
        return sendJson(res, 403, { error: 'Session token is not bound to the requested username.' });
      }

      const existing = db.getUsername(check.normalized);
      if (existing) {
        if (existing.credential_id === session.credentialId) {
          return sendJson(res, 200, { claimed: true, username: existing.username });
        }
        return sendJson(res, 409, { error: 'Username is already claimed by another passkey.' });
      }

      try {
        const record = db.claimUsername({
          username: check.normalized,
          credentialId: session.credentialId,
          displayName: typeof body.displayName === 'string' ? body.displayName.slice(0, 64) : '',
        });
        return sendJson(res, 201, { claimed: true, username: record.username });
      } catch (err) {
        if (err?.code === 'ERR_SQLITE_ERROR' || /UNIQUE|PRIMARY KEY|constraint/i.test(err?.message || '')) {
          return sendJson(res, 409, { error: 'Username is already claimed by another passkey.' });
        }
        throw err;
      }
    },

    async release(req, res, usernameParam) {
      const session = verifySessionToken(req.headers.authorization, config.sessionSecret);
      if (!session) {
        return sendJson(res, 401, { error: 'Authentication required.' });
      }
      const check = validateUsername(usernameParam);
      if (!check.valid || check.normalized !== session.username) {
        return sendJson(res, 403, { error: 'You can only release your own handle.' });
      }

      const removed = db.releaseUsername(check.normalized, session.credentialId);
      if (!removed) {
        return sendJson(res, 404, { error: 'Handle not found for this passkey.' });
      }
      return sendJson(res, 200, { released: true, username: check.normalized });
    },
  };
}
