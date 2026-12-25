import QtQuick

// ORBI Logo Shatter Physics + Stage 4 ASCII Lockdown Overlay (0% idle CPU when inactive).
Item {
    id: easterEggRoot

    required property bool asciiLockActive

    function explode(cx, cy, logoW, logoH) {
        shatterCanvas.explode(cx, cy, logoW, logoH);
    }

    function resetShatter() {
        shatterTimer.stop();
        shatterCanvas.visible = false;
        shatterCanvas.shards = [];
    }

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

    // Stage 4 Easter Egg: Monospace ASCII middle-finger lockdown (blocks all clicks & keys; ONLY Esc closes)
    Rectangle {
        id: asciiLockOverlay
        anchors.fill: parent
        radius: 13
        color: "#f50d0d11"
        z: 95
        visible: easterEggRoot.asciiLockActive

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
