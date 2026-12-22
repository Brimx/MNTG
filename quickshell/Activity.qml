pragma ComponentBehavior: Bound
import QtQuick
import "."
InkSurface {
    id: card
    required property var music
    required property var sound
    required property var desktop
    property int section: 0
    required property Component weatherService
    readonly property bool performanceOpen: section === 5
    readonly property bool weatherOpen: section === 4
    readonly property bool calendarOpen: section === 3 || (section < 3 && !music.available)
    readonly property bool musicOpen: section < 3 && music.available
    readonly property int headerOffset: width < topTabs.width + 108 ? 42 : 0
    readonly property alias lyrics: lyricsLoader.item
    signal openMixer()
    onVisibleChanged: if (!visible) section = 0
    Connections {
        target: card.music
        function onAvailableChanged() { if (!card.music.available && card.section < 3) card.section = 0 }
    }
    required property string clock
    property date localDate: new Date()
    onClockChanged: localDate = new Date()
    baseColor: Ink.panel; border.color: Ink.line
    implicitWidth: 490
    implicitHeight: headerOffset + (performanceOpen ? 450 : weatherOpen ? 490 :
        calendarOpen ? 382 : section === 0 ? 342 : 500)
    function stamp(n) { return Math.floor(n/60) + ":" + String(Math.floor(n%60)).padStart(2,"0") }
    LabelText { x: 20; y: 16; text: card.clock; font.family: Ink.notch.name; font.pixelSize: 21 }
    LabelText {
        visible: card.musicOpen
        x: 20; y: 36; height: 16; width: 110; color: Ink.muted; font.pixelSize: 11
        text: Qt.locale("es").toString(card.localDate, "ddd d MMM")
    }
    Row {
        id: topTabs
        anchors.right: parent.right; anchors.rightMargin: 16
        y: 11 + card.headerOffset; spacing: 6
        Tap {
            objectName: "clockMusic"; visible: card.music.available
            text: qsTr("Música"); selected: card.musicOpen
            Accessible.role: Accessible.PageTab; Accessible.selected: selected
            compact: true; onClicked: card.section = 0
        }
        Tap {
            objectName: "clockCalendar"
            text: qsTr("Calendario"); selected: card.calendarOpen
            Accessible.role: Accessible.PageTab; Accessible.selected: selected
            compact: true
            onClicked: {
                card.section = 3
                const pane = calendar.item as CalendarPane
                pane?.forceActiveFocus(Qt.ShortcutFocusReason)
            }
        }
        Tap {
            objectName: "clockWeather"; text: qsTr("Clima"); selected: card.weatherOpen
            Accessible.role: Accessible.PageTab; Accessible.selected: selected
            compact: true; onClicked: card.section = 4
        }
        Tap {
            objectName: "clockPerformance"; text: qsTr("Rendimiento"); selected: card.performanceOpen
            Accessible.role: Accessible.PageTab; Accessible.selected: selected
            compact: true; onClicked: card.section = 5
        }
    }
    Loader {
        active: card.visible && card.performanceOpen
        x: 16; y: 56 + card.headerOffset
        width: parent.width - 32; height: Math.max(0, parent.height - y - 12)
        sourceComponent: SettingsPerformance {
            objectName: "activityMetrics"
            desktop: card.desktop; page: "performance"; compactView: true
        }
    }
    Loader {
        active: card.visible && card.weatherOpen
        x: 16; y: 56 + card.headerOffset; width: parent.width - 32; height: Math.max(0, parent.height - y - 12)
        sourceComponent: WeatherPane { service: card.weatherService }
    }
    Loader {
        id: calendar
        active: card.visible && card.calendarOpen
        x: 16; y: 58 + card.headerOffset; width: parent.width - 32; height: parent.height - y - 16
        sourceComponent: CalendarPane {
            localDate: card.localDate
            onNavigated: card.section = 3
        }
    }
    Item {
        id: artwork
        readonly property int coverSize: card.width >= 450 ? 152 : 120
        x: 10; y: 55 + card.headerOffset; width: coverSize + 70; height: coverSize + 32; visible: card.musicOpen
        Canvas {
            id: texture
            anchors.fill: parent; anchors.margins: -10
            property string url: card.visible && card.musicOpen ? card.music.cover : ""
            property string previousUrl: ""
            onUrlChanged: {
                if (previousUrl) unloadImage(previousUrl)
                previousUrl = url
                if (url) loadImage(url)
                requestPaint()
            }
            onImageLoaded: requestPaint()
            onPaint: {
                const g=getContext("2d")
                g.globalAlpha=1
                g.clearRect(0,0,width,height)
                let pixels
                if (url && isImageLoaded(url)) {
                    g.drawImage(url,0,0,36,18)
                    pixels=g.getImageData(0,0,36,18).data
                    g.clearRect(0,0,width,height)
                }
                g.font="9px monospace"
                g.fillStyle="#8d9fb9"
                for(let j=0;j<18;j++) for(let i=0;i<36;i++){
                    const k=(j*36+i)*4
                    const level=pixels ? (.21*pixels[k]+.72*pixels[k+1]+.07*pixels[k+2])/255 : .45+.36*Math.sin(i*.36+j*.68)
                    // Atenuar las celdas hacia una silueta redondeada, sin cortar la trama.
                    const x=(i+.5)/36, y=(j+.5)/18
                    const radius=Math.pow(Math.pow(2*x-1,4)+Math.pow(2*y-1,4),.25)
                    const t=Math.max(0,Math.min(1,(1-radius)/.31))
                    g.globalAlpha=t*t*(3-2*t)
                    g.fillText(" .:-=+*#%@"[Math.floor(level*9)],x*width-3,y*height+3)
                }
            }
        }
        Rectangle {
            x: card.visible ? 72 : 33; y: 20
            width: artwork.coverSize - 8; height: width; radius: width / 2; color: Ink.ink
            Behavior on x { NumberAnimation { duration: Ink.motion; easing.type: Easing.OutCubic } }
            Repeater {
                model: 10
                Rectangle { required property int index; anchors.centerIn: parent; width: parent.width - 2 - index * 8; height: width; radius: width/2; border.color: "#363839"; color: "transparent" }
            }
            Rectangle { anchors.centerIn: parent; width: 39; height: 39; radius: 20; color: Ink.stock
                Rectangle { anchors.centerIn: parent; width: 8; height: 8; radius: 4; color: Ink.ink } }
        }
        Rectangle { x: 32; y: 20; width: artwork.coverSize; height: width; color: Ink.ink }
        Paper {
            x: 28; y: 16; width: artwork.coverSize; height: width; clip: true
            LabelText { anchors.centerIn: parent; text: "\ue340"; color: Ink.ink; font.family: Ink.icons.name; font.pixelSize: 54 }
            Image { anchors.fill: parent; source: card.visible && card.musicOpen ? card.music.cover : ""; sourceSize.width: 256; fillMode: Image.PreserveAspectCrop; asynchronous: true }
            Rectangle { x: 6; width: 2; height: parent.height; color: "#44202020" }
        }
    }
    Column {
        x: artwork.x + artwork.width + 12; y: artwork.y + 12
        width: parent.width - x - 17; spacing: 6; visible: card.musicOpen
        Item {
            width: parent.width; height: 18
            LabelText { width: parent.width; text: card.music.player.toUpperCase() + (choose.enabled ? "  ›" : ""); font.family: Ink.mono.name; font.pixelSize: 11; color: Ink.accent }
            MouseArea { id: choose; anchors.fill: parent; enabled: card.music.players.length > 1; cursorShape: Qt.PointingHandCursor; onClicked: card.music.selectNext() }
        }
        LabelText { text: card.music.title || qsTr("Sin título"); width: parent.width; font.family: Ink.bold.name; font.pixelSize: 21; font.bold: true }
        LabelText { text: card.music.artist; width: parent.width; color: Ink.muted }
        Item { height: 30; width: parent.width
            LabelText { text: card.stamp(seek.pressed ? seek.value : card.music.position); font.family: Ink.notch.name; font.pixelSize: 12; height: 30 }
            SeekBand {
                id: seek; x: 40; width: parent.width - 80
                music: card.music
                peak: outputPeak.level
            }
            LabelText { anchors.right: parent.right; text: card.stamp(card.music.duration); font.family: Ink.notch.name; font.pixelSize: 12; height: 30 }
        }
        Row {
            objectName: "transport"
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Math.max(0, Math.min(8, (parent.width-190)/4))
            Tap {
                objectName: "shuffle"
                symbol: "\ue422"; hint: qsTr("Aleatorio"); selected: card.music.shuffled
                Accessible.checkable: true; Accessible.checked: selected
                enabled: card.music.canShuffle; onClicked: card.music.toggleShuffle()
            }
            Tap { symbol: "\ue5a4"; hint: qsTr("Anterior"); enabled: card.music.canPrevious; onClicked: card.music.previous() }
            Tap { symbol: card.music.playing ? "\ue39e" : "\ue3d0"; hint: qsTr("Reproducir o pausar"); selected: true; enabled: card.music.canToggle; onClicked: card.music.toggle() }
            Tap { symbol: "\ue5a6"; hint: qsTr("Siguiente"); enabled: card.music.canNext; onClicked: card.music.next() }
            Tap {
                objectName: "repeat"
                symbol: card.music.loopMode === "track" ? "\ue3f8" : "\ue3f6"
                selected: card.music.loopMode !== "off"
                hint: !selected ? qsTr("Repetición desactivada") : card.music.loopMode === "track" ? qsTr("Repetir pista") : qsTr("Repetir lista")
                enabled: card.music.canRepeat; onClicked: card.music.cycleRepeat()
            }
        }
    }
    Row {
        id: tabs
        x: 16; y: 244 + card.headerOffset; width: parent.width - 32; spacing: 6; visible: card.musicOpen
        Repeater {
            id: choices
            model: [
                {icon: "\ue44a", label: qsTr("Audio")},
                {icon: "\ue660", label: qsTr("Letras")},
                {icon: "\uebbc", label: qsTr("Ecualizador")}
            ]
            delegate: Tap {
                required property int index
                required property var modelData
                objectName: "musicTab-" + index
                symbol: modelData.icon; hint: modelData.label
                selected: card.section === index; outlined: true
                width: (tabs.width - 12)/3
                Accessible.role: Accessible.PageTab
                Accessible.selected: selected
                onClicked: card.section = index
                Keys.onLeftPressed: choices.itemAt((index+2)%3).forceActiveFocus(Qt.TabFocusReason)
                Keys.onRightPressed: choices.itemAt((index+1)%3).forceActiveFocus(Qt.TabFocusReason)
            }
        }
    }
    Item {
        x: 16; y: 292 + card.headerOffset; width: parent.width - 32; height: Math.max(0,parent.height-y-12)
        visible: card.visible && card.musicOpen
        Row {
            visible: card.section === 0; width: parent.width; spacing: 12
            LabelText { height: 32; text: qsTr("Salida"); width: 50; color: Ink.muted }
            PeakBar { id: outputPeak; width: parent.width-202; height: 32; sound: card.sound; monitoring: card.music.playing }
            Tap { objectName: "mixShortcut"; width: 128; compact: true; outlined: true; text: qsTr("Mezclador  ›"); onClicked: card.openMixer() }
        }
        Loader {
            id: lyricsLoader
            anchors.fill: parent; active: visible && card.section === 1
            sourceComponent: LyricsPane { music: card.music; sound: card.sound }
        }
        Loader {
            anchors.fill: parent; active: visible && card.section === 2
            sourceComponent: Equalizer { sound: card.sound }
        }
    }
}
