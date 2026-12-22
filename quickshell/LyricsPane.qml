pragma ComponentBehavior: Bound
import QtQuick
import "."

Item {
    id: pane
    objectName: "lyricsPane"
    required property var music
    required property var sound
    readonly property string identity: JSON.stringify([music.player,music.title,music.artist,music.trackUrl])
    property string stateName: "loading"
    property var lines: []
    property bool synced: false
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
    onIdentityChanged: {
        stateName = "loading"
        lines = []
        synced = false
        change.restart()
    }
    Component.onCompleted: change.restart()
    Timer {
        id: change; interval: 80
        onTriggered: loader.item.send({kind:"lyrics",action:"lyrics",identity:pane.identity,
            title:pane.music.title,artist:pane.music.artist,url:pane.music.trackUrl})
    }
    Loader { id: loader; sourceComponent: pane.sound.service }
    Connections {
        target: loader.item
        function onResult(req,data) {
            if (req.identity !== pane.identity) return
            pane.lines = data?.lines ?? []
            pane.synced = data?.synced ?? false
            pane.stateName = data?.state ?? "error"
        }
    }
    LabelText {
        anchors.centerIn: parent; color: Ink.muted; visible: pane.stateName !== "ready"
        text: pane.stateName === "loading" ? qsTr("Buscando letra local…") :
            pane.stateName === "empty" ? qsTr("Sin letra local para esta pista") : qsTr("No se pudo leer la letra")
    }
    ListView {
        id: lyrics; anchors.fill: parent; clip: true; spacing: 3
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
