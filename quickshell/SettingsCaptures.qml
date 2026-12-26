pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import "."

// Ajustes de capturas y grabaciones; los aplican actions.py y recording.py.
FocusScope {
    id: captures
    objectName: "settingsCaptures"
    required property var desktop
    property var values: null
    property bool pending: false
    property string error: ""
    property string errorKey: ""
    readonly property bool dirty: shots.changed || videos.changed

    function send(extra) {
        if (pending) return
        pending = true
        error = ""
        errorKey = ""
        worker.item.send(Object.assign({kind: "settings", action: "captures"}, extra))
    }
    function set(key, value) { send({key: key, value: value}) }
    function discard() { shots.reset(); videos.reset() }
    function reveal(term) {
        if (/grab/i.test(term)) videos.field.forceActiveFocus()
        else shots.field.forceActiveFocus()
    }

    Loader {
        id: worker
        sourceComponent: captures.desktop.pickerService
        onLoaded: captures.send({})
    }
    Connections {
        target: worker.item
        function onResult(request, data) {
            captures.pending = false
            if (data?.captures) {
                captures.values = data.captures
                if (request.key === "screenshotDir" || !request.key) shots.reset()
                if (request.key === "recordDir" || !request.key) videos.reset()
            } else {
                captures.errorKey = data?.key ?? ""
                captures.error = data?.error ?? qsTr("No se pudieron consultar o guardar los ajustes.")
            }
        }
    }

    component FolderRow: Column {
        id: folderRow
        required property string key
        required property string title
        required property string resolved
        required property bool locked
        required property string variable
        property string note: ""
        readonly property alias field: input
        readonly property string saved: captures.values?.[key] ?? ""
        readonly property bool changed: !locked && !!captures.values && input.text.trim() !== saved
        function reset() { input.text = Qt.binding(() => folderRow.saved) }
        width: parent.width
        topPadding: 9; bottomPadding: 9; spacing: 6

        LabelText { width: parent.width; text: folderRow.title; wrapMode: Text.Wrap }
        LabelText {
            width: parent.width; wrapMode: Text.WrapAnywhere; color: Ink.muted; font.pixelSize: 13
            text: folderRow.locked
                ? qsTr("Definida por %1: %2. Este ajuste no se usa mientras exista.").arg(folderRow.variable).arg(folderRow.resolved)
                : folderRow.note || (folderRow.resolved ? qsTr("Se guarda en %1").arg(folderRow.resolved) : "")
        }
        Row {
            width: parent.width; spacing: 8
            TextField {
                id: input; objectName: folderRow.key
                width: parent.width - choose.width - save.width - parent.spacing * 2; height: 38
                enabled: !folderRow.locked && !!captures.values
                text: folderRow.saved
                placeholderText: qsTr("Carpeta predeterminada"); placeholderTextColor: Ink.muted
                Accessible.name: folderRow.title
                color: Ink.paper; font.family: Ink.mono.name; font.pixelSize: 13
                background: Rectangle {
                    color: Ink.tile; radius: Ink.radiusSharp
                    border.width: input.activeFocus ? Ink.focusRingWidth : 1
                    border.color: input.activeFocus ? Ink.focusColor
                        : captures.errorKey === folderRow.key ? Ink.alert : Ink.lineControl
                }
                onAccepted: captures.set(folderRow.key, text)
            }
            Tap {
                id: choose; width: 96; outlined: true; text: qsTr("Elegir…")
                objectName: folderRow.key + "Choose"
                hint: qsTr("Elegir %1").arg(folderRow.title.toLowerCase())
                enabled: !folderRow.locked && !!captures.values && !captures.pending
                onClicked: {
                    if (folderRow.resolved) dialog.currentFolder = "file://"
                        + encodeURI(folderRow.resolved).replace(/#/g, "%23").replace(/\?/g, "%3F")
                    dialog.open()
                }
            }
            Tap {
                id: save; width: 96; outlined: true; text: qsTr("Guardar")
                objectName: folderRow.key + "Save"
                hint: qsTr("Guardar %1").arg(folderRow.title.toLowerCase())
                enabled: folderRow.changed && !captures.pending
                onClicked: captures.set(folderRow.key, input.text)
            }
        }
        LabelText {
            width: parent.width; visible: captures.errorKey === folderRow.key && !!captures.error
            text: captures.error; color: Ink.alert; wrapMode: Text.Wrap
            Accessible.role: Accessible.AlertMessage
        }
        FolderDialog {
            id: dialog
            objectName: folderRow.key + "Dialog"
            title: folderRow.title
            onAccepted: {
                input.text = decodeURIComponent(String(selectedFolder).replace(/^file:\/\//, ""))
                captures.set(folderRow.key, input.text)
            }
        }
        Rectangle { width: parent.width; height: Ink.rowDividerWidth; color: Ink.rowDivider }
    }

    component Choice: SettingsRow {
        id: choice
        required property string key
        Toggle {
            objectName: "capture-" + choice.key
            enabled: !!captures.values && !captures.pending
            active: !!captures.values?.[choice.key]
            accessibleName: choice.title
            onClicked: captures.set(choice.key, !active)
        }
    }

    ScrollView {
        id: scroll
        anchors.fill: parent; clip: true; contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        FocusFollow { view: scroll.contentItem as Flickable }
        Column {
            width: scroll.availableWidth; spacing: 12
            LabelText {
                visible: !captures.values && !captures.error; color: Ink.muted
                text: qsTr("Leyendo ajustes…")
            }
            Column {
                width: parent.width; spacing: 8
                visible: !!captures.error && !captures.errorKey
                LabelText { width: parent.width; text: captures.error; color: Ink.alert; wrapMode: Text.Wrap }
                Tap { outlined: true; text: qsTr("Reintentar"); onClicked: captures.send({}) }
            }
            SettingsSection {
                title: qsTr("Capturas de pantalla")
                FolderRow {
                    id: shots
                    key: "screenshotDir"; title: qsTr("Carpeta de capturas")
                    resolved: captures.values?.screenshotResolved ?? ""
                    locked: !!captures.values?.screenshotLocked
                    variable: "MNTG_SCREENSHOT_DIR"
                }
                Choice {
                    key: "save"; title: qsTr("Guardar archivo")
                    detail: active ? qsTr("Cada captura se copia y se guarda en la carpeta.")
                                   : qsTr("Las capturas solo se copian al portapapeles.")
                    readonly property bool active: captures.values?.save ?? true
                }
                Choice {
                    key: "edit"; title: qsTr("Editar automáticamente")
                    detail: qsTr("Abre swappy después de cada captura.")
                }
            }
            SettingsSection {
                title: qsTr("Grabaciones")
                FolderRow {
                    id: videos
                    key: "recordDir"; title: qsTr("Carpeta de grabaciones")
                    resolved: captures.values?.recordResolved ?? ""
                    locked: !!captures.values?.recordLocked
                    variable: "MNTG_RECORD_DIR"
                    note: captures.values && !captures.values.recorder
                        ? qsTr("La grabación no está disponible en esta sesión.") : ""
                }
            }
            SettingsSection {
                title: qsTr("Avisos")
                Choice {
                    key: "notify"; title: qsTr("Avisar al terminar")
                    detail: qsTr("Al capturar, reconocer texto o guardar una grabación. Los errores se avisan siempre.")
                }
            }
        }
    }
}
