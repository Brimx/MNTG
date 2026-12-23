import QtQuick
import "."

// GPU-friendly atmosphere for dark paper/ink surfaces: ambient wash and
// shared tiled Seigaiha / paper grain textures (zero per-panel Canvas RAM).
Item {
    id: atmosphere
    property color accentColor: Ink.accent
    property color paperColor: Ink.paper
    property real intensity: Ink.textureOpacity
    property string pattern: "seigaiha"
    property bool glow: true
    property bool canto: true
    property bool fadeTop: false
    readonly property real k: Math.max(0.15, Math.min(1.6, intensity / 0.34))
    readonly property real patternAlpha: pattern === "grain"
        ? Math.min(0.45, 0.14 * k)
        : Math.min(0.65, intensity)
    readonly property url patternSource: pattern === "grain"
        ? Qt.resolvedUrl("textures/paper-grain.png")
        : Qt.resolvedUrl("textures/seigaiha.png")
    readonly property bool hasPattern: pattern === "seigaiha" || pattern === "grain"
    clip: true

    Rectangle {
        anchors.fill: parent
        visible: atmosphere.glow
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(atmosphere.paperColor.r, atmosphere.paperColor.g, atmosphere.paperColor.b, 0.06 * atmosphere.k) }
            GradientStop { position: 0.52; color: Qt.rgba(atmosphere.accentColor.r, atmosphere.accentColor.g, atmosphere.accentColor.b, 0.03 * atmosphere.k) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: atmosphere.glow
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(atmosphere.accentColor.r, atmosphere.accentColor.g, atmosphere.accentColor.b, 0.04 * atmosphere.k) }
            GradientStop { position: 0.5; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(atmosphere.accentColor.r, atmosphere.accentColor.g, atmosphere.accentColor.b, 0.075 * atmosphere.k) }
        }
    }

    Image {
        anchors.fill: parent
        visible: atmosphere.hasPattern && !atmosphere.fadeTop
        source: atmosphere.patternSource
        fillMode: Image.Tile
        cache: true
        mipmap: false
        asynchronous: false
        opacity: atmosphere.patternAlpha
    }

    Item {
        anchors.fill: parent
        visible: atmosphere.hasPattern && atmosphere.fadeTop
        Repeater {
            model: [
                { y: 0, h: 9, f: 0.10 },
                { y: 9, h: 9, f: 0.30 },
                { y: 18, h: 9, f: 0.58 },
                { y: 27, h: 9, f: 0.84 }
            ]
            delegate: Item {
                required property var modelData
                x: 0; y: modelData.y
                width: parent.width
                height: Math.min(modelData.h, Math.max(0, parent.height - y))
                clip: true
                Image {
                    x: 0; y: -parent.y
                    width: parent.width; height: atmosphere.height
                    source: atmosphere.patternSource
                    fillMode: Image.Tile
                    cache: true
                    mipmap: false
                    asynchronous: false
                    opacity: atmosphere.patternAlpha * parent.modelData.f
                }
            }
        }
        Item {
            x: 0; y: 36
            width: parent.width
            height: Math.max(0, parent.height - 36)
            clip: true
            Image {
                x: 0; y: -36
                width: parent.width; height: atmosphere.height
                source: atmosphere.patternSource
                fillMode: Image.Tile
                cache: true
                mipmap: false
                asynchronous: false
                opacity: atmosphere.patternAlpha
            }
        }
    }

    Rectangle {
        visible: atmosphere.canto
        anchors.left: parent.left
        anchors.right: parent.right
        y: Math.max(0, parent.height - 2)
        height: 1
        color: Qt.rgba(atmosphere.paperColor.r, atmosphere.paperColor.g, atmosphere.paperColor.b, 0.075 * atmosphere.k)
    }

    Rectangle {
        visible: atmosphere.canto
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Qt.rgba(0, 0, 0, 0.22)
    }
}
