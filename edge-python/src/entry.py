"""
Komara Social Edge Worker — Pure Python Cloudflare Worker (Zero Node.js).

Implements the Sovereign Vault API contract:
  GET  /v1/comments        (Edge Cache 60s, cursor pagination <=25, zero OFFSET)
  POST /v1/comments        (Ed25519 signature required, rate limit 10/min, moderation check)
  POST /v1/likes           (Ed25519 signature required, idempotent toggle + atomic batch)
  POST /v1/users/register  (Ed25519 + GitHub Gist ownership verification)
  GET  /v1/users/:handle   (Edge Cache 120s, profile + recent stacks + comment count)
  GET  /v1/stacks          (Edge Cache 60s, cursor pagination <=25)
  POST /v1/stacks          (Ed25519 signature required)
  GET  /v1/clips           (Edge Cache 120s, cursor pagination <=25)
  POST /v1/clips           (Ed25519 signature required, strict 11-char YouTube ID regex)
  GET  /v1/health          (Edge status & cache TTL info)
"""

from __future__ import annotations

import base64
import hashlib
import json
import re
import time
from datetime import datetime, timezone
from typing import Any, Callable, Awaitable
from urllib.parse import parse_qs, urlparse

# Strict validation regexes
HANDLE_RE = re.compile(r"^[a-z0-9_]{3,20}$")
YOUTUBE_ID_RE = re.compile(r"^[a-zA-Z0-9_-]{11}$")
WORK_KEY_RE = re.compile(r"^[a-z0-9_.:-]{2,80}$")
GIST_ID_RE = re.compile(r"^[a-fA-F0-9]{16,64}$")
ULID_CHARS = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

MAX_LIMIT = 25
MAX_COMMENT_BODY = 2000
MAX_BIO = 160
MAX_STACK_TITLE = 80
MAX_STACK_DESC = 300
MAX_STACK_ITEMS = 25
MAX_CLIP_TITLE = 120
RATE_LIMIT_PER_MIN = 10
SIGNATURE_WINDOW_SEC = 300


def generate_ulid(timestamp_ms: int | None = None, entropy_bytes: bytes | None = None) -> str:
    """Generate a lexicographically sortable 26-char Crockford Base32 ULID."""
    ts = int(time.time() * 1000) if timestamp_ms is None else timestamp_ms
    if entropy_bytes is None:
        entropy_bytes = hashlib.sha256(f"{ts}:{time.monotonic_ns()}".encode()).digest()[:10]
    time_chars = []
    t = ts
    for _ in range(10):
        time_chars.append(ULID_CHARS[t & 31])
        t >>= 5
    time_part = "".join(reversed(time_chars))

    rand_int = int.from_bytes(entropy_bytes[:10], "big")
    rand_chars = []
    for _ in range(16):
        rand_chars.append(ULID_CHARS[rand_int & 31])
        rand_int >>= 5
    return time_part + "".join(reversed(rand_chars))


def shard_index_for_work(work_key: str, shard_count: int = 9) -> int:
    """Deterministic shard routing for db_comments_0..8 as storage scales."""
    digest = hashlib.sha256(work_key.encode("utf-8")).digest()
    return int.from_bytes(digest[:4], "big") % shard_count


def build_comment_payload(
    handle: str,
    work_key: str,
    unit_num: float | None,
    body: str,
    timestamp: int,
) -> bytes:
    unit_str = "" if unit_num is None else (
        str(int(unit_num)) if float(unit_num).is_integer() else str(unit_num)
    )
    return f"{handle}|{work_key}|{unit_str}|{body}|{timestamp}".encode("utf-8")


def build_like_payload(handle: str, target_id: str, timestamp: int) -> bytes:
    return f"{handle}|like|{target_id}|{timestamp}".encode("utf-8")


def build_register_payload(handle: str, pub_key_b64: str, gist_id: str, timestamp: int) -> bytes:
    return f"{handle}|register|{pub_key_b64}|{gist_id}|{timestamp}".encode("utf-8")


def build_stack_payload(handle: str, title: str, items_json: str, timestamp: int) -> bytes:
    return f"{handle}|stack|{title}|{items_json}|{timestamp}".encode("utf-8")


def build_clip_payload(handle: str, work_key: str, youtube_id: str, timestamp: int) -> bytes:
    return f"{handle}|clip|{work_key}|{youtube_id}|{timestamp}".encode("utf-8")


def encode_cursor(created_at: int, row_id: str) -> str:
    raw = f"{created_at}:{row_id}".encode("utf-8")
    return base64.urlsafe_b64encode(raw).decode("ascii")


def decode_cursor(cursor: str | None) -> tuple[int, str] | None:
    if not cursor:
        return None
    try:
        raw = base64.urlsafe_b64decode(cursor.encode("ascii")).decode("utf-8")
        ts_str, row_id = raw.split(":", 1)
        return int(ts_str), row_id
    except Exception:
        return None


