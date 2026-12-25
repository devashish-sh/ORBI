"""XDG Desktop Application provider with smart categories, favorites, sorting, and sub-actions."""

from __future__ import annotations

import configparser
import os
from pathlib import Path
import re
import shlex
import subprocess

from db import StateDB
from fuzzy import fuzzy_score
from icons import IconResolver
from terminal import build_exec_argv, resolve_terminal

FIELD_CODE_RE = re.compile(r"%[fFuUdDnNickvm]")
IGNORED_CATS = {"qt", "kde", "gnome", "gtk", "application", "xfce", "core", "consoleonly"}


def _clean_exec(raw_exec: str) -> str:
    return FIELD_CODE_RE.sub("", raw_exec).replace("%%", "%").strip()


def _classify_category(app: dict, overrides: dict[str, str] | None = None) -> str:
    """Resolve an accurate, human-friendly category badge for any .desktop app."""
    if overrides:
        for key in (app["desktop_id"], app["name"]):
            if key in overrides:
                return str(overrides[key])

    cats = {c.lower() for c in app["categories"] if c and not c.lower().startswith("x-") and c.lower() not in IGNORED_CATS}
    blob = f"{app['name']} {app['generic']} {app['comment']} {app['exec'].split()[0]}".lower()

    if "webbrowser" in cats:
        return "Browser"
    if "terminalemulator" in cats:
        return "Terminal"
    if "filemanager" in cats:
        return "Files"
    if "music" in cats or any(w in blob for w in ("music", "spotify", "spotifast", "bytune")):
        return "Music"
    if any(w in blob for w in ("camera", "snapshot", "v4l2", "webcam")):
        return "Camera"
    if "mixer" in cats or "volume control" in blob or "pavucontrol" in blob:
        return "Audio"
    if cats & {"office", "wordprocessor", "spreadsheet", "presentation"} or "document viewer" in blob:
        return "Office"
    if cats & {"development", "ide", "building", "debugger", "database", "documentation"} or bool(
        re.search(r"\b(ide|openjdk|jshell|jconsole|pgadmin|dbeaver|vscode|antigravity)\b", blob)
    ) or "source code" in blob:
        return "Development"
    if "texteditor" in cats:
        return "Editor"
    if cats & {"video", "player", "audiovideo", "tv", "recorder"}:
        return "Media"
    if cats & {"graphics", "photography", "2dgraphics", "vectorgraphics"}:
        return "Graphics"
    if "game" in cats:
        return "Games"
    if "security" in cats or "passwords" in blob:
        return "Security"
    if cats & {"settings", "desktopsettings", "hardwaresettings"}:
        return "Settings"
    if cats & {"network", "filetransfer", "instantmessaging", "email", "remoteaccess"} or "localsend" in blob:
        return "Network"
    if cats & {"system", "monitor", "emulator"}:
        return "System"
    if cats & {"utility", "archiving", "compression", "accessibility", "maps"}:
        return "Utility"
    return "Terminal" if app["terminal"] else "App"


