pragma ComponentBehavior: Bound

import QtQuick

// Minimal obsidian right-side Live Preview Pane (always visible in split layout):
// Shows app/window details + sub-actions, clipboard images/text, calculator results,
// giant emoji/Nerd Font glyphs, color swatches, and Arch package details.
Item {
    id: drawer

    property var itemData: null
    property color accentColor: "#6e8b23"

    signal actionClicked(string actionId)

    readonly property var pv: (drawer.itemData && drawer.itemData.preview) ? drawer.itemData.preview : null
    readonly property string pvType: drawer.pv ? (drawer.pv.type || "text") : ""
    readonly property var pvMeta: (drawer.pv && drawer.pv.meta) ? drawer.pv.meta : []
    readonly property var pvActions: (drawer.pv && drawer.pv.actions) ? drawer.pv.actions : []

    clip: true

    // Subtle 1px vertical hairline divider
    Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 1
        color: "#232327"
    }

    Text {
        visible: !drawer.pv
        anchors.centerIn: parent
        text: "Select an item to preview"
        color: "#52525b"
        font.family: "Manrope"
        font.pixelSize: 12
    }

    Column {
        visible: Boolean(drawer.pv)
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        // 1A. Clipboard Image Preview
        Rectangle {
            visible: drawer.pvType === "image"
            width: parent.width
            height: 185
            radius: 9
            color: "#0e0e10"
            border.width: 1
            border.color: "#2a2a2e"
            clip: true

            Image {
                anchors.fill: parent
                anchors.margins: 6
                source: (drawer.pv && drawer.pv.image_path) ? ("file://" + drawer.pv.image_path) : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                smooth: true
                mipmap: true
            }
        }

        // 1B. Minimal Calculator Answer
        Rectangle {
            visible: drawer.pvType === "calc"
            width: parent.width
            height: 104
            radius: 9
            color: Qt.rgba(drawer.accentColor.r, drawer.accentColor.g, drawer.accentColor.b, 0.12)
            border.width: 1
            border.color: Qt.rgba(drawer.accentColor.r, drawer.accentColor.g, drawer.accentColor.b, 0.50)

            Column {
                anchors.centerIn: parent
                width: parent.width - 24
                spacing: 4

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: drawer.pv ? (drawer.pv.title || "") : ""
                    textFormat: Text.PlainText
                    color: "#f4f4f5"
                    font.family: "Manrope"
                    font.pixelSize: 28
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: drawer.pv ? (drawer.pv.subtitle || "") : ""
                    textFormat: Text.PlainText
                    color: "#8b8b94"
                    font.family: "Manrope"
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
            }
        }

        // 1C. Clean Glyph Showcase
        Rectangle {
            visible: drawer.pvType === "glyph"
            width: parent.width
            height: 118
            radius: 9
            color: "#1b1b1e"
            border.width: 1
            border.color: "#27272b"

            Text {
                anchors.centerIn: parent
                text: drawer.pv ? (drawer.pv.body || "") : ""
                color: "#f4f4f5"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 58
            }
        }

        // 1D. Minimal Color Swatch
        Rectangle {
            visible: drawer.pvType === "color"
            width: parent.width
            height: 98
            radius: 9
            color: (drawer.pv && drawer.pv.color_swatch) ? drawer.pv.color_swatch : "#6e8b23"
            border.width: 1
            border.color: "#33ffffff"

            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 8
                width: hexTag.implicitWidth + 14
                height: 22
                radius: 6
                color: "#cc111114"

                Text {
                    id: hexTag
                    anchors.centerIn: parent
                    text: drawer.pv ? (drawer.pv.title || "") : ""
                    color: "#f4f4f5"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 11
                    font.weight: Font.Bold
                }
            }
        }

        // 1E. Clean Header Row (App / Window / Text / Package / Command / Glyph)
        Row {
            visible: drawer.pvType !== "calc" && drawer.pvType !== "color" && drawer.pvType !== "image"
            width: parent.width
            spacing: 12

            Item {
                visible: drawer.pvType === "app" || drawer.pvType === "window"
                width: 38
                height: 38

                Image {
                    id: pvIcon
                    visible: Boolean(drawer.pv && drawer.pv.icon_path) && status === Image.Ready
                    anchors.centerIn: parent
                    width: 36
                    height: 36
                    source: (drawer.pv && drawer.pv.icon_path) ? ("file://" + drawer.pv.icon_path) : ""
                    sourceSize.width: 96
                    sourceSize.height: 96
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    mipmap: true
                }

                Text {
                    visible: !pvIcon.visible
                    anchors.centerIn: parent
                    text: drawer.itemData ? (drawer.itemData.glyph || "󰣆") : "󰣆"
                    color: drawer.accentColor
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 22
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - ((drawer.pvType === "app" || drawer.pvType === "window") ? 50 : 0)
                spacing: 2

                Text {
                    width: parent.width
                    text: drawer.pv ? (drawer.pv.title || "") : ""
                    textFormat: Text.PlainText
                    color: "#f4f4f5"
                    font.family: "Manrope"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }

                Text {
                    visible: text.length > 0
                    width: parent.width
                    text: drawer.pv ? (drawer.pv.subtitle || "") : ""
                    textFormat: Text.PlainText
                    color: "#71717a"
                    font.family: "Manrope"
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }
        }

        // Scrollable Full Text / Description Box
        Rectangle {
            visible: Boolean(drawer.pv && drawer.pv.body && drawer.pv.body.length > 0)
                && drawer.pvType !== "glyph"
                && drawer.pvType !== "image"
                && drawer.pvType !== "color"
                && !(drawer.pvType === "calc" && drawer.pv.body === drawer.pv.title)
            width: parent.width
            height: drawer.pvType === "text" ? 168 : 82
            radius: 8
            color: "#1b1b1e"
            border.width: 1
            border.color: "#27272b"
            clip: true

            Flickable {
                anchors.fill: parent
                anchors.margins: 10
                contentWidth: width
                contentHeight: bodyTxt.implicitHeight
                clip: true

                Text {
                    id: bodyTxt
                    width: parent.width
                    text: drawer.pv ? (drawer.pv.body || "") : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAnywhere
                    color: "#d4d4d8"
                    font.family: (drawer.pvType === "command" || drawer.pvType === "text") ? "JetBrainsMono Nerd Font" : "Manrope"
                    font.pixelSize: 11
                    lineHeight: 1.38
                }
            }
        }

        // Clean Aligned Metadata Rows
        Column {
            visible: drawer.pvMeta.length > 0
            width: parent.width
            spacing: 6

            Repeater {
                model: drawer.pvMeta

                Row {
                    id: mrow
                    required property var modelData
                    width: parent.width
                    spacing: 8

                    Text {
                        width: 78
                        text: String(mrow.modelData[0] || "")
                        textFormat: Text.PlainText
                        color: "#6b6b73"
                        font.family: "Manrope"
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width - 86
                        text: String(mrow.modelData[1] || "")
                        textFormat: Text.PlainText
                        color: "#c8c8cf"
                        font.family: "Manrope"
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }
            }
        }

        // Clean Action Pills (Launch ↵ + secondary actions)
        Flow {
            visible: drawer.pvActions.length > 0
            width: parent.width
            spacing: 6

            Repeater {
                model: drawer.pvActions

                Rectangle {
                    id: abtn
                    required property var modelData
                    required property int index
                    readonly property bool isPrimary: abtn.index === 0
                    readonly property string actionId: String(abtn.modelData.id || "")
                    readonly property bool isDanger: abtn.actionId === "delete" || abtn.actionId === "remove" || abtn.actionId === "uninstall"

                    height: 28
                    width: arow.implicitWidth + 16
                    radius: 7
                    color: abtn.isPrimary
                        ? Qt.rgba(drawer.accentColor.r, drawer.accentColor.g, drawer.accentColor.b, ama.containsMouse ? 0.30 : 0.20)
                        : (abtn.isDanger
                            ? (ama.containsMouse ? "#28f87171" : "#14f87171")
                            : (ama.containsMouse ? "#26262a" : "#1c1c20"))
                    border.width: 1
                    border.color: abtn.isPrimary
                        ? drawer.accentColor
                        : (abtn.isDanger ? "#44f87171" : "#2c2c30")

                    Row {
                        id: arow
                        anchors.centerIn: parent
                        spacing: 6

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(abtn.modelData.label || "")
                            color: abtn.isDanger ? "#fca5a5" : "#e5e7eb"
                            font.family: "Manrope"
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }

                        Text {
                            visible: Boolean(abtn.modelData.hint)
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(abtn.modelData.hint || "")
                            color: abtn.isDanger ? "#f87171" : "#8b8b94"
                            font.family: "Manrope"
                            font.pixelSize: 10
                        }
                    }

                    MouseArea {
                        id: ama
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: drawer.actionClicked(String(abtn.modelData.id || "default"))
                    }
                }
            }
        }
    }
}
