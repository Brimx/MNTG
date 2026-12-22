import QtQuick
import QtQuick.Layouts
import "."

InkSurface {
    id: osd
    objectName: "surface-osd"
    property string metric: "volume"
    property int volume: -1
    property int brightness: -1
    property bool muted: false
    readonly property bool volumeMetric: metric === "volume"
    readonly property int value: volumeMetric ? volume : brightness
    readonly property string label: volumeMetric ? qsTr("Volumen") : qsTr("Brillo")
    readonly property bool silent: volumeMetric && muted
    readonly property string glyph: volumeMetric
        ? (silent || value <= 0 ? "\ue45a" : value < 50 ? "\ue44c" : "\ue44a")
        : (value < 45 ? "\ue474" : "\ue472")
    readonly property string display: silent ? "0%" : value < 0 ? "—" : value + "%"
    readonly property real fraction: silent ? 0 : Math.max(0, Math.min(1, value / 100))
    Accessible.role: Accessible.StaticText
    Accessible.name: silent ? qsTr("Volumen silenciado") : qsTr("%1 %2").arg(label).arg(display)
    joinedPanel: true
    radius: 0
    clip: true

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: 12
        anchors.bottomMargin: 12
        spacing: 10
        LabelText {
            Layout.alignment: Qt.AlignHCenter
            text: osd.glyph
            font.family: Ink.icons.name
            font.pixelSize: 23
        }
        Rectangle {
            objectName: "osdTrack"
            Layout.alignment: Qt.AlignHCenter
            Layout.fillHeight: true
            implicitWidth: 5
            color: Ink.line
            Rectangle {
                objectName: "osdFill"
                anchors.bottom: parent.bottom
                width: parent.width
                height: parent.height * osd.fraction
                color: Ink.paper
            }
        }
        LabelText {
            Layout.alignment: Qt.AlignHCenter
            text: osd.display
            color: Ink.paper
            font.family: Ink.mono.name
            font.pixelSize: 14
        }
    }
}
