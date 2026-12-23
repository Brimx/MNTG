import QtQuick
import Quickshell
import Quickshell.Wayland

// Left edge sensor: reveals dual vertical volume + brightness OSD on hover.
PanelWindow {
    id: sensor
    required property var session
    signal entered()
    readonly property bool armed: !session.testMode && !session.drawers.locked
        && !session.drawers.blocked && !session.drawers.osdHovered
    visible: armed
    anchors { left: true }
    implicitWidth: 6
    implicitHeight: Math.min(340, Math.round((screen?.height ?? 720) * 0.42))
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: Region { x: 0; y: 0; width: sensor.implicitWidth; height: sensor.implicitHeight }
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        onEntered: sensor.entered()
    }
}
