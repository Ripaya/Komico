"""Unit & SQLite EXPLAIN QUERY PLAN verification tests for Komara Python Edge Worker."""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import pathlib
import sqlite3
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "src"))

from entry import (  # noqa: E402
    KomaraRouter,
    build_clip_payload,
    build_comment_payload,
    build_like_payload,
    build_register_payload,
    build_stack_payload,
)

SCHEMA_PATH = pathlib.Path(__file__).resolve().parents[1] / "schema.sql"


class _FakeD1Statement:
    def __init__(self, conn: sqlite3.Connection, sql: str) -> None:
        self.conn = conn
        self.sql = sql
        self.params: tuple = ()

    def bind(self, *params):
        self.params = params
        return self

    async def all(self):
        cur = self.conn.execute(self.sql, self.params)
        cols = [d[0] for d in cur.description] if cur.description else []
        rows = [dict(zip(cols, r)) for r in cur.fetchall()]
        return {"results": rows}

    async def run(self):
        self.conn.execute(self.sql, self.params)
        self.conn.commit()


class FakeD1:
    def __init__(self) -> None:
        self.conn = sqlite3.connect(":memory:")
        self.conn.executescript(SCHEMA_PATH.read_text(encoding="utf-8"))

    def prepare(self, sql: str) -> _FakeD1Statement:
        return _FakeD1Statement(self.conn, sql)

    async def batch(self, stmts: list[_FakeD1Statement]) -> None:
        with self.conn:
            for s in stmts:
                self.conn.execute(s.sql, s.params)


def _mock_sign(secret: bytes, payload: bytes) -> str:
    return base64.b64encode(hmac.new(secret, payload, hashlib.sha256).digest()).decode("ascii")


async def _mock_verify(pub_key_b64: str, payload: bytes, sig_b64: str) -> bool:
    expected = _mock_sign(base64.b64decode(pub_key_b64), payload)
    return hmac.compare_digest(expected, sig_b64)


