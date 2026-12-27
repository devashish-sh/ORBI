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
                "uninstall": "Ctrl+Shift+U",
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
        "uninstall": "Ctrl+Shift+U",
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
        const keys = ["favorite", "hide", "uninstall", "delete", "clear", "settings"];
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
            "uninstall": "Uninstall App",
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
            resultsScrollTimer.stop();
            resultsList.currentIndex = selectedIndex;
            resultsList.smoothTargetY = resultsList.contentY;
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
        resultsScrollTimer.stop();
        resultsList.positionViewAtBeginning();
        resultsList.smoothTargetY = 0;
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
                    resultsScrollTimer.stop();
                    if (keepPos) {
                        const maxY = Math.max(0, resultsList.contentHeight - resultsList.height);
                        resultsList.contentY = Math.min(prevY, maxY);
                    } else {
                        resultsList.positionViewAtBeginning();
                    }
                    resultsList.currentIndex = targetIdx;
                    resultsList.positionViewAtIndex(targetIdx, ListView.Contain);
                    resultsList.smoothTargetY = resultsList.contentY;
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

        // Smooth feathered ambient drop shadow + Aura backdrop glow
        CardBackdropEffects {
            anchors.fill: card
            z: 0
            isOpen: root.isOpen
            borderStyle: root.borderStyle
            borderAnim: root.borderAnim
            accentColor: root.accentColor
            cardOpacity: card.opacity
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
                                        resultsScrollTimer.stop();
                                        root.keyboardNav = true;
                                        if (root.items.length > 0 && root.selectedIndex < root.items.length - 1) {
                                            root.selectedIndex += 1;
                                        }
                                    } else if (event.key === Qt.Key_Up) {
                                        event.accepted = true;
                                        resultsScrollTimer.stop();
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
                                    } else if (root.matchesKeybind(event, root.keybindings.uninstall)) {
                                        event.accepted = true;
                                        if (root.selectedItem && root.selectedItem.provider === "apps") {
                                            root.triggerAction("uninstall");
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
                                easterEggLayer.resetShatter();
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
                                    easterEggLayer.explode(pt.x, pt.y, headerWordmark.width, headerWordmark.height);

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
                        cacheBuffer: 1200
                        model: root.items
                        highlightFollowsCurrentItem: true
                        highlightMoveDuration: 95
                        highlightMoveVelocity: -1
                        highlightResizeDuration: 60
                        boundsBehavior: Flickable.StopAtBounds
                        flickDeceleration: 3200
                        maximumFlickVelocity: 4500

                        property real smoothTargetY: 0
                        property real _lastWheelMs: 0
                        property int _wheelStreak: 0
                        property int _lastWheelDir: 0

                        Timer {
                            id: resultsScrollTimer
                            interval: 12
                            repeat: true
                            onTriggered: {
                                const maxY = Math.max(0, resultsList.contentHeight - resultsList.height);
                                const target = Math.max(0, Math.min(maxY, resultsList.smoothTargetY));
                                const diff = target - resultsList.contentY;
                                if (Math.abs(diff) < 0.75) {
                                    resultsList.contentY = target;
                                    resultsScrollTimer.stop();
                                } else {
                                    resultsList.contentY = resultsList.contentY + diff * 0.36;
                                }
                            }
                        }

                        onMovementStarted: {
                            resultsScrollTimer.stop();
                            resultsList.smoothTargetY = resultsList.contentY;
                        }

                        WheelHandler {
                            target: null
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: event => {
                                const maxY = Math.max(0, resultsList.contentHeight - resultsList.height);
                                if (maxY <= 0) return;
                                root.keyboardNav = false;

                                const base = resultsScrollTimer.running ? resultsList.smoothTargetY : resultsList.contentY;
                                let delta = 0;

                                if (event.pixelDelta && event.pixelDelta.y !== 0) {
                                    // Wayland touchpad: amplify raw pixelDelta for crisp, effortless swipes
                                    delta = event.pixelDelta.y * 2.6;
                                } else if (event.angleDelta.y !== 0) {
                                    // Mouse wheel: crisp 4-row step with smooth velocity ramp on rapid flicks
                                    const now = Date.now();
                                    const dir = event.angleDelta.y > 0 ? 1 : -1;
                                    if (now - resultsList._lastWheelMs < 170 && dir === resultsList._lastWheelDir) {
                                        resultsList._wheelStreak = Math.min(6, resultsList._wheelStreak + 1);
                                    } else {
                                        resultsList._wheelStreak = 0;
                                    }
                                    resultsList._lastWheelMs = now;
                                    resultsList._lastWheelDir = dir;
                                    const accel = 1.0 + resultsList._wheelStreak * 0.18;
                                    delta = (event.angleDelta.y / 120.0) * 210 * accel;
                                }

                                if (delta !== 0) {
                                    resultsList.smoothTargetY = Math.max(0, Math.min(maxY, base - delta));
                                    if (!resultsScrollTimer.running) resultsScrollTimer.start();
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

            // 5. ORBI Logo Shatter Physics + Stage 4 ASCII Lockdown Overlay
            LogoEasterEgg {
                id: easterEggLayer
                anchors.fill: parent
                z: 90
                asciiLockActive: root.asciiLockActive
            }
        }

        // Border & Animation Overlay Canvas
        BorderEffects {
            anchors.fill: card
            anchors.margins: -14
            z: 20
            isOpen: root.isOpen
            borderStyle: root.borderStyle
            borderAnim: root.borderAnim
            strokeColor: root.accentColor
            cardOpacity: card.opacity
        }
    }
}
