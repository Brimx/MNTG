import QtQuick
import "."

Canvas {
    id: chart
    required property var history
    required property string metric
    property color stroke: Ink.accent
    property real maximum: 100
    onMaximumChanged: requestPaint()
    onStrokeChanged: requestPaint()
    onHistoryChanged: requestPaint()
    onMetricChanged: requestPaint()
    onPaint: {
        const ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        ctx.fillStyle = stroke
        const step = width / 60
        for (let i = 0; i < history.length; ++i) {
            const value = history[i]?.[metric]
            if (!Number.isFinite(value)) continue
            const h = Math.max(1, Math.min(maximum, value) * height / maximum)
            ctx.fillRect(width - (history.length - i) * step, height - h, Math.max(1, step - 0.5), h)
        }
    }
}
