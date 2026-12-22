import QtQuick
import "."

Rectangle {
    id: sheet
    color: Ink.stock
    radius: Ink.radiusSharp
    Canvas {
        anchors.fill: parent
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const g = getContext("2d")
            g.clearRect(0, 0, width, height)
            if (width <= 0 || height <= 0) return
            const wash = g.createLinearGradient(0, 0, width, height)
            wash.addColorStop(0, "rgba(255,252,241,0.16)")
            wash.addColorStop(0.55, "rgba(255,250,235,0.03)")
            wash.addColorStop(1, "rgba(0,0,0,0.05)")
            g.fillStyle = wash
            g.fillRect(0, 0, width, height)
            let seed = 317
            function rand() { seed = (seed * 16807) % 2147483647; return seed / 2147483647 }
            const count = Math.min(9000, Math.floor(width * height / 9))
            for (let i = 0; i < count; i++) {
                g.fillStyle = i % 3 ? "rgba(78,54,31,.055)" : "rgba(255,255,241,.45)"
                g.fillRect(Math.floor(rand() * width), Math.floor(rand() * height), i % 13 === 0 ? 3 : 1, 1)
            }
            const canto = Math.min(Ink.paperCantoWidth, height)
            g.fillStyle = "rgba(255,253,246,0.35)"
            g.fillRect(0, height - canto, width, 1)
            g.fillStyle = "rgba(74,54,31,0.24)"
            g.fillRect(0, height - 1, width, 1)
        }
    }
}
