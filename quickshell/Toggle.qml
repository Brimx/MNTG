pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

// Interruptor MNTG: caja 36 × 18, móvil 12, radio 3 y recorrido 120 ms.
// Es controlado: el estado vive en `active` y el clic solo notifica.
AbstractButton {
    id: root
    property bool active: false
    property string accessibleName: ""
    property bool onPaper: false
    readonly property color ink: onPaper ? Ink.ink : Ink.paper
    readonly property color borderOff: onPaper ? "#a19b8e" : Ink.muted
    readonly property color thumbOff: onPaper ? "#56534e" : Ink.muted
    checkable: false
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    opacity: enabled ? 1 : 0.45
    implicitWidth: text.length > 0 ? label.implicitWidth + row.spacing + box.width : box.width
    implicitHeight: Math.max(28, label.implicitHeight)
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: active
    Accessible.name: accessibleName.length > 0 ? accessibleName : text

    Row {
        id: row
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        LabelText {
            id: label
            visible: root.text.length > 0
            width: visible ? Math.max(0, row.width - box.width - row.spacing) : 0
            height: root.height
            text: root.text
            color: root.ink
            font.pixelSize: 13
            elide: Text.ElideRight
        }

        Item {
            id: box
            width: 36
            height: 18
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
                id: track
                anchors.fill: parent
                radius: Ink.radiusSharp
                color: Ink.ink
                border.width: 1
                border.color: root.active ? Ink.accent : root.borderOff
                Behavior on border.color { ColorAnimation { duration: Ink.motionHover } }
            }

            Rectangle {
                id: thumb
                width: 12
                height: 12
                y: 2
                x: root.active ? 20 : 2
                radius: Ink.radiusSharp
                color: root.active ? Ink.accent : root.thumbOff
                Behavior on x {
                    NumberAnimation { duration: Ink.motionHover; easing.type: Easing.OutCubic }
                }
                Behavior on color { ColorAnimation { duration: Ink.motionHover } }
            }

            Rectangle {
                visible: root.visualFocus
                x: -Ink.focusRingOffset
                y: -Ink.focusRingOffset
                width: parent.width + Ink.focusRingOffset * 2
                height: parent.height + Ink.focusRingOffset * 2
                color: "transparent"
                border.width: Ink.focusRingWidth
                border.color: Ink.focusColor
                radius: Ink.radiusSharp
            }
        }
    }
}
