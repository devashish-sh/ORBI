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


class TerminalNotFoundError(RuntimeError):
    """Raised when no configured or supported terminal emulator is available on PATH."""


def resolve_terminal(config: dict | None = None) -> str | None:
    """Return the first available terminal emulator binary, or None if none is installed."""
    cfg_term = str((config or {}).get("terminal", "") or "").strip()
    if cfg_term and cfg_term.lower() != "auto" and shutil.which(cfg_term):
        return cfg_term

    env_term = os.environ.get("TERMINAL", "").strip()
    if env_term and shutil.which(env_term):
        return env_term

    for cand in _CANDIDATES:
        if shutil.which(cand):
            return cand
    return None


def require_terminal(config: dict | None = None) -> str:
    term = resolve_terminal(config)
    if not term:
        cfg_term = str((config or {}).get("terminal", "") or "").strip()
        hint = f" (configured: {cfg_term!r})" if cfg_term and cfg_term.lower() != "auto" else ""
        raise TerminalNotFoundError(
            f"No supported terminal emulator found on PATH{hint}. "
            "Install a terminal (e.g. kitty, foot, alacritty, ghostty) or set 'terminal' in config.json."
        )
    return term


def build_exec_argv(config: dict | None, argv: list[str]) -> list[str]:
    """Wrap an executable argv list to run inside the resolved terminal."""
    term = require_terminal(config)
    base = os.path.basename(term)
    if base == "wezterm":
        return [term, "start", "--", *argv]
    if base == "gnome-terminal":
        return [term, "--", *argv]
    return [term, "-e", *argv]


def build_shell_hold_argv(config: dict | None, cmd: str) -> list[str]:
    """Run a shell command interactively inside the resolved terminal and keep it open on exit."""
    term = require_terminal(config)
    base = os.path.basename(term)
    if base in ("kitty", "foot", "alacritty", "konsole"):
        return [term, "--hold", "-e", "bash", "-ic", cmd]
    wrapped = f"{cmd}; printf '\\n[Done — press any key to close] '; read -rn1"
    return build_exec_argv(config, ["bash", "-ic", wrapped])
