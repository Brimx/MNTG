pragma ComponentBehavior: Bound
import QtQuick
import "."

Column {
    id: card
    required property var entry
    property bool toast: false
    property bool expanded: false
    readonly property var notice: entry?.notice
    readonly property var actions: notice?.actions ?? []
    spacing: 4
    Item {
        width: parent.width; height: Math.max(30, title.implicitHeight)
        LabelText {
            id: title
            width: parent.width - (card.toast ? 0 : 86)
            anchors.verticalCenter: parent.verticalCenter
            font.family: Ink.bold.name; font.pixelSize: 16
            wrapMode: Text.Wrap; maximumLineCount: card.expanded ? 12 : 2
            text: card.notice?.summary || qsTr("Aviso")
        }
        LabelText {
            visible: !card.toast
            anchors.right: close.left; anchors.rightMargin: 5; height: parent.height
            text: card.entry ? Qt.formatTime(card.entry.time, "hh:mm") : ""
            font.family: Ink.mono.name; color: Ink.muted; font.pixelSize: 12
        }
        Tap {
            id: close; visible: !card.toast; compact: true
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: "×"; hint: qsTr("Descartar %1").arg(title.text)
            objectName: card.toast ? "" : "dismiss-" + card.entry?.id
            onClicked: card.notice?.dismiss()
        }
    }
    LabelText {
        id: body; width: parent.width; visible: !!text
        text: card.notice?.body ?? ""; color: Ink.muted
        wrapMode: Text.Wrap; maximumLineCount: card.expanded ? 100 : card.toast ? 2 : 3
    }
    Flow {
        width: parent.width; spacing: 5
        visible: !card.toast && (card.actions.length || more.visible)
        Repeater {
            model: card.toast ? [] : card.actions
            Tap {
                required property var modelData
                compact: true; outlined: true
                objectName: "action-" + card.entry?.id + "-" + modelData.identifier
                text: (modelData.text || qsTr("Abrir")).slice(0, Math.max(8, Math.floor((card.width-24)/9)))
                hint: modelData.text || qsTr("Abrir")
                onClicked: modelData.invoke()
            }
        }
        Tap {
            id: more; compact: true; visible: card.expanded || body.truncated || title.truncated
            text: card.expanded ? qsTr("Contraer") : qsTr("Leer más")
            onClicked: card.expanded = !card.expanded
        }
    }
}
