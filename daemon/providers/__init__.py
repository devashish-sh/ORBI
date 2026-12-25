"""Provider router for ORBI prefix modes & universal search."""

from __future__ import annotations

from pathlib import Path

from db import StateDB
from icons import IconResolver
from providers.apps import AppsProvider
from providers.calc import CalcProvider
from providers.clipboard import ClipboardProvider
from providers.emoji import EmojiProvider
from providers.packages import PackagesProvider
from providers.plugins import PluginsProvider
from providers.web_shell import WebShellProvider


class ProviderRouter:
    def __init__(self, root_dir: Path, db: StateDB, icons: IconResolver, config: dict) -> None:
        self.config = config
        self.apps = AppsProvider(db, icons, config)
        self.clipboard = ClipboardProvider(db, config)
        self.calc = CalcProvider()
        self.windows = WindowsProvider(icons)
        self.emoji = EmojiProvider()
        self.web_shell = WebShellProvider(config)
        self.packages = PackagesProvider(config)
        self.plugins = PluginsProvider(root_dir / "plugins", config)

    def reload_config(self, config: dict) -> None:
        self.config = config
        self.apps.config = config
        self.clipboard.config = config
        self.web_shell.config = config
        self.packages.config = config
        self.plugins.config = config
        self.plugins.discover()

    def query(self, raw_text: str, sort_mode: str | None = None) -> tuple[dict, list[dict]]:
        text = raw_text or ""
        limit = int(self.config.get("max_results", 10))
        eff_sort = sort_mode or str(self.config.get("sort_mode", "frequent"))

        # Prefix-routed providers
        if text.lower().startswith("f:"):
            return (
                {"id": "favorites", "label": "FAVORITES", "glyph": "♥", "hint": "↵ Open · Shift+↵ Terminal · Ctrl+F Unfavorite"},
                self.apps.search(text[2:], limit=50, sort_mode=eff_sort, favorites_only=True),
            )
        if text.startswith(":"):
            return (
                {"id": "clipboard", "label": "CLIPBOARD", "glyph": "󰅌", "hint": "↵ Copy · Shift+↵ Pin · Del Delete"},
                self.clipboard.search(text[1:], limit=30),
            )
        if text.startswith("="):
            return (
                {"id": "calc", "label": "CALC", "glyph": "󰃬", "hint": "↵ Copy answer · Esc Close"},
                self.calc.evaluate(text[1:], explicit=True),
            )
        if text.startswith("@"):
            return (
                {"id": "windows", "label": "WINDOWS", "glyph": "󱂬", "hint": "↵ Focus · Shift+↵ Move here · Del Close"},
                self.windows.search(text[1:], limit=25),
            )
        if text.startswith("."):
            return (
                {"id": "emoji", "label": "EMOJI & ICONS", "glyph": "✨", "hint": "↵ Copy glyph · Esc Close"},
                self.emoji.search(text[1:], limit=30),
            )
        if text.startswith(">"):
            return (
                {"id": "shell", "label": "SHELL", "glyph": "", "hint": "↵ Background · Shift+↵ Terminal"},
                self.web_shell.search_shell(text),
            )
        if text.startswith("!") or text.startswith("?"):
            return (
                {"id": "web", "label": "WEB", "glyph": "󰖟", "hint": "↵ Open in browser · Esc Close"},
                self.web_shell.search_web(text),
            )
        if text.lower().startswith("p:"):
            return (
                {"id": "packages", "label": "ARCH PKGS", "glyph": "󰏖", "hint": "↵ Info / Install · Shift+↵ Inspect · Alt+1 Remove"},
                self.packages.search(text[2:], limit=20),
            )
        if text.startswith(";"):
            return (
                {"id": "plugins", "label": "PLUGINS", "glyph": "󰚩", "hint": "↵ Run plugin action · Esc Close"},
                self.plugins.search(text[1:], limit=25),
            )

        # Default universal search: Auto-math + Apps (+ Web fallback when zero app matches)
        items: list[dict] = []
        calc_hits = self.calc.evaluate(text, explicit=False)
        if calc_hits:
            items.extend(calc_hits)

        app_limit = max(len(self.apps.apps), 200) if not text.strip() else max(limit, 50)
        app_hits = self.apps.search(text, limit=app_limit, sort_mode=eff_sort, favorites_only=False)
        items.extend(app_hits)

        return (
            {"id": "apps", "label": "APPS", "glyph": "󰣆", "hint": "↵ Open · Ctrl+F Favorite · Ctrl+H Hide · : Clip · @ Win · Ctrl+, Settings"},
            items,
        )

    def execute(self, provider: str, item_id: str, action: str = "default") -> dict:
        if provider == "apps":
            return self.apps.execute(item_id, "terminal" if action == "alt" else action)
        if provider == "clipboard":
            return self.clipboard.execute(item_id, action)
        if provider == "calc":
            return self.calc.execute(item_id, action)
        if provider == "windows":
            return self.windows.execute(item_id, action)
        if provider == "emoji":
            return self.emoji.execute(item_id, action)
        if provider == "web":
            return self.web_shell.execute_web(item_id, action)
        if provider == "shell":
            return self.web_shell.execute_shell(item_id, action)
        if provider == "packages":
            return self.packages.execute(item_id, action)
        if provider == "plugins":
            return self.plugins.execute(item_id, action)
        return {"ok": False, "error": f"Unknown provider: {provider}"}


# Deferred import to keep top clean
from providers.windows import WindowsProvider  # noqa: E402
