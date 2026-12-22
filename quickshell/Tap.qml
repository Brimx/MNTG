import QtQuick
import QtQuick.Controls.Basic
import "."

AbstractButton {
    id: button
    property string symbol: ""
    property bool selected: false
    property bool compact: false
    property color tint: Ink.paper
    property string hint: text
    property bool outlined: false
    readonly property bool raised: enabled && (hovered || visualFocus)
    readonly property bool light: selected || visualFocus || down
    readonly property color pen: light ? Ink.ink : tint
    readonly property int lift: compact ? Ink.paperLiftSmall : Ink.paperLift
    implicitHeight: compact ? 32 : 38
    implicitWidth: Math.max(compact ? 32 : 38, contentItem.implicitWidth + 16)
    font.family: compact ? Ink.mono.name : Ink.regular.name
    hoverEnabled: true
    Accessible.name: hint
    ToolTip.visible: hovered && hint.length > 0
    ToolTip.delay: 650
    ToolTip.text: hint
    opacity: enabled ? 1 : 0.48
    background: Item {
        Rectangle {
            visible: (button.raised || button.selected) && !button.down
            x: button.lift; y: button.lift
            width: parent.width; height: parent.height
            color: Ink.shadowInk
        }
        Rectangle {
            visible: (button.raised || button.selected) && !button.down && !button.compact
            x: button.lift * 2; y: button.lift * 2
            width: parent.width; height: parent.height
            color: Ink.shadowInk2
        }
        Rectangle {
            anchors.fill: parent
            visible: button.outlined || button.hovered
            color: button.hovered ? Ink.hover : Ink.tile
            border.width: button.outlined ? 1 : 0
            border.color: Ink.line
            radius: Ink.radiusSharp
            Behavior on color { ColorAnimation { duration: Ink.motionHover } }
        }
        Rectangle {
            visible: button.visualFocus
            x: -Ink.focusRingOffset; y: -Ink.focusRingOffset
            width: parent.width + Ink.focusRingOffset * 2
            height: parent.height + Ink.focusRingOffset * 2
            color: "transparent"
            border.width: Ink.focusRingWidth
            border.color: Ink.focusColor
            radius: Ink.radiusSharp
        }
        Paper {
            // Switch the background and its contrasting text in the same frame.
            visible: button.light
            width: parent.width; height: parent.height
            x: button.down ? 1 : 0; y: x
            border.width: 0
        }
        Rectangle {
            visible: button.selected
            x: 0; y: parent.height - Ink.selectionBarWidth
            height: Ink.selectionBarWidth; width: parent.width
            color: Ink.selection
        }
    }
    contentItem: Item {
        implicitWidth: row.width
        Row {
            id: row
            anchors.centerIn: parent
            anchors.verticalCenterOffset: button.down ? 1 : 0
            spacing: 7
            LabelText {
                visible: !!button.symbol; text: button.symbol; color: button.pen
                font.family: Ink.icons.name; font.pixelSize: button.compact ? 17 : 20
                height: button.height
            }
            LabelText {
                visible: !!button.text; text: button.text; color: button.pen
                font.pixelSize: button.compact ? 13 : 14; height: button.height
                font.family: button.font.family
            }
        }
    }
}
