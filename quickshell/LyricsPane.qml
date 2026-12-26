pragma ComponentBehavior: Bound
import QtQuick
import "."

Item {
    id: pane
    objectName: "lyricsPane"
    required property var music
    required property var sound
    // Sin binario nativo solo quedan los archivos locales, por el servicio de selectores.
    readonly property Component backend: music.lyricsService ?? null
    readonly property bool online: backend !== null
    readonly property string identity: JSON.stringify([music.player,music.title,music.artist,
        music.album ?? "",music.trackUrl,Ink.lyricsProvider])
    property string stateName: "loading"
    property var lines: []
    property bool synced: false
    property string source: ""
    property string reason: ""
    property bool instrumental: false
    property real askedDuration: 0
    readonly property int current: {
        if (!synced) return -1
        let lo = 0, hi = lines.length
        while (lo < hi) {
            const mid = (lo + hi) >> 1
            if (lines[mid].time <= music.position) lo = mid + 1
            else hi = mid
        }
        return lo - 1
    }
    function reload() {
        loader.item?.cancel?.()
        stateName = "loading"
        lines = []
        synced = false
        source = ""
        change.restart()
    }
    onIdentityChanged: reload()
    // Los navegadores publican la duración tarde, o aún la de la pista anterior.
    Connections {
        target: pane.music
        ignoreUnknownSignals: true
        function onDurationChanged() {
            if (pane.online && !change.running && pane.music.duration > 0
                    && Math.abs(pane.music.duration - pane.askedDuration) > 3) pane.reload()
        }
    }
    Component.onCompleted: change.restart()
    Component.onDestruction: loader.item?.cancel?.()
    Timer {
        id: change; interval: pane.online ? 400 : 80
        onTriggered: {
            pane.askedDuration = pane.music.duration ?? 0
            loader.item.send({kind:"lyrics",action:"lyrics",identity:pane.identity,
                title:pane.music.title,artist:pane.music.artist,album:pane.music.album ?? "",
                duration:pane.askedDuration,url:pane.music.trackUrl,provider:Ink.lyricsProvider})
        }
    }
    Loader { id: loader; sourceComponent: pane.backend ?? pane.sound.service }
    Connections {
        target: loader.item
        function onResult(req,data) {
            if (req.identity !== pane.identity) return
            pane.lines = data?.lines ?? []
            pane.synced = data?.synced ?? false
            pane.source = data?.source ?? ""
            pane.instrumental = !!data?.instrumental
            pane.reason = data?.reason ?? (!data && pane.online ? "network" : "")
            pane.stateName = data?.state ?? "error"
        }
    }
    Column {
        anchors.centerIn: parent; spacing: 8; visible: pane.stateName !== "ready"
        z: 1 // por encima de la lista vacía, que se quedaría con el clic
        LabelText {
            objectName: "lyricsMessage"
            anchors.horizontalCenter: parent.horizontalCenter; color: Ink.muted
            text: pane.stateName === "loading" ? qsTr("Buscando letra…") :
                pane.stateName === "empty" ? (pane.instrumental ? qsTr("Pista instrumental") : qsTr("Sin letra para esta pista")) :
                pane.reason === "network" ? qsTr("Sin conexión con el servicio de letras") : qsTr("No se pudo leer la letra")
        }
        Tap {
            objectName: "lyricsRetry"; compact: true; outlined: true
            anchors.horizontalCenter: parent.horizontalCenter
            visible: pane.stateName === "error" && pane.reason === "network"
            text: qsTr("Reintentar"); onClicked: pane.reload()
        }
    }
    LabelText {
        id: origin
        objectName: "lyricsSource"
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 9 }
        visible: pane.stateName === "ready"
        text: pane.source === "lrclib" ? "LRCLIB" : pane.source === "netease" ? "NetEase" : qsTr("Archivo local")
        color: Ink.muted; font.family: Ink.mono.name; font.pixelSize: 11
    }
    ListView {
        id: lyrics; anchors.fill: parent; anchors.bottomMargin: origin.height; clip: true; spacing: 3
        model: pane.lines; currentIndex: pane.current
        preferredHighlightBegin: height * .34; preferredHighlightEnd: height * .65
        highlightRangeMode: pane.synced ? ListView.ApplyRange : ListView.NoHighlightRange
        highlightMoveDuration: Ink.motion
        delegate: LabelText {
            required property int index
            required property var modelData
            width: lyrics.width - 18; x: 9; text: modelData.text
            wrapMode: Text.Wrap; elide: Text.ElideNone; topPadding: 5; bottomPadding: 5
            color: index === pane.current ? Ink.accent : pane.synced ? Ink.muted : Ink.paper
            font.family: index === pane.current ? Ink.bold.name : Ink.regular.name
            font.pixelSize: 16
            MouseArea {
                anchors.fill: parent; enabled: pane.synced && pane.music.canSeek
                cursorShape: Qt.PointingHandCursor
                onClicked: pane.music.jump(parent.modelData.time)
            }
        }
    }
}
