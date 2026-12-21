#!/usr/bin/env bash
# Per-user uninstaller for ORBI
set -euo pipefail

LOCAL_BIN="${XDG_BIN_HOME:-$HOME/.local/bin}"
QS_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell"
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}"

"$LOCAL_BIN/orbi" quit 2>/dev/null || true
rm -f "$LOCAL_BIN/orbi" "$QS_DIR/orbi"
rm -f "$DATA_DIR/applications/orbi.desktop" "$DATA_DIR/icons/hicolor/256x256/apps/orbi.png"

echo "ORBI removed (config.json and SQLite history preserved)."
