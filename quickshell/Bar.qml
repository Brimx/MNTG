pragma ComponentBehavior: Bound
import QtQuick
import "."
Rectangle {
    id: bar
    required property var dataSource
    required property var session
    property bool unified: session?.drawers?.barUnified ?? false
    readonly property alias leftIsland: leftBackground
    readonly property alias clockIsland: clockButton
    readonly property alias rightIsland: rightGroup
    readonly property var islands: unified
        ? [{x: 0, y: 0, width: width, height: height}]
        : [
            {x: leftBackground.x, y: 0, width: leftBackground.width, height: height},
            {x: clockButton.x, y: 0, width: clockButton.width, height: height},
            {x: rightBackground.x, y: 0, width: rightBackground.width, height: height}
        ]
    color: "transparent"
    height: 32
    readonly property int capacity: Math.max(1, Math.floor((width/2 - 86)/36))
    // Hyprland can briefly report no focus between workspace events.
    property int activeId: 0
    readonly property int focusedId: dataSource.workspace
    onFocusedIdChanged: if (focusedId !== 0) activeId = focusedId
    ListModel { id: workspaceSlots }
    function syncWorkspaces() {
        const ids = [1, 2, 3, 4, 5]
        for (const id of dataSource.spaces)
            if (id > 5 && !ids.includes(id)) ids.push(id)
        if (activeId > 5 && !ids.includes(activeId)) ids.push(activeId)
        ids.sort((a, b) => a - b)
        const start = Math.max(0, ids.indexOf(activeId) - capacity + 1)
        const count = Math.min(capacity, ids.length)
        // A new array or numeric Repeater model would recreate every button.
        if (workspaceSlots.count > count)
            workspaceSlots.remove(count, workspaceSlots.count - count)
        for (let i = 0; i < count; ++i) {
            const id = ids[start + i]
            if (i === workspaceSlots.count) workspaceSlots.append({workspaceId: id})
            else if (workspaceSlots.get(i).workspaceId !== id)
                workspaceSlots.setProperty(i, "workspaceId", id)
        }
    }
    Component.onCompleted: {
        activeId = focusedId
        syncWorkspaces()
    }
    onCapacityChanged: Qt.callLater(bar.syncWorkspaces)
    onActiveIdChanged: Qt.callLater(bar.syncWorkspaces)
    Connections {
        target: bar.dataSource
        function onSpacesChanged() { Qt.callLater(bar.syncWorkspaces) }
    }
    InkSurface { id: unifiedBackground; visible: bar.unified; anchors.fill: parent; baseColor: Ink.ink; radius: 0; glow: false; canto: false }
    InkSurface { id: leftBackground; visible: !bar.unified; baseColor: Ink.ink; radius: 0; glow: false; canto: false; width: Math.ceil(spaces.width)+8; height: parent.height }
    InkSurface { id: rightBackground; visible: !bar.unified; baseColor: Ink.ink; radius: 0; glow: false; canto: false; width: Math.ceil(rightGroup.width); height: parent.height; anchors.right: parent.right }
    Row {
        id: spaces; x: 4
        Repeater {
            model: workspaceSlots
            Tap {
                required property int workspaceId
                objectName: "workspace-" + workspaceId
                compact: true; width: 36
                text: String(workspaceId).padStart(2,"0")
                hint: qsTr("Espacio ") + text
                selected: workspaceId === bar.activeId
                onClicked: bar.dataSource.go(workspaceId)
            }
        }
        Tap { compact: true; symbol: "\ue3d4"; objectName: "overviewButton"; hint: qsTr("Vista general · Super+Tab"); selected: bar.session.page === "overview"; onClicked: bar.session.toggle("overview") }
    }
    Tap {
        id: clockButton
        anchors.horizontalCenter: parent.horizontalCenter
        width: 84
        selected: bar.session.page === "clock"
        InkSurface { z: -1; visible: !bar.unified; anchors.fill: parent; baseColor: Ink.ink; radius: 0; glow: false; canto: false }
        compact: true; text: bar.dataSource.clock; font.family: Ink.notch.name
        hint: qsTr("Fecha y actividad")
        onClicked: bar.session.toggle("clock")
    }
    Row {
        id: rightGroup
        anchors.right: parent.right
        TrayStrip {
            model: bar.dataSource.tray?.items ?? []
            platformMenu: bar.dataSource.tray?.menu ?? null
            locked: bar.session.drawers?.locked ?? false
            availableWidth: bar.width - clockButton.x - clockButton.width - 8
                - status.width - notices.width - lockButton.width
                - (recordButton.visible ? recordButton.width : 0)
        }
        Tap { id: recordButton; visible: bar.session.recording; compact: true; text: "REC"; tint: Ink.alert; symbol: "\ue3ee"; hint: qsTr("Detener grabación"); onClicked: bar.session.record() }
        Tap {
            id: status
            compact: true; hint: qsTr("Control"); selected: bar.session.page === "control"
            width: group.width + 20; onClicked: bar.session.toggle("control")
            Row {
                id: group
                anchors.centerIn: parent; spacing: 10
                Repeater {
                    model: [bar.dataSource.wifiOn ? "\ue4ea" : "\ue4f2",bar.dataSource.btOn ? "\ue0da" : "\ue0de",bar.dataSource.muted ? "\ue45a" : "\ue44a",bar.dataSource.charging ? "\ue0ba" : "\ue0c2"]
                    LabelText { required property string modelData; text: modelData; font.family: Ink.icons.name; font.pixelSize: 17; height: 32; color: status.pen }
                }
                LabelText { color: status.pen; text: bar.dataSource.battery < 0 ? "—" : bar.dataSource.battery + "%"; font.family: Ink.mono.name; font.pixelSize: 13; height: 32 }
            }
        }
        Tap {
            id: notices
            readonly property int count: bar.session.noticeCount ?? 0
            compact: true
            selected: bar.session.page === "alerts"
            symbol: bar.session.dnd ? "\ue0d4" : "\ue0ce"
            text: count > 99 ? "99+" : count > 0 ? String(count) : ""
            hint: count > 0 ? qsTr("Notificaciones (%1)").arg(count) : qsTr("Notificaciones")
            onClicked: bar.session.toggle("alerts")
        }
        Tap { id: lockButton; compact: true; symbol: "\ue308"; hint: qsTr("Bloquear · Super+L"); enabled: bar.session.canLock; onClicked: bar.session.lock() }
    }
}
