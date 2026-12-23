import QtQuick
import "."

Canvas {
    id: divider
    property color tint: Ink.line
    property real dashLength: 5
    property real gapLength: 4
    property real fadeSpan: 0.18
    implicitHeight: 2
    height: implicitHeight
    onTintChanged: requestPaint()
    onWidthChanged: requestPaint()
    onPaint: {
        const ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        if (width <= 0) return
        const grad = ctx.createLinearGradient(0, 0, width, 0)
        const c = tint
        const transparent = Qt.rgba(c.r, c.g, c.b, 0)
        const solid = Qt.rgba(c.r, c.g, c.b, 0.85)
        grad.addColorStop(0, transparent)
        grad.addColorStop(Math.min(0.45, fadeSpan), solid)
        grad.addColorStop(Math.max(0.55, 1 - fadeSpan), solid)
        grad.addColorStop(1, transparent)
        ctx.strokeStyle = grad
        ctx.lineWidth = 1
        ctx.setLineDash([dashLength, gapLength])
        ctx.beginPath()
        ctx.moveTo(0, height / 2)
        ctx.lineTo(width, height / 2)
        ctx.stroke()
    }
}
