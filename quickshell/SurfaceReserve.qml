import QtQuick
import Quickshell
import Quickshell.Wayland

// Only this layer reserves space. The screen frame is visual.
PanelWindow {
    id: reserve
    property bool reserved: true
    visible: reserved
    anchors { top: true; left: true; right: true }
    implicitHeight: 1
    color: "transparent"
    exclusionMode: reserved ? ExclusionMode.Normal : ExclusionMode.Ignore
    exclusiveZone: reserved ? 32 : 0
    mask: Region {}
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
}
