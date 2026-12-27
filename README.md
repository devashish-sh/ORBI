<p align="center">
  <img src="assets/banner-dark.jpg" alt="ORBI — resident command palette for Hyprland" width="100%" />
</p>

<p align="center">
  <strong>A resident command palette and application launcher for Hyprland.</strong><br/>
  Launch applications, switch windows, search the web, calculate, manage clipboard history, run shell commands, and extend your workflow with plugins — from one keyboard-first interface.
</p>

<p align="center">
  <a href="https://github.com/devashish-sh/ORBI/actions/workflows/ci.yml"><img src="https://github.com/devashish-sh/ORBI/actions/workflows/ci.yml/badge.svg" alt="ORBI CI" /></a>
  <img src="https://img.shields.io/badge/Platform-Hyprland%20%2F%20Wayland-1793d1?style=flat-square" alt="Hyprland and Wayland" />
  <img src="https://img.shields.io/badge/UI-Quickshell%20%2F%20Qt%20Quick-89b4fa?style=flat-square" alt="Quickshell and Qt Quick" />
  <img src="https://img.shields.io/badge/Backend-Python%203-f97316?style=flat-square" alt="Python 3" />
  <img src="https://img.shields.io/badge/Storage-SQLite-4479a1?style=flat-square" alt="SQLite" />
  <img src="https://img.shields.io/badge/License-MIT-a855f7?style=flat-square" alt="MIT License" />
</p>

<p align="center">
  <a href="#features">Features</a> · <a href="#screenshots--demo">Screenshots</a> · <a href="#installation">Installation</a> · <a href="#usage">Usage</a> · <a href="#plugins">Plugins</a> · <a href="#security--privacy">Security</a> · <a href="#troubleshooting">Troubleshooting</a> · <a href="#roadmap">Roadmap</a>
</p>

---

## What is ORBI?

ORBI started as an application launcher and grew into a resident command palette for the **Hyprland Wayland desktop**. It combines application discovery, contextual search providers, quick actions, a live preview panel, and a configurable interface.

ORBI is built around two cooperating processes:

- **Python asyncio daemon** — indexes desktop applications and icons, routes provider queries, manages SQLite state, watches the Wayland clipboard, and exposes a local JSON-lines Unix socket.
- **Quickshell / Qt Quick interface** — renders the overlay, search field, result list, previews, settings, keyboard interactions, and visual effects.

The project is under active development. Compatibility, security hardening, packaging, and independent testing are ongoing work. Read the limitations below before installing.

## Screenshots & Demo

### Main launcher

<p align="center">
  <img src="assets/screenshots/orbi-main.png" alt="ORBI main launcher with live preview and Aura border animation" width="90%" />
</p>

### Live preview and search modes

<p align="center">
  <img src="assets/screenshots/orbi-preview.png" alt="ORBI Arch package search with live preview panel" width="90%" />
</p>

### Settings and visual styles

<p align="center">
  <img src="assets/screenshots/orbi-settings.png" alt="ORBI Settings panel with clipboard privacy controls, borders, and Aura animation" width="90%" />
</p>

### Demo video

**Demo video coming soon.** A walkthrough will be linked here once a verified recording is available.

Suggested walkthrough: open launcher → app search → preview pane → clipboard → calculator → window switcher → web bangs → plugin action → settings → close.

---

## Features

### Application launcher

- Scans XDG `.desktop` application entries (including Flatpak exports) and watches application folders automatically so newly installed or removed apps appear without restarting.
- Fuzzy and 1-typo-tolerant search across app names, generic descriptions, and keywords, with category badges and icon resolution.
- Favorites, hidden apps, and frecency-based ordering stored locally.
- Supports desktop-entry actions (`Alt+1..3` or click in preview).
- Uninstall installed applications directly from the preview drawer or via `Ctrl + Shift + U` (detects Arch `pacman`/AUR packages, Flatpaks, and user-local `.desktop` entries, and runs interactively in your terminal for confirmation).
- Launches terminal applications in your detected or configured terminal emulator.

### Command palette modes

| Prefix | Mode | Purpose |
|---|---|---|
| *(none)* | Apps | Search and launch desktop applications |
| `f:` | Favorites | Show favorited applications |
| `:` | Clipboard | Search clipboard text and PNG image history |
| `@` | Windows | Find, focus, move, or close Hyprland windows |
| `=` | Calculator | Evaluate expressions and convert units |
| `.` | Emoji & glyphs | Search emoji, symbols, and bundled Nerd Font glyphs |
| `!` / `?` | Web | Search configured engines using bangs |
| `>` | Shell | Run a command in the background or an interactive terminal |
| `p:` | Arch packages | Search local pacman sync databases; launch install/remove/info commands |
| `;` | Plugins | Query and execute executable scripts in the plugins directory |

