import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "."

Item {
    id: desktop
    required property var session
    required property var notices
    property var surfaceWindows: ({})
    property int surfaceRevision: 0
    property var menuScreen: null
    property point menuPoint
    readonly property bool menuAllowed: !session.drawers.blocked && !session.drawers.fullscreen
                                        && !session.drawers.hasPanel && !session.testMode
    onMenuAllowedChanged: if (!menuAllowed) menuScreen = null
    function runMenu(action) {
        const output = menuScreen
        menuScreen = null
        if (!output || !menuAllowed) return
        const monitor = Hyprland.monitorFor(output)
        if (monitor && monitor !== focusedMonitor) monitor.activeWorkspace?.activate()
        if (action === "bar" || action === "overview") session.toggle(action)
        else if (action === "wallpaper" || action === "random") {
            session.appearance.randomPreview = action === "random"
            session.toggle("appearance")
        } else session.openSettings(action === "settings" ? "" : action)
    }

    // Compila los paneles en segundo plano, ya con la barra en pantalla, para que el primero no espere.
    property Component panelsWarmup: null
    Timer {
        interval: 500; running: true
        onTriggered: desktop.panelsWarmup = Qt.createComponent("Panels.qml", Component.Asynchronous)
    }
    readonly property alias settingsSource: live
    Live { id: live; showOverview: desktop.session.drawers.overview }
    Players { id: track; active: desktop.session.page === "clock" }
    readonly property bool anyBarVisible: !desktop.session.drawers.locked
        && (desktop.session.drawers.bar || desktop.session.recording)
        && Quickshell.screens.length > 0
    Binding { target: session; property: "barVisible"; value: desktop.anyBarVisible }

    function registerSurface(name, win) {
        const next = Object.assign({}, surfaceWindows)
        next[name] = win
        surfaceWindows = next
        surfaceRevision++
    }
    function unregisterSurface(name) {
        const next = Object.assign({}, surfaceWindows)
        delete next[name]
        surfaceWindows = next
        surfaceRevision++
    }

    readonly property var focusedMonitor: Hyprland.focusedMonitor ?? null
    readonly property string activeScreenName: {
        surfaceRevision
        if (focusedMonitor && focusedMonitor.name) return focusedMonitor.name
        return Quickshell.screens.length ? Quickshell.screens[0].name : ""
    }
    readonly property var activeSurface: {
        surfaceRevision
        return surfaceWindows[activeScreenName] ?? null
    }
    readonly property var monitor: focusedMonitor ?? (activeSurface && activeSurface.screen
        ? Hyprland.monitorFor(activeSurface.screen) : null)
    readonly property var workspace: {
        const special = monitor?.lastIpcObject?.specialWorkspace?.name
        return special ? Hyprland.workspaces.values.find(ws => ws.name === special) : monitor?.activeWorkspace
    }
    Binding {
        target: desktop.session.drawers
        property: "fullscreen"
        value: desktop.workspace?.hasFullscreen ?? false
    }

    Variants {
        model: Quickshell.screens
        SurfaceReserve {
            required property var modelData
            screen: modelData
            reserved: desktop.session.drawers.bar && !desktop.session.drawers.barAutoHide
        }
    }

    Variants {
        model: Quickshell.screens
        SurfaceSensor {
            required property var modelData
            screen: modelData
            session: desktop.session
        }
    }

    Variants {
        model: desktop.session.recording ? Quickshell.screens : []
        RecIndicator {
            required property var modelData
            screen: modelData
            session: desktop.session
            outputFullscreen: Hyprland.monitorFor(modelData)?.activeWorkspace?.hasFullscreen ?? false
        }
    }

    Variants {
        model: Quickshell.screens
        OsdSensor {
            required property var modelData
            screen: modelData
            session: desktop.session
            onEntered: {
                const win = desktop.surfaceWindows[modelData.name]
                if (win) win.showHoverOsd()
            }
        }
    }

    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: background
            required property var modelData
            screen: modelData
            visible: !desktop.session.testMode
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                enabled: desktop.menuAllowed
                onClicked: mouse => {
                    desktop.menuPoint = Qt.point(mouse.x, mouse.y)
                    desktop.menuScreen = background.screen
                }
            }
            Component.onDestruction: if (desktop.menuScreen === modelData) desktop.menuScreen = null
            color: Ink.panel
            Image {
                id: wallpaperImage
                anchors.fill: parent
                asynchronous: true; cache: false; autoTransform: true
                retainWhileLoading: true
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(background.screen.width * background.screen.devicePixelRatio,
                                    background.screen.height * background.screen.devicePixelRatio)
                source: Ink.wallpaper
            }
        }
    }

    PanelWindow {
        id: contextWindow
        visible: !!desktop.menuScreen && desktop.menuAllowed
        screen: desktop.menuScreen ?? Quickshell.screens[0]
        anchors { top: true; left: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        implicitWidth: Math.min(screen?.width ?? 360, contextLoader.item?.implicitWidth ?? 288)
        implicitHeight: Math.min((screen?.height ?? 600) - 32, contextLoader.item?.implicitHeight ?? 412)
        margins.left: contextLoader.item?.place(desktop.menuPoint.x, implicitWidth, screen?.width ?? 360, 0) ?? 0
        margins.top: contextLoader.item?.place(desktop.menuPoint.y, implicitHeight, screen?.height ?? 600, 32) ?? 32
        Loader {
            id: contextLoader
            anchors.fill: parent; focus: true
            active: !!desktop.menuScreen
            sourceComponent: DesktopMenu {
                service: live.pickerService
                outputName: desktop.menuScreen?.name ?? ""
                barVisible: desktop.session.drawers.bar
                onDismiss: desktop.menuScreen = null
                onChosen: action => desktop.runMenu(action)
            }
        }
    }
    HyprlandFocusGrab {
        windows: [contextWindow]
        active: contextWindow.visible
        onCleared: desktop.menuScreen = null
    }

    Variants {
        model: Quickshell.screens
        SurfaceWindow {
            id: surface
            required property var modelData
            screen: modelData
            session: desktop.session
            dataSource: live
            music: track
            notifications: desktop.notices
            activeScreen: desktop.activeScreenName === modelData.name
            outputFullscreen: Hyprland.monitorFor(modelData)?.activeWorkspace?.hasFullscreen ?? false
            Component.onCompleted: desktop.registerSurface(modelData.name, surface)
            Component.onDestruction: desktop.unregisterSurface(modelData.name)
        }
    }

    HyprlandFocusGrab {
        windows: desktop.activeSurface ? [desktop.activeSurface] : []
        active: desktop.session.drawers.interactive && !!desktop.activeSurface
            && desktop.activeSurface.panelInteractive
        onCleared: if (desktop.session.drawers.interactive) desktop.session.drawers.closeAll()
    }
}
