"""Curated Emoji & Nerd Font glyph picker provider ('.' prefix)."""

from __future__ import annotations

import subprocess

from fuzzy import fuzzy_score

# (glyph, name, category, keywords)
CATALOG: list[tuple[str, str, str, str]] = [
    # Faces & Reactions
    ("😀", "Grinning Face", "Emoji", "happy smile joy"),
    ("😂", "Face with Tears of Joy", "Emoji", "laugh lol funny haha"),
    ("🤣", "Rolling on the Floor Laughing", "Emoji", "rofl lmao funny"),
    ("😊", "Smiling Face with Smiling Eyes", "Emoji", "blush warm happy"),
    ("😍", "Smiling Face with Heart-Eyes", "Emoji", "love crush adore"),
    ("🥰", "Smiling Face with Hearts", "Emoji", "love affection"),
    ("😎", "Smiling Face with Sunglasses", "Emoji", "cool awesome shades"),
    ("🤔", "Thinking Face", "Emoji", "hmm wonder ponder"),
    ("🤯", "Exploding Head", "Emoji", "mind blown shocked"),
    ("😭", "Loudly Crying Face", "Emoji", "sad cry tears"),
    ("😤", "Face with Steam From Nose", "Emoji", "angry hmph"),
    ("😡", "Pouting Face", "Emoji", "mad angry rage"),
    ("🥳", "Partying Face", "Emoji", "party celebrate birthday"),
    ("😴", "Sleeping Face", "Emoji", "sleep tired zzz"),
    ("🫡", "Saluting Face", "Emoji", "salute respect aye"),
    ("🫠", "Melting Face", "Emoji", "melt awkward heat"),
    ("👀", "Eyes", "Emoji", "look watch peek see"),
    ("💀", "Skull", "Emoji", "dead rip lmao"),
    ("🤡", "Clown Face", "Emoji", "clown joke"),
    ("👻", "Ghost", "Emoji", "spooky boo"),
    # Gestures & People
    ("👍", "Thumbs Up", "Emoji", "yes ok good approve like"),
    ("👎", "Thumbs Down", "Emoji", "no bad dislike"),
    ("👏", "Clapping Hands", "Emoji", "applause bravo congrats"),
    ("🙌", "Raising Hands", "Emoji", "hooray yay celebrate"),
    ("🙏", "Folded Hands", "Emoji", "please thanks namaste pray"),
    ("🤝", "Handshake", "Emoji", "deal agree partner"),
    ("✌️", "Victory Hand", "Emoji", "peace two"),
    ("👌", "OK Hand", "Emoji", "perfect nice"),
    ("💪", "Flexed Biceps", "Emoji", "strong gym power"),
    ("🫶", "Heart Hands", "Emoji", "love thanks"),
    # Hearts & Symbols
    ("❤️", "Red Heart", "Emoji", "love heart"),
    ("💜", "Purple Heart", "Emoji", "love purple violet"),
    ("💚", "Green Heart", "Emoji", "love green"),
    ("💙", "Blue Heart", "Emoji", "love blue"),
    ("🖤", "Black Heart", "Emoji", "love dark black"),
    ("🔥", "Fire", "Emoji", "lit hot flame awesome"),
    ("✨", "Sparkles", "Emoji", "magic shine clean new"),
    ("⚡", "High Voltage", "Emoji", "lightning fast bolt zap"),
    ("🚀", "Rocket", "Emoji", "launch ship deploy fast"),
    ("🎉", "Party Popper", "Emoji", "tada celebrate launch"),
    ("💯", "Hundred Points", "Emoji", "100 perfect score"),
    ("⭐", "Star", "Emoji", "favorite star"),
    ("🌟", "Glowing Star", "Emoji", "shine bright"),
    ("💡", "Light Bulb", "Emoji", "idea tip bright"),
    ("🎯", "Bullseye", "Emoji", "target goal accurate"),
    ("🏆", "Trophy", "Emoji", "win award champion"),
    ("✅", "Check Mark Button", "Emoji", "done ok yes pass"),
    ("❌", "Cross Mark", "Emoji", "no fail error wrong"),
    ("⚠️", "Warning", "Emoji", "alert caution danger"),
    ("🚧", "Construction", "Emoji", "wip work progress"),
    ("🔒", "Locked", "Emoji", "lock security private"),
    ("🔓", "Unlocked", "Emoji", "open unlock"),
    ("🔑", "Key", "Emoji", "password auth secret"),
    ("📌", "Pushpin", "Emoji", "pin note"),
    ("📎", "Paperclip", "Emoji", "attach file"),
    ("🔗", "Link", "Emoji", "url chain"),
    ("📝", "Memo", "Emoji", "note edit write"),
    ("📁", "File Folder", "Emoji", "dir directory"),
    ("🔍", "Magnifying Glass", "Emoji", "search find"),
    ("⚙️", "Gear", "Emoji", "settings config"),
    ("🛠️", "Hammer and Wrench", "Emoji", "tools build fix"),
    ("🐛", "Bug", "Emoji", "debug issue fix"),
    ("📦", "Package", "Emoji", "box release build"),
    ("💻", "Laptop", "Emoji", "code dev computer"),
    ("🖥️", "Desktop Computer", "Emoji", "monitor pc screen"),
    ("⌨️", "Keyboard", "Emoji", "type keybind"),
    ("🎵", "Musical Note", "Emoji", "music audio song"),
    ("🎬", "Clapper Board", "Emoji", "video movie"),
    ("🎨", "Artist Palette", "Emoji", "theme color design rice"),
    ("☕", "Hot Beverage", "Emoji", "coffee caffeine"),
    ("🌙", "Crescent Moon", "Emoji", "night dark mode"),
    ("☀️", "Sun", "Emoji", "day bright light"),
    ("🌊", "Water Wave", "Emoji", "ocean wave"),
    ("🐧", "Penguin", "Emoji", "linux tux arch"),
    # Arrows & Typography
    ("→", "Right Arrow", "Symbol", "arrow right next"),
    ("←", "Left Arrow", "Symbol", "arrow left prev"),
    ("↑", "Up Arrow", "Symbol", "arrow up"),
    ("↓", "Down Arrow", "Symbol", "arrow down"),
    ("↵", "Return Arrow", "Symbol", "enter return"),
    ("⌘", "Command Key", "Symbol", "super meta cmd"),
    ("⌥", "Option Key", "Symbol", "alt option"),
    ("⇧", "Shift Key", "Symbol", "shift"),
    ("·", "Middle Dot", "Symbol", "separator dot bullet"),
    ("•", "Bullet", "Symbol", "dot list item"),
    ("—", "Em Dash", "Symbol", "dash punctuation"),
    ("°", "Degree Sign", "Symbol", "temperature angle"),
    ("±", "Plus-Minus", "Symbol", "math approx"),
    ("×", "Multiplication Sign", "Symbol", "multiply times"),
    ("÷", "Division Sign", "Symbol", "divide"),
    ("≠", "Not Equal", "Symbol", "math neq"),
    ("≤", "Less Than or Equal", "Symbol", "math leq"),
    ("≥", "Greater Than or Equal", "Symbol", "math geq"),
    ("∞", "Infinity", "Symbol", "math loop"),
    ("π", "Pi", "Symbol", "math pi 3.14"),
    ("λ", "Lambda", "Symbol", "math functional"),
    ("©", "Copyright", "Symbol", "legal"),
    ("™", "Trademark", "Symbol", "legal"),
    ("₹", "Indian Rupee Sign", "Symbol", "inr currency money"),
    ("€", "Euro Sign", "Symbol", "eur currency money"),
    # Nerd Font Icons (super useful for Hyprland / Waybar ricing!)
    ("", "Arch Linux Logo", "Nerd Font", "arch linux distro btw"),
    ("", "Linux Tux", "Nerd Font", "linux kernel"),
    ("", "Hyprland", "Nerd Font", "hyprland wayland wm"),
    ("󰣆", "Applications Grid", "Nerd Font", "apps launcher menu"),
    ("󰅌", "Clipboard", "Nerd Font", "paste copy history"),
    ("󰃬", "Calculator", "Nerd Font", "calc math"),
    ("󱂬", "Window Switcher", "Nerd Font", "window workspace"),
    ("󰸉", "Wallpaper Image", "Nerd Font", "wallpaper wallydeck"),
    ("󰌌", "Keyboard", "Nerd Font", "keybinds shortcuts"),
    ("󰅶", "Caffeine Active", "Nerd Font", "coffee awake idle"),
    ("󰾪", "Caffeine Off", "Nerd Font", "sleep idle"),
    ("󰤨", "Wi-Fi Strong", "Nerd Font", "network wireless internet"),
    ("󰂯", "Bluetooth", "Nerd Font", "bt wireless"),
    ("󰕾", "Volume High", "Nerd Font", "audio sound speaker"),
    ("󰝟", "Volume Muted", "Nerd Font", "audio mute silent"),
    ("󰂄", "Battery Charging", "Nerd Font", "power charge"),
    ("󰁹", "Battery Full", "Nerd Font", "power battery"),
    ("󰖨", "Brightness Sun", "Nerd Font", "backlight screen"),
    ("󰂚", "Notification Bell", "Nerd Font", "dunst alert"),
    ("󰂛", "Do Not Disturb", "Nerd Font", "dnd mute bell"),
    ("󰒓", "Settings Gear", "Nerd Font", "config panel"),
    ("󰐥", "Power Off", "Nerd Font", "shutdown menu"),
    ("󰜉", "Restart", "Nerd Font", "reboot"),
    ("󰤄", "Suspend Sleep", "Nerd Font", "sleep moon"),
    ("󰌾", "Lock Screen", "Nerd Font", "hyprlock security"),
    ("󰆴", "Trash Delete", "Nerd Font", "remove bin"),
    ("󰉋", "Folder Open", "Nerd Font", "directory files"),
    ("󰈙", "Document File", "Nerd Font", "text file"),
    ("󰋩", "Image File", "Nerd Font", "photo picture"),
    ("󰕧", "Video File", "Nerd Font", "movie media"),
    ("󰎈", "Music Audio", "Nerd Font", "spotify playerctl"),
    ("󰊤", "GitHub", "Nerd Font", "git repo code"),
    ("󰊢", "Git Branch", "Nerd Font", "git version"),
    ("", "Terminal", "Nerd Font", "kitty shell bash zsh"),
    ("", "Python", "Nerd Font", "python code script"),
    ("", "C++", "Nerd Font", "cpp code"),
    ("", "Rust", "Nerd Font", "rust cargo"),
    ("", "Go", "Nerd Font", "golang"),
    ("", "Lua", "Nerd Font", "lua hyprland"),
    ("󰖟", "Web Globe", "Nerd Font", "browser search internet"),
    ("󰏖", "Arch Package", "Nerd Font", "pacman aur pkg"),
    ("󰚩", "Plugin Puzzle", "Nerd Font", "extension script"),
    ("󰌁", "Color Palette", "Nerd Font", "theme accent hex"),
]


