import QtQuick
import "."

// Indicador mínimo de grabación para cuando la barra no está a la vista.
Rectangle {
    id: pill
    required property var session
    property bool outputFullscreen: false
    readonly property var drawers: session.drawers
    readonly property bool needed: !!session.recording && !session.testMode && !drawers.locked
        && (outputFullscreen || !!drawers.fullscreen || !(drawers.barEffective ?? drawers.bar))
    implicitWidth: stop.implicitWidth + 8
    implicitHeight: stop.implicitHeight + 8
    color: Ink.panel
    border.width: 1
    border.color: Ink.alert
    radius: Ink.radiusSharp
    Tap {
        id: stop
        objectName: "recStop"
        anchors.centerIn: parent
        compact: true; showTooltip: false
        symbol: "\ue3ee"; tint: Ink.alert
        text: pill.session.recordingElapsed ? "REC " + pill.session.recordingElapsed.padStart(5) : "REC"
        hint: qsTr("Detener grabación")
        onClicked: pill.session.record()
    }
}
