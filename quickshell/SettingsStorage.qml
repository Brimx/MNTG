pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: root
    required property var desktop
    required property string remembered
    signal selected(string selection)

    property var inventory: null
    property var choice: null
    property var pending: null
    property bool loading: false
    property bool busy: false
    property bool reread: false
    property bool showAll: false
    property bool toolsAvailable: false
    property string monitorProgram: ""
    property string error: ""
    property string readError: ""
    property string notice: ""
    property int serial: 0

    readonly property var service: worker.item
    readonly property var disks: inventory?.disks ?? []
    readonly property var disk: disks.find(d => diskKey(d) === choice?.disk) ?? null
    readonly property var parts: disk?.partitions ?? []
    readonly property var volume: parts.find(p => partKey(p) === choice?.part) ?? null
    readonly property var usage: volume?.usage ?? null
    readonly property var visibleParts: {
        if (showAll || parts.length <= 4) return parts
        const head = parts.slice(0, 3)
        if (volume && !head.includes(volume)) head[2] = volume
        return head
    }

    function diskKey(d) { return d.id || d.path }
    function partKey(p) { return p.id || p.path }

    function bytes(value) {
        if (!Number.isFinite(value) || value < 0) return "—"
        const units = ["B", "KiB", "MiB", "GiB", "TiB"]
        let unit = 0
        while (value >= 1024 && unit < units.length - 1) {
            value /= 1024
            unit++
        }
        return value.toFixed(unit === 0 ? 0 : 1) + " " + units[unit]
    }

    function choose(d, p, readNow) {
        if (d && diskKey(d) !== choice?.disk) showAll = false
        choice = d ? {disk: diskKey(d), part: p ? partKey(p) : ""} : null
        if (choice) selected(JSON.stringify(choice))
        if (readNow) {
            serial++
            loading = false
            refresh()
        }
    }

    function restoreSelection(deviceRead) {
        let wanted = choice
        if (!wanted && remembered) {
            try { wanted = JSON.parse(remembered) } catch (e) {}
        }
        let d = disks.find(item => diskKey(item) === wanted?.disk)
        let p = d?.partitions.find(item => partKey(item) === wanted?.part)
        if (!d || (!p && wanted?.part)) {
            d = disks.find(item => item.partitions.some(part => part.mounts.includes("/"))) ?? disks[0]
            p = d?.partitions.find(item => item.mounts.includes("/"))
        }
        p = p ?? d?.partitions[0]
        const wasRead = deviceRead === p?.path || (!deviceRead && p?.mounts.includes("/"))
        choose(d, p, !!p?.mounts.length && !wasRead)
    }

    function refresh() {
        if (!visible || !service) return
        if (busy || loading) {
            reread = true
            return
        }
        loading = true
        reread = false
        service.send({kind: "storage", action: "status", serial: ++serial, device: volume?.path ?? ""})
    }

    function verb(action) {
        if (action === "eject") return qsTr("Expulsar")
        return action === "mount" ? qsTr("Montar") : qsTr("Desmontar")
    }

    function offer(action, target) {
        if (!target || !disk || busy) return
        pending = {action, device: target.path, id: target.id || target.path,
                   disk_id: diskKey(disk), sequence: disk.sequence ?? null, name: target.label || target.model || target.name}
        confirmation.open()
    }

    function commit() {
        if (!pending || busy || !service) return
        busy = true
        loading = false
        serial++
        error = ""
        notice = qsTr("Operación en curso…")
        service.send(Object.assign({kind: "storage", confirm: true}, pending))
    }

    function syncMonitor() {
        if (service?.watchStorage) service.watchStorage(visible ? monitorProgram : "")
    }

    onMonitorProgramChanged: syncMonitor()

    onVisibleChanged: {
        syncMonitor()
        if (visible) refresh()
        else {
            confirmation.close()
            serial++
            loading = false
        }
    }

    Loader {
        id: worker
        sourceComponent: root.desktop.pickerService
        onLoaded: root.refresh()
    }

    Connections {
        target: worker.item
        ignoreUnknownSignals: true
        function onStorageChanged() { changed.restart() }
        function onResult(request, data) {
            if (request.kind !== "storage") return
            if (request.action !== "status") {
                root.busy = false
                root.error = data?.ok ? "" : (data?.error ?? qsTr("No se pudo completar la operación."))
                root.notice = data?.ok
                    ? (request.action === "eject" ? qsTr("Ya puedes retirar la unidad.")
                       : request.action === "mount" ? qsTr("Volumen montado.") : qsTr("Volumen desmontado."))
                    : ""
                root.refresh()
                return
            }
            if (request.serial !== root.serial || !root.visible) return
            root.loading = false
            root.toolsAvailable = !!data?.available
            root.monitorProgram = data?.monitor ?? ""
            root.inventory = data?.inventory ?? null
            root.readError = root.inventory ? "" : (data?.error ?? qsTr("No se pudo consultar el almacenamiento."))
            if (root.inventory) root.restoreSelection(request.device)
            if (root.reread && !root.loading) root.refresh()
        }
    }

    Timer {
        id: changed
        interval: 250
        onTriggered: root.refresh()
    }
    Timer {
        interval: 30000
        repeat: true
        running: root.visible
        onTriggered: root.refresh()
    }

    ScrollView {
        id: area
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

        Column {
            width: area.availableWidth
            spacing: 14

            Flow {
                width: parent.width
                spacing: 8
                ComboBox {
                    id: diskPicker
                    objectName: "storageDisk"
                    width: Math.min(parent.width, 252)
                    height: 38
                    enabled: count > 0 && !root.busy
                    Accessible.name: qsTr("Disco")
                    model: root.disks.map(d => d.model ? d.model + " (" + d.name + ")" : d.name)
                    currentIndex: root.disks.indexOf(root.disk)
                    contentItem: LabelText {
                        leftPadding: 10; rightPadding: 24
                        text: diskPicker.currentText || qsTr("Discos")
                        font.family: Ink.bold.name
                    }
                    indicator: LabelText { x: parent.width - 20; height: parent.height; text: "⌄" }
                    font.family: Ink.regular.name; font.pixelSize: 14
                    background: Rectangle {
                        color: Ink.tile; radius: Ink.radiusSharp
                        border.color: diskPicker.visualFocus ? Ink.focusColor : Ink.lineControl
                    }
                    delegate: ItemDelegate {
                        id: diskOpt
                        required property var modelData
                        required property int index
                        width: diskPicker.width; height: 34
                        background: Rectangle { color: diskOpt.hovered || diskOpt.index === diskPicker.highlightedIndex ? Ink.tile : Ink.ink }
                        contentItem: LabelText { leftPadding: 10; text: String(diskOpt.modelData); font.family: Ink.regular.name; font.pixelSize: 13 }
                    }
                    onActivated: index => {
                        const d = root.disks[index]
                        root.choose(d, d.partitions.find(p => p.mounts.includes("/")) ?? d.partitions[0], true)
                    }
                }
                LabelText {
                    visible: !!root.disk
                    height: 38
                    text: root.disk ? qsTr("%1 de capacidad").arg(root.bytes(root.disk.size_bytes)) : ""
                    font.family: Ink.bold.name
                }
                Tap {
                    objectName: "storageRefresh"
                    compact: true
                    outlined: true
                    height: 38
                    text: qsTr("Actualizar")
                    enabled: !root.loading && !root.busy
                    onClicked: { root.error = ""; root.notice = ""; root.refresh() }
                }
                Tap {
                    objectName: "storageEject"
                    visible: !!root.disk?.removable && root.toolsAvailable
                    height: 38
                    outlined: true
                    enabled: !!root.disk?.can_eject && !root.busy
                    hint: enabled ? text : qsTr("Desmonta los volúmenes antes de expulsar")
                    text: qsTr("Expulsar unidad")
                    onClicked: root.offer("eject", root.disk)
                }
            }

            LabelText {
                visible: !!text
                width: parent.width
                wrapMode: Text.Wrap
                color: root.error || root.readError ? Ink.alert : Ink.muted
                text: root.error || root.readError || root.notice
                    || (root.loading && !root.inventory ? qsTr("Leyendo discos…") : "")
                    || (root.inventory && !root.disks.length ? qsTr("No hay discos detectados.") : "")
                    || (root.disk && !root.toolsAvailable ? qsTr("Acciones de almacenamiento no disponibles.") : "")
            }

            Column {
                visible: !!root.disk
                width: parent.width
                spacing: 4

                LabelText {
                    width: parent.width
                    height: 26
                    color: Ink.muted
                    text: root.disk ? root.disk.path + (root.disk.removable ? qsTr(" · Extraíble") : "") : ""
                }
                LabelText {
                    width: parent.width
                    text: root.parts.length ? qsTr("Particiones y volúmenes") : qsTr("Sin particiones ni sistemas de archivos")
                    font.family: Ink.bold.name
                }
                Repeater {
                    model: root.visibleParts
                    AbstractButton {
                        id: row
                        required property var modelData
                        width: parent.width
                        height: 48
                        hoverEnabled: true
                        enabled: !root.busy
                        readonly property bool marked: root.choice?.part === root.partKey(modelData)
                        readonly property string name: modelData.label || modelData.name
                        Accessible.name: name
                        background: Rectangle {
                            color: row.marked || row.hovered ? Ink.tile : "transparent"
                            border.color: row.visualFocus ? Ink.focusColor : "transparent"
                            Rectangle {
                                height: parent.height
                                width: row.marked ? Ink.selectionBarWidth : 0
                                color: Ink.accent
                            }
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width; height: 1; color: Ink.line
                            }
                        }
                        contentItem: Item {
                            LabelText {
                                x: 12; y: 4
                                width: parent.width - 130; height: 21
                                text: row.name
                                font.family: row.marked ? Ink.bold.name : Ink.regular.name
                            }
                            LabelText {
                                x: 12; y: 25
                                width: parent.width - 24; height: 18
                                text: [row.modelData.name, row.modelData.fstype,
                                    row.modelData.mounts[0] || qsTr("Sin montar")].filter(Boolean).join(" · ")
                                font.pixelSize: 12
                                color: Ink.muted
                            }
                            LabelText {
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                y: 4; height: 21
                                text: root.bytes(row.modelData.size_bytes)
                                font.family: Ink.mono.name
                            }
                        }
                        onClicked: root.choose(root.disk, modelData, true)
                    }
                }
                Tap {
                    visible: root.parts.length > 4
                    compact: true
                    text: root.showAll ? qsTr("Mostrar menos")
                        : qsTr("Otras particiones (%1)").arg(root.parts.length - root.visibleParts.length)
                    onClicked: root.showAll = !root.showAll
                }
            }

            InkSurface {
                id: detail
                visible: !!root.volume
                width: parent.width
                height: volumeInfo.height + 24
                baseColor: Ink.tile
                border.color: Ink.line
                radius: Ink.radiusSharp

                Column {
                    id: volumeInfo
                    x: 12; y: 12; width: parent.width - 24
                    spacing: 9
                    LabelText {
                        width: parent.width
                        text: root.volume ? qsTr("Uso de %1").arg(root.volume.label || root.volume.name) : ""
                        font.family: Ink.bold.name; font.pixelSize: 17
                    }
                    LabelText {
                        width: parent.width; wrapMode: Text.Wrap
                        text: root.usage
                            ? qsTr("%1 ocupados de %2").arg(root.bytes(root.usage.used_bytes)).arg(root.bytes(root.usage.total_bytes))
                            : root.volume?.mounts.length ? qsTr("Uso no disponible") : qsTr("Sin montar · uso desconocido")
                    }
                    Rectangle {
                        visible: Number.isFinite(root.usage?.percent)
                        width: parent.width; height: 5
                        color: Ink.line
                        Rectangle {
                            width: parent.width * (Math.max(0, Math.min(100, root.usage?.percent ?? 0)) / 100)
                            height: parent.height; color: Ink.accent
                        }
                    }
                    LabelText {
                        visible: !!root.usage
                        width: parent.width; wrapMode: Text.Wrap
                        color: Ink.muted
                        text: root.usage
                            ? qsTr("%1 libres · %2 disponibles para ti").arg(root.bytes(root.usage.free_bytes))
                                .arg(root.bytes(root.usage.available_bytes))
                            : ""
                    }
                    LabelText {
                        visible: !!root.volume?.mounts.length
                        width: parent.width; wrapMode: Text.Wrap
                        color: Ink.muted
                        text: (root.volume?.mounts ?? []).join("  •  ")
                    }
                    Tap {
                        objectName: "storageVolumeAction"
                        visible: !!root.volume && root.toolsAvailable
                        readonly property bool mounted: !!root.volume?.mounts.length
                        outlined: true
                        enabled: !root.busy && !!(mounted ? root.volume?.can_unmount : root.volume?.can_mount)
                        text: root.verb(mounted ? "unmount" : "mount")
                        hint: enabled ? text : (mounted ? qsTr("Punto de montaje protegido") : qsTr("Volumen no montable"))
                        onClicked: root.offer(mounted ? "unmount" : "mount", root.volume)
                    }
                }
            }
        }
    }

    Dialog {
        id: confirmation
        objectName: "storageConfirmation"
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent?.width ?? 360, 400) - 24
        modal: true
        focus: true
        padding: 16
        closePolicy: Popup.CloseOnEscape
        onOpened: cancel.forceActiveFocus(Qt.TabFocusReason)
        onClosed: root.pending = null
        background: Rectangle { color: Ink.tile; border.color: Ink.focusColor; radius: Ink.radiusSharp }
        contentItem: Column {
            spacing: 14
            LabelText {
                width: parent.width
                font.family: Ink.bold.name; font.pixelSize: 17
                wrapMode: Text.Wrap
                text: root.pending ? qsTr("%1 %2").arg(root.verb(root.pending.action)).arg(root.pending.name) : ""
            }
            LabelText {
                width: parent.width
                wrapMode: Text.Wrap
                text: !root.pending ? "" : (root.pending.action === "eject" ? qsTr("Espera la confirmación antes de retirar %1.")
                    : root.pending.action === "unmount" ? qsTr("Cierra los archivos abiertos en %1.")
                    : qsTr("La sesión podrá acceder a los archivos de %1.")).arg(root.pending.device)
            }
            Row {
                spacing: 10
                Tap {
                    id: cancel
                    objectName: "storageCancel"
                    outlined: true
                    text: qsTr("Cancelar")
                    onClicked: confirmation.close()
                }
                Tap {
                    objectName: "storageConfirm"
                    outlined: true
                    text: root.pending ? root.verb(root.pending.action) : ""
                    onClicked: {
                        root.commit()
                        confirmation.close()
                    }
                }
            }
        }
    }
}
