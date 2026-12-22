import QtQuick
import "."

Item {
    id: bar
    required property var sound
    property var stream: null
    property bool monitoring: true
    readonly property real level: monitor.item?.level ?? -1
    Loader {
        id: monitor
        readonly property var stream: bar.stream
        active: bar.visible && bar.monitoring
        sourceComponent: bar.sound.meter
    }
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; color: Ink.line
        Rectangle {
            width: Math.max(0,bar.level) * parent.width; height: parent.height
            color: bar.level > .95 ? Ink.alert : Ink.accent
            Behavior on width { NumberAnimation { duration: Ink.motion ? 95 : 0 } }
        }
    }
    LabelText { visible: bar.level < 0; anchors.centerIn: parent; text: "—"; color: Ink.muted }
}