### Calculator and conversions

The calculator parses a restricted Python AST and supports arithmetic, selected mathematical functions, constants, percentages, base conversions, and common unit conversions. It does not use Python's `eval()`.

Examples:

```text
= 24 * 18 + 5
= sqrt(144)
= 25% of 400
= 10 km to mi
= 37 c to f
= 255 to hex
```

### Clipboard history

- Watches Wayland clipboard text and PNG image selections through `wl-paste`.
- Stores clipboard entries in a local SQLite database and image cache.
- Supports search, preview, pinning, deletion, and clearing.

**Privacy note:** clipboard monitoring is **opt-in** (`"clipboard_watch": false` in `config.example.json`) and can be toggled live or cleared in one click inside **Settings**. Password-manager clipboard hints (`x-kde-passwordManagerHint`) are skipped automatically, unpinned items support TTL expiration (`clipboard_ttl_days`), and local SQLite/image cache files are locked to `0700` / `0600` owner-only permissions (without application-level encryption).

### Hyprland window switcher

- Lists mapped Hyprland clients.
- Searches window title, class, and workspace.
- Supports focus, move-to-active-workspace, and close actions.

### Web search

- Configurable default search engine.
- Search bangs are defined in `config.json`, with example shortcuts for Google, YouTube, Arch Wiki, GitHub, AUR, Reddit, DuckDuckGo, and Wikipedia.
- Opens the generated URL using the configured browser command.

### Shell runner

The shell mode can execute arbitrary commands as the current user. It is powerful and intentionally unrestricted. Treat commands as if you typed them into a terminal. Do not paste untrusted commands into this mode.

### Arch package helper

- Queries the local pacman sync databases with `pacman -Ss`.
- Displays available package metadata and installed status.
- Opens terminal commands for package information, installation, or removal.

**Current scope:** despite detecting `yay` or `paru`, the current search implementation calls `pacman -Ss`; AUR results are not independently queried yet. Package operations require the user's normal system authorization (often sudo).

### Plugin system

Executable scripts placed in `plugins/` can contribute search results and actions. ORBI invokes plugin scripts as the current user. Install only plugins you trust and inspect their source before enabling them.

### dmenu-compatible mode

ORBI provides a stdin/stdout selector intended as a drop-in interface for simple dmenu-style scripts:

```bash
printf 'One\nTwo\nThree\n' | orbi --dmenu -p "Choose"
```

---

## Installation

### Supported environment & minimum versions

| Dependency | Minimum / Tested | Notes |
|---|---|---|
| **Hyprland** | `0.57+` (Lua config) | Tested on `0.57.2`; window provider falls back to legacy `hyprctl dispatch` on `< 0.57` |
| **Quickshell** | `0.3+` (`qs` / `quickshell`) | Available in Arch `extra` |
| **Python** | `3.11+` | Standard library only (no `pip` packages) |
| **wl-clipboard** | Any (`wl-copy`, `wl-paste`) | Required for clipboard copy/history |
| **JetBrainsMono Nerd Font** | Any | Required for UI icons and glyphs |

Other Linux distributions and non-Hyprland Wayland compositors are **not yet validated**.

### 1. Install dependencies (Arch Linux)

Quickshell and the required Nerd Font icon typeface are available in the official Arch `extra` repository:

```bash
sudo pacman -S --needed python wl-clipboard quickshell ttf-jetbrains-mono-nerd
```

**Fonts used by the UI:**

- **JetBrainsMono Nerd Font** (`ttf-jetbrains-mono-nerd`, **required**): provides monospace text and all UI icons/glyphs.
- **Manrope** (`ttf-manrope` from AUR, recommended): primary UI sans-serif typeface used throughout ORBI (`yay -S ttf-manrope` or `paru -S ttf-manrope`; Qt falls back to your system sans-serif if omitted).

ORBI's Python code uses the standard library; no Python packages from pip are currently required.

### 2. Clone the repository

```bash
git clone https://github.com/devashish-sh/ORBI.git
cd ORBI
```

### 3. Install

```bash
chmod +x install.sh
./install.sh
```

The installer creates symlinks for the CLI and Quickshell UI, installs the icon/desktop entry, and initializes your user configuration at `${XDG_CONFIG_HOME:-~/.config}/orbi/config.json` (`0700` directory, `0600` file) from `config.example.json` if it does not already exist.

**Important:** keep the cloned repository in a stable location, as the installed CLI and Quickshell UI are symlinks into that checkout. User configuration lives separately in `~/.config/orbi/config.json` and is shared identically by the installer, CLI, daemon, and QML UI.

### 4. Add keybindings to Hyprland (0.57+ Lua config)

