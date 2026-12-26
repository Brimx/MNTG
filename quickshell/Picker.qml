pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: root
    objectName: "picker"
    required property string kind
    required property Component service
    signal dismiss()
    readonly property bool emoji: kind === "emoji"
    readonly property bool showPreview: emoji ? Ink.emojiPreview : Ink.clipboardPreview
    onShowPreviewChanged: {
        preview.stop()
        detail = {}
        if (showPreview && selected && !emoji) preview.restart()
    }
    readonly property var backend: transport.item
    readonly property var selected: items[grid.currentIndex] ?? null
    property var items: []
    property var sections: []
    property string section: "all"
    property int total: 0
    property int limit: 300
    property int serial: 0
    // Entradas marcadas para eliminar juntas.
    property var marks: []
    readonly property var doomed: marks.length ? marks : selected ? [selected.id] : []
    function mark(id, on = !marks.includes(id)) {
        if (emoji || pending || id === undefined) return
        marks = marks.filter(other => other !== id).concat(on ? [id] : [])
    }
    function moveTo(index) {
        grid.currentIndex = Math.min(grid.count - 1, Math.max(0, index))
        grid.positionViewAtIndex(grid.currentIndex, GridView.Contain)
    }
    function stepSection(delta) {
        const at = sections.findIndex(s => s.id === section)
        choose(sections[(at + delta + sections.length) % sections.length].id)
    }
    property bool recording: true
    property int maxRows: 150
    property bool pending: false
    property bool committing: false
    property string dialog: ""
    property string error: ""
    property var detail: ({})
    property bool ready: false
    focus: true

    function focusSearch() {
        filter.forceActiveFocus()
    }
    function marked(text, positions) {
        const hits = new Set(positions ?? [])
        return ((text ?? "").match(/[\uD800-\uDBFF][\uDC00-\uDFFF]|[\s\S]/g) ?? []).map((c,i) => {
            const safe = c === "&" ? "&amp;" : c === "<" ? "&lt;" : c === ">" ? "&gt;" : c
            return hits.has(i) ? '<b><font color="#98c0ff">' + safe + '</font></b>' : safe
        }).join("")
    }
    function ask(action, values = {}) {
        if (!backend || committing) return
        error = ""
        committing = action !== "list" && action !== "preview"
        backend.send(Object.assign({kind, action, serial: ++serial}, values))
    }
    function reload(reset = true) {
        if (!ready || committing || !["clipboard", "emoji"].includes(kind)) return
        ++serial
        debounce.stop()
        preview.stop()
        if (reset) { limit = 300; items = []; total = 0; detail = {}; marks = [] }
        pending = true
        ask("list", {section, query: filter.text, limit})
    }
    function choose(id) {
        if (committing) return
        section = id
        reload()
        filter.forceActiveFocus()
    }
    function start() {
        ++serial
        committing = pending = false
        dialog = error = filter.text = ""
        sections = []
        section = "all"
        reload()
        filter.forceActiveFocus()
    }
    function copySelected() {
        if (!selected || pending || dialog) return
        ask("copy", emoji ? {char:selected.c} : {id:selected.id})
    }
    function editSelected() {
        if (!selected?.image || emoji || pending || dialog) return
        ask("edit", {id:selected.id})
    }
    function back() {
        if (committing) return
        if (dialog) { dialog = ""; filter.forceActiveFocus() }
        else if (marks.length) marks = []
        else if (filter.text) { filter.clear(); reload() }
        else dismiss()
    }
    function showDialog(name) {
        if (committing || pending) return
        editLimit.text = String(maxRows)
        editCapture.checked = recording
        dialog = name
        // Eliminar lo elegido se confirma con otro Enter; vaciar todo exige ir al botón.
        ;(name === "delete" ? confirmButton : cancel).forceActiveFocus(Qt.TabFocusReason)
    }
    function respond(req, data) {
        if (req.serial !== serial || req.kind !== kind) return
        committing = pending = false
        if (!data) {
            error = req.action === "preview" ? qsTr("Vista previa no disponible") : qsTr("No se pudo completar la operación")
            dialog = ""
            filter.forceActiveFocus()
            return
        }
        if (req.action === "list") {
            const index = grid.currentIndex
            sections = data.sections
            items = data.items
            total = data.total ?? items.length
            recording = data.enabled ?? true
            maxRows = data.maxRows ?? 150
            grid.currentIndex = items.length ? Math.max(0, Math.min(index, items.length - 1)) : -1
            if (req.limit > 300 && index >= 0) grid.positionViewAtIndex(index, GridView.Contain)
            tabs.currentIndex = sections.findIndex(s => s.id === section)
            tabs.positionViewAtIndex(tabs.currentIndex, ListView.Contain)
        } else if (req.action === "preview") {
            if (showPreview && selected?.id === req.id) detail = data
        } else if (["copy", "open", "edit"].includes(req.action)) dismiss()
        else { dialog = ""; reload(); filter.forceActiveFocus() }
    }
    Component.onCompleted: { ready = true; start() }
    onKindChanged: if (ready) start()
    onSelectedChanged: {
        detail = {}
        preview.stop()
        if (selected && !emoji && showPreview) preview.restart()
    }
    Loader { id: transport; sourceComponent: root.service }
    Connections {
        target: root.backend
        function onResult(request, data) { root.respond(request, data) }
    }
    Timer { id: debounce; interval: 125; onTriggered: root.reload() }
    Timer {
        id: preview; interval: 110
        onTriggered: if (root.showPreview && root.selected && !root.pending && !root.dialog && !root.emoji)
            root.ask("preview", {id: root.selected.id})
    }
    Keys.onEscapePressed: root.back()

    InkSurface { anchors.fill: parent; joinedPanel: true; fadeTop: false; pattern: "seigaiha"; textureIntensity: 0.28; canto: false }
    Paper {
        width: parent.width; height: 52
        LabelText {
            x: 18; height: parent.height; color: Ink.ink; font.family: Ink.notch.name; font.pixelSize: 23
            text: root.emoji ? qsTr("Emojis y símbolos") : qsTr("Portapapeles")
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 12
            LabelText {
                height: 32; color: Ink.ink; font.family: Ink.mono.name; font.pixelSize: 12
                text: !root.emoji && !root.recording ? qsTr("Captura pausada") : root.marks.length ? qsTr("%1 marcadas").arg(root.marks.length) : root.total + qsTr(" resultados")
            }
            Tap {
                objectName: "togglePreview"
                compact: true; tint: Ink.ink; selected: root.showPreview
                text: root.showPreview ? qsTr("Ocultar vista previa") : qsTr("Ver vista previa")
                Accessible.checkable: true
                Accessible.checked: root.showPreview
                onClicked: {
                    if (root.emoji) Ink.emojiPreview = !Ink.emojiPreview
                    else Ink.clipboardPreview = !Ink.clipboardPreview
                    filter.forceActiveFocus()
                }
            }
            Tap {
                objectName: "preferences"; visible: !root.emoji; compact: true; tint: Ink.ink
                symbol: "\ue272"; hint: qsTr("Preferencias de historial")
                onClicked: root.showDialog("settings")
            }
            Tap { compact: true; tint: Ink.ink; symbol: "\ue4f6"; hint: qsTr("Cerrar"); onClicked: root.dismiss() }
        }
    }
    Item {
        id: body
        anchors.fill: parent; anchors.margins: 16; anchors.topMargin: 64
        enabled: !root.dialog && !root.committing
        ListView {
            id: tabs
            height: 34; width: parent.width - (moreTabs.visible ? 42 : 0)
            orientation: ListView.Horizontal; clip: true; spacing: 5
            model: root.sections
            delegate: Tap {
                required property var modelData
                objectName: "tab-" + modelData.id
                compact: true; outlined: true; selected: root.section === modelData.id
                text: modelData.name; hint: text + " · " + modelData.count
                onClicked: root.choose(modelData.id)
            }
        }
        Tap {
            id: moreTabs; anchors.right: parent.right; visible: tabs.contentWidth > body.width
            compact: true; outlined: true; text: "›"; hint: qsTr("Siguiente categoría")
            onClicked: root.choose(root.sections[(tabs.currentIndex + 1) % root.sections.length].id)
        }
        GridView {
            id: grid
            objectName: "results"
            anchors { top: tabs.bottom; bottom: search.top; left: parent.left; right: side.left; topMargin: 10; bottomMargin: 12; rightMargin: root.showPreview ? 12 : 0 }
            clip: true
            property int columns: root.emoji ? Math.max(1, Math.floor(width / 48)) : 1
            cellWidth: width / columns
            cellHeight: root.emoji ? Math.floor(height / Math.max(1, Math.floor(height / 47))) : 54
            model: root.items
            enabled: !root.pending
            ScrollBar.vertical: ScrollBar { }
            delegate: Rectangle {
                id: cell
                required property var modelData
                required property int index
                readonly property bool active: index === grid.currentIndex
                readonly property bool marked: root.marks.includes(modelData.id)
                width: grid.cellWidth - 4; height: grid.cellHeight - 4
                color: active ? "#253650" : hover.hovered ? Ink.tile : Ink.panel
                border.color: active ? Ink.accent : Ink.line
                Behavior on color { ColorAnimation { duration: Ink.motion } }
                Rectangle {
                    visible: cell.marked
                    width: Ink.selectionBarWidth; height: parent.height; color: Ink.alert
                }
                Accessible.role: Accessible.ListItem
                Accessible.name: modelData.label ?? modelData.title ?? ""
                Accessible.selected: active
                HoverHandler { id: hover }
                LabelText {
                    visible: root.emoji; anchors.centerIn: parent; text: cell.modelData.c ?? ""
                    font.family: cell.modelData.font || Ink.regular.name; font.pixelSize: 25
                }
                LabelText {
                    visible: !root.emoji; x: 12; y: 5; height: 17; color: cell.marked ? Ink.alert : cell.active ? Ink.accent : Ink.muted
                    font.family: Ink.mono.name; font.pixelSize: 11; text: (cell.modelData.title ?? "") + (cell.marked ? qsTr("  ·  marcada") : "")
                }
                LabelText {
                    visible: !root.emoji; x: 12; y: 22; height: 22; width: parent.width - 24
                    textFormat: Text.StyledText
                    text: root.marked(cell.modelData.preview, cell.modelData.positions)
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => {
                        if (mouse.modifiers & Qt.ControlModifier) root.mark(cell.modelData.id)
                        grid.currentIndex = cell.index
                        filter.forceActiveFocus()
                    }
                    onDoubleClicked: root.copySelected()
                }
            }
            LabelText {
                anchors.centerIn: parent; visible: !grid.count; color: Ink.muted
                text: root.pending ? qsTr("Buscando…") : root.error ? qsTr("Sin datos") : qsTr("Sin resultados")
            }
        }
        Rectangle {
            id: side
            anchors { top: grid.top; bottom: grid.bottom; right: parent.right }
            visible: width > 0
            width: root.showPreview ? Math.min(254, parent.width * .39) : 0
            opacity: root.showPreview ? 1 : 0
            clip: true
            color: Ink.ink; border.color: Ink.line
            Behavior on width { enabled: Ink.motion > 0; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on opacity { enabled: Ink.motion > 0; NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
            LabelText {
                x: 14; y: 12; width: parent.width - 28; font.family: Ink.mono.name; font.pixelSize: 12
                color: Ink.muted; text: root.selected?.detail ?? qsTr("Vista previa")
            }
            LabelText {
                visible: root.emoji; width: parent.width; y: 36; height: parent.height * .4
                horizontalAlignment: Text.AlignHCenter; font.pixelSize: Math.min(74,height * .74)
                font.family: root.selected?.font || Ink.regular.name; text: root.selected?.c ?? ""
            }
            Image {
                anchors.fill: parent; anchors.margins: 14; anchors.topMargin: 38; anchors.bottomMargin: 58
                cache: false; asynchronous: true; sourceSize: Qt.size(420,420); fillMode: Image.PreserveAspectFit
                source: root.detail.image ?? ""
            }
            Flickable {
                id: scroll
                x: 14; width: parent.width - 28; y: root.emoji ? 40 + parent.height * .4 : 38
                height: Math.max(0, parent.height - y - 56); contentHeight: full.implicitHeight; clip: true
                ScrollBar.vertical: ScrollBar {}
                LabelText {
                    id: full; width: scroll.width - 4; wrapMode: Text.Wrap; elide: Text.ElideNone
                    textFormat: root.emoji ? Text.StyledText : Text.PlainText
                    text: root.emoji ? root.marked(root.selected?.searchText ?? root.selected?.label, root.selected?.positions) :
                        root.detail.image ? "" : root.detail.text ?? root.selected?.preview ?? ""
                    onTextChanged: scroll.contentY = 0
                }
            }
            Row {
                id: actions
                parent: root.showPreview ? side : body
                anchors.bottom: parent.bottom
                anchors.bottomMargin: root.showPreview ? 10 : 5
                anchors.horizontalCenter: root.showPreview ? parent.horizontalCenter : undefined
                anchors.right: root.showPreview ? undefined : parent.right
                spacing: 6
                Tap {
                    visible: !!root.selected?.openable; enabled: !root.pending; compact: true; outlined: true
                    text: qsTr("Abrir"); onClicked: root.ask("open", {id:root.selected.id})
                }
                Tap {
                    objectName: "edit"; visible: !root.emoji && !!root.selected?.image
                    enabled: !root.pending; compact: true; outlined: true
                    text: qsTr("Editar"); hint: qsTr("Editar imagen · Ctrl+E"); onClicked: root.editSelected()
                }
                Tap {
                    objectName: "delete"; visible: !root.emoji && !!root.selected
                    compact: true; outlined: true; hint: qsTr("Supr · Mayús+↑↓ o Ctrl+clic para marcar varias")
                    text: root.marks.length ? qsTr("Eliminar (%1)").arg(root.marks.length) : qsTr("Eliminar"); onClicked: root.showDialog("delete")
                }
                Tap {
                    objectName: "more"; visible: root.emoji && root.items.length < root.total
                    compact: true; outlined: true; enabled: !root.pending
                    text: qsTr("Cargar más"); onClicked: { root.limit += 300; root.reload(false) }
                }
            }
        }
        Row {
            id: search
            anchors.bottom: parent.bottom; width: parent.width - (!root.showPreview && actions.width ? actions.width + 8 : 0); spacing: 8
            TextField {
                id: filter
                objectName: "query"
                width: search.width - copyButton.width - 8; height: 42
                leftPadding: 12; color: Ink.paper; placeholderTextColor: Ink.muted
                font.family: Ink.regular.name; font.pixelSize: 15; maximumLength: 160
                placeholderText: root.emoji ? qsTr("Buscar emojis o símbolos…") : qsTr("Buscar en el historial…")
                Accessible.name: placeholderText
                focus: true
                background: Rectangle { color: Ink.ink; border.color: filter.activeFocus ? Ink.accent : Ink.lineControl }
                onTextEdited: {
                    ++root.serial
                    root.pending = true
                    preview.stop()
                    debounce.restart()
                }
                onAccepted: root.copySelected()
                Keys.onPressed: event => {
                    const k = event.key
                    const shift = event.modifiers & Qt.ShiftModifier, ctrl = event.modifiers & Qt.ControlModifier
                    // Las flechas y Supr solo dejan el texto cuando ya no tienen nada que hacer en él.
                    const atEnd = !filter.selectedText && filter.cursorPosition === filter.length
                    const atStart = !filter.selectedText && filter.cursorPosition === 0
                    if (k === Qt.Key_Escape) root.back()
                    else if (k === Qt.Key_E && (event.modifiers & Qt.ControlModifier) && root.selected?.image)
                        root.editSelected()
                    else if (k === Qt.Key_Delete && (ctrl || atEnd) && !root.emoji && root.selected)
                        root.showDialog("delete")
                    else if (k === Qt.Key_A && ctrl && !filter.text && !root.emoji && !root.pending)
                        root.marks = root.marks.length === root.items.length ? [] : root.items.map(item => item.id)
                    else if (tabs.count && !shift && (k === Qt.Key_Right && (ctrl || (!root.emoji && atEnd))
                             || k === Qt.Key_Left && (ctrl || (!root.emoji && atStart))))
                        root.stepSection(k === Qt.Key_Right ? 1 : -1)
                    else if (shift && !root.emoji && root.selected && (k === Qt.Key_Up || k === Qt.Key_Down)) {
                        root.mark(root.selected.id, true)
                        root.moveTo(grid.currentIndex + (k === Qt.Key_Down ? 1 : -1))
                        root.mark(root.selected.id, true)
                    } else if (k === Qt.Key_Up || k === Qt.Key_Down || (root.emoji && (k === Qt.Key_Left || k === Qt.Key_Right))) {
                        const delta = k === Qt.Key_Up ? -grid.columns : k === Qt.Key_Down ? grid.columns : k === Qt.Key_Right ? 1 : -1
                        root.moveTo(grid.currentIndex + delta)
                    } else return
                    event.accepted = true
                }
            }
            Tap {
                id: copyButton; objectName: "copy"; selected: true; height: 42; width: 116
                enabled: !!root.selected && !root.pending
                text: qsTr("Copiar  ↵"); onClicked: root.copySelected()
            }
        }
    }
    LabelText {
        visible: !!root.error; color: Ink.alert; anchors.centerIn: parent
        text: root.error
        Rectangle { z: -1; anchors.fill: parent; anchors.margins: -8; color: Ink.ink }
    }
    Rectangle {
        anchors.fill: parent; visible: !!root.dialog; color: "#c00b0c0e"
        MouseArea { anchors.fill: parent }
        Rectangle {
            anchors.centerIn: parent; color: Ink.panel; border.color: Ink.stock
            width: Math.min(430, parent.width - 24); height: form.height + 40
            Rectangle {
                z: -2; x: Ink.paperLift * 2; y: Ink.paperLift * 2
                width: parent.width; height: parent.height
                color: Ink.shadowInk2
            }
            Rectangle {
                z: -1; x: Ink.paperLift; y: Ink.paperLift
                width: parent.width; height: parent.height
                color: Ink.shadowInk
            }
            Column {
                id: form; x: 20; y: 20; spacing: 14; width: parent.width - 40
                LabelText {
                    font.family: Ink.notch.name; font.pixelSize: 21
                    text: root.dialog === "settings" ? qsTr("Historial privado") :
                        root.dialog === "wipe" ? qsTr("¿Vaciar todo el historial?") :
                        root.doomed.length > 1 ? qsTr("¿Eliminar %1 entradas?").arg(root.doomed.length) : qsTr("¿Eliminar esta entrada?")
                }
                LabelText {
                    width: parent.width; wrapMode: Text.Wrap; color: Ink.muted
                    text: root.dialog === "settings" ? qsTr("Pausar detiene las nuevas capturas. El límite solo cambia cuántas entradas se muestran.") :
                        root.dialog === "wipe" ? qsTr("Incluye las entradas ocultas por filtros y por el límite. Esta acción es irreversible.") :
                        root.doomed.length > 1 ? qsTr("Se quitarán del historial de MNTG. Esta acción es irreversible.") :
                        qsTr("Se quitará del historial de MNTG. Esta acción es irreversible.")
                }
                Row {
                    visible: root.dialog === "settings"; spacing: 8
                    Tap {
                        id: editCapture; objectName: "capture"; checkable: true; selected: checked; outlined: true
                        text: checked ? qsTr("Captura activa") : qsTr("Captura pausada")
                    }
                    LabelText { height: 38; text: qsTr("Filas") }
                    TextField {
                        id: editLimit; objectName: "maxRows"; height: 38; width: 62
                        validator: IntValidator { bottom: 1; top: 750 }
                        color: Ink.paper; background: Rectangle { color: Ink.ink; border.color: Ink.accent }
                    }
                }
                Tap {
                    objectName: "wipe"; visible: root.dialog === "settings"; outlined: true; tint: Ink.alert
                    text: qsTr("Vaciar historial…"); onClicked: root.showDialog("wipe")
                }
                Row {
                    spacing: 10
                    Tap { id: cancel; objectName: "cancel"; outlined: true; text: qsTr("Cancelar"); onClicked: root.back() }
                    Tap {
                        id: confirmButton; objectName: "confirm"; outlined: true
                        Keys.onReturnPressed: clicked()
                        Keys.onEnterPressed: clicked()
                        enabled: !root.committing && (root.dialog !== "settings" || editLimit.acceptableInput)
                        tint: root.dialog === "settings" ? Ink.paper : Ink.alert
                        text: root.dialog === "settings" ? qsTr("Guardar") : root.dialog === "wipe" ? qsTr("Vaciar historial") : root.doomed.length > 1 ? qsTr("Eliminar entradas") : qsTr("Eliminar entrada")
                        onClicked: root.ask(root.dialog, root.dialog === "settings" ?
                            {enabled:editCapture.checked, maxRows:Number(editLimit.text)} : root.dialog === "delete" ? {confirm:true, ids:root.doomed} : {confirm:true})
                    }
                }
            }
        }
    }
}
