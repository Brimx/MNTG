import QtQuick
import Quickshell
import Quickshell.Wayland
import "."

PanelWindow {
    id: popup
    required property var session
    required property var dataSource
    required property var music
    required property var notifications
    visible: session.drawers.hasPanel && !session.drawers.blocked && !session.testMode
    anchors { top: !content.picking; bottom: content.picking; right: !content.centered }
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 0
    implicitWidth: Math.min(content.implicitWidth, screen?.width ?? 404)
    implicitHeight: Math.min(content.implicitHeight, (screen?.height ?? 600) - 32)
    color: "transparent"
    WlrLayershell.keyboardFocus: session.drawers.interactive ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    Panels {
        id: content
        anchors.fill: parent
        availableWidth: popup.screen?.width ?? 1024
        availableHeight: (popup.screen?.height ?? 600) - 32
        session: popup.session
        dataSource: popup.dataSource
        music: popup.music
        notifications: popup.notifications
    }
}
