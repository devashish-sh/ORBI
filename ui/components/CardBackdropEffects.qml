import QtQuick

// Smooth multi-layer feathered drop shadow + merged Uiverse Aura backdrop glow.
Item {
    id: backdropRoot

    required property bool isOpen
    required property string borderStyle
    required property string borderAnim
    required property color accentColor
    required property real cardOpacity

    // Smooth multi-layer feathered ambient drop shadow behind the floating window
    // (painted once on resize -> 0% CPU; completely hidden when borderStyle === "none")
    Canvas {
        id: cardShadowCanvas
        visible: backdropRoot.borderStyle !== "none"
        anchors.fill: parent
        anchors.margins: -36
        opacity: backdropRoot.cardOpacity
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
        readonly property bool isAura: backdropRoot.borderAnim === "aura"
        visible: isAura
        anchors.fill: parent
        anchors.margins: -96
        opacity: backdropRoot.cardOpacity
        z: 1

        property color accent: backdropRoot.accentColor
        property real auraPhase: 0.0
        property real _lastTickMs: 0.0

        // Paced ~30 FPS wall-clock timer cuts Canvas CPU redraws in half vs 60 FPS NumberAnimation
        // while keeping the 6.4s Aura glide silky smooth (0% CPU when launcher is closed).
        Timer {
            id: auraTimer
            interval: 33
            repeat: true
            running: backdropRoot.isOpen && auraBackdropCanvas.isAura
            onRunningChanged: {
                if (running) {
                    auraBackdropCanvas._lastTickMs = Date.now();
                    auraBackdropCanvas.requestPaint();
                }
            }
            onTriggered: {
                const now = Date.now();
                const dt = Math.min(120, Math.max(0, now - auraBackdropCanvas._lastTickMs));
                auraBackdropCanvas._lastTickMs = now;
                auraBackdropCanvas.auraPhase = (auraBackdropCanvas.auraPhase + dt / 6400.0) % 1.0;
                auraBackdropCanvas.requestPaint();
            }
        }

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
}
