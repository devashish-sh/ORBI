"""Built-in Wayland clipboard history watcher & provider (text + PNG images)."""

from __future__ import annotations

import asyncio
from datetime import datetime
import logging
from pathlib import Path
import shutil
import subprocess
import time

from db import StateDB
from fuzzy import fuzzy_score

logger = logging.getLogger("orbi.clipboard")


def _rel_time(ts: float) -> str:
    delta = max(0, int(datetime.now().timestamp() - ts))
    if delta < 60:
        return "just now"
    if delta < 3600:
        return f"{delta // 60}m ago"
    if delta < 86400:
        return f"{delta // 3600}h ago"
    return f"{delta // 86400}d ago"


def _human_bytes(n: int) -> str:
    if n < 1024:
        return f"{n} B"
    if n < 1024 * 1024:
        return f"{n / 1024:.1f} KB"
    return f"{n / (1024 * 1024):.1f} MB"


SENSITIVE_MIME_HINTS = (
    "x-kde-passwordmanagerhint",
    "application/x-password",
    "x-password",
)


class ClipboardProvider:
    def __init__(self, db: StateDB, config: dict) -> None:
        self.db = db
        self.config = config
        self._tasks: list[asyncio.Task] = []
        self._procs: list[asyncio.subprocess.Process] = []
        self.watcher_errors: dict[str, str] = {}
        self._max_rapid_failures: int = 5
        self._backoff_base: float = 0.5
        self._rapid_exit_threshold: float = 2.0

    async def start_watchers(self) -> None:
        if self._tasks:
            return
        if not self.config.get("clipboard_watch", False):
            return
        if not shutil.which("wl-paste"):
            self.watcher_errors["wl-paste"] = "wl-paste not found in PATH; clipboard watching disabled."
            logger.warning(self.watcher_errors["wl-paste"])
            return
        self.watcher_errors.clear()
        self._tasks.append(asyncio.create_task(self._watch_text()))
        self._tasks.append(asyncio.create_task(self._watch_image()))

    async def sync_watchers(self) -> None:
        if self.config.get("clipboard_watch", False):
            # Restart if all watcher tasks exited previously
            if self._tasks and all(t.done() for t in self._tasks):
                await self.stop_watchers()
            await self.start_watchers()
        else:
            self.watcher_errors.clear()
            await self.stop_watchers()

    async def stop_watchers(self) -> None:
        for p in list(self._procs):
            try:
                p.terminate()
            except ProcessLookupError:
                pass
        for t in list(self._tasks):
            t.cancel()
        if self._tasks:
            await asyncio.gather(*self._tasks, return_exceptions=True)
        self._procs.clear()
        self._tasks.clear()

    async def _communicate_or_kill(
        self, proc: asyncio.subprocess.Process, timeout: float
    ) -> tuple[bytes, bytes]:
        try:
            return await asyncio.wait_for(proc.communicate(), timeout=timeout)
        except asyncio.TimeoutError:
            try:
                proc.kill()
            except ProcessLookupError:
                pass
            try:
                await proc.wait()
            except Exception:
                pass
            raise

    async def _is_sensitive_clipboard(self) -> bool:
        """Check Wayland clipboard MIME types for password-manager hints.
        Fails CLOSED (returns True -> skip recording) whenever the check fails or times out."""
        try:
            p = await asyncio.create_subprocess_exec(
                "wl-paste", "--list-types",
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.DEVNULL,
            )
            out, _ = await self._communicate_or_kill(p, timeout=0.6)
            if p.returncode != 0 or not out:
                return True
            types_low = out.decode("utf-8", errors="ignore").lower()
            return any(hint in types_low for hint in SENSITIVE_MIME_HINTS)
        except Exception:
            return True

    async def _run_watcher_loop(
        self,
        kind: str,
        argv: list[str],
        on_event,
    ) -> None:
        rapid_failures = 0
        while True:
            started = time.monotonic()
            proc: asyncio.subprocess.Process | None = None
            rc: int | None = None
            try:
                proc = await asyncio.create_subprocess_exec(
                    *argv,
                    stdout=asyncio.subprocess.PIPE,
                    stderr=asyncio.subprocess.DEVNULL,
                )
                self._procs.append(proc)
                assert proc.stdout is not None
                while True:
                    line = await proc.stdout.readline()
                    if not line:
                        break
                    await on_event()
                rc = await proc.wait()
            except asyncio.CancelledError:
                if proc is not None and proc.returncode is None:
                    try:
                        proc.terminate()
                    except ProcessLookupError:
                        pass
                break
            except Exception as exc:
                logger.warning("Clipboard %s watcher error: %s", kind, exc)
                rc = -1
            finally:
                if proc is not None and proc in self._procs:
                    self._procs.remove(proc)

            elapsed = time.monotonic() - started
            if elapsed >= self._rapid_exit_threshold:
                rapid_failures = 0
                await asyncio.sleep(self._backoff_base)
            else:
                rapid_failures += 1
                if rapid_failures >= self._max_rapid_failures:
                    msg = (
                        f"Clipboard {kind} watcher stopped after {rapid_failures} rapid exits "
                        f"(code {rc}). Check wl-clipboard / Wayland session."
                    )
                    self.watcher_errors[kind] = msg
                    logger.warning(msg)
                    break
                delay = self._backoff_base * (2 ** (rapid_failures - 1))
                await asyncio.sleep(delay)

    async def _watch_text(self) -> None:
        # Runs a tiny helper loop triggered by wl-paste --watch whenever clipboard changes
        sentinel = "__ORBI_CLIP_EVENT__\n"
        await self._run_watcher_loop(
            "text",
            ["wl-paste", "--type", "text", "--watch", "printf", sentinel],
            self._capture_current_text,
        )

    async def _watch_image(self) -> None:
        sentinel = "__ORBI_IMG_EVENT__\n"
        await self._run_watcher_loop(
            "image",
            ["wl-paste", "--type", "image/png", "--watch", "printf", sentinel],
            self._capture_current_image,
        )

    async def _capture_current_text(self) -> None:
        if not self.config.get("clipboard_watch", False):
            return
        if await self._is_sensitive_clipboard():
            return
        try:
            p = await asyncio.create_subprocess_exec(
                "wl-paste", "--no-newline", "--type", "text",
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.DEVNULL,
            )
            out, _ = await self._communicate_or_kill(p, timeout=1.5)
            if p.returncode == 0 and out:
                text = out.decode("utf-8", errors="replace")
                self.db.add_clipboard_text(text)
        except Exception:
            pass

    async def _capture_current_image(self) -> None:
        if not self.config.get("clipboard_watch", False):
            return
        if await self._is_sensitive_clipboard():
            return
        try:
            p = await asyncio.create_subprocess_exec(
                "wl-paste", "--type", "image/png",
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.DEVNULL,
            )
            out, _ = await self._communicate_or_kill(p, timeout=2.5)
            if p.returncode == 0 and out and out.startswith(b"\x89PNG"):
                self.db.add_clipboard_image(out, "image/png")
        except Exception:
            pass

    def search(self, query: str, limit: int = 30) -> list[dict]:
        rows = self.db.list_clipboard(limit=120)
        q = query.strip()
        results: list[dict] = []

        # Quick clear action if typing "clear" or when list non-empty at bottom
        for row in rows:
            hay = row["text"] if row["kind"] == "text" else row["preview"]
            if q:
                sc = fuzzy_score(q, hay)
                if sc <= 0.0:
                    continue
            else:
                sc = 1.0
            results.append((sc, row))

        if q:
            results.sort(key=lambda x: (-int(x[1]["pinned"]), -x[0], -x[1]["created_at"]))

        out = [self._to_result(r) for _, r in results[:limit]]
        if not self.config.get("clipboard_watch", False) and not q:
            out.insert(
                0,
                {
                    "id": "clip:paused",
                    "provider": "clipboard",
                    "title": "Clipboard monitoring is paused (opt-in)",
                    "subtitle": "Enable 'Clipboard History Monitoring' in Settings to record new copies",
                    "badge": "PAUSED",
                    "icon_path": "",
                    "glyph": "󰏤",
                    "preview": {
                        "type": "text",
                        "title": "Clipboard Monitoring Paused",
                        "subtitle": "Privacy protection active",
                        "body": "ORBI will not record new clipboard entries until you enable Clipboard History Monitoring in Settings.",
                        "meta": [["Status", "Paused (opt-in)"]],
                        "actions": [],
                    },
                },
            )
        elif self.watcher_errors and not q:
            err_msg = next(iter(self.watcher_errors.values()))
            out.insert(
                0,
                {
                    "id": "clip:error",
                    "provider": "clipboard",
                    "title": "Clipboard watcher stopped",
                    "subtitle": err_msg,
                    "badge": "WARNING",
                    "icon_path": "",
                    "glyph": "󰀪",
                    "preview": {
                        "type": "text",
                        "title": "Clipboard Watcher Stopped",
                        "subtitle": "Repeated wl-paste exits detected",
                        "body": "\n".join(self.watcher_errors.values()),
                        "meta": [["Status", "Stopped after retries"]],
                        "actions": [],
                    },
                },
            )
        if rows and (not q or fuzzy_score(q, "clear clipboard history") > 0):
            out.append(
                {
                    "id": "clip:clear",
                    "provider": "clipboard",
                    "title": "Clear Unpinned Clipboard History",
                    "subtitle": "Keeps pinned items intact · Shift+Enter clears everything",
                    "badge": "ACTION",
                    "icon_path": "",
                    "glyph": "󰃢",
                    "preview": {
                        "type": "text",
                        "title": "Clear Clipboard History",
                        "subtitle": f"{len(rows)} items stored",
                        "body": "Press Enter to wipe all unpinned clipboard entries, or Shift+Enter to wipe pinned entries too.",
                        "meta": [["Stored Items", str(len(rows))]],
                        "actions": [
                            {"id": "copy", "label": "Clear Unpinned", "hint": "↵"},
                            {"id": "alt", "label": "Clear All", "hint": "Shift+↵"},
                        ],
                    },
                }
            )
        return out

    def _to_result(self, row: dict) -> dict:
        is_img = row["kind"] == "image"
        pinned = bool(row["pinned"])
        when = _rel_time(row["created_at"])
        size_s = _human_bytes(row["size_bytes"])
        badge = "PINNED" if pinned else ("IMAGE" if is_img else when)

        if is_img:
            return {
                "id": f"clip:{row['id']}",
                "provider": "clipboard",
                "title": row["preview"],
                "subtitle": f"Copied {when} · {size_s}",
                "badge": badge,
                "icon_path": row["image_path"] if Path(row["image_path"]).is_file() else "",
                "glyph": "󰋩",
                "preview": {
                    "type": "image",
                    "title": "Clipboard Image",
                    "subtitle": f"{row['mime']} · {size_s} · {when}",
                    "image_path": row["image_path"],
                    "body": "",
                    "meta": [
                        ["Type", row["mime"]],
                        ["Size", size_s],
                        ["Copied", when],
                        ["Pinned", "Yes" if pinned else "No"],
                    ],
                    "actions": [
                        {"id": "copy", "label": "Copy to Clipboard", "hint": "↵"},
                        {"id": "pin", "label": "Unpin" if pinned else "Pin", "hint": "Shift+↵"},
                        {"id": "delete", "label": "Delete", "hint": "Del"},
                    ],
                },
            }

        lines = row["text"].splitlines()
        return {
            "id": f"clip:{row['id']}",
            "provider": "clipboard",
            "title": row["preview"] or "(empty)",
            "subtitle": f"{len(row['text'])} chars · {len(lines)} line{'s' if len(lines) != 1 else ''} · {when}",
            "badge": badge,
            "icon_path": "",
            "glyph": "󰐃" if pinned else "󰅌",
            "preview": {
                "type": "text",
                "title": "Clipboard Text",
                "subtitle": f"{size_s} · {len(lines)} lines · {when}",
                "body": row["text"][:4000],
                "meta": [
                    ["Characters", str(len(row["text"]))],
                    ["Lines", str(len(lines))],
                    ["Copied", when],
                    ["Pinned", "Yes" if pinned else "No"],
                ],
                "actions": [
                    {"id": "copy", "label": "Copy to Clipboard", "hint": "↵"},
                    {"id": "pin", "label": "Unpin" if pinned else "Pin", "hint": "Shift+↵"},
                    {"id": "delete", "label": "Delete", "hint": "Del"},
                ],
            },
        }

    def execute(self, item_id: str, action: str = "copy") -> dict:
        if action not in ("default", "copy", "pin", "alt", "delete"):
            return {"ok": False, "close": False, "error": f"Unsupported clipboard action: {action}"}
        if item_id in ("clip:paused", "clip:error"):
            return {"ok": True, "close": False}
        if item_id == "clip:clear":
            if action == "delete":
                return {"ok": False, "close": False}
            self.db.clear_clipboard(keep_pinned=(action != "alt"))
            return {"ok": True, "close": False, "refresh": True, "toast": "Clipboard history cleared"}

        try:
            cid = int(item_id.split(":", 1)[1])
        except (ValueError, IndexError):
            return {"ok": False, "error": "Invalid clipboard id"}

        if action == "delete":
            self.db.delete_clipboard(cid)
            return {"ok": True, "close": False, "refresh": True, "toast": "Deleted clipboard item"}

        if action in ("pin", "alt"):
            pinned = self.db.toggle_pin_clipboard(cid)
            return {"ok": True, "close": False, "refresh": True, "toast": "Pinned" if pinned else "Unpinned"}

        item = self.db.get_clipboard_item(cid)
        if not item:
            return {"ok": False, "error": "Item not found"}

        if item["kind"] == "image":
            img = Path(item["image_path"])
            if not img.is_file():
                return {"ok": False, "error": "Cached image missing"}
            try:
                p = subprocess.Popen(
                    ["wl-copy", "--type", item["mime"]],
                    stdin=subprocess.PIPE,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    start_new_session=True,
                )
                assert p.stdin is not None
                p.stdin.write(img.read_bytes())
                p.stdin.close()
                return {"ok": True, "close": True, "toast": "Image copied to clipboard"}
            except Exception as exc:
                return {"ok": False, "error": str(exc)}
        else:
            try:
                p = subprocess.Popen(
                    ["wl-copy"],
                    stdin=subprocess.PIPE,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    start_new_session=True,
                )
                assert p.stdin is not None
                p.stdin.write(item["text"].encode("utf-8"))
                p.stdin.close()
                return {"ok": True, "close": True, "toast": "Copied to clipboard"}
            except Exception as exc:
                return {"ok": False, "error": str(exc)}
