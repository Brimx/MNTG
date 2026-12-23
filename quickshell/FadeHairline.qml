import QtQuick
import "."

// Soft chrome hairline: transparent -> halo -> center -> halo -> transparent.
Rectangle {
    id: line
    property color centerColor: Ink.lineControl
    property color haloColor: Ink.accentHalo
    implicitHeight: 1
    height: 1
    gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: Qt.rgba(line.centerColor.r, line.centerColor.g, line.centerColor.b, 0) }
        GradientStop { position: 0.2; color: Qt.rgba(line.haloColor.r, line.haloColor.g, line.haloColor.b, 0.55) }
        GradientStop { position: 0.5; color: Qt.rgba(line.centerColor.r, line.centerColor.g, line.centerColor.b, 0.9) }
        GradientStop { position: 0.8; color: Qt.rgba(line.haloColor.r, line.haloColor.g, line.haloColor.b, 0.55) }
        GradientStop { position: 1.0; color: Qt.rgba(line.centerColor.r, line.centerColor.g, line.centerColor.b, 0) }
    }
}
