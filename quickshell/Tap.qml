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
    property bool showTooltip: false
    property bool surfaceJoined: false
    property bool outlined: false
    property bool alignLeft: false
    readonly property bool raised: enabled && (hovered || visualFocus)
    readonly property bool light: !surfaceJoined && (selected || down)
    readonly property color pen: light ? Ink.ink : (surfaceJoined && selected ? Ink.accent : tint)
    readonly property int lift: compact ? Ink.paperLiftSmall : Ink.paperLift
    implicitHeight: compact ? 32 : 38
    implicitWidth: Math.max(compact ? 32 : 38, contentItem.implicitWidth + 16)
    font.family: compact ? Ink.mono.name : Ink.regular.name
    hoverEnabled: true
    Accessible.name: hint
    ToolTip.visible: showTooltip && hovered && hint.length > 0
    ToolTip.delay: 650
    ToolTip.text: hint
    opacity: enabled ? 1 : 0.48
    Behavior on opacity {
        enabled: Ink.motion > 0
        NumberAnimation { duration: Ink.motionHover; easing.type: Easing.OutCubic }
    }
    background: Item {
        Rectangle {
            visible: !button.surfaceJoined && (button.raised || button.selected) && !button.down
            x: button.lift; y: button.lift
            width: parent.width; height: parent.height
            radius: Ink.radiusSharp
            color: Ink.shadowInk
        }
        Rectangle {
            visible: !button.surfaceJoined && (button.raised || button.selected) && !button.down
            x: button.lift * 2; y: button.lift * 2
            width: parent.width; height: parent.height
            radius: Ink.radiusSharp
            color: Ink.shadowInk2
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: button.surfaceJoined ? 3 : 0
            visible: button.outlined || button.hovered
            color: button.surfaceJoined
                ? Qt.rgba(Ink.paper.r, Ink.paper.g, Ink.paper.b, 0.08)
                : (button.hovered ? Ink.hover : Ink.tile)
            border.width: button.outlined ? 1 : 0
            border.color: Ink.lineControl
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
            visible: opacity > 0
            opacity: button.light ? 1 : 0
            width: parent.width; height: parent.height
            x: button.down ? 1 : 0; y: x
            border.width: 0
            Behavior on opacity {
                enabled: Ink.motion > 0
                NumberAnimation { duration: Ink.motionPress; easing.type: Easing.OutCubic }
            }
        }
        Rectangle {
            visible: !button.surfaceJoined && opacity > 0
            opacity: button.selected ? 1 : 0
            x: 0; y: parent.height - Ink.selectionBarWidth
            height: Ink.selectionBarWidth; width: parent.width
            color: Ink.selection
            Behavior on opacity {
                enabled: Ink.motion > 0
                NumberAnimation { duration: Ink.motionPress; easing.type: Easing.OutCubic }
            }
        }
    }
    contentItem: Item {
        implicitWidth: row.width
        Row {
            id: row
            x: button.alignLeft ? 10 : (parent.width - width) / 2
            anchors.verticalCenter: parent.verticalCenter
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
