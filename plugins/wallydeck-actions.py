#!/usr/bin/env python3
"""ORBI starter plugin: Quick WallyDECK wallpaper controls."""

from __future__ import annotations

import json
from pathlib import Path
import shutil
import subprocess
import sys


def find_wallydeck() -> str:
    local = Path.home() / ".config/wallydeck/bin/wallydeck"
    if local.is_file():
        return str(local)
    return shutil.which("wallydeck") or ""


ACTIONS = [
    ("open",    "Open WallyDECK Wallpapers",      "Launch the 3D wallpaper deck",           "󰸉"),
    ("layouts", "WallyDECK Layout Switcher",      "Switch Bottom Dock / Coverflow / Float", "󰕰"),
    ("pause",   "Pause Live Video Wallpaper",     "Freeze video playback to save battery",  "󰏤"),
    ("resume",  "Resume Live Video Wallpaper",    "Resume animated video wallpaper",        "󰐊"),
]


def cmd_query(q: str) -> None:
    if not find_wallydeck():
        print("[]")
        return
    ql = q.strip().lower()
    items = []
    for aid, title, sub, glyph in ACTIONS:
        if ql and ql not in title.lower() and ql not in sub.lower() and ql not in "wallydeck wallpaper":
            continue
        items.append(
            {
                "id": f"wd:{aid}",
                "title": title,
                "subtitle": sub,
                "badge": "WALLYDECK",
                "glyph": glyph,
                "preview": {
                    "type": "command",
                    "title": title,
                    "subtitle": "WallyDECK Integration",
                    "body": sub,
                    "meta": [["Command", f"wallydeck {aid}"]],
                    "actions": [{"id": "run", "label": "Run Action", "hint": "↵"}],
                },
            }
        )
    print(json.dumps(items))


def cmd_exec(item_id: str) -> None:
    wd = find_wallydeck()
    aid = item_id.split(":", 1)[1] if ":" in item_id else "open"
    if not wd:
        print(json.dumps({"ok": False, "error": "wallydeck not installed"}))
        return
    args = [wd] if aid == "open" else [wd, aid]
    subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    print(json.dumps({"ok": True, "close": True}))


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else "query"
    arg = sys.argv[2] if len(sys.argv) > 2 else ""
    if mode == "exec":
        cmd_exec(arg)
    else:
        cmd_query(arg)
