import QtQuick
import Quickshell
import Quickshell.Wayland
import "."

// Superficie propia en la esquina: no captura clics fuera del indicador.
PanelWindow {
    id: indicator
    required property var session
    property bool outputFullscreen: false
    visible: pill.needed
    anchors { bottom: true; right: true }
    // Llega hasta la esquina; oculto, solo unos píxeles reciben el puntero.
    implicitWidth: pill.implicitWidth + 12
    implicitHeight: pill.implicitHeight + 12
    mask: Region {
        x: pill.shown ? 0 : indicator.width - 6; y: pill.shown ? 0 : indicator.height - 6
        width: indicator.width - x; height: indicator.height - y
    }
    HoverHandler { id: pointer }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    RecPill {
        id: pill
        anchors { left: parent.left; top: parent.top }
        width: implicitWidth; height: implicitHeight
        hovered: pointer.hovered
        session: indicator.session
        outputFullscreen: indicator.outputFullscreen
    }
}
