import QtQuick
import "."

// Use the same inverse arc as screen contacts, without an offset shadow.
SurfaceFrame {
    objectName: "surfaceShoulders"
    property var geometry: null
    frame: ({corners: (geometry?.shoulders ?? []).map(sh => ({
        x: sh.corner.x, y: sh.corner.y, radius: sh.radius,
        right: sh.corner.x > sh.center.x, bottom: sh.corner.y > sh.center.y,
        material: sh.quadrant.startsWith("top") ? "ink" : "panel"
    }))})
}
