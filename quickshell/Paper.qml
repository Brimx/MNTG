import QtQuick
import "."

Rectangle {
    id: sheet
    color: Ink.stock
    radius: Ink.radiusSharp
    clip: true

    Rectangle {
        anchors.fill: parent
        radius: sheet.radius
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(1, 0.988, 0.945, 0.16) }
            GradientStop { position: 0.55; color: Qt.rgba(1, 0.980, 0.922, 0.03) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.06) }
        }
    }

    Image {
        anchors.fill: parent
        source: Qt.resolvedUrl("textures/paper-grain.png")
        fillMode: Image.Tile
        cache: true
        mipmap: false
        asynchronous: false
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        y: Math.max(0, parent.height - Ink.paperCantoWidth)
        height: 1
        color: Qt.rgba(1, 0.992, 0.965, 0.35)
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Qt.rgba(0.29, 0.21, 0.12, 0.26)
    }
}
