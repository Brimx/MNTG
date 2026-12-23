pragma ComponentBehavior: Bound
import QtQuick
import "."

// Overlay visual. La región de entrada se calcula antes de este paso.
Repeater {
    id: overlay
    required property var contacts
    property real syncOpacity: 1
    model: contacts.length
    delegate: Rectangle {
        required property int index
        readonly property var contact: overlay.contacts[index]
        visible: !!contact && overlay.syncOpacity > 0
        z: 5
        width: Math.min(88, (contact?.width ?? 12) - 12)
        height: 3
        x: Math.round((contact?.x ?? 0) + ((contact?.width ?? 0) - width) / 2)
        y: (contact?.y ?? 0) - 1
        opacity: (contact?.progress ?? 0) * overlay.syncOpacity
        color: Ink.glassPanel
        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 1
            color: Ink.focusColor
        }
    }
}
