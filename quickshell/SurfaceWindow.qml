import QtQuick
import Quickshell
import Quickshell.Wayland
import "."
import "SurfaceViews.js" as SurfaceViews

// One drawing group per screen: bar, main panel, bottom picker and input-less OSD
// share a silhouette and input Region.
PanelWindow {
    id: win
    readonly property var controls: mainSlot.panels?.controls
    required property var session
    required property var dataSource
    required property var music
    required property var notifications
    required property bool activeScreen
    required property bool outputFullscreen
    readonly property bool frameShown: !session.testMode && !session.drawers.locked
        && !outputFullscreen && !(activeScreen && session.drawers.fullscreen) && session.drawers.bar

    property string osdMetric: "volume"
    property bool osdAuto: false
    property bool osdHoverMode: false
    property bool osdOpen: false
    property bool osdClosing: false
    property real osdProgress: 1
    property int lastVolume: -2
    property int lastBrightness: -2
    property bool osdArmed: false
    property bool syncQueued: false

    readonly property bool reducedMotion: Ink.motion === 0
    readonly property bool barShown: !session.testMode && !session.drawers.locked
        && (session.drawers.barEffective ?? session.drawers.bar)
    property real barProgress: barShown ? 1 : 0
    Behavior on barProgress {
        enabled: !win.reducedMotion
        NumberAnimation {
            duration: win.barShown ? Ink.motionEnter : Ink.motionExit
            easing.type: win.barShown ? Easing.OutCubic : Easing.InCubic
        }
    }
    readonly property bool pagesAllowed: activeScreen && !session.drawers.blocked && !session.testMode
    readonly property string mainRequested: pagesAllowed ? (session.drawers.mainPage ?? "") : ""
    readonly property string bottomRequested: pagesAllowed ? (session.drawers.bottomPage ?? "") : ""
    readonly property bool osdRequested: activeScreen && !session.testMode && !session.drawers.locked
        && (session.drawers.osd || osdAuto || osdHoverMode)
    readonly property bool panelInteractive: activeScreen && !session.testMode
        && session.drawers.interactive && (
            (!!mainSlot.currentPage && !mainSlot.closing && mainSlot.currentPage !== "toast")
            || (!!bottomSlot.currentPage && !bottomSlot.closing))
    readonly property var mainView: {
        const res = engine.result
        if (!res || !res.views) return null
        return res.views.find(item => item.id === "main") ?? null
    }
    readonly property var bottomView: {
        const res = engine.result
        if (!res || !res.views) return null
        return res.views.find(item => item.id === "bottom") ?? null
    }
    readonly property var osdView: {
        const res = engine.result
        if (!res || !res.views) return null
        return res.views.find(item => item.id === "osd") ?? null
    }

    visible: !session.testMode && (frameShown || barShown || barProgress > 0 || !!mainSlot.currentPage
        || !!bottomSlot.currentPage || osdOpen)
    anchors { top: true; bottom: true; left: true; right: true }
    // SurfaceReserve owns the bar reservation. The frame must reach physical edges.
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: SurfaceRegion { bands: engine.result && engine.result.regionBands ? engine.result.regionBands : [] }
    WlrLayershell.layer: mainSlot.currentPage === "gamebar" && !mainSlot.closing
        && (win.outputFullscreen || win.session.drawers.fullscreen)
        ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: win.panelInteractive ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    function kindFor(page) {
        if (page === "control" || page === "alerts" || page === "toast") return "sidebar"
        if (page === "clipboard") return "history"
        if (page === "emoji") return "emoji"
        if (page === "launcher") return "apps"
        if (page === "overview") return "overview"
        if (page === "appearance" || page === "gamebar") return "top"
        return "clock"
    }

    function buildView(id, slot) {
        const page = slot.currentPage
        if (!page || !slot.panels) return null
        const kind = slot.panels.compactSession ? "session" : kindFor(page)
        const width = Math.max(1, slot.panels.implicitWidth)
        const height = Math.max(1, slot.panels.implicitHeight)
        const bottom = id === "bottom" || slot.panels.picking
        return {
            id: id,
            kind: kind,
            anchor: bottom ? "bottom" : "top",
            align: slot.panels.centered ? "center" : "right",
            desiredWidth: width,
            desiredHeight: height,
            minWidth: Math.min(width, 360),
            minHeight: page === "control" || page === "clock" ? height : Math.min(height, bottom ? 280 : 200),
            priority: id === "bottom" ? 2 : 1,
            input: true,
            focus: (page === "clipboard" || page === "emoji" || page === "launcher")
                ? "search" : (page === "toast" ? null : "panel"),
            model: page
        }
    }

    function buildViews() {
        const out = []
        if (mainSlot.currentPage) {
            const view = buildView("main", mainSlot)
            if (view) out.push(view)
        }
        if (bottomSlot.currentPage) {
            const view = buildView("bottom", bottomSlot)
            if (view) out.push(view)
        }
        if (osdOpen) out.push({
            id: "osd",
            kind: "osd",
            input: true,
            desiredHeight: osdMetric === "both" ? 452 : 216
        })
        return out
    }

    function progressSnapshot() {
        const out = {}
        if (mainSlot.currentPage) out.main = 1
        if (bottomSlot.currentPage) out.bottom = 1
        if (osdOpen) out.osd = osdProgress
        return out
    }

    function queueSync() {
        if (syncQueued) return
        syncQueued = true
        Qt.callLater(win.syncNow)
    }

    function syncNow() {
        syncQueued = false
        if (session.testMode) {
            if (engine.views.length) engine.views = []
            return
        }
        engine.progressMap = progressSnapshot()
        engine.views = buildViews()
    }

    function updateProgress() {
        if (session.testMode) return
        engine.progressMap = progressSnapshot()
    }

    function restoreFocus() {
        if (session.testMode || session.drawers.blocked) return
        const focus = session.drawers.focusPage ?? ""
        if (!focus) return
        const id = (focus === "clipboard" || focus === "emoji" || focus === "launcher") ? "search" : "panel"
        if (mainSlot.currentPage === focus && mainSlot.focusOwner) mainSlot.restoreFocus(id)
        else if (bottomSlot.currentPage === focus && bottomSlot.focusOwner) bottomSlot.restoreFocus(id)
    }

    function armOsd() {
        win.lastVolume = dataSource.volume
        win.lastBrightness = dataSource.brightness
        win.osdArmed = true
    }

    function armOsdHide(interval) {
        if (osdSurface.pressed || interval <= 0) {
            osdTimeout.stop()
            return
        }
        osdTimeout.interval = interval
        osdTimeout.restart()
    }

    function armOsdForHover(hovered) {
        if (osdSurface.pressed) return
        if (win.osdHoverMode)
            armOsdHide(hovered ? 1300 : 450)
        else if (win.osdAuto)
            armOsdHide(hovered ? 1800 : 1200)
        else
            osdTimeout.stop()
    }

    function closeHoverOsd() {
        if (!win.osdHoverMode) return
        osdTimeout.stop()
        win.osdHoverMode = false
        win.session.drawers.osdHovered = false
        win.syncOsd()
    }

    function showOsd(metric) {
        if (!activeScreen || session.testMode) return
        // Mientras se arrastra o se está usando el OSD interactivo no se cambia
        // a modo automático ni se colapsa el dual en una sola métrica.
        if (win.osdHoverMode || osdSurface.pressed) return
        win.osdHoverMode = false
        win.session.drawers.osdHovered = false
        win.osdMetric = metric
        win.osdAuto = true
        win.syncOsd()
        armOsdHide(1500)
    }

    function showHoverOsd() {
        if (session.testMode || session.drawers.locked || session.drawers.blocked) return
        if (session.drawers.hasPanel || win.osdHoverMode) return
        win.osdAuto = false
        win.osdMetric = "both"
        win.osdHoverMode = true
        win.session.drawers.osdHovered = true
        win.syncOsd()
        armOsdHide(osdHoverHandler.hovered ? 1300 : 500)
    }

    function noteVolume(value) {
        if (!osdArmed) return
        if (value < 0) { lastVolume = value; return }
        if (lastVolume >= 0 && value !== lastVolume) showOsd("volume")
        lastVolume = value
    }

    function noteBrightness(value) {
        if (!osdArmed) return
        if (value < 0) { lastBrightness = value; return }
        if (lastBrightness >= 0 && value !== lastBrightness) showOsd("brightness")
        lastBrightness = value
    }

    function finishOsd() {
        osdOpenAnim.stop()
        osdCloseAnim.stop()
        osdTimeout.stop()
        osdOpen = false
        osdClosing = false
        // Si sobrevive a un bloqueo o cambio de monitor, el OSD reaparece sin temporizador.
        osdAuto = false
        osdHoverMode = false
        win.session.drawers.osdHovered = false
        osdProgress = 0
        queueSync()
    }

    function syncOsd() {
        if (session.testMode) return
        if (osdRequested) {
            const reopen = osdClosing || osdProgress < 1
            if (osdClosing) osdCloseAnim.stop()
            osdClosing = false
            if (!osdOpen) {
                osdOpen = true
                osdProgress = reducedMotion ? 1 : 0
                if (!reducedMotion) osdOpenAnim.restart()
            } else if (reopen && !reducedMotion && !osdOpenAnim.running) {
                osdOpenAnim.restart()
            } else if (reopen && reducedMotion) {
                osdProgress = 1
            }
            queueSync()
        } else if (osdOpen) {
            if (session.drawers.locked || reducedMotion) finishOsd()
            else if (!osdClosing) {
                osdOpenAnim.stop()
                osdClosing = true
                osdCloseAnim.restart()
            }
        }
    }

    onOsdProgressChanged: win.updateProgress()
    onOsdOpenChanged: win.queueSync()
    onOsdRequestedChanged: win.syncOsd()
    onActiveScreenChanged: { win.queueSync(); win.restoreFocus() }

    Component.onCompleted: {
        armOsd()
        syncOsd()
        queueSync()
    }

    Connections {
        target: win.session
        function onRecordingChanged() { win.queueSync() }
    }
    Connections {
        target: win.session.drawers
        function onBarChanged() { win.queueSync() }
        function onOsdChanged() { win.syncOsd() }
        function onFocusPageChanged() { win.restoreFocus() }
        function onHasPanelChanged() { if (win.session.drawers.hasPanel) win.closeHoverOsd() }
        function onBlockedChanged() { if (win.session.drawers.blocked) win.closeHoverOsd() }
    }
    Connections {
        target: win.dataSource
        function onVolumeChanged() { win.noteVolume(win.dataSource.volume) }
        function onBrightnessChanged() { win.noteBrightness(win.dataSource.brightness) }
        function onMutedChanged() {
            if (win.osdArmed && win.activeScreen && !win.session.testMode) win.showOsd("volume")
        }
    }
    Connections {
        target: mainSlot
        function onProgressChanged() { win.updateProgress() }
        function onCurrentPageChanged() { win.queueSync() }
        function onMetricsChanged() { win.queueSync() }
        function onOpened() { win.restoreFocus() }
        function onFocusRequested() { win.restoreFocus() }
    }
    Connections {
        target: bottomSlot
        function onProgressChanged() { win.updateProgress() }
        function onCurrentPageChanged() { win.queueSync() }
        function onMetricsChanged() { win.queueSync() }
        function onOpened() { win.restoreFocus() }
        function onFocusRequested() { win.restoreFocus() }
    }
    Timer {
        id: osdArm
        interval: 900
        running: true
        onTriggered: win.armOsd()
    }
    Timer {
        id: osdTimeout
        onTriggered: {
            if (osdSurface.pressed) return
            if (win.osdHoverMode) {
                win.closeHoverOsd()
            } else if (win.osdAuto) {
                win.osdAuto = false
                win.syncOsd()
            }
        }
    }

    NumberAnimation {
        id: osdOpenAnim
        target: win
        property: "osdProgress"
        to: 1
        duration: win.reducedMotion ? 0 : 200
        easing.type: Easing.OutCubic
    }
    NumberAnimation {
        id: osdCloseAnim
        target: win
        property: "osdProgress"
        to: 0
        duration: win.reducedMotion ? 0 : 150
        easing.type: Easing.InCubic
        onFinished: win.finishOsd()
    }

    Binding {
        target: win.dataSource.sound
        property: "active"
        value: (!mainSlot.closing && mainSlot.currentPage === "control"
                && mainSlot.panels?.controls?.detail === "Audio")
            || (!mainSlot.closing && mainSlot.currentPage === "clock"
                && mainSlot.panels?.playerCard?.section === 2 && win.music.available)
    }

    SurfaceEngine {
        id: engine
        autoSolve: true
        screenWidth: win.screen ? win.screen.width : 1024
        screenHeight: win.screen ? win.screen.height : 600
        screenScale: win.screen ? win.screen.devicePixelRatio : 1
        barVisible: win.barShown
        barHeight: 32
        barIslands: strip.islands
        sensors: win.barShown && win.session.drawers.barAutoHide
            ? [{x: 0, y: 0, width: strip.width, height: 2}]
            : []
        reducedMotion: win.reducedMotion
    }

    readonly property real panelSyncOpacity: Math.max(
        mainSlot.visible ? mainSlot.opacity : 0,
        bottomSlot.visible ? bottomSlot.opacity : 0,
        osdOpen ? osdProgress : 0
    )
    SurfaceContacts {
        contacts: engine.result?.contacts ?? []
        syncOpacity: Math.min(win.barProgress, mainSlot.visible ? mainSlot.opacity : 0)
    }
    SurfaceFrame {
        x: 0; y: strip.y; width: parent.width; height: parent.height; z: 0.5
        visible: win.frameShown && (win.barShown || win.barProgress > 0)
        opacity: win.barProgress
        frame: engine.result?.frame
    }
    SurfaceSilhouette {
        id: silhouette
        anchors.fill: parent
        z: 0
        visible: win.panelSyncOpacity > 0
        opacity: win.panelSyncOpacity
        geometry: engine.result
    }

    Bar {
        id: strip
        z: 1
        width: parent.width
        height: 32
        y: Math.round((win.barProgress - 1) * height)
        opacity: win.barProgress
        visible: win.barShown || win.barProgress > 0
        session: win.session
        dataSource: win.dataSource
        HoverHandler {
            id: barHover
            enabled: !!win.session.drawers.barAutoHide
            margin: 12
            onHoveredChanged: {
                if (hovered) {
                    barHideDelay.stop()
                    win.session.drawers.barHovered = true
                } else {
                    barHideDelay.restart()
                }
            }
        }
        Connections {
            target: win.session.drawers
            function onBarHoveredChanged() {
                if (win.session.drawers.barHovered && win.session.drawers.barAutoHide && !barHover.hovered)
                    barHideDelay.restart()
            }
        }
        Timer {
            id: barHideDelay
            interval: 380
            onTriggered: if (!barHover.hovered) win.session.drawers.barHovered = false
        }
    }

    SurfaceSlot {
        id: mainSlot
        slotId: "main"
        z: 2
        session: win.session
        dataSource: win.dataSource
        music: win.music
        notifications: win.notifications
        requestedPage: win.mainRequested
        activeScreen: win.activeScreen
        viewData: win.mainView
        availableWidth: win.screen ? win.screen.width : 1024
        availableHeight: Math.max(1, (win.screen ? win.screen.height : 600) - 32)
        focusOwner: !win.session.testMode && !win.session.drawers.blocked
            && win.session.drawers.focusPage !== "" && win.session.drawers.focusPage === mainSlot.currentPage
    }

    SurfaceSlot {
        id: bottomSlot
        slotId: "bottom"
        z: 3
        session: win.session
        dataSource: win.dataSource
        music: win.music
        notifications: win.notifications
        requestedPage: win.bottomRequested
        activeScreen: win.activeScreen
        viewData: win.bottomView
        availableWidth: win.screen ? win.screen.width : 1024
        availableHeight: Math.max(1, (win.screen ? win.screen.height : 600) - 32)
        focusOwner: !win.session.testMode && !win.session.drawers.blocked
            && win.session.drawers.focusPage !== "" && win.session.drawers.focusPage === bottomSlot.currentPage
    }

    Osd {
        id: osdSurface
        z: 4
        x: win.osdView ? win.osdView.rect.x : 0
        y: win.osdView ? win.osdView.rect.y : 0
        width: win.osdView ? win.osdView.rect.width : 0
        height: win.osdView ? win.osdView.rect.height : 0
        Behavior on y { enabled: !win.reducedMotion && win.osdOpen; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        Behavior on height { enabled: !win.reducedMotion && win.osdOpen; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        visible: win.osdOpen && !!win.osdView
        metric: win.osdMetric
        interactive: win.osdOpen
        volume: win.dataSource.volume !== undefined ? win.dataSource.volume : -1
        brightness: win.dataSource.brightness !== undefined ? win.dataSource.brightness : -1
        muted: !!win.dataSource.muted
        onVolumePicked: pct => win.dataSource.setVolume(pct)
        onBrightnessPicked: pct => win.dataSource.setBrightness(pct)
        onMuteToggled: win.dataSource.mute()
        HoverHandler {
            id: osdHoverHandler
            enabled: win.osdOpen
            margin: 14
            onHoveredChanged: win.armOsdForHover(hovered)
            onPointChanged: if (hovered && !osdSurface.pressed) win.armOsdForHover(true)
        }
        Connections {
            target: osdSurface
            function onPressedChanged() {
                if (osdSurface.pressed)
                    osdTimeout.stop()
                else
                    win.armOsdForHover(osdHoverHandler.hovered)
            }
        }
    }
}
