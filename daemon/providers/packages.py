"""Arch Linux Package Search provider ('p:' prefix — local pacman sync databases)."""

from __future__ import annotations

import re
import shlex
import shutil
import subprocess

from terminal import build_shell_hold_argv

# Official Arch Linux / ALPM package name pattern (must not start with '-')
VALID_PKG_NAME_RE = re.compile(r"^[a-z0-9@._+][a-z0-9@._+-]{0,127}$")


def is_valid_package_name(name: str) -> bool:
    return bool(VALID_PKG_NAME_RE.fullmatch(name))


class PackagesProvider:
    def __init__(self, config: dict) -> None:
        self.config = config
        self.helper = "yay" if shutil.which("yay") else ("paru" if shutil.which("paru") else "")

    def search(self, query: str, limit: int = 20) -> list[dict]:
        q = query.strip()
        if len(q) < 2:
            return [
                {
                    "id": "pkg_help",
                    "provider": "packages",
                    "title": "Type at least 2 characters to search Arch packages",
                    "subtitle": "Searches local pacman sync databases (official repos; AUR is not queried)",
                    "badge": "ARCH",
                    "icon_path": "",
                    "glyph": "󰏖",
                    "preview": {
                        "type": "package",
                        "title": "Arch Package Search",
                        "subtitle": "pacman -Ss (local sync databases)",
                        "body": "Examples:\n  p: neovim\n  p: btop\n  p: quickshell\n\nEnter installs available or inspects installed packages · Shift+Enter inspects info · Alt+1 removes an installed package.",
                        "meta": [
                            ["Search", "pacman -Ss (official repos)"],
                            ["Install Helper", self.helper or "sudo pacman"],
                        ],
                        "actions": [],
                    },
                }
            ]

        pkgs = self._run_pacman_search(q, limit)
        if not pkgs:
            return [
                {
                    "id": "pkg_none",
                    "provider": "packages",
                    "title": f"No packages matching '{q}'",
                    "subtitle": "Try another package name",
                    "badge": "ARCH",
                    "icon_path": "",
                    "glyph": "󰏖",
                    "preview": {
                        "type": "package",
                        "title": "No Matches",
                        "subtitle": q,
                        "body": f"No official packages matched '{q}'.",
                        "meta": [],
                        "actions": [],
                    },
                }
            ]

        results: list[dict] = []
        for p in pkgs[:limit]:
            installed = p["installed"]
            badge = "INSTALLED" if installed else p["repo"].upper()
            actions = (
                [
                    {"id": "info", "label": "Inspect Info", "hint": "↵"},
                    {"id": "remove", "label": "Remove Package", "hint": "Alt+1"},
                ]
                if installed
                else [
                    {"id": "install", "label": "Install Package", "hint": "↵"},
                    {"id": "info", "label": "Inspect Info", "hint": "Shift+↵"},
                ]
            )
            results.append(
                {
                    "id": f"pkg:{p['repo']}/{p['name']}:{'1' if installed else '0'}",
                    "provider": "packages",
                    "title": p["name"],
                    "subtitle": p["desc"] or f"{p['repo']} · {p['version']}",
                    "badge": badge,
                    "icon_path": "",
                    "glyph": "󰏖",
                    "preview": {
                        "type": "package",
                        "title": p["name"],
                        "subtitle": f"{p['repo']} · v{p['version']}",
                        "body": p["desc"] or "Arch Linux package",
                        "meta": [
                            ["Repository", p["repo"]],
                            ["Version", p["version"]],
                            ["Status", "Installed" if installed else "Available"],
                        ],
                        "actions": actions,
                    },
                }
            )
        return results

    def _run_pacman_search(self, query: str, limit: int) -> list[dict]:
        # Fast local sync DB search (0 network latency!)
        try:
            r = subprocess.run(["pacman", "-Ss", query], capture_output=True, text=True, timeout=2.0)
            if r.returncode != 0:
                return []
        except Exception:
            return []

        lines = r.stdout.splitlines()
        out: list[dict] = []
        i = 0
        q_low = query.lower()
        while i < len(lines):
            hdr = lines[i]
            if not hdr or hdr.startswith(" "):
                i += 1
                continue
            desc = lines[i + 1].strip() if (i + 1 < len(lines) and lines[i + 1].startswith(" ")) else ""
            i += 2 if desc else 1

            parts = hdr.split()
            if not parts or "/" not in parts[0]:
                continue
            repo, name = parts[0].split("/", 1)
            version = parts[1] if len(parts) > 1 else ""
            installed = "[installed" in hdr
            rank = 0 if name.lower() == q_low else (1 if name.lower().startswith(q_low) else 2)
            out.append(
                {
                    "repo": repo,
                    "name": name,
                    "version": version,
                    "desc": desc,
                    "installed": installed,
                    "rank": rank,
                }
            )

        out.sort(key=lambda p: (p["rank"], not p["installed"], p["name"]))
        return out[:limit]

    def execute(self, item_id: str, action: str = "default") -> dict:
        if action not in ("default", "install", "info", "alt", "remove"):
            return {"ok": False, "close": False, "error": f"Unsupported package action: {action}"}
        if item_id in ("pkg_help", "pkg_none"):
            return {"ok": True, "close": False}
        try:
            _, repo_name, inst_flag = item_id.split(":", 2)
            _repo, name = repo_name.split("/", 1)
            installed = inst_flag == "1"
        except ValueError:
            return {"ok": False, "close": False, "error": "Invalid package id"}

        if not is_valid_package_name(name):
            return {"ok": False, "close": False, "error": f"Rejected unsafe package name: {name!r}"}

        quoted = shlex.quote(name)
        if action == "remove":
            if not installed:
                return {"ok": False, "close": False, "error": f"Package '{name}' is not installed"}
            cmd = f"sudo pacman -Rns -- {quoted}"
        elif action in ("info", "alt") or installed:
            # Plain Enter on an installed package safely inspects info; removal requires explicit 'remove'.
            cmd = f"pacman -Si -- {quoted} || pacman -Qi -- {quoted}"
        else:
            cmd = f"{self.helper} -S -- {quoted}" if self.helper else f"sudo pacman -S -- {quoted}"

        try:
            subprocess.Popen(
                build_shell_hold_argv(self.config, cmd),
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            return {"ok": True, "close": True}
        except Exception as exc:
            return {"ok": False, "close": False, "error": str(exc), "toast": str(exc)}
