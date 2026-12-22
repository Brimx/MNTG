pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

Slider {
    id: seek
    objectName: "seekBand"
    required property var music
    required property real peak
    readonly property string identity: JSON.stringify([music.player,music.title,music.artist,music.trackUrl])
    property string origin: ""
    property bool resumeBinding: true
    from: 0; to: Math.max(1,music.duration); stepSize: 1
    enabled: music.canSeek
    Accessible.name: qsTr("Posición de la pista")
    height: 30; leftPadding: 0; rightPadding: 0
    Binding on value { when: !seek.pressed && seek.resumeBinding; value: seek.music.position }
    onMoved: if (!pressed) music.jump(value)
    onPressedChanged: {
        if (pressed) { origin = identity; resumeBinding = false }
        else if (!resumeBinding) {
            if (enabled && visible && origin === identity) music.jump(value)
            resumeBinding = true
        }
    }
    background: Item {
        x: seek.leftPadding; width: seek.availableWidth; height: 26; anchors.verticalCenter: parent.verticalCenter
        property real peak: Math.max(0, seek.peak)
        Behavior on peak { NumberAnimation { duration: Ink.motion ? 90 : 0 } }
        Repeater {
            model: 39
            delegate: Rectangle {
                required property int index
                x: index * (parent.width - 2) / 38
                width: 2; anchors.verticalCenter: parent.verticalCenter
                height: (index % 5 === 0 ? 12 : 5) + Math.round(parent.peak * 12 * Math.max(0, 1 - Math.abs(index - seek.visualPosition*38)/9))
                color: index/38 <= seek.visualPosition ? Ink.stock : Ink.muted
            }
        }
    }
    handle: Rectangle {
        width: 3; height: 23; y: (seek.height-height)/2
        x: seek.visualPosition * (seek.width-width)
        color: seek.pressed || seek.visualFocus ? Ink.paper : Ink.accent
        visible: seek.enabled
    }
}
