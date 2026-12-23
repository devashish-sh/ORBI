<p align="center">
  <img src="assets/banner.jpg" alt="ORBI — Fast Command Palette & Application Launcher for Hyprland" width="100%" />
</p>

<p align="center">
  <strong>A fast, resident obsidian-glass Command Palette &amp; Application Launcher for Hyprland.</strong><br/>
  Instant ~5 ms open, live preview pane, clipboard history, calculator, window switcher, Arch packages, plugins, and <code>--dmenu</code> — all in one lightweight tool.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Hyprland-Wayland-1793d1?style=flat-square" alt="Hyprland" />
  <img src="https://img.shields.io/badge/UI-Quickshell%20%2F%20QML-89b4fa?style=flat-square" alt="Quickshell" />
  <img src="https://img.shields.io/badge/Daemon-Python%203%20(Zero%20Pip%20Deps)-f97316?style=flat-square" alt="Python 3" />
  <img src="https://img.shields.io/badge/License-MIT-a855f7?style=flat-square" alt="MIT License" />
</p>

---

## Why ORBI?

- **~5 ms Instant Open, 0% Idle CPU** — runs as a resident Quickshell (Qt6/QML) overlay connected to a Python `asyncio` Unix-socket daemon (`orbid.py`) with all apps and XDG icons pre-indexed in RAM.
- **Clean, Noise-Free App Search** — strict prefix matching (typing `fi` only shows apps starting with `fi`), smart semantic categories, **Favorites (`Ctrl + F`)**, **Hide Apps (`Ctrl + H`)**, 4 sort modes, and `.desktop` sub-actions (`Alt + 1..4`).
- **Built-in Clipboard History (`:`)** — native Wayland `wl-paste` text & PNG image watcher backed by SQLite, complete with a **live right-side image & text preview pane**, pinning (`Shift + Enter`), and deletion.
- **Everything in One Orbit** — Hyprland window switcher (`@`), AST math & unit converter (`=`), Emoji & Nerd Font picker (`.`), web search bangs (`!`), shell runner (`>`), Arch `pacman` search (`p:`), and drop-in JSON plugins (`;`).
- **Drop-in `dmenu` Replacement** — pipe any list into `orbi --dmenu -p "Choose"` for scripts and menus.
- **Live In-App Settings (`󰒓`)** — toggle the preview pane, customize visible mode tabs, switch sort order, restore hidden apps, and pick independent **Border styles** (`None`, `Minimal`, `Rail`, `Horizon`, `Split`) & **Animations** (`None`, `Orbit`, `Sweep`, `Breathe`, `Drift`).

---

## Easy Installation (Arch Linux + Hyprland)

### 1. Install dependencies
```bash
sudo pacman -S --needed python wl-clipboard
```
*(Recommended for crisp typography & icons: `sudo pacman -S --needed ttf-jetbrains-mono-nerd` and `manrope`)*

### 2. Install Quickshell (AUR)
```bash
yay -S quickshell
# or: paru -S quickshell
```

### 3. Clone & install ORBI
```bash
git clone https://github.com/devashish-sh/ORBI.git ~/.config/orbi
cd ~/.config/orbi
./install.sh
```
`install.sh` checks dependencies, links `orbi` into `~/.local/bin`, links the Quickshell UI, installs the app icon, and creates `~/.config/orbi/config.json` automatically. **Zero `pip` packages required.**

### 4. Add to your `hyprland.conf`
```ini
exec-once = ~/.local/bin/orbi daemon
bind = SUPER, Space, exec, ~/.local/bin/orbi
bind = SUPER, V, exec, ~/.local/bin/orbi clipboard
bind = SUPER, Tab, exec, ~/.local/bin/orbi windows

# Optional: frosted backdrop blur
layerrule = blur, orbi-ui
layerrule = ignorealpha 0.05, orbi-ui
```

Reload Hyprland (`hyprctl reload`), start the daemon once (`~/.local/bin/orbi daemon`), and press **`Super + Space`**!

---

## Modes & Prefixes

