#!/usr/bin/env python3
"""ORBI starter plugin: Live Color Converter (HEX / RGB / HSL / Hyprland rgba)."""

from __future__ import annotations

import colorsys
import json
import re
import subprocess
import sys

HEX_RE = re.compile(r"#?([0-9a-fA-F]{6})(?:[0-9a-fA-F]{2})?\b")


def parse_hex(q: str) -> str | None:
    m = HEX_RE.search(q)
    if not m:
        return None
    return "#" + m.group(1).lower()


def cmd_query(q: str) -> None:
    hx = parse_hex(q)
    if not hx:
        if q.strip() and not any(w.startswith(q.strip().lower()) for w in ("color", "hex", "rgb", "hsl", "accent")):
            print("[]")
            return
        hx = "#6e8b23"

    r = int(hx[1:3], 16)
    g = int(hx[3:5], 16)
    b = int(hx[5:7], 16)
    h, l, s = colorsys.rgb_to_hls(r / 255.0, g / 255.0, b / 255.0)
    rgb_str = f"rgb({r}, {g}, {b})"
    hsl_str = f"hsl({round(h * 360)}, {round(s * 100)}%, {round(l * 100)}%)"
    hypr_str = f"rgba({hx[1:]}ff)"

    formats = [
        ("HEX", hx),
        ("RGB", rgb_str),
        ("HSL", hsl_str),
        ("Hyprland RGBA", hypr_str),
    ]
    items = []
    for label, val in formats:
        items.append(
            {
                "id": f"col:{val}",
                "title": val,
                "subtitle": f"Copy {label} value for {hx}",
                "badge": "COLOR",
                "glyph": "󰌁",
                "color_swatch": hx,
                "preview": {
                    "type": "color",
                    "title": hx.upper(),
                    "subtitle": f"{label} format",
                    "body": val,
                    "color_swatch": hx,
                    "meta": [[k, v] for k, v in formats],
                    "actions": [{"id": "copy", "label": f"Copy {label}", "hint": "↵"}],
                },
            }
        )
    print(json.dumps(items))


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
