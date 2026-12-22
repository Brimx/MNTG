import QtQuick
import "."
Item {
    id: item
    required property string title
    required property string subtitle
    required property string glyph
    property bool active: false
    property bool split: false
    property bool toggleable: true
    signal run()
    signal more()
    height: 64
    Tap {
        id: main
        anchors.fill: parent
        anchors.rightMargin: item.split ? 36 : 0
        selected: item.active
        outlined: true
        hint: item.title + " · " + item.subtitle
        Accessible.checkable: item.toggleable
        Accessible.checked: item.active
        onClicked: item.run()
        contentItem: Item {
            LabelText { x: 11; height: parent.height; font.family: Ink.icons.name; font.pixelSize: 22; text: item.glyph; color: main.pen }
            Column {
                x: 42; width: parent.width - 46; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                LabelText { width: parent.width; text: item.title; color: main.pen; font.pixelSize: 15; font.family: Ink.notch.name }
                LabelText { width: parent.width; text: item.subtitle; color: main.light ? "#4d483d" : Ink.muted; font.pixelSize: 12 }
            }
        }
    }
    Tap {
        visible: item.split; width: 36; height: parent.height; anchors.right: parent.right
        selected: item.active; outlined: true
        hint: qsTr("Detalles de ") + item.title
        symbol: "\ue13a"
        onClicked: item.more()
        Rectangle { width: 1; height: 26; anchors.verticalCenter: parent.verticalCenter; color: item.active ? "#b5ad99" : Ink.line }
    }
}
