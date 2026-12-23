pragma ComponentBehavior: Bound

import QtQuick

// Minimal obsidian 2-line result row.
// Selection box + 3px left accent bar are rendered by ListView's single gliding highlight
// (zero double-border ghosting when scrolling fast with arrow keys!).
Item {
    id: rowRoot

    property var itemData: ({})
    property bool selected: false
    property bool keyboardNav: false
    property color accentColor: "#6e8b23"

    signal activated()
    signal pointerMoved()

    readonly property bool hasSub: Boolean(rowRoot.itemData.subtitle && rowRoot.itemData.subtitle.length > 0)
    height: rowRoot.hasSub ? 52 : 42

    // Subtle non-selected hover tint only (no border animation fighting keyboard navigation)
    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        anchors.topMargin: 2
        anchors.bottomMargin: 2
        radius: 8
        color: (!rowRoot.selected && !rowRoot.keyboardNav && ma.containsMouse) ? "#0dffffff" : "transparent"

        Row {
            anchors.fill: parent
            anchors.leftMargin: 15
            anchors.rightMargin: 12
            spacing: 12

            // Frameless 26px icon / color swatch / clean glyph
            Item {
                id: iconSlot
                anchors.verticalCenter: parent.verticalCenter
                width: 26
                height: 26

                Rectangle {
                    visible: Boolean(rowRoot.itemData.color_swatch && rowRoot.itemData.color_swatch.length > 0)
                    anchors.centerIn: parent
                    width: 22
                    height: 22
                    radius: 6
                    color: rowRoot.itemData.color_swatch || "transparent"
                    border.width: 1
                    border.color: "#44ffffff"
                }

                Image {
                    id: iconImg
                    visible: !rowRoot.itemData.color_swatch && Boolean(rowRoot.itemData.icon_path && rowRoot.itemData.icon_path.length > 0) && status === Image.Ready
                    anchors.centerIn: parent
                    width: 26
                    height: 26
                    source: rowRoot.itemData.icon_path ? ("file://" + rowRoot.itemData.icon_path) : ""
                    sourceSize.width: 64
                    sourceSize.height: 64
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: true
                    smooth: true
                    mipmap: true
                }

                Text {
                    visible: !rowRoot.itemData.color_swatch && !iconImg.visible
                    anchors.centerIn: parent
                    text: rowRoot.itemData.glyph || "󰣆"
                    color: rowRoot.selected ? rowRoot.accentColor : "#8b8b94"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 17
                }
            }

            // Title + Subtitle (+ pink ♥ badge for favorited apps)
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - iconSlot.width - badgePill.width - 24
                spacing: 2

                Row {
                    width: parent.width
                    spacing: 6

                    Text {
                        width: Math.min(implicitWidth, parent.width - (favHeart.visible ? 18 : 0))
                        text: rowRoot.itemData.title || ""
                        textFormat: Text.PlainText
                        color: rowRoot.selected ? "#f4f4f5" : "#d4d4d8"
                        font.family: "Manrope"
                        font.pixelSize: 13
                        font.weight: rowRoot.selected ? Font.DemiBold : Font.Medium
                        elide: Text.ElideRight
                    }

                    Text {
                        id: favHeart
                        visible: Boolean(rowRoot.itemData.favorite)
                        anchors.verticalCenter: parent.verticalCenter
                        text: "♥"
                        color: "#f472b6"
                        font.pixelSize: 11
                    }
                }

                Text {
                    visible: rowRoot.hasSub
                    width: parent.width
                    text: rowRoot.itemData.subtitle || ""
                    textFormat: Text.PlainText
                    color: rowRoot.selected ? "#9ca3af" : "#6b6b73"
                    font.family: "Manrope"
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }

            // Subtle right-aligned category / status badge pill
            Rectangle {
                id: badgePill
                anchors.verticalCenter: parent.verticalCenter
                visible: Boolean(rowRoot.itemData.badge && rowRoot.itemData.badge.length > 0)
                width: visible ? (badgeTxt.implicitWidth + 14) : 0
                height: 20
                radius: 6
                color: rowRoot.selected
                    ? Qt.rgba(rowRoot.accentColor.r, rowRoot.accentColor.g, rowRoot.accentColor.b, 0.20)
                    : "#1c1c20"
                border.width: 1
                border.color: rowRoot.selected
                    ? Qt.rgba(rowRoot.accentColor.r, rowRoot.accentColor.g, rowRoot.accentColor.b, 0.65)
                    : "#2a2a2e"

                Text {
                    id: badgeTxt
                    anchors.centerIn: parent
                    text: rowRoot.itemData.badge || ""
                    textFormat: Text.PlainText
                    color: rowRoot.selected ? "#e5e7eb" : "#8b8b94"
                    font.family: "Manrope"
                    font.pixelSize: 9
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.3
                }
            }
        }

        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPositionChanged: rowRoot.pointerMoved()
            onClicked: rowRoot.activated()
        }
    }
}
