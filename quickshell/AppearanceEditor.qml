pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: editor
    objectName: "appearance"
    required property var controller
    signal dismiss()
    signal leave()
    property bool embedded: false
    property bool randomPreview: false
    property string originalSelection: ""
    readonly property string selection: JSON.stringify([chosen?.path ?? "",mode,overrides])
    readonly property bool dirty: !!originalSelection && selection !== originalSelection
    function reveal(term) {
        if (/color|acento|paleta/i.test(term)) colorInput.forceActiveFocus()
        else query.forceActiveFocus()
    }
    focus: true
    readonly property var roles: ["primary","secondary","onPrimary","surfaceContainer","outline","onSurfaceVariant","inversePrimary"]
    readonly property var names: ["Acento","Secundario","Sobre acento","Superficie","Contorno","Texto","Sombra"]
    property var entries: []
    property var modes: []
    property string mode: controller.applied.mode
    property var overrides: controller.applied.mode === "Fijo" ? ({}) : Object.assign({}, controller.applied.overrides)
    property var fixed: controller.applied.theme ?? ({})
    property int role: 0
    property int serial: 0
    property var draft: null
    property var publishedPreview: null
    property int draftSerial: -1
    function clearLivePreview() {
        if (publishedPreview && Ink.wallpaperPreview === publishedPreview)
            Ink.wallpaperPreview = null
        publishedPreview = null
    }
    onDraftChanged: {
        if (!draft || !draft.theme || !draft.tokens) { clearLivePreview(); return }
        const previewObj = Object.assign({}, draft, {
            path: chosen?.path ?? controller.applied.path ?? "",
            url: chosen?.url ?? controller.applied.url ?? "",
            mode,
            overrides: colors()
        })
        publishedPreview = previewObj
        Ink.wallpaperPreview = previewObj
    }
    onVisibleChanged: if (!visible) clearLivePreview()
    Component.onDestruction: clearLivePreview()
    property string error: ""
    property bool loading: true
    property bool enlarged: false
    readonly property var filtered: entries.filter(e => e.name.toLowerCase().includes(query.text.trim().toLowerCase()))
    readonly property var chosen: filtered[strip.currentIndex] ?? null
    readonly property var theme: draft?.theme ?? controller.applied.theme ?? ({})
    readonly property bool ready: !!chosen && !!draft && draftSerial === serial && !loading && !controller.busy && !error
    readonly property string roleKey: roles[role]
    function request(action) {
        transport.item.send({kind:"appearance", action, serial:++serial,
            path:chosen?.path, mode, overrides:colors()})
    }
    function colors() {
        if (mode !== "Fijo") return overrides
        const frozen = Object.assign({}, fixed, overrides)
        if (overrides.primary && !overrides.onPrimary) delete frozen.onPrimary
        if (overrides.primary && !overrides.inversePrimary) delete frozen.inversePrimary
        return frozen
    }
    function schedule() {
        ++serial
        delay.stop()
        if (!chosen) draft = null
        error = ""
        if (chosen) delay.restart()
    }
    function changeMode(value) {
        if (value === "Fijo" && mode !== value) fixed = Object.assign({}, theme)
        mode = value
        schedule()
    }
    function setColor(value) {
        const copy = Object.assign({}, overrides)
        if (value) copy[roleKey] = value
        else delete copy[roleKey]
        overrides = copy
        schedule()
    }
    function use() {
        if (ready) controller.submit("apply", {path:chosen.path, hash:draft.source_hash, mode, overrides:colors()})
    }
    function selectIndex(index) {
        if (error) schedule()
        strip.currentIndex = Math.max(0, Math.min(filtered.length - 1,index))
        strip.positionViewAtIndex(strip.currentIndex, ListView.Contain)
        query.forceActiveFocus()
    }
    function back() {
        if (enlarged) enlarged = false
        else if (!controller.busy) { if (embedded) leave(); else dismiss() }
    }
    onChosenChanged: schedule()
    onRoleChanged: colorInput.text = overrides[roleKey] ?? theme[roleKey] ?? ""
    Component.onCompleted: {
        if (!embedded && controller.randomPreview) {
            randomPreview = true
            controller.randomPreview = false
        }
        request("catalog")
        query.forceActiveFocus()
    }
    Loader { id: transport; sourceComponent: editor.controller.service }
    Timer { id: delay; interval: 50; onTriggered: editor.request("preview") }
    Connections {
        target: transport.item
        function onResult(req,data) {
            if (req.serial !== editor.serial) return
            if (req.action === "catalog") {
                editor.loading = false
                if (!data) { editor.error = qsTr("No se pudo leer la carpeta de fondos."); return }
                editor.modes = data.modes
                editor.entries = data.items
                if (editor.entries.length) editor.selectIndex(editor.entries.findIndex(e => e.path === editor.controller.applied.path))
                editor.originalSelection = editor.selection
                if (editor.randomPreview && editor.entries.length > 1) {
                    const other = editor.entries.filter(e => e.path !== editor.controller.applied.path)
                    editor.selectIndex(editor.entries.indexOf(other[Math.floor(Math.random()*other.length)]))
                }
            } else if (!data) {
                editor.error = qsTr("Revisa la imagen y el contraste de los colores.")
            } else {
                editor.draft = data
                editor.draftSerial = req.serial
                if (!colorInput.activeFocus) colorInput.text = data.theme[editor.roleKey]
            }
        }
    }
    Connections {
        target: editor.controller
        function onAppliedChanged() {
            if (!editor.dirty && editor.controller.applied?.mode)
                editor.mode = editor.controller.applied.mode
        }
        function onCompleted(action, success) {
            if (action === "status") { if (editor.chosen) editor.schedule(); return }
            if (success) { editor.clearLivePreview(); editor.originalSelection = editor.selection; editor.dismiss() }
            else editor.error = qsTr("El cambio falló. Vuelve a seleccionar el fondo.")
        }
    }
    Keys.onEscapePressed: back()
    Keys.onReturnPressed: use()
    Keys.onEnterPressed: use()
    InkSurface {
        anchors.fill: parent
        joinedPanel: !editor.embedded
        baseColor: Ink.panel
        border.width: editor.embedded ? 1 : 0
        border.color: Ink.line
    }
    Paper {
        width: parent.width; height: 52
        LabelText { x: 16; height: parent.height; text: editor.embedded ? qsTr("Fondos y color") : qsTr("Apariencia y fondos"); font.family: Ink.notch.name; font.pixelSize: 23; color: Ink.ink }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 12
            LabelText { height: 32; text: qsTr("Todas las pantallas"); font.family: Ink.mono.name; font.pixelSize: 12; color: Ink.ink }
            Tap { objectName: "undoAppearance"; compact: true; tint: Ink.ink; enabled: editor.controller.applied.revision > 0 && !editor.controller.busy; text: qsTr("Deshacer"); onClicked: editor.controller.submit("rollback") }
            Tap { visible: !editor.embedded; compact: true; tint: Ink.ink; symbol: "\ue4f6"; hint: qsTr("Cerrar"); onClicked: editor.back() }
        }
    }
    Item {
        id: content
        anchors.fill: parent; anchors.margins: 16; anchors.topMargin: 68
        enabled: !editor.controller.busy
        Rectangle {
            id: hero
            anchors { left: parent.left; top: parent.top; bottom: modeRow.top; bottomMargin: 14 }
            width: parent.width * .57; color: Ink.ink; clip: true
            WallpaperArt { anchors.fill: parent; entry: editor.chosen; large: true }
            LabelText {
                anchors.centerIn: parent; color: Ink.muted; visible: !editor.chosen
                text: editor.loading ? qsTr("Preparando catálogo…") : editor.entries.length ? qsTr("Sin coincidencias") : qsTr("No hay fondos compatibles")
            }
            Rectangle {
                visible: !!editor.chosen
                x: 10; y: parent.height - 39; height: 29; width: Math.min(parent.width - 20, name.implicitWidth + 22)
                color: Ink.ink
                LabelText { id: name; x: 10; height: parent.height; width: parent.width - 20; text: editor.chosen?.name ?? "" }
            }
            MouseArea { anchors.fill: parent; enabled: !!editor.chosen; cursorShape: Qt.PointingHandCursor; onClicked: editor.enlarged = true }
        }
        Item {
            id: palette
            anchors { top: hero.top; bottom: hero.bottom; right: parent.right; left: hero.right; leftMargin: 18 }
            LabelText { text: qsTr("Paleta"); font.family: Ink.notch.name; font.pixelSize: 19 }
            Tap {
                objectName: "resetColors"; anchors.right: parent.right; compact: true; text: qsTr("Restablecer")
                onClicked: { editor.overrides = {}; editor.fixed = editor.controller.applied.theme ?? ({}); editor.schedule() }
            }
            Row {
                id: swatches
                y: 38; width: parent.width; spacing: 5
                Repeater {
                    model: editor.roles
                    delegate: Tap {
                        required property int index
                        required property string modelData
                        objectName: "role-" + modelData
                        width: (swatches.width - 30)/7; height: 40
                        hint: editor.names[index]
                        onClicked: editor.role = index
                        background: Rectangle {
                            color: "#" + (editor.theme[parent.modelData] ?? "282a31")
                            border.width: editor.role === parent.index ? 2 : 0
                            border.color: Ink.paper
                            Rectangle { visible: editor.role === parent.parent.index; width: parent.width; height: 3; y: parent.height+3; color: Ink.accent }
                        }
                    }
                }
            }
            Row {
                y: 96; spacing: 8; width: parent.width
                LabelText { height: 36; width: parent.width - 164; text: editor.names[editor.role] }
                TextField {
                    id: colorInput
                    objectName: "roleColor"
                    width: 108; height: 36; color: Ink.paper; font.family: Ink.mono.name; font.pixelSize: 14
                    maximumLength: 7; validator: RegularExpressionValidator { regularExpression: /#?[0-9a-fA-F]{6}/ }
                    background: Rectangle { color: Ink.ink; border.color: colorInput.activeFocus ? Ink.accent : Ink.lineControl }
                    onTextEdited: {
                        if (acceptableInput) editor.setColor(text.replace("#",""))
                        else { ++editor.serial; delay.stop(); editor.draft = null; editor.error = qsTr("Usa seis dígitos hexadecimales.") }
                    }
                    onAccepted: editor.use()
                }
                Tap { width: 40; height: 36; outlined: true; text: "↺"; hint: qsTr("Restaurar este color"); onClicked: editor.setColor("") }
            }
            Rectangle {
                anchors { top: parent.top; topMargin: 148; bottom: parent.bottom; left: parent.left; right: parent.right }
                visible: height > 40 && !!editor.draft
                color: "#" + (editor.theme.surfaceContainer ?? "151a20")
                border.color: "#" + (editor.theme.primary ?? "777777")
                Row {
                    anchors.centerIn: parent; spacing: 14
                    LabelText { text: "Aa"; font.family: Ink.bold.name; font.pixelSize: 23; height: 32; color: "#" + (editor.theme.onSurfaceVariant ?? "ffffff") }
                    Rectangle {
                        height: 32; width: 115; color: "#" + (editor.theme.primary ?? "cccccc")
                        LabelText { anchors.centerIn: parent; text: qsTr("Selección"); color: "#" + (editor.theme.onPrimary ?? "000000") }
                    }
                }
            }
        }
        Row {
            id: modeRow
            anchors.bottom: strip.top; anchors.bottomMargin: 12; spacing: 6
            Repeater {
                model: editor.modes
                delegate: Tap {
                    required property string modelData
                    objectName: "mode-" + modelData
                    compact: true; outlined: true; selected: editor.mode === modelData; text: modelData
                    onClicked: { editor.changeMode(modelData); query.forceActiveFocus() }
                }
            }
        }
        LabelText {
            anchors.right: parent.right; anchors.verticalCenter: modeRow.verticalCenter
            text: editor.filtered.length + qsTr(" fondos"); color: Ink.muted; font.family: Ink.mono.name; font.pixelSize: 12
        }
        ListView {
            id: strip
            objectName: "wallpapers"
            width: parent.width; height: 104; spacing: 10; clip: true
            anchors.bottom: footer.top; anchors.bottomMargin: 14
            orientation: ListView.Horizontal
            model: editor.filtered
            highlightMoveDuration: Ink.motion
            delegate: Rectangle {
                id: card
                required property var modelData
                required property int index
                width: Math.floor((strip.width - 40)/5); height: strip.height
                color: ListView.isCurrentItem ? Ink.stock : Ink.tile
                WallpaperArt { x: 3; y: 3; width: parent.width - 6; height: 71; entry: card.modelData }
                LabelText { x: 8; y: 74; height: 30; width: parent.width - 16; text: card.modelData.name; color: card.ListView.isCurrentItem ? Ink.ink : Ink.paper }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: editor.selectIndex(card.index) }
            }
            ScrollBar.horizontal: ScrollBar {}
        }
        Row {
            id: footer
            anchors.bottom: parent.bottom; width: parent.width; spacing: 8
            TextField {
                id: query
                objectName: "filterWallpapers"
                width: parent.width - 252; height: 42; leftPadding: 12
                focus: true; color: Ink.paper; placeholderTextColor: Ink.muted; font.family: Ink.regular.name; font.pixelSize: 15
                placeholderText: qsTr("Buscar fondo…"); Accessible.name: placeholderText
                background: Rectangle { color: Ink.ink; border.color: query.activeFocus ? Ink.accent : Ink.lineControl }
                onTextChanged: if (editor.filtered.length) editor.selectIndex(0)
                onAccepted: editor.use()
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Left) editor.selectIndex(strip.currentIndex - 1)
                    else if (event.key === Qt.Key_Right) editor.selectIndex(strip.currentIndex + 1)
                    else if (event.key === Qt.Key_Home) editor.selectIndex(0)
                    else if (event.key === Qt.Key_End) editor.selectIndex(strip.count - 1)
                    else if (event.key === Qt.Key_Escape) editor.back()
                    else if (event.key === Qt.Key_Space && !text && editor.chosen) editor.enlarged = true
                    else return
                    event.accepted = true
                }
            }
            Tap { width: 106; height: 42; text: qsTr("Cancelar"); outlined: true; onClicked: { editor.clearLivePreview(); editor.dismiss() } }
            Tap { objectName: "applyAppearance"; width: 130; height: 42; text: editor.chosen?.path === editor.controller.applied.path ? qsTr("Aplicar") : qsTr("Usar fondo"); selected: true; enabled: editor.ready; onClicked: editor.use() }
        }
    }
    LabelText {
        visible: !!editor.error; anchors.centerIn: parent; text: editor.error; color: Ink.alert
        Rectangle { z: -1; anchors.fill: parent; anchors.margins: -8; color: Ink.ink }
    }
    WallpaperArt {
        anchors.fill: parent; visible: editor.enlarged; entry: visible ? editor.chosen : null; large: true
        MouseArea { anchors.fill: parent; onClicked: editor.enlarged = false }
    }
}
