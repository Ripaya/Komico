import crypto from 'node:crypto';

import { readJsonBody, sendJson, signSessionToken, validateUsername } from '../security.mjs';

function decodeClientData(raw) {
  if (typeof raw !== 'string' || raw.length === 0 || raw.length > 8192) return null;
  try {
    const normalized = raw.replace(/-/g, '+').replace(/_/g, '/');
    const json = Buffer.from(normalized, 'base64').toString('utf8');
    return JSON.parse(json);
  } catch {
    return null;
  }
}

export function createPasskeyRoutes({ db, config }) {
  return {
    async registerOptions(req, res) {
      const body = await readJsonBody(req);
      const check = validateUsername(body.username);
      if (!check.valid) {
        return sendJson(res, 400, { error: check.reason });
      }
      if (db.getUsername(check.normalized)) {
        return sendJson(res, 409, { error: 'Username is already claimed.' });
      }

      const displayName =
        typeof body.displayName === 'string' && body.displayName.trim().length > 0
          ? body.displayName.trim().slice(0, 64)
          : check.normalized;

      const challenge = crypto.randomBytes(32).toString('base64url');
      const challengeId = crypto.randomUUID();
      db.createChallenge({
        challengeId,
        username: check.normalized,
        challenge,
        purpose: 'register',
      });

      return sendJson(res, 200, {
        challengeId,
        publicKey: {
          challenge,
          rp: { name: config.passkeyRpName, id: config.passkeyRpId },
          user: {
            id: Buffer.from(check.normalized, 'utf8').toString('base64url'),
            name: check.normalized,
            displayName,
          },
          pubKeyCredParams: [
            { type: 'public-key', alg: -7 },
            { type: 'public-key', alg: -257 },
          ],
          authenticatorSelection: {
            residentKey: 'required',
            userVerification: 'preferred',
          },
          timeout: 60000,
        },
      });
    },

    async registerVerify(req, res) {
      const body = await readJsonBody(req);
      const challengeId = typeof body.challengeId === 'string' ? body.challengeId : '';
      const credentialId = typeof body.credentialId === 'string' ? body.credentialId.trim() : '';
      const check = validateUsername(body.username);

      if (!challengeId || !credentialId || credentialId.length > 256 || !check.valid) {
        return sendJson(res, 400, { error: 'Invalid passkey registration payload.' });
      }

      const challengeRow = db.consumeChallenge(challengeId, 'register');
      if (!challengeRow || challengeRow.username !== check.normalized) {
        return sendJson(res, 400, { error: 'Registration challenge is invalid, expired, or already used.' });
      }

      const regResponse = body.registrationResponse;
      const clientDataB64 = regResponse?.response?.clientDataJSON;
      const clientData = decodeClientData(clientDataB64);
      if (
        !clientData ||
        clientData.challenge !== challengeRow.challenge ||
        (clientData.type !== undefined && clientData.type !== 'webauthn.create')
      ) {
        return sendJson(res, 400, { error: 'Passkey clientDataJSON verification failed.' });
      }

      if (db.getUsername(check.normalized)) {
        return sendJson(res, 409, { error: 'Username was already claimed.' });
      }

      try {
        db.claimUsername({
          username: check.normalized,
          credentialId,
          displayName: typeof body.displayName === 'string' ? body.displayName.slice(0, 64) : check.normalized,
        });
      } catch (err) {
        if (err?.code === 'ERR_SQLITE_ERROR' || /UNIQUE|PRIMARY KEY|constraint/i.test(err?.message || '')) {
          return sendJson(res, 409, { error: 'Username was already claimed.' });
        }
        throw err;
      }

      const sessionToken = signSessionToken(
        { username: check.normalized, credentialId },
        config.sessionSecret,
      );

      return sendJson(res, 200, {
        verified: true,
        username: check.normalized,
        credentialId,
        sessionToken,
      });
    },

    async authOptions(req, res) {
      const body = await readJsonBody(req);
      const check = validateUsername(body.username);
      if (!check.valid) {
        return sendJson(res, 400, { error: check.reason });
      }

      const record = db.getUsername(check.normalized);
      if (!record) {
        return sendJson(res, 404, { error: 'No passkey registered for this username.' });
      }

      const challenge = crypto.randomBytes(32).toString('base64url');
      const challengeId = crypto.randomUUID();
      db.createChallenge({
        challengeId,
        username: check.normalized,
        challenge,
        purpose: 'auth',
      });

      return sendJson(res, 200, {
        challengeId,
        publicKey: {
          challenge,
          rpId: config.passkeyRpId,
          allowCredentials: [{ type: 'public-key', id: record.credential_id }],
          userVerification: 'preferred',
          timeout: 60000,
        },
      });
    },

    async authVerify(req, res) {
      const body = await readJsonBody(req);
      const challengeId = typeof body.challengeId === 'string' ? body.challengeId : '';
      const check = validateUsername(body.username);
      if (!challengeId || !check.valid) {
        return sendJson(res, 400, { error: 'Invalid authentication payload.' });
      }

      const challengeRow = db.consumeChallenge(challengeId, 'auth');
      if (!challengeRow || challengeRow.username !== check.normalized) {
        return sendJson(res, 400, { error: 'Authentication challenge is invalid, expired, or already used.' });
      }

      const record = db.getUsername(check.normalized);
      if (!record) {
        return sendJson(res, 404, { error: 'Registered passkey not found.' });
      }

      const authResponse = body.authenticationResponse;
      const returnedCredId = typeof authResponse?.id === 'string' ? authResponse.id : '';
      const clientData = decodeClientData(authResponse?.response?.clientDataJSON);
      if (
        returnedCredId !== record.credential_id ||
        !clientData ||
        clientData.challenge !== challengeRow.challenge ||
        (clientData.type !== undefined && clientData.type !== 'webauthn.get')
      ) {
        return sendJson(res, 401, { error: 'Passkey assertion verification failed.' });
      }

      const sessionToken = signSessionToken(
        { username: check.normalized, credentialId: record.credential_id },
        config.sessionSecret,
      );

      return sendJson(res, 200, {
        verified: true,
        username: check.normalized,
        sessionToken,
      });
    },
  };
}
