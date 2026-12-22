import QtQuick
import "."

// Rectangle with the MNTG atmosphere behind its content. Keeps border/radius
// semantics of Rectangle while adding wash, glow, texture and paper canto.
Rectangle {
    id: surface
    property color baseColor: Ink.panel
    property color accentColor: Ink.accent
    property color paperColor: Ink.paper
    property real textureIntensity: Ink.textureOpacity
    property string pattern: "none"
    property bool joinedPanel: false
    property bool glow: true
    property bool canto: true
    color: joinedPanel ? Ink.joinedPanel : baseColor
    radius: joinedPanel ? 0 : Ink.radiusSharp

    Atmosphere {
        anchors.fill: parent
        anchors.margins: surface.border.width
        accentColor: surface.accentColor
        paperColor: surface.paperColor
        intensity: surface.textureIntensity
        pattern: surface.pattern
        glow: surface.glow && !surface.joinedPanel
        canto: surface.canto && !surface.joinedPanel
    }
}
