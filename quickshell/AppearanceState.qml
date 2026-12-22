import QtQuick
import "."

Item {
    property bool randomPreview: false
    id: root
    required property Component service
    property var applied: ({revision:0, mode:"Tinta", overrides:{}})
    property bool busy: false
    signal completed(string action, bool success)
    function submit(action, values = {}) {
        if (busy) return
        busy = true
        worker.item.send(Object.assign({kind:"appearance", action, revision:applied.revision}, values))
    }
    Loader { id: worker; sourceComponent: root.service }
    Connections {
        target: worker.item
        function onResult(req, data) {
            if (data) {
                root.applied = data
                Ink.committed = data
            }
            root.busy = false
            root.completed(req.action, !!data)
        }
    }
    Component.onCompleted: submit("status")
}
