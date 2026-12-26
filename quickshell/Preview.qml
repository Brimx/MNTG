import QtQuick
import QtQuick.Window
import "."
Window {
    id: root
    signal settingsRequested(string name)
    property var gameSource: demoGame
    GameModel { id: demoGame; session: sample; service: Component { DemoGame {} } }
    property var audioSource: demoAudio
    readonly property alias playerCard: previewPanels.playerCard
    readonly property alias music: track
    property alias editor: previewPanels.editor
    property alias launcher: previewPanels.launcher
    property alias picker: previewPanels.picker
    DemoTray { id: demoTray }
    NoticeStore { id: demoNotices }
    property var noticeSource: demoNotices
    DemoPicker { id: settingsDemo; visible: false }
    property Component pickerFactory: Component { DemoPicker { settingsState: settingsDemo } }
    property alias sampleData: sample
    property alias currentPage: sample.page
    property var overviewSource: demoOverview
    property alias view: scene
    readonly property alias controls: previewPanels.controls
    visible: true
    width: 1920; height: 1080
    color: "#171d29"
    title: "MNTG · Simulación"
    property var styleSource: demoAppearance
    property string surfaceCompanion: ""
    property bool surfaceOsd: false
    property string surfaceOsdMetric: "volume"
    property bool surfaceQueued: false
    readonly property var mainView: {
        const res = surface.result
        if (!res || !res.views) return null
        return res.views.find(item => item.id === "main") ?? null
    }
    readonly property var companionView: {
        const res = surface.result
        if (!res || !res.views) return null
        return res.views.find(item => item.id === "companion") ?? null
    }
    readonly property var osdView: {
        const res = surface.result
        if (!res || !res.views) return null
        return res.views.find(item => item.id === "osd") ?? null
    }
    function surfaceKind(page) {
        if (page === "control" || page === "alerts" || page === "toast") return "sidebar"
        if (page === "clipboard") return "history"
        if (page === "emoji") return "emoji"
        if (page === "launcher") return "apps"
        if (page === "overview") return "overview"
        if (page === "appearance" || page === "gamebar") return "top"
        return "clock"
    }
    function surfaceSpec(id, page, controls) {
        const width = Math.max(1, controls.implicitWidth)
        const height = Math.max(1, controls.implicitHeight)
        const bottom = id === "companion" || controls.picking
        return {
            id: id, kind: controls.compactSession ? "session" : surfaceKind(page),
            anchor: bottom ? "bottom" : "top",
            align: controls.centered ? "center" : "right",
            desiredWidth: width, desiredHeight: height,
            minWidth: Math.min(width, 360),
            minHeight: page === "control" || page === "clock" ? height : Math.min(height, bottom ? 280 : 200),
            priority: id === "companion" ? 2 : 1,
            input: true,
            focus: page === "clipboard" || page === "emoji" || page === "launcher" ? "search"
                : (page === "toast" ? null : "panel"),
            model: page
        }
    }
    function queueSurface() {
        if (surfaceQueued) return
        surfaceQueued = true
        Qt.callLater(root.syncSurfaceNow)
    }
    function syncSurfaceNow() {
        surfaceQueued = false
        const views = []
        if (sample.page) views.push(surfaceSpec("main", sample.page, previewPanels))
        if (surfaceCompanion && companionLoader.item) {
            const controls = companionLoader.item
            views.push(surfaceSpec("companion", surfaceCompanion, controls))
        }
        if (surfaceOsd) views.push({id: "osd", kind: "osd"})
        surface.views = views
        surface.solve()
    }
    onWidthChanged: queueSurface()
    onHeightChanged: queueSurface()
    onSurfaceCompanionChanged: queueSurface()
    onSurfaceOsdChanged: queueSurface()
    Component.onCompleted: queueSurface()
    AppearanceState { id: demoAppearance; service: Component { DemoAppearance {} } }
    AudioModel { id: demoAudio; service: Component { DemoAudio {} } }
    DemoOverview { id: demoOverview; session: sample }
    SurfaceEngine {
        id: surface
        autoSolve: true
        screenWidth: root.width
        screenHeight: root.height
        screenScale: 1
        barHeight: 32
        barVisible: sample.drawers.barEffective
        barIslands: previewBar.islands
        progressMap: ({main: 1, companion: 1, osd: 1})
    }
    QtObject {
        id: sample
        readonly property bool testMode: false
        readonly property bool liveStats: false
        readonly property string dashUptime: "2h 54m"
        readonly property string dashRamText: "9.6 / 15.1 GiB"
        readonly property int dashRamPct: 63
        readonly property int dashDiskPct: 42
        readonly property QtObject drawers: QtObject {
            property bool bar: true
            property bool barAutoHide: false
            property int barThreshold: 6
            property bool barUnified: false
            property bool barHovered: false
            readonly property bool barEffective: bar && (!barAutoHide || barHovered || !!sample.page)
            readonly property bool blocked: locked || fullscreen
            property bool locked: false
            property bool fullscreen: false
        }
        readonly property alias tray: demoTray
        readonly property int noticeCount: root.noticeSource.count
        function openSettings(name = "") { page = ""; root.settingsRequested(name) }
        function appIcon(icon) {
            return icon && /^[a-zA-Z0-9_.-]+$/.test(icon) ? "file:///usr/share/icons/Papirus/48x48/apps/" + icon + ".svg" : ""
        }
        readonly property var game: root.gameSource
        readonly property var sound: root.audioSource
        readonly property var appearance: root.styleSource
        readonly property Component pickerService: root.pickerFactory
        readonly property Component weatherService: Component { DemoWeather {} }
        readonly property Component connectivityService: Component { DemoConnectivity {} }
        readonly property Component displayService: Component { DemoDisplay {} }
        readonly property var overview: root.overviewSource
        property string clock: "21:34"
        property int workspace: 3
        property var spaces: [1,2,3,4]
        property bool wifiAvailable: true
        property bool btAvailable: true
        property bool wifiOn: true
        property bool btOn: true
        readonly property bool wifiConnected: wifiOn && !!wifi
        readonly property int wifiStrength: wifiConnected ? 86 : 0
        readonly property string wifiSymbol: wifiConnected
            ? (wifiStrength > 65 ? "\ue4ea" : wifiStrength > 35 ? "\ue4ee" : "\ue4ec") : "\ue4f2"
        property string wifi: wifiOn ? "Casa" : "Apagado"
        property string bluetooth: btOn ? "Auriculares" : "Apagado"
        property int volume: 68
        property int brightness: 54
        property bool muted: false
        property bool micMuted: false
        property bool micAvailable: true
        property bool charging: false
        property int battery: 78
        property string profile: "Equilibrado"
        readonly property var powerOptions: ["Ahorro","Equilibrado","Rendimiento"]
        readonly property bool powerPending: false
        readonly property var powerState: ({issues:[],asus:profile === "Ahorro" ? "Quiet" : profile === "Rendimiento" ? "Performance" : "Balanced",
            epp:[profile === "Ahorro" ? "power" : profile === "Rendimiento" ? "performance" : "balance_power"],
            lavd:profile === "Ahorro" ? "PowerSave" : profile === "Rendimiento" ? "Gaming" : "Auto",
            no_turbo:profile === "Ahorro" ? "1" : "0"})
        function inspectPower(name) {}
        function selectPower(name) { if (powerOptions.includes(name)) profile = name }
        property string page: "control"
        readonly property var charge: batteryDemo
        property bool scanning: false
        property string linkMessage: ""
        property var wifiRows: [
            {key:"a",name:"Casa",connected:true,known:true,secured:true,strength:97},
            {key:"b",name:"Estudio",connected:false,known:false,secured:true,strength:76},
            {key:"c",name:"Invitados",connected:false,known:false,secured:false,strength:45}]
        property var btRows: [
            {key:"d",name:"Auriculares",connected:true,known:true},
            {key:"e",name:"Teclado",connected:false,known:true},
            {key:"f",name:"Altavoz",connected:false,known:false}]
        function scan(kind) { scanning=true; linkMessage=""; timeout.restart() }
        function stopScan() { scanning=false; timeout.stop() }
        function link(kind,key,secret) { stopScan(); linkMessage="Simulación completada" }
        function power(action) { page="" }
        property bool recording: false
        property string recordingElapsed: ""
        property int toastDuration: 5
        property bool toastHeld: false
        function holdToast(hovered) { toastHeld = hovered }
        property NoticePolicy notices: NoticePolicy { id: quietPolicy }
        property alias dnd: quietPolicy.dnd
        readonly property alias quietMinutes: quietPolicy.quietMinutes
        readonly property alias quietUntil: quietPolicy.quietUntil
        readonly property alias dndAllow: quietPolicy.allowed
        readonly property alias seenApps: quietPolicy.seen
        property var pinnedNotice: null
        function critical(notice) { return quietPolicy.critical(notice) }
        function quiet(minutes) { quietPolicy.quiet(minutes) }
        function allowApp(name, on) { quietPolicy.allow(name, on) }
        property bool awake: false
        property bool canAwake: true
        property bool canDnd: true
        property bool canLock: true
        property bool canRecord: true
        property string error: ""
        property string displayInfo: "1920 × 1200   /   60 Hz"
        function toggle(name) { if (name === "bar") drawers.bar = !drawers.bar; else page = name === page ? "" : name }
        function openControl(detail = "") {
            if (page === "control" && (root.controls?.detail ?? "") === detail) { page = ""; return }
            if (page !== "control") page = "control"
            Qt.callLater(() => { if (root.controls) root.controls.detail = detail })
        }
        function go(n) { workspace=n; if (!spaces.includes(n)) spaces=spaces.concat(n) }
        function mute() { muted=!muted }
        function mic() { micMuted=!micMuted }
        function setVolume(n) { volume=n }
        function setBrightness(n) { brightness=n }
        function toggleWifi() { wifiOn=!wifiOn }
        function toggleBt() { btOn=!btOn }
        function record() { recording=!recording }
        function wake() { awake=!awake }
        function lock() { page="" }
        function suspend() { page="" }
    }
    Timer { id: timeout; interval: 500; onTriggered: sample.scanning=false }
    QtObject {
        id: batteryDemo
        property int limit: 80
        property bool available: true
        property bool busy: false
        property string message: ""
        function refresh() {}
        function applyLimit(value) { limit=value; message="Límite simulado" }
    }
    QtObject {
        id: track
        property string player: "Reproductor"
        property string title: "Harder, Better, Faster, Stronger"
        property string artist: "Daft Punk"
        property string cover: Qt.resolvedUrl("../assets/music/harder-better-faster-stronger.jpg")
        property bool available: true
        property bool playing: true
        property int duration: 228
        property int position: 88
        property string trackUrl: ""
        property bool canSeek: true
        property var players: ["Reproductor"]
        function jump(seconds) { if (canSeek) position = Math.round(seconds) }
        property bool canPrevious: true
        property bool canNext: true
        property bool canToggle: true
        property bool canShuffle: true
        property bool canRepeat: true
        property bool shuffled: false
        property string loopMode: "off"
        function toggleShuffle() { shuffled = !shuffled }
        function cycleRepeat() { loopMode = loopMode === "off" ? "list" : loopMode === "list" ? "track" : "off" }
        function toggle() { playing=!playing }
        function previous() { position=0 }
        function next() { position=0 }
    }
    Item {
        id: scene; anchors.fill: parent; focus: true
        Canvas {
            anchors.fill: parent
            onPaint: {
                const g = getContext("2d")
                g.fillStyle = "#101827"
                g.fillRect(0,0,width,height)
                for(let j=0;j<132;j++) {
                    g.beginPath()
                    const t = j/132
                    g.strokeStyle = Qt.rgba(.34,.58,.99,.2+.42*Math.pow(Math.sin(t*6),2))
                    g.lineWidth = j%9===0 ? 1.65 : .85
                    for(let i=0;i<=width;i+=3) {
                        const y=height*(.36+.68*t+.10*Math.cos(i/114-4*t)+.14*Math.sin(i/174+t*6)-.24*Math.exp(-Math.pow((i-290-180*t)/155,2)))
                        if(i===0)g.moveTo(i,y);else g.lineTo(i,y)
                    }
                    g.stroke()
                }
            }
        }
        Image {
            id: backdrop
            anchors.fill: parent
            source: "../assets/wallpaper/mntg-wallpaper.jpg"
            fillMode: Image.PreserveAspectCrop
            asynchronous: false
            cache: true
        }
        WallpaperArt {
            anchors.fill: parent; large: true
            visible: !!Ink.applied.tone || !!Ink.wallpaper
            entry: Ink.applied
        }
        SurfaceContacts { contacts: surface.result?.contacts ?? [] }
        SurfaceFrame {
            anchors.fill: parent; z: 1.5
            visible: sample.drawers.bar && !sample.drawers.locked && !sample.drawers.fullscreen
            frame: surface.result?.frame
        }
        SurfaceSilhouette {
            anchors.fill: parent
            z: 1
            geometry: surface.result
        }
        Bar {
            id: previewBar
            z: 2
            anchors.top: parent.top; width: parent.width
            visible: sample.drawers.barEffective
            dataSource: sample; session: sample
        }
        Item {
            id: previewBarThreshold
            z: 4
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            height: Math.max(2, Math.min(24, sample.drawers.barThreshold))
            visible: sample.drawers.barAutoHide && sample.drawers.bar
            HoverHandler {
                onHoveredChanged: {
                    if (hovered) sample.drawers.barHovered = true
                    else if (!sample.page) sample.drawers.barHovered = false
                }
            }
        }
        Panels {
            id: previewPanels
            z: 3
            x: root.mainView ? root.mainView.rect.x : (centered ? (parent.width - width) / 2 : parent.width - width)
            y: root.mainView ? root.mainView.rect.y : (picking ? parent.height - height : 32)
            width: root.mainView ? root.mainView.rect.width : implicitWidth
            height: root.mainView ? root.mainView.rect.height : implicitHeight
            visible: !!sample.page && !(surface.result?.suspendedIds ?? []).includes("main")
            session: sample
            dataSource: sample
            notifications: root.noticeSource
            music: track
            onImplicitWidthChanged: root.queueSurface()
            onImplicitHeightChanged: root.queueSurface()
        }
        Loader {
            id: companionLoader
            z: 3
            active: root.surfaceCompanion !== ""
            visible: active && root.surfaceCompanion !== "" && !!root.companionView
            x: root.companionView ? root.companionView.rect.x : 0
            y: root.companionView ? root.companionView.rect.y : 0
            width: root.companionView ? root.companionView.rect.width : 0
            height: root.companionView ? root.companionView.rect.height : 0
            sourceComponent: Panels {
                width: companionLoader.width; height: companionLoader.height
                visible: true
                forcedPage: root.surfaceCompanion
                pageOverride: root.surfaceCompanion
                isolatedPage: true
                focusOwner: false
                soundOwner: false
                session: sample
                dataSource: sample
                notifications: root.noticeSource
                music: track
            }
            onLoaded: root.queueSurface()
            onActiveChanged: root.queueSurface()
        }
        Osd {
            id: surfaceOsdItem
            z: 4
            visible: root.surfaceOsd && !!root.osdView
            x: root.osdView ? root.osdView.rect.x : 0
            y: root.osdView ? root.osdView.rect.y : 0
            width: root.osdView ? root.osdView.rect.width : 0
            height: root.osdView ? root.osdView.rect.height : 0
            metric: root.surfaceOsdMetric
            volume: sample.volume
            brightness: sample.brightness
            muted: sample.muted
        }
        Connections {
            target: sample
            function onPageChanged() { root.syncSurfaceNow(); root.queueSurface() }
        }
        Connections {
            target: previewPanels
            function onImplicitWidthChanged() { root.queueSurface() }
            function onImplicitHeightChanged() { root.queueSurface() }
            function onPickingChanged() { root.syncSurfaceNow(); root.queueSurface() }
            function onCenteredChanged() { root.syncSurfaceNow(); root.queueSurface() }
            function onPageChanged() { root.syncSurfaceNow(); root.queueSurface() }
        }
        Connections {
            target: previewBar
            function onIslandsChanged() { root.queueSurface() }
        }
    }
}
