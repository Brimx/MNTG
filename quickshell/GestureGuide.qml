pragma ComponentBehavior: Bound
import QtQuick
import "."

Column {
    id: guide
    objectName: "gestureGuide"
    spacing: 9
    property int selected: 0
    readonly property var zones: [
        [qsTr("←  Posición de la pista  →"), qsTr("Desliza para retroceder o avanzar 5 s. Toca para abrir Vista general.")],
        [qsTr("Volumen"), qsTr("Desliza hacia arriba o abajo en pasos del 5 %. Toca para alternar el silencio.")],
        [qsTr("Brillo"), qsTr("Desliza hacia arriba o abajo para ajustar el brillo en pasos del 5 %.")],
        [qsTr("←  Anterior   ·   Siguiente  →"), qsTr("Desliza y suelta para cambiar de pista. Toca para reproducir o pausar.")],
        [qsTr("Cuatro dedos"), qsTr("Toca el centro con cuatro dedos para reproducir o pausar.")]
    ]
    component Zone: Tap {
        required property int zone
        objectName: "gestureZone-" + zone
        selected: guide.selected === zone
        outlined: true
        hint: guide.zones[zone][0] + " · " + guide.zones[zone][1]
        Accessible.checked: selected
        Accessible.checkable: true
        onClicked: guide.selected = zone
        contentItem: LabelText {
            horizontalAlignment: Text.AlignHCenter
            color: parent.pen
            font.family: Ink.notch.name
            font.pixelSize: guide.width < 410 ? 13 : 15
            wrapMode: Text.Wrap
            text: parent.zone === 4 ? "●  ●  ●  ●\n" + guide.zones[4][0]
                : parent.zone === 1 || parent.zone === 2 ? "↑\n" + guide.zones[parent.zone][0] + "\n↓"
                : guide.zones[parent.zone][0]
        }
    }
    LabelText {
        width: parent.width; wrapMode: Text.Wrap; color: Ink.muted
        text: qsTr("Touchpad ASCP1200 · Selecciona una zona para ver su función.")
    }
    Column {
        width: parent.width; spacing: 5
        Zone { zone: 0; width: parent.width; height: 40 }
        Row {
            width: parent.width; spacing: 5
            Zone { zone: 1; width: parent.width*.26; height: 95 }
            Zone { zone: 4; width: parent.width*.48-10; height: 95 }
            Zone { zone: 2; width: parent.width*.26; height: 95 }
        }
        Zone { zone: 3; width: parent.width; height: 40 }
    }
    LabelText {
        width: parent.width; wrapMode: Text.Wrap
        text: guide.zones[guide.selected][1]
    }
    LabelText {
        width: parent.width; wrapMode: Text.Wrap; color: Ink.muted; font.pixelSize: 12
        text: qsTr("Los bordes ocupan el 5 % exterior. Para usarlos y detectar el toque central, activa el servicio de gestos de MNTG.")
    }
    LabelText { text: qsTr("Deslizamientos de Hyprland"); font.family: Ink.notch.name; font.pixelSize: 18 }
}
