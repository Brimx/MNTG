pragma ComponentBehavior: Bound
import QtQuick
import "."
InkSurface {
    id: card
    required property var music
    required property var sound
    required property var desktop
    property int section: 6
    required property Component weatherService
    readonly property bool summaryOpen: section === 6
    readonly property bool performanceOpen: section === 5
    readonly property bool weatherOpen: section === 4
    readonly property bool calendarOpen: section === 3 || (section < 3 && !music.available)
    readonly property bool musicOpen: section < 3 && music.available
    readonly property int headerOffset: width < topTabs.width + 108 ? 42 : 0
    readonly property var lyrics: musicLoader.item?.lyrics ?? null
    signal openMixer()
    onVisibleChanged: if (!visible) section = 6
    Connections {
        target: card.music
        function onAvailableChanged() { if (!card.music.available && card.section < 3) card.section = 6 }
    }
    required property string clock
    property date localDate: new Date()
    onClockChanged: localDate = new Date()
    joinedPanel: true
    implicitWidth: summaryOpen ? 680 : musicOpen ? 680 : performanceOpen ? 660 : weatherOpen ? 540 : 496
    implicitHeight: headerOffset + (summaryOpen ? 388 : performanceOpen ? 464 : weatherOpen ? 476 :
        calendarOpen ? 388 : section === 0 ? 404 : 540)
    property bool liveStats: true
    readonly property bool statsActive: liveStats && visible && summaryOpen
    Loader {
        id: statsLoader
        active: card.statsActive
        source: card.statsActive ? "DashStats.qml" : ""
    }
    readonly property string dashUptime: statsLoader.item ? statsLoader.item.uptime
        : (desktop && desktop.dashUptime !== undefined ? desktop.dashUptime : "—")
    readonly property string dashRamText: statsLoader.item ? statsLoader.item.ramText
        : (desktop && desktop.dashRamText !== undefined ? desktop.dashRamText : "—")
    readonly property int dashRamPct: statsLoader.item ? statsLoader.item.ramPct
        : (desktop && desktop.dashRamPct !== undefined ? desktop.dashRamPct : 0)
    readonly property int dashDiskPct: statsLoader.item ? statsLoader.item.diskPct
        : (desktop && desktop.dashDiskPct !== undefined ? desktop.dashDiskPct : 0)
    property int coverNonce: 0
    property int coverRetries: 0
    readonly property string coverSource: {
        if (!card.visible || !card.musicOpen || !card.music.cover) return ""
        return card.coverNonce ? card.music.cover + (card.music.cover.includes("?") ? "&" : "?") + "r=" + card.coverNonce : card.music.cover
    }
    Timer {
        id: coverRetry
        interval: 350
        onTriggered: {
            if (card.visible && card.musicOpen && card.music.cover && musicLoader.item && musicLoader.item.coverStatus !== Image.Ready && card.coverRetries < 3) {
                card.coverRetries++
                card.coverNonce++
            }
        }
    }
    Connections {
        target: card.music
        function onTitleChanged() { card.coverRetries = 0; card.coverNonce++; coverRetry.restart() }
        function onCoverChanged() { card.coverRetries = 0; card.coverNonce++; coverRetry.restart() }
    }
    function stamp(n) { return Math.floor(n/60) + ":" + String(Math.floor(n%60)).padStart(2,"0") }
    function cap(s) { return s ? s.charAt(0).toUpperCase() + s.slice(1) : "" }
    LabelText { visible: !card.summaryOpen; x: 20; y: 16; text: card.clock; font.family: Ink.notch.name; font.pixelSize: 21 }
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
            objectName: "clockSummary"
            text: qsTr("Resumen"); selected: card.summaryOpen
            Accessible.role: Accessible.PageTab; Accessible.selected: selected
            compact: true; onClicked: card.section = 6
        }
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
    FadeHairline {
        x: 16; y: 52 + card.headerOffset
        width: parent.width - 32
    }
    Item {
        id: summaryView
        visible: card.summaryOpen
        x: 18; y: 66 + card.headerOffset
        width: parent.width - 36
        height: Math.max(0, parent.height - y - 18)

        // Left protagonist Paper card (Variant B)
        Item {
            id: datePaperWrap
            width: 182; height: parent.height
            Rectangle {
                x: Ink.paperLift * 2; y: Ink.paperLift * 2
                width: parent.width; height: parent.height
                radius: Ink.radiusSharp; color: Ink.shadowInk2
            }
            Rectangle {
                x: Ink.paperLift; y: Ink.paperLift
                width: parent.width; height: parent.height
                radius: Ink.radiusSharp; color: Ink.shadowInk
            }
            Paper {
                anchors.fill: parent
                Rectangle {
                    anchors.left: parent.left; anchors.right: parent.right; y: 0
                    height: 5; color: Ink.stamp
                }
                Column {
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.top: parent.top; anchors.margins: 12; anchors.topMargin: 16
                    spacing: 3
                    LabelText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: card.clock
                        color: Ink.ink
                        font.family: Ink.notch.name
                        font.pixelSize: 52
                    }
                    Rectangle {
                        width: parent.width - 18; height: 1
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: "#b8af9c"
                    }
                    LabelText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: card.cap(Qt.locale("es").toString(card.localDate, "dddd"))
                        color: Ink.stamp
                        font.family: Ink.notch.name
                        font.pixelSize: 20
                    }
                    LabelText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: Qt.locale("es").toString(card.localDate, "d")
                        color: Ink.ink
                        font.family: Ink.notch.name
                        font.pixelSize: 28
                    }
                    LabelText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: card.cap(Qt.locale("es").toString(card.localDate, "MMM").replace(".", ""))
                        color: Ink.ink
                        font.family: Ink.notch.name
                        font.pixelSize: 22
                    }
                    LabelText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: Qt.locale("es").toString(card.localDate, "yyyy")
                        color: Ink.ink
                        font.family: Ink.notch.name
                        font.pixelSize: 20
                    }
                }
                Column {
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.bottom: parent.bottom; anchors.margins: 14
                    spacing: 2
                    LabelText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("TIEMPO ACTIVO")
                        color: "#6b6354"
                        font.family: Ink.mono.name; font.pixelSize: 10
                    }
                    LabelText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: card.dashUptime
                        color: Ink.ink
                        font.family: Ink.mono.name; font.pixelSize: 14
                    }
                }
            }
        }

        // Right column: mini music + RAM/Battery cards
        Column {
            x: datePaperWrap.width + 16
            width: parent.width - x
            height: parent.height
            spacing: 12

            // Mini music card
            Rectangle {
                width: parent.width; height: 134
                radius: Ink.radiusSharp
                color: Qt.rgba(Ink.tile.r, Ink.tile.g, Ink.tile.b, 0.72)
                border.color: Ink.lineControl
                Row {
                    anchors.fill: parent; anchors.margins: 14; spacing: 16
                    Item {
                        width: 148; height: 104
                        Rectangle {
                            id: miniVinyl
                            x: card.music.available ? 48 : 8; y: 4
                            width: 96; height: 96; radius: 48; color: Ink.ink
                            Behavior on x { enabled: Ink.motion > 0; NumberAnimation { duration: Ink.motion; easing.type: Easing.OutCubic } }
                            RotationAnimation on rotation {
                                from: 0; to: 360
                                duration: 5200
                                loops: Animation.Infinite
                                running: card.visible && card.summaryOpen && card.music.playing && Ink.motion > 0
                            }
                            Repeater {
                                model: 7
                                Rectangle { required property int index; anchors.centerIn: parent; width: parent.width - 4 - index * 8; height: width; radius: width / 2; border.color: "#363839"; color: "transparent" }
                            }
                            Repeater {
                                model: [0, 90, 180, 270]
                                Item {
                                    required property int modelData
                                    anchors.centerIn: parent; width: parent.width; height: 2; rotation: modelData
                                    Rectangle {
                                        x: parent.width * 0.54; width: parent.width * 0.40; height: parent.modelData === 0 ? 2 : 1; radius: 1
                                        color: parent.modelData === 0
                                            ? Qt.rgba(Ink.accent.r, Ink.accent.g, Ink.accent.b, 0.45)
                                            : Qt.rgba(Ink.paper.r, Ink.paper.g, Ink.paper.b, 0.22)
                                    }
                                }
                            }
                            Rectangle {
                                anchors.centerIn: parent; width: 26; height: 26; radius: 13; color: Ink.stock
                                Rectangle { x: 11; y: 3; width: 3; height: 6; radius: 1; color: Ink.stamp }
                                Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: Ink.ink }
                            }
                        }
                        Paper {
                            x: 0; y: 0; width: 104; height: 104; clip: true
                            LabelText { anchors.centerIn: parent; text: "\ue340"; color: Ink.ink; font.family: Ink.icons.name; font.pixelSize: 34 }
                            Image {
                                anchors.fill: parent; cache: false; asynchronous: true
                                source: card.visible && card.summaryOpen && card.music.available ? card.music.cover : ""
                                sourceSize.width: 160; fillMode: Image.PreserveAspectCrop
                            }
                            Rectangle { x: 4; width: 2; height: parent.height; color: "#44202020" }
                            MouseArea {
                                anchors.fill: parent; enabled: card.music.available; cursorShape: Qt.PointingHandCursor
                                onClicked: card.section = 0
                            }
                        }
                    }
                    Column {
                        width: parent.width - 164
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        LabelText {
                            width: parent.width
                            text: card.music.available ? card.music.player.toUpperCase() : qsTr("MÚSICA")
                            color: Ink.accent; font.family: Ink.mono.name; font.pixelSize: 11
                        }
                        LabelText {
                            width: parent.width
                            text: card.music.available ? (card.music.title || qsTr("Sin título")) : qsTr("Sin reproducción activa")
                            font.family: Ink.bold.name; font.pixelSize: 17; font.bold: true
                        }
                        LabelText {
                            width: parent.width
                            text: card.music.available ? card.music.artist : qsTr("Abre un reproductor MPRIS")
                            color: Ink.muted; font.pixelSize: 13
                        }
                        Row {
                            visible: card.music.available
                            spacing: 6
                            Tap { compact: true; width: 34; symbol: "\ue5a4"; enabled: card.music.canPrevious; onClicked: card.music.previous() }
                            Tap { compact: true; width: 42; symbol: card.music.playing ? "\ue39e" : "\ue3d0"; selected: true; enabled: card.music.canToggle; onClicked: card.music.toggle() }
                            Tap { compact: true; width: 34; symbol: "\ue5a6"; enabled: card.music.canNext; onClicked: card.music.next() }
                            LabelText {
                                height: 32; leftPadding: 8
                                text: card.stamp(card.music.position) + " / " + card.stamp(card.music.duration)
                                color: Ink.muted; font.family: Ink.mono.name; font.pixelSize: 11
                            }
                        }
                    }
                }
            }

            // Bottom row: RAM + Battery
            Row {
                width: parent.width
                height: Math.max(120, parent.height - 146)
                spacing: 12

                // RAM card (DIMM module gauge)
                Rectangle {
                    width: (parent.width - 12) / 2; height: parent.height
                    radius: Ink.radiusSharp
                    color: Qt.rgba(Ink.tile.r, Ink.tile.g, Ink.tile.b, 0.72)
                    border.color: Ink.lineControl
                    Column {
                        anchors.fill: parent; anchors.margins: 14; spacing: 10
                        Row {
                            width: parent.width
                            LabelText { width: parent.width - 54; text: qsTr("MEMORIA RAM"); color: Ink.accent; font.family: Ink.mono.name; font.pixelSize: 11 }
                            LabelText { width: 54; horizontalAlignment: Text.AlignRight; text: card.dashRamPct + "%"; font.family: Ink.notch.name; font.pixelSize: 18 }
                        }
                        // DIMM module visual bar
                        Item {
                            width: parent.width; height: 34
                            Rectangle {
                                id: dimmBody
                                width: parent.width; height: 26; radius: 3
                                color: Ink.ink; border.color: Ink.lineControl; border.width: 1.5; clip: true
                                Rectangle {
                                    x: 2; y: 2; height: parent.height - 4; radius: 2
                                    width: Math.max(0, (parent.width - 4) * (card.dashRamPct / 100))
                                    color: card.dashRamPct > 85 ? Ink.alert : Ink.accent
                                    Behavior on width { enabled: Ink.motion > 0; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                                }
                                Row {
                                    anchors.centerIn: parent; spacing: 6
                                    Repeater {
                                        model: 6
                                        Rectangle {
                                            width: Math.max(12, Math.floor((dimmBody.width - 52) / 6))
                                            height: 12; radius: 1
                                            color: Qt.rgba(Ink.ink.r, Ink.ink.g, Ink.ink.b, 0.52)
                                            border.color: Qt.rgba(Ink.paper.r, Ink.paper.g, Ink.paper.b, 0.16)
                                        }
                                    }
                                }
                            }
                            // Gold contact pins + center notch
                            Row {
                                x: 8; y: 27; spacing: 4
                                Repeater {
                                    model: 14
                                    Rectangle {
                                        required property int index
                                        width: index === 6 ? 8 : Math.max(4, Math.floor((dimmBody.width - 80) / 13))
                                        height: index === 6 ? 2 : 5
                                        radius: 1
                                        color: index === 6 ? "transparent" : Ink.paperCanto
                                        opacity: 0.75
                                    }
                                }
                            }
                        }
                        LabelText { width: parent.width; text: card.dashRamText; font.family: Ink.mono.name; font.pixelSize: 13 }
                        LabelText { width: parent.width; text: qsTr("Disco / · %1%").arg(card.dashDiskPct); color: Ink.muted; font.pixelSize: 12 }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: card.section = 5
                    }
                }

                // Battery card (horizontal AA lithium cell gauge)
                Rectangle {
                    width: (parent.width - 12) / 2; height: parent.height
                    radius: Ink.radiusSharp
                    color: Qt.rgba(Ink.tile.r, Ink.tile.g, Ink.tile.b, 0.72)
                    border.color: Ink.lineControl
                    Column {
                        anchors.fill: parent; anchors.margins: 14; spacing: 10
                        Row {
                            width: parent.width
                            LabelText { width: parent.width - 54; text: qsTr("BATERÍA"); color: Ink.accent; font.family: Ink.mono.name; font.pixelSize: 11 }
                            LabelText {
                                width: 54; horizontalAlignment: Text.AlignRight
                                text: card.desktop.battery < 0 ? "—" : card.desktop.battery + "%"
                                font.family: Ink.notch.name; font.pixelSize: 18
                            }
                        }
                        // Horizontal AA lithium battery cell
                        Item {
                            width: parent.width; height: 34
                            Rectangle {
                                id: cellBody
                                y: 2; width: parent.width - 8; height: 28; radius: 4
                                color: Ink.ink; border.color: Ink.lineControl; border.width: 1.5; clip: true
                                Rectangle {
                                    x: 3; y: 3; height: parent.height - 6; radius: 2
                                    width: Math.max(0, (parent.width - 6) * Math.max(0, Math.min(1, card.desktop.battery / 100)))
                                    color: card.desktop.battery >= 0 && card.desktop.battery <= 20 && !card.desktop.charging ? Ink.alert : Ink.accent
                                    Behavior on width { enabled: Ink.motion > 0; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                                    Rectangle {
                                        anchors.left: parent.left; anchors.right: parent.right; y: 1; height: 3; radius: 1
                                        color: Qt.rgba(1, 1, 1, 0.22)
                                    }
                                }
                                Row {
                                    anchors.fill: parent; anchors.margins: 3
                                    Repeater {
                                        model: 3
                                        Item {
                                            width: (cellBody.width - 6) / 4; height: parent.height
                                            Rectangle {
                                                anchors.right: parent.right; width: 1; height: parent.height
                                                color: Qt.rgba(Ink.ink.r, Ink.ink.g, Ink.ink.b, 0.35)
                                            }
                                        }
                                    }
                                }
                            }
                            // Positive battery terminal cap
                            Rectangle {
                                x: cellBody.width; y: 9; width: 7; height: 14; radius: 2
                                color: Ink.lineControl
                            }
                        }
                        LabelText {
                            width: parent.width
                            text: card.desktop.batteryRemaining
                                ? (card.desktop.charging ? card.desktop.batteryRemaining : qsTr("Restante · %1").arg(card.desktop.batteryRemaining))
                                : (card.desktop.charging ? qsTr("Cargando / AC") : qsTr("En batería"))
                            font.family: Ink.mono.name; font.pixelSize: 13
                        }
                        LabelText {
                            width: parent.width
                            text: (card.desktop.profile || qsTr("Perfil estándar"))
                                + (card.desktop.batteryWatts ? "  ·  " + card.desktop.batteryWatts : "")
                            color: Ink.muted; font.pixelSize: 12
                        }
                    }
                }
            }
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
    // Carátula, transporte y pestañas: se crean al abrir Música por primera vez.
    Loader {
        id: musicLoader
        anchors.fill: parent
        active: false
        visible: card.musicOpen
        readonly property bool wanted: card.musicOpen
        onWantedChanged: if (wanted) active = true
        Component.onCompleted: if (wanted) active = true
        sourceComponent: Item {
            readonly property alias lyrics: lyricsLoader.item
            readonly property alias coverStatus: coverArt.status
            Item {
                id: artwork
                readonly property int coverSize: card.width >= 560 ? 192 : card.width >= 450 ? 160 : 124
                x: 14; y: 62 + card.headerOffset; width: coverSize + 86; height: coverSize + 36; visible: card.musicOpen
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
                    id: vinyl
                    x: card.visible ? 92 : 36; y: 20
                    width: artwork.coverSize - 8; height: width; radius: width / 2; color: Ink.ink
                    Behavior on x { NumberAnimation { duration: Ink.motion; easing.type: Easing.OutCubic } }
                    RotationAnimation on rotation {
                        from: 0; to: 360
                        duration: 5200
                        loops: Animation.Infinite
                        running: card.visible && card.musicOpen && card.music.playing && Ink.motion > 0
                    }
                    Repeater {
                        model: 12
                        Rectangle { required property int index; anchors.centerIn: parent; width: parent.width - 2 - index * 8; height: width; radius: width/2; border.color: "#363839"; color: "transparent" }
                    }
                    Repeater {
                        model: [0, 60, 120, 180, 240, 300]
                        Item {
                            required property int modelData
                            anchors.centerIn: parent
                            width: parent.width; height: 2
                            rotation: modelData
                            Rectangle {
                                x: parent.width * 0.54
                                width: parent.width * 0.42
                                height: parent.modelData % 120 === 0 ? 2 : 1
                                radius: 1
                                color: parent.modelData === 0
                                    ? Qt.rgba(Ink.accent.r, Ink.accent.g, Ink.accent.b, 0.42)
                                    : Qt.rgba(Ink.paper.r, Ink.paper.g, Ink.paper.b, parent.modelData % 120 === 0 ? 0.24 : 0.14)
                            }
                        }
                    }
                    Rectangle {
                        anchors.centerIn: parent; width: 46; height: 46; radius: 23; color: Ink.stock
                        Rectangle { x: 21; y: 4; width: 4; height: 11; radius: 2; color: Ink.stamp }
                        Rectangle { x: 21; y: 31; width: 4; height: 8; radius: 2; color: Ink.ink; opacity: 0.45 }
                        Rectangle { anchors.centerIn: parent; width: 9; height: 9; radius: 4.5; color: Ink.ink }
                    }
                }
                Rectangle { x: 32; y: 20; width: artwork.coverSize; height: width; color: Ink.ink }
                Paper {
                    x: 28; y: 16; width: artwork.coverSize; height: width; clip: true
                    LabelText { anchors.centerIn: parent; text: "\ue340"; color: Ink.ink; font.family: Ink.icons.name; font.pixelSize: 54 }
                    Image {
                        id: coverArt
                        anchors.fill: parent
                        cache: false
                        source: card.coverSource
                        sourceSize.width: 256
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        onStatusChanged: if (status === Image.Error && card.coverRetries < 3) coverRetry.restart()
                    }
                    Rectangle { x: 6; width: 2; height: parent.height; color: "#44202020" }
                }
            }
            Column {
                x: artwork.x + artwork.width + 18; y: artwork.y + 14
                width: parent.width - x - 20; spacing: 10; visible: card.musicOpen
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
                    spacing: Math.max(4, Math.min(12, (parent.width-248)/4))
                    Tap {
                        objectName: "shuffle"
                        width: 46; height: 44
                        symbol: "\ue422"; hint: qsTr("Aleatorio"); selected: card.music.shuffled
                        Accessible.checkable: true; Accessible.checked: selected
                        enabled: card.music.canShuffle; onClicked: card.music.toggleShuffle()
                    }
                    Tap { width: 46; height: 44; symbol: "\ue5a4"; hint: qsTr("Anterior"); enabled: card.music.canPrevious; onClicked: card.music.previous() }
                    Tap { width: 56; height: 44; symbol: card.music.playing ? "\ue39e" : "\ue3d0"; hint: qsTr("Reproducir o pausar"); selected: true; enabled: card.music.canToggle; onClicked: card.music.toggle() }
                    Tap { width: 46; height: 44; symbol: "\ue5a6"; hint: qsTr("Siguiente"); enabled: card.music.canNext; onClicked: card.music.next() }
                    Tap {
                        objectName: "repeat"
                        width: 46; height: 44
                        symbol: card.music.loopMode === "track" ? "\ue3f8" : "\ue3f6"
                        selected: card.music.loopMode !== "off"
                        hint: !selected ? qsTr("Repetición desactivada") : card.music.loopMode === "track" ? qsTr("Repetir pista") : qsTr("Repetir lista")
                        enabled: card.music.canRepeat; onClicked: card.music.cycleRepeat()
                    }
                }
            }
            Row {
                id: tabs
                x: 20; y: 292 + card.headerOffset; width: parent.width - 40; spacing: 8; visible: card.musicOpen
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
            FadeHairline {
                visible: card.visible && card.musicOpen
                x: 20; y: 344 + card.headerOffset
                width: parent.width - 40
            }
            Item {
                x: 20; y: 352 + card.headerOffset; width: parent.width - 40; height: Math.max(0,parent.height-y-14)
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
    }
}
