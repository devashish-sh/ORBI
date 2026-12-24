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
import stat
import sys
import uuid

DAEMON_DIR = Path(__file__).resolve().parent
ROOT_DIR = DAEMON_DIR.parent
sys.path.insert(0, str(DAEMON_DIR))

from db import StateDB  # noqa: E402
from icons import IconResolver  # noqa: E402
from providers import ProviderRouter  # noqa: E402


def resolve_runtime_dir() -> Path:
    """Return a secure per-user 0700 runtime directory (never a shared world-writable /tmp root)."""
    uid = os.getuid()
    for env_key in ("ORBI_RUNTIME_DIR", "XDG_RUNTIME_DIR"):
        cand = os.environ.get(env_key)
        if cand:
            p = Path(cand)
            try:
                st = p.lstat()
                if stat.S_ISDIR(st.st_mode) and not p.is_symlink() and st.st_uid == uid:
                    return p
            except OSError:
                pass
    fallback = Path("/tmp") / f"orbi-{uid}"
    if fallback.is_symlink():
        raise RuntimeError(f"Refusing symlink runtime directory: {fallback}")
    fallback.mkdir(parents=True, exist_ok=True, mode=0o700)
    st = fallback.lstat()
    if not stat.S_ISDIR(st.st_mode) or st.st_uid != uid:
        raise RuntimeError(f"Unsafe runtime directory ownership: {fallback}")
    os.chmod(fallback, 0o700)
    return fallback


def resolve_sock_path() -> Path:
    explicit = os.environ.get("ORBI_SOCK_PATH")
    if explicit:
        return Path(explicit)
    return resolve_runtime_dir() / "orbi.sock"


def resolve_config_path() -> Path:
    """Resolve the single canonical XDG config path (shared by installer, CLI, daemon, and QML UI)."""
    explicit = os.environ.get("ORBI_CONFIG_PATH")
    if explicit:
        return Path(explicit)
    xdg_cfg = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config")) / "orbi"
    return xdg_cfg / "config.json"


RUNTIME_DIR = resolve_runtime_dir()
SOCK_PATH = resolve_sock_path()
DATA_DIR = Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local/share")) / "orbi"
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache")) / "orbi"
CONFIG_PATH = resolve_config_path()


def ensure_config_initialized(config_path: Path | None = None) -> Path:
    """Ensure the canonical XDG config.json exists with 0600 permissions."""
    target = config_path or resolve_config_path()
    if not target.is_file():
        src = ROOT_DIR / "config.example.json"
        target.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        os.chmod(target.parent, 0o700)
        if src.is_file():
            tmp = target.with_suffix(".tmp")
            tmp.write_text(src.read_text(encoding="utf-8"), encoding="utf-8")
            os.chmod(tmp, 0o600)
            os.replace(tmp, target)
            os.chmod(target, 0o600)
    return target


def load_config(config_path: Path | None = None) -> dict:
    primary = ensure_config_initialized(config_path)
    for p in (primary, ROOT_DIR / "config.example.json"):
        if p.is_file():
            try:
                return json.loads(p.read_text(encoding="utf-8"))
            except Exception:
                pass
    return {}


def save_config(cfg: dict, config_path: Path | None = None) -> None:
    target = config_path or CONFIG_PATH
    target.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    tmp = target.with_suffix(".tmp")
    tmp.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
    os.chmod(tmp, 0o600)
    os.replace(tmp, target)
    os.chmod(target, 0o600)


class ORBIDaemon:
    def __init__(
        self,
        sock_path: Path | None = None,
        data_dir: Path | None = None,
        cache_dir: Path | None = None,
        config_path: Path | None = None,
    ) -> None:
        self.sock_path = sock_path or SOCK_PATH
        self.config_path = config_path or CONFIG_PATH
        self.config = load_config(self.config_path)
        self.db = StateDB(
            data_dir or DATA_DIR,
            cache_dir or CACHE_DIR,
            max_clipboard=int(self.config.get("clipboard_max_items", 200)),
            clipboard_ttl_days=int(self.config.get("clipboard_ttl_days", 0)),
        )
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
                            save_config(self.config, self.config_path)
                        except Exception:
                            pass
                        self.db.max_clipboard = max(1, int(self.config.get("clipboard_max_items", 200)))
                        self.db.clipboard_ttl_days = max(0, int(self.config.get("clipboard_ttl_days", 0)))
                        self.router.reload_config(self.config)
                        if "clipboard_watch" in patch:
                            await self.router.clipboard.sync_watchers()
                    await self.send_line(writer, {"event": "config_updated", "ok": True})
                    continue

                if cmd == "clear_clipboard":
                    keep_pinned = bool(msg.get("keep_pinned", False))
                    self.db.clear_clipboard(keep_pinned=keep_pinned)
                    await self.send_line(
                        writer,
                        {
                            "event": "exec_result",
                            "ok": True,
                            "close": False,
                            "refresh": True,
                            "toast": "Unpinned clipboard cleared" if keep_pinned else "All clipboard history cleared",
                        },
                    )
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
                    self.config = load_config(self.config_path)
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
        if self.sock_path.is_symlink():
            raise RuntimeError(f"Refusing symlink socket path: {self.sock_path}")
        if self.sock_path.exists():
            st = self.sock_path.lstat()
            if st.st_uid != os.getuid():
                raise RuntimeError(f"Refusing socket not owned by current user: {self.sock_path}")
            self.sock_path.unlink(missing_ok=True)
        self.server = await asyncio.start_unix_server(
            self.handle_client, path=str(self.sock_path), limit=4 * 1024 * 1024
        )
        os.chmod(self.sock_path, 0o600)

        await self.router.clipboard.start_watchers()

        loop = asyncio.get_running_loop()
        for sig in (signal.SIGINT, signal.SIGTERM):
            try:
                loop.add_signal_handler(sig, self._stop_event.set)
            except (NotImplementedError, RuntimeError):
                pass

        await self._stop_event.wait()

        await self.router.clipboard.stop_watchers()
        if self.server:
            self.server.close()
            await self.server.wait_closed()
        self.sock_path.unlink(missing_ok=True)


def main() -> None:
    daemon = ORBIDaemon()
    asyncio.run(daemon.run())


if __name__ == "__main__":
    main()
