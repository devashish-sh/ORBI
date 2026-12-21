"""Fast XDG icon theme resolver with in-memory indexing."""

from __future__ import annotations

import configparser
import os
from pathlib import Path


PREFERRED_EXTS = {".svg": 3, ".png": 2, ".xpm": 1, ".webp": 2}
SIZE_PRIORITY = {
    "scalable": 100,
    "128x128": 95,
    "96x96": 92,
    "64x64": 90,
    "48x48": 88,
    "256x256": 85,
    "32x32": 70,
    "24x24": 50,
    "22x22": 45,
    "16x16": 30,
    "symbolic": 20,
}


def _detect_icon_theme() -> list[str]:
    themes: list[str] = []
    # Check GTK3/GTK4 settings.ini
    for rel in (".config/gtk-3.0/settings.ini", ".config/gtk-4.0/settings.ini"):
        p = Path.home() / rel
        if p.is_file():
            try:
                cp = configparser.ConfigParser(interpolation=None)
                cp.read(p, encoding="utf-8")
                t = cp.get("Settings", "gtk-icon-theme-name", fallback="").strip()
                if t and t not in themes:
                    themes.append(t)
            except Exception:
                pass
    # Check kdeglobals
    kde = Path.home() / ".config/kdeglobals"
    if kde.is_file():
        try:
            for line in kde.read_text(encoding="utf-8", errors="ignore").splitlines():
                if line.startswith("Theme="):
                    t = line.split("=", 1)[1].strip()
                    if t and t not in themes:
                        themes.append(t)
        except Exception:
            pass

    for fallback in ("Papirus-Dark", "Papirus", "breeze-dark", "breeze", "Adwaita", "hicolor"):
        if fallback not in themes:
            themes.append(fallback)
    return themes


class IconResolver:
    def __init__(self) -> None:
        self._index: dict[str, tuple[int, str]] = {}
        self.rebuild()

    def rebuild(self) -> None:
        self._index.clear()
        themes = _detect_icon_theme()
        xdg_data = os.environ.get("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":")
        icon_roots = [
            Path.home() / ".local/share/icons",
            Path.home() / ".icons",
            *(Path(d) / "icons" for d in xdg_data if d),
        ]

        # Walk themes in priority order (higher priority = higher rank score)
        total_themes = len(themes)
        for idx, theme in enumerate(themes):
            theme_bonus = (total_themes - idx) * 1000
            for root in icon_roots:
                tdir = root / theme
                if not tdir.is_dir():
                    continue
                self._scan_theme_dir(tdir, theme_bonus)

        # Also scan /usr/share/pixmaps and flatpak icons
        for pdir in (
            Path("/usr/share/pixmaps"),
            Path.home() / ".local/share/flatpak/exports/share/icons/hicolor",
            Path("/var/lib/flatpak/exports/share/icons/hicolor"),
        ):
            if pdir.is_dir():
                self._scan_theme_dir(pdir, 100)

    def _scan_theme_dir(self, base: Path, theme_bonus: int) -> None:
        # Fast os.walk with category preference (apps > categories > actions > devices)
        for dirpath, _dirnames, filenames in os.walk(base, followlinks=False):
            rel = dirpath[len(str(base)):]
            size_score = 40
            for key, sc in SIZE_PRIORITY.items():
                if key in rel:
                    size_score = sc
                    break
            cat_bonus = 60 if "/apps" in rel or rel.endswith("apps") else (20 if "/places" in rel or "/devices" in rel else 0)
            for fn in filenames:
                ext = os.path.splitext(fn)[1].lower()
                ext_score = PREFERRED_EXTS.get(ext)
                if ext_score is None:
                    continue
                stem = os.path.splitext(fn)[0].lower()
                rank = theme_bonus + cat_bonus + size_score + ext_score
                prev = self._index.get(stem)
                if prev is None or rank > prev[0]:
                    self._index[stem] = (rank, os.path.join(dirpath, fn))

    def resolve(self, icon_name: str) -> str:
        if not icon_name:
            return ""
        # Already an absolute file path
        if icon_name.startswith("/"):
            return icon_name if os.path.isfile(icon_name) else ""
        key = icon_name.strip().lower()
        hit = self._index.get(key)
        if hit:
            return hit[1]
        # Try stripping extension if icon field included .png/.svg
        stem = os.path.splitext(key)[0]
        hit = self._index.get(stem)
        if hit:
            return hit[1]
        # Try common fallbacks (e.g., org.foo.Bar -> bar)
        if "." in stem:
            tail = stem.rsplit(".", 1)[-1]
            hit = self._index.get(tail)
            if hit:
                return hit[1]
        return ""
