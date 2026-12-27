pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

// Sleek in-card Settings overlay for ORBI:
//   - Toggle Mode Tabs Bar on/off
//   - Toggle individual mode tabs (Favs, Clip, Win, Calc, Icons, Web, Shell, Arch, Plug)
//   - Choose default App Sort order (Frequent / A-Z / Z-A / Favs First)
//   - Toggle Live Preview Pane
Rectangle {
    id: overlay

    property string iconSource: ""
    property string wordmarkSource: ""
    property bool showModeBar: true
    property bool showPreview: true
    property bool clipboardWatch: false
    property string borderStyle: "minimal"
    property string borderAnim: "none"
    property string sortMode: "frequent"
    property var enabledTabs: []
    property var keybindings: ({
        "favorite": "Ctrl+F",
        "hide": "Ctrl+H",
        "uninstall": "Ctrl+Shift+U",
        "delete": "Delete",
        "clear": "Ctrl+L",
        "settings": "Ctrl+,"
    })
    property string capturingKeybindId: ""
    property var hiddenApps: []
    property color accentColor: "#6e8b23"

    signal toggleShowModeBar()
    signal toggleShowPreview()
    signal toggleClipboardWatch()
    signal clearClipboard()
    signal startKeybindCapture(string actionId)
    signal resetKeybindings()
    signal borderStylePicked(string style)

    readonly property var editableKeybinds: [
        { id: "favorite",  label: "Favorite App",   desc: "Toggle ♥ on selected app" },
        { id: "hide",      label: "Hide App",       desc: "Hide selected app from list" },
        { id: "uninstall", label: "Uninstall App",  desc: "Uninstall selected app in terminal (interactive)" },
        { id: "delete",    label: "Delete / Close", desc: "Clipboard & Windows modes only" },
        { id: "clear",     label: "Clear Search",   desc: "Reset search input field" },
        { id: "settings",  label: "Open Settings",  desc: "Toggle this Settings panel" }
    ]
    signal borderAnimPicked(string anim)
    signal sortModePicked(string mode)
    signal toggleTab(string tabId)
    signal unhideApp(string appId)
    signal unhideAll()
    signal closed()

    readonly property var toggleableTabs: [
        { id: "favorites", label: "♥ Favs",   desc: "Dedicated favorite apps area (f:)" },
        { id: "clipboard", label: ": Clip",   desc: "Built-in text & image clipboard history" },
        { id: "windows",   label: "@ Win",    desc: "Hyprland window & workspace switcher" },
        { id: "calc",      label: "= Calc",   desc: "Calculator & unit converter" },
        { id: "emoji",     label: ". Icons",  desc: "Emoji & Nerd Font glyph picker" },
        { id: "web",       label: "! Web",    desc: "Web search & bangs (!g, !yt, !aw, !gh)" },
        { id: "shell",     label: "> Shell",  desc: "Background & terminal command runner" },
        { id: "packages",  label: "p: Arch",  desc: "Arch Linux pacman / AUR search" },
        { id: "plugins",   label: "; Plug",   desc: "Drop-in JSON script plugins" }
    ]

    function isTabEnabled(tabId) {
        if (!enabledTabs) return true;
        for (let i = 0; i < enabledTabs.length; i++) {
            if (enabledTabs[i] === tabId) return true;
        }
        return false;
    }

    anchors.fill: parent
    color: "#cc0c0c0e"
    z: 60

    MouseArea {
        anchors.fill: parent
        onClicked: overlay.closed()
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 520)
        height: Math.min(parent.height - 40, contentCol.implicitHeight + 36)
        radius: 12
        color: "#f5161619"
        border.width: 1
        border.color: "#323238"
        clip: true

        MouseArea { anchors.fill: parent }

        Flickable {
            id: settingsFlick
            anchors.fill: parent
            anchors.margins: 18
            anchors.rightMargin: 12
            contentWidth: width - 8
            contentHeight: contentCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 3200
            maximumFlickVelocity: 4500

            property real smoothTargetY: 0
            property real _lastWheelMs: 0
            property int _wheelStreak: 0
            property int _lastWheelDir: 0

            Timer {
                id: settingsScrollTimer
                interval: 12
                repeat: true
                onTriggered: {
                    const maxY = Math.max(0, settingsFlick.contentHeight - settingsFlick.height);
                    const target = Math.max(0, Math.min(maxY, settingsFlick.smoothTargetY));
                    const diff = target - settingsFlick.contentY;
                    if (Math.abs(diff) < 0.75) {
                        settingsFlick.contentY = target;
                        settingsScrollTimer.stop();
                    } else {
                        settingsFlick.contentY = settingsFlick.contentY + diff * 0.36;
                    }
                }
            }

            onMovementStarted: {
                settingsScrollTimer.stop();
                settingsFlick.smoothTargetY = settingsFlick.contentY;
            }

            WheelHandler {
                target: null
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    const maxY = Math.max(0, settingsFlick.contentHeight - settingsFlick.height);
                    if (maxY <= 0) return;

                    const base = settingsScrollTimer.running ? settingsFlick.smoothTargetY : settingsFlick.contentY;
                    let delta = 0;

                    if (event.pixelDelta && event.pixelDelta.y !== 0) {
                        delta = event.pixelDelta.y * 2.6;
                    } else if (event.angleDelta.y !== 0) {
                        const now = Date.now();
                        const dir = event.angleDelta.y > 0 ? 1 : -1;
                        if (now - settingsFlick._lastWheelMs < 170 && dir === settingsFlick._lastWheelDir) {
                            settingsFlick._wheelStreak = Math.min(6, settingsFlick._wheelStreak + 1);
                        } else {
                            settingsFlick._wheelStreak = 0;
                        }
                        settingsFlick._lastWheelMs = now;
                        settingsFlick._lastWheelDir = dir;
                        const accel = 1.0 + settingsFlick._wheelStreak * 0.18;
                        delta = (event.angleDelta.y / 120.0) * 210 * accel;
                    }

                    if (delta !== 0) {
                        settingsFlick.smoothTargetY = Math.max(0, Math.min(maxY, base - delta));
                        if (!settingsScrollTimer.running) settingsScrollTimer.start();
                    }
                    event.accepted = true;
                }
            }

            ScrollBar.vertical: ScrollBar {
                id: settingsVBar
                policy: ScrollBar.AsNeeded
                width: 6
                contentItem: Rectangle {
                    implicitWidth: 4
                    radius: 2
                    color: (settingsVBar.pressed || settingsVBar.hovered) ? overlay.accentColor : "#3a3a42"
                    Behavior on color { ColorAnimation { duration: 120 } }
                }
                background: Rectangle { color: "transparent" }
            }

            Column {
                id: contentCol
                width: settingsFlick.contentWidth
                spacing: 14

                // Header
                Item {
                    width: parent.width
                    height: 28

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        Image {
                            id: settingsWordmark
                            visible: overlay.wordmarkSource.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            source: overlay.wordmarkSource
                            height: 25
                            width: implicitHeight > 0 ? Math.round(height * implicitWidth / implicitHeight) : 80
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: settingsWordmark.visible ? "·  Settings" : "ORBI Settings"
                            color: "#d4d4d8"
                            font.family: "Manrope"
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24
                        height: 24
                        radius: 6
                        color: clsMa.containsMouse ? "#28282d" : "#1c1c20"
                        border.width: 1
                        border.color: "#2c2c32"

                        Text {
                            anchors.centerIn: parent
                            text: "󰅖"
                            color: "#a1a1aa"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 12
                        }

                        MouseArea {
                            id: clsMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: overlay.closed()
                        }
                    }
                }

                // Section 1: Display Toggles
                Rectangle {
                    width: parent.width
                    height: dispCol.implicitHeight + 16
                    radius: 9
                    color: "#1c1c20"
                    border.width: 1
                    border.color: "#27272c"

                    Column {
                        id: dispCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        // Toggle: Show Mode Tabs Bar
                        Item {
                            width: parent.width
                            height: 24

                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Show Mode Tabs Bar (Apps → Plug)"
                                color: "#e5e7eb"
                                font.family: "Manrope"
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }

                            Rectangle {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 38
                                height: 20
                                radius: 10
                                color: overlay.showModeBar ? overlay.accentColor : "#2c2c32"
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: overlay.showModeBar ? (parent.width - width - 3) : 3
                                    width: 14
                                    height: 14
                                    radius: 7
                                    color: "#ffffff"
                                    Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: overlay.toggleShowModeBar()
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: "#26262b" }

                        // Toggle: Show Preview Pane
                        Item {
                            width: parent.width
                            height: 24

                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Show Right Preview Pane"
                                color: "#e5e7eb"
                                font.family: "Manrope"
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }

                            Rectangle {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 38
                                height: 20
                                radius: 10
                                color: overlay.showPreview ? overlay.accentColor : "#2c2c32"
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: overlay.showPreview ? (parent.width - width - 3) : 3
                                    width: 14
                                    height: 14
                                    radius: 7
                                    color: "#ffffff"
                                    Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: overlay.toggleShowPreview()
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: "#26262b" }

                        // Toggle: Clipboard History Monitoring (Privacy / Opt-In) + Clear History
                        Item {
                            width: parent.width
                            height: 24

                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Clipboard History Monitoring"
                                color: "#e5e7eb"
                                font.family: "Manrope"
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }

                            Row {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: clearClipLbl.implicitWidth + 12
                                    height: 20
                                    radius: 6
                                    color: clearClipMa.containsMouse ? "#3b1c22" : "#242429"
                                    border.width: 1
                                    border.color: clearClipMa.containsMouse ? "#f87171" : "#323238"

                                    Text {
                                        id: clearClipLbl
                                        anchors.centerIn: parent
                                        text: "Clear"
                                        color: clearClipMa.containsMouse ? "#fca5a5" : "#a1a1aa"
                                        font.family: "Manrope"
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }

                                    MouseArea {
                                        id: clearClipMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: overlay.clearClipboard()
                                    }
                                }

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 38
                                    height: 20
                                    radius: 10
                                    color: overlay.clipboardWatch ? overlay.accentColor : "#2c2c32"
                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: overlay.clipboardWatch ? (parent.width - width - 3) : 3
                                        width: 14
                                        height: 14
                                        radius: 7
                                        color: "#ffffff"
                                        Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: overlay.toggleClipboardWatch()
                                    }
                                }
                            }
                        }
                    }
                }

                // Section 2: Borders (None / Minimal / Rail / Horizon / Split)
                Column {
                    width: parent.width
                    spacing: 6

                    Text {
                        text: "BORDERS"
                        color: "#71717a"
                        font.family: "Manrope"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 0.8
                    }

                    Row {
                        width: parent.width
                        spacing: 6

                        Repeater {
                            model: [
                                { id: "none",    lbl: "None" },
                                { id: "minimal", lbl: "Minimal" },
                                { id: "rail",    lbl: "Rail" },
                                { id: "horizon", lbl: "Horizon" },
                                { id: "split",   lbl: "Split" }
                            ]

                            Rectangle {
                                id: bbtn
                                required property var modelData
                                readonly property bool active: overlay.borderStyle === bbtn.modelData.id
                                width: Math.floor((parent.width - 24) / 5)
                                height: 28
                                radius: 7
                                color: bbtn.active
                                    ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.22)
                                    : (bMa.containsMouse ? "#26262b" : "#1c1c20")
                                border.width: 1
                                border.color: bbtn.active ? overlay.accentColor : "#2a2a2f"

                                Text {
                                    anchors.centerIn: parent
                                    text: bbtn.modelData.lbl
                                    color: bbtn.active ? "#f4f4f5" : "#a1a1aa"
                                    font.family: "Manrope"
                                    font.pixelSize: 11
                                    font.weight: bbtn.active ? Font.Bold : Font.Medium
                                }

                                MouseArea {
                                    id: bMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: overlay.borderStylePicked(bbtn.modelData.id)
                                }
                            }
                        }
                    }
                }

                // Section 3: Border Animations (None / Orbit / Sweep / Breathe / Drift / Aura)
                Column {
                    width: parent.width
                    spacing: 6

                    Text {
                        text: "ANIMATIONS"
                        color: "#71717a"
                        font.family: "Manrope"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 0.8
                    }

                    Row {
                        width: parent.width
                        spacing: 6

                        Repeater {
                            model: [
                                { id: "none",    lbl: "None" },
                                { id: "orbit",   lbl: "Orbit" },
                                { id: "sweep",   lbl: "Sweep" },
                                { id: "breathe", lbl: "Breathe" },
                                { id: "drift",   lbl: "Drift" },
                                { id: "aura",    lbl: "Aura" }
                            ]

                            Rectangle {
                                id: abtn
                                required property var modelData
                                readonly property bool active: overlay.borderAnim === abtn.modelData.id
                                width: Math.floor((parent.width - 30) / 6)
                                height: 28
                                radius: 7
                                color: abtn.active
                                    ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.22)
                                    : (aMa.containsMouse ? "#26262b" : "#1c1c20")
                                border.width: 1
                                border.color: abtn.active ? overlay.accentColor : "#2a2a2f"

                                Text {
                                    anchors.centerIn: parent
                                    text: abtn.modelData.lbl
                                    color: abtn.active ? "#f4f4f5" : "#a1a1aa"
                                    font.family: "Manrope"
                                    font.pixelSize: 11
                                    font.weight: abtn.active ? Font.Bold : Font.Medium
                                }

                                MouseArea {
                                    id: aMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: overlay.borderAnimPicked(abtn.modelData.id)
                                }
                            }
                        }
                    }
                }

                // Section 3: App Sort Order
                Column {
                    width: parent.width
                    spacing: 6

                    Text {
                        text: "APP SORT ORDER"
                        color: "#71717a"
                        font.family: "Manrope"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 0.8
                    }

                    Row {
                        width: parent.width
                        spacing: 6

                        Repeater {
                            model: [
                                { id: "frequent",  lbl: "Most Used" },
                                { id: "az",        lbl: "A → Z" },
                                { id: "za",        lbl: "Z → A" },
                                { id: "favorites", lbl: "♥ Favs First" }
                            ]

                            Rectangle {
                                id: sbtn
                                required property var modelData
                                readonly property bool active: overlay.sortMode === sbtn.modelData.id
                                width: Math.floor((parent.width - 18) / 4)
                                height: 28
                                radius: 7
                                color: sbtn.active
                                    ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.22)
                                    : (sMa.containsMouse ? "#26262b" : "#1c1c20")
                                border.width: 1
                                border.color: sbtn.active ? overlay.accentColor : "#2a2a2f"

                                Text {
                                    anchors.centerIn: parent
                                    text: sbtn.modelData.lbl
                                    color: sbtn.active ? "#f4f4f5" : "#a1a1aa"
                                    font.family: "Manrope"
                                    font.pixelSize: 11
                                    font.weight: sbtn.active ? Font.Bold : Font.Medium
                                }

                                MouseArea {
                                    id: sMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: overlay.sortModePicked(sbtn.modelData.id)
                                }
                            }
                        }
                    }
                }

                // Section 3: Enable / Disable Individual Mode Tabs
                Column {
                    width: parent.width
                    spacing: 6

                    Text {
                        text: "VISIBLE MODE TABS"
                        color: "#71717a"
                        font.family: "Manrope"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 0.8
                    }

                    Rectangle {
                        width: parent.width
                        height: tabsCol.implicitHeight + 12
                        radius: 9
                        color: "#1c1c20"
                        border.width: 1
                        border.color: "#27272c"

                        Column {
                            id: tabsCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 6

                            Repeater {
                                model: overlay.toggleableTabs

                                Item {
                                    id: trow
                                    required property var modelData
                                    readonly property bool on: overlay.isTabEnabled(trow.modelData.id)
                                    width: parent.width
                                    height: 26

                                    Row {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 10

                                        Text {
                                            width: 58
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: trow.modelData.label
                                            color: trow.on ? "#f4f4f5" : "#63636b"
                                            font.family: "Manrope"
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: trow.modelData.desc
                                            color: "#71717a"
                                            font.family: "Manrope"
                                            font.pixelSize: 11
                                        }
                                    }

                                    Rectangle {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 34
                                        height: 18
                                        radius: 9
                                        color: trow.on ? overlay.accentColor : "#2c2c32"
                                        Behavior on color { ColorAnimation { duration: 110 } }

                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            x: trow.on ? (parent.width - width - 2) : 2
                                            width: 14
                                            height: 14
                                            radius: 7
                                            color: "#ffffff"
                                            Behavior on x { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: overlay.toggleTab(trow.modelData.id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Section 4: Customizable Keybindings (click any shortcut pill to rebind live)
                Column {
                    width: parent.width
                    spacing: 6

                    Item {
                        width: parent.width
                        height: 18

                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: "KEYBINDINGS  (click any shortcut to rebind)"
                            color: "#71717a"
                            font.family: "Manrope"
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.letterSpacing: 0.8
                        }

                        Text {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Reset"
                            color: resetKbMa.containsMouse ? "#ffffff" : overlay.accentColor
                            font.family: "Manrope"
                            font.pixelSize: 10
                            font.weight: Font.Bold

                            MouseArea {
                                id: resetKbMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: overlay.resetKeybindings()
                            }
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: kbCol.implicitHeight + 16
                        radius: 9
                        color: "#1c1c20"
                        border.width: 1
                        border.color: "#27272c"

                        Column {
                            id: kbCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 7

                            // Core fixed navigation summary
                            Text {
                                text: "Core:  ↑/↓ Move  ·  ↵ Open  ·  Shift+↵ Alt Action  ·  Alt+1..3 Extra  ·  Esc Close"
                                color: "#71717a"
                                font.family: "Manrope"
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }

                            Rectangle { width: parent.width; height: 1; color: "#26262b" }

                            Repeater {
                                model: overlay.editableKeybinds

                                Item {
                                    id: krow
                                    required property var modelData
                                    readonly property bool listening: overlay.capturingKeybindId === krow.modelData.id
                                    readonly property string currentCombo: (overlay.keybindings && overlay.keybindings[krow.modelData.id]) || ""
                                    width: parent.width
                                    height: 26

                                    Row {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8

                                        Text {
                                            width: 96
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: krow.modelData.label
                                            color: "#e5e7eb"
                                            font.family: "Manrope"
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: krow.modelData.desc
                                            color: "#71717a"
                                            font.family: "Manrope"
                                            font.pixelSize: 10
                                        }
                                    }

                                    Rectangle {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 22
                                        width: Math.max(66, kbPillTxt.implicitWidth + 16)
                                        radius: 6
                                        color: krow.listening
                                            ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.25)
                                            : (kbMa.containsMouse ? "#28282f" : "#151518")
                                        border.width: 1
                                        border.color: krow.listening
                                            ? overlay.accentColor
                                            : (kbMa.containsMouse ? "#52525b" : "#2f2f37")

                                        Text {
                                            id: kbPillTxt
                                            anchors.centerIn: parent
                                            text: krow.listening ? "Press keys…" : krow.currentCombo
                                            color: krow.listening ? "#ffffff" : "#f4f4f5"
                                            font.family: "JetBrainsMono Nerd Font"
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                        }

                                        MouseArea {
                                            id: kbMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: overlay.startKeybindCapture(krow.modelData.id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Section 5: Hidden Apps Manager (unhide individual or all apps)
                Column {
                    width: parent.width
                    spacing: 6

                    Item {
                        width: parent.width
                        height: 18

                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: "HIDDEN APPS (" + (overlay.hiddenApps ? overlay.hiddenApps.length : 0) + ")"
                            color: "#71717a"
                            font.family: "Manrope"
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.letterSpacing: 0.8
                        }

                        Text {
                            visible: overlay.hiddenApps && overlay.hiddenApps.length > 1
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Show All"
                            color: showAllMa.containsMouse ? "#ffffff" : overlay.accentColor
                            font.family: "Manrope"
                            font.pixelSize: 10
                            font.weight: Font.Bold

                            MouseArea {
                                id: showAllMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: overlay.unhideAll()
                            }
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: Math.max(38, hiddenCol.implicitHeight + 14)
                        radius: 9
                        color: "#1c1c20"
                        border.width: 1
                        border.color: "#27272c"

                        Text {
                            visible: !overlay.hiddenApps || overlay.hiddenApps.length === 0
                            anchors.centerIn: parent
                            text: "No hidden apps — press Ctrl+H on any app to hide it"
                            color: "#63636b"
                            font.family: "Manrope"
                            font.pixelSize: 11
                        }

                        Column {
                            id: hiddenCol
                            visible: overlay.hiddenApps && overlay.hiddenApps.length > 0
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 6

                            Repeater {
                                model: overlay.hiddenApps

                                Item {
                                    id: hrow
                                    required property var modelData
                                    width: parent.width
                                    height: 26

                                    Row {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: String(hrow.modelData.name || "")
                                            color: "#e5e7eb"
                                            font.family: "Manrope"
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: String(hrow.modelData.category || "")
                                            color: "#63636b"
                                            font.family: "Manrope"
                                            font.pixelSize: 10
                                        }
                                    }

                                    Rectangle {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: showLbl.implicitWidth + 16
                                        height: 22
                                        radius: 6
                                        color: showMa.containsMouse
                                            ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.28)
                                            : "#26262b"
                                        border.width: 1
                                        border.color: showMa.containsMouse ? overlay.accentColor : "#323238"

                                        Text {
                                            id: showLbl
                                            anchors.centerIn: parent
                                            text: "Show"
                                            color: "#f4f4f5"
                                            font.family: "Manrope"
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }

                                        MouseArea {
                                            id: showMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: overlay.unhideApp(String(hrow.modelData.id || ""))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
