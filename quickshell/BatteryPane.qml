pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."
Column {
    id: pane
    required property var backend
    required property var charge
    property int draft: charge.limit
    // En Ajustes el límite es una sección más; en Control, un rótulo compacto.
    property bool sectioned: false
    spacing: 15
    function reset() { draft = charge.limit }
    onVisibleChanged: reset()
    Connections {
        target: pane.charge
        function onLimitChanged() { pane.reset() }
    }
    Paper {
        width: parent.width; height: 96
        LabelText { x: 15; y: 8; font.pixelSize: 34; font.family: Ink.bold.name; color: Ink.ink; text: pane.backend.battery < 0 ? "—" : pane.backend.battery+"%" }
        LabelText {
            x: 16; y: 52; color: Ink.ink
            text: (pane.backend.charging ? qsTr("Cargando") : qsTr("Batería"))
                + (pane.backend.batteryRemaining ? "  ·  " + pane.backend.batteryRemaining : "")
        }
        LabelText {
            visible: !!pane.backend.batteryRemaining
            x: 16; y: 72; color: "#4d483d"; font.family: Ink.mono.name; font.pixelSize: 11
            text: pane.backend.charging ? qsTr("Tiempo estimado para carga completa") : qsTr("Tiempo restante estimado")
        }
        LabelText { anchors.right: parent.right; anchors.rightMargin: 16; y: 18; color: Ink.ink; text: pane.backend.profile }
        LabelText { anchors.right: parent.right; anchors.rightMargin: 16; y: 52; color: Ink.ink; text: pane.charge.limit > 0 ? qsTr("Límite actual  ") + pane.charge.limit+"%" : qsTr("Sin límite detectable") }
    }
    SettingsSection { visible: pane.sectioned; title: qsTr("Límite de carga") }
    LabelText { visible: !pane.sectioned; text: qsTr("Límite de carga"); font.pixelSize: 17; font.bold: true }
    Row {
        spacing: 6; enabled: pane.charge.available && !pane.charge.busy
        Repeater {
            model: [60,80,100]
            Tap {
                required property int modelData
                width: (pane.width-12)/3; outlined: true; selected: pane.draft === modelData
                text: modelData + "%"
                onClicked: pane.draft = modelData
            }
        }
    }
    Row {
        spacing: 8
        Slider {
            width: pane.width-66; height: 32; from: 20; to: 100; stepSize: 1
            value: pane.draft
            enabled: pane.charge.available && !pane.charge.busy
            Accessible.name: qsTr("Límite de carga")
            onMoved: pane.draft = Math.round(value)
            background: Rectangle { x: parent.leftPadding; y: 13; width: parent.availableWidth; height: 6; color: Ink.line
                Rectangle { width: parent.width * parent.parent.visualPosition; height: 6; color: Ink.stock } }
            handle: Rectangle { x: parent.leftPadding + parent.visualPosition*(parent.availableWidth-width); y: 7; width: 6; height: 18; color: Ink.accent }
        }
        LabelText { height: 32; font.family: Ink.mono.name; text: pane.draft > 0 ? pane.draft + "%" : "—" }
    }
    LabelText {
        width: parent.width; maximumLineCount: 3; wrapMode: Text.Wrap; color: Ink.muted
        text: pane.charge.message || (pane.charge.available ? qsTr("El límite se aplica al equipo y se mantiene al cambiar de sesión.") : qsTr("Control de carga no disponible en este equipo."))
    }
    Row {
        spacing: 6
        Tap { width: (pane.width-6)/2; text: qsTr("Cancelar"); outlined: true; enabled: !pane.charge.busy && pane.draft !== pane.charge.limit; onClicked: pane.reset() }
        Tap {
            objectName: "applyCharge"
            width: (pane.width-6)/2; outlined: true
            enabled: pane.charge.available && !pane.charge.busy && pane.draft !== pane.charge.limit
            text: pane.charge.busy ? qsTr("Verificando…") : qsTr("Aplicar")
            onClicked: pane.charge.applyLimit(pane.draft)
        }
    }
}
