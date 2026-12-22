pragma ComponentBehavior: Bound
import QtQuick
import "."
import QtQuick.Controls.Basic

Column {
    id: panel
    required property var desktop
    property string mode: "services"
    readonly property bool atStartup: mode === "autostart"
    property var entries: []
    property bool available: false
    property bool autostartWritable: true
    property string pending: ""
    property string pendingId: ""
    property string error: ""
    readonly property var adapter: worker.item
    spacing: 10

    function send(action: string, entry: var) {
        if (pending || !adapter) return
        pending = action
        pendingId = entry?.id ?? ""
        error = ""
        const request = {kind: "session-services", action}
        if (entry) request.id = entry.id
        if (action === "autostart") request.enabled = !entry.autostart
        adapter.send(request)
    }

    function refresh() { send("list", null) }

    Loader {
        id: worker
        sourceComponent: panel.desktop.pickerService
        onLoaded: panel.refresh()
    }

    Connections {
        target: worker.item
        function onResult(request, data) {
            if (request.kind !== "session-services") return
            panel.pending = ""
            panel.pendingId = ""
            panel.available = !!data?.available
            if (data) {
                panel.entries = data.entries
                panel.autostartWritable = data.autostartWritable ?? true
            }
            panel.error = data ? (data.error ?? "") : qsTr("No se pudo consultar al supervisor. Actualiza para reintentar.")
        }
    }

    Rectangle {
        width: parent.width
        height: intro.implicitHeight + 24
        color: Ink.tile
        radius: Ink.radiusSharp
        Rectangle { anchors.left: parent.left; height: parent.height; width: Ink.selectionBarWidth; color: Ink.accent }
        Column {
            id: intro
            x: 14
            y: 12
            width: parent.width - 28
            spacing: 5
            LabelText {
                text: panel.atStartup ? qsTr("Inicio de MNTG") : qsTr("Auxiliares de MNTG")
                font.family: Ink.bold.name
                font.pixelSize: 17
            }
            LabelText {
                color: Ink.muted
                width: parent.width
                wrapMode: Text.Wrap
                text: panel.atStartup
                    ? qsTr("Las preferencias se aplican la próxima vez que abras el laboratorio.")
                    : qsTr("Inicia o detén auxiliares durante esta sesión del laboratorio.")
            }
        }
    }

    LabelText {
        width: parent.width
        visible: !!panel.error
        text: panel.error
        color: Ink.alert
        wrapMode: Text.Wrap
        Accessible.role: Accessible.AlertMessage
    }

    LabelText {
        width: parent.width
        visible: !panel.entries.length && !panel.error
        text: panel.pending ? qsTr("Consultando auxiliares…") : panel.available
              ? qsTr("Sin auxiliares configurados.") : qsTr("Disponible al iniciar el laboratorio de MNTG.")
        color: Ink.muted
        wrapMode: Text.Wrap
    }

    Repeater {
        model: panel.entries.length
        delegate: Column {
            id: row
            required property int index
            readonly property var entry: panel.entries[index]
            readonly property bool working: panel.pendingId === entry?.id
            width: panel.width
            spacing: 7

            Rectangle { width: parent.width; height: Ink.rowDividerWidth; color: Ink.rowDivider }

            Row {
                width: parent.width
                spacing: 10
                Column {
                    width: Math.max(0, parent.width - operation.width - parent.spacing)
                    spacing: 3
                    LabelText {
                        width: parent.width
                        font.family: Ink.bold.name
                        text: row.entry?.title ?? ""
                        wrapMode: Text.Wrap
                    }
                    LabelText {
                        width: parent.width
                        text: row.entry?.detail ?? ""
                        color: Ink.muted
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }
                    LabelText {
                        width: parent.width
                        text: row.working ? qsTr("Aplicando…")
                              : !row.entry?.installed ? qsTr("No disponible")
                              : panel.atStartup ? (row.entry.autostart ? qsTr("Al iniciar") : qsTr("Inicio manual"))
                              : row.entry.running ? qsTr("En ejecución") : qsTr("Detenido")
                        color: row.entry?.installed && (panel.atStartup ? row.entry.autostart : row.entry.running)
                             ? Ink.accent : Ink.muted
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }
                }
                Item {
                    id: operation
                    width: panel.atStartup ? 52 : 86
                    height: 44
                    Tap {
                        objectName: "service-action-" + (row.entry?.id ?? "")
                        visible: !panel.atStartup
                        width: parent.width
                        outlined: true
                        enabled: panel.available && !!row.entry?.installed && !panel.pending
                        text: row.entry?.running ? qsTr("Detener") : qsTr("Iniciar")
                        hint: qsTr("%1 · %2").arg(text).arg(row.entry?.title ?? "")
                        onClicked: panel.send(row.entry.running ? "stop" : "start", row.entry)
                    }
                    Toggle {
                        id: toggle
                        objectName: "service-autostart-" + (row.entry?.id ?? "")
                        visible: panel.atStartup
                        anchors.centerIn: parent
                        enabled: panel.available && panel.autostartWritable && !!row.entry?.installed && !panel.pending
                        active: !!row.entry?.autostart
                        accessibleName: qsTr("Iniciar con MNTG · %1").arg(row.entry?.title ?? "")
                        onClicked: panel.send("autostart", row.entry)
                    }
                }
            }
        }
    }
}
