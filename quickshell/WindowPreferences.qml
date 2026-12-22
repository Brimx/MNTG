pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

ScrollView {
    id: prefs
    required property var host
    contentWidth: availableWidth
    clip: true
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
    function change(key, value) {
        const draft = Object.assign({}, host.values)
        draft[key] = value
        host.values = draft
    }
    Column {
        width: prefs.availableWidth; spacing: 6
        Rectangle {
            width: parent.width; height: 66; color: Ink.ink
            Rectangle {
                anchors.centerIn: parent
                width: parent.width * .65; height: 50
                radius: prefs.host.values.rounding
                border.width: prefs.host.values.border; border.color: Ink.accent
                color: Ink.tile
                LabelText { anchors.centerIn: parent; text: qsTr("Vista previa") }
            }
        }
        Repeater {
            model: [["rounding",qsTr("Esquinas"),30],["border",qsTr("Borde"),6]]
            Row {
                id: line
                required property var modelData
                readonly property int amount: prefs.host.values[modelData[0]]
                width: parent.width
                LabelText { width: parent.width-132; height: 32; text: line.modelData[1] }
                Tap { compact: true; outlined: true; text: "−"; hint: qsTr("Reducir %1").arg(line.modelData[1]); enabled: line.amount>0; onClicked: prefs.change(line.modelData[0], line.amount-1) }
                LabelText { width: 68; height: 32; horizontalAlignment: Text.AlignHCenter; text: line.amount+" px" }
                Tap { compact: true; outlined: true; text: "+"; hint: qsTr("Aumentar %1").arg(line.modelData[1]); enabled: line.amount<line.modelData[2]; onClicked: prefs.change(line.modelData[0], line.amount+1) }
            }
        }
        component Toggles: Grid {
            required property var choices
            id: switches
            columns: 2; spacing: 6
            Repeater {
                model: switches.choices
                Toggle {
                    required property var modelData
                    objectName: "window-" + modelData[0]
                    width: (switches.width-6)/2
                    active: !!prefs.host.values[modelData[0]]
                    text: modelData[1]
                    onClicked: prefs.change(modelData[0], active ? 0 : 1)
                }
            }
        }
        Toggles { width: parent.width; choices: [["shadow",qsTr("Sombra")],["blur",qsTr("Desenfoque")]] }
        FadeHairline { width: parent.width }
        LabelText {
            width: parent.width; wrapMode: Text.Wrap; color: Ink.muted; font.pixelSize: 13
            text: qsTr("Enviar ventanas nuevas a su espacio especial")
        }
        Toggles {
            width: parent.width
            choices: [["music",qsTr("Música")],["communication",qsTr("Comunicación")],
                      ["todo",qsTr("Tareas")],["sysmon",qsTr("Monitor")]]
        }
        LabelText { width: parent.width; wrapMode: Text.Wrap; font.pixelSize: 12; color: Ink.muted; text: qsTr("Al aplicar se recarga Hyprland en la sesión de MNTG.") }
        Row {
            width: parent.width; spacing: 5
            Tap { width: (parent.width-10)/3; compact: true; text: qsTr("Volver"); onClicked: prefs.host.back() }
            Tap { width: (parent.width-10)/3; compact: true; outlined: true; text: qsTr("Restaurar"); onClicked: prefs.host.values = prefs.host.defaults }
            Tap { objectName: "applyWindows"; width: (parent.width-10)/3; compact: true; selected: true; text: qsTr("Aplicar"); onClicked: prefs.host.send("apply") }
        }
    }
}