class AppsProvider:
    def __init__(
        self,
        db: StateDB,
        icons: IconResolver,
        config: dict,
        app_dirs: list[Path] | None = None,
    ) -> None:
        self.db = db
        self.icons = icons
        self.config = config
        self._custom_app_dirs = app_dirs
        self.apps: list[dict] = []
        self.by_id: dict[str, dict] = {}
        self._dir_snapshot: tuple = ()
        self.rescan()

    def _app_dirs(self) -> list[Path]:
        if self._custom_app_dirs is not None:
            return list(self._custom_app_dirs)
        xdg_data = os.environ.get("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":")
        return [
            Path.home() / ".local/share/applications",
            Path.home() / ".local/share/flatpak/exports/share/applications",
            Path("/var/lib/flatpak/exports/share/applications"),
            *(Path(d) / "applications" for d in xdg_data if d),
        ]

    def _snapshot_dirs(self) -> tuple:
        snap: list[tuple] = []
        for d in self._app_dirs():
            if not d.is_dir():
                snap.append((str(d), None, ()))
                continue
            try:
                dir_mtime = d.stat().st_mtime_ns
                files: list[tuple[str, int]] = []
                with os.scandir(d) as it:
                    for entry in it:
                        if not entry.name.endswith(".desktop"):
                            continue
                        try:
                            files.append((entry.name, entry.stat(follow_symlinks=True).st_mtime_ns))
                        except OSError:
                            continue
                files.sort()
                snap.append((str(d), dir_mtime, tuple(files)))
            except OSError:
                snap.append((str(d), None, ()))
        return tuple(snap)

    def check_for_changes(self) -> bool:
        """Return True and rescan if any watched application folder changed."""
        current = self._snapshot_dirs()
        if current == self._dir_snapshot:
            return False
        self.rescan()
        return True

    def rescan(self) -> None:
        dirs = self._app_dirs()
        self._dir_snapshot = self._snapshot_dirs()

        seen: set[str] = set()
        entries: list[dict] = []

        for d in dirs:
            if not d.is_dir():
                continue
            try:
                files = sorted(d.glob("*.desktop"))
            except OSError:
                continue
            for fp in files:
                desktop_id = fp.name
                if desktop_id in seen:
                    continue
                parsed = self._parse_desktop(fp, desktop_id)
                if parsed is not None:
                    seen.add(desktop_id)
                    entries.append(parsed)

        entries.sort(key=lambda a: a["name"].lower())
        self.apps = entries
        self.by_id = {a["id"]: a for a in entries}

    def _parse_desktop(self, path: Path, desktop_id: str) -> dict | None:
        cp = configparser.ConfigParser(interpolation=None, strict=False)
        try:
            cp.read(path, encoding="utf-8")
        except Exception:
            return None
        if not cp.has_section("Desktop Entry"):
            return None
        sec = cp["Desktop Entry"]
        if sec.get("Type", "") != "Application":
            return None
        if sec.get("NoDisplay", "").lower() == "true" or sec.get("Hidden", "").lower() == "true":
            return None
        name = sec.get("Name", "").strip()
        exec_cmd = _clean_exec(sec.get("Exec", ""))
        if not name or not exec_cmd:
            return None

        generic = sec.get("GenericName", "").strip()
        comment = sec.get("Comment", "").strip()
        keywords = sec.get("Keywords", "").replace(";", " ").strip()
        categories = [c for c in sec.get("Categories", "").split(";") if c]
        icon_name = sec.get("Icon", "").strip()
        icon_path = self.icons.resolve(icon_name)
        terminal = sec.get("Terminal", "").lower() == "true"
        workdir = sec.get("Path", "").strip()

        actions: list[dict] = []
        raw_actions = [a.strip() for a in sec.get("Actions", "").split(";") if a.strip()]
        for act in raw_actions:
            act_sec = f"Desktop Action {act}"
            if cp.has_section(act_sec):
                aname = cp[act_sec].get("Name", "").strip()
                aexec = _clean_exec(cp[act_sec].get("Exec", ""))
                if aname and aexec:
                    actions.append({"id": f"action:{act}", "label": aname, "exec": aexec})

        app = {
            "id": f"app:{desktop_id}",
            "desktop_id": desktop_id,
            "name": name,
            "generic": generic,
            "comment": comment,
            "keywords": keywords,
            "categories": categories,
            "exec": exec_cmd,
            "terminal": terminal,
            "workdir": workdir,
            "icon_name": icon_name,
            "icon_path": icon_path,
            "actions": actions,
            "desktop_path": str(path),
        }
        app["category"] = _classify_category(app, self.config.get("category_overrides"))
        return app

    def search(
        self,
        query: str,
        limit: int = 12,
        sort_mode: str = "frequent",
        favorites_only: bool = False,
    ) -> list[dict]:
        frec = self.db.get_frecency_map()
        favs = self.db.get_favorites()
        hidden = self.db.get_hidden()
        q = query.strip()
        scored: list[tuple[float, bool, float, dict]] = []

        for app in self.apps:
            if app["id"] in hidden:
                continue
            is_fav = app["id"] in favs
            if favorites_only and not is_fav:
                continue
            boost = frec.get(app["id"], 0.0)
            if not q:
                match_score = 1.0
            else:
                ql = q.lower()
                if len(ql) == 1:
                    # Single-char query: match start of app name or start of any word in name
                    name_low = app["name"].lower()
                    if name_low.startswith(ql):
                        match_score = 700.0
                    elif any(w.startswith(ql) for w in re.split(r"[\s\-_]+", name_low) if w):
                        match_score = 450.0
                    else:
                        continue
                else:
                    name_score = fuzzy_score(q, app["name"])
                    extra_score = 0.0
                    if len(ql) >= 3:
                        if app.get("generic"):
                            extra_score = max(
                                extra_score,
                                fuzzy_score(q, app["generic"], allow_subsequence=False) * 0.55,
                            )
                        if app.get("keywords"):
                            extra_score = max(
                                extra_score,
                                fuzzy_score(q, app["keywords"], allow_subsequence=False) * 0.45,
                            )
                    match_score = max(name_score, extra_score)
                    if match_score <= 0.0:
                        continue
            scored.append((match_score, is_fav, boost, app))

        if q:
            if sort_mode == "az":
                scored.sort(key=lambda x: x[3]["name"].lower())
            elif sort_mode == "za":
                scored.sort(key=lambda x: x[3]["name"].lower(), reverse=True)
            elif sort_mode == "favorites":
                scored.sort(key=lambda x: (not x[1], -x[0], -x[2], x[3]["name"].lower()))
            else:
                scored.sort(key=lambda x: (-(x[0] + x[2] + (25.0 if x[1] else 0.0)), x[3]["name"].lower()))
        else:
            if sort_mode == "az":
                scored.sort(key=lambda x: x[3]["name"].lower())
            elif sort_mode == "za":
                scored.sort(key=lambda x: x[3]["name"].lower(), reverse=True)
            elif sort_mode == "favorites":
                scored.sort(key=lambda x: (not x[1], -x[2], x[3]["name"].lower()))
            else:  # "frequent" (default)
                scored.sort(key=lambda x: (-x[2], not x[1], x[3]["name"].lower()))

        max_n = max(limit, len(scored)) if favorites_only else limit
        return [self._to_result(app, is_fav) for _, is_fav, _, app in scored[:max_n]]

    def _to_result(self, app: dict, is_fav: bool) -> dict:
        cat = app["category"]
        subtitle = app["comment"] or app["generic"] or app["exec"].split()[0]
        meta = [
            ["Category", cat],
            ["Command", app["exec"]],
            ["Desktop ID", app["desktop_id"]],
        ]
        if app["terminal"]:
            meta.append(["Runs in", resolve_terminal(self.config) or "(no terminal installed)"])

        preview_actions = [
            {"id": "launch", "label": "Launch", "hint": "↵"},
            {"id": "favorite", "label": "Unfavorite" if is_fav else "Favorite", "hint": "Ctrl+F"},
            {"id": "hide", "label": "Hide", "hint": "Ctrl+H"},
        ]
        for idx, act in enumerate(app["actions"][:3], start=1):
            preview_actions.append({"id": act["id"], "label": act["label"], "hint": f"Alt+{idx}"})

        return {
            "id": app["id"],
            "provider": "apps",
            "title": app["name"],
            "subtitle": subtitle,
            "badge": cat,
            "favorite": is_fav,
            "icon_path": app["icon_path"],
            "glyph": "󰣆",
            "preview": {
                "type": "app",
                "title": app["name"],
                "subtitle": f"{cat} · Favorited" if is_fav else cat,
                "body": app["comment"] or app["generic"] or f"Launch {app['name']}",
                "icon_path": app["icon_path"],
                "meta": meta,
                "actions": preview_actions,
            },
        }

    def execute(self, item_id: str, action: str = "launch") -> dict:
        app = self.by_id.get(item_id)
        if not app:
            return {"ok": False, "error": "Application not found"}

        if action == "favorite":
            now_fav = self.db.toggle_favorite(app["id"])
            return {
                "ok": True,
                "close": False,
                "refresh": True,
                "toast": f"♥ Added {app['name']} to Favorites" if now_fav else f"Removed {app['name']} from Favorites",
            }

        if action == "hide":
            self.db.hide_app(app["id"])
            return {
                "ok": True,
                "close": False,
                "refresh": True,
                "toast": f"Hidden {app['name']} (restore in Settings)",
            }

        cmd_str = app["exec"]
        if action.startswith("action:"):
            matched = False
            for act in app["actions"]:
                if act["id"] == action:
                    cmd_str = act["exec"]
                    matched = True
                    break
            if not matched:
                return {"ok": False, "close": False, "error": f"Unknown app action: {action}"}
        elif action not in ("default", "launch", "terminal"):
            return {"ok": False, "close": False, "error": f"Unsupported app action: {action}"}

        try:
            argv = shlex.split(cmd_str)
        except ValueError:
            argv = ["bash", "-c", cmd_str]

        cwd = app["workdir"] if app["workdir"] and os.path.isdir(app["workdir"]) else str(Path.home())
        try:
            if app["terminal"] or action == "terminal":
                argv = build_exec_argv(self.config, argv)
            subprocess.Popen(
                argv,
                cwd=cwd,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            self.db.record_use(app["id"])
            return {"ok": True, "close": True}
        except Exception as exc:
            return {"ok": False, "close": False, "error": str(exc), "toast": str(exc)}

    def list_hidden_apps(self) -> list[dict]:
        hidden = self.db.get_hidden()
        out = []
        for app in self.apps:
            if app["id"] in hidden:
                out.append({"id": app["id"], "name": app["name"], "category": app["category"]})
        out.sort(key=lambda x: x["name"].lower())
        return out