| Prefix / Tab | Mode | What it does |
|---|---|---|
| *(default)* | **Apps** | Instant prefix app search, smart categories, frecency, `.desktop` sub-actions |
| `f:` | **Favorites** | Dedicated view of starred apps (`Ctrl + F` to favorite) |
| `:` | **Clipboard** | Text & PNG image history with live preview, pin (`Shift + Enter`), delete (`Del`) |
| `@` | **Windows** | Focus open Hyprland windows (`Enter`), pull to workspace (`Shift + Enter`), close (`Del`) |
| `=` *(or auto)* | **Calculator** | Safe math (`sqrt(144)`, `25% of 400`, `0xff to dec`) & unit conversion (`10km to mi`, `37c to f`) |
| `.` | **Icons** | Searchable Emoji, typography symbols & Nerd Font glyphs with giant preview |
| `!` / `?` | **Web** | Quick search bangs (`!g`, `!yt`, `!aw`, `!gh`, `!aur`, `!rd`, `!ddg`, `!w`) |
| `>` | **Shell** | Run commands in background (`Enter`) or interactively in your terminal (`Shift + Enter`) |
| `p:` | **Arch** | Instant `pacman` search with installed badges & one-key install/remove/inspect |
| `;` | **Plugins** | Runs executable scripts in `plugins/` (ships with Hyprland Keybinds, Color Tools & WallyDECK) |

---

## Controls

| Key | Action |
|---|---|
| `↑` `↓` / `Tab` / `PgUp` `PgDn` | Navigate results |
| `Enter` | Launch app / copy result / run default action |
| `Shift + Enter` | Alternate action (run in terminal / pin clip / pull window) |
| `Ctrl + F` | Favorite / unfavorite selected app |
| `Ctrl + H` | Hide selected app (restore anytime in `󰒓` Settings) |
| `Ctrl + D` / `Delete` | Delete clipboard entry or close selected window |
| `Alt + 1..4` | Trigger app `.desktop` sub-actions |
| `Ctrl + L` | Clear search query |
| `Esc` | Close Settings or dismiss ORBI |

---

## Quick Configuration

Most options can be changed live inside **`󰒓` Settings** — or edit `~/.config/orbi/config.json` directly (reloads live, no restart required):

```json
{
  "accent_color": "#7baa4a",
  "terminal": "auto",
  "show_preview": true,
  "show_mode_bar": true,
  "border_style": "minimal",
  "border_anim": "none",
  "sort_mode": "frequent",
  "clipboard_max_items": 200
}
```
- **`terminal`**: `"auto"` automatically detects `kitty`, `foot`, `alacritty`, `ghostty`, `wezterm`, `konsole`, or `$TERMINAL`.
- **`accent_color`**: Any hex color (`"#7baa4a"`, `"#f97316"`, `"#1793d1"`, `"#89b4fa"`).
- **`border_style`**: `"none"`, `"minimal"`, `"rail"`, `"horizon"`, or `"split"`.
- **`border_anim`**: `"none"`, `"orbit"`, `"sweep"`, `"breathe"`, `"drift"`, or `"aura"`.

---

## Drop-in Plugins

Drop any executable script into `~/.config/orbi/plugins/` that handles two CLI calls:
- `script query "<text>"` → prints a JSON list of items (`id`, `title`, `subtitle`, `badge`, `glyph`, optional `preview`).
- `script exec "<id>"` → performs the action and prints `{"ok": true, "close": true}`.

See the built-in examples in [plugins/](plugins/) (`hypr-keybinds.py`, `color-tools.py`, `wallydeck-actions.py`).

---

## CLI Quick Reference

```bash
orbi daemon                          # Start background daemon + resident UI
orbi                                 # Toggle launcher
orbi clipboard | windows | calc      # Open directly in any mode
orbi emoji | packages | plugins      # Open Icons, Arch packages, or Plugins
orbi --dmenu -p "Select"             # Stdin/stdout dmenu mode
orbi rescan | status | quit          # Rescan apps, inspect JSON status, or stop
```

## Uninstall

```bash
~/.config/orbi/uninstall.sh
```

---

## Credits & License

MIT License — see [LICENSE](LICENSE).  
Inspired by [Vicinae](https://github.com/vicinaehq/vicinae), [Walker](https://github.com/abenz1267/walker), [Ulauncher](https://github.com/Ulauncher/Ulauncher), [Onagre](https://github.com/onagre-launcher/onagre), and [Rofi](https://github.com/davatorium/rofi).

<sub>P.S. Whatever you do, don't keep poking the ORBI logo in the corner — it does <em>not</em> have much patience.</sub>
