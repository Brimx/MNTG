pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: pane
    required property var preferences
    property var draft: Object.assign({}, preferences)
    signal save(var updated)
    signal cancel()
    signal clearHistory()
    property bool confirmClear: false
    function set(key, value) { draft = Object.assign({}, draft, {[key]:value}) }
    Column {
        anchors.fill: parent; spacing: 6
        Row {
            width: parent.width; spacing: 6
            LabelText { width: parent.width-182; height: 38; text: qsTr("Lanzador"); font.family: Ink.bold.name; font.pixelSize: 20 }
            Tap { width: 88; text: qsTr("Cancelar"); onClicked: pane.cancel() }
            Tap { width: 82; selected: true; text: qsTr("Aplicar"); onClicked: pane.save(pane.draft) }
        }
        Flickable {
            width: parent.width; height: parent.height-46; clip: true; contentHeight: rows.height
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: rows; width: parent.width; spacing: 4
                Repeater {
                    model: [
                        ["default_tab",qsTr("Al abrir"),"recents","az"],
                        ["remember_tab",qsTr("Recordar pestaña")],
                        ["show_descriptions",qsTr("Descripciones")],
                        ["recents_enabled",qsTr("Historial")],
                        ["pin_rows",qsTr("Filas de fijados"),0,2],
                        ["min_rows",qsTr("Mínimo de filas"),1,pane.draft.max_rows],
                        ["max_rows",qsTr("Máximo visible"),pane.draft.min_rows,12]]
                    delegate: Row {
                        id: setting
                        required property var modelData
                        readonly property string field: modelData[0]
                        readonly property var value: pane.draft[field]
                        readonly property bool numeric: typeof value === "number"
                        width: rows.width; spacing: 6
                        LabelText { width: parent.width-166; height: 32; text: setting.modelData[1] }
                        Tap {
                            visible: !setting.numeric; width: 160; compact: true; outlined: true
                            selected: setting.value === true
                            text: setting.field === "default_tab" ? (setting.value === "az" ? "A–Z" : qsTr("Recientes"))
                                : setting.value ? qsTr("Activado") : qsTr("Desactivado")
                            onClicked: pane.set(setting.field,setting.field === "default_tab" ? (setting.value === "az" ? "recents" : "az") : !setting.value)
                        }
                        Repeater {
                            model: setting.numeric ? [-1,0,1] : []
                            Tap {
                                required property int modelData
                                compact: true; outlined: !!modelData; width: modelData ? 48 : 52
                                text: modelData === 0 ? String(setting.value) : modelData > 0 ? "+" : "−"
                                enabled: modelData < 0 ? setting.value > setting.modelData[2] : modelData > 0 && setting.value < setting.modelData[3]
                                onClicked: {
                                    pane.set(setting.field,setting.value+modelData)
                                    if (setting.field === "pin_rows") pane.set("show_pins",pane.draft.pin_rows > 0)
                                }
                            }
                        }
                    }
                }
                Tap { text: pane.confirmClear ? qsTr("Confirmar borrado") : qsTr("Vaciar recientes")
                    tint: Ink.alert; onClicked: if (pane.confirmClear) pane.clearHistory(); else pane.confirmClear = true }
            }
        }
    }
}
