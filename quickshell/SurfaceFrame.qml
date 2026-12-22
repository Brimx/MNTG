pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import "."

Item {
    id: rim
    objectName: "surfaceFrame"
    required property var frame
    readonly property var corners: frame?.corners ?? []
    enabled: false

    // Keep delegates alive while a panel slides along the frame.
    Repeater {
        model: rim.corners.length
        delegate: Shape {
            id: curve
            required property int index
            readonly property var corner: rim.corners[index]
            readonly property real r: corner?.radius ?? 0
            width: r; height: r
            x: (corner?.x ?? 0) - (corner?.right ? r : 0)
            y: (corner?.y ?? 0) - (corner?.bottom ? r : 0)
            rotation: corner?.bottom ? (corner.right ? 180 : 270) : (corner?.right ? 90 : 0)
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                fillColor: curve.corner?.material === "panel" ? Ink.joinedPanel : Ink.ink
                startX: 0; startY: 0
                PathLine { x: curve.r; y: 0 }
                PathArc {
                    x: 0; y: curve.r; radiusX: curve.r; radiusY: curve.r
                    direction: PathArc.Counterclockwise
                }
                PathLine { x: 0; y: 0 }
            }
        }
    }
}
