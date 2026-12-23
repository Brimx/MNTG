pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: pane
    required property string section
    required property Component serviceFactory
    property string initialKey: ""
    property string initialName: ""
    signal closed()

    readonly property bool bluetooth: section === "bluetooth"
    property var snapshot: null
    property var pending: null
    property string error: ""
    property string notice: ""
    property string selectedKey: ""
    property string confirmation: ""
    property var details: null
    property bool autoconnectDraft: false
    property string aliasMode: ""
    readonly property var entries: (bluetooth ? snapshot?.devices : snapshot?.profiles) ?? []
    readonly property var selected: entries.find(entry => (bluetooth ? entry.mac : entry.uuid) === selectedKey) ?? null
    readonly property var adapter: snapshot?.adapter ?? null
    readonly property var groups: [
        {title: qsTr("Redes Wi-Fi guardadas"), empty: qsTr("No hay redes guardadas."), profiles: entries.filter(entry => entry.wireless)},
        {title: qsTr("Ethernet"), empty: qsTr("No hay perfiles Ethernet."), profiles: entries.filter(entry => ["ethernet","802-3-ethernet"].includes(entry.type)), interfaces: snapshot?.ethernet ?? []},
        {title: qsTr("VPN"), empty: qsTr("No hay perfiles VPN."), profiles: entries.filter(entry => ["vpn","wireguard"].includes(entry.type))}
    ]

    function request(action, fields = {}) {
        if (pending) return
        error = ""
        if (action !== "status") notice = ""
        if (!service.item) {
            error = qsTr("El servicio de conectividad no está disponible.")
            return
        }
        const req = Object.assign({kind:"connectivity", section:section, action:action, id:selectedKey}, fields)
        pending = req
        service.item.send(req)
    }

    function receive(req, data) {
        if (!pending || req.kind !== "connectivity" || req.section !== section ||
                req.action !== pending.action || req.id !== pending.id) return
        pending = null
        if (!data?.ok) {
            error = data?.error || qsTr("No se pudo consultar el servicio de conectividad.")
            return
        }
        if (req.action === "status") {
            snapshot = data.state
            if (!selected && selectedKey) selectedKey = ""
            if (bluetooth && (initialKey || initialName)) {
                const pathMatch = initialKey.match(/dev_([0-9A-F_]{17})$/i)
                const mac = pathMatch ? pathMatch[1].replace(/_/g, ":").toUpperCase() : initialKey.toUpperCase()
                const names = entries.filter(entry => [entry.name, entry.alias].includes(initialName))
                const match = entries.find(entry => entry.mac === mac) ?? (names.length === 1 ? names[0] : null)
                if (match) choose(match.mac)
                initialKey = ""
                initialName = ""
            }
        } else if (req.action === "details") {
            details = data.details
            autoconnectDraft = pane.selected?.autoconnect ?? false
            editor.forceActiveFocus()
        } else {
            if (req.action === "forget") selectedKey = ""
            details = null
            aliasMode = ""
            notice = qsTr("Cambios aplicados.")
            request("status")
        }
    }

    function choose(key) {
        selectedKey = key
        error = ""
        notice = ""
        scroller.contentItem.contentY = 0
        backButton.forceActiveFocus()
    }

    function back() {
        if (confirmation) confirmation = ""
        else if (details) details = null
        else if (aliasMode) aliasMode = ""
        else if (selectedKey) choose("")
        else return false
        return true
    }

    function stateLabel(entry) {
        if (bluetooth) {
            if (entry.blocked) return qsTr("Bloqueado")
            if (entry.connected) return qsTr("Conectado")
            return entry.paired ? qsTr("Emparejado") : qsTr("Sin emparejar")
        }
        if (!entry.active) return qsTr("Desconectado")
        return entry.device ? qsTr("Conectado en %1").arg(entry.device) : qsTr("Conectado")
    }

    function ethernetLabel(state) {
        const labels = {"connected":qsTr("Conectado"), "connected (externally)":qsTr("Conectado externamente"),
            "connecting":qsTr("Conectando"), "disconnected":qsTr("Desconectado"),
            "unavailable":qsTr("No disponible"), "unmanaged":qsTr("Sin gestionar")}
        return labels[state] ?? state
    }

    Loader {
        id: service
        sourceComponent: pane.serviceFactory
        onLoaded: initialStatus.restart()
    }

    Connections {
        target: service.item
        ignoreUnknownSignals: true
        function onResult(request, data) { pane.receive(request, data) }
    }

    Timer { id: initialStatus; interval: 0; onTriggered: pane.request("status") }

    component Heading: LabelText {
        width: parent?.width ?? 0
        font.family: Ink.bold.name
        font.pixelSize: 16
        wrapMode: Text.Wrap
    }

    component Detail: LabelText {
        width: parent?.width ?? 0
        color: Ink.muted
        wrapMode: Text.Wrap
    }

    component Field: TextField {
        width: parent?.width ?? 0
        height: 36
        color: Ink.paper
        placeholderTextColor: Ink.muted
        background: Rectangle { color: Ink.ink; border.color: parent.activeFocus ? Ink.stock : Ink.line }
    }

    component Entry: Tap {
        id: row
        required property var entry
        readonly property string name: entry.alias || entry.name || entry.mac || ""
        objectName: "connectivity-entry-" + (pane.bluetooth ? entry.mac : entry.uuid)
        width: parent?.width ?? 0
        height: 48
        outlined: true
        enabled: !pane.pending
        hint: name + ", " + pane.stateLabel(entry)
        leftPadding: 10
        rightPadding: 10
        topPadding: 7
        contentItem: Column {
            LabelText { width: parent.width; text: row.name; textFormat: Text.PlainText; color: row.pen }
            LabelText { width: parent.width; font.pixelSize: 12; text: pane.stateLabel(row.entry); textFormat: Text.PlainText; color: row.light ? Ink.ink : Ink.muted }
        }
        onClicked: pane.choose(pane.bluetooth ? entry.mac : entry.uuid)
    }

    Row {
        id: toolbar
        width: parent?.width ?? 0
        spacing: 6
        Tap {
            id: backButton
            objectName: "connectivityBack"
            width: parent.width - refresh.width - parent.spacing
            onClicked: if (!pane.back()) pane.closed()
            text: pane.confirmation || pane.details || pane.aliasMode ? qsTr("‹  Cancelar")
                : pane.selected ? qsTr("‹  Volver a la lista")
                : pane.bluetooth ? qsTr("‹  Volver a Bluetooth") : qsTr("‹  Volver a Wi-Fi")
        }
        Tap {
            id: refresh
            text: qsTr("Actualizar")
            enabled: !pane.pending && !pane.details && !pane.aliasMode && !pane.confirmation
            onClicked: pane.request("status")
        }
    }

    ScrollView {
        id: scroller
        anchors.top: toolbar.bottom
        anchors.topMargin: 8
        anchors.bottom: parent.bottom
        width: parent?.width ?? 0
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        Column {
            width: scroller.availableWidth
            spacing: 10
            Detail { visible: !!pane.pending; text: pane.pending?.action === "status" ? qsTr("Consultando estado…") : qsTr("Ejecutando operación…") }
            Detail { objectName: "connectivityError"; visible: !!pane.error; text: pane.error; textFormat: Text.PlainText }
            Detail { visible: !!pane.notice && !pane.error; text: pane.notice }

            Column {
                width: parent?.width ?? 0
                spacing: 12
                visible: !pane.bluetooth && !!pane.snapshot && !pane.selected
                Repeater {
                    model: pane.bluetooth ? [] : pane.groups
                    Column {
                        required property var modelData
                        width: parent?.width ?? 0
                        spacing: 4
                        Heading { text: parent.modelData.title }
                        Repeater {
                            model: parent.modelData.interfaces ?? []
                            Detail {
                                required property var modelData
                                text: qsTr("%1 · %2").arg(modelData.device).arg(pane.ethernetLabel(modelData.state))
                                textFormat: Text.PlainText
                            }
                        }
                        Detail { visible: parent.modelData.interfaces?.length === 0; text: qsTr("No se detectó una interfaz Ethernet.") }
                        Detail { visible: !parent.modelData.profiles.length; text: parent.modelData.empty }
                        Repeater {
                            model: parent.modelData.profiles
                            Entry { required property var modelData; entry: modelData }
                        }
                    }
                }
            }

            Column {
                width: parent?.width ?? 0
                spacing: 6
                visible: pane.bluetooth && !!pane.snapshot && !pane.selected
                Heading { text: qsTr("Adaptador Bluetooth") }
                Detail {
                    textFormat: Text.PlainText
                    text: !pane.adapter?.mac ? qsTr("No se detectó un adaptador Bluetooth.")
                        : qsTr("%1 · %2").arg(pane.adapter.alias || pane.adapter.name || pane.adapter.mac).arg(
                            pane.adapter.powered ? qsTr("Activado") : qsTr("Desactivado"))
                }
                Tap {
                    visible: !!pane.adapter?.mac && !pane.aliasMode
                    enabled: !pane.pending
                    text: qsTr("Cambiar nombre del adaptador")
                    outlined: true
                    onClicked: pane.aliasMode = "adapter-alias"
                }
                Heading { text: qsTr("Dispositivos") }
                Detail { visible: !pane.entries.length; text: qsTr("No hay dispositivos. Usa Buscar en Bluetooth para detectar equipos cercanos.") }
                Repeater { model: pane.bluetooth ? pane.entries : []; Entry { required property var modelData; entry: modelData } }
            }

            Column {
                width: parent?.width ?? 0
                spacing: 6
                visible: !!pane.selected

                Heading { text: pane.selected?.alias || pane.selected?.name || ""; textFormat: Text.PlainText }
                Detail { text: pane.selected ? pane.stateLabel(pane.selected) : ""; textFormat: Text.PlainText }
                Detail {
                    visible: pane.bluetooth
                    text: pane.selected ? qsTr("%1 · %2").arg(pane.selected.mac).arg(
                        pane.selected.trusted ? qsTr("De confianza") : qsTr("Sin confianza")) : ""
                }

                Flow {
                    width: parent?.width ?? 0
                    spacing: 6
                    visible: !pane.details && !pane.confirmation && !pane.aliasMode
                    enabled: !pane.pending
                    Tap {
                        objectName: "connectivityToggle"
                        visible: !pane.bluetooth || (!!pane.selected?.paired && !pane.selected?.blocked)
                        text: (pane.bluetooth ? pane.selected?.connected : pane.selected?.active) ? qsTr("Desconectar") : qsTr("Conectar")
                        outlined: true
                        onClicked: pane.request((pane.bluetooth ? pane.selected.connected : pane.selected.active) ? "disconnect" : "connect")
                    }
                    Tap {
                        objectName: "connectivityEdit"
                        visible: !pane.bluetooth
                        text: qsTr("Editar perfil")
                        outlined: true
                        onClicked: pane.request("details")
                    }
                    Tap {
                        visible: pane.bluetooth && !pane.selected?.paired && !pane.selected?.blocked
                        text: qsTr("Emparejar")
                        outlined: true
                        onClicked: pane.request("pair")
                    }
                    Tap {
                        visible: pane.bluetooth && !pane.selected?.blocked
                        text: pane.selected?.trusted ? qsTr("Retirar confianza") : qsTr("Confiar")
                        outlined: true
                        onClicked: pane.request(pane.selected.trusted ? "untrust" : "trust")
                    }
                    Tap {
                        visible: pane.bluetooth
                        text: qsTr("Cambiar alias")
                        outlined: true
                        onClicked: pane.aliasMode = "alias"
                    }
                    Tap {
                        visible: pane.bluetooth
                        text: pane.selected?.blocked ? qsTr("Desbloquear") : qsTr("Bloquear")
                        outlined: true
                        onClicked: if (pane.selected.blocked) pane.request("unblock"); else pane.confirmation = "block"
                    }
                    Tap {
                        objectName: "connectivityForget"
                        text: pane.bluetooth ? qsTr("Olvidar dispositivo") : qsTr("Eliminar perfil")
                        outlined: true
                        onClicked: pane.confirmation = "forget"
                    }
                }
            }

            Column {
                id: editor
                width: parent?.width ?? 0
                spacing: 5
                visible: !!pane.details
                enabled: !pane.pending
                property var methods: ["auto", "manual", "disabled", "link-local", "shared"]

                Toggle {
                    id: autoconnect
                    objectName: "connectivityAutoconnect"
                    text: qsTr("Conectar automáticamente")
                    active: pane.autoconnectDraft
                    onClicked: pane.autoconnectDraft = !pane.autoconnectDraft
                }
                Detail { text: qsTr("Método IPv4") }
                ComboBox {
                    id: method
                    width: parent?.width ?? 0
                    font.family: Ink.regular.name; font.pixelSize: 14
                    Accessible.name: qsTr("Método IPv4")
                    model: [qsTr("Automático"), qsTr("Manual"), qsTr("Desactivado"), qsTr("Solo enlace local"), qsTr("Compartido")]
                    currentIndex: editor.methods.indexOf(pane.details?.ipv4_method)
                    contentItem: LabelText { leftPadding: 10; rightPadding: 24; text: method.displayText }
                    background: Rectangle { color: Ink.tile; radius: Ink.radiusSharp; border.color: method.activeFocus ? Ink.focusColor : Ink.lineControl }
                    delegate: ItemDelegate {
                        id: mOpt
                        required property var modelData
                        required property int index
                        width: method.width; height: 34
                        background: Rectangle { color: mOpt.hovered || mOpt.index === method.highlightedIndex ? Ink.tile : Ink.ink }
                        contentItem: LabelText { leftPadding: 10; text: String(mOpt.modelData); font.family: Ink.regular.name; font.pixelSize: 13 }
                    }
                }
                Detail { text: qsTr("Direcciones IPv4 con prefijo, separadas por comas") }
                Field {
                    id: addresses
                    Accessible.name: qsTr("Direcciones IPv4 con prefijo")
                    placeholderText: "192.0.2.10/24"
                    text: pane.details?.ipv4_addresses ?? ""
                }
                Detail { text: qsTr("Puerta de enlace IPv4") }
                Field {
                    id: gateway
                    Accessible.name: qsTr("Puerta de enlace IPv4")
                    text: pane.details?.ipv4_gateway ?? ""
                }
                Detail { text: qsTr("Servidores DNS IPv4, separados por comas") }
                Field {
                    id: dns
                    Accessible.name: qsTr("Servidores DNS IPv4")
                    text: pane.details?.ipv4_dns ?? ""
                }
                Tap {
                    objectName: "connectivitySave"
                    text: qsTr("Guardar cambios")
                    outlined: true
                    enabled: method.currentIndex >= 0
                    onClicked: pane.request("save", {changes:{
                        autoconnect:pane.autoconnectDraft, ipv4_method:editor.methods[method.currentIndex],
                        ipv4_addresses:addresses.text.trim(), ipv4_gateway:gateway.text.trim(), ipv4_dns:dns.text.trim()
                    }})
                }
            }

            Column {
                width: parent?.width ?? 0
                spacing: 5
                visible: !!pane.aliasMode
                enabled: !pane.pending
                Detail { text: pane.aliasMode === "alias" ? qsTr("Alias del dispositivo") : qsTr("Nombre del adaptador") }
                Field {
                    id: alias
                    Accessible.name: qsTr("Alias")
                    text: pane.aliasMode === "alias" ? pane.selected?.alias ?? "" : pane.adapter?.alias || pane.adapter?.name || ""
                }
                Tap {
                    text: qsTr("Guardar nombre")
                    outlined: true
                    enabled: !!alias.text.trim() || pane.aliasMode === "alias"
                    onClicked: pane.request(pane.aliasMode, {alias:alias.text.trim()})
                }
            }

            Column {
                width: parent?.width ?? 0
                spacing: 6
                visible: !!pane.confirmation
                enabled: !pane.pending
                Detail {
                    text: pane.confirmation === "block" ? qsTr("El dispositivo no podrá conectarse hasta que lo desbloquees.")
                        : pane.bluetooth ? qsTr("Tendrás que emparejar el dispositivo de nuevo.")
                        : qsTr("Se eliminará la configuración guardada de este perfil.")
                }
                Row {
                    spacing: 6
                    Tap { text: qsTr("Cancelar"); outlined: true; onClicked: pane.confirmation = "" }
                    Tap {
                        objectName: "connectivityConfirm"
                        text: pane.confirmation === "block" ? qsTr("Bloquear") : pane.bluetooth ? qsTr("Olvidar dispositivo") : qsTr("Eliminar perfil")
                        outlined: true
                        onClicked: {
                            const action = pane.confirmation
                            pane.confirmation = ""
                            pane.request(action, {confirm:true})
                        }
                    }
                }
            }
        }
    }
}
