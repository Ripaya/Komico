-- Komara Social Edge D1 Schema (Zero-Cost Cloudflare D1 Free Tier)
-- Enforces composite B-tree indexes for cursor pagination (LIMIT <= 25, zero OFFSET).

CREATE TABLE IF NOT EXISTS users (
  handle TEXT PRIMARY KEY,              -- ^[a-z0-9_]{3,20}$
  pub_key TEXT NOT NULL UNIQUE,         -- base64 Ed25519 public key (32 bytes raw)
  gist_id TEXT NOT NULL,
  github_user TEXT NOT NULL,
  bio TEXT DEFAULT '',                  -- max 160 chars
  created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS comments (
  id TEXT PRIMARY KEY,                  -- ULID for cursor pagination
  work_key TEXT NOT NULL,               -- e.g. 'al:105398' or 'cv:4050-1234'
  unit_num REAL DEFAULT NULL,           -- NULL = series review; number = chapter-locked
  author_handle TEXT NOT NULL,
  reply_to TEXT DEFAULT NULL,
  body TEXT NOT NULL,                   -- max 2000 chars
  has_spoiler INTEGER DEFAULT 0,
  author_progress REAL DEFAULT NULL,    -- verified chapter count for anti-review-bomb context
  like_count INTEGER DEFAULT 0,
  signature TEXT NOT NULL,
  created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_comments_thread
  ON comments(work_key, unit_num, created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS idx_comments_series
  ON comments(work_key, created_at DESC, id DESC) WHERE unit_num IS NULL;
CREATE INDEX IF NOT EXISTS idx_comments_author
  ON comments(author_handle, created_at DESC);

CREATE TABLE IF NOT EXISTS likes (
  target_id TEXT NOT NULL,
  author_handle TEXT NOT NULL,
  signature TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (target_id, author_handle)
);

CREATE TABLE IF NOT EXISTS stacks (
  id TEXT PRIMARY KEY,
  author_handle TEXT NOT NULL,
  title TEXT NOT NULL,                  -- max 80 chars
  description TEXT DEFAULT '',          -- max 300 chars
  items_json TEXT NOT NULL,             -- JSON array of {work_key, note}
  like_count INTEGER DEFAULT 0,
  signature TEXT NOT NULL,
  created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_stacks_recent ON stacks(created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS idx_stacks_author ON stacks(author_handle, created_at DESC);

CREATE TABLE IF NOT EXISTS clips (
  id TEXT PRIMARY KEY,
  work_key TEXT NOT NULL,
  author_handle TEXT NOT NULL,
  youtube_id TEXT NOT NULL,             -- strict regex: ^[a-zA-Z0-9_-]{11}$
  title TEXT NOT NULL,
  signature TEXT NOT NULL,
  created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_clips_recent ON clips(created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS idx_clips_work ON clips(work_key, created_at DESC);

CREATE TABLE IF NOT EXISTS moderation (
  target_type TEXT NOT NULL,            -- 'handle' | 'gist' | 'comment' | 'stack' | 'clip'
  target_id TEXT NOT NULL,
  reason TEXT DEFAULT 'spam',
  created_at INTEGER NOT NULL,
  PRIMARY KEY (target_type, target_id)
);

CREATE TABLE IF NOT EXISTS daily_quota_counters (
  utc_day TEXT PRIMARY KEY,             -- YYYY-MM-DD
  write_rows INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS rate_limits (
  bucket_key TEXT PRIMARY KEY,          -- <handle>:<minute_epoch>
  hits INTEGER NOT NULL DEFAULT 0,
  expires_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_rate_limits_expiry ON rate_limits(expires_at);
