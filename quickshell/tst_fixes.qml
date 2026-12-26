import QtQuick
import QtTest
import "."

Rectangle {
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
