"""Web Search & Bangs (!g, !yt, !aw, !gh, !aur, ?query) + Shell Command Runner (>cmd)."""

from __future__ import annotations

import shutil
import subprocess
import urllib.parse

from terminal import build_shell_hold_argv, resolve_terminal


class WebShellProvider:
    def __init__(self, config: dict) -> None:
        self.config = config

    # ---------- Web Search & Bangs ----------
    def search_web(self, raw: str) -> list[dict]:
        bangs: dict[str, dict] = self.config.get("web_bangs", {})
        default_url: str = self.config.get("default_web_engine", "https://www.google.com/search?q={query}")

        if raw.startswith("!"):
            body = raw[1:]
            parts = body.split(None, 1)
            key = parts[0].lower() if parts else ""
            term = parts[1].strip() if len(parts) > 1 else ""

            if key in bangs:
                b = bangs[key]
                url = b["url"].replace("{query}", urllib.parse.quote_plus(term)) if term else b["url"].split("?")[0]
                return [
                    {
                        "id": f"web:{url}",
                        "provider": "web",
                        "title": f"Search {b['name']}: {term}" if term else f"Open {b['name']}",
                        "subtitle": url,
                        "badge": f"!{key.upper()}",
                        "icon_path": "",
                        "glyph": "󰖟",
                        "preview": {
                            "type": "command",
                            "title": b["name"],
                            "subtitle": f"Bang !{key}",
                            "body": url,
                            "meta": [["Engine", b["name"]], ["Query", term or "(home page)"]],
                            "actions": [{"id": "open", "label": "Open in Browser", "hint": "↵"}],
                        },
                    }
                ]

            # Show matching bangs as hints
            items: list[dict] = []
            for k, b in bangs.items():
                if not key or k.startswith(key) or key in b["name"].lower():
                    items.append(
                        {
                            "id": f"web_hint:!{k} ",
                            "provider": "web",
                            "title": f"!{k}  —  {b['name']}",
                            "subtitle": f"Type !{k} <query> to search {b['name']}",
                            "badge": "BANG",
                            "icon_path": "",
                            "glyph": "󰖟",
                            "preview": {
                                "type": "command",
                                "title": f"!{k} ({b['name']})",
                                "subtitle": "Web Search Bang",
                                "body": b["url"],
                                "meta": [["Prefix", f"!{k} <query>"], ["URL", b["url"]]],
                                "actions": [{"id": "fill", "label": "Use Bang", "hint": "↵"}],
                            },
                        }
                    )
            return items

        # '?' direct web search
        term = raw[1:].strip() if raw.startswith("?") else raw.strip()
        if not term:
            return [
                {
                    "id": "web_hint:? ",
                    "provider": "web",
                    "title": "Type a query to search the web",
                    "subtitle": "Or use bangs: !g · !yt · !aw · !gh · !aur · !rd · !ddg · !w",
                    "badge": "WEB",
                    "icon_path": "",
                    "glyph": "󰖟",
                    "preview": {
                        "type": "text",
                        "title": "Web Search & Bangs",
                        "subtitle": "Search directly from ORBI",
                        "body": "\n".join(f"  !{k:<4} -> {b['name']}" for k, b in bangs.items()),
                        "meta": [["Quick Search", "? <query>"]],
                        "actions": [],
                    },
                }
            ]

        items = []
        primary_url = default_url.replace("{query}", urllib.parse.quote_plus(term))
        items.append(
            {
                "id": f"web:{primary_url}",
                "provider": "web",
                "title": f"Search Web: {term}",
                "subtitle": primary_url,
                "badge": "WEB",
                "icon_path": "",
                "glyph": "󰖟",
                "preview": {
                    "type": "command",
                    "title": "Web Search",
                    "subtitle": term,
                    "body": primary_url,
                    "meta": [["Query", term]],
                    "actions": [{"id": "open", "label": "Open in Browser", "hint": "↵"}],
                },
            }
        )
        for k in ("aw", "gh", "yt", "aur"):
            if k in bangs:
                b = bangs[k]
                u = b["url"].replace("{query}", urllib.parse.quote_plus(term))
                items.append(
                    {
                        "id": f"web:{u}",
                        "provider": "web",
                        "title": f"Search {b['name']}: {term}",
                        "subtitle": u,
                        "badge": f"!{k.upper()}",
                        "icon_path": "",
                        "glyph": "󰖟",
                        "preview": {
                            "type": "command",
                            "title": b["name"],
                            "subtitle": term,
                            "body": u,
                            "meta": [["Engine", b["name"]], ["Query", term]],
                            "actions": [{"id": "open", "label": "Open in Browser", "hint": "↵"}],
                        },
                    }
                )
        return items

    def execute_web(self, item_id: str, action: str = "open") -> dict:
        if action not in ("default", "open", "alt"):
            return {"ok": False, "close": False, "error": f"Unsupported web action: {action}"}
        if item_id.startswith("web_hint:"):
            return {"ok": True, "close": False, "set_query": item_id.split(":", 1)[1]}
        url = item_id.split(":", 1)[1]
        if not (url.startswith("https://") or url.startswith("http://")):
            return {"ok": False, "close": False, "error": "Only http/https URLs are allowed"}
        browser = self.config.get("browser", "xdg-open")
        try:
            subprocess.Popen(
                [browser, url],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            return {"ok": True, "close": True}
        except Exception as exc:
            return {"ok": False, "close": False, "error": str(exc), "toast": str(exc)}

    # ---------- Shell Command Runner ('>' prefix) ----------
    def search_shell(self, raw: str) -> list[dict]:
        cmd = raw[1:].strip() if raw.startswith(">") else raw.strip()
        term = resolve_terminal(self.config) or "terminal"
        if not cmd:
            return [
                {
                    "id": "shell_help",
                    "provider": "shell",
                    "title": "Run any shell command",
                    "subtitle": f"Enter runs in background · Shift+Enter runs interactively in {term}",
                    "badge": "SHELL",
                    "icon_path": "",
                    "glyph": "",
                    "preview": {
                        "type": "command",
                        "title": "Shell Command Runner",
                        "subtitle": f"Interactive terminal: {term}",
                        "body": "Examples:\n  > htop   (Shift+Enter)\n  > hyprctl reload\n  > systemctl --user status",
                        "meta": [["Background", "Enter"], ["In Terminal", "Shift+Enter"]],
                        "actions": [],
                    },
                }
            ]

        first_bin = cmd.split()[0]
        resolved = shutil.which(first_bin) or "(shell builtin / expression)"
        return [
            {
                "id": f"shell:{cmd}",
                "provider": "shell",
                "title": cmd,
                "subtitle": f"Run in background · Shift+Enter opens in {term}",
                "badge": "RUN",
                "icon_path": "",
                "glyph": "",
                "preview": {
                    "type": "command",
                    "title": "Run Shell Command",
                    "subtitle": resolved,
                    "body": f"$ {cmd}",
                    "meta": [
                        ["Command", cmd],
                        ["Binary", resolved],
                        ["Terminal", term],
                    ],
                    "actions": [
                        {"id": "run", "label": "Run Background", "hint": "↵"},
                        {"id": "alt", "label": f"Run in {term}", "hint": "Shift+↵"},
                    ],
                },
            },
            {
                "id": f"shell_term:{cmd}",
                "provider": "shell",
                "title": f"Run in {term}: {cmd}",
                "subtitle": "Opens interactive terminal and holds output open on exit",
                "badge": "TERM",
                "icon_path": "",
                "glyph": "",
                "preview": {
                    "type": "command",
                    "title": f"Run in {term}",
                    "subtitle": resolved,
                    "body": f"$ {cmd}",
                    "meta": [["Terminal", term], ["Hold", "Yes"]],
                    "actions": [{"id": "term", "label": f"Run in {term}", "hint": "↵"}],
                },
            },
        ]

    def execute_shell(self, item_id: str, action: str = "run") -> dict:
        if action not in ("default", "run", "alt", "term"):
            return {"ok": False, "close": False, "error": f"Unsupported shell action: {action}"}
        if item_id == "shell_help":
            return {"ok": True, "close": False}
        in_term = item_id.startswith("shell_term:") or action in ("alt", "term")
        cmd = item_id.split(":", 1)[1]
        try:
            if in_term:
                subprocess.Popen(
                    build_shell_hold_argv(self.config, cmd),
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    start_new_session=True,
                )
            else:
                subprocess.Popen(
                    ["bash", "-c", cmd],
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    start_new_session=True,
                )
            return {"ok": True, "close": True}
        except Exception as exc:
            return {"ok": False, "close": False, "error": str(exc), "toast": str(exc)}
