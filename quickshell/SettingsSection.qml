import QtQuick
import "."

// Sección titulada de Ajustes: título en Notch, línea y filas debajo.
Column {
    id: section
    property string title: ""
    property string note: ""
    default property alias rows: body.data
    width: parent?.width ?? 0
    topPadding: 6

    LabelText {
        width: parent.width; height: 34; text: section.title
        font.family: Ink.notch.name; font.pixelSize: 18
        Accessible.role: Accessible.Heading; Accessible.name: text
    }
    Rectangle { width: parent.width; height: 1; color: Ink.line }
    LabelText {
        width: parent.width; visible: !!section.note; text: section.note
        topPadding: 8; bottomPadding: 4; color: Ink.muted; font.pixelSize: 13; wrapMode: Text.Wrap
    }
    Column { id: body; width: parent.width }
}