Add the following to `~/.config/hypr/hyprland.lua` (or your `keybindings.lua` file):

```lua
-- Autostart the ORBI resident daemon
hl.on("hyprland.start", function()
    hl.exec_cmd("$HOME/.local/bin/orbi daemon")
end)

-- Keybindings
hl.bind("SUPER + SPACE", hl.dsp.exec_cmd("$HOME/.local/bin/orbi"))
hl.bind("SUPER + V", hl.dsp.exec_cmd("$HOME/.local/bin/orbi clipboard"))
hl.bind("SUPER + TAB", hl.dsp.exec_cmd("$HOME/.local/bin/orbi windows"))

-- Optional backdrop blur
hl.layer_rule({
    name         = "orbi-ui-blur",
    match        = { namespace = "^orbi-ui$" },
    blur         = true,
    ignore_alpha = 0.05,
})
```

Reload Hyprland and open ORBI with `Super + Space`.

### 5. Check daemon status

```bash
orbi status
```

The status command returns a small JSON response indicating daemon/UI connectivity and indexed app/clipboard counts.

---

## Usage

### Keyboard controls

All action shortcuts below can be viewed and rebound live inside **Settings → Keybindings** (saved to `~/.config/orbi/config.json`):

| Key (Default) | Action | Customizable in Settings |
|---|---|---|
| `↑` / `↓` | Move selection up / down | Core navigation |
| `Enter` | Primary action (Launch / Copy / Focus / Inspect installed pkg / Install new pkg) | Core navigation |
| `Shift + Enter` | Secondary action (Run in Terminal / Pin / Move Window Here / Inspect Info) | Core navigation |
| `Alt + 1..3` | Trigger numbered preview actions (Desktop sub-actions / Remove installed pkg) | Core navigation |
| `Esc` | Close Settings or close ORBI | Core navigation |
| `Ctrl + F` | Favorite / unfavorite selected app (Apps mode) | Yes |
| `Ctrl + H` | Hide selected app (Apps mode) | Yes |
| `Ctrl + Shift + U` | Uninstall selected app interactively in terminal (Apps mode) | Yes |
| `Delete` | Delete clipboard item or close window (Clipboard & Windows modes only) | Yes |
| `Ctrl + L` | Clear the search field | Yes |
| `Ctrl + ,` | Open / close the Settings overlay | Yes |

> To keep typing safe and uncluttered, custom shortcuts require `Ctrl` / `Alt` (or `Delete` / `Insert` / `F1–F12`) and duplicate bindings are blocked. All secondary actions are also clickable directly inside the right-hand preview drawer.

### CLI commands

```bash
orbi                 # Toggle the launcher
orbi daemon          # Ensure daemon and UI are running
orbi clipboard       # Open clipboard mode
orbi favorites       # Open favorites
orbi windows         # Open window switcher
orbi calc            # Open calculator
orbi emoji           # Open emoji and glyph mode
orbi web             # Open web search
orbi shell           # Open shell mode
orbi packages        # Open Arch package mode
orbi plugins         # Open plugin mode
orbi rescan          # Rescan apps and icons
orbi status          # Print daemon status JSON
orbi close           # Close the launcher
orbi quit            # Stop daemon and UI
orbi --dmenu -p "Select"
```

---

## Configuration

The installer, CLI (`bin/orbi`), daemon (`orbid.py`), and QML UI (`shell.qml`) all resolve the same canonical XDG config path `${XDG_CONFIG_HOME:-~/.config}/orbi/config.json` (and the same `ORBI_SOCK_PATH` runtime socket). Config files are written with `0600` owner-only permissions.

Example:

```json
{
  "accent_color": "#7baa4a",
  "theme": "obsidian",
  "terminal": "auto",
  "browser": "xdg-open",
  "max_results": 100,
  "show_preview": true,
  "border_style": "minimal",
  "border_anim": "none",
  "sort_mode": "frequent",
  "show_mode_bar": true,
  "clipboard_max_items": 200,
  "clipboard_watch": false,
  "clipboard_ttl_days": 7,
  "plugins_enabled": true,
  "keybindings": {
    "favorite": "Ctrl+F",
    "hide": "Ctrl+H",
    "uninstall": "Ctrl+Shift+U",
    "delete": "Delete",
    "clear": "Ctrl+L",
    "settings": "Ctrl+,"
  }
}
```

Relevant settings include:

