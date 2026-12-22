pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import "."
import "LauncherLogic.js" as TextLogic

FocusScope {
    id: info
    required property string page
    required property var session
    required property var desktop
    property var rows: []
    property bool loading: false
    property string error: ""
    property var privacy: null
    readonly property var worker: service.item
    readonly property var clipWorker: clips.item
    readonly property var rgbService: rgbWorker.item
    property bool writing: false
    property var lighting: null
    property bool rgbBusy: false
    property string rgbError: ""
    property var editing: null
    property bool capturing: false
    property bool savingShortcut: false
    property string shortcutError: ""
    readonly property bool notices: page === "notifications"
    readonly property bool privatePage: page === "privacy"
    readonly property bool shortcuts: page === "shortcuts"
    property bool gestures: false
    readonly property var matches: rows.filter(row => (!shortcuts || !!row.gesture === gestures) &&
        (gestures || TextLogic.fold([row.title,row.value,row.detail].join(" ")).includes(TextLogic.fold(filter.text.trim()))))
    readonly property var captions: ({
        profiles:qsTr("Perfiles de NetworkManager"),
        displays:qsTr("Salidas activas. La disposición se muestra en modo de consulta."),
        keyboard:qsTr("Configuración de entrada. La iluminación requiere un controlador compatible."),
        services:qsTr("Estado de los servicios. Las operaciones de monitor en curso están protegidas."),
        diagnostics:qsTr("Lectura puntual del equipo. Actualiza para volver a medir.")})
    function refresh() {
        if (notices || loading) return
        loading = true
        error = ""
        worker.send({kind:"settings",action:"info",page})
        if (privatePage) clipWorker.send({kind:"clipboard",action:"preferences"})
        if (page === "keyboard" && !rgbBusy) sendRgb("status")
        const auxiliary = managed.item as SettingsServices
        auxiliary?.refresh()
    }
    function sendRgb(action, args = {}) {
        rgbBusy = true
        rgbError = ""
        rgbService.send(Object.assign({kind:"rgb",action}, args))
    }
    function beginShortcut(row) {
        editing = row
        shortcutError = ""
        capturing = true
        combination.text = row.title
        combination.forceActiveFocus()
    }
    function back() {
        if (!editing || savingShortcut) return false
        editing = null
        capturing = false
        filter.forceActiveFocus()
        return true
    }
    function saveShortcut(reset) {
        if (!editing || savingShortcut) return
        savingShortcut = true
        capturing = false
        shortcutError = ""
        const request = {kind:"settings",action:"shortcut",default:editing.default}
        if (!reset) request.key = combination.text.toUpperCase().trim().split(/\s*\+\s*/)
            .map(part => part === "." ? "PERIOD" : part).join(" + ")
        worker.send(request)
    }
    function capture(event) {
        const key = event.key
        if (key === Qt.Key_Escape) {
            back()
            event.accepted = true
            return
        }
        if (!capturing || key === Qt.Key_Tab || key === Qt.Key_Backtab) return
        event.accepted = true
        if (event.isAutoRepeat || [Qt.Key_Control,Qt.Key_Alt,Qt.Key_Shift,Qt.Key_Meta].includes(key)) return
        const mods = []
        if (event.modifiers & Qt.ControlModifier) mods.push("CTRL")
        if (event.modifiers & Qt.AltModifier) mods.push("ALT")
        if (event.modifiers & Qt.ShiftModifier) mods.push("SHIFT")
        if (event.modifiers & Qt.MetaModifier) mods.push("SUPER")
        const trigger = key >= Qt.Key_A && key <= Qt.Key_Z || key >= Qt.Key_0 && key <= Qt.Key_9
            ? String.fromCharCode(key) : key >= Qt.Key_F1 && key <= Qt.Key_F12
            ? "F" + (key - Qt.Key_F1 + 1) : key === Qt.Key_Period ? "PERIOD" : ""
        if (!trigger || !mods.some(mod => mod !== "SHIFT")) {
            shortcutError = qsTr("Usa Ctrl, Alt o Super con una letra, número, F1–F12 o punto.")
            return
        }
        mods.push(trigger)
        combination.text = mods.join(" + ")
        capturing = false
        shortcutError = ""
        applyShortcut.forceActiveFocus()
    }
    function toggleHistory() {
        if (!privacy || writing) return
        writing = true
        clipWorker.send({kind:"clipboard",action:"settings",enabled:!privacy.enabled,maxRows:privacy.maxRows})
    }
    function reveal(term) {
        if (shortcuts) {
            gestures = /gesto|touchpad|dedos/i.test(term) && !editing
            if (gestures) { gestureButton.forceActiveFocus(); return }
            if (!/atajo|tecla/i.test(term)) filter.text = term
            filter.forceActiveFocus()
        } else if (privatePage) history.forceActiveFocus()
        else if (notices) quiet.forceActiveFocus()
        else refreshButton.forceActiveFocus()
    }
    Component.onCompleted: refresh()
    Loader { id: service; sourceComponent: info.desktop.pickerService }
    Loader { id: clips; active: info.privatePage; sourceComponent: info.desktop.pickerService }
    Loader { id: rgbWorker; active: info.page === "keyboard"; sourceComponent: info.desktop.pickerService }
    Connections {
        target: rgbWorker.item
        function onResult(req,data) {
            info.rgbBusy = false
            if (!data) {
                info.rgbError = qsTr("El controlador RGB no respondió. Actualiza para reintentar.")
            } else if (req.action === "status") {
                info.lighting = data
                info.rgbError = data.error ?? ""
                if (typeof data.brightness === "number") brightness.value = data.brightness
            } else {
                info.sendRgb("status")
            }
        }
    }
    ColorDialog {
        id: rgbColor
        title: qsTr("Color de iluminación")
        onAccepted: info.sendRgb("color", {color:selectedColor.toString().slice(-6)})
    }
    Connections {
        target: service.item
        function onResult(req,data) {
            if (req.action === "shortcut") {
                info.savingShortcut = false
                if (data?.ok) {
                    info.back()
                    info.refresh()
                } else {
                    info.shortcutError = data?.error ?? qsTr("No se pudo aplicar el atajo.")
                }
                return
            }
            info.loading = false
            info.rows = data?.rows ?? []
            if (!data?.rows) info.error = qsTr("No se pudo consultar el estado.")
        }
    }
    Connections {
        target: clips.item
        function onResult(req,data) {
            info.writing = false
            if (!data) { info.error = qsTr("No se pudo consultar o cambiar el historial."); return }
            if (req.action === "preferences") info.privacy = data
            else {
                info.privacy = {enabled:req.enabled,maxRows:req.maxRows}
                info.refresh()
            }
        }
    }
    ScrollView {
        id: area; anchors.fill: parent; clip: true; contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        Column {
            width: area.availableWidth; spacing: 10
            Column {
                visible: info.notices; width: parent.width; spacing: 14
                Row {
                    width: parent.width
                    LabelText { width: parent.width-126; height: 38; text: qsTr("No molestar"); font.pixelSize: 17 }
                    Tap {
                        id: quiet; width: 126; objectName: "quiet"; selected: !!info.session.dnd; outlined: true
                        text: selected ? qsTr("Activado") : qsTr("Desactivado")
                        onClicked: info.session.quiet(selected ? 0 : -1)
                    }
                }
                LabelText { width: parent.width; color: Ink.muted; wrapMode: Text.Wrap
                    text: qsTr("Las notificaciones siguen disponibles en la bandeja. El indicador de grabación permanece visible.") }
                Flow {
                    width: parent.width; spacing: 6
                    Repeater {
                        model: [15,30,60,120]
                        Tap { required property int modelData; compact: true; outlined: true
                            selected: info.session.dnd && info.session.quietMinutes === modelData
                            text: modelData + " min"; onClicked: info.session.quiet(modelData) }
                    }
                }
                Rectangle { width: parent.width; height: 1; color: Ink.line }
                LabelText { text: qsTr("Duración del aviso"); font.pixelSize: 17 }
                Flow {
                    width: parent.width; spacing: 6
                    Repeater {
                        model: [3,5,8,12]
                        Tap { required property int modelData; compact: true; outlined: true
                            selected: info.session.toastDuration === modelData
                            text: modelData + " s"; onClicked: info.session.toastDuration = modelData }
                    }
                }
                LabelText { color: Ink.muted; text: qsTr("Estos cambios duran hasta cerrar la sesión."); width: parent.width; wrapMode: Text.Wrap }
            }
            Row {
                visible: info.privatePage; width: parent.width
                LabelText { width: parent.width-114; height: 38; text: qsTr("Guardar nuevas copias") }
                Tap {
                    id: history; objectName: "history"; width: 114; enabled: !!info.privacy && !info.writing
                    selected: !!info.privacy?.enabled; outlined: true
                    text: !info.privacy ? "—" : selected ? qsTr("Activado") : qsTr("En pausa")
                    onClicked: info.toggleHistory()
                }
            }
            LabelText {
                visible: info.privatePage; width: parent.width; wrapMode: Text.Wrap; color: Ink.muted
                text: qsTr("Pausar conserva las copias anteriores. Ocultar la vista previa solo cambia lo que se muestra.")
            }
            Flow {
                visible: info.privatePage; width: parent.width; spacing: 8
                Tap { compact: true; outlined: true; text: qsTr("Vista previa de copias"); selected: Ink.clipboardPreview; onClicked: Ink.clipboardPreview = !selected }
                Tap { compact: true; outlined: true; text: qsTr("Vista previa de emojis"); selected: Ink.emojiPreview; onClicked: Ink.emojiPreview = !selected }
            }
            Row {
                visible: info.shortcuts; width: parent.width; spacing: 8
                Tap {
                    objectName: "shortcutKeys"; text: qsTr("Teclado"); compact: true
                    selected: !info.gestures; onClicked: info.gestures = false
                }
                Tap {
                    id: gestureButton; objectName: "shortcutGestures"; text: qsTr("Gestos"); compact: true
                    selected: info.gestures; enabled: !info.editing
                    onClicked: info.gestures = true
                }
            }
            Loader {
                active: info.shortcuts && info.gestures; visible: active; width: parent.width
                sourceComponent: GestureGuide {}
            }
            Row {
                visible: !info.notices && !info.gestures; width: parent.width; spacing: 8
                TextField {
                    id: filter; visible: info.shortcuts; width: parent.width-112; height: 38
                    placeholderText: qsTr("Filtrar por tecla o acción"); Accessible.name: placeholderText
                    onTextEdited: if (info.editing && !info.savingShortcut) { info.editing = null; info.capturing = false }
                    color: Ink.paper; placeholderTextColor: Ink.muted; font.family: Ink.regular.name
                    background: Rectangle { color: Ink.tile; border.color: filter.activeFocus ? Ink.focusColor : Ink.line }
                }
                LabelText {
                    width: parent.width-112; visible: !info.shortcuts; wrapMode: Text.Wrap; color: Ink.muted
                    text: info.captions[info.page] ?? qsTr("Estado de la sesión")
                }
                Tap { id: refreshButton; width: 104; outlined: true; enabled: !info.loading
                    text: info.loading ? qsTr("Leyendo…") : qsTr("Actualizar"); onClicked: info.refresh() }
            }
            LabelText { visible: !!info.error; color: Ink.alert; width: parent.width; text: info.error; wrapMode: Text.Wrap }
            LabelText {
                visible: info.shortcuts && !info.gestures && !info.loading && info.rows.length && !info.editing
                width: parent.width; color: Ink.muted; wrapMode: Text.Wrap
                text: info.rows.some(row => !!row.default)
                    ? qsTr("Puedes cambiar las acciones marcadas en esta sesión de MNTG.")
                    : qsTr("Para cambiar los atajos, abre Ajustes en la sesión privada de MNTG.")
            }
            Column {
                visible: info.page === "keyboard"; width: parent.width; spacing: 8
                LabelText { text: qsTr("Iluminación · valores guardados"); font.pixelSize: 17 }
                LabelText {
                    visible: !!info.rgbError || !!info.lighting?.model || info.rgbBusy
                    width: parent.width; wrapMode: Text.Wrap; color: info.rgbError ? Ink.alert : Ink.muted
                    text: info.rgbError || (info.rgbBusy ? qsTr("Consultando iluminación…") : info.lighting?.model ?? "")
                }
                Flow {
                    visible: !!info.lighting?.available; width: parent.width; spacing: 8
                    Rectangle {
                        width: 32; height: 32; radius: Ink.radiusSharp; border.color: Ink.line
                        visible: !!info.lighting?.color
                        color: visible ? "#" + info.lighting.color : "transparent"
                    }
                    Tap {
                        objectName: "rgbColor"; compact: true; outlined: true
                        text: qsTr("Elegir color"); enabled: !info.rgbBusy
                        onClicked: {
                            rgbColor.selectedColor = info.lighting.color ? "#" + info.lighting.color : Ink.accent
                            rgbColor.open()
                        }
                    }
                    Tap {
                        visible: info.lighting?.rainbow === true; compact: true; outlined: true
                        text: qsTr("Arcoíris"); enabled: !info.rgbBusy
                        selected: /rainbow|arcoíris|firmware\/autonomous/i.test(info.lighting?.mode ?? "")
                        onClicked: info.sendRgb("rainbow", {enabled:!selected})
                    }
                }
                Row {
                    visible: typeof info.lighting?.brightness === "number"; width: parent.width; spacing: 8
                    LabelText { id: brightnessLabel; height: 34; text: qsTr("Brillo") }
                    Slider {
                        id: brightness; objectName: "rgbBrightness"; from: 0; to: 100; stepSize: 1
                        width: Math.max(80,parent.width-brightnessLabel.implicitWidth-percent.implicitWidth-24); height: 34
                        enabled: !info.rgbBusy; Accessible.name: brightnessLabel.text
                        onMoved: brightnessDelay.restart()
                        background: Rectangle {
                            x: brightness.leftPadding; y: brightness.height/2-2
                            width: brightness.availableWidth; height: 4; radius: 2; color: Ink.line
                            Rectangle { width: parent.width * brightness.visualPosition; height: 4; radius: 2; color: Ink.accent }
                        }
                        handle: Rectangle {
                            x: brightness.leftPadding + brightness.visualPosition * (brightness.availableWidth-width)
                            y: (brightness.height-height)/2; width: 16; height: 16; radius: 8
                            color: Ink.paper; border.color: brightness.visualFocus ? Ink.focusColor : Ink.line
                            border.width: brightness.visualFocus ? Ink.focusRingWidth : 1
                        }
                    }
                    LabelText { id: percent; height: 34; text: Math.round(brightness.value) + " %" }
                    Timer {
                        id: brightnessDelay; interval: 180
                        onTriggered: {
                            if (brightness.pressed || info.rgbBusy) restart()
                            else info.sendRgb("brightness", {percent:Math.round(brightness.value)})
                        }
                    }
                }
            }
            Column {
                visible: !!info.editing; width: parent.width; spacing: 8
                LabelText { width: parent.width; wrapMode: Text.Wrap; text: info.editing?.value ?? ""; font.pixelSize: 17 }
                LabelText {
                    width: parent.width; wrapMode: Text.Wrap; color: Ink.muted
                    text: info.capturing ? qsTr("Pulsa la combinación. Esc cancela.")
                                         : qsTr("Si Hyprland intercepta una combinación, escríbela aquí.")
                }
                TextField {
                    id: combination; objectName: "shortcutCombination"
                    width: parent.width; height: 38; color: Ink.paper; font.family: Ink.mono.name
                    readOnly: info.capturing || info.savingShortcut
                    Accessible.name: qsTr("Combinación del atajo")
                    background: Rectangle { color: Ink.tile; border.color: combination.activeFocus ? Ink.focusColor : Ink.line }
                    Keys.priority: Keys.BeforeItem
                    Keys.onPressed: event => info.capture(event)
                    onAccepted: if (!info.capturing) info.saveShortcut(false)
                }
                LabelText { visible: !!info.shortcutError; width: parent.width; color: Ink.alert; wrapMode: Text.Wrap; text: info.shortcutError }
                Flow {
                    width: parent.width; spacing: 8
                    Tap {
                        id: applyShortcut; compact: true; outlined: true; enabled: !info.savingShortcut && !info.capturing
                        text: qsTr("Aplicar"); onClicked: info.saveShortcut(false)
                    }
                    Tap {
                        compact: true; outlined: true; enabled: !info.savingShortcut
                        text: info.capturing ? qsTr("Escribir") : qsTr("Capturar")
                        onClicked: { info.capturing = !info.capturing; combination.forceActiveFocus() }
                    }
                    Tap {
                        compact: true; outlined: true; enabled: !info.savingShortcut; visible: !!info.editing?.customized
                        text: qsTr("Restablecer"); onClicked: info.saveShortcut(true)
                    }
                    Tap { compact: true; outlined: true; enabled: !info.savingShortcut; text: qsTr("Cancelar"); onClicked: info.back() }
                }
            }
            LabelText { visible: !info.loading && !info.notices && !info.matches.length && !info.error; text: qsTr("Sin coincidencias"); color: Ink.muted }
            SettingsTool {
                visible: info.page === "profiles"; width: parent.width
                desktop: info.desktop; name: "network"; label: qsTr("Editar conexiones en nmtui")
            }
            Loader {
                id: managed
                width: parent.width
                active: info.page === "services"
                sourceComponent: SettingsServices { desktop: info.desktop }
            }
            Repeater {
                model: info.matches
                delegate: Column {
                    id: row
                    required property var modelData
                    width: area.availableWidth; spacing: 5
                    Rectangle { height: 1; width: parent.width; color: Ink.line }
                    Item {
                        width: parent.width; height: Math.max(label.implicitHeight,value.implicitHeight,30)
                        LabelText { id: label; width: parent.width*.45; height: parent.height; text: row.modelData.title; wrapMode: Text.Wrap }
                        LabelText { id: value; width: parent.width*.52; height: parent.height; anchors.right: parent.right
                            text: String(row.modelData.value); horizontalAlignment: Text.AlignRight; wrapMode: Text.Wrap; font.family: Ink.mono.name; font.pixelSize: 13 }
                    }
                    LabelText { width: parent.width; visible: !!text; wrapMode: Text.Wrap; text: row.modelData.detail ?? ""; color: Ink.muted; font.pixelSize: 13 }
                    Tap {
                        compact: true; outlined: true; visible: !!row.modelData.default
                        enabled: !info.editing; text: qsTr("Cambiar")
                        hint: qsTr("Cambiar atajo para %1").arg(row.modelData.value)
                        onClicked: { (area.contentItem as Flickable).contentY = 0; info.beginShortcut(row.modelData) }
                    }
                }
            }
        }
    }
}
