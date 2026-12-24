<p align="center">
  <img src="assets/banner-dark.jpg" alt="ORBI — resident command palette for Hyprland" width="100%" />
</p>

<p align="center">
  <strong>A resident command palette and application launcher for Hyprland.</strong><br/>
  Launch applications, switch windows, search the web, calculate, manage clipboard history, run shell commands, and extend your workflow with plugins — from one keyboard-first interface.
</p>

<p align="center">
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

> Replace the placeholders with real captures from a supported Hyprland session. Store screenshots in `assets/screenshots/` and videos in GitHub Releases or an external video host.

### Main launcher

<p align="center">
  <img src="assets/screenshots/orbi-main.svg" alt="ORBI main launcher screenshot — placeholder" width="90%" />
</p>

### Live preview and search modes

<p align="center">
  <img src="assets/screenshots/orbi-preview.svg" alt="ORBI live preview screenshot — placeholder" width="90%" />
</p>

### Settings and visual styles

<p align="center">
  <img src="assets/screenshots/orbi-settings.svg" alt="ORBI settings screenshot — placeholder" width="90%" />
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

**Privacy note:** clipboard monitoring is enabled by default in the example configuration. Copied text and images can contain credentials, private messages, tokens, or personal data. Entries are stored locally without application-level encryption in the current implementation. Review the privacy section and disable clipboard watching if this behavior is not acceptable.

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

```bash
sudo pacman -S --needed python wl-clipboard
```

Install Quickshell using an AUR helper (package availability may vary):

```bash
yay -S quickshell
# or
paru -S quickshell
```

Optional font used by the interface:

```bash
sudo pacman -S --needed ttf-jetbrains-mono-nerd
```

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

The current installer creates symlinks for the CLI and Quickshell UI, installs the icon/desktop entry, and creates `config.json` in the cloned repository directory from `config.example.json` if it does not already exist.

**Important:** keep the cloned repository in a stable location. The installed CLI and Quickshell UI are symlinks into that checkout; moving or deleting the checkout will break the installation. The configuration file is also currently stored in the repository checkout, not in `~/.config/orbi/`.

### 4. Add keybindings to Hyprland

Add the following to your Hyprland configuration:

```ini
exec-once = ~/.local/bin/orbi daemon
bind = SUPER, SPACE, exec, ~/.local/bin/orbi
bind = SUPER, V, exec, ~/.local/bin/orbi clipboard
bind = SUPER, TAB, exec, ~/.local/bin/orbi windows

# Optional backdrop blur
layerrule = blur, orbi-ui
layerrule = ignorealpha 0.05, orbi-ui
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

| Key | Action |
|---|---|
| `↑` / `↓`, `Tab` / `Shift+Tab` | Navigate results |
| `Page Up` / `Page Down` | Move through result list |
| `Enter` | Run the selected item's default action |
| `Shift + Enter` | Run the selected item's alternate action (depends on mode) |
| `Ctrl + F` | Favorite/unfavorite selected app |
| `Ctrl + H` | Hide selected app |
| `Delete` (Clipboard/Windows modes, with the cursor at the end) | Delete the selected clipboard item or close the selected window |
| `Alt + 1` … `Alt + 4` | Trigger additional app desktop-entry actions |
| `Ctrl + L` | Clear the search field |
| `Esc` | Close the launcher or dismiss settings |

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

The current daemon and QML UI read `config.json` from the repository checkout. The installer creates it from `config.example.json` if absent. Edit that file to adjust options.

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
  "clipboard_watch": true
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

- **Clipboard data:** clipboard capture is enabled by default in the example configuration. Copied text and PNG images are written to a local SQLite database and image cache. Current code does not encrypt these records. Disable `clipboard_watch` if you do not want ORBI to retain clipboard contents.
- **Shell mode:** commands are executed as your user. This is intended behavior, but it means a mistaken or malicious command can modify or delete your files.
- **Plugins:** executable plugin files can run arbitrary code as your user. Review plugins before installation.
- **Package actions:** install/remove actions launch pacman commands in a terminal and may request administrator authorization.
- **Local socket:** the daemon creates a Unix socket with owner-only permissions. Keep your user session and home directory secure.
- **Application launching:** desktop-entry launch commands originate from installed application metadata. Only install software you trust.
- **No security certification:** ORBI has not undergone an independent security audit. Do not treat it as hardened software for managed, shared, or high-security environments.

---

## Known limitations

- Hyprland and Quickshell are required by the current installer and UI.
- Arch package search depends on local pacman sync databases. The current implementation does not perform a dedicated AUR query.
- Configuration is stored in the cloned repository checkout. Moving the checkout after installation breaks the symlinks.
- Clipboard data is stored locally without application-level encryption.
- The repository does not currently include a test suite, automated CI workflow, formal release artifacts, or independent compatibility results.
- **Keyboard safety bug:** `Ctrl+D` currently dispatches a generic `delete` action in every mode. Providers that do not implement delete may fall through to their default action; in Shell or Packages mode this can execute a command or start a package operation. Avoid `Ctrl+D` until this is fixed. Use the contextual `Delete` key only in Clipboard/Windows mode.
- Performance claims such as a specific open latency or zero idle CPU should be treated as unverified until reproducible benchmark results are published.

## Roadmap

- [ ] Move configuration into the XDG config directory and data/cache into XDG-compliant locations.
- [ ] Make clipboard capture opt-in, add a pause control, and document deletion/retention behavior.
- [ ] Harden package operations and validate IDs before constructing commands.
- [ ] Add automated unit tests for providers, daemon protocol, and SQLite state.
- [ ] Add CI checks for Python syntax, QML loading, and shell scripts.
- [ ] Add structured logs, daemon lifecycle checks, and clean socket recovery.
- [ ] Validate on clean Arch + Hyprland installations and publish reproducible test results.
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