class EmojiProvider:
    def search(self, query: str, limit: int = 30) -> list[dict]:
        q = query.strip()
        scored: list[tuple[float, tuple[str, str, str, str]]] = []
        for entry in CATALOG:
            glyph, name, cat, kws = entry
            if not q:
                sc = 1.0
            else:
                sc = max(
                    fuzzy_score(q, name),
                    fuzzy_score(q, kws) * 0.85,
                    fuzzy_score(q, cat) * 0.6,
                )
                if sc <= 0.0:
                    continue
            scored.append((sc, entry))

        if q:
            scored.sort(key=lambda x: -x[0])

        out: list[dict] = []
        for _sc, (glyph, name, cat, kws) in scored[:limit]:
            codepoints = " ".join(f"U+{ord(ch):04X}" for ch in glyph)
            out.append(
                {
                    "id": f"emoji:{glyph}",
                    "provider": "emoji",
                    "title": name,
                    "subtitle": f"{cat} · {codepoints} · {kws}",
                    "badge": cat.upper(),
                    "icon_path": "",
                    "glyph": glyph,
                    "preview": {
                        "type": "glyph",
                        "title": name,
                        "subtitle": cat,
                        "body": glyph,
                        "meta": [
                            ["Glyph", glyph],
                            ["Unicode", codepoints],
                            ["Category", cat],
                            ["Keywords", kws],
                        ],
                        "actions": [{"id": "copy", "label": "Copy Glyph", "hint": "↵"}],
                    },
                }
            )
        return out

    def execute(self, item_id: str, action: str = "copy") -> dict:
        if action not in ("default", "copy", "alt"):
            return {"ok": False, "close": False, "error": f"Unsupported emoji action: {action}"}
        glyph = item_id.split(":", 1)[1]
        try:
            p = subprocess.Popen(
                ["wl-copy"],
                stdin=subprocess.PIPE,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            assert p.stdin is not None
            p.stdin.write(glyph.encode("utf-8"))
            p.stdin.close()
            return {"ok": True, "close": True, "toast": f"Copied {glyph}"}
        except Exception as exc:
            return {"ok": False, "error": str(exc)}
