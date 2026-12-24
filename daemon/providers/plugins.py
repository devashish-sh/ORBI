"""Drop-in JSON Plugin / Script-Command provider (';' prefix — Pop-Launcher / Vicinae style).

Any executable script inside `<root>/plugins/` is auto-discovered:
  - Called with: `<script> query "<text>"` -> returns JSON array of result dicts
  - Called with: `<script> exec "<item_id>" "<action>"` -> returns JSON result dict
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import stat
import subprocess

from fuzzy import fuzzy_score


class PluginsProvider:
    def __init__(self, plugins_dir: Path, config: dict | None = None) -> None:
        self.plugins_dir = plugins_dir
        self.config = config or {}
        self._plugin_scripts: dict[str, Path] = {}
        self.discover()

    def _is_safe_plugin(self, path: Path) -> bool:
        try:
            if not path.is_file() or path.is_symlink():
                return False
            st = path.stat()
            if not stat.S_ISREG(st.st_mode):
                return False
            # Refuse scripts not owned by current user or world-writable
            if st.st_uid != os.getuid():
                return False
            if st.st_mode & stat.S_IWOTH:
                return False
            return os.access(path, os.X_OK)
        except OSError:
            return False

    def discover(self) -> None:
        self._plugin_scripts.clear()
        if not self.config.get("plugins_enabled", True):
            return
        if not self.plugins_dir.is_dir():
            return
        for p in sorted(self.plugins_dir.iterdir()):
            if not p.name.startswith("_") and self._is_safe_plugin(p):
                self._plugin_scripts[p.stem] = p

    def search(self, query: str, limit: int = 25) -> list[dict]:
        self.discover()
        q = query.strip()
        all_items: list[dict] = []

        for pname, script in self._plugin_scripts.items():
            try:
                r = subprocess.run(
                    [str(script), "query", q],
                    capture_output=True,
                    text=True,
                    timeout=1.5,
                )
                if r.returncode != 0 or not r.stdout.strip():
                    continue
                parsed = json.loads(r.stdout)
                if not isinstance(parsed, list):
                    continue
                for raw in parsed:
                    if not isinstance(raw, dict):
                        continue
                    rid = str(raw.get("id", ""))
                    if not rid:
                        continue
                    item = {
                        "id": f"plug:{pname}:{rid}",
                        "provider": "plugins",
                        "title": str(raw.get("title", rid)),
                        "subtitle": str(raw.get("subtitle", "")),
                        "badge": str(raw.get("badge", pname.upper())),
                        "icon_path": str(raw.get("icon_path", "")),
                        "glyph": str(raw.get("glyph", "󰚩")),
                        "color_swatch": str(raw.get("color_swatch", "")),
                        "preview": raw.get("preview") or {
                            "type": "text",
                            "title": str(raw.get("title", rid)),
                            "subtitle": f"Plugin · {pname}",
                            "body": str(raw.get("subtitle", "")),
                            "meta": [["Plugin", pname]],
                            "actions": [{"id": "run", "label": "Run", "hint": "↵"}],
                        },
                    }
                    all_items.append(item)
            except Exception:
                continue

        if q and all_items:
            all_items.sort(
                key=lambda it: -max(
                    fuzzy_score(q, it["title"]),
                    fuzzy_score(q, it["subtitle"]) * 0.7,
                    fuzzy_score(q, it["badge"]) * 0.6,
                )
            )
        return all_items[:limit]

    def execute(self, item_id: str, action: str = "run") -> dict:
        if not self.config.get("plugins_enabled", True):
            return {"ok": False, "close": False, "error": "Plugins are disabled in config"}
        if action == "delete":
            return {"ok": False, "close": False, "error": "Delete action is not supported for plugins"}
        parts = item_id.split(":", 2)
        if len(parts) < 3:
            return {"ok": False, "close": False, "error": "Invalid plugin item id"}
        _, pname, rid = parts
        script = self._plugin_scripts.get(pname)
        if not script or not self._is_safe_plugin(script):
            return {"ok": False, "close": False, "error": f"Plugin '{pname}' not found or unsafe"}
        try:
            r = subprocess.run(
                [str(script), "exec", rid, action],
                capture_output=True,
                text=True,
                timeout=3.0,
            )
            if r.stdout.strip():
                try:
                    return json.loads(r.stdout.strip().splitlines()[-1])
                except Exception:
                    pass
            return {"ok": r.returncode == 0, "close": True}
        except Exception as exc:
            return {"ok": False, "error": str(exc)}
