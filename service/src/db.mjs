import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';

/**
 * Parameterized SQLite persistence store using Node 22 built-in `node:sqlite`.
 * Stores unique Komico usernames, bound passkey credential IDs, and single-use
 * short-lived WebAuthn challenges.
 */
export class ServiceDatabase {
  constructor(dbPath) {
    if (dbPath !== ':memory:') {
      fs.mkdirSync(path.dirname(dbPath), { recursive: true });
    }
    this.db = new DatabaseSync(dbPath);
    this.db.exec('PRAGMA journal_mode = WAL;');
    this.db.exec('PRAGMA foreign_keys = ON;');
    this._migrate();
  }

  _migrate() {
    this.db.exec(`
      CREATE TABLE IF NOT EXISTS usernames (
        username TEXT PRIMARY KEY,
        credential_id TEXT NOT NULL,
        display_name TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );

      CREATE TABLE IF NOT EXISTS passkey_challenges (
        challenge_id TEXT PRIMARY KEY,
        username TEXT NOT NULL,
        challenge TEXT NOT NULL,
        purpose TEXT NOT NULL,
        expires_at INTEGER NOT NULL,
        consumed INTEGER NOT NULL DEFAULT 0
      );

      CREATE INDEX IF NOT EXISTS idx_challenges_expires ON passkey_challenges(expires_at);
    `);
  }

  getUsername(username) {
    const stmt = this.db.prepare(
      'SELECT username, credential_id, display_name, created_at, updated_at FROM usernames WHERE username = ?',
    );
    return stmt.get(username) || null;
  }

  claimUsername({ username, credentialId, displayName }) {
    const now = new Date().toISOString();
    const stmt = this.db.prepare(`
      INSERT INTO usernames (username, credential_id, display_name, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?)
    `);
    stmt.run(username, credentialId, displayName || '', now, now);
    return this.getUsername(username);
  }

  releaseUsername(username, credentialId) {
    const stmt = this.db.prepare(
      'DELETE FROM usernames WHERE username = ? AND credential_id = ?',
    );
    const result = stmt.run(username, credentialId);
    return result.changes > 0;
  }

  createChallenge({ challengeId, username, challenge, purpose, ttlMs = 5 * 60 * 1000 }) {
    const now = Date.now();
    // Opportunistic cleanup of expired challenges.
    this.db.prepare('DELETE FROM passkey_challenges WHERE expires_at < ?').run(now);

    const expiresAt = now + ttlMs;
    this.db
      .prepare(
        `
        INSERT INTO passkey_challenges (challenge_id, username, challenge, purpose, expires_at, consumed)
        VALUES (?, ?, ?, ?, ?, 0)
      `,
      )
      .run(challengeId, username, challenge, purpose, expiresAt);
    return { challengeId, username, challenge, purpose, expiresAt };
  }

  /**
   * Atomically consumes a challenge so it can never be replayed.
   */
  consumeChallenge(challengeId, purpose) {
    const now = Date.now();
    const row = this.db
      .prepare(
        'SELECT challenge_id, username, challenge, purpose, expires_at, consumed FROM passkey_challenges WHERE challenge_id = ?',
      )
      .get(challengeId);

    if (!row || row.consumed !== 0 || row.purpose !== purpose || row.expires_at < now) {
      return null;
    }

    const updated = this.db
      .prepare('UPDATE passkey_challenges SET consumed = 1 WHERE challenge_id = ? AND consumed = 0')
      .run(challengeId);

    if (updated.changes !== 1) return null;
    return row;
  }

  close() {
    this.db.close();
  }
}
