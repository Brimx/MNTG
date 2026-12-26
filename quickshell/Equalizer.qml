pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

Item {
    id: eq
    objectName: "equalizer"
    required property var sound
    property var draft: null
    readonly property var bands: draft ?? sound.effects.bands
    readonly property bool available: !!sound.effects.available
    property string target: sound.sink?.name ?? ""
    onTargetChanged: draft = null
    Row {
        visible: eq.available
        width: parent.width
        Repeater {
            model: ["60", "250", "1k", "4k", "12k"]
            delegate: Column {
                id: band
                required property int index
                required property string modelData
                width: eq.width / 5
                LabelText {
                    width: parent.width; height: 20; horizontalAlignment: Text.AlignHCenter
                    text: gain.value.toFixed(0) + " dB"; font.family: Ink.mono.name; font.pixelSize: 12
                }
                AudioSlider {
                    id: gain
                    objectName: "gain-" + band.index
                    Accessible.name: band.modelData + " Hz"
                    orientation: Qt.Vertical; width: band.width; height: Math.max(48,eq.height - 86)
                    from: -12; to: 12; level: eq.bands[band.index]
                    onCommit: amount => {
                        const next = eq.bands.slice()
                        next[band.index] = Math.round(amount)
                        eq.draft = next
                    }
                }
                LabelText {
                    width: parent.width; height: 20; horizontalAlignment: Text.AlignHCenter
                    text: band.modelData + " Hz"; color: Ink.muted; font.pixelSize: 12
                }
            }
        }
    }
    Column {
        anchors.centerIn: parent; visible: !eq.available
        width: parent.width; spacing: 8
        LabelText {
            objectName: "eqReason"
            width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            text: eq.sound.busy ? qsTr("Consultando salida…") : eq.sound.effects.reason || qsTr("Ecualizador no disponible")
            color: Ink.muted
        }
        Tap {
            objectName: "usePhysical"; compact: true; outlined: true
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !!eq.sound.physical
            text: qsTr("Usar %1").arg(eq.sound.title(eq.sound.physical))
            enabled: !eq.sound.writing
            onClicked: eq.sound.send("defaultSink", {target:eq.sound.physical.name})
        }
    }
    Row {
        anchors.bottom: parent.bottom; width: parent.width; spacing: 6
        LabelText {
            width: parent.width-180; height: 32; color: eq.sound.error ? Ink.alert : Ink.muted; font.pixelSize: 12
            text: eq.sound.error || eq.sound.title(eq.sound.sink)
            Accessible.description: eq.sound.sink?.description ?? ""
            ToolTip.visible: detail.hovered && !!text
            ToolTip.text: eq.sound.error || eq.sound.sink?.description || ""
            HoverHandler { id: detail }
        }
        Tap { compact: true; text: qsTr("Plano"); outlined: true; enabled: eq.available; onClicked: eq.draft = [0,0,0,0,0] }
        Tap {
            objectName: "applyEq"; compact: true; text: qsTr("Aplicar"); selected: true
            enabled: eq.available && !!eq.draft && !eq.sound.writing
            onClicked: eq.sound.send("effects", {mono:eq.sound.effects.mono,bands:eq.draft})
        }
    }
    Connections {
        target: eq.sound
        function onSnapshotChanged() {
            if (eq.draft && JSON.stringify(eq.draft) === JSON.stringify(eq.sound.effects.bands)) eq.draft = null
        }
    }
}
