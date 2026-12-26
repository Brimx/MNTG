import QtQuick
import Quickshell
import Quickshell.Wayland
import "."

// Superficie propia del tamaño del indicador: no captura clics fuera de él.
PanelWindow {
    id: indicator
    required property var session
    property bool outputFullscreen: false
    visible: pill.needed
    anchors { bottom: true; right: true }
    margins { bottom: 12; right: 12 }
    implicitWidth: pill.implicitWidth
    implicitHeight: pill.implicitHeight
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    RecPill {
        id: pill
        anchors.fill: parent
        session: indicator.session
        outputFullscreen: indicator.outputFullscreen
    }
}
