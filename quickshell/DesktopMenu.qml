pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: menu
    required property Component service
    readonly property var adapter: backend.item
    required property string outputName
    required property bool barVisible
    signal dismiss()
    signal chosen(string action)
    property bool editing: false
    property bool busy: false
    property var values: null
    property var original: null
    property var defaults: null
    property string message: ""
    readonly property var entries: [
        ["terminal",qsTr("Abrir terminal")], ["folder",qsTr("Abrir carpeta")],
        ["overview",qsTr("Ver espacios")], ["wallpaper",qsTr("Cambiar fondo…")],
        ["random",qsTr("Previsualizar fondo aleatorio")], ["appearance",qsTr("Apariencia…")],
        ["windows",qsTr("Ventanas y reglas…")], ["displays",qsTr("Pantallas…")],
        ["bar",qsTr("Barra fija")], ["settings",qsTr("Ajustes…")]
    ]
    implicitWidth: editing ? 362 : 288
    implicitHeight: (editing ? 414 : 412) + (message ? 42 : 0)
    focus: true
    function place(pos, size, extent, min) {
        return Math.max(min, Math.min(extent-size, pos+size <= extent ? pos : pos-size))
    }
    function send(action) {
        if (busy) return
        message = ""
        busy = true
        adapter.send({kind:"desktop", action, values, original})
    }
    function activate(action) {
        if (busy) return
        if (action === "windows") send("status")
        else if (action === "terminal" || action === "folder") send(action)
        else chosen(action)
    }
    function back() {
        if (editing && !busy) {
            editing = false
            message = ""
            rows.forceActiveFocus()
        } else dismiss()
    }
    Keys.onEscapePressed: back()
    Loader { id: backend; sourceComponent: menu.service }
    Connections {
        target: backend.item
        function onResult(request, data) {
            if (request.kind !== "desktop") return
            menu.busy = false
            if (!data) { menu.message = qsTr("No se pudo completar la acción. Revisa la sesión de MNTG."); return }
            if (request.action !== "status") { menu.dismiss(); return }
            menu.original = data.values
            menu.defaults = data.defaults
            menu.values = data.values
            menu.editing = true
            editor.forceActiveFocus()
        }
    }
    Rectangle {
        x: Ink.paperLift; y: Ink.paperLift
        width: parent.width; height: parent.height
        radius: Ink.radiusSharp; color: Ink.shadowInk
    }
    Rectangle {
        x: Ink.paperLift * 2; y: Ink.paperLift * 2
        width: parent.width; height: parent.height
        radius: Ink.radiusSharp; color: Ink.shadowInk2
    }
    InkSurface { anchors.fill: parent; pattern: "seigaiha"; border.color: Ink.lineControl }
    Paper {
        width: parent.width; height: 40
        LabelText {
            x: 14; width: parent.width-28; height: parent.height
            text: menu.editing ? qsTr("Ventanas y reglas") : qsTr("Escritorio  ·  %1").arg(menu.outputName)
            font.family: Ink.bold.name; font.pixelSize: 16; color: Ink.ink
        }
    }
    ListView {
        id: rows
        x: 6; y: 46; width: parent.width-12; height: parent.height-y-6-(menu.message ? 42 : 0)
        visible: !menu.editing; enabled: !menu.busy
        clip: true; focus: true; keyNavigationWraps: true; currentIndex: 0
        model: menu.entries
        Keys.onReturnPressed: menu.activate(menu.entries[currentIndex][0])
        Keys.onEnterPressed: menu.activate(menu.entries[currentIndex][0])
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Home) currentIndex = 0
            else if (event.key === Qt.Key_End) currentIndex = count-1
            else return
            event.accepted = true
        }
        delegate: AbstractButton {
            id: option
            required property var modelData
            required property int index
            width: rows.width; height: 36
            focusPolicy: Qt.NoFocus
            objectName: "desktop-" + modelData[0]
            text: modelData[1]
            Accessible.role: Accessible.MenuItem
            onHoveredChanged: if (hovered) rows.currentIndex = index
            onClicked: menu.activate(modelData[0])
            background: Rectangle {
                color: option.ListView.isCurrentItem ? Ink.hover : "transparent"
                Rectangle { visible: option.ListView.isCurrentItem; width: 3; height: parent.height; color: Ink.accent }
                Rectangle { visible: [3,6,9].includes(option.index); height: 1; width: parent.width; color: Ink.line }
            }
            contentItem: LabelText {
                leftPadding: 10; text: option.text
                LabelText {
                    anchors.right: parent.right; anchors.rightMargin: 10; height: parent.height
                    color: Ink.accent
                    text: option.modelData[0] === "bar" ? (menu.barVisible ? "✓" : "–")
                          : option.modelData[0] === "windows" ? "›" : ""
                }
            }
        }
    }
    Loader {
        id: editor
        x: 12; y: 48; width: parent.width-24; height: parent.height-y-10-(menu.message ? 42 : 0)
        active: menu.editing; enabled: !menu.busy
        sourceComponent: WindowPreferences { host: menu }
    }
    LabelText {
        x: 12; width: parent.width-24; height: 42; anchors.bottom: parent.bottom
        visible: !!menu.message; text: menu.message; color: Ink.alert; wrapMode: Text.Wrap
    }
}
