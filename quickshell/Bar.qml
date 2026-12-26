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
    property int activeIndex: 0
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
        const idx = ids.indexOf(activeId) - start
        activeIndex = idx >= 0 && idx < count ? idx : 0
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
    InkSurface { id: unifiedBackground; visible: bar.unified; anchors.fill: parent; joinedPanel: true; pattern: "none"; radius: 0; glow: false; canto: false }
    InkSurface { id: leftBackground; visible: !bar.unified; joinedPanel: true; pattern: "none"; radius: 0; glow: false; canto: false; width: Math.ceil(spaces.width)+8; height: parent.height }
    InkSurface { id: rightBackground; visible: !bar.unified; joinedPanel: true; pattern: "none"; radius: 0; glow: false; canto: false; width: Math.ceil(rightGroup.width); height: parent.height; anchors.right: parent.right }
    Item {
        id: spaces
        x: 4; width: spacesRow.width; height: bar.height
        Paper {
            id: wsPill
            visible: workspaceSlots.count > 0
            x: bar.activeIndex * 36
            y: 0; width: 36; height: bar.height
            border.width: 0
            Behavior on x {
                enabled: Ink.motion > 0
                NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 0.7 }
            }
            Rectangle {
                x: 0; y: parent.height - Ink.selectionBarWidth
                width: parent.width; height: Ink.selectionBarWidth
                color: Ink.selection
            }
        }
        Row {
            id: spacesRow
            Repeater {
                model: workspaceSlots
                Tap {
                    required property int workspaceId
                    readonly property bool active: workspaceId === bar.activeId
                    objectName: "workspace-" + workspaceId
                    compact: true; width: 36; showTooltip: false; surfaceJoined: true
                    text: String(workspaceId).padStart(2,"0")
                    hint: qsTr("Espacio ") + text
                    tint: workspaceId === bar.activeId ? Ink.ink : Ink.paper
                    onClicked: bar.dataSource.go(workspaceId)
                }
            }
            Tap { compact: true; showTooltip: false; surfaceJoined: true; symbol: "\ue3d4"; objectName: "overviewButton"; hint: qsTr("Vista general · Super+Tab"); selected: bar.session.page === "overview"; onClicked: bar.session.toggle("overview") }
        }
    }
    Tap {
        id: clockButton
        anchors.horizontalCenter: parent.horizontalCenter
        width: 84; showTooltip: false; surfaceJoined: true
        selected: bar.session.page === "clock"
        InkSurface { z: -1; visible: !bar.unified; anchors.fill: parent; joinedPanel: true; pattern: "none"; radius: 0; glow: false; canto: false }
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
        Tap { id: recordButton; visible: bar.session.recording; compact: true; showTooltip: false; tint: Ink.alert; symbol: "\ue3ee"; hint: qsTr("Detener grabación"); onClicked: bar.session.record()
            // Cifras monoespaciadas y relleno a 5 caracteres: la barra no se mueve al avanzar.
            text: bar.session.recordingElapsed ? "REC " + bar.session.recordingElapsed.padStart(5) : "REC" }
        Row {
            id: status
            readonly property bool controlOpen: bar.session.page === "control"
            readonly property string detail: bar.session.controlDetail ?? ""
            Tap {
                compact: true; showTooltip: false; surfaceJoined: true
                symbol: bar.dataSource.wifiSymbol ?? (bar.dataSource.wifiOn ? "\ue4ea" : "\ue4f2")
                selected: status.controlOpen && status.detail === "Wi-Fi"
                hint: qsTr("Wi-Fi")
                onClicked: bar.session.openControl("Wi-Fi")
            }
            Tap {
                compact: true; showTooltip: false; surfaceJoined: true
                symbol: bar.dataSource.btOn ? "\ue0da" : "\ue0de"
                selected: status.controlOpen && status.detail === "Bluetooth"
                hint: qsTr("Bluetooth")
                onClicked: bar.session.openControl("Bluetooth")
            }
            Tap {
                compact: true; showTooltip: false; surfaceJoined: true
                symbol: bar.dataSource.muted ? "\ue45a" : "\ue44a"
                selected: status.controlOpen && status.detail === "Audio"
                hint: qsTr("Audio")
                onClicked: bar.session.openControl("Audio")
            }
            Tap {
                compact: true; showTooltip: false; surfaceJoined: true
                symbol: bar.dataSource.charging ? "\ue0ba" : "\ue0c2"
                text: bar.dataSource.battery < 0 ? "—" : bar.dataSource.battery + "%"
                selected: status.controlOpen && status.detail === "Batería"
                hint: qsTr("Batería")
                onClicked: bar.session.openControl("Batería")
            }
            Tap {
                compact: true; showTooltip: false; surfaceJoined: true
                symbol: "\ue434"
                selected: status.controlOpen && status.detail === ""
                hint: qsTr("Control")
                onClicked: bar.session.openControl("")
            }
        }
        Tap {
            id: notices
            readonly property int count: bar.session.noticeCount ?? 0
            compact: true; showTooltip: false; surfaceJoined: true
            selected: bar.session.page === "alerts"
            symbol: bar.session.dnd ? "\ue0d4" : "\ue0ce"
            text: count > 99 ? "99+" : count > 0 ? String(count) : ""
            hint: count > 0 ? qsTr("Notificaciones (%1)").arg(count) : qsTr("Notificaciones")
            onClicked: bar.session.toggle("alerts")
        }
        Tap { id: lockButton; compact: true; showTooltip: false; symbol: "\ue308"; hint: qsTr("Bloquear · Super+L"); enabled: bar.session.canLock; onClicked: bar.session.lock() }
    }
}
