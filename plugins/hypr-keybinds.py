#!/usr/bin/env python3
"""ORBI starter plugin: Searchable Hyprland keybindings.

Reads tagged `@help` comments from ~/.config/hypr/keybindings.lua when available,
and falls back automatically to live `hyprctl binds -j` so it works on every Hyprland setup.
"""

from __future__ import annotations

import json
from pathlib import Path
import re
import subprocess
import sys

KEYBINDS_FILE = Path.home() / ".config/hypr/keybindings.lua"
HELP_RE = re.compile(r"@help\s+([^|]+)\|\s*(.+)$")

MOD_BITS = (
    (64, "Super"),
    (4, "Ctrl"),
    (8, "Alt"),
    (1, "Shift"),
)


def parse_lua_binds() -> list[tuple[str, str, str]]:
    if not KEYBINDS_FILE.is_file():
        return []
    out: list[tuple[str, str, str]] = []
    for line in KEYBINDS_FILE.read_text(encoding="utf-8", errors="ignore").splitlines():
        m = HELP_RE.search(line)
        if m:
            out.append((m.group(1).strip(), m.group(2).strip(), "~/.config/hypr/keybindings.lua"))
    return out


def parse_hyprctl_binds() -> list[tuple[str, str, str]]:
    try:
        res = subprocess.run(
            ["hyprctl", "binds", "-j"],
            capture_output=True,
            text=True,
            timeout=1.5,
        )
        if res.returncode != 0 or not res.stdout.strip():
            return []
        data = json.loads(res.stdout)
    except Exception:
        return []

    out: list[tuple[str, str, str]] = []
    seen: set[tuple[str, str]] = set()
    for b in data:
        key = str(b.get("key") or "").strip()
        if not key:
            continue
        mask = int(b.get("modmask") or 0)
        parts = [name for bit, name in MOD_BITS if mask & bit]
        parts.append(key)
        combo = " + ".join(parts)

        desc = str(b.get("description") or "").strip()
        if not desc:
            disp = str(b.get("dispatcher") or "").strip()
            arg = str(b.get("arg") or "").strip()
            desc = f"{disp} {arg}".strip() if arg else disp
        if not desc or (combo, desc) in seen:
            continue
        seen.add((combo, desc))
        out.append((combo, desc, "hyprctl binds -j"))
    return out


def cmd_query(q: str) -> None:
    ql = q.strip().lower()
    binds = parse_lua_binds() or parse_hyprctl_binds()
    items = []
    for keys, desc, src in binds:
        if ql and ql not in keys.lower() and ql not in desc.lower() and ql not in "keybinds shortcuts":
            continue
        items.append(
            {
                "id": f"kb:{keys}",
                "title": desc,
                "subtitle": keys,
                "badge": "KEYBIND",
                "glyph": "󰌌",
                "preview": {
                    "type": "text",
                    "title": desc,
                    "subtitle": "Hyprland Keybinding",
                    "body": f"Shortcut: {keys}\nAction:   {desc}",
                    "meta": [["Keys", keys], ["Source", src]],
                    "actions": [{"id": "copy", "label": "Copy Shortcut", "hint": "↵"}],
                },
            }
        )
    print(json.dumps(items[:25]))


def cmd_exec(item_id: str) -> None:
    val = item_id.split(":", 1)[1] if ":" in item_id else item_id
    p = subprocess.Popen(["wl-copy"], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    assert p.stdin is not None
    p.stdin.write(val.encode("utf-8"))
    p.stdin.close()
    print(json.dumps({"ok": True, "close": True, "toast": f"Copied {val}"}))


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else "query"
    arg = sys.argv[2] if len(sys.argv) > 2 else ""
    if mode == "exec":
        cmd_exec(arg)
    else:
        cmd_query(arg)
