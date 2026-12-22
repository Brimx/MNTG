pragma ComponentBehavior: Bound
import QtQuick

// Overlay visual. La región de entrada se calcula antes de este paso.
Repeater {
    id: overlay
    required property var contacts
    model: contacts.length
    delegate: Rectangle {
        required property int index
        readonly property var contact: overlay.contacts[index]
        visible: !!contact
        z: 5
        width: Math.min(88, (contact?.width ?? 12) - 12)
        height: 4
        x: Math.round((contact?.x ?? 0) + ((contact?.width ?? 0) - width) / 2)
        y: (contact?.y ?? 0) - 2
        opacity: contact?.progress ?? 0
        color: "#151820"
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            color: "#ffffff"
        }
    }
}
