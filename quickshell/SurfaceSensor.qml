import QtQuick
import Quickshell
import Quickshell.Wayland

// Top edge sensor: reveals hidden bar on click, or auto-hidden bar on hover within threshold.
PanelWindow {
    id: sensor
    required property var session
    readonly property bool autoHideMode: !!session.drawers.barAutoHide && !!session.drawers.bar
    readonly property int hitHeight: autoHideMode
        ? Math.max(2, Math.min(24, session.drawers.barThreshold ?? 6)) : 2
    readonly property bool barEffective: session.drawers.barEffective ?? session.drawers.bar
    readonly property bool armed: !session.testMode && !session.drawers.locked
        && !session.drawers.blocked && !session.recording
        && (!session.drawers.bar || (autoHideMode && !barEffective))
    visible: armed
    anchors { top: true; left: true; right: true }
    implicitHeight: hitHeight
    exclusiveZone: 0
    color: "transparent"
    mask: Region { x: 0; y: 0; width: sensor.width; height: sensor.hitHeight }
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        onEntered: {
            if (sensor.autoHideMode) sensor.session.drawers.barHovered = true
        }
        onClicked: {
            if (!sensor.session.drawers.bar) sensor.session.drawers.bar = true
            else sensor.session.drawers.barHovered = true
        }
    }
}
