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
    property bool interactive: false
    property bool pressed: false
    signal volumePicked(int percent)
    signal brightnessPicked(int percent)
    signal muteToggled()
    readonly property bool dual: metric === "both"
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
    Accessible.name: dual
        ? qsTr("Volumen y brillo")
        : (silent ? qsTr("Volumen silenciado") : qsTr("%1 %2").arg(label).arg(display))
    joinedPanel: true
    fadeTop: false
    pattern: "none"
    radius: 0
    clip: true

    component Meter: ColumnLayout {
        id: meter
        required property string icon
        required property int level
        property bool dimmed: false
        property bool clickableIcon: false
        signal picked(int percent)
        signal iconClicked()
        readonly property real frac: dimmed || level < 0 ? 0 : Math.max(0, Math.min(1, level / 100))
        readonly property string textValue: dimmed ? "0%" : level < 0 ? "—" : level + "%"
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.alignment: Qt.AlignHCenter
        spacing: 8

        Item {
            Layout.fillWidth: true
            implicitHeight: 26
            LabelText {
                anchors.centerIn: parent
                text: meter.icon
                color: meter.dimmed ? Ink.muted : Ink.paper
                font.family: Ink.icons.name
                font.pixelSize: 22
            }
            MouseArea {
                anchors.fill: parent
                enabled: osd.interactive && meter.clickableIcon
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onPressedChanged: osd.pressed = pressed
                onClicked: meter.iconClicked()
            }
        }
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Rectangle {
                objectName: "osdTrack"
                anchors.horizontalCenter: parent.horizontalCenter
                width: 5; height: parent.height
                radius: 2
                color: Ink.lineControl
                Rectangle {
                    objectName: "osdFill"
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: parent.height * meter.frac
                    radius: 2
                    color: meter.dimmed ? Ink.muted : Ink.accent
                }
            }
            MouseArea {
                anchors.fill: parent
                enabled: osd.interactive && meter.level >= 0
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                function apply(yPos) {
                    const pct = Math.max(0, Math.min(100, Math.round((1 - yPos / Math.max(1, height)) * 100)))
                    meter.picked(pct)
                }
                onPressedChanged: osd.pressed = pressed
                onPressed: mouse => apply(mouse.y)
                onPositionChanged: mouse => { if (pressed) apply(mouse.y) }
                onWheel: wheel => {
                    const step = wheel.angleDelta.y > 0 ? 5 : -5
                    meter.picked(Math.max(0, Math.min(100, meter.level + step)))
                }
            }
        }
        LabelText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: meter.textValue
            color: Ink.paper
            font.family: Ink.mono.name
            font.pixelSize: 13
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: 12
        anchors.bottomMargin: 12
        spacing: 10
        Meter {
            visible: !osd.dual || true
            icon: osd.dual
                ? (osd.muted || osd.volume <= 0 ? "\ue45a" : osd.volume < 50 ? "\ue44c" : "\ue44a")
                : osd.glyph
            level: osd.dual ? osd.volume : osd.value
            dimmed: osd.dual ? osd.muted : osd.silent
            clickableIcon: osd.dual || osd.volumeMetric
            onPicked: pct => {
                if (osd.dual || osd.volumeMetric) osd.volumePicked(pct)
                else osd.brightnessPicked(pct)
            }
            onIconClicked: osd.muteToggled()
        }
        FadeHairline {
            visible: osd.dual
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
        }
        Meter {
            visible: osd.dual
            icon: osd.brightness < 45 ? "\ue474" : "\ue472"
            level: osd.brightness
            onPicked: pct => osd.brightnessPicked(pct)
        }
    }
}
