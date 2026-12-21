#!/usr/bin/env python3
"""ORBI resident asyncio Unix-socket daemon.

Manages:
  - Pre-indexed XDG apps, icon theme cache, SQLite frecency & clipboard history
  - Real-time Wayland clipboard watcher (text + PNG images)
  - Bidirectional JSON-lines Unix socket connecting the resident Quickshell UI and CLI clients
  - Blocking `--dmenu` stdin/stdout sessions
"""

from __future__ import annotations

import asyncio
import json
import os
from pathlib import Path
import signal
import sys
import uuid

DAEMON_DIR = Path(__file__).resolve().parent
ROOT_DIR = DAEMON_DIR.parent
sys.path.insert(0, str(DAEMON_DIR))

from db import StateDB  # noqa: E402
from icons import IconResolver  # noqa: E402
from providers import ProviderRouter  # noqa: E402


RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp")
SOCK_PATH = RUNTIME_DIR / "orbi.sock"
DATA_DIR = Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local/share")) / "orbi"
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache")) / "orbi"
CONFIG_PATH = ROOT_DIR / "config.json"


def load_config() -> dict:
    for p in (CONFIG_PATH, ROOT_DIR / "config.example.json"):
        if p.is_file():
            try:
                return json.loads(p.read_text(encoding="utf-8"))
            except Exception:
                pass
    return {}


