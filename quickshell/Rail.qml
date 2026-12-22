import QtQuick
import QtQuick.Controls.Basic
import "."
Row {
    id: rail
    required property int level
    required property string title
    required property string glyph
    property bool dimmed: false
    signal setLevel(int percent)
    signal activate()
    signal detail()
    spacing: 8
    height: 42
    Tap { symbol: rail.glyph; hint: rail.title; tint: rail.dimmed ? Ink.muted : Ink.paper; enabled: rail.level >= 0; onClicked: rail.activate() }
    Slider {
        id: slider
        width: rail.width - 150
        height: 38
        enabled: rail.level >= 0
        Accessible.name: rail.title
        from: 0; to: 100; stepSize: 1
        value: Math.max(0, rail.level)
        onMoved: if (!pressed) rail.setLevel(Math.round(value))
        onPressedChanged: if (!pressed && enabled) rail.setLevel(Math.round(value))
        Keys.onPressed: event => { if (event.key === Qt.Key_Home || event.key === Qt.Key_End) { event.accepted = true; rail.setLevel(event.key === Qt.Key_Home ? 0 : 100) } }
        background: Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: slider.leftPadding; width: slider.availableWidth; height: 6
            color: Ink.line
            Rectangle { height: parent.height; width: parent.width * slider.visualPosition; color: rail.dimmed ? Ink.muted : Ink.accent }
        }
        handle: Rectangle {
            x: slider.leftPadding + slider.visualPosition * (slider.availableWidth-width)
            y: (slider.height-height)/2
            width: 6; height: 18; color: slider.visualFocus || slider.pressed ? Ink.accent : Ink.paper
            visible: slider.enabled
        }
    }
    LabelText { text: rail.level < 0 ? "—" : Math.round(slider.value) + "%"; font.family: Ink.mono.name; width: 50; height: 38; horizontalAlignment: Text.AlignRight }
    Tap { symbol: "\ue13a"; hint: qsTr("Detalle de ") + rail.title; onClicked: rail.detail() }
}
