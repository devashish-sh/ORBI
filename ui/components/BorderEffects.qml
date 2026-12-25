import QtQuick

// Border & Animation Overlay Canvas (runs ONLY while launcher is open -> 0% idle CPU!)
// Borders   : none | minimal | rail | horizon | split
// Animations: none | orbit   | sweep | breathe | drift | aura
Canvas {
    id: borderFxCanvas

    required property bool isOpen
    required property string borderStyle
    required property string borderAnim
    required property color strokeColor
    required property real cardOpacity

    readonly property bool hasAnim: borderAnim !== "none" && borderAnim !== "static" && borderAnim !== "aura"
    readonly property bool hasCustomBorder: borderStyle === "rail" || borderStyle === "horizon" || borderStyle === "split"
    visible: hasCustomBorder || hasAnim
    opacity: cardOpacity

    property real animPhase: 0.0
    property real _lastTickMs: 0.0
    readonly property real cycleDurationMs: borderAnim === "orbit" ? 4200.0
        : (borderAnim === "sweep" ? 3000.0
        : (borderAnim === "breathe" ? 6000.0 : 9000.0))

    // Paced ~30 FPS wall-clock timer reduces software Canvas CPU use by ~50% vs 60 FPS (0% when closed)
    Timer {
        id: borderAnimTimer
        interval: 33
        repeat: true
        running: borderFxCanvas.isOpen && borderFxCanvas.hasAnim
        onRunningChanged: {
            if (running) {
                borderFxCanvas._lastTickMs = Date.now();
                borderFxCanvas.requestPaint();
            }
        }
        onTriggered: {
            const now = Date.now();
            const dt = Math.min(120, Math.max(0, now - borderFxCanvas._lastTickMs));
            borderFxCanvas._lastTickMs = now;
            borderFxCanvas.animPhase = (borderFxCanvas.animPhase + dt / borderFxCanvas.cycleDurationMs) % 1.0;
            borderFxCanvas.requestPaint();
        }
    }

    onStrokeColorChanged: requestPaint()
    onBorderStyleChanged: requestPaint()
    onBorderAnimChanged: requestPaint()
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
        const bStyle = borderStyle;
        const bAnim = borderAnim;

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