class KomaraEdgeWorkerTest(unittest.IsolatedAsyncioTestCase):
    def setUp(self) -> None:
        self.db = FakeD1()
        self.now = 1_760_000_000
        self.secret = b"k" * 32
        self.pub_b64 = base64.b64encode(self.secret).decode("ascii")
        self.gist_id = "a1b2c3d4e5f60718293a4b5c6d7e8f90"

        async def fake_gist(gist_id: str):
            if gist_id != self.gist_id:
                return None
            return {
                "owner": {"login": "komara_reader"},
                "files": {
                    "komara_social_vault.json": {
                        "content": json.dumps({"handle": "koma_fan", "pub_key": self.pub_b64})
                    }
                },
            }

        self.router = KomaraRouter(
            self.db,
            verify_signature=_mock_verify,
            fetch_gist=fake_gist,
            now_fn=lambda: self.now,
        )

    async def _register_default_user(self) -> None:
        payload = build_register_payload("koma_fan", self.pub_b64, self.gist_id, self.now)
        body = json.dumps(
            {
                "handle": "koma_fan",
                "pub_key": self.pub_b64,
                "gist_id": self.gist_id,
                "bio": "Panel connoisseur",
                "timestamp": self.now,
                "signature": _mock_sign(self.secret, payload),
            }
        ).encode("utf-8")
        status, _, data = await self.router.handle("POST", "https://edge.komara.app/v1/users/register", body)
        self.assertEqual(status, 201, data)

    async def test_register_comment_forged_signature_and_likes(self) -> None:
        await self._register_default_user()

        # Forged signature must return HTTP 403
        bad_body = json.dumps(
            {
                "author_handle": "koma_fan",
                "work_key": "al:105398",
                "unit_num": 142,
                "body": "Forged attempt",
                "timestamp": self.now,
                "signature": base64.b64encode(b"bad" * 20).decode("ascii"),
            }
        ).encode("utf-8")
        status, _, _ = await self.router.handle("POST", "https://edge.komara.app/v1/comments", bad_body)
        self.assertEqual(status, 403)

        # Valid signed comment succeeds
        sig = _mock_sign(
            self.secret,
            build_comment_payload("koma_fan", "al:105398", 142, "Peak chapter panel work!", self.now),
        )
        good_body = json.dumps(
            {
                "author_handle": "koma_fan",
                "work_key": "al:105398",
                "unit_num": 142,
                "body": "Peak chapter panel work!",
                "has_spoiler": True,
                "author_progress": 142,
                "timestamp": self.now,
                "signature": sig,
            }
        ).encode("utf-8")
        status, _, created = await self.router.handle("POST", "https://edge.komara.app/v1/comments", good_body)
        self.assertEqual(status, 201)

        # GET comments returns cached response with item
        status, headers, fetched = await self.router.handle(
            "GET", "https://edge.komara.app/v1/comments?work_key=al:105398&unit_num=142&limit=25"
        )
        self.assertEqual(status, 200)
        self.assertIn("s-maxage=60", headers["Cache-Control"])
        self.assertEqual(len(fetched["items"]), 1)

        # Idempotent like toggle
        like_sig = _mock_sign(self.secret, build_like_payload("koma_fan", created["id"], self.now))
        like_req = json.dumps(
            {
                "author_handle": "koma_fan",
                "target_id": created["id"],
                "target_kind": "comment",
                "timestamp": self.now,
                "signature": like_sig,
            }
        ).encode("utf-8")
        st1, _, d1 = await self.router.handle("POST", "https://edge.komara.app/v1/likes", like_req)
        self.assertEqual(st1, 200)
        self.assertTrue(d1["liked"])

        st2, _, d2 = await self.router.handle("POST", "https://edge.komara.app/v1/likes", like_req)
        self.assertEqual(st2, 200)
        self.assertFalse(d2["liked"])

    async def test_clips_youtube_id_validation_and_stacks(self) -> None:
        await self._register_default_user()

        # Invalid YouTube ID rejected
        bad_clip = json.dumps(
            {
                "author_handle": "koma_fan",
                "work_key": "al:105398",
                "youtube_id": "https://evil.example/watch?v=123",
                "title": "Bad",
                "timestamp": self.now,
                "signature": "x",
            }
        ).encode("utf-8")
        st, _, _ = await self.router.handle("POST", "https://edge.komara.app/v1/clips", bad_clip)
        self.assertEqual(st, 400)

        # Valid 11-char YouTube ID accepted
        clip_sig = _mock_sign(
            self.secret, build_clip_payload("koma_fan", "al:105398", "dQw4w9WgXcQ", self.now)
        )
        good_clip = json.dumps(
            {
                "author_handle": "koma_fan",
                "work_key": "al:105398",
                "youtube_id": "dQw4w9WgXcQ",
                "title": "Official PV Trailer",
                "timestamp": self.now,
                "signature": clip_sig,
            }
        ).encode("utf-8")
        st, _, _ = await self.router.handle("POST", "https://edge.komara.app/v1/clips", good_clip)
        self.assertEqual(st, 201)

        # Stack publish & fetch
        items = [{"work_key": "al:105398", "note": "Unmatched pacing"}]
        items_json = json.dumps(items, separators=(",", ":"))
        stack_sig = _mock_sign(
            self.secret, build_stack_payload("koma_fan", "Dark Fantasy Essentials", items_json, self.now)
        )
        stack_body = json.dumps(
            {
                "author_handle": "koma_fan",
                "title": "Dark Fantasy Essentials",
                "description": "Zero filler picks.",
                "items": items,
                "timestamp": self.now,
                "signature": stack_sig,
            }
        ).encode("utf-8")
        st, _, _ = await self.router.handle("POST", "https://edge.komara.app/v1/stacks", stack_body)
        self.assertEqual(st, 201)

    def test_explain_query_plan_uses_indexes_zero_table_scans(self) -> None:
        queries = [
            (
                "SELECT id FROM comments WHERE work_key = ? AND unit_num = ? ORDER BY created_at DESC, id DESC LIMIT 25",
                ("al:105398", 142.0),
                "idx_comments_thread",
            ),
            (
                "SELECT id FROM comments WHERE work_key = ? AND unit_num IS NULL ORDER BY created_at DESC, id DESC LIMIT 25",
                ("al:105398",),
                "idx_comments_thread",
            ),
            (
                "SELECT id FROM stacks ORDER BY created_at DESC, id DESC LIMIT 25",
                (),
                "idx_stacks_recent",
            ),
            (
                "SELECT id FROM clips ORDER BY created_at DESC, id DESC LIMIT 25",
                (),
                "idx_clips_recent",
            ),
        ]
        for sql, params, expected_index in queries:
            plan = self.db.conn.execute(f"EXPLAIN QUERY PLAN {sql}", params).fetchall()
            plan_text = " ".join(str(row) for row in plan)
            self.assertIn(expected_index, plan_text, f"Missing index {expected_index}: {plan_text}")
            self.assertNotIn("USE TEMP B-TREE", plan_text)
            self.assertIn("INDEX", plan_text)

    async def test_moderation_and_write_quota_degraded_ttl(self) -> None:
        await self._register_default_user()
        # Simulate 90% of daily write quota used -> edge cache TTL auto-extends to 300s
        self.db.conn.execute(
            "INSERT INTO daily_quota_counters (utc_day, write_rows) VALUES (?, ?) "
            "ON CONFLICT(utc_day) DO UPDATE SET write_rows = excluded.write_rows",
            ("2025-10-09", 90000),
        )
        self.db.conn.commit()
        status, headers, _ = await self.router.handle(
            "GET", "https://edge.komara.app/v1/comments?work_key=al:105398&limit=25"
        )
        self.assertEqual(status, 200)
        self.assertIn("s-maxage=300", headers["Cache-Control"])

        # Moderated handle is blocked from posting
        self.db.conn.execute(
            "INSERT INTO moderation (target_type, target_id, reason, created_at) VALUES (?, ?, ?, ?)",
            ("handle", "koma_fan", "spam", self.now),
        )
        self.db.conn.commit()
        body = json.dumps(
            {
                "author_handle": "koma_fan",
                "work_key": "al:105398",
                "body": "blocked",
                "timestamp": self.now,
                "signature": "unused",
            }
        ).encode("utf-8")
        st, _, _ = await self.router.handle("POST", "https://edge.komara.app/v1/comments", body)
        self.assertEqual(st, 403)


if __name__ == "__main__":
    unittest.main()
