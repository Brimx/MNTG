pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: pane
    required property var controller
    required property var desktop
    property bool savingTexture: false
    property string textureError: ""
    readonly property var textureService: textureWorker.item
    signal leave()
    readonly property AppearanceEditor panel: editor.item as AppearanceEditor
    readonly property bool dirty: !!panel?.dirty
    function back() {
        if (!panel?.enlarged) return false
        panel.enlarged = false
        return true
    }
    function discard() {
        editor.active = false
        editor.active = true
    }
    function reveal(term) {
        if (term.toLowerCase().includes("movimiento")) motion.forceActiveFocus()
        else if (/textura|intensidad/i.test(term)) normalTexture.forceActiveFocus()
        else panel?.reveal(term)
    }
    function setTexture(level) {
        savingTexture = true
        textureError = ""
        textureService.send({kind:"settings",action:"texture",level})
    }
    Loader { id: textureWorker; sourceComponent: pane.desktop.pickerService }
    Connections {
        target: textureWorker.item
        function onResult(req,data) {
            pane.savingTexture = false
            if (data?.level) Ink.textureIntensity = data.level
            else pane.textureError = qsTr("No se pudo guardar la intensidad.")
        }
    }
    ScrollView {
        id: scroll
        anchors.fill: parent; clip: true
        contentWidth: Math.max(654,availableWidth)
        contentHeight: Math.max(590,availableHeight)
        Item {
            width: scroll.contentWidth; height: scroll.contentHeight
            Loader {
                id: editor; y: textureControls.height + 10; width: parent.width; height: parent.height-y-46
                sourceComponent: AppearanceEditor {
                    controller: pane.controller
                    embedded: true
                    onDismiss: pane.discard()
                    onLeave: pane.leave()
                }
            }
            Flow {
                id: textureControls
                x: 4; width: scroll.availableWidth-8; spacing: 8
                LabelText { width: 176; height: 32; text: qsTr("Intensidad de textura") }
                Tap {
                    compact: true; outlined: true; enabled: !pane.savingTexture
                    text: qsTr("Suave"); selected: Ink.textureIntensity === "subtle"
                    onClicked: pane.setTexture("subtle")
                }
                Tap {
                    id: normalTexture; compact: true; outlined: true; enabled: !pane.savingTexture
                    text: qsTr("Media"); selected: Ink.textureIntensity === "normal"
                    onClicked: pane.setTexture("normal")
                }
                Tap {
                    compact: true; outlined: true; enabled: !pane.savingTexture
                    text: qsTr("Intensa"); selected: Ink.textureIntensity === "vivid"
                    onClicked: pane.setTexture("vivid")
                }
                LabelText { height: 32; visible: !!pane.textureError; text: pane.textureError; color: Ink.alert }
            }
            LabelText { x: 4; height: 36; y: parent.height-36; text: qsTr("Reducir movimiento en MNTG") }
            Tap {
                id: motion; anchors.right: parent.right; anchors.bottom: parent.bottom; outlined: true
                selected: Ink.motion === 0
                enabled: !Qt.application.arguments.includes("--reduced-motion")
                text: selected ? qsTr("Activado") : qsTr("Desactivado")
                onClicked: Ink.reduceMotion = !Ink.reduceMotion
            }
        }
    }
}
