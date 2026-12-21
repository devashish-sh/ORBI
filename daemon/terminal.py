"""Portable terminal detection & command-wrapping helpers for ORBI."""

from __future__ import annotations

import os
import shutil

_CANDIDATES = (
    "kitty",
    "foot",
    "alacritty",
    "ghostty",
    "wezterm",
    "konsole",
    "gnome-terminal",
    "xfce4-terminal",
    "xterm",
)


def resolve_terminal(config: dict | None = None) -> str:
    """Return the first available terminal emulator binary."""
    cfg_term = str((config or {}).get("terminal", "") or "").strip()
    if cfg_term and cfg_term.lower() != "auto" and shutil.which(cfg_term):
        return cfg_term

    env_term = os.environ.get("TERMINAL", "").strip()
    if env_term and shutil.which(env_term):
        return env_term

    for cand in _CANDIDATES:
        if shutil.which(cand):
            return cand
    return cfg_term or "kitty"


def build_exec_argv(config: dict | None, argv: list[str]) -> list[str]:
    """Wrap an executable argv list to run inside the resolved terminal."""
    term = resolve_terminal(config)
    base = os.path.basename(term)
    if base == "wezterm":
        return [term, "start", "--", *argv]
    if base == "gnome-terminal":
        return [term, "--", *argv]
    return [term, "-e", *argv]


def build_shell_hold_argv(config: dict | None, cmd: str) -> list[str]:
    """Run a shell command interactively inside the resolved terminal and keep it open on exit."""
    term = resolve_terminal(config)
    base = os.path.basename(term)
    if base in ("kitty", "foot", "alacritty", "konsole"):
        return [term, "--hold", "-e", "bash", "-ic", cmd]
    wrapped = f"{cmd}; printf '\\n[Done — press any key to close] '; read -rn1"
    return build_exec_argv(config, ["bash", "-ic", wrapped])