- `accent_color`: accent color as a hex string.
- `terminal`: `auto` or a terminal executable available on `PATH`.
- `browser`: browser/opening command used for search URLs.
- `max_results`: maximum result count for general search.
- `show_preview`: show or hide the preview drawer.
- `show_mode_bar`: show or hide mode shortcuts.
- `sort_mode`: `frequent`, `az`, `za`, or `favorites`.
- `border_style`: `none`, `minimal`, `rail`, `horizon`, or `split`.
- `border_anim`: `none`, `orbit`, `sweep`, `breathe`, `drift`, or `aura`.
- `clipboard_watch`: set to `false` to disable clipboard capture.
- `clipboard_max_items`: maximum number of unpinned clipboard entries retained; pinned entries are kept separately.

---

## Plugins

A plugin is an executable file inside the repository's `plugins/` directory. ORBI discovers executable files and invokes them with a small command protocol.

### Query

```bash
plugin-script query "search text"
```

The script should print a JSON array. Each result can contain `id`, `title`, `subtitle`, `badge`, `glyph`, and optional `preview` data.

### Execute

```bash
plugin-script exec "item-id" "action"
```

The script should print a JSON object describing the result, for example:

```json
{"ok": true, "close": true}
```

Built-in examples:

- `hypr-keybinds.py` — searchable Hyprland keybindings.
- `color-tools.py` — HEX, RGB, HSL, and Hyprland RGBA conversion.
- `wallydeck-actions.py` — optional actions for WallyDECK when installed.

Plugins run with the same user permissions as ORBI. Only install plugins from sources you trust.

---

## Security & Privacy

- **Clipboard history:** opt-in by default (`"clipboard_watch": false`), fail-closed MIME sensitivity check (skips password-manager hints or failed/timed-out checks), live toggle/clear + TTL expiration, and `0700` / `0600` file permissions (not application-encrypted on disk).
- **Shell & plugins:** execute as your user. Plugins reject symlinks, world-writable scripts, and non-user-owned files, and can be disabled with `"plugins_enabled": false`.
- **Packages & calculator:** package names are validated against ALPM rules and quoted with `--` (removal requires explicit `Alt+1` / click, never plain `Enter`); calculator uses a restricted AST with length, depth, and integer-size limits (no `eval()`).
- **Local socket:** bound at `$XDG_RUNTIME_DIR/orbi.sock` (or `0700` `/tmp/orbi-<uid>/orbi.sock`) with `0600` permissions and an exclusive single-instance lock.

---

## Updating & Uninstalling

### Update

```bash
cd /path/to/ORBI
git pull
orbi quit && orbi daemon
```

### Uninstall

```bash
cd /path/to/ORBI
./uninstall.sh
```

`uninstall.sh` stops the daemon/UI and removes symlinks and desktop files while preserving your configuration and history. To delete all local data as well:

```bash
rm -rf ~/.config/orbi ~/.local/share/orbi ~/.cache/orbi ~/.local/state/orbi
```

---

## Troubleshooting

- **Check daemon & UI health:** run `orbi status`. Both `ok: true` and `ui_connected: true` should be reported.
- **Inspect logs:** daemon and Quickshell logs are written to `~/.local/state/orbi/orbid.log` and `~/.local/state/orbi/orbi-ui.log`.
- **Syntax error in `config.json`:** ORBI falls back to defaults and refuses to overwrite your broken file; fix the JSON syntax in `~/.config/orbi/config.json` and run `orbi rescan`.
- **Missing icons / boxes in UI:** install `ttf-jetbrains-mono-nerd` (`sudo pacman -S --needed ttf-jetbrains-mono-nerd`) and restart with `orbi quit && orbi daemon`.
- **Terminal actions report no terminal found:** install a supported terminal (`kitty`, `foot`, `alacritty`, `ghostty`, `wezterm`, `konsole`, `xterm`) or set `"terminal"` in `~/.config/orbi/config.json`.

---

## Known limitations

- Hyprland and Quickshell are required by the current installer and UI.
- Arch package search queries local `pacman -Ss` sync databases rather than performing a dedicated remote AUR query.
- Clipboard history is stored locally with `0600` permissions rather than application-level encryption.
- Performance metrics depend on hardware and desktop state and should be measured locally rather than assumed.

## Roadmap

- [ ] Validate clean-install behavior on a fresh Arch + Hyprland VM and publish reproducible benchmark results.
- [ ] Publish versioned GitHub releases (`v0.1.0`) with checksums.
- [ ] Add file search and expanded emoji dataset.
- [ ] Expand compositor/distribution support only after live testing.

---

## Contributing

Bug reports, feature proposals, and pull requests are welcome. Please include:

- Distribution and version.
- Hyprland and Quickshell versions.
- Relevant logs and steps to reproduce.
- Whether the issue occurs with a clean ORBI configuration.

Please do not include clipboard contents, access tokens, passwords, or other private data in bug reports.

## License

ORBI is distributed under the MIT License. See [LICENSE](LICENSE).

---

<p align="center">
  Built for keyboard-first Wayland workflows.
</p>