class ORBIDaemon:
    def __init__(self) -> None:
        self.config = load_config()
        self.db = StateDB(DATA_DIR, CACHE_DIR, max_clipboard=int(self.config.get("clipboard_max_items", 200)))
        self.icons = IconResolver()
        self.router = ProviderRouter(ROOT_DIR, self.db, self.icons, self.config)

        self.ui_writers: set[asyncio.StreamWriter] = set()
        self.dmenu_waiters: dict[str, asyncio.Future] = {}
        self.server: asyncio.AbstractServer | None = None
        self._stop_event = asyncio.Event()

    async def push_ui(self, payload: dict) -> bool:
        data = (json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8")
        dead: list[asyncio.StreamWriter] = []
        sent = False
        for w in list(self.ui_writers):
            try:
                w.write(data)
                await w.drain()
                sent = True
            except Exception:
                dead.append(w)
        for w in dead:
            self.ui_writers.discard(w)
        return sent

    async def send_line(self, writer: asyncio.StreamWriter, payload: dict) -> None:
        writer.write((json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8"))
        await writer.drain()

    async def handle_client(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        is_ui = False
        try:
            while True:
                raw = await reader.readline()
                if not raw:
                    break
                try:
                    msg = json.loads(raw.decode("utf-8", errors="replace"))
                except Exception:
                    await self.send_line(writer, {"ok": False, "error": "Invalid JSON"})
                    continue

                cmd = msg.get("cmd", "")

                if cmd == "ui_register":
                    is_ui = True
                    self.ui_writers.add(writer)
                    await self.send_line(writer, {"event": "ready", "apps_count": len(self.router.apps.apps)})
                    continue

                if cmd == "ping":
                    await self.send_line(
                        writer,
                        {
                            "ok": True,
                            "ui_connected": len(self.ui_writers) > 0,
                            "apps": len(self.router.apps.apps),
                            "clipboard": len(self.db.list_clipboard(limit=200)),
                        },
                    )
                    continue

                if cmd == "toggle":
                    ok = await self.push_ui({"event": "toggle", "prefix": msg.get("prefix", "")})
                    await self.send_line(writer, {"ok": ok})
                    continue

                if cmd == "open":
                    ok = await self.push_ui({"event": "open", "prefix": msg.get("prefix", "")})
                    await self.send_line(writer, {"ok": ok})
                    continue

                if cmd == "close":
                    ok = await self.push_ui({"event": "close"})
                    await self.send_line(writer, {"ok": ok})
                    continue

                if cmd == "query":
                    req_id = msg.get("req_id", 0)
                    text = str(msg.get("text", ""))
                    sort_mode = msg.get("sort_mode")
                    # Run potentially blocking subprocess providers (hyprctl/pacman/plugins) in threadpool
                    mode, items = await asyncio.to_thread(self.router.query, text, sort_mode)
                    await self.send_line(
                        writer,
                        {"event": "results", "req_id": req_id, "mode": mode, "items": items},
                    )
                    continue

                if cmd == "update_config":
                    patch = msg.get("patch")
                    if isinstance(patch, dict):
                        self.config.update(patch)
                        try:
                            tmp = CONFIG_PATH.with_suffix(".tmp")
                            tmp.write_text(json.dumps(self.config, indent=2) + "\n", encoding="utf-8")
                            os.replace(tmp, CONFIG_PATH)
                        except Exception:
                            pass
                        self.router.reload_config(self.config)
                    await self.send_line(writer, {"event": "config_updated", "ok": True})
                    continue

                if cmd == "list_hidden":
                    hidden_list = self.router.apps.list_hidden_apps()
                    await self.send_line(writer, {"event": "hidden_list", "items": hidden_list})
                    continue

                if cmd == "unhide_app":
                    aid = str(msg.get("id", ""))
                    if aid:
                        self.db.unhide_app(aid)
                    hidden_list = self.router.apps.list_hidden_apps()
                    await self.send_line(writer, {"event": "hidden_list", "items": hidden_list, "refresh": True})
                    continue

                if cmd == "unhide_all":
                    self.db.unhide_all()
                    await self.send_line(writer, {"event": "hidden_list", "items": [], "refresh": True})
                    continue

                if cmd == "exec":
                    provider = str(msg.get("provider", ""))
                    item_id = str(msg.get("id", ""))
                    action = str(msg.get("action", "default"))
                    res = await asyncio.to_thread(self.router.execute, provider, item_id, action)
                    res["event"] = "exec_result"
                    await self.send_line(writer, res)
                    continue

                if cmd == "rescan":
                    self.config = load_config()
                    self.router.reload_config(self.config)
                    await asyncio.to_thread(self.icons.rebuild)
                    await asyncio.to_thread(self.router.apps.rescan)
                    await self.send_line(writer, {"ok": True, "apps": len(self.router.apps.apps)})
                    continue

                if cmd == "dmenu":
                    items = msg.get("items", [])
                    prompt = str(msg.get("prompt", "Select"))
                    req_id = uuid.uuid4().hex[:10]
                    fut: asyncio.Future = asyncio.get_running_loop().create_future()
                    self.dmenu_waiters[req_id] = fut
                    pushed = await self.push_ui(
                        {"event": "dmenu", "dmenu_id": req_id, "prompt": prompt, "items": items}
                    )
                    if not pushed:
                        self.dmenu_waiters.pop(req_id, None)
                        await self.send_line(writer, {"ok": False, "error": "UI not connected"})
                        continue
                    try:
                        val = await asyncio.wait_for(fut, timeout=300.0)
                        await self.send_line(writer, {"ok": val is not None, "value": val})
                    except asyncio.TimeoutError:
                        self.dmenu_waiters.pop(req_id, None)
                        await self.send_line(writer, {"ok": False, "value": None})
                    continue

                if cmd == "dmenu_reply":
                    req_id = str(msg.get("dmenu_id", ""))
                    val = msg.get("value")
                    fut = self.dmenu_waiters.pop(req_id, None)
                    if fut and not fut.done():
                        fut.set_result(val)
                    continue

                if cmd == "quit":
                    await self.push_ui({"event": "quit"})
                    await self.send_line(writer, {"ok": True})
                    self._stop_event.set()
                    break

                await self.send_line(writer, {"ok": False, "error": f"Unknown cmd: {cmd}"})
        except (ConnectionResetError, BrokenPipeError):
            pass
        finally:
            if is_ui:
                self.ui_writers.discard(writer)
                # Cancel any pending dmenu waiters if UI vanished
                for req_id, fut in list(self.dmenu_waiters.items()):
                    if not fut.done():
                        fut.set_result(None)
                    self.dmenu_waiters.pop(req_id, None)
            try:
                writer.close()
                await writer.wait_closed()
            except Exception:
                pass

    async def run(self) -> None:
        if SOCK_PATH.exists():
            SOCK_PATH.unlink(missing_ok=True)
        self.server = await asyncio.start_unix_server(self.handle_client, path=str(SOCK_PATH), limit=4 * 1024 * 1024)
        os.chmod(SOCK_PATH, 0o600)

        await self.router.clipboard.start_watchers()

        loop = asyncio.get_running_loop()
        for sig in (signal.SIGINT, signal.SIGTERM):
            loop.add_signal_handler(sig, self._stop_event.set)

        await self._stop_event.wait()

        await self.router.clipboard.stop_watchers()
        if self.server:
            self.server.close()
            await self.server.wait_closed()
        SOCK_PATH.unlink(missing_ok=True)


def main() -> None:
    daemon = ORBIDaemon()
    asyncio.run(daemon.run())


if __name__ == "__main__":
    main()
