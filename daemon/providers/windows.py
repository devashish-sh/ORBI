"""Hyprland Window & Workspace Switcher provider via `hyprctl`."""

from __future__ import annotations

import json
import re
import subprocess

from fuzzy import fuzzy_score
from icons import IconResolver

ADDR_RE = re.compile(r"^0x[0-9a-fA-F]+$")
VER_RE = re.compile(r"v?(\d+)\.(\d+)")


def parse_hyprland_version(raw: str) -> tuple[int, int] | None:
    """Extract (major, minor) from `hyprctl version -j` or plain `hyprctl version` output."""
    text = (raw or "").strip()
    if not text:
        return None
    try:
        data = json.loads(text)
        if isinstance(data, dict):
            for key in ("version", "tag", "branch"):
                val = str(data.get(key) or "")
                m = VER_RE.search(val)
                if m:
                    return (int(m.group(1)), int(m.group(2)))
    except Exception:
        pass
    m = VER_RE.search(text)
    if m:
        return (int(m.group(1)), int(m.group(2)))
    return None


def _lua_quote(value: str) -> str:
    escaped = value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "")
    return f'"{escaped}"'


class WindowsProvider:
    def __init__(self, icons: IconResolver) -> None:
        self.icons = icons
        self._use_lua_dispatch: bool | None = None

    def _supports_lua_dispatch(self) -> bool:
        if self._use_lua_dispatch is not None:
            return self._use_lua_dispatch
        ver: tuple[int, int] | None = None
        for cmd in (["hyprctl", "version", "-j"], ["hyprctl", "version"]):
            try:
                r = subprocess.run(cmd, capture_output=True, text=True, timeout=1.5)
                if r.returncode == 0 and r.stdout:
                    ver = parse_hyprland_version(r.stdout)
                    if ver is not None:
                        break
            except Exception:
                continue
        # Hyprland 0.57+ removed legacy hyprlang dispatch syntax in favor of Lua hl.dsp.*
        self._use_lua_dispatch = True if ver is None else (ver >= (0, 57))
        return self._use_lua_dispatch

    def _run_dispatch(self, cmd: list[str]) -> tuple[bool, str]:
        try:
            r = subprocess.run(cmd, capture_output=True, text=True, timeout=2.0)
        except Exception as exc:
            return False, str(exc)

        out = (r.stdout or "").strip()
        err = (r.stderr or "").strip()
        out_lower = out.lower()
        ok_stdout = (not out) or out_lower == "ok" or out_lower.startswith("ok\n")
        if r.returncode == 0 and ok_stdout and not out_lower.startswith("error"):
            return True, ""

        detail = ""
        for raw_text in (err, out):
            for line in raw_text.splitlines():
                line = line.strip()
                if line:
                    detail = line
                    break
            if detail:
                break
        if not detail:
            detail = f"hyprctl exited with code {r.returncode}"
        return False, detail

    def _fetch_clients(self) -> list[dict]:
        try:
            r = subprocess.run(["hyprctl", "clients", "-j"], capture_output=True, text=True, timeout=1.5)
            if r.returncode != 0:
                return []
            clients = json.loads(r.stdout)
            return [c for c in clients if c.get("mapped") and c.get("address")]
        except Exception:
            return []

    def search(self, query: str, limit: int = 20) -> list[dict]:
        clients = self._fetch_clients()
        q = query.strip()
        scored: list[tuple[float, dict]] = []

        for c in clients:
            title = c.get("title") or c.get("initialTitle") or "(untitled)"
            cls = c.get("class") or c.get("initialClass") or ""
            ws = c.get("workspace", {})
            ws_name = str(ws.get("name") or ws.get("id") or "?")
            if not q:
                sc = 100.0 - int(c.get("focusHistoryID", 99))
            else:
                sc = max(
                    fuzzy_score(q, title),
                    fuzzy_score(q, cls) * 0.9,
                    fuzzy_score(q, f"ws {ws_name} workspace {ws_name}") * 0.75,
                )
                if sc <= 0.0:
                    continue
            scored.append((sc, c))

        scored.sort(key=lambda x: -x[0])
        results: list[dict] = []
        for _sc, c in scored[:limit]:
            addr = c["address"]
            title = c.get("title") or c.get("initialTitle") or "(untitled)"
            cls = c.get("class") or c.get("initialClass") or "Window"
            ws = c.get("workspace", {})
            ws_name = str(ws.get("name") or ws.get("id") or "?")
            mon = str(c.get("monitor", 0))
            size = c.get("size", [0, 0])
            floating = "Yes" if c.get("floating") else "Tiled"
            icon_path = self.icons.resolve(cls) or self.icons.resolve(cls.lower())

            results.append(
                {
                    "id": f"win:{addr}",
                    "provider": "windows",
                    "title": title,
                    "subtitle": f"{cls} · Workspace {ws_name}",
                    "badge": f"WS {ws_name}",
                    "icon_path": icon_path,
                    "glyph": "󱂬",
                    "preview": {
                        "type": "window",
                        "title": title,
                        "subtitle": cls,
                        "body": f"Switch focus to {cls} on Workspace {ws_name}.",
                        "icon_path": icon_path,
                        "meta": [
                            ["Workspace", ws_name],
                            ["Class", cls],
                            ["Layout", floating],
                            ["Size", f"{size[0]} × {size[1]}"],
                            ["Monitor", mon],
                            ["PID", str(c.get("pid", ""))],
                        ],
                        "actions": [
                            {"id": "focus", "label": "Focus Window", "hint": "↵"},
                            {"id": "move", "label": "Move Here", "hint": "Shift+↵"},
                            {"id": "delete", "label": "Close Window", "hint": "Del"},
                        ],
                    },
                }
            )
        return results

    def execute(self, item_id: str, action: str = "focus") -> dict:
        if action not in ("default", "focus", "move", "alt", "delete"):
            return {"ok": False, "close": False, "error": f"Unsupported window action: {action}"}
        parts = item_id.split(":", 1)
        addr = parts[1].strip() if len(parts) == 2 else ""
        if not ADDR_RE.match(addr):
            return {"ok": False, "close": False, "error": f"Invalid window address: {addr!r}"}

        use_lua = self._supports_lua_dispatch()
        try:
            if action == "delete":
                cmd = (
                    ["hyprctl", "dispatch", f'hl.dsp.window.close({{ window = "address:{addr}" }})']
                    if use_lua
                    else ["hyprctl", "dispatch", "closewindow", f"address:{addr}"]
                )
                ok, err = self._run_dispatch(cmd)
                if not ok:
                    return {"ok": False, "close": False, "error": err, "toast": f"Close failed: {err}"}
                return {"ok": True, "close": False, "refresh": True, "toast": "Window closed"}

            if action in ("move", "alt"):
                ws_raw = subprocess.run(["hyprctl", "activeworkspace", "-j"], capture_output=True, text=True, timeout=1.5)
                if ws_raw.returncode != 0 or not ws_raw.stdout.strip():
                    err = (ws_raw.stderr or ws_raw.stdout or "Failed to read active workspace").strip()
                    return {"ok": False, "close": False, "error": err, "toast": f"Move failed: {err}"}
                ws_data = json.loads(ws_raw.stdout)
                ws_id = ws_data.get("id")
                if ws_id is None:
                    ws_id = ws_data.get("name", 1)
                if use_lua:
                    ws_expr = str(ws_id) if isinstance(ws_id, int) else _lua_quote(str(ws_id))
                    cmd = [
                        "hyprctl",
                        "dispatch",
                        f'hl.dsp.window.move({{ workspace = {ws_expr}, window = "address:{addr}" }})',
                    ]
                else:
                    cmd = ["hyprctl", "dispatch", "movetoworkspace", f"{ws_id},address:{addr}"]
                ok, err = self._run_dispatch(cmd)
                if not ok:
                    return {"ok": False, "close": False, "error": err, "toast": f"Move failed: {err}"}
                return {"ok": True, "close": True}

            cmd = (
                ["hyprctl", "dispatch", f'hl.dsp.focus({{ window = "address:{addr}" }})']
                if use_lua
                else ["hyprctl", "dispatch", "focuswindow", f"address:{addr}"]
            )
            ok, err = self._run_dispatch(cmd)
            if not ok:
                return {"ok": False, "close": False, "error": err, "toast": f"Focus failed: {err}"}
            return {"ok": True, "close": True}
        except Exception as exc:
            return {"ok": False, "close": False, "error": str(exc), "toast": f"Window action failed: {exc}"}
