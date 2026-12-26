import QtQuick
import "."

// Fila de Ajustes: nombre a la izquierda y control al lado; si no cabe, debajo.
Item {
    id: row
    property string title: ""
    property string detail: ""
    property color detailColor: Ink.muted
    default property alias controls: slot.data
    readonly property real natural: {
        let total = 0
        for (const child of slot.children) if (child.width > 0) total += child.width + slot.spacing
        return Math.max(0, total - slot.spacing)
    }
    readonly property bool stacked: natural > width * 0.62
    width: parent?.width ?? 0
    implicitHeight: (stacked ? labels.height + slot.height + 6 : Math.max(labels.height, slot.height)) + 18

    Column {
        id: labels
        y: row.stacked ? 9 : (row.height - height) / 2
        width: row.stacked ? row.width : Math.max(0, row.width - slot.width - 16)
        spacing: 2
        LabelText { width: parent.width; text: row.title; wrapMode: Text.Wrap }
        LabelText {
            width: parent.width; visible: !!row.detail; text: row.detail
            color: row.detailColor; font.pixelSize: 13; wrapMode: Text.Wrap
        }
    }
    Flow {
        id: slot
        spacing: 6
        width: row.stacked ? row.width : row.natural
        x: row.width - (row.stacked ? row.width : row.natural)
        y: row.stacked ? labels.y + labels.height + 6 : (row.height - height) / 2
    }
    Rectangle {
        anchors.bottom: parent.bottom; width: parent.width
        height: Ink.rowDividerWidth; color: Ink.rowDivider
    }
}
