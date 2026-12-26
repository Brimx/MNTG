pragma ComponentBehavior: Bound
import QtQuick
import "OverviewLogic.js" as Logic
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

Item {
    id: source
    signal navigate(int id)
    readonly property var output: Hyprland.focusedMonitor
    readonly property string monitor: output?.name ?? ""
    readonly property int current: Math.max(1, output?.activeWorkspace?.id ?? 1)
    readonly property string special: output?.lastIpcObject?.specialWorkspace?.name ?? ""
    readonly property var specials: Hyprland.workspaces.values.map(ws => ws.name)
        .filter(name => name === "special" || name.startsWith("special:")).sort()
    readonly property var windows: Hyprland.toplevels.values.map(win => Logic.describe(win))
        .filter(Boolean).sort((a,b) => b.rank - a.rank)

    readonly property var outputs: Hyprland.monitors.values.filter(m => m.activeWorkspace?.id > 0)
    readonly property string nextMonitor: outputs.length > 1 ?
        outputs[(outputs.indexOf(output) + 1) % outputs.length].name : ""
    function cycleMonitor() {
        const next = outputs.find(m => m.name === nextMonitor)
        if (next) next.activeWorkspace.activate()
    }
    function go(space) {
        if (!Logic.valid(space, specials)) return
        if (typeof space === "number") {
            if (special) toggleSpecial(special)
            navigate(space)
        } else if (space !== special) toggleSpecial(space)
    }
    function toggleSpecial(name) {
        if (!Logic.valid(name, specials)) return
        const suffix = name.slice(8)
        Hyprland.dispatch('hl.dsp.workspace.toggle_special("' + suffix + '")')
    }
    function act(entry, action, target) {
        const win = Logic.resolve(entry, Hyprland.toplevels.values, Hyprland.monitors.values)
        if (!win) return false
        if (action === "move") {
            const command = Logic.moveCommand(win.address, target, specials)
            if (!command || target === entry.space) return false
            Hyprland.dispatch(command)
        } else if (action === "focus" && win.wayland) win.wayland.activate()
        else if (action === "close" && win.wayland) win.wayland.close()
        else return false
        return true
    }
    function sync() {
        if (!Hyprland.requestSocketPath) return
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
        Hyprland.refreshToplevels()
    }
    Component.onCompleted: sync()
    Timer { id: settle; interval: 65; onTriggered: source.sync() }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (/^(monitor|workspace|focusedmon|move|openwindow|closewindow|activewindow|activespecial|changefloatingmode|configreloaded)/.test(event.name))
                settle.restart()
        }
    }
    readonly property Component preview: Component {
        Item {
            id: thumb
            readonly property var entry: parent.entry
            readonly property bool capture: parent.capture
            Image {
                id: icon
                anchors.centerIn: parent
                width: Math.min(28, parent.width * .6, parent.height * .6); height: width
                visible: !frame.hasContent
                asynchronous: true
                source: Quickshell.iconPath(DesktopEntries.byId(thumb.entry.app)?.icon || thumb.entry.app, true)
                sourceSize: Qt.size(32, 32)
            }
            LabelText {
                id: fallback; anchors.centerIn: parent; visible: !frame.hasContent && icon.status !== Image.Ready && icon.status !== Image.Loading
                text: thumb.entry.app.slice(0, 1).toUpperCase(); color: Ink.muted
            }
            ScreencopyView {
                id: frame
                anchors.fill: parent
                captureSource: thumb.capture ? (thumb.entry.handle?.wayland ?? null) : null
                constraintSize: Qt.size(480, 300)
                live: false
                paintCursor: false
            }
        }
    }
}
