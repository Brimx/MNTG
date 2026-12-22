import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Notifications
import "."

ShellRoot {
    id: root
    readonly property bool testMode: Quickshell.env("MNTG_TEST") === "1"
    readonly property string recorder: Quickshell.env("MNTG_RECORDER") || ""
    readonly property string powerScript: Quickshell.env("MNTG_POWER") || ""
    readonly property string runtime: Quickshell.env("XDG_RUNTIME_DIR")
    property alias page: screenState.page
    readonly property alias drawers: screenState
    property bool dnd: false
    readonly property int noticeCount: history.count
    NoticeStore {
        id: history
        onCountChanged: if (!count && root.page === "toast") root.page = ""
    }
    property int toastDuration: 5
    property int quietMinutes: 0
    function quiet(minutes) {
        quietTimer.stop()
        quietMinutes = minutes
        dnd = minutes !== 0
        if (minutes > 0) quietTimer.restart()
    }
    onDndChanged: {
        if (!dnd) { quietTimer.stop(); quietMinutes = 0 }
        else if (page === "toast") page = ""
    }
    Timer { id: quietTimer; interval: Math.max(1,root.quietMinutes)*60000; onTriggered: root.quiet(0) }
    function openSettings(name = "") {
        if (screenState.locked) return
        screenState.closeAll()
        preferences.present(name)
    }
    SettingsWindow {
        id: preferences
        session: root
        desktop: root.testMode ? probe.item : desktopLoader.item?.settingsSource ?? null
        locked: screenState.locked
    }
    readonly property bool canDnd: true
    readonly property bool canLock: !!powerScript && powerInfo.state.awake !== undefined
    readonly property bool canAwake: canLock
    readonly property bool canRecord: !!recorder && registered
    property bool registered: false
    readonly property bool recording: recordInfo.state.active === true
    readonly property bool awake: powerInfo.state.awake === true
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
    function toggle(name: string): void { screenState.toggle(name) }
    function invoke(script, action) {
        if (script && !testMode) Quickshell.execDetached(["/usr/bin/python3","-B","-E","-s",script,action])
    }
    function lock() { page = ""; invoke(powerScript, "lock") }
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
        running: !!root.recorder && !root.registered && !root.testMode && attempts < 12
        onTriggered: if (!registerBar.running && root.barVisible) { attempts++; registerBar.running = true }
    }
    IpcHandler {
        target: "desktop"
        function ready(): bool { return root.testMode ? probe.status === Loader.Ready && visual.status === Loader.Ready && mediaProbe.status === Loader.Ready : root.barVisible }
        function testMusic(section: int): string {
            if (!root.testMode || !visual.item || root.page !== "clock") return "closed"
            const card = visual.item.playerCard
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
        function settingsPage(): string { return preferences.visible ? preferences.currentPage : "closed" }
        function control(): void { root.toggle("control") }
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
    }
    NotificationServer {
        id: alerts
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: false
        imageSupported: false
        persistenceSupported: true
        onNotification: notification => {
            notification.tracked = true
            history.receive(notification)
            if (!root.dnd && (!root.page || root.page === "toast") && !screenState.blocked) {
                root.page = "toast"
                dismiss.restart()
            }
        }
    }
    Timer { id: dismiss; interval: root.toastDuration * 1000; onTriggered: if (root.page === "toast") root.page = "" }
    property bool barVisible: false
    Loader { id: mediaProbe; active: root.testMode; source: "Players.qml" }
    Loader {
        id: visual
        active: root.testMode
        sourceComponent: Preview {
            overviewSource: probe.item?.overview ?? null
            pickerFactory: Component { PickerProcess {} }
            styleSource: root.appearance
            gameSource: gameModel
            audioSource: probe.item?.sound ?? null
            noticeSource: history
            currentPage: ["alerts","toast","launcher","gamebar","clock","overview","clipboard","emoji","appearance"].includes(root.page) ? root.page : "control"
        }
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
