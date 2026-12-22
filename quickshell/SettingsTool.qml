pragma ComponentBehavior: Bound
import QtQuick
import "."

Column {
    id: tool
    required property string name
    required property string label
    required property var desktop
    readonly property var backend: worker.item
    property bool busy: false
    property bool unavailable: false
    spacing: 6
    Tap {
        width: parent.width; outlined: true; enabled: !tool.busy
        text: tool.label
        onClicked: {
            tool.busy = true
            tool.backend.send({kind:"settings",action:"tool",name:tool.name})
        }
    }
    LabelText {
        width: parent.width; visible: tool.unavailable
        text: qsTr("No se pudo abrir la herramienta en esta sesión."); color: Ink.alert; wrapMode: Text.Wrap
    }
    Loader { id: worker; sourceComponent: tool.desktop.pickerService }
    Connections {
        target: worker.item
        function onResult(req,data) { tool.busy = false; tool.unavailable = !data?.opened }
    }
}
