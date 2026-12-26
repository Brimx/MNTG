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
    // Quickshell entrega rutas, file:// o image://; una ruta suelta se resolvería contra el QML.
    readonly property string picture: {
        const raw = notice?.image ?? ""
        return raw.startsWith("/") ? "file://" + encodeURI(raw).replace(/#/g, "%23").replace(/\?/g, "%3F") : raw
    }
    // No usar visible de un hijo: es la visibilidad efectiva y se quedaría en falso.
    readonly property bool hasPicture: !!picture && thumbnail.status !== Image.Error
    signal actionInvoked()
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
    Item {
        visible: !!body.text || card.hasPicture
        width: parent.width
        height: Math.max(card.hasPicture ? frame.height + Ink.paperLiftSmall : 0, body.text ? body.implicitHeight : 0)
        Item {
            id: frame
            visible: card.hasPicture
            width: 96; height: 64
            Rectangle {
                x: Ink.paperLiftSmall; y: x; width: parent.width; height: parent.height
                radius: Ink.radiusSharp; color: Ink.shadowInk
            }
            Rectangle {
                anchors.fill: parent; radius: Ink.radiusSharp; color: Ink.paper
                Rectangle {
                    anchors.fill: parent; anchors.margins: 3; color: Ink.ink
                    Image {
                        id: thumbnail
                        objectName: (card.toast ? "toast-thumbnail-" : "thumbnail-") + card.entry?.id
                        anchors.fill: parent
                        asynchronous: true; cache: false
                        sourceSize: Qt.size(180, 116); fillMode: Image.PreserveAspectFit
                        source: card.picture
                        Accessible.role: Accessible.Graphic
                        Accessible.name: qsTr("Miniatura de %1").arg(title.text)
                    }
                }
            }
        }
        LabelText {
            id: body; visible: !!text
            x: card.hasPicture ? frame.width + 10 : 0; width: parent.width - x
            text: card.notice?.body ?? ""; color: Ink.muted
            wrapMode: Text.Wrap; maximumLineCount: card.expanded ? 100 : card.toast ? 2 : 3
        }
    }
    Flow {
        width: parent.width; spacing: 5
        visible: card.actions.length > 0 || more.visible
        Repeater {
            model: card.actions
            Tap {
                required property var modelData
                compact: true; outlined: true
                objectName: (card.toast ? "toast-action-" : "action-") + card.entry?.id + "-" + modelData.identifier
                text: (modelData.text || qsTr("Abrir")).slice(0, Math.max(8, Math.floor((card.width-24)/9)))
                hint: modelData.text || qsTr("Abrir")
                // invoke() puede descartar el aviso y destruir este botón.
                onClicked: { const owner = card; modelData.invoke(); owner.actionInvoked() }
            }
        }
        Tap {
            id: more; compact: true; visible: !card.toast && (card.expanded || body.truncated || title.truncated)
            text: card.expanded ? qsTr("Contraer") : qsTr("Leer más")
            onClicked: card.expanded = !card.expanded
        }
    }
}
