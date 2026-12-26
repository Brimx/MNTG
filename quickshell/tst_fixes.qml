import QtQuick
import QtTest
import "."

Rectangle {
    id: canvas
    width: 480
    height: 520
    color: Ink.panel

    property var audioService: null
    property bool monitorsAnswer: false

    AudioModel {
        id: audio
        service: Component {
            Item {
                signal result(var request, var data)
                property var sent: []
                function send(request) { sent = sent.concat([request]) }
                Component.onCompleted: audioService = this
            }
        }
    }

    QtObject {
        id: backend
        property bool wifiOn: true
        property bool btOn: true
        property bool scanning: false
        property string linkMessage: ""
        property var wifiRows: [{key: "red", name: "Red", strength: 80, secured: true, known: false,
                                 connected: false, unsupported: false}]
        property var btRows: []
        property bool accepts: false
        function link(kind, key, secret) { return accepts }
    }
    Component { id: mixerView; Rectangle {
        width: 340; height: pane.implicitHeight; color: Ink.panel; z: 10
        MixerPane { id: pane; width: parent.width; sound: audio }
    } }
    Component { id: equalizerView; Rectangle {
        width: 340; height: 220; color: Ink.panel; z: 10
        Equalizer { anchors.fill: parent; sound: audio }
    } }
    ConnectionsPane { id: connections; width: 320; backend: backend; kind: "wifi" }

    QtObject {
        id: desktopStub
        property var sound: QtObject {
            property var sinks: []
            property var sources: []
            property bool busy: false
            property string error: ""
            property bool launcherActive: false
        }
        property Component pickerService: null
        property Component displayService: Component {
            Item {
                id: displays
                signal result(var request, var data)
                function send(request) {
                    if (!monitorsAnswer) return
                    Qt.callLater(() => displays.result(request, {editor: {displays: [{key: "a"}], profile: {outputs: [
                        {key: "a", name: "eDP-1", enabled: true, width: 1920, height: 1080, refresh: 60,
                         scale: 1, x: 0, y: 0}]}}}))
                }
            }
        }
    }
    LauncherDevices {
        id: devices
        width: 400; height: 300; visible: false
        desktop: desktopStub; command: ""; filter: ""
    }

    TestCase {
        name: "Fixes"
        when: windowShown

        function test_audioChangesSurviveAReadInProgress() {
            audio.active = true
            compare(audioService.sent.length, 1)
            verify(!audio.writing)
            audio.send("sinkMute", {target: "usb", value: true})
            audio.send("defaultSink", {target: "usb"})
            audio.send("defaultSink", {target: "hdmi"})
            compare(audioService.sent.length, 1)
            audioService.result(audioService.sent[0], {})
            compare(audioService.sent[1].action, "sinkMute")
            verify(audio.writing)
            audio.active = false
            audioService.result(audioService.sent[1], {})
            compare(audioService.sent[2].target, "hdmi")
            audioService.result(audioService.sent[2], {})
            compare(audioService.sent.length, 3)
        }

        function test_wifiPasswordSurvivesARejectedRequest() {
            connections.choose("red")
            const secret = findChild(connections, "secret")
            secret.text = "simulada"
            connections.submit()
            compare(secret.text, "simulada")
            backend.accepts = true
            connections.submit()
            compare(secret.text, "")
        }

        function test_virtualOutputExplainsAndOffersPhysical() {
            audio.active = true
            const before = audioService.sent.length
            const speaker = "alsa_output.pci-0000_00_1f.3-platform-skl_hda_dsp_generic.HiFi__Speaker__sink"
            audioService.result(audioService.sent[before-1], {default_sink: "mono_speaker", default_source: "",
                sinks: [{index: 65, name: speaker, label: "Altavoces", volume: 40, channels: ["front-left","front-right"],
                         description: "Core Ultra 200V Series Processors HD Audio Speaker"},
                        {index: 40, name: "mono_speaker", label: "Mono", description: "Mono", volume: 70, channels: ["mono"]}],
                sources: [], streams: [], effects: {available: false, mono: false, bands: [0,0,0,0,0],
                    reason: "«Mono» es una salida virtual", physical: speaker}})
            const mixer = createTemporaryObject(mixerView, canvas)
            const reason = findChild(mixer, "effectsReason")
            compare(reason.text, "«Mono» es una salida virtual")
            verify(!findChild(mixer, "mono").enabled)
            const use = findChild(mixer, "usePhysical")
            compare(use.text, "Usar Altavoces")
            waitForRendering(mixer)
            grabImage(mixer).save("mixer-virtual.png")
            mouseClick(use)
            compare(audioService.sent[audioService.sent.length-1].action, "defaultSink")
            compare(audioService.sent[audioService.sent.length-1].target, speaker)
            audioService.result(audioService.sent[audioService.sent.length-1], audio.snapshot)
            const eq = createTemporaryObject(equalizerView, canvas)
            compare(findChild(eq, "eqReason").text, "«Mono» es una salida virtual")
            compare(findChild(eq, "usePhysical").text, "Usar Altavoces")
            waitForRendering(eq)
            grabImage(eq).save("equalizer-virtual.png")
            audio.active = false
        }

        function test_monitorsRecoverAfterLeavingMidQuery() {
            devices.command = "monitors"
            tryCompare(devices, "reading", true)
            devices.command = "audio"
            tryCompare(devices, "reading", false)
            monitorsAnswer = true
            devices.command = "monitors"
            tryVerify(() => devices.rows.length === 1)
            verify(!devices.reading)
        }
    }
}
