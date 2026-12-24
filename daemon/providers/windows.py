"""Hyprland Window & Workspace Switcher provider via `hyprctl clients -j`."""

from __future__ import annotations

import json
import subprocess

from fuzzy import fuzzy_score
from icons import IconResolver


class WindowsProvider:
    def __init__(self, icons: IconResolver) -> None:
        self.icons = icons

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
        addr = item_id.split(":", 1)[1]
        try:
            if action == "delete":
                subprocess.run(["hyprctl", "dispatch", "closewindow", f"address:{addr}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                return {"ok": True, "close": False, "refresh": True, "toast": "Window closed"}
            if action in ("move", "alt"):
                # Pull window to currently active workspace
                ws_raw = subprocess.run(["hyprctl", "activeworkspace", "-j"], capture_output=True, text=True, timeout=1.0)
                ws_id = str(json.loads(ws_raw.stdout).get("id", "1"))
                subprocess.run(["hyprctl", "dispatch", "movetoworkspace", f"{ws_id},address:{addr}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                return {"ok": True, "close": True}
            subprocess.run(["hyprctl", "dispatch", "focuswindow", f"address:{addr}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return {"ok": True, "close": True}
        except Exception as exc:
            return {"ok": False, "error": str(exc)}
