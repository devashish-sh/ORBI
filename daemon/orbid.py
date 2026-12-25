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
import fcntl
import json
import logging
from logging.handlers import RotatingFileHandler
import os
from pathlib import Path
import re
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

logger = logging.getLogger("orbi")


def resolve_state_dir() -> Path:
    return Path(os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local/state")) / "orbi"


def setup_logging(log_path: Path | None = None) -> Path:
    """Configure owner-only file logging so daemon errors are never silently lost."""
    target = log_path or (resolve_state_dir() / "orbid.log")
    try:
        target.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        os.chmod(target.parent, 0o700)
        handler = RotatingFileHandler(target, maxBytes=512 * 1024, backupCount=2, encoding="utf-8")
        try:
            os.chmod(target, 0o600)
        except OSError:
            pass
        handler.setFormatter(logging.Formatter("%(asctime)s [%(levelname)s] %(name)s: %(message)s"))
        root_log = logging.getLogger("orbi")
        root_log.setLevel(logging.INFO)
        if not any(isinstance(h, RotatingFileHandler) for h in root_log.handlers):
            root_log.addHandler(handler)
    except OSError:
        pass
    return target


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


def _validate_owned_dir(path: Path) -> bool:
    try:
        st = path.lstat()
        return stat.S_ISDIR(st.st_mode) and not path.is_symlink() and st.st_uid == os.getuid()
    except OSError:
        return False


def resolve_sock_path() -> Path:
    explicit = os.environ.get("ORBI_SOCK_PATH")
    if explicit:
        sock = Path(explicit)
        parent = sock.parent
        if not _validate_owned_dir(parent):
            raise RuntimeError(f"Unsafe ORBI_SOCK_PATH parent directory: {parent}")
        return sock
    return resolve_runtime_dir() / "orbi.sock"


_SPECIAL_UNMODIFIED_RE = re.compile(r"^(?:Delete|Insert|F(?:[1-9]|1[0-2]))$", re.IGNORECASE)
_VALID_KEY_TOKEN_RE = re.compile(
    r"^(?:[A-Za-z0-9]|Delete|Backspace|Insert|Home|End|Space|[,./;\-=]|F(?:[1-9]|1[0-2]))$",
    re.IGNORECASE,
)


def is_valid_keybind_combo(combo: str) -> bool:
    """Validate that a shortcut never hijacks plain typing keys (requires Ctrl/Alt, or Delete/Insert/F1-F12)."""
    if not isinstance(combo, str) or not combo.strip():
        return False
    parts = [p.strip() for p in combo.split("+") if p.strip()]
    if not parts:
        return False
    key = parts[-1]
    mods = [m.lower() for m in parts[:-1]]
    if any(m not in ("ctrl", "alt", "shift") for m in mods):
        return False
    if not _VALID_KEY_TOKEN_RE.fullmatch(key):
        return False
    if "ctrl" in mods or "alt" in mods:
        return True
    return len(mods) == 0 and bool(_SPECIAL_UNMODIFIED_RE.fullmatch(key))


def validate_keybindings_map(kb: dict) -> tuple[bool, str]:
    if not isinstance(kb, dict):
        return False, "keybindings must be an object"
    seen: dict[str, str] = {}
    for action_id, combo in kb.items():
        if not isinstance(combo, str) or not is_valid_keybind_combo(combo):
            return False, f"Invalid keybinding for '{action_id}': {combo!r} (use Ctrl/Alt + key or Delete/F1-F12)"
        norm = "+".join(p.strip().lower() for p in combo.split("+") if p.strip())
        if norm in seen:
            return False, f"Duplicate keybinding {combo!r} for '{action_id}' and '{seen[norm]}'"
        seen[norm] = action_id
    return True, ""


def resolve_config_path() -> Path:
    """Resolve the single canonical XDG config path (shared by installer, CLI, daemon, and QML UI)."""
    explicit = os.environ.get("ORBI_CONFIG_PATH")
    if explicit:
        return Path(explicit)
    xdg_cfg = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config")) / "orbi"
    return xdg_cfg / "config.json"


DATA_DIR = Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local/share")) / "orbi"
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache")) / "orbi"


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


def _load_example_defaults() -> dict:
    src = ROOT_DIR / "config.example.json"
    if src.is_file():
        try:
            data = json.loads(src.read_text(encoding="utf-8"))
            if isinstance(data, dict):
                return data
        except Exception:
            pass
    return {}


_INT_FIELDS: dict[str, tuple[int, int, int]] = {
    "clipboard_max_items": (200, 1, 5000),
    "clipboard_ttl_days": (7, 0, 3650),
    "max_results": (100, 1, 500),
}
_BOOL_FIELDS: dict[str, bool] = {
    "show_preview": True,
    "show_mode_bar": True,
    "clipboard_watch": False,
    "plugins_enabled": True,
}
_STR_FIELDS: dict[str, str] = {
    "accent_color": "#7baa4a",
    "theme": "obsidian",
    "terminal": "auto",
    "browser": "xdg-open",
    "border_style": "minimal",
    "border_anim": "none",
    "sort_mode": "frequent",
}


def validate_and_normalize_config(raw: dict) -> tuple[dict, list[str]]:
    """Coerce and validate config fields so bad user values warn and fall back instead of crashing."""
    defaults = _load_example_defaults()
    cfg = dict(defaults)
    warnings: list[str] = []
    if not isinstance(raw, dict):
        warnings.append("Config root must be a JSON object; using defaults.")
        return cfg, warnings

    cfg.update(raw)

    for key, (default_val, lo, hi) in _INT_FIELDS.items():
        val = cfg.get(key, default_val)
        if isinstance(val, bool) or not isinstance(val, (int, float, str)):
            warnings.append(f"Invalid integer for '{key}': {val!r}; using {default_val}.")
            cfg[key] = default_val
            continue
        try:
            parsed = int(val)
        except (ValueError, TypeError):
            warnings.append(f"Invalid integer for '{key}': {val!r}; using {default_val}.")
            cfg[key] = default_val
            continue
        if parsed < lo or parsed > hi:
            clamped = max(lo, min(hi, parsed))
            warnings.append(f"Out-of-range '{key}': {parsed}; clamped to {clamped}.")
            cfg[key] = clamped
        else:
            cfg[key] = parsed

    for key, default_val in _BOOL_FIELDS.items():
        val = cfg.get(key, default_val)
        if not isinstance(val, bool):
            warnings.append(f"Invalid boolean for '{key}': {val!r}; using {default_val}.")
            cfg[key] = default_val

    for key, default_val in _STR_FIELDS.items():
        val = cfg.get(key, default_val)
        if not isinstance(val, str) or not val.strip():
            warnings.append(f"Invalid string for '{key}': {val!r}; using {default_val!r}.")
            cfg[key] = default_val

    if "keybindings" in cfg:
        ok_kb, err_kb = validate_keybindings_map(cfg["keybindings"])
        if not ok_kb:
            warnings.append(f"Invalid keybindings ({err_kb}); using defaults.")
            cfg["keybindings"] = dict(defaults.get("keybindings", {}))

    return cfg, warnings


def load_config_with_status(config_path: Path | None = None) -> tuple[dict, str | None]:
    """Load config.json without ever overwriting a broken file.

    Returns (config_dict, error_message_or_None).
    """
    primary = ensure_config_initialized(config_path)
    if primary.is_file():
        try:
            raw = json.loads(primary.read_text(encoding="utf-8"))
            if not isinstance(raw, dict):
                cfg, _ = validate_and_normalize_config({})
                return (
                    cfg,
                    f"{primary} must contain a JSON object; using defaults (file left untouched).",
                )
            cfg, warnings = validate_and_normalize_config(raw)
            for w in warnings:
                logger.warning("Config validation (%s): %s", primary, w)
            return cfg, None
        except Exception as exc:
            cfg, _ = validate_and_normalize_config({})
            err = f"Invalid JSON in {primary}: {exc}. Using defaults; fix the file manually before saving."
            logger.error(err)
            return cfg, err
    cfg, _ = validate_and_normalize_config({})
    return cfg, None


def load_config(config_path: Path | None = None) -> dict:
    cfg, _err = load_config_with_status(config_path)
    return cfg


def save_config(cfg: dict, config_path: Path | None = None) -> None:
    target = config_path or resolve_config_path()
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
        self.sock_path = sock_path or resolve_sock_path()
        self.config_path = config_path or resolve_config_path()
        self.config, self.config_error = load_config_with_status(self.config_path)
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
        self.lock_path = self.sock_path.with_suffix(".lock")
        self._lock_fd: int | None = None
        self._app_watch_interval: float = 3.0
        self._app_watch_task: asyncio.Task | None = None

    async def _watch_app_dirs(self) -> None:
        """Periodically check XDG application dirs so newly installed/removed apps appear live."""
        while True:
            try:
                await asyncio.sleep(self._app_watch_interval)
                changed = await asyncio.to_thread(self.router.apps.check_for_changes)
                if changed:
                    logger.info("Detected desktop application change; indexed %d apps.", len(self.router.apps.apps))
            except asyncio.CancelledError:
                break
            except Exception as exc:
                logger.warning("Application folder watcher error: %s", exc)

    def _acquire_instance_lock(self) -> bool:
        """Acquire a non-blocking exclusive flock so a second daemon never hijacks the socket."""
        if self.lock_path.is_symlink():
            raise RuntimeError(f"Refusing symlink lock file: {self.lock_path}")
        flags = os.O_CREAT | os.O_RDWR | getattr(os, "O_NOFOLLOW", 0)
        fd = os.open(str(self.lock_path), flags, 0o600)
        try:
            st = os.fstat(fd)
            if st.st_uid != os.getuid():
                os.close(fd)
                raise RuntimeError(f"Refusing lock file not owned by current user: {self.lock_path}")
            os.fchmod(fd, 0o600)
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            os.close(fd)
            logger.info("Another ORBI daemon already holds %s; exiting cleanly.", self.lock_path)
            return False
        except Exception:
            os.close(fd)
            raise
        try:
            os.ftruncate(fd, 0)
            os.lseek(fd, 0, os.SEEK_SET)
            os.write(fd, f"{os.getpid()}\n".encode("ascii"))
        except OSError:
            pass
        self._lock_fd = fd
        return True

    def _release_instance_lock(self) -> None:
        if self._lock_fd is not None:
            try:
                fcntl.flock(self._lock_fd, fcntl.LOCK_UN)
            except OSError:
                pass
            try:
                os.close(self._lock_fd)
            except OSError:
                pass
            self._lock_fd = None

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
                    await self.send_line(
                        writer,
                        {
                            "event": "ready",
                            "apps_count": len(self.router.apps.apps),
                            "config_error": self.config_error or "",
                        },
                    )
                    continue

                if cmd == "ping":
                    await self.send_line(
                        writer,
                        {
                            "ok": True,
                            "ui_connected": len(self.ui_writers) > 0,
                            "apps": len(self.router.apps.apps),
                            "clipboard": len(self.db.list_clipboard(limit=200)),
                            "config_error": self.config_error or "",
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
                        if self.config_error:
                            reloaded, reload_err = load_config_with_status(self.config_path)
                            if reload_err:
                                self.config_error = reload_err
                                await self.send_line(
                                    writer,
                                    {
                                        "event": "config_updated",
                                        "ok": False,
                                        "error": f"Refusing to overwrite corrupt config: {reload_err}",
                                    },
                                )
                                continue
                            self.config = reloaded
                            self.config_error = None
                        if "keybindings" in patch:
                            ok_kb, err_kb = validate_keybindings_map(patch["keybindings"])
                            if not ok_kb:
                                await self.send_line(writer, {"event": "config_updated", "ok": False, "error": err_kb})
                                continue
                        next_cfg = dict(self.config)
                        next_cfg.update(patch)
                        next_cfg, val_warnings = validate_and_normalize_config(next_cfg)
                        for w in val_warnings:
                            logger.warning("Config update warning: %s", w)
                        try:
                            save_config(next_cfg, self.config_path)
                        except Exception as exc:
                            logger.error("Failed to save config: %s", exc)
                            await self.send_line(
                                writer,
                                {"event": "config_updated", "ok": False, "error": f"Failed to save config: {exc}"},
                            )
                            continue
                        self.config = next_cfg
                        self.db.max_clipboard = self.config["clipboard_max_items"]
                        self.db.clipboard_ttl_days = self.config["clipboard_ttl_days"]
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
                    self.config, self.config_error = load_config_with_status(self.config_path)
                    self.router.reload_config(self.config)
                    await asyncio.to_thread(self.icons.rebuild)
                    await asyncio.to_thread(self.router.apps.rescan)
                    await self.send_line(
                        writer,
                        {
                            "ok": True,
                            "apps": len(self.router.apps.apps),
                            "config_error": self.config_error or "",
                        },
                    )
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
        if not self._acquire_instance_lock():
            self.db.conn.close()
            return
        try:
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
            self._app_watch_task = asyncio.create_task(self._watch_app_dirs())

            loop = asyncio.get_running_loop()
            for sig in (signal.SIGINT, signal.SIGTERM):
                try:
                    loop.add_signal_handler(sig, self._stop_event.set)
                except (NotImplementedError, RuntimeError):
                    pass

            await self._stop_event.wait()
        finally:
            if self._app_watch_task is not None:
                self._app_watch_task.cancel()
                await asyncio.gather(self._app_watch_task, return_exceptions=True)
                self._app_watch_task = None
            await self.router.clipboard.stop_watchers()
            if self.server:
                self.server.close()
                await self.server.wait_closed()
            self.sock_path.unlink(missing_ok=True)
            try:
                self.db.conn.close()
            except Exception:
                pass
            self._release_instance_lock()


def main() -> None:
    setup_logging()
    try:
        daemon = ORBIDaemon()
        asyncio.run(daemon.run())
    except Exception:
        logger.exception("ORBI daemon terminated with an unhandled error")
        raise


if __name__ == "__main__":
    main()
