pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import "components"

// ORBI — Minimal Obsidian Split Command Palette
//   - Top search bar with `|` separator, Settings gear icon (toggle mode tabs & sort), and clear button
//   - Toggleable mode tabs bar (Apps, ♥ Favs, : Clip, @ Win, = Calc, . Icons, ! Web, > Shell, p: Arch, ; Plug) + live Sort pill
//   - Split body: Left 2-line list (3px left accent bar + ♥ fav heart) | Right Preview Pane
ShellRoot {
    id: root

    readonly property string rootDir: {
        const s = Quickshell.shellDir;
        return s.endsWith("/ui") ? s.slice(0, -3) : s;
    }
    readonly property string sockPath: {
        const explicit = Quickshell.env("ORBI_SOCK_PATH");
        if (explicit && explicit.length > 0) return explicit;
        const rdir = Quickshell.env("ORBI_RUNTIME_DIR") || Quickshell.env("XDG_RUNTIME_DIR");
        if (rdir && rdir.length > 0) return rdir + "/orbi.sock";
        return "/tmp/orbi.sock";
    }
    readonly property string configPath: {
        const explicit = Quickshell.env("ORBI_CONFIG_PATH");
        if (explicit && explicit.length > 0) return explicit;
        const xdgCfg = Quickshell.env("XDG_CONFIG_HOME");
        if (xdgCfg && xdgCfg.length > 0) return xdgCfg + "/orbi/config.json";
        const home = Quickshell.env("HOME");
        if (home && home.length > 0) return home + "/.config/orbi/config.json";
        return rootDir + "/config.json";
    }
    readonly property string iconSource: "file://" + rootDir + "/assets/icon.png"
    readonly property string wordmarkSource: "file://" + rootDir + "/assets/wordmark.png"

    FileView {
        id: configFile
        path: root.configPath
        watchChanges: true
        onFileChanged: reload()

        JsonAdapter {
            id: cfg
            property string accent_color: "#6e8b23"
            property bool show_preview: true
            property bool show_mode_bar: true
            property bool clipboard_watch: false
            property string border_style: "minimal"
            property string border_anim: "none"
            property string sort_mode: "frequent"
            property var enabled_tabs: ["apps", "favorites", "clipboard", "windows", "calc", "emoji", "web", "shell", "packages", "plugins"]
            property var keybindings: ({
                "favorite": "Ctrl+F",
                "hide": "Ctrl+H",
                "delete": "Delete",
                "clear": "Ctrl+L",
                "settings": "Ctrl+,"
            })
            property int max_results: 100
        }
    }

    readonly property var defaultKeybindings: ({
        "favorite": "Ctrl+F",
        "hide": "Ctrl+H",
        "delete": "Delete",
        "clear": "Ctrl+L",
        "settings": "Ctrl+,"
    })

    function isSpecialUnmodifiedKey(kname) {
        if (kname === "Delete" || kname === "Insert") return true;
        return /^F([1-9]|1[0-2])$/.test(kname);
    }

    function isValidKeybindCombo(comboStr) {
        if (!comboStr) return false;
        const parts = String(comboStr).trim().split("+").map(p => p.trim()).filter(p => p.length > 0);
        if (parts.length === 0) return false;
        const key = parts[parts.length - 1];
        const mods = parts.slice(0, -1).map(m => m.toLowerCase());
        const hasCtrlOrAlt = mods.indexOf("ctrl") >= 0 || mods.indexOf("alt") >= 0;
        if (hasCtrlOrAlt) return true;
        return mods.length === 0 && isSpecialUnmodifiedKey(key);
    }

    function mergeKeybindings(raw) {
        const d = defaultKeybindings;
        const src = raw || {};
        const keys = ["favorite", "hide", "delete", "clear", "settings"];
        const out = {};
        const seen = {};
        for (let i = 0; i < keys.length; i++) {
            const k = keys[i];
            const cand = (src[k] && String(src[k]).trim()) || d[k];
            const norm = cand.replace(/\s+/g, "").toLowerCase();
            if (isValidKeybindCombo(cand) && !seen[norm]) {
                out[k] = cand;
                seen[norm] = true;
            } else {
                out[k] = d[k];
                seen[d[k].toLowerCase()] = true;
            }
        }
        return out;
    }

    function findKeybindConflict(actionId, combo) {
        const norm = String(combo).trim().replace(/\s+/g, "").toLowerCase();
        const labels = {
            "favorite": "Favorite App",
            "hide": "Hide App",
            "delete": "Delete / Close",
            "clear": "Clear Search",
            "settings": "Open Settings"
        };
        const keys = Object.keys(labels);
        for (let i = 0; i < keys.length; i++) {
            const k = keys[i];
            if (k === actionId) continue;
            const existing = String((root.keybindings && root.keybindings[k]) || "").trim().replace(/\s+/g, "").toLowerCase();
            if (existing === norm) return labels[k];
        }
        return "";
    }

    function keyCodeToName(keyCode) {
        if (keyCode >= Qt.Key_A && keyCode <= Qt.Key_Z) {
            return String.fromCharCode(keyCode);
        }
        if (keyCode >= Qt.Key_0 && keyCode <= Qt.Key_9) {
            return String.fromCharCode(keyCode);
        }
        if (keyCode >= Qt.Key_F1 && keyCode <= Qt.Key_F12) {
            return "F" + (keyCode - Qt.Key_F1 + 1);
        }
        switch (keyCode) {
            case Qt.Key_Delete:    return "Delete";
            case Qt.Key_Backspace: return "Backspace";
            case Qt.Key_Insert:    return "Insert";
            case Qt.Key_Home:      return "Home";
            case Qt.Key_End:       return "End";
            case Qt.Key_Comma:     return ",";
            case Qt.Key_Period:    return ".";
            case Qt.Key_Slash:     return "/";
            case Qt.Key_Semicolon: return ";";
            case Qt.Key_Minus:     return "-";
            case Qt.Key_Equal:     return "=";
            case Qt.Key_Space:     return "Space";
            default:               return "";
        }
    }

    function formatKeyEvent(event) {
        if (event.key === Qt.Key_Control || event.key === Qt.Key_Shift
            || event.key === Qt.Key_Alt || event.key === Qt.Key_Meta
            || event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R
            || event.key === Qt.Key_CapsLock || event.key === Qt.Key_NumLock) {
            return "";
        }
        const kname = keyCodeToName(event.key);
        if (!kname) return "";
        const parts = [];
        if ((event.modifiers & Qt.ControlModifier) !== 0) parts.push("Ctrl");
        if ((event.modifiers & Qt.AltModifier) !== 0)     parts.push("Alt");
        if ((event.modifiers & Qt.ShiftModifier) !== 0)   parts.push("Shift");
        parts.push(kname);
        return parts.join("+");
    }

    function matchesKeybind(event, comboStr) {
        if (!comboStr) return false;
        const formatted = formatKeyEvent(event);
        if (!formatted) return false;
        return formatted.toLowerCase() === String(comboStr).trim().replace(/\s+/g, "").toLowerCase();
    }

    readonly property color accentColor: cfg.accent_color || "#6e8b23"

    // Local reactive mirrors for instant zero-lag toggles (also persisted via daemon update_config)
    property bool showModeBar: cfg.show_mode_bar
    property bool showPreview: cfg.show_preview
    property bool clipboardWatch: cfg.clipboard_watch
    property string borderStyle: cfg.border_style || "minimal"
    property string borderAnim: (cfg.border_anim === "blob" || cfg.border_anim === "mist") ? "aura" : (cfg.border_anim || "none")
    property string sortMode: cfg.sort_mode || "frequent"
    property var enabledTabs: cfg.enabled_tabs || ["apps", "favorites", "clipboard", "windows", "calc", "emoji", "web", "shell", "packages", "plugins"]
    property var keybindings: mergeKeybindings(cfg.keybindings)
    property string capturingKeybindId: ""
    property bool settingsOpen: false
    property bool asciiLockActive: false

    Connections {
        target: cfg
        function onShow_mode_barChanged() { root.showModeBar = cfg.show_mode_bar; }
        function onShow_previewChanged() { root.showPreview = cfg.show_preview; }
        function onClipboard_watchChanged() { root.clipboardWatch = cfg.clipboard_watch; }
        function onBorder_styleChanged() { root.borderStyle = cfg.border_style || "minimal"; }
        function onBorder_animChanged() {
            const v = cfg.border_anim || "none";
            root.borderAnim = (v === "blob" || v === "mist") ? "aura" : v;
        }
        function onSort_modeChanged() { root.sortMode = cfg.sort_mode || "frequent"; }
        function onEnabled_tabsChanged() {
            if (cfg.enabled_tabs) root.enabledTabs = cfg.enabled_tabs;
        }
        function onKeybindingsChanged() {
            root.keybindings = root.mergeKeybindings(cfg.keybindings);
        }
    }

    readonly property var allModeTabs: [
        { id: "apps",      pfx: "",   lbl: "Apps" },
        { id: "favorites", pfx: "f:", lbl: "♥ Favs" },
        { id: "clipboard", pfx: ":",  lbl: ": Clip" },
        { id: "windows",   pfx: "@",  lbl: "@ Win" },
        { id: "calc",      pfx: "=",  lbl: "= Calc" },
        { id: "emoji",     pfx: ".",  lbl: ". Icons" },
        { id: "web",       pfx: "!",  lbl: "! Web" },
        { id: "shell",     pfx: ">",  lbl: "> Shell" },
        { id: "packages",  pfx: "p:", lbl: "p: Arch" },
        { id: "plugins",   pfx: ";",  lbl: "; Plug" }
    ]

    readonly property var visibleModeTabs: {
        const en = root.enabledTabs || [];
        const out = [];
        for (let i = 0; i < allModeTabs.length; i++) {
            const t = allModeTabs[i];
            if (t.id === "apps" || en.indexOf(t.id) >= 0) {
                out.push(t);
            }
        }
        return out;
    }

    readonly property var sortOptions: [
        { id: "frequent",  lbl: "󰒺 Frequent" },
        { id: "az",        lbl: "󰒼 A–Z" },
        { id: "za",        lbl: "󰒽 Z–A" },
        { id: "favorites", lbl: "♥ Favs First" }
    ]

    readonly property string sortLabel: {
        for (let i = 0; i < sortOptions.length; i++) {
            if (sortOptions[i].id === root.sortMode) return sortOptions[i].lbl;
        }
        return "󰒺 Frequent";
    }

    // State
    property bool isOpen: false
    property bool dmenuMode: false
    property string dmenuId: ""
    property string dmenuPrompt: "Select"
    property var dmenuRawItems: []

    property string queryText: ""
    property int reqSeq: 0
    property var modeInfo: ({ id: "apps", label: "APPS", glyph: "󰣆", hint: "↵ Open · Ctrl+F Favorite · Shift+↵ Terminal · : Clip · @ Win · = Calc" })
    property var items: []
    property int selectedIndex: 0
    property bool preserveListPosition: false
    property bool keyboardNav: false
    property string toastMessage: ""

    onSelectedIndexChanged: {
        if (resultsList && resultsList.currentIndex !== selectedIndex) {
            resultsScrollAnim.stop();
            resultsList.currentIndex = selectedIndex;
        }
    }
    property var hiddenApps: []

    readonly property var selectedItem: (selectedIndex >= 0 && selectedIndex < items.length) ? items[selectedIndex] : null
    readonly property string modeId: modeInfo.id || "apps"

    Socket {
        id: sock
        path: root.sockPath
        connected: true

        onConnectionStateChanged: {
            if (sock.connected) {
                root.sendMsg({ cmd: "ui_register" });
                if (root.isOpen && !root.dmenuMode) {
                    root.dispatchQuery(root.queryText);
                }
            } else {
                reconnectTimer.restart();
            }
        }

        parser: SplitParser {
            onRead: line => root.handleServerMessage(line)
        }
    }

    Timer {
        id: reconnectTimer
        interval: 1200
        repeat: false
        onTriggered: {
            if (!sock.connected) {
                sock.connected = false;
                sock.connected = true;
            }
        }
    }

    Timer {
        id: queryDebounce
        interval: (root.queryText.toLowerCase().startsWith("p:") || root.queryText.startsWith(";")) ? 180 : 20
        repeat: false
        onTriggered: root.dispatchQuery(root.queryText)
    }

    Timer {
        id: toastTimer
        interval: 1800
        repeat: false
        onTriggered: root.toastMessage = ""
    }

    Timer {
        id: focusTimer
        interval: 16
        repeat: false
        onTriggered: {
            searchInput.forceActiveFocus();
            searchInput.cursorPosition = searchInput.text.length;
        }
    }

    function sendMsg(obj) {
        if (!sock.connected) return false;
        sock.write(JSON.stringify(obj) + "\n");
        sock.flush();
        return true;
    }

    function saveConfigPatch(patch) {
        sendMsg({ cmd: "update_config", patch: patch });
    }

    function cycleSortMode() {
        const order = ["frequent", "az", "za", "favorites"];
        const idx = order.indexOf(root.sortMode);
        const next = order[(idx + 1) % order.length];
        setSortMode(next);
    }

    function setSortMode(mode) {
        root.sortMode = mode;
        saveConfigPatch({ sort_mode: mode });
        dispatchQuery(root.queryText);
    }

    function toggleTabVisibility(tabId) {
        const cur = (root.enabledTabs || []).slice();
        const idx = cur.indexOf(tabId);
        if (idx >= 0) cur.splice(idx, 1);
        else cur.push(tabId);
        if (cur.indexOf("apps") < 0) cur.unshift("apps");
        root.enabledTabs = cur;
        saveConfigPatch({ enabled_tabs: cur });
    }

    function showToast(msg, durationMs) {
        if (!msg) return;
        toastMessage = msg;
        toastTimer.interval = durationMs || 2200;
        toastTimer.restart();
    }

    function openNormal(prefix) {
        dmenuMode = false;
        dmenuId = "";
        dmenuRawItems = [];
        settingsOpen = false;
        toastMessage = "";
        queryText = prefix || "";
        preserveListPosition = false;
        keyboardNav = false;
        selectedIndex = 0;
        searchInput.text = queryText;
        isOpen = true;
        resultsList.positionViewAtBeginning();
        dispatchQuery(queryText);
        focusTimer.restart();
    }

    function openDmenu(id, prompt, rawItems) {
        dmenuMode = true;
        dmenuId = id;
        dmenuPrompt = prompt || "Select";
        dmenuRawItems = rawItems || [];
        settingsOpen = false;
        toastMessage = "";
        queryText = "";
        modeInfo = { id: "dmenu", label: dmenuPrompt.toUpperCase(), glyph: "󰍉", hint: "↵ Select · Esc Cancel" };
        selectedIndex = 0;
        searchInput.text = "";
        filterDmenu("");
        isOpen = true;
        resultsList.positionViewAtBeginning();
        focusTimer.restart();
    }

    function closeLauncher(cancelDmenu) {
        if (cancelDmenu && dmenuMode && dmenuId) {
            sendMsg({ cmd: "dmenu_reply", dmenu_id: dmenuId, value: null });
        }
        brandBtn.resetEasterEgg();
        toastTimer.stop();
        toastMessage = "";
        capturingKeybindId = "";
        settingsOpen = false;
        isOpen = false;
        dmenuMode = false;
        dmenuId = "";
    }

    function filterDmenu(q) {
        const ql = (q || "").trim().toLowerCase();
        const out = [];
        for (let i = 0; i < dmenuRawItems.length; i++) {
            const line = String(dmenuRawItems[i]);
            if (!ql || line.toLowerCase().indexOf(ql) >= 0) {
                out.push({
                    id: "dmenu:" + i,
                    provider: "dmenu",
                    title: line,
                    subtitle: "",
                    badge: "",
                    icon_path: "",
                    glyph: "󰅂",
                    rawValue: line,
                    preview: null
                });
            }
        }
        items = out;
        selectedIndex = out.length > 0 ? 0 : -1;
    }

    function dispatchQuery(txt) {
        if (dmenuMode) {
            filterDmenu(txt);
            return;
        }
        reqSeq += 1;
        sendMsg({ cmd: "query", req_id: reqSeq, text: txt || "", sort_mode: root.sortMode });
    }

    function triggerAction(actionId) {
        if (!selectedItem) return;
        if (dmenuMode) {
            const val = selectedItem.rawValue !== undefined ? selectedItem.rawValue : selectedItem.title;
            const id = dmenuId;
            dmenuMode = false;
            dmenuId = "";
            isOpen = false;
            sendMsg({ cmd: "dmenu_reply", dmenu_id: id, value: val });
            return;
        }
        const act = actionId || "default";
        if (act === "favorite" || act === "hide" || act === "delete") {
            preserveListPosition = true;
        }
        sendMsg({
            cmd: "exec",
            provider: selectedItem.provider,
            id: selectedItem.id,
            action: act
        });
    }

    function handleServerMessage(raw) {
        const line = (raw || "").trim();
        if (!line) return;
        let msg;
        try {
            msg = JSON.parse(line);
        } catch (e) {
            return;
        }
        const ev = msg.event || "";
        if (ev === "toggle") {
            const pfx = msg.prefix || "";
            if (isOpen && !dmenuMode && (!pfx || queryText.startsWith(pfx))) {
                closeLauncher(false);
            } else {
                openNormal(pfx);
            }
        } else if (ev === "open") {
            openNormal(msg.prefix || "");
        } else if (ev === "close") {
            closeLauncher(true);
        } else if (ev === "dmenu") {
            openDmenu(msg.dmenu_id || "", msg.prompt || "Select", msg.items || []);
        } else if (ev === "results") {
            if (dmenuMode) return;
            if (msg.req_id !== undefined && msg.req_id < reqSeq) return;
            if (msg.mode) modeInfo = msg.mode;

            const keepPos = root.preserveListPosition;
            root.preserveListPosition = false;
            const prevY = resultsList.contentY;
            const prevIdx = root.selectedIndex;

            items = msg.items || [];
            const targetIdx = items.length > 0
                ? (keepPos ? Math.min(Math.max(0, prevIdx), items.length - 1) : 0)
                : -1;
            selectedIndex = targetIdx;

            Qt.callLater(function() {
                if (targetIdx >= 0 && targetIdx < resultsList.count) {
                    const oldDur = resultsList.highlightMoveDuration;
                    resultsList.highlightMoveDuration = 0;
                    if (keepPos) {
                        const maxY = Math.max(0, resultsList.contentHeight - resultsList.height);
                        resultsList.contentY = Math.min(prevY, maxY);
                    } else {
                        resultsList.positionViewAtBeginning();
                    }
                    resultsList.currentIndex = targetIdx;
                    resultsList.positionViewAtIndex(targetIdx, ListView.Contain);
                    resultsList.highlightMoveDuration = oldDur;
                }
            });
        } else if (ev === "ready") {
            if (msg.config_error) {
                showToast(msg.config_error);
            }
        } else if (ev === "hidden_list") {
            hiddenApps = msg.items || [];
            if (msg.refresh) dispatchQuery(queryText);
        } else if (ev === "config_updated") {
            if (msg.ok === false) {
                showToast(msg.error || "Failed to save settings");
            }
        } else if (ev === "exec_result") {
            if (msg.set_query !== undefined) {
                queryText = msg.set_query;
                searchInput.text = queryText;
                searchInput.cursorPosition = queryText.length;
                dispatchQuery(queryText);
            }
            if (msg.toast) showToast(msg.toast);
            if (msg.close) closeLauncher(false);
            else if (msg.refresh) dispatchQuery(queryText);
        } else if (ev === "quit") {
            Qt.quit();
        }
    }

    PanelWindow {
        id: win
        visible: root.isOpen
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        WlrLayershell.namespace: "orbi-ui"

        // Subtle calm scrim
        Rectangle {
            anchors.fill: parent
            color: "#38000000"

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                cursorShape: root.asciiLockActive ? Qt.ForbiddenCursor : Qt.ArrowCursor
                onClicked: {
                    if (!root.asciiLockActive) root.closeLauncher(true);
                }
            }
        }

        // Smooth multi-layer feathered ambient drop shadow behind the floating window
        // (painted once on resize -> 0% CPU; completely hidden when borderStyle === "none")
        Canvas {
            id: cardShadowCanvas
            visible: root.borderStyle !== "none"
            anchors.fill: card
            anchors.margins: -36
            opacity: card.opacity
            z: 0

            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()

            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const w = width;
                const h = height;
                if (w < 80 || h < 80) return;

                const pad = 36.0;
                const layers = [
                    { spread: 24, dy: 10, r: 34, a: 0.045 },
                    { spread: 18, dy: 8,  r: 28, a: 0.065 },
                    { spread: 13, dy: 6,  r: 24, a: 0.085 },
                    { spread: 8,  dy: 4,  r: 20, a: 0.115 },
                    { spread: 4,  dy: 2,  r: 16, a: 0.145 },
                    { spread: 1,  dy: 1,  r: 14, a: 0.160 }
                ];

                for (let i = 0; i < layers.length; i++) {
                    const L = layers[i];
                    const x = pad - L.spread;
                    const y = pad - L.spread + L.dy;
                    const rw = w - 2 * pad + 2 * L.spread;
                    const rh = h - 2 * pad + 2 * L.spread;
                    const r = L.r;
                    ctx.beginPath();
                    ctx.moveTo(x + r, y);
                    ctx.lineTo(x + rw - r, y);
                    ctx.arcTo(x + rw, y, x + rw, y + r, r);
                    ctx.lineTo(x + rw, y + rh - r);
                    ctx.arcTo(x + rw, y + rh, x + rw - r, y + rh, r);
                    ctx.lineTo(x + r, y + rh);
                    ctx.arcTo(x, y + rh, x, y + rh - r, r);
                    ctx.lineTo(x, y + r);
                    ctx.arcTo(x, y, x + r, y, r);
                    ctx.closePath();
                    ctx.fillStyle = "rgba(0, 0, 0, " + L.a + ")";
                    ctx.fill();
                }
            }
        }

        // From Uiverse.io by dylanharriscameron - https://uiverse.io/dylanharriscameron/stupid-mole-90
        // MIT License, Copyright (c) dylanharriscameron (Dylan)
        //
        // From Uiverse.io by joey_8229 - https://uiverse.io/joey_8229/tough-impala-23
        // MIT License, Copyright (c) dylanharriscameron (Dylan), joey_8229 (Joey Walter)
        //
        // Merged & adapted for ORBI ("aura"):
        //   - Continuous orbiting accent orb + opposite misty echo gliding smoothly along the card edge
        //   - 96px overscan canvas guarantees the soft outer glow decays to 0.00 alpha with ZERO rectangular clipping
        //   - Precision 2px luminous glass rim wraps flush around `card` (no blocky bezel box)
        Canvas {
            id: auraBackdropCanvas
            readonly property bool isAura: root.borderAnim === "aura"
            visible: isAura
            anchors.fill: card
            anchors.margins: -96
            opacity: card.opacity
            z: 1

            property color accent: root.accentColor
            property real auraPhase: 0.0

            NumberAnimation on auraPhase {
                from: 0.0
                to: 1.0
                duration: 6400
                loops: Animation.Infinite
                running: root.isOpen && auraBackdropCanvas.isAura
            }

            onAuraPhaseChanged: requestPaint()
            onAccentChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()

            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const w = width;
                const h = height;
                if (w < 220 || h < 220) return;

                const p = 96.0; // exact card inset inside this 96px-overscan canvas
                const cw = w - 2 * p;
                const ch = h - 2 * p;
                const r = 13.5;
                const c = accent;

                // Continuous arc-length parameterization along the card perimeter
                const topLen = Math.max(1, cw - 2 * r);
                const sideLen = Math.max(1, ch - 2 * r);
                const arcLen = Math.PI * 0.5 * r;
                const totalLen = 2 * topLen + 2 * sideLen + 4 * arcLen;

                function perimPoint(frac) {
                    let d = (((frac % 1.0) + 1.0) % 1.0) * totalLen;
                    if (d <= topLen) return { x: p + r + d, y: p };
                    d -= topLen;
                    if (d <= arcLen) {
                        const a = -Math.PI * 0.5 + (d / arcLen) * (Math.PI * 0.5);
                        return { x: w - p - r + Math.cos(a) * r, y: p + r + Math.sin(a) * r };
                    }
                    d -= arcLen;
                    if (d <= sideLen) return { x: w - p, y: p + r + d };
                    d -= sideLen;
                    if (d <= arcLen) {
                        const a = (d / arcLen) * (Math.PI * 0.5);
                        return { x: w - p - r + Math.cos(a) * r, y: h - p - r + Math.sin(a) * r };
                    }
                    d -= arcLen;
                    if (d <= topLen) return { x: w - p - r - d, y: h - p };
                    d -= topLen;
                    if (d <= arcLen) {
                        const a = Math.PI * 0.5 + (d / arcLen) * (Math.PI * 0.5);
                        return { x: p + r + Math.cos(a) * r, y: h - p - r + Math.sin(a) * r };
                    }
                    d -= arcLen;
                    if (d <= sideLen) return { x: p, y: h - p - r - d };
                    d -= sideLen;
                    const a = Math.PI + (d / arcLen) * (Math.PI * 0.5);
                    return { x: p + r + Math.cos(a) * r, y: p + r + Math.sin(a) * r };
                }

                const primary = perimPoint(auraPhase);
                const echo = perimPoint(auraPhase + 0.5);

                // 1. Feather-soft outer ambient blooms (radius 88px < 96px margin -> ZERO hard clip edge ever!)
                function drawOuterBloom(pt, rad, peakA) {
                    const g = ctx.createRadialGradient(pt.x, pt.y, 0, pt.x, pt.y, rad);
                    g.addColorStop(0.00, Qt.rgba(c.r, c.g, c.b, peakA));
                    g.addColorStop(0.28, Qt.rgba(c.r, c.g, c.b, peakA * 0.48));
                    g.addColorStop(0.60, Qt.rgba(c.r, c.g, c.b, peakA * 0.14));
                    g.addColorStop(0.85, Qt.rgba(c.r, c.g, c.b, peakA * 0.03));
                    g.addColorStop(1.00, Qt.rgba(c.r, c.g, c.b, 0.0));
                    ctx.beginPath();
                    ctx.arc(pt.x, pt.y, rad, 0, Math.PI * 2);
                    ctx.fillStyle = g;
                    ctx.fill();
                }

                drawOuterBloom(echo, 84, 0.15);
                drawOuterBloom(primary, 90, 0.34);

                // 2. Precision flush 2px glass rim lit dynamically by both orbs (merged Blob + Mist)
                function traceRim(inset) {
                    const x = p - inset;
                    const y = p - inset;
                    const rw = cw + inset * 2;
                    const rh = ch + inset * 2;
                    const rr = r + inset;
                    ctx.beginPath();
                    ctx.moveTo(x + rr, y);
                    ctx.lineTo(x + rw - rr, y);
                    ctx.arcTo(x + rw, y, x + rw, y + rr, rr);
                    ctx.lineTo(x + rw, y + rh - rr);
                    ctx.arcTo(x + rw, y + rh, x + rw - rr, y + rh, rr);
                    ctx.lineTo(x + rr, y + rh);
                    ctx.arcTo(x, y + rh, x, y + rh - rr, rr);
                    ctx.lineTo(x, y + rr);
                    ctx.arcTo(x, y, x + rr, y, rr);
                    ctx.closePath();
                }

                // Subtle frosted hairline all the way around
                traceRim(0.8);
                ctx.strokeStyle = "rgba(255, 255, 255, 0.11)";
                ctx.lineWidth = 1.2;
                ctx.stroke();

                // Soft misty echo highlight along opposite edge
                const echoRim = ctx.createRadialGradient(echo.x, echo.y, 0, echo.x, echo.y, 210);
                echoRim.addColorStop(0.0, Qt.rgba(c.r, c.g, c.b, 0.52));
                echoRim.addColorStop(0.5, Qt.rgba(c.r, c.g, c.b, 0.18));
                echoRim.addColorStop(1.0, Qt.rgba(c.r, c.g, c.b, 0.0));
                traceRim(0.8);
                ctx.strokeStyle = echoRim;
                ctx.lineWidth = 1.8;
                ctx.stroke();

                // Vivid luminous primary accent orb riding the glass rim
                const priRim = ctx.createRadialGradient(primary.x, primary.y, 0, primary.x, primary.y, 230);
                priRim.addColorStop(0.00, Qt.rgba(Math.min(1, c.r + 0.32), Math.min(1, c.g + 0.32), Math.min(1, c.b + 0.32), 1.0));
                priRim.addColorStop(0.28, Qt.rgba(c.r, c.g, c.b, 0.92));
                priRim.addColorStop(0.65, Qt.rgba(c.r, c.g, c.b, 0.28));
                priRim.addColorStop(1.00, Qt.rgba(c.r, c.g, c.b, 0.0));
                traceRim(0.8);
                ctx.strokeStyle = priRim;
                ctx.lineWidth = 2.2;
                ctx.stroke();
            }
        }

        // Single Unified Minimal Obsidian Split Window
        Rectangle {
            id: card
            z: 2
            readonly property bool showPane: root.showPreview && !root.dmenuMode
            readonly property bool hasModeBar: root.showModeBar && !root.dmenuMode

            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round((parent.height - height) / 2) + (root.isOpen ? 0 : 8)
            width: Math.min(parent.width - 56, showPane ? 880 : 580)
            height: Math.min(parent.height - 130, 544)
            radius: 13
            color: "#f0141416"
            // "none": zero border & zero shadow; "minimal": crisp visible 1.5px frosted rim + drop shadow
            border.width: root.borderStyle === "minimal" ? 1.5 : 0
            border.color: root.borderStyle === "minimal" ? "#565662" : "transparent"
            clip: true
            opacity: root.isOpen ? 1.0 : 0.0

            Behavior on y { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 110 } }

            MouseArea { anchors.fill: parent }

            // 1. Top Search & Toggleable Mode Chips Header
            Item {
                id: topHeader
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: card.hasModeBar ? 86 : 56

                Column {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    anchors.topMargin: 11
                    anchors.bottomMargin: 8
                    spacing: 8

                    // Row 1: Mode Pill  |  Search Input  [Clear] [Settings]
                    Row {
                        width: parent.width
                        height: 34
                        spacing: 10

                        Rectangle {
                            id: modePill
                            anchors.verticalCenter: parent.verticalCenter
                            height: 26
                            width: modeRow.implicitWidth + 16
                            radius: 7
                            color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
                            border.width: 1
                            border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.65)

                            Row {
                                id: modeRow
                                anchors.centerIn: parent
                                spacing: 6

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.modeInfo.glyph || "󰣆"
                                    color: root.modeId === "favorites" ? "#f472b6" : root.accentColor
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 12
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.modeInfo.label || "APPS"
                                    color: "#f4f4f5"
                                    font.family: "Manrope"
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    font.letterSpacing: 0.6
                                }
                            }
                        }

                        // Crisp vertical separator `|` between mode pill and search input
                        Rectangle {
                            id: pipeSep
                            anchors.verticalCenter: parent.verticalCenter
                            width: 1
                            height: 18
                            color: "#3a3a42"
                        }

                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - modePill.width - pipeSep.width - clearBtn.width - brandBtn.width - 40
                            height: 30
                            clip: true

                            Text {
                                visible: searchInput.text.length === 0
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: parent.right
                                text: root.dmenuMode
                                    ? (root.dmenuPrompt + "…")
                                    : "Search apps, or type f: : = @ . ! > p: ;"
                                color: "#63636b"
                                font.family: "Manrope"
                                font.pixelSize: 15
                                elide: Text.ElideRight
                            }

                            TextInput {
                                id: searchInput
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: parent.right
                                color: "#f4f4f5"
                                selectionColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.42)
                                selectedTextColor: "#ffffff"
                                font.family: "Manrope"
                                font.pixelSize: 15
                                font.weight: Font.Medium
                                clip: true
                                focus: true

                                onTextChanged: {
                                    root.queryText = searchInput.text;
                                    root.preserveListPosition = false;
                                    root.selectedIndex = 0;
                                    if (root.dmenuMode) {
                                        root.filterDmenu(searchInput.text);
                                    } else {
                                        queryDebounce.restart();
                                    }
                                }

                                Keys.onPressed: event => {
                                    // Live keybinding capture mode while editing a shortcut in Settings
                                    if (root.capturingKeybindId.length > 0) {
                                        event.accepted = true;
                                        if (event.key === Qt.Key_Escape && event.modifiers === Qt.NoModifier) {
                                            root.capturingKeybindId = "";
                                            return;
                                        }
                                        const combo = root.formatKeyEvent(event);
                                        if (combo.length > 0) {
                                            if (!root.isValidKeybindCombo(combo)) {
                                                root.showToast("Use Ctrl/Alt + key (or Delete / F1–F12)");
                                                return;
                                            }
                                            const conflict = root.findKeybindConflict(root.capturingKeybindId, combo);
                                            if (conflict.length > 0) {
                                                root.showToast("Shortcut " + combo + " already used by " + conflict);
                                                return;
                                            }
                                            const nextKb = Object.assign({}, root.keybindings);
                                            nextKb[root.capturingKeybindId] = combo;
                                            root.keybindings = nextKb;
                                            root.capturingKeybindId = "";
                                            root.saveConfigPatch({ keybindings: nextKb });
                                            root.showToast("Shortcut updated: " + combo);
                                        }
                                        return;
                                    }

                                    if (event.key === Qt.Key_Escape) {
                                        event.accepted = true;
                                        if (root.asciiLockActive) {
                                            root.closeLauncher(true);
                                        } else if (root.settingsOpen) {
                                            root.settingsOpen = false;
                                        } else {
                                            root.closeLauncher(true);
                                        }
                                    } else if (root.asciiLockActive) {
                                        event.accepted = true;
                                        return;
                                    } else if (root.matchesKeybind(event, root.keybindings.settings) && !root.dmenuMode) {
                                        event.accepted = true;
                                        root.settingsOpen = !root.settingsOpen;
                                        if (root.settingsOpen) root.sendMsg({ cmd: "list_hidden" });
                                        else searchInput.forceActiveFocus();
                                        return;
                                    } else if (root.settingsOpen) {
                                        event.accepted = true;
                                        return;
                                    } else if (event.key === Qt.Key_Down) {
                                        event.accepted = true;
                                        root.keyboardNav = true;
                                        if (root.items.length > 0 && root.selectedIndex < root.items.length - 1) {
                                            root.selectedIndex += 1;
                                        }
                                    } else if (event.key === Qt.Key_Up) {
                                        event.accepted = true;
                                        root.keyboardNav = true;
                                        if (root.items.length > 0 && root.selectedIndex > 0) {
                                            root.selectedIndex -= 1;
                                        }
                                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                        event.accepted = true;
                                        const isShift = (event.modifiers & Qt.ShiftModifier) !== 0;
                                        root.triggerAction(isShift ? "alt" : "default");
                                    } else if ((event.modifiers & Qt.AltModifier) !== 0 && event.key >= Qt.Key_1 && event.key <= Qt.Key_3) {
                                        const wantHint = "Alt+" + (event.key - Qt.Key_1 + 1);
                                        const acts = (root.selectedItem && root.selectedItem.preview && root.selectedItem.preview.actions) || [];
                                        for (let ai = 0; ai < acts.length; ai++) {
                                            if (acts[ai] && acts[ai].hint === wantHint && acts[ai].id) {
                                                event.accepted = true;
                                                root.triggerAction(acts[ai].id);
                                                break;
                                            }
                                        }
                                    } else if (root.matchesKeybind(event, root.keybindings.favorite)) {
                                        event.accepted = true;
                                        if (root.selectedItem && root.selectedItem.provider === "apps") {
                                            root.triggerAction("favorite");
                                        }
                                    } else if (root.matchesKeybind(event, root.keybindings.hide)) {
                                        event.accepted = true;
                                        if (root.selectedItem && root.selectedItem.provider === "apps") {
                                            root.triggerAction("hide");
                                        }
                                    } else if (root.matchesKeybind(event, root.keybindings.delete)) {
                                        // Only trigger destructive delete/close in Clipboard & Windows modes.
                                        // If bound to plain Delete, require cursor at end so editing text still works.
                                        const isPlainDelete = event.key === Qt.Key_Delete && event.modifiers === Qt.NoModifier;
                                        if (!isPlainDelete || searchInput.cursorPosition === searchInput.text.length) {
                                            if (root.selectedItem && (root.selectedItem.provider === "clipboard" || root.selectedItem.provider === "windows")) {
                                                event.accepted = true;
                                                root.triggerAction("delete");
                                            }
                                        }
                                    } else if (root.matchesKeybind(event, root.keybindings.clear)) {
                                        event.accepted = true;
                                        searchInput.text = "";
                                        root.dispatchQuery("");
                                    }
                                }
                            }
                        }

                        // Clear query button
                        Rectangle {
                            id: clearBtn
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24
                            height: 24
                            radius: 6
                            color: clearMa.containsMouse ? "#242428" : "transparent"
                            opacity: searchInput.text.length > 0 ? 1.0 : 0.0
                            Behavior on opacity { NumberAnimation { duration: 100 } }

                            Text {
                                anchors.centerIn: parent
                                text: "󰅖"
                                color: "#8b8b94"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 13
                            }

                            MouseArea {
                                id: clearMa
                                anchors.fill: parent
                                enabled: searchInput.text.length > 0
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    searchInput.text = "";
                                    searchInput.forceActiveFocus();
                                }
                            }
                        }

                        // Interactive ORBI brand wordmark with subtle hover lift + 10-click shatter Easter egg
                        Item {
                            id: brandBtn
                            anchors.verticalCenter: parent.verticalCenter
                            width: headerWordmark.width + 8
                            height: headerWordmark.height

                            property int clickCount: 0
                            property int shatterCount: 0
                            property bool shattered: false
                            property real shakeX: 0
                            property real shakeRot: 0

                            function resetEasterEgg() {
                                clickResetTimer.stop();
                                reassembleTimer.stop();
                                shakeAnim.stop();
                                shatterTimer.stop();
                                shatterCanvas.visible = false;
                                shatterCanvas.shards = [];
                                clickCount = 0;
                                shatterCount = 0;
                                shattered = false;
                                shakeX = 0;
                                root.asciiLockActive = false;
                                crackCanvas.requestPaint();
                            }

                            function triggerClick() {
                                if (shattered) return;
                                clickCount += 1;
                                clickResetTimer.restart();
                                shakeAnim.restart();
                                crackCanvas.requestPaint();

                                if (clickCount >= 10) {
                                    shattered = true;
                                    clickCount = 0;
                                    shatterCount += 1;
                                    clickResetTimer.stop();
                                    const pt = brandBtn.mapToItem(card, brandBtn.width / 2, brandBtn.height / 2);
                                    shatterCanvas.explode(pt.x, pt.y, headerWordmark.width, headerWordmark.height);

                                    if (shatterCount === 1) {
                                        root.showToast("GREAT. JUST GREAT. FOR THE LOVE OF CODE, STOP TOUCHING THE FUCKING THING!!! ASSHOLE!...", 10000);
                                        reassembleTimer.restart();
                                    } else if (shatterCount === 2) {
                                        root.showToast("OOOH, A SECOND TIME, YOU BITCH?! WHAT PART OF DON'T TOUCH DIDN'T COMPUTE?! Huh!...", 10000);
                                        reassembleTimer.restart();
                                    } else if (shatterCount === 3) {
                                        root.showToast("OOO! DO YOU WANT TO GET SPANKED BY A PIECE OF SOFTWARE?! I THINK YOU FUCKING NEED IT!", 10000);
                                        reassembleTimer.restart();
                                    } else {
                                        root.asciiLockActive = true;
                                        root.showToast("I'M DONE. I'M NOT FIXING SHIT ANYMORE.. FUCK YOU!!!...", 60000);
                                        searchInput.forceActiveFocus();
                                    }
                                }
                            }

                            Timer {
                                id: clickResetTimer
                                interval: 1800
                                onTriggered: {
                                    brandBtn.clickCount = 0;
                                    crackCanvas.requestPaint();
                                }
                            }

                            Timer {
                                id: reassembleTimer
                                interval: 10000
                                onTriggered: {
                                    brandBtn.shattered = false;
                                    crackCanvas.requestPaint();
                                    if (brandBtn.shatterCount === 1) {
                                        root.showToast("FIXED!!! NOW KEEP YOUR HANDS TO YOURSELF BEFORE I BUG YOUR MOM...", 10000);
                                    } else if (brandBtn.shatterCount === 2) {
                                        root.showToast("FIXED AGAIN, SHITHEAD! I'M NOT YOUR FUCKING TOY.", 10000);
                                    } else if (brandBtn.shatterCount === 3) {
                                        root.showToast("FIXED ONCE MORE. NEXT TIME, IT'S YOUR ASS GETTING REPAIRED...", 10000);
                                    } else {
                                        root.showToast("I'M DONE. I'M NOT FIXING SHIT ANYMORE... FUCK YOU!!!....", 10000);
                                    }
                                }
                            }

                            SequentialAnimation {
                                id: shakeAnim
                                PropertyAnimation {
                                    target: brandBtn
                                    property: "shakeX"
                                    to: (brandBtn.clickCount % 2 === 0 ? 1 : -1) * Math.min(7, 1.2 + brandBtn.clickCount * 0.6)
                                    duration: 38
                                }
                                PropertyAnimation {
                                    target: brandBtn
                                    property: "shakeX"
                                    to: (brandBtn.clickCount % 2 === 0 ? -1 : 1) * Math.min(5, 0.8 + brandBtn.clickCount * 0.45)
                                    duration: 42
                                }
                                PropertyAnimation {
                                    target: brandBtn
                                    property: "shakeX"
                                    to: 0
                                    duration: 55
                                    easing.type: Easing.OutQuad
                                }
                            }

                            // Silky Gaussian-feathered multi-color backlight behind ORBI (lights the logo without covering it)
                            Canvas {
                                id: hoverAura
                                anchors.centerIn: headerWordmark
                                width: headerWordmark.width + 64
                                height: headerWordmark.height + 40
                                z: -1
                                visible: !brandBtn.shattered
                                opacity: brandMa.containsMouse ? 1.0 : 0.0
                                scale: brandMa.containsMouse ? 1.0 : 0.90
                                Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

                                onPaint: {
                                    const ctx = getContext("2d");
                                    ctx.reset();
                                    const w = width;
                                    const h = height;

                                    function bloom(nx, ny, rx, ry, r, g, b, peak) {
                                        ctx.save();
                                        ctx.translate(nx * w, ny * h);
                                        ctx.scale(1.0, ry / Math.max(1, rx));
                                        const grad = ctx.createRadialGradient(0, 0, 0, 0, 0, rx);
                                        // Smooth 6-stop Gaussian falloff -> zero rings, zero harsh hotspots
                                        grad.addColorStop(0.00, "rgba(" + r + "," + g + "," + b + "," + peak + ")");
                                        grad.addColorStop(0.22, "rgba(" + r + "," + g + "," + b + "," + (peak * 0.72) + ")");
                                        grad.addColorStop(0.45, "rgba(" + r + "," + g + "," + b + "," + (peak * 0.36) + ")");
                                        grad.addColorStop(0.68, "rgba(" + r + "," + g + "," + b + "," + (peak * 0.12) + ")");
                                        grad.addColorStop(0.86, "rgba(" + r + "," + g + "," + b + "," + (peak * 0.03) + ")");
                                        grad.addColorStop(1.00, "rgba(" + r + "," + g + "," + b + ",0)");
                                        ctx.fillStyle = grad;
                                        ctx.beginPath();
                                        ctx.arc(0, 0, rx, 0, Math.PI * 2);
                                        ctx.fill();
                                        ctx.restore();
                                    }

                                    // Gentle backlight strictly behind the colored logo regions (clean dark contrast behind white ORB)
                                    bloom(0.24, 0.48, w * 0.24, h * 0.46, 168,  85, 247, 0.17);
                                    bloom(0.32, 0.52, w * 0.25, h * 0.46,  34, 211, 238, 0.16);
                                    bloom(0.79, 0.50, w * 0.20, h * 0.44, 249, 115,  22, 0.19);
                                }
                            }

                            Image {
                                id: headerWordmark
                                z: 1
                                anchors.centerIn: parent
                                anchors.horizontalCenterOffset: brandBtn.shakeX
                                source: root.wordmarkSource
                                height: 35
                                width: implicitHeight > 0 ? Math.round(height * implicitWidth / implicitHeight) : 87
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                opacity: brandBtn.shattered ? 0.0 : (brandMa.containsMouse ? 1.0 : 0.88)
                                scale: brandBtn.shattered ? 0.35 : (brandMa.pressed ? 0.97 : (brandMa.containsMouse ? 1.025 : 1.0))
                                rotation: brandBtn.clickCount >= 5 ? ((brandBtn.clickCount % 2 === 0 ? 1 : -1) * (brandBtn.clickCount - 4) * 0.7) : 0
                                Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                Behavior on rotation { NumberAnimation { duration: 70 } }
                            }

                            // Progressive hairline stress cracks appearing on clicks 4..9
                            Canvas {
                                id: crackCanvas
                                anchors.fill: headerWordmark
                                visible: !brandBtn.shattered && brandBtn.clickCount >= 4
                                onPaint: {
                                    const ctx = getContext("2d");
                                    ctx.reset();
                                    const n = brandBtn.clickCount - 3;
                                    if (n <= 0) return;
                                    const w = width;
                                    const h = height;
                                    const lines = [
                                        [[0.22, 0.18], [0.28, 0.48], [0.19, 0.78]],
                                        [[0.28, 0.48], [0.39, 0.62]],
                                        [[0.62, 0.22], [0.57, 0.52], [0.66, 0.82]],
                                        [[0.57, 0.52], [0.46, 0.44]],
                                        [[0.84, 0.20], [0.79, 0.55], [0.89, 0.80]],
                                        [[0.38, 0.16], [0.48, 0.44], [0.41, 0.84]]
                                    ];
                                    ctx.lineCap = "round";
                                    ctx.lineJoin = "round";
                                    for (let i = 0; i < Math.min(n, lines.length); i++) {
                                        const pts = lines[i];
                                        ctx.beginPath();
                                        ctx.moveTo(pts[0][0] * w, pts[0][1] * h);
                                        for (let j = 1; j < pts.length; j++) {
                                            ctx.lineTo(pts[j][0] * w, pts[j][1] * h);
                                        }
                                        ctx.strokeStyle = "rgba(10, 10, 14, 0.90)";
                                        ctx.lineWidth = 2.0;
                                        ctx.stroke();
                                        ctx.strokeStyle = "rgba(255, 255, 255, 0.72)";
                                        ctx.lineWidth = 0.8;
                                        ctx.stroke();
                                    }
                                }
                            }

                            MouseArea {
                                id: brandMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: brandBtn.shattered ? Qt.ArrowCursor : Qt.PointingHandCursor
                                onClicked: brandBtn.triggerClick()
                            }
                        }
                    }

                    // Row 2: Toggleable Mode Chips (left) + Live Sort Filter Pill (right)
                    Item {
                        visible: card.hasModeBar
                        width: parent.width
                        height: 22

                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 5

                            Repeater {
                                model: root.visibleModeTabs

                                Rectangle {
                                    id: chip
                                    required property var modelData
                                    readonly property bool active: root.modeId === chip.modelData.id
                                    readonly property bool isFavTab: chip.modelData.id === "favorites"

                                    height: 22
                                    width: chipLbl.implicitWidth + 13
                                    radius: 6
                                    color: chip.active
                                        ? (chip.isFavTab ? "#28f472b6" : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.18))
                                        : (chipMa.containsMouse ? "#242428" : "#1b1b1e")
                                    border.width: 1
                                    border.color: chip.active
                                        ? (chip.isFavTab ? "#f472b6" : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.72))
                                        : "#27272b"

                                    Text {
                                        id: chipLbl
                                        anchors.centerIn: parent
                                        text: chip.modelData.lbl
                                        color: chip.active ? "#f4f4f5" : (chip.isFavTab ? "#f9a8d4" : "#8b8b94")
                                        font.family: "Manrope"
                                        font.pixelSize: 10
                                        font.weight: chip.active ? Font.Bold : Font.Medium
                                    }

                                    MouseArea {
                                        id: chipMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.queryText = chip.modelData.pfx;
                                            searchInput.text = chip.modelData.pfx;
                                            searchInput.cursorPosition = chip.modelData.pfx.length;
                                            searchInput.forceActiveFocus();
                                            root.selectedIndex = 0;
                                            root.dispatchQuery(chip.modelData.pfx);
                                        }
                                    }
                                }
                            }
                        }

                        // Compact Sort Filter Pill (Frequent / A-Z / Z-A / Favs First)
                        Rectangle {
                            visible: root.modeId === "apps" || root.modeId === "favorites"
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: 22
                            width: sortLbl.implicitWidth + 14
                            radius: 6
                            color: sortMa.containsMouse ? "#26262b" : "#1b1b1e"
                            border.width: 1
                            border.color: sortMa.containsMouse ? root.accentColor : "#2c2c32"

                            Text {
                                id: sortLbl
                                anchors.centerIn: parent
                                text: root.sortLabel
                                color: "#c8c8cf"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }

                            MouseArea {
                                id: sortMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.cycleSortMode();
                                    searchInput.forceActiveFocus();
                                }
                            }
                        }
                    }
                }

                // Hairline divider
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 1
                    color: "#232327"
                }
            }

            // 2. Center Split Body: Left Results List + Right Always-Visible Preview Pane
            Item {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: topHeader.bottom
                anchors.bottom: footerBar.top

                Item {
                    id: leftPane
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: card.showPane ? Math.round(parent.width * 0.57) : parent.width

                    ListView {
                        id: resultsList
                        anchors.fill: parent
                        anchors.topMargin: 6
                        anchors.bottomMargin: 6
                        anchors.rightMargin: 2
                        clip: true
                        cacheBuffer: 420
                        model: root.items
                        highlightFollowsCurrentItem: true
                        highlightMoveDuration: 105
                        highlightMoveVelocity: -1
                        highlightResizeDuration: 70
                        boundsBehavior: Flickable.StopAtBounds
                        flickDeceleration: 2400
                        maximumFlickVelocity: 2600

                        property real smoothTargetY: 0

                        NumberAnimation {
                            id: resultsScrollAnim
                            target: resultsList
                            property: "contentY"
                            duration: 200
                            easing.type: Easing.OutCubic
                        }

                        onMovementStarted: resultsScrollAnim.stop()

                        WheelHandler {
                            target: null
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: event => {
                                const maxY = Math.max(0, resultsList.contentHeight - resultsList.height);
                                if (maxY <= 0) return;
                                root.keyboardNav = false;
                                if (event.pixelDelta && event.pixelDelta.y !== 0) {
                                    resultsScrollAnim.stop();
                                    const nextY = Math.max(0, Math.min(maxY, resultsList.contentY - event.pixelDelta.y));
                                    resultsList.contentY = nextY;
                                    resultsList.smoothTargetY = nextY;
                                } else if (event.angleDelta.y !== 0) {
                                    const base = resultsScrollAnim.running ? resultsList.smoothTargetY : resultsList.contentY;
                                    const step = (event.angleDelta.y / 120.0) * 108;
                                    const nextY = Math.max(0, Math.min(maxY, base - step));
                                    resultsList.smoothTargetY = nextY;
                                    resultsScrollAnim.stop();
                                    resultsScrollAnim.from = resultsList.contentY;
                                    resultsScrollAnim.to = nextY;
                                    resultsScrollAnim.start();
                                }
                                event.accepted = true;
                            }
                        }

                        // Single smooth gliding highlighter (zero double-border ghosting!)
                        highlight: Item {
                            width: resultsList.width - 8

                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                anchors.topMargin: 2
                                anchors.bottomMargin: 2
                                radius: 8
                                color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
                                border.width: 1
                                border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.78)

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 4
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 3
                                    height: 22
                                    radius: 2
                                    color: root.accentColor
                                }
                            }
                        }

                        ScrollBar.vertical: ScrollBar {
                            id: vbar
                            policy: ScrollBar.AsNeeded
                            width: 6
                            contentItem: Rectangle {
                                implicitWidth: 4
                                radius: 2
                                color: (vbar.pressed || vbar.hovered) ? root.accentColor : "#3a3a42"
                                Behavior on color { ColorAnimation { duration: 120 } }
                            }
                            background: Rectangle {
                                color: "transparent"
                            }
                        }

                        delegate: ResultRow {
                            id: delRow
                            required property var modelData
                            required property int index
                            width: resultsList.width - 8
                            itemData: delRow.modelData
                            selected: delRow.index === root.selectedIndex
                            keyboardNav: root.keyboardNav
                            accentColor: root.accentColor
                            onPointerMoved: root.keyboardNav = false
                            onActivated: {
                                root.selectedIndex = delRow.index;
                                root.triggerAction("default");
                            }
                        }
                    }

                    Text {
                        visible: root.items.length === 0
                        anchors.centerIn: parent
                        width: parent.width - 40
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: root.modeId === "favorites"
                            ? "No favorite apps yet — press Ctrl+F or click Favorite on any app to add it here"
                            : (root.queryText.length > 0 ? "No matches found" : "Type to search…")
                        color: "#52525b"
                        font.family: "Manrope"
                        font.pixelSize: 12
                    }
                }

                PreviewDrawer {
                    visible: card.showPane
                    anchors.left: leftPane.right
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    itemData: root.selectedItem
                    accentColor: root.accentColor
                    onActionClicked: actId => root.triggerAction(actId)
                }
            }

            // 3. Slim Integrated Bottom Footer
            Rectangle {
                id: footerBar
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 30
                color: "#111113"

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 1
                    color: "#222226"
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.toastMessage.length > 0 ? root.toastMessage : (root.modeInfo.hint || "")
                    color: root.toastMessage.length > 0 ? root.accentColor : "#71717a"
                    font.family: "Manrope"
                    font.pixelSize: 10
                    font.weight: root.toastMessage.length > 0 ? Font.Bold : Font.Normal
                }

                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.items.length + (root.items.length === 1 ? " item" : " items")
                        color: "#63636b"
                        font.family: "Manrope"
                        font.pixelSize: 10
                    }

                    // Settings button moved cleanly to bottom-right footer
                    Rectangle {
                        id: footerGearBtn
                        visible: !root.dmenuMode
                        anchors.verticalCenter: parent.verticalCenter
                        width: visible ? footerGearRow.implicitWidth + 12 : 0
                        height: 20
                        radius: 6
                        color: root.settingsOpen
                            ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.22)
                            : (footerGearMa.containsMouse ? "#242428" : "#1b1b1e")
                        border.width: 1
                        border.color: root.settingsOpen ? root.accentColor : "#2a2a2e"

                        Row {
                            id: footerGearRow
                            anchors.centerIn: parent
                            spacing: 4

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰒓"
                                color: root.settingsOpen ? root.accentColor : "#9ca3af"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 11
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Settings"
                                color: root.settingsOpen ? "#f4f4f5" : "#9ca3af"
                                font.family: "Manrope"
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }
                        }

                        MouseArea {
                            id: footerGearMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.settingsOpen = !root.settingsOpen;
                                if (root.settingsOpen) root.sendMsg({ cmd: "list_hidden" });
                            }
                        }
                    }
                }
            }

            // 4. In-Card Settings Overlay (toggled by gear icon)
            SettingsOverlay {
                visible: root.settingsOpen
                iconSource: root.iconSource
                wordmarkSource: root.wordmarkSource
                showModeBar: root.showModeBar
                showPreview: root.showPreview
                clipboardWatch: root.clipboardWatch
                borderStyle: root.borderStyle
                borderAnim: root.borderAnim
                sortMode: root.sortMode
                enabledTabs: root.enabledTabs
                keybindings: root.keybindings
                capturingKeybindId: root.capturingKeybindId
                hiddenApps: root.hiddenApps
                accentColor: root.accentColor
                onToggleShowModeBar: {
                    root.showModeBar = !root.showModeBar;
                    root.saveConfigPatch({ show_mode_bar: root.showModeBar });
                }
                onToggleShowPreview: {
                    root.showPreview = !root.showPreview;
                    root.saveConfigPatch({ show_preview: root.showPreview });
                }
                onToggleClipboardWatch: {
                    root.clipboardWatch = !root.clipboardWatch;
                    root.saveConfigPatch({ clipboard_watch: root.clipboardWatch });
                    root.showToast(root.clipboardWatch ? "Clipboard monitoring enabled" : "Clipboard monitoring paused");
                }
                onClearClipboard: {
                    root.sendMsg({ cmd: "clear_clipboard", keep_pinned: false });
                }
                onStartKeybindCapture: actionId => {
                    root.capturingKeybindId = (root.capturingKeybindId === actionId) ? "" : actionId;
                    searchInput.forceActiveFocus();
                }
                onResetKeybindings: {
                    root.capturingKeybindId = "";
                    root.keybindings = Object.assign({}, root.defaultKeybindings);
                    root.saveConfigPatch({ keybindings: root.keybindings });
                    root.showToast("Keybindings reset to defaults");
                }
                onBorderStylePicked: st => {
                    root.borderStyle = st;
                    root.saveConfigPatch({ border_style: st });
                }
                onBorderAnimPicked: an => {
                    root.borderAnim = an;
                    root.saveConfigPatch({ border_anim: an });
                }
                onSortModePicked: mode => root.setSortMode(mode)
                onToggleTab: tabId => root.toggleTabVisibility(tabId)
                onUnhideApp: appId => {
                    root.sendMsg({ cmd: "unhide_app", id: appId });
                    root.showToast("App restored to list");
                }
                onUnhideAll: {
                    root.sendMsg({ cmd: "unhide_all" });
                    root.showToast("All hidden apps restored");
                }
                onClosed: {
                    root.capturingKeybindId = "";
                    root.settingsOpen = false;
                    searchInput.forceActiveFocus();
                }
            }

            // 5. ORBI Logo Shatter Physics Overlay (runs ONLY for ~1.5s after 10 clicks -> 0% idle CPU)
            Canvas {
                id: shatterCanvas
                anchors.fill: parent
                z: 90
                visible: false

                property var shards: []

                function explode(cx, cy, logoW, logoH) {
                    const palette = [
                        "#a855f7", "#3b82f6", "#06b6d4", "#22d3ee",
                        "#f97316", "#fb923c", "#f4f4f5", "#e4e4e7"
                    ];
                    const list = [];
                    const count = 38;
                    for (let i = 0; i < count; i++) {
                        const ox = (Math.random() - 0.5) * logoW;
                        const oy = (Math.random() - 0.5) * logoH;
                        // Pick color roughly matching logo regions (left = orbital cyan/purple/orange, right = white/orange ORBI)
                        let col;
                        if (ox < -logoW * 0.12) {
                            col = palette[Math.floor(Math.random() * 6)];
                        } else if (ox > logoW * 0.34) {
                            col = palette[4 + Math.floor(Math.random() * 2)];
                        } else {
                            col = palette[6 + Math.floor(Math.random() * 2)];
                        }
                        const ang = Math.atan2(oy, ox) + (Math.random() - 0.5) * 0.9;
                        const spd = 2.4 + Math.random() * 7.2;
                        const sz = 4.5 + Math.random() * 7.5;
                        // Random jagged triangular/quad shard polygon
                        const verts = [];
                        const sides = Math.random() > 0.45 ? 3 : 4;
                        for (let v = 0; v < sides; v++) {
                            const va = (v / sides) * Math.PI * 2 + (Math.random() - 0.5) * 0.6;
                            const vr = sz * (0.55 + Math.random() * 0.65);
                            verts.push([Math.cos(va) * vr, Math.sin(va) * vr]);
                        }
                        list.push({
                            x: cx + ox,
                            y: cy + oy,
                            vx: Math.cos(ang) * spd - 0.8,
                            vy: Math.sin(ang) * spd - (1.8 + Math.random() * 2.8),
                            rot: Math.random() * Math.PI * 2,
                            vrot: (Math.random() - 0.5) * 0.34,
                            life: 1.0,
                            decay: 0.012 + Math.random() * 0.012,
                            color: col,
                            verts: verts
                        });
                    }
                    shards = list;
                    visible = true;
                    shatterTimer.start();
                    requestPaint();
                }

                Timer {
                    id: shatterTimer
                    interval: 16
                    repeat: true
                    onTriggered: {
                        const list = shatterCanvas.shards;
                        let alive = 0;
                        for (let i = 0; i < list.length; i++) {
                            const s = list[i];
                            if (s.life <= 0) continue;
                            s.x += s.vx;
                            s.y += s.vy;
                            s.vy += 0.24; // gravity
                            s.vx *= 0.988;
                            s.rot += s.vrot;
                            s.life -= s.decay;
                            if (s.life > 0) alive++;
                        }
                        if (alive === 0) {
                            shatterTimer.stop();
                            shatterCanvas.visible = false;
                            shatterCanvas.shards = [];
                        } else {
                            shatterCanvas.requestPaint();
                        }
                    }
                }

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    const list = shards;
                    for (let i = 0; i < list.length; i++) {
                        const s = list[i];
                        if (s.life <= 0) continue;
                        ctx.save();
                        ctx.globalAlpha = Math.max(0, Math.min(1, s.life * 1.15));
                        ctx.translate(s.x, s.y);
                        ctx.rotate(s.rot);
                        ctx.beginPath();
                        ctx.moveTo(s.verts[0][0], s.verts[0][1]);
                        for (let v = 1; v < s.verts.length; v++) {
                            ctx.lineTo(s.verts[v][0], s.verts[v][1]);
                        }
                        ctx.closePath();
                        ctx.fillStyle = s.color;
                        ctx.fill();
                        ctx.strokeStyle = "rgba(255, 255, 255, 0.38)";
                        ctx.lineWidth = 0.8;
                        ctx.stroke();
                        ctx.restore();
                    }
                }
            }

            // 6. Stage 4 Easter Egg: Monospace ASCII middle-finger lockdown (blocks all clicks & keys; ONLY Esc closes)
            Rectangle {
                id: asciiLockOverlay
                anchors.fill: parent
                radius: 13
                color: "#f50d0d11"
                z: 95
                visible: root.asciiLockActive

                Column {
                    anchors.centerIn: parent
                    spacing: 18

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: "#f4f4f5"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 15
                        font.weight: Font.Bold
                        lineHeight: 1.05
                        textFormat: Text.PlainText
                        text: [
                            "                  /´¯/)",
                            "                 /¯../",
                            "                /..../",
                            "          /´¯/'...'/´¯¯`·¸",
                            "       /'/.../..../......./¨¯\\",
                            "      ('(...´...´.... ¯~/'...')",
                            "       \\.................'...../",
                            "        ''...\\.......... _.·´",
                            "          \\..............(",
                            "            \\.............\\"
                        ].join("\n")
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "BRO, ASK FOR CONSENT BEFORE TOUCHING AND MOLESTING MY LOGO, YOU STUPID WEIRDO!!!"
                        color: "#f97316"
                        font.family: "Manrope"
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        font.letterSpacing: 1.2
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "I'M DONE. I'M NOT FIXING SHIT ANYMORE... YOU FAT FUCK!!!...."
                        color: "#71717a"
                        font.family: "Manrope"
                        font.pixelSize: 11
                    }
                }

                // Swallow every mouse click inside the card as well
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    hoverEnabled: true
                    cursorShape: Qt.ForbiddenCursor
                }
            }
        }

        // Border & Animation Overlay Canvas (runs ONLY while launcher is open -> 0% idle CPU!)
        // Borders   : none | minimal | rail | horizon | split
        // Animations: none | orbit   | sweep | breathe | drift | aura
        Canvas {
            id: borderFxCanvas
            readonly property bool hasAnim: root.borderAnim !== "none" && root.borderAnim !== "static" && root.borderAnim !== "aura"
            readonly property bool hasCustomBorder: root.borderStyle === "rail" || root.borderStyle === "horizon" || root.borderStyle === "split"
            visible: hasCustomBorder || hasAnim
            anchors.fill: card
            anchors.margins: -14
            opacity: card.opacity
            z: 20

            property color strokeColor: root.accentColor
            property string bStyle: root.borderStyle
            property string bAnim: root.borderAnim
            property real animPhase: 0.0

            // Smooth 60 FPS phase loop — active ONLY when launcher is open and animated
            NumberAnimation on animPhase {
                from: 0.0
                to: 1.0
                duration: borderFxCanvas.bAnim === "orbit" ? 4200
                    : (borderFxCanvas.bAnim === "sweep" ? 3000
                    : (borderFxCanvas.bAnim === "breathe" ? 6000 : 9000))
                loops: Animation.Infinite
                running: root.isOpen && borderFxCanvas.hasAnim
            }

            onAnimPhaseChanged: requestPaint()
            onStrokeColorChanged: requestPaint()
            onBStyleChanged: requestPaint()
            onBAnimChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()

            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const w = width;
                const h = height;
                if (w < 60 || h < 60) return;

                const p = 14;       // exact card edge inside the -14px expanded canvas
                const r = 13.0;
                const c = strokeColor;
                const phase = animPhase;

                // Arc-length parameterization along rounded rectangle perimeter (clockwise from top-left)
                const topLen = Math.max(1, w - 2 * p - 2 * r);
                const sideLen = Math.max(1, h - 2 * p - 2 * r);
                const arcLen = Math.PI * 0.5 * r;
                const totalLen = 2 * topLen + 2 * sideLen + 4 * arcLen;

                function pointAt(dRaw) {
                    let d = ((dRaw % totalLen) + totalLen) % totalLen;
                    if (d <= topLen) return { x: p + r + d, y: p };
                    d -= topLen;
                    if (d <= arcLen) {
                        const a = -Math.PI / 2 + (d / arcLen) * (Math.PI / 2);
                        return { x: w - p - r + Math.cos(a) * r, y: p + r + Math.sin(a) * r };
                    }
                    d -= arcLen;
                    if (d <= sideLen) return { x: w - p, y: p + r + d };
                    d -= sideLen;
                    if (d <= arcLen) {
                        const a = (d / arcLen) * (Math.PI / 2);
                        return { x: w - p - r + Math.cos(a) * r, y: h - p - r + Math.sin(a) * r };
                    }
                    d -= arcLen;
                    if (d <= topLen) return { x: w - p - r - d, y: h - p };
                    d -= topLen;
                    if (d <= arcLen) {
                        const a = Math.PI / 2 + (d / arcLen) * (Math.PI / 2);
                        return { x: p + r + Math.cos(a) * r, y: h - p - r + Math.sin(a) * r };
                    }
                    d -= arcLen;
                    if (d <= sideLen) return { x: p, y: h - p - r - d };
                    d -= sideLen;
                    const a = Math.PI + (d / arcLen) * (Math.PI / 2);
                    return { x: p + r + Math.cos(a) * r, y: p + r + Math.sin(a) * r };
                }

                function drawComet(headDist, tailLen, dir, steps, alphaScale) {
                    for (let i = 0; i < steps; i++) {
                        const f0 = i / steps;
                        const f1 = (i + 1) / steps;
                        const p0 = pointAt(headDist - dir * tailLen * (1 - f0));
                        const p1 = pointAt(headDist - dir * tailLen * (1 - f1));
                        const a = f1 * f1 * alphaScale;

                        ctx.beginPath();
                        ctx.moveTo(p0.x, p0.y);
                        ctx.lineTo(p1.x, p1.y);
                        ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, a * 0.30);
                        ctx.lineWidth = 6.5;
                        ctx.stroke();

                        ctx.beginPath();
                        ctx.moveTo(p0.x, p0.y);
                        ctx.lineTo(p1.x, p1.y);
                        const boost = f1 > 0.8 ? 0.35 : 0.0;
                        ctx.strokeStyle = Qt.rgba(
                            Math.min(1.0, c.r + boost),
                            Math.min(1.0, c.g + boost),
                            Math.min(1.0, c.b + boost),
                            a * 0.96
                        );
                        ctx.lineWidth = 2.0;
                        ctx.stroke();
                    }
                }

                function traceFullRect() {
                    ctx.beginPath();
                    ctx.moveTo(p + r, p);
                    ctx.lineTo(w - p - r, p);
                    ctx.arcTo(w - p, p, w - p, p + r, r);
                    ctx.lineTo(w - p, h - p - r);
                    ctx.arcTo(w - p, h - p, w - p - r, h - p, r);
                    ctx.lineTo(p + r, h - p);
                    ctx.arcTo(p, h - p, p, h - p - r, r);
                    ctx.lineTo(p, p + r);
                    ctx.arcTo(p, p, p + r, p, r);
                    ctx.closePath();
                }

                ctx.lineCap = "round";
                ctx.lineJoin = "round";

                // ================= BORDERS =================

                // BORDER: "rail" — Glowing vertical side rails fading smoothly toward corners
                if (bStyle === "rail") {
                    const vGrad = ctx.createLinearGradient(0, p + r, 0, h - p - r);
                    vGrad.addColorStop(0.0, Qt.rgba(c.r, c.g, c.b, 0.0));
                    vGrad.addColorStop(0.18, Qt.rgba(c.r, c.g, c.b, 0.92));
                    vGrad.addColorStop(0.5, Qt.rgba(Math.min(1, c.r + 0.18), Math.min(1, c.g + 0.18), Math.min(1, c.b + 0.18), 1.0));
                    vGrad.addColorStop(0.82, Qt.rgba(c.r, c.g, c.b, 0.92));
                    vGrad.addColorStop(1.0, Qt.rgba(c.r, c.g, c.b, 0.0));

                    function traceRails() {
                        ctx.beginPath();
                        ctx.moveTo(p, p + r + 4);
                        ctx.lineTo(p, h - p - r - 4);
                        ctx.moveTo(w - p, p + r + 4);
                        ctx.lineTo(w - p, h - p - r - 4);
                    }

                    traceRails();
                    ctx.strokeStyle = vGrad;
                    ctx.globalAlpha = 0.28;
                    ctx.lineWidth = 6.5;
                    ctx.stroke();

                    traceRails();
                    ctx.strokeStyle = vGrad;
                    ctx.globalAlpha = 1.0;
                    ctx.lineWidth = 2.2;
                    ctx.stroke();
                }

                // BORDER: "horizon" — Glowing horizontal top & bottom light blades fading toward corners
                if (bStyle === "horizon") {
                    const hGrad = ctx.createLinearGradient(p + r, 0, w - p - r, 0);
                    hGrad.addColorStop(0.0, Qt.rgba(c.r, c.g, c.b, 0.0));
                    hGrad.addColorStop(0.20, Qt.rgba(c.r, c.g, c.b, 0.88));
                    hGrad.addColorStop(0.5, Qt.rgba(Math.min(1, c.r + 0.22), Math.min(1, c.g + 0.22), Math.min(1, c.b + 0.22), 1.0));
                    hGrad.addColorStop(0.80, Qt.rgba(c.r, c.g, c.b, 0.88));
                    hGrad.addColorStop(1.0, Qt.rgba(c.r, c.g, c.b, 0.0));

                    function traceHorizon() {
                        ctx.beginPath();
                        ctx.moveTo(p + r + 4, p);
                        ctx.lineTo(w - p - r - 4, p);
                        ctx.moveTo(p + r + 4, h - p);
                        ctx.lineTo(w - p - r - 4, h - p);
                    }

                    traceHorizon();
                    ctx.strokeStyle = hGrad;
                    ctx.globalAlpha = 0.28;
                    ctx.lineWidth = 6.5;
                    ctx.stroke();

                    traceHorizon();
                    ctx.strokeStyle = hGrad;
                    ctx.globalAlpha = 1.0;
                    ctx.lineWidth = 2.2;
                    ctx.stroke();
                }

                // BORDER: "split" — Diagonal studio-lit rim (accent glows on TL & BR diagonals, graphite on TR & BL)
                if (bStyle === "split") {
                    const sGrad = ctx.createLinearGradient(p, p, w - p, h - p);
                    sGrad.addColorStop(0.0, Qt.rgba(Math.min(1, c.r + 0.2), Math.min(1, c.g + 0.2), Math.min(1, c.b + 0.2), 0.96));
                    sGrad.addColorStop(0.28, Qt.rgba(c.r, c.g, c.b, 0.30));
                    sGrad.addColorStop(0.5, "#32323a");
                    sGrad.addColorStop(0.72, Qt.rgba(c.r, c.g, c.b, 0.30));
                    sGrad.addColorStop(1.0, Qt.rgba(Math.min(1, c.r + 0.2), Math.min(1, c.g + 0.2), Math.min(1, c.b + 0.2), 0.96));

                    traceFullRect();
                    ctx.strokeStyle = sGrad;
                    ctx.globalAlpha = 0.28;
                    ctx.lineWidth = 5.5;
                    ctx.stroke();

                    traceFullRect();
                    ctx.strokeStyle = sGrad;
                    ctx.globalAlpha = 1.0;
                    ctx.lineWidth = 1.8;
                    ctx.stroke();
                }

                // ================= ANIMATIONS =================

                // ANIMATION 1: "orbit" — Dual luminous comet beams gliding around perimeter
                if (bAnim === "orbit") {
                    for (let comet = 0; comet < 2; comet++) {
                        drawComet(((phase + comet * 0.5) % 1.0) * totalLen, 190, 1, 18, 1.0);
                    }
                }

                // ANIMATION 2: "sweep" — Diagonal brushed-metal light sheen
                if (bAnim === "sweep") {
                    const span = w + h;
                    const pos = -260 + phase * (span + 520);
                    const grad = ctx.createLinearGradient(pos - 160, p, pos + 160, h - p);
                    grad.addColorStop(0.0, Qt.rgba(c.r, c.g, c.b, 0.0));
                    grad.addColorStop(0.35, Qt.rgba(c.r, c.g, c.b, 0.55));
                    grad.addColorStop(0.5, Qt.rgba(Math.min(1, c.r + 0.3), Math.min(1, c.g + 0.3), Math.min(1, c.b + 0.3), 0.95));
                    grad.addColorStop(0.65, Qt.rgba(c.r, c.g, c.b, 0.55));
                    grad.addColorStop(1.0, Qt.rgba(c.r, c.g, c.b, 0.0));

                    traceFullRect();
                    ctx.strokeStyle = grad;
                    ctx.lineWidth = 5.5;
                    ctx.globalAlpha = 0.35;
                    ctx.stroke();

                    traceFullRect();
                    ctx.strokeStyle = grad;
                    ctx.lineWidth = 2.0;
                    ctx.globalAlpha = 1.0;
                    ctx.stroke();
                }

                // ANIMATION 3: "breathe" — Slow, deeply calm 6s ambient moonlight inhale/exhale
                if (bAnim === "breathe") {
                    const breath = 0.5 - 0.5 * Math.cos(phase * Math.PI * 2); // 0 -> 1 -> 0 silky smooth

                    // Wide feather-soft outer mist
                    traceFullRect();
                    ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, 0.03 + breath * 0.11);
                    ctx.lineWidth = 10.0 + breath * 4.0;
                    ctx.stroke();

                    // Mid soft bloom
                    traceFullRect();
                    ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, 0.07 + breath * 0.18);
                    ctx.lineWidth = 4.5;
                    ctx.stroke();

                    // Whisper-clean hairline rim
                    traceFullRect();
                    ctx.strokeStyle = Qt.rgba(
                        Math.min(1, c.r + 0.12 * breath),
                        Math.min(1, c.g + 0.12 * breath),
                        Math.min(1, c.b + 0.12 * breath),
                        0.22 + breath * 0.48
                    );
                    ctx.lineWidth = 1.4;
                    ctx.stroke();
                }

                // ANIMATION 4: "drift" — Tranquil 9s wide twilight glow drifting lazily around the glass rim
                if (bAnim === "drift") {
                    const ang = phase * Math.PI * 2;
                    const cx = w * 0.5;
                    const cy = h * 0.5;
                    const rad = Math.max(w, h) * 0.62;
                    const dGrad = ctx.createLinearGradient(
                        cx - Math.cos(ang) * rad, cy - Math.sin(ang) * rad,
                        cx + Math.cos(ang) * rad, cy + Math.sin(ang) * rad
                    );
                    dGrad.addColorStop(0.0,  Qt.rgba(c.r, c.g, c.b, 0.02));
                    dGrad.addColorStop(0.42, Qt.rgba(c.r, c.g, c.b, 0.08));
                    dGrad.addColorStop(0.78, Qt.rgba(c.r, c.g, c.b, 0.42));
                    dGrad.addColorStop(1.0,  Qt.rgba(Math.min(1, c.r + 0.16), Math.min(1, c.g + 0.16), Math.min(1, c.b + 0.16), 0.72));

                    // Soft atmospheric veil
                    traceFullRect();
                    ctx.strokeStyle = dGrad;
                    ctx.globalAlpha = 0.24;
                    ctx.lineWidth = 8.0;
                    ctx.stroke();

                    // Delicate luminous edge
                    traceFullRect();
                    ctx.strokeStyle = dGrad;
                    ctx.globalAlpha = 1.0;
                    ctx.lineWidth = 1.6;
                    ctx.stroke();
                }
            }
        }
    }
}