def _utc_day(now_sec: int) -> str:
    return datetime.fromtimestamp(now_sec, tz=timezone.utc).strftime("%Y-%m-%d")


async def verify_ed25519_webcrypto(pub_key_b64: str, message: bytes, signature_b64: str) -> bool:
    """Verify Ed25519 signature using Cloudflare Workers WebCrypto (crypto.subtle)."""
    try:
        from js import Uint8Array, crypto  # type: ignore

        pub_bytes = base64.b64decode(pub_key_b64)
        sig_bytes = base64.b64decode(signature_b64)
        if len(pub_bytes) != 32 or len(sig_bytes) != 64:
            return False

        key = await crypto.subtle.importKey(
            "raw",
            Uint8Array.new(pub_bytes),
            {"name": "Ed25519"},
            False,
            ["verify"],
        )
        ok = await crypto.subtle.verify(
            "Ed25519",
            key,
            Uint8Array.new(sig_bytes),
            Uint8Array.new(message),
        )
        return bool(ok)
    except Exception:
        return False


async def fetch_github_gist_default(gist_id: str) -> dict[str, Any] | None:
    """Fetch public Gist metadata from pinned api.github.com host (SSRF-safe)."""
    if not GIST_ID_RE.match(gist_id):
        return None
    try:
        from js import fetch  # type: ignore

        resp = await fetch(
            f"https://api.github.com/gists/{gist_id}",
            {
                "headers": {
                    "Accept": "application/vnd.github+json",
                    "User-Agent": "Komara-Edge-Worker/1.0",
                }
            },
        )
        if int(resp.status) != 200:
            return None
        text = await resp.text()
        return json.loads(text)
    except Exception:
        return None


