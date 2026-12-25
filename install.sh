#!/usr/bin/env bash
# Per-user installer for ORBI
# Checks dependencies, links CLI & Quickshell UI, installs app icon/desktop entry,
# and initializes config.json on first run.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_BIN="${XDG_BIN_HOME:-$HOME/.local/bin}"
QS_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell"
ICON_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/256x256/apps"
APP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"

echo "==> 1/3 Checking required tools..."
missing=()
for cmd in python3 wl-copy wl-paste hyprctl; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
if ! command -v qs >/dev/null 2>&1 && ! command -v quickshell >/dev/null 2>&1; then
    missing+=("quickshell")
fi
if (( ${#missing[@]} > 0 )); then
    echo ""
    echo "Missing required tools: ${missing[*]}"
    echo ""
    echo "Install on Arch Linux:"
    echo "  sudo pacman -S --needed python wl-clipboard quickshell ttf-jetbrains-mono-nerd"
    exit 1
fi

if command -v fc-list >/dev/null 2>&1; then
    if ! fc-list : family | grep -qi "JetBrainsMono Nerd Font"; then
        echo "  Note: JetBrainsMono Nerd Font not detected (required for icons): sudo pacman -S --needed ttf-jetbrains-mono-nerd"
    fi
    if ! fc-list : family | grep -qi "Manrope"; then
        echo "  Note: Manrope font not detected (recommended UI font): yay -S ttf-manrope"
    fi
fi

echo "==> 2/3 Installing CLI symlink, Quickshell UI & app icon..."
chmod +x "$ROOT_DIR/bin/orbi" "$ROOT_DIR/daemon/orbid.py" "$ROOT_DIR/plugins/"*.py 2>/dev/null || true
mkdir -p "$LOCAL_BIN" "$QS_DIR"
ln -sf "$ROOT_DIR/bin/orbi" "$LOCAL_BIN/orbi"
ln -sfn "$ROOT_DIR/ui" "$QS_DIR/orbi"

if [[ -f "$ROOT_DIR/assets/icon.png" ]]; then
    mkdir -p "$ICON_DIR" "$APP_DIR"
    install -m 644 "$ROOT_DIR/assets/icon.png" "$ICON_DIR/orbi.png"
    cat > "$APP_DIR/orbi.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=ORBI
Comment=Fast Obsidian Command Palette & Application Launcher for Hyprland
Exec=$LOCAL_BIN/orbi
Icon=orbi
Terminal=false
Categories=Utility;System;
Keywords=launcher;command palette;clipboard;hyprland;wayland;
NoDisplay=true
EOF
fi

echo "==> 3/3 Initializing XDG config..."
ORBI_CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/orbi"
ORBI_CFG_FILE="$ORBI_CFG_DIR/config.json"
mkdir -p -m 700 "$ORBI_CFG_DIR"
chmod 700 "$ORBI_CFG_DIR" 2>/dev/null || true
if [[ ! -f "$ORBI_CFG_FILE" ]]; then
    if [[ -f "$ROOT_DIR/config.json" && "$(readlink -f "$ROOT_DIR/config.json")" != "$(readlink -f "$ORBI_CFG_FILE" 2>/dev/null || echo "$ORBI_CFG_FILE")" ]]; then
        install -m 600 "$ROOT_DIR/config.json" "$ORBI_CFG_FILE"
        echo "    Migrated existing config to $ORBI_CFG_FILE (0600)"
    elif [[ -f "$ROOT_DIR/config.example.json" ]]; then
        install -m 600 "$ROOT_DIR/config.example.json" "$ORBI_CFG_FILE"
        echo "    Created default config at $ORBI_CFG_FILE (0600)"
    fi
else
    chmod 600 "$ORBI_CFG_FILE" 2>/dev/null || true
fi

echo ""
echo "ORBI installed successfully!"
echo "  1. Start daemon     : $LOCAL_BIN/orbi daemon"
echo "  2. Toggle launcher  : $LOCAL_BIN/orbi"
echo "  3. Clipboard mode   : $LOCAL_BIN/orbi clipboard"
echo "  4. Window switcher  : $LOCAL_BIN/orbi windows"
echo "  5. dmenu mode       : printf 'A\\nB\\n' | $LOCAL_BIN/orbi --dmenu"
if [[ ":$PATH:" != *":$LOCAL_BIN:"* ]]; then
    echo ""
    echo "Tip: add ~/.local/bin to your PATH so you can just run 'orbi':"
    echo "  export PATH=\"\$HOME/.local/bin:\$PATH\""
fi
