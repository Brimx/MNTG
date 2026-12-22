import QtQuick
import "."

// Static atmosphere for dark paper/ink surfaces: ambient wash, wide glows and
// a low-opacity Seigaiha engraving. One paint per resize; no per-frame timers.
Canvas {
    id: canvas
    property color accentColor: Ink.accent
    property color paperColor: Ink.paper
    property real intensity: Ink.textureOpacity
    property string pattern: "seigaiha"
    property bool glow: true
    property bool canto: true
    renderStrategy: Canvas.Cooperative
    antialiasing: true

    onAccentColorChanged: requestPaint()
    onPaperColorChanged: requestPaint()
    onIntensityChanged: requestPaint()
    onPatternChanged: requestPaint()
    onGlowChanged: requestPaint()
    onCantoChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    function paintSeigaiha(ctx, w, h, alpha) {
        const radius = 22
        const stepX = radius * 2
        const stepY = radius
        ctx.lineWidth = 0.9
        ctx.strokeStyle = Qt.rgba(paperColor.r, paperColor.g, paperColor.b, alpha)
        for (let y = radius; y < h + radius; y += stepY) {
            const offset = (Math.round(y / stepY) & 1) ? stepX / 2 : 0
            for (let x = -radius + offset; x < w + radius; x += stepX) {
                for (let ring = 0; ring < 3; ring++) {
                    const r = radius - ring * 6.5
                    if (r <= 2) continue
                    ctx.beginPath()
                    ctx.arc(x, y, r, Math.PI, Math.PI * 2, false)
                    ctx.stroke()
                }
            }
        }
    }

    function paintGrain(ctx, w, h, alpha) {
        let seed = 317
        const count = Math.min(2400, Math.floor(w * h / 18))
        ctx.fillStyle = Qt.rgba(paperColor.r, paperColor.g, paperColor.b, alpha)
        for (let i = 0; i < count; i++) {
            seed = (seed * 16807) % 2147483647
            const x = Math.floor((seed / 2147483647) * w)
            seed = (seed * 16807) % 2147483647
            const y = Math.floor((seed / 2147483647) * h)
            ctx.fillRect(x, y, i % 7 === 0 ? 2 : 1, 1)
        }
    }

    onPaint: {
        const ctx = getContext("2d")
        const w = width
        const h = height
        ctx.clearRect(0, 0, w, h)
        if (w <= 0 || h <= 0) return
        const k = Math.max(0.05, Math.min(1.5, intensity / 0.34))
        if (glow) {
            const wash = ctx.createLinearGradient(0, 0, w, h)
            wash.addColorStop(0, Qt.rgba(paperColor.r, paperColor.g, paperColor.b, 0.055 * k))
            wash.addColorStop(0.52, Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.022 * k))
            wash.addColorStop(1, Qt.rgba(0, 0, 0, 0))
            ctx.fillStyle = wash
            ctx.fillRect(0, 0, w, h)

            const radius = Math.max(w, h) * 1.05
            const top = ctx.createRadialGradient(w * 0.82, -h * 0.12, 0,
                w * 0.82, -h * 0.12, radius)
            top.addColorStop(0, Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.085 * k))
            top.addColorStop(0.35, Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.035 * k))
            top.addColorStop(0.7, Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.012 * k))
            top.addColorStop(1, Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0))
            ctx.fillStyle = top
            ctx.fillRect(0, 0, w, h)

            const bottom = ctx.createRadialGradient(w * 0.06, h * 0.95, 0,
                w * 0.06, h * 0.95, radius * 0.9)
            bottom.addColorStop(0, Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.05 * k))
            bottom.addColorStop(0.5, Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.018 * k))
            bottom.addColorStop(1, Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0))
            ctx.fillStyle = bottom
            ctx.fillRect(0, 0, w, h)
        }
        if (pattern === "seigaiha") paintSeigaiha(ctx, w, h, 0.05 * k)
        else if (pattern === "grain") paintGrain(ctx, w, h, 0.09 * k)
        if (canto) {
            ctx.fillStyle = Qt.rgba(paperColor.r, paperColor.g, paperColor.b, 0.075 * k)
            ctx.fillRect(0, h - 2, w, 1)
            ctx.fillStyle = Qt.rgba(0, 0, 0, 0.22)
            ctx.fillRect(0, h - 1, w, 1)
        }
    }
}
