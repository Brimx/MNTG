pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."
Item {
    id: pane
    required property var backend
    required property string kind
    property string selectedKey: ""
    readonly property bool wireless: kind === "wifi"
    readonly property bool powered: wireless ? backend.wifiOn : backend.btOn
    readonly property var rows: powered ? (wireless ? backend.wifiRows : backend.btRows) : []
    readonly property var chosen: rows.find(row => row.key === selectedKey) || null
    readonly property bool prompt: !!chosen && wireless && chosen.secured && !chosen.known && !chosen.connected && !chosen.unsupported
    function clearSelection() {
        selectedKey = ""
        secret.clear()
        reveal.checked = false
    }
    function choose(key) {
        clearSelection()
        selectedKey = key
        if (prompt && !chosen.known) secret.forceActiveFocus()
    }
    function submit() {
        if (!chosen || chosen.unsupported) return
        let rejected = false
        try {
            rejected = backend.link(kind, selectedKey, prompt ? secret.text : "") === false
        } finally {
            if (!rejected) {
                secret.clear()
                reveal.checked = false
            }
        }
    }
    onChosenChanged: if (!chosen) clearSelection()
    onVisibleChanged: if (!visible) clearSelection()
    implicitHeight: 355
    Row {
        spacing: 6
        Tap {
            width: pane.width - refresh.width - 6
            selected: pane.powered
            symbol: pane.wireless ? "\ue4ea" : "\ue0da"
            text: pane.powered ? qsTr("Activado") : qsTr("Desactivado")
            outlined: true
            onClicked: pane.wireless ? pane.backend.toggleWifi() : pane.backend.toggleBt()
        }
        Tap {
            id: refresh; symbol: "\ue094"; outlined: true; enabled: pane.powered && !pane.backend.scanning
            text: pane.backend.scanning ? qsTr("Buscando…") : qsTr("Actualizar")
            onClicked: pane.backend.scan(pane.kind)
        }
    }
    ListView {
        id: list
        y: 50; width: parent.width
        height: footer.y - y - 8
        clip: true
        spacing: 3
        model: pane.rows
        ScrollBar.vertical: ScrollBar {}
        LabelText {
            anchors.centerIn: parent; visible: !list.count
            text: !pane.powered ? qsTr("Activa la conexión para buscar") : pane.backend.scanning ? qsTr("Buscando…") : qsTr("Sin resultados")
            color: Ink.muted
        }
        delegate: Tap {
            id: result
            required property var modelData
            width: list.width; height: 44
            hint: modelData.name
            selected: pane.selectedKey === modelData.key
            onClicked: pane.choose(modelData.key)
            contentItem: Item {
                LabelText { x: 10; height: parent.height; color: result.pen; font.family: Ink.icons.name; font.pixelSize: 19
                    text: !pane.wireless ? "\ue0da" : result.modelData.strength > 65 ? "\ue4ea" : result.modelData.strength > 35 ? "\ue4ee" : "\ue4ec" }
                LabelText { x: 42; width: parent.width - 164; height: parent.height; color: result.pen; text: result.modelData.name }
                LabelText { anchors.right: parent.right; anchors.rightMargin: 10; height: parent.height; color: result.light ? Ink.ink : Ink.muted; font.pixelSize: 12
                    text: result.modelData.connected ? qsTr("✓ Conectado") : result.modelData.known ? (pane.wireless ? qsTr("Guardada") : qsTr("Vinculado")) : pane.wireless ? (result.modelData.secured ? qsTr("Protegida") : qsTr("Abierta")) : qsTr("Nuevo") }
            }
        }
    }
    Column {
        id: footer
        width: parent.width; anchors.bottom: parent.bottom; spacing: 8
        LabelText {
            width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; color: Ink.muted; font.pixelSize: 13
            text: pane.chosen?.unsupported ? (pane.wireless ? qsTr("Esta red requiere configuración avanzada.") : qsTr("Dispositivo bloqueado")) : pane.backend.linkMessage || (pane.chosen ? pane.chosen.name : qsTr("Selecciona una conexión"))
        }
        Row {
            width: parent.width; visible: pane.prompt; spacing: 6
            TextField {
                id: secret; objectName: "secret"
                width: parent.width-44; height: 38; color: Ink.paper
                echoMode: reveal.checked ? TextInput.Normal : TextInput.Password
                inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData | Qt.ImhNoAutoUppercase
                placeholderText: pane.chosen?.known ? qsTr("Usar clave guardada") : qsTr("Contraseña")
                placeholderTextColor: Ink.muted
                Accessible.name: qsTr("Contraseña de Wi-Fi")
                background: Rectangle { color: Ink.ink; border.color: secret.activeFocus ? Ink.stock : Ink.line }
                onAccepted: if (apply.enabled) pane.submit()
            }
            Tap { id: reveal; width: 38; checkable: true; symbol: checked ? "\ue224" : "\ue220"; hint: qsTr("Mostrar contraseña"); outlined: true }
        }
        Tap {
            id: apply; objectName: "link"; width: parent.width; visible: !!pane.chosen
            enabled: !!pane.chosen && !pane.chosen.unsupported && (!pane.prompt || pane.chosen.known || secret.text.length > 0)
            outlined: true
            text: pane.chosen?.connected ? qsTr("Desconectar") : !pane.wireless && !pane.chosen?.known ? qsTr("Vincular dispositivo") : qsTr("Conectar")
            onClicked: pane.submit()
        }
    }
}
