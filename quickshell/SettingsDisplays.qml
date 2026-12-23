pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "."

FocusScope {
    id: view
    required property var desktop
    property bool compact: false
    implicitHeight: content.implicitHeight + 8
    focus: true

    property var editor: null
    property var status: null
    property var draft: null
    property var transaction: null
    property string selectedKey: ""
    property string destination: ""
    property string pending: ""
    property string message: ""
    property bool failed: false
    property bool connected: false
    property bool discardRequested: false
    property bool deleteArmed: false
    property double now: Date.now()
    readonly property int seconds: Math.max(0, Math.ceil(((transaction?.deadline ?? 0) - now) / 1000))
    readonly property var outputs: (draft ?? editor?.profile)?.outputs ?? []
    readonly property var selected: outputs.find(output => output.key === selectedKey) ?? outputs[0]
    readonly property var selectedDisplay: editor?.displays?.find(output => output.key === selected?.key)
    readonly property var modes: selectedDisplay?.available_modes ?? []
    readonly property var external: outputs.filter(output => editor?.displays?.some(entry => entry.key === output.key && !entry.internal))
    readonly property var internal: outputs.find(output => editor?.displays?.some(entry => entry.key === output.key && entry.internal))
    readonly property var target: external.find(output => output.key === destination) ?? external[0]
    readonly property var profiles: status?.profiles ?? []
    readonly property var eligibleProfiles: profiles.filter(profile => profile.connected_enabled_outputs > 0)
    readonly property var realOutputs: outputs.filter(output => output.enabled && !output.mirror_of)
    readonly property bool dirty: !!draft || !!transaction || !!pending && pending !== "editor" && pending !== "status"
    readonly property bool editable: connected && !pending && !transaction && !status?.daemon?.preview
    readonly property var mirrorOptions: outputs.filter(output => output.key !== selected?.key && output.enabled && !output.mirror_of)
    readonly property var transforms: [qsTr("Normal"), qsTr("90°"), qsTr("180°"), qsTr("270°"),
        qsTr("Invertido"), qsTr("Invertido 90°"), qsTr("Invertido 180°"), qsTr("Invertido 270°")]
    readonly property var projectModes: [
        {name: "mirror", label: qsTr("Duplicar"), symbol: "\ue1ca", detail: qsTr("Duplicar en ambas pantallas")},
        {name: "internal", label: qsTr("Monitor 1"), symbol: "\ue560", detail: qsTr("Solo pantalla interna")},
        {name: "extend", label: qsTr("Extender"), symbol: "\ue546", detail: qsTr("Extender escritorio")},
        {name: "external", label: qsTr("Monitor 2"), symbol: "\ue32e", detail: qsTr("Solo pantalla externa")}
    ]
    property var scaleDetails: null

    function send(action, args = {}) {
        if (!worker.item || pending) return
        pending = action
        worker.item.send(Object.assign({kind: "display", action}, args))
    }

    function refresh() { send("status", {withEditor: true}) }
    function notify(text, error = false) { message = text; failed = error }
    function clearDraft() {
        draft = null
        scaleDetails = null
        deleteArmed = false
    }
    function discard() {
        if (pending === "preview") { discardRequested = true; return }
        if (transaction) { finish("revert"); return }
        if (pending === "edit" || pending === "scale_info") discardRequested = true
        clearDraft()
    }
    function back() {
        if (deleteArmed) { deleteArmed = false; return true }
        if (transaction || pending === "preview") { discard(); return true }
        return false
    }
    function reveal(term) {
        if (/perfil/i.test(term)) profileChoice.forceActiveFocus()
        else if (/escala/i.test(term)) scaleField.forceActiveFocus()
        else if (/modo|resolu|hz/i.test(term)) modeChoice.forceActiveFocus()
        else forceActiveFocus()
    }
    function edit(fields) {
        if (!selected || !editable) return
        send("edit", {profile: draft ?? editor.profile, edit: Object.assign({output_key: selected.key}, fields)})
    }
    function scale(value) {
        if (!selected?.width || !selected?.height || !editable || !Number.isFinite(value)) return
        send("scale_info", {width: selected.width, height: selected.height, scale: value})
    }
    function preview(profile) {
        if (!editable) return
        send("preview", Object.assign({timeoutSeconds: 30, monitorSetHash: editor?.monitor_set_hash ?? ""}, profile))
    }
    function finish(action) {
        if (!transaction || pending) return
        send(action, {transaction: transaction.id, save: action === "commit"})
    }
    function size(output) {
        const portrait = output.transform % 2 === 1
        return Qt.size(Math.max(1, (portrait ? output.height : output.width) / (output.scale || 1)),
            Math.max(1, (portrait ? output.width : output.height) / (output.scale || 1)))
    }
    function moveOutput(output, dx, dy, snap = 0) {
        if (!editable || output.key !== selectedKey || !Number.isFinite(dx) || !Number.isFinite(dy)) return
        edit({x: Math.round(output.x + dx), y: Math.round(output.y + dy), snap_distance: snap})
    }
    function projectionReason(mode) {
        if (mode !== "external" && !internal) return qsTr("No hay pantalla interna.")
        if (mode !== "internal" && !target) return qsTr("Conecta una pantalla externa.")
        if (mode === "mirror" && (!internal.enabled && !internal.width || !target.enabled && !target.width))
            return qsTr("Activa ambas pantallas en Ajustes para duplicar.")
        return ""
    }
    function project(mode) {
        if (!editable || projectionReason(mode)) return
        const profile = JSON.parse(JSON.stringify(editor.profile))
        profile.name = mode === "internal" ? qsTr("Solo pantalla interna")
                     : mode === "external" ? qsTr("Solo pantalla externa")
                     : mode === "mirror" ? qsTr("Duplicar") : qsTr("Extender")
        profile.outputs = profile.outputs.map(output => {
            const primary = output.key === internal?.key
            const secondary = output.key === target?.key
            output.enabled = (primary && mode !== "external") || (secondary && mode !== "internal")
            output.x = secondary && mode === "extend" ? Math.round(size(internal).width) : 0
            output.y = 0
            output.mirror_of = secondary && mode === "mirror" ? internal.key : ""
            return output
        })
        preview({profile})
    }

    Loader {
        id: worker
        sourceComponent: view.desktop?.displayService ?? view.desktop?.pickerService ?? null
        onLoaded: view.refresh()
    }
    Connections {
        target: worker.item
        function onResult(request, data) {
            if (request.kind !== "display" || request.action !== view.pending) return
            view.pending = ""
            if (data?.ok === false || (data === null)) {
                view.notify(data?.error?.message ?? qsTr("No se pudo completar la operación de pantallas."), true)
                if (request.action === "status" || request.action === "editor") view.connected = false
                if (request.action === "preview") view.discardRequested = false
                return
            }
            switch (request.action) {
            case "status": {
                view.connected = !!data?.connected && !data.status?.daemon?.unmanaged
                view.status = data?.status ?? null
                if (!view.connected) {
                    view.clearDraft()
                    view.notify(data?.connected ? qsTr("El servicio de pantallas no gestiona esta sesión.")
                        : qsTr("El servicio de pantallas no está disponible en esta sesión."), true)
                    return
                }
                const changed = view.editor && data.status?.monitor_set_hash !== view.editor.monitor_set_hash
                if (view.transaction && data.status?.daemon?.preview?.transaction_id !== view.transaction.id) {
                    view.transaction = null
                    view.clearDraft()
                    view.notify(qsTr("La prueba de pantallas terminó."))
                    view.send("editor")
                } else if (!view.transaction && (request.withEditor || changed)) {
                    if (changed) {
                        view.clearDraft()
                        view.notify(qsTr("Cambió la conexión de pantallas. Se descartó la edición."))
                    } else if (view.failed) view.notify("")
                    view.send("editor")
                }
                break
            }
            case "editor":
                view.connected = !!data?.connected
                if (!view.connected) {
                    view.clearDraft()
                    view.notify(qsTr("No se pudieron leer las pantallas conectadas."), true)
                    return
                }
                view.editor = data.editor
                if (!view.outputs.some(output => output.key === view.selectedKey))
                    view.selectedKey = view.outputs[0]?.key ?? ""
                break
            case "edit":
                if (!view.discardRequested && data?.profile) {
                    view.draft = data.profile
                    view.notify("")
                }
                view.discardRequested = false
                break
            case "scale_info":
                if (!view.discardRequested && data?.apply) {
                    view.scaleDetails = data
                    view.edit({scale: data.apply})
                }
                view.discardRequested = false
                break
            case "preview": {
                const deadline = Date.parse(data?.deadline)
                if (!data?.id || !Number.isFinite(deadline)) {
                    view.notify(qsTr("El servicio no devolvió una prueba con plazo válido."), true)
                    return
                }
                view.now = Date.now()
                view.transaction = {id: data.id, deadline}
                view.notify("")
                if (view.discardRequested) view.finish("revert")
                else if (view.visible) undoButton.forceActiveFocus()
                view.discardRequested = false
                break
            }
            case "confirm":
            case "commit":
            case "revert":
                view.transaction = null
                view.clearDraft()
                view.notify(request.action === "revert" ? qsTr("Configuración anterior restaurada.")
                    : request.action === "commit" ? qsTr("Perfil guardado.") : qsTr("Configuración conservada para esta sesión."))
                view.refresh()
                break
            default:
                view.deleteArmed = false
                view.notify("")
                view.refresh()
            }
        }
    }
    Timer {
        interval: 250; repeat: true; running: !!view.transaction
        onTriggered: {
            view.now = Date.now()
            if (!view.seconds) view.finish("revert")
        }
    }
    Timer {
        interval: 2000; repeat: true; running: view.visible && view.connected
        onTriggered: view.send("status")
    }

    ScrollView {
        anchors.fill: parent
        contentWidth: availableWidth
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

        ColumnLayout {
            id: content
            width: Math.max(0, parent.width - 8)
            spacing: 10

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: confirmation.implicitHeight + 22
                visible: !!view.transaction
                color: Ink.tile
                border.color: Ink.accent
                ColumnLayout {
                    id: confirmation
                    anchors.fill: parent
                    anchors.margins: 11
                    spacing: 6
                    LabelText {
                        Layout.fillWidth: true
                        text: qsTr("¿Conservar la configuración?")
                        font.family: Ink.bold.name; font.pixelSize: 18
                    }
                    LabelText {
                        Layout.fillWidth: true; wrapMode: Text.Wrap
                        text: qsTr("Se restaurará la anterior en %1 s.").arg(view.seconds)
                        Accessible.role: Accessible.AlertMessage
                    }
                    Tap { id: undoButton; objectName: "displayRevert"; text: qsTr("Revertir"); outlined: true; enabled: !view.pending; onClicked: view.finish("revert") }
                    Tap { objectName: "displayConfirm"; text: qsTr("Conservar en esta sesión"); outlined: true; enabled: view.seconds > 0 && !view.pending; onClicked: view.finish("confirm") }
                    Tap { objectName: "displayCommit"; text: qsTr("Conservar y guardar el perfil"); outlined: true; enabled: view.seconds > 0 && !view.pending; onClicked: view.finish("commit") }
                }
            }

            LabelText {
                Layout.fillWidth: true
                visible: !!view.message || !view.editor || !!view.status?.daemon?.preview && !view.transaction
                text: view.message || (view.status?.daemon?.preview ? qsTr("Hay otra prueba de pantallas en curso.")
                    : view.pending ? qsTr("Consultando pantallas…") : qsTr("El servicio de pantallas no está disponible."))
                wrapMode: Text.Wrap
                color: view.failed ? Ink.alert : Ink.muted
                Accessible.role: Accessible.AlertMessage
            }
            Tap {
                text: qsTr("Actualizar")
                visible: !view.connected && !view.pending && !!worker.item
                outlined: true
                onClicked: view.refresh()
            }
            LabelText {
                Layout.fillWidth: true; visible: !!view.editor && !view.outputs.length
                text: qsTr("No hay pantallas conectadas."); color: Ink.muted
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: view.compact && !!view.editor && !view.transaction
                spacing: 6
                Choice {
                    Layout.fillWidth: true
                    caption: qsTr("Pantalla externa")
                    visible: view.external.length > 1
                    model: view.external.map(output => output.name)
                    currentIndex: view.external.findIndex(output => output.key === view.target?.key)
                    enabled: view.editable
                    onActivated: index => view.destination = view.external[index].key
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 6
                    rowSpacing: 6
                    Repeater {
                        model: view.projectModes
                        delegate: Tap {
                            required property var modelData
                            objectName: "project-" + modelData.name
                            Layout.fillWidth: true
                            outlined: true
                            symbol: modelData.symbol
                            text: modelData.label
                            hint: view.projectionReason(modelData.name) || modelData.detail
                            enabled: view.editable && !view.projectionReason(modelData.name)
                            onClicked: view.project(modelData.name)
                        }
                    }
                }
                LabelText {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    color: Ink.muted
                    readonly property string note: view.projectionReason("extend") || view.projectionReason("internal")
                    visible: !!note
                    text: note
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: !view.compact && view.outputs.length > 0 && !view.transaction
                spacing: 9
                LabelText { text: qsTr("Disposición"); font.family: Ink.bold.name; font.pixelSize: 17 }
                Rectangle {
                    id: map
                    objectName: "displayMap"
                    Layout.fillWidth: true; Layout.preferredHeight: 170
                    color: Ink.tile; border.color: Ink.line
                    clip: true
                    readonly property var screens: view.realOutputs.filter(output => output.width > 0 && output.height > 0)
                    readonly property real leftEdge: Math.min(0, ...screens.map(output => output.x))
                    readonly property real topEdge: Math.min(0, ...screens.map(output => output.y))
                    readonly property real spanX: Math.max(1, ...screens.map(output => output.x + view.size(output).width)) - leftEdge
                    readonly property real spanY: Math.max(1, ...screens.map(output => output.y + view.size(output).height)) - topEdge
                    readonly property real zoom: Math.max(0.001, Math.min((width - 30) / spanX, (height - 30) / spanY))
                    Repeater {
                        model: map.screens
                        delegate: Tap {
                            id: tile
                            required property var modelData
                            objectName: "display-tile-" + modelData.name
                            x: (map.width - map.spanX * map.zoom) / 2 + (modelData.x - map.leftEdge) * map.zoom + (drag.active ? drag.activeTranslation.x : 0)
                            y: (map.height - map.spanY * map.zoom) / 2 + (modelData.y - map.topEdge) * map.zoom + (drag.active ? drag.activeTranslation.y : 0)
                            width: view.size(modelData).width * map.zoom
                            height: view.size(modelData).height * map.zoom
                            z: drag.active ? 1 : 0
                            text: width > 54 ? modelData.name : ""
                            hint: modelData.name
                            compact: true; outlined: true
                            selected: view.selectedKey === modelData.key
                            onClicked: view.selectedKey = modelData.key
                            Keys.onLeftPressed: view.moveOutput(modelData, -24, 0)
                            Keys.onRightPressed: view.moveOutput(modelData, 24, 0)
                            Keys.onUpPressed: view.moveOutput(modelData, 0, -24)
                            Keys.onDownPressed: view.moveOutput(modelData, 0, 24)
                            DragHandler {
                                id: drag
                                target: null
                                enabled: view.editable
                                onActiveChanged: {
                                    if (active) view.selectedKey = tile.modelData.key
                                    else if (activeTranslation.x || activeTranslation.y) view.moveOutput(tile.modelData,
                                        activeTranslation.x / map.zoom, activeTranslation.y / map.zoom,
                                        Math.min(160, Math.round(9 / map.zoom)))
                                }
                            }
                        }
                    }
                }
                LabelText {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: qsTr("Arrastra una pantalla o muévela con las flechas."); color: Ink.muted
                }
                Choice {
                    Layout.fillWidth: true
                    caption: qsTr("Pantalla")
                    model: view.outputs.map(output => output.name + (!output.enabled ? qsTr(" (apagada)") : ""))
                    currentIndex: view.outputs.findIndex(output => output.key === view.selected?.key)
                    onActivated: index => { view.selectedKey = view.outputs[index].key; view.scaleDetails = null }
                }
                RowLayout {
                    Layout.fillWidth: true
                    LabelText {
                        Layout.fillWidth: true
                        text: view.selectedDisplay?.internal ? qsTr("Pantalla interna") : qsTr("Pantalla externa")
                        color: Ink.muted
                    }
                    Tap {
                        objectName: "displayEnabled"
                        text: view.selected?.enabled ? qsTr("Apagar") : qsTr("Encender")
                        hint: view.selected?.enabled && view.realOutputs.length === 1 && !view.selected?.mirror_of
                            ? qsTr("Debe quedar al menos una pantalla activa.") : text
                        outlined: true
                        enabled: view.editable && !!view.selected && (!view.selected.enabled ||
                            !!view.selected.mirror_of || view.realOutputs.length > 1) &&
                            !view.outputs.some(output => output.enabled && output.mirror_of === view.selected.key)
                        onClicked: view.edit({enabled: !view.selected.enabled})
                    }
                }
                Choice {
                    id: modeChoice
                    objectName: "displayMode"
                    Layout.fillWidth: true; caption: qsTr("Resolución y frecuencia")
                    model: view.modes
                    currentIndex: view.modes.indexOf(view.selected?.mode)
                    enabled: view.editable && !!view.selected?.enabled && view.modes.length > 0
                    onActivated: index => { view.scaleDetails = null; view.edit({mode: view.modes[index]}) }
                }
                RowLayout {
                    Layout.fillWidth: true
                    LabelText { Layout.fillWidth: true; text: qsTr("Escala de salida (%)") }
                    TextField {
                        id: scaleField
                        objectName: "displayScale"
                        enabled: view.editable && !!view.selected?.enabled
                        selectByMouse: true
                        implicitWidth: 88; implicitHeight: 34
                        font.family: Ink.mono.name; color: Ink.paper
                        text: String(Number(((view.selected?.scale ?? 1) * 100).toFixed(3)))
                        Accessible.name: qsTr("Escala de salida en porcentaje")
                        validator: DoubleValidator { bottom: 25; top: 400; decimals: 3; notation: DoubleValidator.StandardNotation }
                        background: Rectangle { color: Ink.tile; border.color: scaleField.activeFocus ? Ink.focusColor : Ink.line }
                        onAccepted: view.scale(Number.fromLocaleString(Qt.locale(), text) / 100)
                    }
                    Tap { text: qsTr("Fijar"); outlined: true; compact: true; enabled: scaleField.enabled && scaleField.acceptableInput; onClicked: view.scale(Number.fromLocaleString(Qt.locale(), scaleField.text) / 100) }
                }
                LabelText {
                    Layout.fillWidth: true; visible: view.scaleDetails?.sharp === false
                    text: qsTr("Se usó el valor nítido más cercano (%1 %).").arg(Number(((view.scaleDetails?.apply ?? 1) * 100).toFixed(3)))
                    color: Ink.muted; wrapMode: Text.Wrap
                }
                Choice {
                    Layout.fillWidth: true; caption: qsTr("Orientación"); model: view.transforms
                    currentIndex: view.selected?.transform ?? 0
                    enabled: view.editable && !!view.selected?.enabled
                    onActivated: index => view.edit({transform: index, rotation_auto: false})
                }
                Choice {
                    Layout.fillWidth: true; caption: qsTr("Duplicar pantalla")
                    model: [qsTr("Sin duplicar")].concat(view.mirrorOptions.map(output => output.name))
                    currentIndex: view.mirrorOptions.findIndex(output => output.key === view.selected?.mirror_of) + 1
                    enabled: view.editable && !!view.selected?.enabled &&
                        (!!view.selected?.mirror_of || (view.realOutputs.length > 1 &&
                        !view.outputs.some(output => output.enabled && output.mirror_of === view.selected.key)))
                    onActivated: index => view.edit({mirror_of: index ? view.mirrorOptions[index - 1].key : ""})
                }
                RowLayout {
                    Layout.fillWidth: true
                    Tap { objectName: "displayTry"; text: qsTr("Probar cambios"); selected: !!view.draft; enabled: view.editable && !!view.draft; onClicked: view.preview({profile: view.draft, saveOnCommit: true}) }
                    Tap { text: qsTr("Descartar"); outlined: true; visible: !!view.draft; enabled: !view.pending; onClicked: view.clearDraft() }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: !view.compact && !!view.editor && !view.transaction
                spacing: 8
                LabelText { text: qsTr("Perfiles"); font.family: Ink.bold.name; font.pixelSize: 17 }
                LabelText {
                    Layout.fillWidth: true; color: Ink.muted; wrapMode: Text.Wrap
                    text: view.status?.daemon?.profile_override
                        ? qsTr("Perfil de sesión: %1").arg(view.status.daemon.profile_override)
                        : qsTr("Selección automática de perfil")
                }
                Choice {
                    id: profileChoice
                    objectName: "displayProfiles"
                    Layout.fillWidth: true
                    caption: qsTr("Perfil guardado")
                    model: view.profiles.map(profile => profile.name)
                    currentIndex: view.profiles.length ? 0 : -1
                    enabled: view.profiles.length > 0 && view.editable
                    onActivated: view.deleteArmed = false
                }
                Flow {
                    Layout.fillWidth: true
                    Layout.preferredHeight: childrenRect.height + 3
                    spacing: 7
                    Tap {
                        text: qsTr("Probar perfil"); outlined: true
                        enabled: view.editable && !view.draft && view.eligibleProfiles.some(profile => profile.name === profileChoice.currentText)
                        onClicked: view.preview({profileName: profileChoice.currentText})
                    }
                    Tap {
                        text: view.deleteArmed ? qsTr("Confirmar eliminación") : qsTr("Eliminar perfil"); outlined: true
                        enabled: view.editable && !!profileChoice.currentText
                        onClicked: {
                            if (view.deleteArmed) view.send("delete", {name: profileChoice.currentText})
                            else view.deleteArmed = true
                        }
                    }
                    Tap {
                        text: qsTr("Volver a automático"); outlined: true
                        visible: !!view.status?.daemon?.profile_override
                        enabled: view.editable && !view.draft
                        onClicked: view.send("auto", {enabled: true})
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    TextField {
                        id: profileNameField
                        Layout.fillWidth: true; implicitHeight: 34
                        placeholderText: qsTr("Nombre del nuevo perfil")
                        Accessible.name: placeholderText
                        maximumLength: 128; selectByMouse: true
                        font.family: Ink.regular.name; color: Ink.paper; placeholderTextColor: Ink.muted
                        background: Rectangle { color: Ink.tile; border.color: profileNameField.activeFocus ? Ink.focusColor : Ink.line }
                    }
                    Tap {
                        text: qsTr("Guardar copia"); outlined: true
                        enabled: view.editable && profileNameField.text.trim().length > 0 &&
                            !view.profiles.some(profile => profile.name === profileNameField.text.trim())
                        onClicked: view.send("save", {profile: Object.assign({}, view.draft ?? view.editor.profile,
                            {name: profileNameField.text.trim()})})
                    }
                }
            }
        }
    }

    component Choice: ComboBox {
        id: box
        property string caption
        implicitHeight: 39
        Accessible.name: caption
        font.family: Ink.regular.name
        font.pixelSize: 14
        contentItem: LabelText {
            leftPadding: 10; rightPadding: 30
            elide: Text.ElideRight
            text: box.currentText ? box.caption + "  ·  " + box.currentText : box.caption
        }
        background: Rectangle {
            color: Ink.tile; border.color: box.activeFocus ? Ink.focusColor : Ink.lineControl
            radius: Ink.radiusSharp
            opacity: box.enabled ? 1 : 0.5
        }
        delegate: ItemDelegate {
            id: choiceOpt
            required property var modelData
            required property int index
            width: box.width; height: 34
            background: Rectangle { color: choiceOpt.hovered || choiceOpt.index === box.highlightedIndex ? Ink.tile : Ink.ink }
            contentItem: LabelText { leftPadding: 10; text: box.textRole ? (choiceOpt.modelData?.[box.textRole] ?? String(choiceOpt.modelData)) : String(choiceOpt.modelData); font.family: Ink.regular.name; font.pixelSize: 13 }
        }
    }
}