class KomaraRouter:
    """
    Pure-Python request handler decoupled from Cloudflare JS runtime bindings so
    all routing, SQL, pagination, moderation, quota, and Ed25519 checks are
    100% unit-testable with real SQLite + EXPLAIN QUERY PLAN verification.
    """

    def __init__(
        self,
        db: Any,
        *,
        verify_signature: Callable[[str, bytes, str], Awaitable[bool]] = verify_ed25519_webcrypto,
        fetch_gist: Callable[[str], Awaitable[dict[str, Any] | None]] = fetch_github_gist_default,
        now_fn: Callable[[], int] = lambda: int(time.time()),
        daily_write_quota: int = 100_000,
        soft_write_pct: int = 85,
        default_cache_ttl: int = 60,
        degraded_cache_ttl: int = 300,
    ) -> None:
        self.db = db
        self.verify_signature = verify_signature
        self.fetch_gist = fetch_gist
        self.now_fn = now_fn
        self.daily_write_quota = daily_write_quota
        self.soft_write_pct = soft_write_pct
        self.default_cache_ttl = default_cache_ttl
        self.degraded_cache_ttl = degraded_cache_ttl

    async def _query_all(self, sql: str, params: list[Any] | None = None) -> list[dict[str, Any]]:
        stmt = self.db.prepare(sql)
        if params:
            stmt = stmt.bind(*params)
        res = await stmt.all()
        return list(res.get("results", [])) if isinstance(res, dict) else list(res.results)

    async def _query_one(self, sql: str, params: list[Any] | None = None) -> dict[str, Any] | None:
        rows = await self._query_all(sql, params)
        return rows[0] if rows else None

    async def _run(self, sql: str, params: list[Any] | None = None) -> None:
        stmt = self.db.prepare(sql)
        if params:
            stmt = stmt.bind(*params)
        await stmt.run()

    async def _get_write_usage_pct(self, now_sec: int) -> float:
        row = await self._query_one(
            "SELECT write_rows FROM daily_quota_counters WHERE utc_day = ?",
            [_utc_day(now_sec)],
        )
        used = int(row["write_rows"]) if row else 0
        return (used / max(self.daily_write_quota, 1)) * 100.0

    async def _record_writes(self, now_sec: int, rows_written: int = 1) -> None:
        await self._run(
            """
            INSERT INTO daily_quota_counters (utc_day, write_rows)
            VALUES (?, ?)
            ON CONFLICT(utc_day) DO UPDATE SET write_rows = write_rows + excluded.write_rows
            """,
            [_utc_day(now_sec), rows_written],
        )

    async def _cache_ttl_for(self, base_ttl: int) -> int:
        usage_pct = await self._get_write_usage_pct(self.now_fn())
        if usage_pct >= self.soft_write_pct:
            return max(base_ttl, self.degraded_cache_ttl)
        return base_ttl

    async def _check_write_quota(self, now_sec: int) -> tuple[int, dict[str, Any]] | None:
        usage_pct = await self._get_write_usage_pct(now_sec)
        if usage_pct >= 98.0:
            return 503, {
                "error": "daily_write_quota_protected",
                "retry_after_utc": "00:00Z",
                "message": "Queue write locally until 00:00 UTC reset.",
            }
        return None

    async def _is_moderated(self, target_type: str, target_id: str) -> bool:
        row = await self._query_one(
            "SELECT 1 AS blocked FROM moderation WHERE target_type = ? AND target_id = ?",
            [target_type, target_id],
        )
        return row is not None

    async def _check_rate_limit(self, handle: str, now_sec: int) -> bool:
        minute_bucket = now_sec // 60
        bucket_key = f"{handle}:{minute_bucket}"
        row = await self._query_one(
            "SELECT hits FROM rate_limits WHERE bucket_key = ?",
            [bucket_key],
        )
        if row and int(row["hits"]) >= RATE_LIMIT_PER_MIN:
            return False
        await self._run(
            """
            INSERT INTO rate_limits (bucket_key, hits, expires_at)
            VALUES (?, 1, ?)
            ON CONFLICT(bucket_key) DO UPDATE SET hits = hits + 1
            """,
            [bucket_key, (minute_bucket + 2) * 60],
        )
        return True

    def _validate_timestamp(self, ts: Any, now_sec: int) -> int | None:
        if not isinstance(ts, int):
            return None
        if abs(now_sec - ts) > SIGNATURE_WINDOW_SEC:
            return None
        return ts

    async def handle(
        self,
        method: str,
        url: str,
        body_bytes: bytes = b"",
    ) -> tuple[int, dict[str, str], dict[str, Any]]:
        parsed = urlparse(url)
        path = parsed.path.rstrip("/") or "/"
        qs = parse_qs(parsed.query)
        method = method.upper()

        if method == "OPTIONS":
            return 204, self._cors_headers(is_write=True), {}

        if path == "/v1/health" and method == "GET":
            ttl = await self._cache_ttl_for(self.default_cache_ttl)
            usage = await self._get_write_usage_pct(self.now_fn())
            return 200, self._headers(cache_ttl=30), {
                "status": "ok",
                "runtime": "cloudflare-python-worker",
                "cache_ttl_sec": ttl,
                "write_quota_used_pct": round(usage, 2),
            }

        if path == "/v1/comments":
            if method == "GET":
                return await self._get_comments(qs)
            if method == "POST":
                return await self._post_comment(body_bytes)

        if path == "/v1/likes" and method == "POST":
            return await self._post_like(body_bytes)

        if path == "/v1/users/register" and method == "POST":
            return await self._register_user(body_bytes)

        if path.startswith("/v1/users/") and method == "GET":
            handle = path.removeprefix("/v1/users/").strip()
            return await self._get_user(handle)

        if path == "/v1/stacks":
            if method == "GET":
                return await self._get_stacks(qs)
            if method == "POST":
                return await self._post_stack(body_bytes)

        if path == "/v1/clips":
            if method == "GET":
                return await self._get_clips(qs)
            if method == "POST":
                return await self._post_clip(body_bytes)

        return 404, self._headers(), {"error": "not_found"}

    def _cors_headers(self, *, is_write: bool = False) -> dict[str, str]:
        return {
            "Access-Control-Allow-Origin": "*" if not is_write else "https://komara.app",
            "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
            "Access-Control-Allow-Headers": "Content-Type",
            "Vary": "Origin",
        }

    def _headers(self, *, cache_ttl: int | None = None, is_write: bool = False) -> dict[str, str]:
        headers = {
            "Content-Type": "application/json; charset=utf-8",
            **self._cors_headers(is_write=is_write),
        }
        if cache_ttl is not None:
            headers["Cache-Control"] = f"public, max-age={cache_ttl}, s-maxage={cache_ttl}"
        else:
            headers["Cache-Control"] = "no-store"
        return headers

    def _parse_json(self, body_bytes: bytes) -> dict[str, Any] | None:
        if not body_bytes or len(body_bytes) > 32_768:
            return None
        try:
            obj = json.loads(body_bytes.decode("utf-8"))
            return obj if isinstance(obj, dict) else None
        except Exception:
            return None

    async def _get_comments(self, qs: dict[str, list[str]]) -> tuple[int, dict[str, str], dict[str, Any]]:
        work_key = (qs.get("work_key") or [""])[0].strip()
        if not WORK_KEY_RE.match(work_key):
            return 400, self._headers(), {"error": "invalid_work_key"}

        unit_raw = (qs.get("unit_num") or [None])[0]
        unit_num: float | None = None
        if unit_raw is not None and unit_raw != "":
            try:
                unit_num = float(unit_raw)
            except ValueError:
                return 400, self._headers(), {"error": "invalid_unit_num"}

        limit_raw = (qs.get("limit") or ["25"])[0]
        try:
            limit = max(1, min(MAX_LIMIT, int(limit_raw)))
        except ValueError:
            limit = MAX_LIMIT

        cursor = decode_cursor((qs.get("cursor") or [None])[0])

        # Indexed cursor query (uses idx_comments_thread or idx_comments_series, zero OFFSET)
        if unit_num is None:
            if cursor:
                sql = """
                    SELECT c.id, c.work_key, c.unit_num, c.author_handle, c.reply_to,
                           c.body, c.has_spoiler, c.author_progress, c.like_count, c.created_at
                    FROM comments c
                    WHERE c.work_key = ? AND c.unit_num IS NULL
                      AND (c.created_at < ? OR (c.created_at = ? AND c.id < ?))
                      AND NOT EXISTS (
                        SELECT 1 FROM moderation m
                        WHERE (m.target_type = 'handle' AND m.target_id = c.author_handle)
                           OR (m.target_type = 'comment' AND m.target_id = c.id)
                      )
                    ORDER BY c.created_at DESC, c.id DESC
                    LIMIT ?
                """
                params = [work_key, cursor[0], cursor[0], cursor[1], limit + 1]
            else:
                sql = """
                    SELECT c.id, c.work_key, c.unit_num, c.author_handle, c.reply_to,
                           c.body, c.has_spoiler, c.author_progress, c.like_count, c.created_at
                    FROM comments c
                    WHERE c.work_key = ? AND c.unit_num IS NULL
                      AND NOT EXISTS (
                        SELECT 1 FROM moderation m
                        WHERE (m.target_type = 'handle' AND m.target_id = c.author_handle)
                           OR (m.target_type = 'comment' AND m.target_id = c.id)
                      )
                    ORDER BY c.created_at DESC, c.id DESC
                    LIMIT ?
                """
                params = [work_key, limit + 1]
        else:
            if cursor:
                sql = """
                    SELECT c.id, c.work_key, c.unit_num, c.author_handle, c.reply_to,
                           c.body, c.has_spoiler, c.author_progress, c.like_count, c.created_at
                    FROM comments c
                    WHERE c.work_key = ? AND c.unit_num = ?
                      AND (c.created_at < ? OR (c.created_at = ? AND c.id < ?))
                      AND NOT EXISTS (
                        SELECT 1 FROM moderation m
                        WHERE (m.target_type = 'handle' AND m.target_id = c.author_handle)
                           OR (m.target_type = 'comment' AND m.target_id = c.id)
                      )
                    ORDER BY c.created_at DESC, c.id DESC
                    LIMIT ?
                """
                params = [work_key, unit_num, cursor[0], cursor[0], cursor[1], limit + 1]
            else:
                sql = """
                    SELECT c.id, c.work_key, c.unit_num, c.author_handle, c.reply_to,
                           c.body, c.has_spoiler, c.author_progress, c.like_count, c.created_at
                    FROM comments c
                    WHERE c.work_key = ? AND c.unit_num = ?
                      AND NOT EXISTS (
                        SELECT 1 FROM moderation m
                        WHERE (m.target_type = 'handle' AND m.target_id = c.author_handle)
                           OR (m.target_type = 'comment' AND m.target_id = c.id)
                      )
                    ORDER BY c.created_at DESC, c.id DESC
                    LIMIT ?
                """
                params = [work_key, unit_num, limit + 1]

        rows = await self._query_all(sql, params)
        has_more = len(rows) > limit
        items = rows[:limit]
        next_cursor = (
            encode_cursor(int(items[-1]["created_at"]), str(items[-1]["id"]))
            if has_more and items
            else None
        )
        ttl = await self._cache_ttl_for(60)
        return 200, self._headers(cache_ttl=ttl), {
            "items": items,
            "next_cursor": next_cursor,
            "shard": shard_index_for_work(work_key),
        }

    async def _post_comment(self, body_bytes: bytes) -> tuple[int, dict[str, str], dict[str, Any]]:
        now_sec = self.now_fn()
        quota_err = await self._check_write_quota(now_sec)
        if quota_err:
            return quota_err[0], self._headers(is_write=True), quota_err[1]

        data = self._parse_json(body_bytes)
        if not data:
            return 400, self._headers(is_write=True), {"error": "invalid_json"}

        handle = str(data.get("author_handle", "")).strip()
        work_key = str(data.get("work_key", "")).strip()
        body = str(data.get("body", "")).strip()
        signature = str(data.get("signature", "")).strip()
        ts = self._validate_timestamp(data.get("timestamp"), now_sec)
        unit_num = data.get("unit_num")
        reply_to = data.get("reply_to")
        has_spoiler = 1 if data.get("has_spoiler") else 0
        author_progress = data.get("author_progress")

        if not HANDLE_RE.match(handle):
            return 400, self._headers(is_write=True), {"error": "invalid_handle"}
        if not WORK_KEY_RE.match(work_key):
            return 400, self._headers(is_write=True), {"error": "invalid_work_key"}
        if not body or len(body) > MAX_COMMENT_BODY:
            return 400, self._headers(is_write=True), {"error": "invalid_body_length"}
        if ts is None:
            return 400, self._headers(is_write=True), {"error": "invalid_or_expired_timestamp"}
        if unit_num is not None:
            try:
                unit_num = float(unit_num)
            except (TypeError, ValueError):
                return 400, self._headers(is_write=True), {"error": "invalid_unit_num"}
        if author_progress is not None:
            try:
                author_progress = float(author_progress)
            except (TypeError, ValueError):
                return 400, self._headers(is_write=True), {"error": "invalid_author_progress"}

        if await self._is_moderated("handle", handle):
            return 403, self._headers(is_write=True), {"error": "handle_moderated"}

        user = await self._query_one(
            "SELECT pub_key FROM users WHERE handle = ?",
            [handle],
        )
        if not user:
            return 403, self._headers(is_write=True), {"error": "unknown_handle"}

        if not await self._check_rate_limit(handle, now_sec):
            return 429, self._headers(is_write=True), {"error": "rate_limit_exceeded"}

        payload = build_comment_payload(handle, work_key, unit_num, body, ts)
        if not await self.verify_signature(str(user["pub_key"]), payload, signature):
            return 403, self._headers(is_write=True), {"error": "invalid_signature"}

        comment_id = generate_ulid(now_sec * 1000)
        await self._run(
            """
            INSERT INTO comments
              (id, work_key, unit_num, author_handle, reply_to, body, has_spoiler,
               author_progress, like_count, signature, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?)
            """,
            [
                comment_id,
                work_key,
                unit_num,
                handle,
                str(reply_to) if reply_to else None,
                body,
                has_spoiler,
                author_progress,
                signature,
                now_sec,
            ],
        )
        await self._record_writes(now_sec, 2)
        return 201, self._headers(is_write=True), {
            "id": comment_id,
            "work_key": work_key,
            "unit_num": unit_num,
            "author_handle": handle,
            "created_at": now_sec,
        }

    async def _post_like(self, body_bytes: bytes) -> tuple[int, dict[str, str], dict[str, Any]]:
        now_sec = self.now_fn()
        quota_err = await self._check_write_quota(now_sec)
        if quota_err:
            return quota_err[0], self._headers(is_write=True), quota_err[1]

        data = self._parse_json(body_bytes)
        if not data:
            return 400, self._headers(is_write=True), {"error": "invalid_json"}

        handle = str(data.get("author_handle", "")).strip()
        target_id = str(data.get("target_id", "")).strip()
        target_kind = str(data.get("target_kind", "comment")).strip()
        signature = str(data.get("signature", "")).strip()
        ts = self._validate_timestamp(data.get("timestamp"), now_sec)

        if not HANDLE_RE.match(handle) or not target_id or ts is None:
            return 400, self._headers(is_write=True), {"error": "invalid_request"}
        if target_kind not in ("comment", "stack"):
            return 400, self._headers(is_write=True), {"error": "invalid_target_kind"}
        if await self._is_moderated("handle", handle):
            return 403, self._headers(is_write=True), {"error": "handle_moderated"}

        user = await self._query_one("SELECT pub_key FROM users WHERE handle = ?", [handle])
        if not user:
            return 403, self._headers(is_write=True), {"error": "unknown_handle"}

        payload = build_like_payload(handle, target_id, ts)
        if not await self.verify_signature(str(user["pub_key"]), payload, signature):
            return 403, self._headers(is_write=True), {"error": "invalid_signature"}

        existing = await self._query_one(
            "SELECT 1 AS liked FROM likes WHERE target_id = ? AND author_handle = ?",
            [target_id, handle],
        )
        table = "comments" if target_kind == "comment" else "stacks"
        if existing:
            stmts = [
                self.db.prepare("DELETE FROM likes WHERE target_id = ? AND author_handle = ?").bind(
                    target_id, handle
                ),
                self.db.prepare(
                    f"UPDATE {table} SET like_count = MAX(0, like_count - 1) WHERE id = ?"
                ).bind(target_id),
            ]
            liked = False
        else:
            stmts = [
                self.db.prepare(
                    "INSERT INTO likes (target_id, author_handle, signature, created_at) VALUES (?, ?, ?, ?)"
                ).bind(target_id, handle, signature, now_sec),
                self.db.prepare(
                    f"UPDATE {table} SET like_count = like_count + 1 WHERE id = ?"
                ).bind(target_id),
            ]
            liked = True

        await self.db.batch(stmts)
        await self._record_writes(now_sec, 2)
        return 200, self._headers(is_write=True), {
            "target_id": target_id,
            "liked": liked,
        }

    async def _register_user(self, body_bytes: bytes) -> tuple[int, dict[str, str], dict[str, Any]]:
        now_sec = self.now_fn()
        quota_err = await self._check_write_quota(now_sec)
        if quota_err:
            return quota_err[0], self._headers(is_write=True), quota_err[1]

        data = self._parse_json(body_bytes)
        if not data:
            return 400, self._headers(is_write=True), {"error": "invalid_json"}

        handle = str(data.get("handle", "")).strip()
        pub_key = str(data.get("pub_key", "")).strip()
        gist_id = str(data.get("gist_id", "")).strip()
        bio = str(data.get("bio", "")).strip()[:MAX_BIO]
        signature = str(data.get("signature", "")).strip()
        ts = self._validate_timestamp(data.get("timestamp"), now_sec)

        if not HANDLE_RE.match(handle):
            return 400, self._headers(is_write=True), {"error": "invalid_handle_format"}
        if not GIST_ID_RE.match(gist_id):
            return 400, self._headers(is_write=True), {"error": "invalid_gist_id"}
        if ts is None:
            return 400, self._headers(is_write=True), {"error": "invalid_or_expired_timestamp"}
        if await self._is_moderated("handle", handle) or await self._is_moderated("gist", gist_id):
            return 403, self._headers(is_write=True), {"error": "moderated"}

        payload = build_register_payload(handle, pub_key, gist_id, ts)
        if not await self.verify_signature(pub_key, payload, signature):
            return 403, self._headers(is_write=True), {"error": "invalid_signature"}

        # Confirm Gist exists and declares the same Ed25519 pub_key in komara_social_vault.json
        gist = await self.fetch_gist(gist_id)
        if not gist:
            return 403, self._headers(is_write=True), {"error": "gist_not_accessible"}

        files = gist.get("files") or {}
        vault_file = files.get("komara_social_vault.json")
        if not vault_file or "content" not in vault_file:
            return 403, self._headers(is_write=True), {"error": "vault_file_missing_in_gist"}

        try:
            vault = json.loads(vault_file["content"])
        except Exception:
            return 403, self._headers(is_write=True), {"error": "vault_json_corrupt"}

        if vault.get("pub_key") != pub_key or vault.get("handle") != handle:
            return 403, self._headers(is_write=True), {"error": "gist_pubkey_mismatch"}

        github_user = str((gist.get("owner") or {}).get("login") or "unknown")
        existing = await self._query_one(
            "SELECT handle FROM users WHERE handle = ? OR pub_key = ?",
            [handle, pub_key],
        )
        if existing:
            return 409, self._headers(is_write=True), {"error": "handle_or_key_already_registered"}

        await self._run(
            """
            INSERT INTO users (handle, pub_key, gist_id, github_user, bio, created_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            [handle, pub_key, gist_id, github_user, bio, now_sec],
        )
        await self._record_writes(now_sec, 1)
        return 201, self._headers(is_write=True), {
            "handle": handle,
            "gist_id": gist_id,
            "github_user": github_user,
            "created_at": now_sec,
        }

    async def _get_user(self, handle: str) -> tuple[int, dict[str, str], dict[str, Any]]:
        if not HANDLE_RE.match(handle):
            return 400, self._headers(), {"error": "invalid_handle"}
        if await self._is_moderated("handle", handle):
            return 404, self._headers(), {"error": "not_found"}

        user = await self._query_one(
            "SELECT handle, pub_key, gist_id, github_user, bio, created_at FROM users WHERE handle = ?",
            [handle],
        )
        if not user:
            return 404, self._headers(), {"error": "not_found"}

        stacks = await self._query_all(
            """
            SELECT id, title, description, items_json, like_count, created_at
            FROM stacks
            WHERE author_handle = ?
              AND NOT EXISTS (
                SELECT 1 FROM moderation m WHERE m.target_type = 'stack' AND m.target_id = stacks.id
              )
            ORDER BY created_at DESC
            LIMIT 10
            """,
            [handle],
        )
        count_row = await self._query_one(
            "SELECT COUNT(1) AS cnt FROM comments WHERE author_handle = ?",
            [handle],
        )
        ttl = await self._cache_ttl_for(120)
        return 200, self._headers(cache_ttl=ttl), {
            "user": user,
            "recent_stacks": stacks,
            "comment_count": int(count_row["cnt"]) if count_row else 0,
        }

    async def _get_stacks(self, qs: dict[str, list[str]]) -> tuple[int, dict[str, str], dict[str, Any]]:
        limit_raw = (qs.get("limit") or ["25"])[0]
        try:
            limit = max(1, min(MAX_LIMIT, int(limit_raw)))
        except ValueError:
            limit = MAX_LIMIT
        cursor = decode_cursor((qs.get("cursor") or [None])[0])

        if cursor:
            sql = """
                SELECT s.id, s.author_handle, s.title, s.description, s.items_json,
                       s.like_count, s.created_at
                FROM stacks s
                WHERE (s.created_at < ? OR (s.created_at = ? AND s.id < ?))
                  AND NOT EXISTS (
                    SELECT 1 FROM moderation m
                    WHERE (m.target_type = 'handle' AND m.target_id = s.author_handle)
                       OR (m.target_type = 'stack' AND m.target_id = s.id)
                  )
                ORDER BY s.created_at DESC, s.id DESC
                LIMIT ?
            """
            params = [cursor[0], cursor[0], cursor[1], limit + 1]
        else:
            sql = """
                SELECT s.id, s.author_handle, s.title, s.description, s.items_json,
                       s.like_count, s.created_at
                FROM stacks s
                WHERE NOT EXISTS (
                    SELECT 1 FROM moderation m
                    WHERE (m.target_type = 'handle' AND m.target_id = s.author_handle)
                       OR (m.target_type = 'stack' AND m.target_id = s.id)
                  )
                ORDER BY s.created_at DESC, s.id DESC
                LIMIT ?
            """
            params = [limit + 1]

        rows = await self._query_all(sql, params)
        has_more = len(rows) > limit
        items = rows[:limit]
        next_cursor = (
            encode_cursor(int(items[-1]["created_at"]), str(items[-1]["id"]))
            if has_more and items
            else None
        )
        ttl = await self._cache_ttl_for(60)
        return 200, self._headers(cache_ttl=ttl), {
            "items": items,
            "next_cursor": next_cursor,
        }

    async def _post_stack(self, body_bytes: bytes) -> tuple[int, dict[str, str], dict[str, Any]]:
        now_sec = self.now_fn()
        quota_err = await self._check_write_quota(now_sec)
        if quota_err:
            return quota_err[0], self._headers(is_write=True), quota_err[1]

        data = self._parse_json(body_bytes)
        if not data:
            return 400, self._headers(is_write=True), {"error": "invalid_json"}

        handle = str(data.get("author_handle", "")).strip()
        title = str(data.get("title", "")).strip()
        description = str(data.get("description", "")).strip()[:MAX_STACK_DESC]
        items = data.get("items")
        signature = str(data.get("signature", "")).strip()
        ts = self._validate_timestamp(data.get("timestamp"), now_sec)

        if not HANDLE_RE.match(handle):
            return 400, self._headers(is_write=True), {"error": "invalid_handle"}
        if not title or len(title) > MAX_STACK_TITLE:
            return 400, self._headers(is_write=True), {"error": "invalid_title"}
        if not isinstance(items, list) or not (1 <= len(items) <= MAX_STACK_ITEMS):
            return 400, self._headers(is_write=True), {"error": "invalid_items"}
        if ts is None:
            return 400, self._headers(is_write=True), {"error": "invalid_or_expired_timestamp"}

        sanitized_items = []
        for item in items:
            if not isinstance(item, dict):
                return 400, self._headers(is_write=True), {"error": "invalid_stack_item"}
            wk = str(item.get("work_key", "")).strip()
            note = str(item.get("note", "")).strip()[:200]
            if not WORK_KEY_RE.match(wk):
                return 400, self._headers(is_write=True), {"error": "invalid_stack_work_key"}
            sanitized_items.append({"work_key": wk, "note": note})

        items_json = json.dumps(sanitized_items, separators=(",", ":"))
        if await self._is_moderated("handle", handle):
            return 403, self._headers(is_write=True), {"error": "handle_moderated"}

        user = await self._query_one("SELECT pub_key FROM users WHERE handle = ?", [handle])
        if not user:
            return 403, self._headers(is_write=True), {"error": "unknown_handle"}
        if not await self._check_rate_limit(handle, now_sec):
            return 429, self._headers(is_write=True), {"error": "rate_limit_exceeded"}

        payload = build_stack_payload(handle, title, items_json, ts)
        if not await self.verify_signature(str(user["pub_key"]), payload, signature):
            return 403, self._headers(is_write=True), {"error": "invalid_signature"}

        stack_id = generate_ulid(now_sec * 1000)
        await self._run(
            """
            INSERT INTO stacks (id, author_handle, title, description, items_json, like_count, signature, created_at)
            VALUES (?, ?, ?, ?, ?, 0, ?, ?)
            """,
            [stack_id, handle, title, description, items_json, signature, now_sec],
        )
        await self._record_writes(now_sec, 2)
        return 201, self._headers(is_write=True), {
            "id": stack_id,
            "author_handle": handle,
            "title": title,
            "created_at": now_sec,
        }

    async def _get_clips(self, qs: dict[str, list[str]]) -> tuple[int, dict[str, str], dict[str, Any]]:
        limit_raw = (qs.get("limit") or ["25"])[0]
        try:
            limit = max(1, min(MAX_LIMIT, int(limit_raw)))
        except ValueError:
            limit = MAX_LIMIT
        cursor = decode_cursor((qs.get("cursor") or [None])[0])

        if cursor:
            sql = """
                SELECT c.id, c.work_key, c.author_handle, c.youtube_id, c.title, c.created_at
                FROM clips c
                WHERE (c.created_at < ? OR (c.created_at = ? AND c.id < ?))
                  AND NOT EXISTS (
                    SELECT 1 FROM moderation m
                    WHERE (m.target_type = 'handle' AND m.target_id = c.author_handle)
                       OR (m.target_type = 'clip' AND m.target_id = c.id)
                  )
                ORDER BY c.created_at DESC, c.id DESC
                LIMIT ?
            """
            params = [cursor[0], cursor[0], cursor[1], limit + 1]
        else:
            sql = """
                SELECT c.id, c.work_key, c.author_handle, c.youtube_id, c.title, c.created_at
                FROM clips c
                WHERE NOT EXISTS (
                    SELECT 1 FROM moderation m
                    WHERE (m.target_type = 'handle' AND m.target_id = c.author_handle)
                       OR (m.target_type = 'clip' AND m.target_id = c.id)
                  )
                ORDER BY c.created_at DESC, c.id DESC
                LIMIT ?
            """
            params = [limit + 1]

        rows = await self._query_all(sql, params)
        has_more = len(rows) > limit
        items = rows[:limit]
        next_cursor = (
            encode_cursor(int(items[-1]["created_at"]), str(items[-1]["id"]))
            if has_more and items
            else None
        )
        ttl = await self._cache_ttl_for(120)
        return 200, self._headers(cache_ttl=ttl), {
            "items": items,
            "next_cursor": next_cursor,
        }

    async def _post_clip(self, body_bytes: bytes) -> tuple[int, dict[str, str], dict[str, Any]]:
        now_sec = self.now_fn()
        quota_err = await self._check_write_quota(now_sec)
        if quota_err:
            return quota_err[0], self._headers(is_write=True), quota_err[1]

        data = self._parse_json(body_bytes)
        if not data:
            return 400, self._headers(is_write=True), {"error": "invalid_json"}

        handle = str(data.get("author_handle", "")).strip()
        work_key = str(data.get("work_key", "")).strip()
        youtube_id = str(data.get("youtube_id", "")).strip()
        title = str(data.get("title", "")).strip()
        signature = str(data.get("signature", "")).strip()
        ts = self._validate_timestamp(data.get("timestamp"), now_sec)

        if not HANDLE_RE.match(handle):
            return 400, self._headers(is_write=True), {"error": "invalid_handle"}
        if not WORK_KEY_RE.match(work_key):
            return 400, self._headers(is_write=True), {"error": "invalid_work_key"}
        if not YOUTUBE_ID_RE.match(youtube_id):
            return 400, self._headers(is_write=True), {"error": "invalid_youtube_id"}
        if not title or len(title) > MAX_CLIP_TITLE:
            return 400, self._headers(is_write=True), {"error": "invalid_title"}
        if ts is None:
            return 400, self._headers(is_write=True), {"error": "invalid_or_expired_timestamp"}
        if await self._is_moderated("handle", handle):
            return 403, self._headers(is_write=True), {"error": "handle_moderated"}

        user = await self._query_one("SELECT pub_key FROM users WHERE handle = ?", [handle])
        if not user:
            return 403, self._headers(is_write=True), {"error": "unknown_handle"}
        if not await self._check_rate_limit(handle, now_sec):
            return 429, self._headers(is_write=True), {"error": "rate_limit_exceeded"}

        payload = build_clip_payload(handle, work_key, youtube_id, ts)
        if not await self.verify_signature(str(user["pub_key"]), payload, signature):
            return 403, self._headers(is_write=True), {"error": "invalid_signature"}

        clip_id = generate_ulid(now_sec * 1000)
        await self._run(
            """
            INSERT INTO clips (id, work_key, author_handle, youtube_id, title, signature, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            [clip_id, work_key, handle, youtube_id, title, signature, now_sec],
        )
        await self._record_writes(now_sec, 2)
        return 201, self._headers(is_write=True), {
            "id": clip_id,
            "youtube_id": youtube_id,
            "created_at": now_sec,
        }


# Cloudflare Python Worker entrypoint (Workers Runtime GA)
try:
    from workers import Response, WorkerEntrypoint  # type: ignore
    from js import caches  # type: ignore

    class Default(WorkerEntrypoint):
        async def fetch(self, request):
            method = str(request.method).upper()
            cache = caches.default

            if method == "GET":
                cached = await cache.match(request)
                if cached is not None:
                    return cached

            body_bytes = b""
            if method == "POST":
                body_text = await request.text()
                body_bytes = body_text.encode("utf-8")

            router = KomaraRouter(
                self.env.DB,
                daily_write_quota=int(getattr(self.env, "DAILY_WRITE_QUOTA", "100000")),
                soft_write_pct=int(getattr(self.env, "SOFT_WRITE_THRESHOLD_PCT", "85")),
                default_cache_ttl=int(getattr(self.env, "DEFAULT_CACHE_TTL", "60")),
                degraded_cache_ttl=int(getattr(self.env, "DEGRADED_CACHE_TTL", "300")),
            )
            status, headers, payload = await router.handle(method, str(request.url), body_bytes)
            response = Response(
                "" if status == 204 else json.dumps(payload),
                status=status,
                headers=headers,
            )

            if method == "GET" and status == 200 and "s-maxage=" in headers.get("Cache-Control", ""):
                self.ctx.waitUntil(cache.put(request, response.clone()))

            return response
except ImportError:
    # Local Python unit-test execution outside Cloudflare Workers runtime
    pass
