import QtQuick
import QtQuick.Controls.Basic
import "."

Slider {
    id: rail
    signal commit(real amount)
    required property real level
    property bool dragging: false
    from: 0; to: 100; stepSize: 1; height: 30
    Binding on value { when: !rail.dragging; value: rail.level }
    onMoved: if (!pressed) commit(value)
    onPressedChanged: {
        if (pressed) dragging = true
        else if (dragging) {
            if (visible && enabled) commit(value)
            dragging = false
        }
    }
    background: Rectangle {
        anchors.centerIn: parent; color: Ink.line
        width: rail.horizontal ? rail.availableWidth : 5; height: rail.horizontal ? 5 : rail.availableHeight
        Rectangle {
            anchors.bottom: parent.bottom
            width: rail.horizontal ? parent.width * rail.position : parent.width
            height: rail.horizontal ? parent.height : parent.height * rail.position
            color: Ink.accent
        }
        Rectangle {
            anchors.centerIn: parent; visible: rail.from < 0; color: Ink.muted
            width: rail.horizontal ? 1 : 15; height: rail.horizontal ? 15 : 1
        }
    }
    handle: Rectangle {
        width: rail.horizontal ? 5 : 22; height: rail.horizontal ? 16 : 5
        x: rail.horizontal ? rail.leftPadding + rail.visualPosition*(rail.availableWidth-width) : (rail.width-width)/2
        y: rail.horizontal ? (rail.height-height)/2 : rail.topPadding + rail.visualPosition*(rail.availableHeight-height)
        color: rail.visualFocus || rail.pressed ? Ink.accent : Ink.paper
    }
}
