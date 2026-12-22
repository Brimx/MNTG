import QtQuick
import "."

// Soft chrome hairline: transparent -> halo -> center -> halo -> transparent.
Canvas {
    id: line
    property color centerColor: Ink.line
    property color haloColor: Ink.accentHalo
    implicitHeight: 1
    height: 1
    renderStrategy: Canvas.Cooperative

    onCenterColorChanged: requestPaint()
    onHaloColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        if (width <= 0) return
        const g = ctx.createLinearGradient(0, 0, width, 0)
        g.addColorStop(0, Qt.rgba(centerColor.r, centerColor.g, centerColor.b, 0))
        g.addColorStop(0.2, Qt.rgba(haloColor.r, haloColor.g, haloColor.b, 0.55))
        g.addColorStop(0.5, Qt.rgba(centerColor.r, centerColor.g, centerColor.b, 0.9))
        g.addColorStop(0.8, Qt.rgba(haloColor.r, haloColor.g, haloColor.b, 0.55))
        g.addColorStop(1, Qt.rgba(centerColor.r, centerColor.g, centerColor.b, 0))
        ctx.fillStyle = g
        ctx.fillRect(0, 0, width, height)
    }
}
