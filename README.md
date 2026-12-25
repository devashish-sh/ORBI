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
  <a href="#features">Features</a> · <a href="#screenshots--demo">Screenshots & Demo</a> · <a href="#installation">Installation</a> · <a href="#usage">Usage</a> · <a href="#plugins">Plugins</a> · <a href="#security--privacy">Security & Privacy</a> · <a href="#roadmap">Roadmap</a>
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

- Scans XDG `.desktop` application entries, including common system and Flatpak export locations.
- Prefix-based app search with category labels and icon resolution.
- Favorites, hidden apps, and frecency-based ordering stored locally.
- Supports desktop-entry actions where available.
- Can launch terminal applications in a detected terminal emulator.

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

### Supported environment

The current installation script explicitly checks for:

- Hyprland's `hyprctl`
- Wayland clipboard tools: `wl-copy` and `wl-paste`
- Python 3
- Quickshell (`qs` or `quickshell`)

The repository currently documents an Arch Linux workflow. Other distributions and compositors are **not yet validated**. ORBI should be treated as a Hyprland-focused project, not a general-purpose launcher for every Wayland desktop.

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
| `Enter` | Open / run the selected item | Core navigation |
| `Esc` | Close Settings or close ORBI | Core navigation |
| `Ctrl + F` | Favorite / unfavorite selected app (Apps mode) | Yes |
| `Ctrl + H` | Hide selected app (Apps mode) | Yes |
| `Delete` | Delete clipboard item or close window (Clipboard & Windows modes only) | Yes |
| `Ctrl + L` | Clear the search field | Yes |
| `Ctrl + ,` | Open / close the Settings overlay | Yes |

> To keep typing safe and uncluttered, shortcuts require `Ctrl` / `Alt` (or `Delete` / `Insert` / `F1–F12`) and duplicate bindings are blocked. Secondary item actions (Pin, Move Here, Run in Terminal, Inspect Info, and desktop-entry actions) remain clickable directly inside the right-hand preview drawer.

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

ORBI is a local desktop utility and does not need a cloud account. However, local execution and local storage still create security and privacy responsibilities.

- **Clipboard data:** clipboard monitoring is opt-in by default (`"clipboard_watch": false`), checks Wayland MIME types fail-closed (skips saving if password-manager hints appear or if the MIME check fails/times out), supports live pause/clear in Settings plus TTL expiration (`clipboard_ttl_days`), and enforces `0700` directory / `0600` file permissions on SQLite and cached PNGs. Records are not application-encrypted on disk.
- **Shell mode:** commands are executed as your user. This is intended behavior, but it means a mistaken or malicious command can modify or delete your files.
- **Plugins:** executable plugin files can run arbitrary code as your user. ORBI refuses symlinks, world-writable scripts, and non-user-owned scripts, and plugins can be disabled via `"plugins_enabled": false`. Review plugins before installation.
- **Package actions:** package names are strictly validated against Arch ALPM rules and quoted with `--` before launching terminal commands; install/remove operations still require your normal system authorization (`sudo`).
- **Calculator safety:** expressions are parsed via a restricted AST with length, nesting depth, node-count, factorial, bit-shift, and integer bit-length limits.
- **Local socket:** the daemon binds `$XDG_RUNTIME_DIR/orbi.sock` (or a verified `0700` per-user `/tmp/orbi-<uid>/orbi.sock` fallback) with `0600` owner-only permissions.
- **Application launching:** desktop-entry launch commands originate from installed application metadata. Only install software you trust.
- **No third-party security certification:** ORBI includes an automated unit/security test suite and GitHub Actions CI, but has not undergone an independent external audit.

---

## Known limitations

- Hyprland and Quickshell are required by the current installer and UI.
- Arch package search queries local `pacman -Ss` sync databases rather than performing a dedicated remote AUR query.
- Clipboard history is stored locally with `0600` permissions rather than application-level encryption.
- Performance metrics depend on hardware and desktop state and should be measured locally rather than assumed.

## Roadmap

- [x] Move configuration into the XDG config directory (`~/.config/orbi/config.json`) and lock data/cache to `0700` / `0600`.
- [x] Make clipboard capture opt-in, add live toggle/clear controls in Settings, skip password-manager hints, and support TTL expiration.
- [x] Fix `Ctrl+D` routing and enforce strict backend action allowlists across every provider.
- [x] Harden calculator limits, package name validation/quoting, plugin ownership checks, and per-user fallback socket directory.
- [x] Add automated unit/security/daemon tests (`tests/`) and GitHub Actions CI (`.github/workflows/ci.yml`).
- [ ] Validate on clean Arch + Hyprland installations and publish reproducible benchmark results.
- [ ] Add tagged releases, version numbers, checksums, and rollback instructions.
- [ ] Expand platform support only after testing other compositors/distributions.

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
