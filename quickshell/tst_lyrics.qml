import QtQuick
import QtTest
import "."

TestCase {
    id: test
    name: "Lyrics"
    when: windowShown
    visible: true
    width: 440; height: 190
    property var requests: []
    property int cancels: 0
    property var reply: null
    property var backend: null
    Component {
        id: fake
        Item {
            signal result(var request, var data)
            Component.onCompleted: test.backend = this
            function cancel() { test.cancels++ }
            function send(req) { test.requests.push(req); if (test.reply) result(req, test.reply) }
        }
    }
    QtObject {
        id: track
        property string player: "Navegador"
        property string title: "Canción"
        property string artist: "Banda"
        property string album: "Disco"
        property string trackUrl: ""
        property real duration: 0
        property real position: 0
        property bool canSeek: false
        property Component lyricsService: fake
    }
    Rectangle { anchors.fill: parent; color: Ink.tile }
    Component { id: component; LyricsPane { width: test.width; height: test.height; music: track; sound: ({service:null}) } }
    function ready(source, synced) {
        return {state:"ready", synced, source, lines:[{time:synced ? 0 : -1,text:"primera"},{time:synced ? 9 : -1,text:"segunda"}]}
    }
    function init() {
        requests = []; cancels = 0; reply = null
        track.title = "Canción"; track.duration = 0; Ink.lyricsProvider = "auto"
    }
    function test_delayRequestAndDuration() {
        reply = ready("lrclib", true)
        const pane = createTemporaryObject(component, test)
        wait(150)
        compare(requests.length, 0)
        compare(findChild(pane,"lyricsMessage").text, "Buscando letra…")
        tryCompare(pane, "stateName", "ready")
        compare(requests[0].provider, "auto")
        compare(requests[0].album, "Disco")
        compare(requests[0].duration, 0)
        compare(findChild(pane,"lyricsSource").text, "LRCLIB")
        grabImage(pane).save("lyrics-online.png")
        track.duration = 200
        tryVerify(() => requests.length === 2)
        compare(requests[1].duration, 200)
        track.duration = 201
        wait(550)
        compare(requests.length, 2)
    }
    function test_cancelProviderAndStaleReply() {
        const pane = createTemporaryObject(component, test)
        tryVerify(() => requests.length === 1)
        track.title = "Otra"
        verify(cancels > 0)
        backend.result(requests[0], ready("lrclib", true))
        compare(pane.stateName, "loading")
        tryVerify(() => requests.length === 2)
        Ink.lyricsProvider = "local"
        tryVerify(() => requests.length === 3)
        compare(requests[2].provider, "local")
        const before = cancels
        pane.destroy()
        tryVerify(() => cancels > before)
    }
    function test_messagesAndRetry() {
        reply = {state:"error", reason:"network", lines:[], synced:false}
        const pane = createTemporaryObject(component, test)
        tryCompare(pane, "stateName", "error")
        compare(findChild(pane,"lyricsMessage").text, "Sin conexión con el servicio de letras")
        grabImage(pane).save("lyrics-offline.png")
        reply = {state:"empty", lines:[], synced:false}
        mouseClick(findChild(pane,"lyricsRetry"))
        tryCompare(pane, "stateName", "empty")
        compare(findChild(pane,"lyricsMessage").text, "Sin letra para esta pista")
        verify(!findChild(pane,"lyricsRetry").visible)
        reply = ready("netease", false)
        track.title = "Simple"
        tryCompare(pane, "stateName", "ready")
        compare(pane.current, -1)
        compare(findChild(pane,"lyricsSource").text, "NetEase")
    }
}
