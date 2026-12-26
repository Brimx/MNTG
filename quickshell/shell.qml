//@ pragma DefaultEnv QS_DROP_EXPENSIVE_FONTS=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Notifications
import "."

ShellRoot {
    id: root
    Binding {
        target: Ink
        property: "fontRoot"
        value: "file://" + Quickshell.shellPath("../assets/fonts") + "/"
    }
    settings.watchFiles: false
    readonly property bool testMode: Quickshell.env("MNTG_TEST") === "1"
    readonly property string recorder: Quickshell.env("MNTG_RECORDER") || ""
    readonly property string powerScript: Quickshell.env("MNTG_POWER") || ""
    readonly property string runtime: Quickshell.env("XDG_RUNTIME_DIR")
    readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
    readonly property string shellConfigPath: configHome + "/mntg/shell.json"
    property bool shellConfigHydrating: false
    property bool shellConfigLoaded: false
    function applyShellConfig(cfg) {
        if (!cfg || typeof cfg !== "object") return
        shellConfigHydrating = true
        if (typeof cfg.bar === "boolean") screenState.bar = cfg.bar
        if (typeof cfg.barAutoHide === "boolean") screenState.barAutoHide = cfg.barAutoHide
        if (typeof cfg.barThreshold === "number") screenState.barThreshold = Math.max(2, Math.min(24, Math.round(cfg.barThreshold)))
        if (typeof cfg.barUnified === "boolean") screenState.barUnified = cfg.barUnified
        if (typeof cfg.toastDuration === "number") toastDuration = Math.max(1, Math.min(30, Math.round(cfg.toastDuration)))
        if (typeof cfg.reduceMotion === "boolean") Ink.reduceMotion = cfg.reduceMotion
        if (typeof cfg.glassOpacity === "number") Ink.glassOpacity = Math.max(0.4, Math.min(1, cfg.glassOpacity))
        if (typeof cfg.textureIntensity === "string" && ["subtle", "normal", "vivid"].includes(cfg.textureIntensity))
            Ink.textureIntensity = cfg.textureIntensity
        if (["auto", "lrclib", "netease", "local"].includes(cfg.lyricsProvider)) Ink.lyricsProvider = cfg.lyricsProvider
        notices.restore(cfg)
        shellConfigHydrating = false
    }
    function scheduleShellSave() {
        if (root.testMode || shellConfigHydrating || !shellConfigLoaded) return
        shellConfigSaveDelay.restart()
    }
    FileView {
        id: shellConfigFile
        path: root.testMode ? "" : root.shellConfigPath
        printErrors: false
        watchChanges: true
        onLoaded: {
            try {
                const raw = text().trim()
                if (raw) root.applyShellConfig(JSON.parse(raw))
            } catch (e) {}
            root.shellConfigLoaded = true
        }
        onLoadFailed: root.shellConfigLoaded = true
        onFileChanged: reload()
    }
    Timer {
        id: shellConfigSaveDelay
        interval: 220
        onTriggered: {
            if (root.testMode || !root.shellConfigPath) return
            const payload = JSON.stringify(Object.assign(notices.state(), {
                bar: screenState.bar,
                barAutoHide: screenState.barAutoHide,
                barThreshold: screenState.barThreshold,
                barUnified: screenState.barUnified,
                toastDuration: root.toastDuration,
                reduceMotion: Ink.reduceMotion,
                glassOpacity: Number(Ink.glassOpacity.toFixed(2)),
                textureIntensity: Ink.textureIntensity,
                lyricsProvider: Ink.lyricsProvider
            }), null, 2) + "\n"
            Quickshell.execDetached([
                "/usr/bin/python3", "-c",
                "import pathlib, sys, tempfile, os; p = pathlib.Path(sys.argv[1]); p.parent.mkdir(mode=0o700, parents=True, exist_ok=True); fd, tmp = tempfile.mkstemp(dir=p.parent, prefix='.shell.json.'); os.write(fd, sys.argv[2].encode()); os.close(fd); os.replace(tmp, p)",
                root.shellConfigPath, payload
            ])
        }
    }
    Connections {
        target: screenState
        function onBarChanged() { root.scheduleShellSave() }
        function onBarAutoHideChanged() { root.scheduleShellSave() }
        function onBarThresholdChanged() { root.scheduleShellSave() }
        function onBarUnifiedChanged() { root.scheduleShellSave() }
    }
    Connections {
        target: Ink
        function onReduceMotionChanged() { root.scheduleShellSave() }
        function onGlassOpacityChanged() { root.scheduleShellSave() }
        function onTextureIntensityChanged() { root.scheduleShellSave() }
        function onLyricsProviderChanged() { root.scheduleShellSave() }
    }
    onToastDurationChanged: scheduleShellSave()
    property alias page: screenState.page
    readonly property alias drawers: screenState
    NoticePolicy { id: notices; criticalUrgency: NotificationUrgency.Critical; onChanged: root.scheduleShellSave() }
    property alias dnd: notices.dnd
    readonly property alias quietMinutes: notices.quietMinutes
    readonly property alias quietUntil: notices.quietUntil
    readonly property alias dndAllow: notices.allowed
    readonly property alias seenApps: notices.seen
    readonly property int noticeCount: history.count
    NoticeStore {
        id: history
        onCountChanged: if (!count && root.page === "toast") root.page = ""
        // Al descartar el crítico en pantalla se cierra su toast, que no tiene temporizador.
        onItemsChanged: {
            if (!dismiss.pinned || items.some(entry => entry.notice === dismiss.pinned)) return
            dismiss.release()
            if (root.page === "toast") root.page = ""
        }
    }
    property int toastDuration: 5
    function quiet(minutes) { notices.quiet(minutes) }
    function allowApp(name, on) { notices.allow(name, on) }
    function critical(notice): bool { return notices.critical(notice) }
    readonly property var pinnedNotice: dismiss.pinned
    onDndChanged: if (dnd && page === "toast" && !dismiss.pinned) page = ""
    function openSettings(name = "") {
        if (screenState.locked) return
        screenState.closeAll()
        if (preferences.item) return preferences.item.present(name)
        pendingSettings = name // se abre al terminar de cargar
        loadSettings()
    }
    // Ajustes no hace falta para el primer fotograma: se compila aparte y se crea después.
    property Component settingsWarmup: null
    property var pendingSettings: null
    function loadSettings() {
        if (String(preferences.source)) return
        preferences.setSource("SettingsWindow.qml", {
            session: root,
            desktop: Qt.binding(() => root.testMode ? probe.item : desktopLoader.item?.settingsSource ?? null),
            locked: Qt.binding(() => screenState.locked)
        })
    }
    Loader {
        id: preferences
        onLoaded: {
            if (root.pendingSettings !== null) item.present(root.pendingSettings)
            root.pendingSettings = null
        }
    }
    Timer {
        interval: 300; running: true
        onTriggered: {
            root.settingsWarmup = Qt.createComponent("SettingsWindow.qml", Component.Asynchronous)
            if (root.settingsWarmup.status === Component.Loading) root.settingsWarmup.statusChanged.connect(root.loadSettings)
            else root.loadSettings()
        }
    }
    readonly property bool canDnd: true
    readonly property bool canLock: !!powerScript && powerInfo.state.awake !== undefined
    readonly property bool canAwake: canLock
    readonly property bool canRecord: !!recorder && registered
    property bool registered: false
    readonly property bool recording: recordInfo.state.active === true
    readonly property bool awake: powerInfo.state.awake === true
    readonly property alias recordingElapsed: recordClock.elapsed
    RecordingClock { id: recordClock; active: root.recording; started: recordInfo.state.started ?? 0 }
    readonly property string error: recordInfo.state.error || powerInfo.state.error || ""
    readonly property alias appearance: appearanceState
    AppearanceState { id: appearanceState; service: Component { PickerProcess {} } }
    readonly property alias game: gameModel
    GameModel { id: gameModel; service: Component { PickerProcess {} }
        session: root }
    Charge { id: batterySettings }
    ScreenState { id: screenState; locked: powerInfo.state.locked === true }
    Shortcuts { state: screenState }
    readonly property var charge: batterySettings
    function power(action) {
        if (root.testMode || root.page !== "control" || root.recording) return
        if (action === "Cerrar sesión") Quickshell.execDetached(["hyprctl","dispatch","hl.dsp.exit()"])
        if (action === "Reiniciar" || action === "Apagar")
            Quickshell.execDetached(["systemctl", action === "Apagar" ? "poweroff" : "reboot"])
    }
    readonly property string displayInfo: Quickshell.screens.map(s => s.name + "  ·  " + s.width + " × " + s.height).join("    ")
    readonly property string controlDetail: {
        const controls = root.testMode ? visual.item?.controls : desktopLoader.item?.activeSurface?.controls
        return root.page === "control" ? (controls?.detail ?? "") : ""
    }
    function toggle(name: string): void { screenState.toggle(name) }
    function openControl(detail = ""): void {
        if (screenState.blocked) return
        const controls = root.testMode ? visual.item?.controls : desktopLoader.item?.activeSurface?.controls
        if (root.page === "control" && (controls?.detail ?? "") === detail) {
            screenState.closePage("control")
            return
        }
        if (root.page !== "control") screenState.toggle("control")
        Qt.callLater(() => {
            if (root.page !== "control" || screenState.blocked) return
            const target = root.testMode ? visual.item?.controls : desktopLoader.item?.activeSurface?.controls
            if (target) target.detail = detail
        })
    }
    function invoke(script, action) {
        if (script && !testMode) Quickshell.execDetached(["/usr/bin/python3","-B","-E","-s",script,action])
    }
    function lock() { page = ""; invoke(powerScript, "lock") }
    function suspend() { page = ""; invoke(powerScript, "lock-suspend") }
    function wake() { invoke(powerScript, "awake") }
    function record() { page = ""; invoke(recorder, recording ? "stop" : "toggle") }
    component StateFile: FileView {
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        readonly property var state: {
            try { return path ? JSON.parse(text()) : ({}) }
            catch (e) { return ({}) }
        }
    }
    StateFile { id: recordInfo; path: root.recorder ? root.runtime+"/mntg-recording.json" : "" }
    StateFile { id: powerInfo; path: root.powerScript ? root.runtime+"/mntg-energy.json" : "" }
    Process {
        id: registerBar
        command: ["/usr/bin/python3","-B",root.recorder,"bar-ready",String(Quickshell.processId)]
        onExited: code => { root.registered = code === 0 }
    }
    Timer {
        property int attempts: 0
        interval: 500; repeat: true
        running: !!root.recorder && !root.registered && !root.testMode && root.barVisible && attempts < 12
        onTriggered: if (!registerBar.running) { attempts++; registerBar.running = true }
    }
    IpcHandler {
        target: "desktop"
        function ready(): bool { return root.testMode ? probe.status === Loader.Ready && visual.status === Loader.Ready && mediaProbe.status === Loader.Ready : root.barVisible }
        function testMusic(section: int): string {
            if (!root.testMode || !visual.item || root.page !== "clock") return "closed"
            const card = visual.item.playerCard
            if (!card) return "closed"
            if (section >= 0 && section <= 2) card.section = section
            return card.lyrics?.stateName ?? "off"
        }
        function launcherReady(): bool {
            return root.testMode && root.page === "launcher" && !!visual.item?.launcher?.ready
        }
        function gameReady(): bool {
            return root.testMode && root.page === "gamebar" && !!gameModel.config && !gameModel.busy
        }
        function appearanceReady(): bool {
            return root.testMode && !!visual.item?.editor?.ready
        }
        function pickerReady(): bool {
            const panel = visual.item?.picker
            return root.testMode && !!panel && !panel.pending && !panel.error && panel.items.length > 0
        }
        function rec(): bool { return root.recording }
        function settings(): void { root.openSettings() }
        function settingsPage(): string { return preferences.item?.visible ? preferences.item.currentPage : "closed" }
        function control(): void { root.toggle("control") }
        function session(): void { root.openControl("Sesión") }
        function noticeCount(): int { return root.noticeCount }
        function project(): void {
            if (screenState.blocked) return
            screenState.applyPair({page:"control", companion:""})
            Qt.callLater(() => {
                if (root.page !== "control" || screenState.blocked) return
                const controls = root.testMode ? visual.item?.controls : desktopLoader.item?.activeSurface?.controls
                controls?.openProject()
            })
        }
        function alerts(): void { root.toggle("alerts") }
        function close(): void { screenState.closeAll() }
        function current(): string { return root.page || "closed" }
        function restartShell(): bool {
            if (root.testMode) return false
            Qt.callLater(() => Quickshell.reload(true))
            return true
        }
    }
    NotificationServer {
        id: alerts
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: false
        imageSupported: true
        persistenceSupported: true
        onNotification: notification => {
            notification.tracked = true
            history.receive(notification)
            // Sin la configuración cargada no se sabe si hay No molestar.
            if (notices.shows(notification) && (root.testMode || root.shellConfigLoaded)
                    && (!root.page || root.page === "toast") && !screenState.blocked) {
                root.page = "toast"
                dismiss.arm(notices.critical(notification) ? notification : null)
            }
        }
    }
    ToastTimer { id: dismiss; interval: root.toastDuration * 1000; onTriggered: if (root.page === "toast") root.page = "" }
    function holdToast(hovered) { dismiss.held = hovered }
    onPageChanged: if (page !== "toast") dismiss.release()
    PowerToast { session: root; store: history }
    property bool barVisible: false
    Loader { id: mediaProbe; active: root.testMode; source: "Players.qml" }
    Component { id: testPicker; PickerProcess {} }
    // Por URL: nombrar el tipo Preview compilaría toda la simulación en cada arranque real.
    Loader {
        id: visual
        Component.onCompleted: if (root.testMode) setSource("Preview.qml", {
            overviewSource: Qt.binding(() => probe.item?.overview ?? null),
            pickerFactory: testPicker,
            styleSource: root.appearance,
            gameSource: gameModel,
            audioSource: Qt.binding(() => probe.item?.sound ?? null),
            noticeSource: history,
            currentPage: Qt.binding(() => ["alerts","toast","launcher","gamebar","clock","overview","clipboard","emoji","appearance"].includes(root.page) ? root.page : "control")
        })
    }
    Loader {
        id: probe
        active: root.testMode
        sourceComponent: Live { showOverview: screenState.overview }
    }
    Loader {
        id: desktopLoader
        Component.onCompleted: if (!root.testMode) setSource("Desktop.qml", { session: root, notices: history })
    }
}
