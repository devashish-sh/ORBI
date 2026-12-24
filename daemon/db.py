"""SQLite persistence for ORBI: frecency ranking & clipboard history."""

from __future__ import annotations

import hashlib
import math
import os
from pathlib import Path
import sqlite3
import time


def _chmod_safe(path: Path, mode: int) -> None:
    try:
        if path.exists() and not path.is_symlink():
            os.chmod(path, mode)
    except OSError:
        pass


class StateDB:
    def __init__(
        self,
        data_dir: Path,
        cache_dir: Path,
        max_clipboard: int = 200,
        clipboard_ttl_days: int = 0,
    ) -> None:
        self.data_dir = data_dir
        self.cache_dir = cache_dir
        self.clip_img_dir = cache_dir / "clipboard"
        self.max_clipboard = max(1, int(max_clipboard))
        self.clipboard_ttl_days = max(0, int(clipboard_ttl_days))

        self.data_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
        self.cache_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
        self.clip_img_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
        _chmod_safe(self.data_dir, 0o700)
        _chmod_safe(self.cache_dir, 0o700)
        _chmod_safe(self.clip_img_dir, 0o700)

        self.db_path = self.data_dir / "state.db"
        self.conn = sqlite3.connect(str(self.db_path), check_same_thread=False)
        self.conn.row_factory = sqlite3.Row
        self.conn.execute("PRAGMA journal_mode=WAL")
        self.conn.execute("PRAGMA synchronous=NORMAL")
        self._init_schema()
        self._harden_db_files()
        self.prune_expired_clipboard()

    def _harden_db_files(self) -> None:
        for suffix in ("", "-wal", "-shm"):
            _chmod_safe(Path(f"{self.db_path}{suffix}"), 0o600)

    def _init_schema(self) -> None:
        self.conn.executescript(
            """
            CREATE TABLE IF NOT EXISTS frecency (
                item_key  TEXT PRIMARY KEY,
                count     INTEGER NOT NULL DEFAULT 0,
                last_used REAL NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS clipboard (
                id         INTEGER PRIMARY KEY AUTOINCREMENT,
                kind       TEXT NOT NULL,          -- 'text' or 'image'
                text       TEXT NOT NULL DEFAULT '',
                image_path TEXT NOT NULL DEFAULT '',
                preview    TEXT NOT NULL DEFAULT '',
                mime       TEXT NOT NULL DEFAULT 'text/plain',
                sha256     TEXT NOT NULL UNIQUE,
                pinned     INTEGER NOT NULL DEFAULT 0,
                size_bytes INTEGER NOT NULL DEFAULT 0,
                created_at REAL NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_clipboard_order
                ON clipboard (pinned DESC, created_at DESC);

            CREATE TABLE IF NOT EXISTS favorites (
                item_key   TEXT PRIMARY KEY,
                created_at REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS hidden_apps (
                item_key   TEXT PRIMARY KEY,
                created_at REAL NOT NULL
            );
            """
        )
        self.conn.commit()

    # ---------- Hidden Apps ----------
    def get_hidden(self) -> set[str]:
        return {r["item_key"] for r in self.conn.execute("SELECT item_key FROM hidden_apps")}

    def hide_app(self, item_key: str) -> None:
        self.conn.execute(
            "INSERT OR IGNORE INTO hidden_apps (item_key, created_at) VALUES (?, ?)",
            (item_key, time.time()),
        )
        self.conn.commit()

    def unhide_app(self, item_key: str) -> None:
        self.conn.execute("DELETE FROM hidden_apps WHERE item_key = ?", (item_key,))
        self.conn.commit()

    def unhide_all(self) -> None:
        self.conn.execute("DELETE FROM hidden_apps")
        self.conn.commit()

    # ---------- Favorites ----------
    def get_favorites(self) -> set[str]:
        return {r["item_key"] for r in self.conn.execute("SELECT item_key FROM favorites")}

    def toggle_favorite(self, item_key: str) -> bool:
        row = self.conn.execute("SELECT 1 FROM favorites WHERE item_key = ?", (item_key,)).fetchone()
        if row:
            self.conn.execute("DELETE FROM favorites WHERE item_key = ?", (item_key,))
            self.conn.commit()
            return False
        self.conn.execute(
            "INSERT INTO favorites (item_key, created_at) VALUES (?, ?)",
            (item_key, time.time()),
        )
        self.conn.commit()
        return True

    # ---------- Frecency ----------
    def record_use(self, item_key: str) -> None:
        now = time.time()
        self.conn.execute(
            """
            INSERT INTO frecency (item_key, count, last_used)
            VALUES (?, 1, ?)
            ON CONFLICT(item_key) DO UPDATE SET
                count = count + 1,
                last_used = excluded.last_used
            """,
            (item_key, now),
        )
        self.conn.commit()

    def get_frecency_map(self) -> dict[str, float]:
        now = time.time()
        out: dict[str, float] = {}
        for row in self.conn.execute("SELECT item_key, count, last_used FROM frecency"):
            age_hours = max(0.0, (now - row["last_used"]) / 3600.0)
            # Half-life of ~7 days for recency combined with log usage count
            decay = math.exp(-age_hours / 168.0)
            out[row["item_key"]] = (1.0 + math.log1p(row["count"])) * (0.4 + 0.6 * decay) * 35.0
        return out

    # ---------- Clipboard ----------
    def add_clipboard_text(self, text: str, mime: str = "text/plain") -> int | None:
        if not text or not text.strip():
            return None
        raw = text.encode("utf-8", errors="replace")
        # Skip massive accidental copies (> 2 MB text)
        if len(raw) > 2 * 1024 * 1024:
            return None
        digest = hashlib.sha256(b"text:" + raw).hexdigest()
        first_line = " ".join(text.strip().splitlines()[:2]).strip()
        preview = first_line[:140]
        now = time.time()
        cur = self.conn.execute(
            """
            INSERT INTO clipboard (kind, text, image_path, preview, mime, sha256, pinned, size_bytes, created_at)
            VALUES ('text', ?, '', ?, ?, ?, 0, ?, ?)
            ON CONFLICT(sha256) DO UPDATE SET
                created_at = excluded.created_at
            """,
            (text, preview, mime, digest, len(raw), now),
        )
        self.conn.commit()
        self._prune_clipboard()
        return cur.lastrowid

    def add_clipboard_image(self, png_bytes: bytes, mime: str = "image/png", label: str = "") -> int | None:
        if not png_bytes or len(png_bytes) > 25 * 1024 * 1024:
            return None
        digest = hashlib.sha256(b"img:" + png_bytes).hexdigest()
        ext = "png" if "png" in mime else ("jpg" if "jpeg" in mime or "jpg" in mime else "webp")
        img_path = self.clip_img_dir / f"{digest[:16]}.{ext}"
        if not img_path.exists():
            tmp = img_path.with_suffix(".tmp")
            tmp.write_bytes(png_bytes)
            _chmod_safe(tmp, 0o600)
            os.replace(tmp, img_path)
        _chmod_safe(img_path, 0o600)
        kb = len(png_bytes) / 1024.0
        size_str = f"{kb / 1024:.1f} MB" if kb >= 1024 else f"{kb:.0f} KB"
        preview = label or f"Image ({ext.upper()} · {size_str})"
        now = time.time()
        cur = self.conn.execute(
            """
            INSERT INTO clipboard (kind, text, image_path, preview, mime, sha256, pinned, size_bytes, created_at)
            VALUES ('image', '', ?, ?, ?, ?, 0, ?, ?)
            ON CONFLICT(sha256) DO UPDATE SET
                created_at = excluded.created_at,
                image_path = excluded.image_path
            """,
            (str(img_path), preview, mime, digest, len(png_bytes), now),
        )
        self.conn.commit()
        self._prune_clipboard()
        return cur.lastrowid

    def list_clipboard(self, limit: int = 80) -> list[dict]:
        self.prune_expired_clipboard()
        rows = self.conn.execute(
            """
            SELECT id, kind, text, image_path, preview, mime, pinned, size_bytes, created_at
            FROM clipboard
            ORDER BY pinned DESC, created_at DESC
            LIMIT ?
            """,
            (limit,),
        ).fetchall()
        return [dict(r) for r in rows]

    def get_clipboard_item(self, item_id: int) -> dict | None:
        row = self.conn.execute(
            "SELECT id, kind, text, image_path, preview, mime, pinned, size_bytes, created_at FROM clipboard WHERE id = ?",
            (item_id,),
        ).fetchone()
        return dict(row) if row else None

    def toggle_pin_clipboard(self, item_id: int) -> bool:
        row = self.conn.execute("SELECT pinned FROM clipboard WHERE id = ?", (item_id,)).fetchone()
        if not row:
            return False
        new_val = 0 if row["pinned"] else 1
        self.conn.execute("UPDATE clipboard SET pinned = ? WHERE id = ?", (new_val, item_id))
        self.conn.commit()
        return bool(new_val)

    def delete_clipboard(self, item_id: int) -> None:
        row = self.conn.execute("SELECT image_path FROM clipboard WHERE id = ?", (item_id,)).fetchone()
        if row and row["image_path"]:
            try:
                Path(row["image_path"]).unlink(missing_ok=True)
            except OSError:
                pass
        self.conn.execute("DELETE FROM clipboard WHERE id = ?", (item_id,))
        self.conn.commit()

    def clear_clipboard(self, keep_pinned: bool = True) -> None:
        where = "WHERE pinned = 0" if keep_pinned else ""
        for row in self.conn.execute(f"SELECT image_path FROM clipboard {where}"):
            if row["image_path"]:
                try:
                    Path(row["image_path"]).unlink(missing_ok=True)
                except OSError:
                    pass
        self.conn.execute(f"DELETE FROM clipboard {where}")
        self.conn.commit()

    def prune_expired_clipboard(self) -> int:
        """Delete unpinned clipboard items older than clipboard_ttl_days (if > 0)."""
        if self.clipboard_ttl_days <= 0:
            return 0
        cutoff = time.time() - (self.clipboard_ttl_days * 86400.0)
        rows = self.conn.execute(
            "SELECT id, image_path FROM clipboard WHERE pinned = 0 AND created_at < ?",
            (cutoff,),
        ).fetchall()
        if not rows:
            return 0
        ids = []
        for r in rows:
            ids.append((r["id"],))
            if r["image_path"]:
                try:
                    Path(r["image_path"]).unlink(missing_ok=True)
                except OSError:
                    pass
        self.conn.executemany("DELETE FROM clipboard WHERE id = ?", ids)
        self.conn.commit()
        return len(ids)

    def _prune_clipboard(self) -> None:
        self.prune_expired_clipboard()
        rows = self.conn.execute(
            """
            SELECT id, image_path FROM clipboard
            WHERE pinned = 0
            ORDER BY created_at DESC
            LIMIT -1 OFFSET ?
            """,
            (self.max_clipboard,),
        ).fetchall()
        if not rows:
            return
        ids = []
        for r in rows:
            ids.append((r["id"],))
            if r["image_path"]:
                try:
                    Path(r["image_path"]).unlink(missing_ok=True)
                except OSError:
                    pass
        self.conn.executemany("DELETE FROM clipboard WHERE id = ?", ids)
        self.conn.commit()
