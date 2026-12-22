import QtQuick

QtObject {
    required property var session
    readonly property int current: session.workspace
    property string monitor: "Portátil"
    readonly property string nextMonitor: monitor === "Portátil" ? "HDMI-A-1" : "Portátil"
    function cycleMonitor() { monitor = nextMonitor }
    property string special: ""
    property var specials: ["special:sysmon", "special:music", "special:communication", "special:todo"]
    property var windows: []
    readonly property Component preview: Component { DemoThumbnail {} }
    property string lastAction: ""

    function reset() {
        monitor = "Portátil"
        lastAction = special = ""
        windows = [
            entry(1, 1, "Zed", 0, .64), entry(2, 1, "Foot", .65, .35),
            entry(3, 2, "Firefox"), entry(4, 3, "Foot"),
            entry(5, 4, "Thunar", 0, .49), entry(6, 4, "Visor", .5, .5),
            entry(7, 10, "Steam"), entry(8, "special:music", "Música"),
            entry(9, "special:sysmon", "btop")
        ]
    }
    Component.onCompleted: reset()
    function entry(id, space, app, x = 0, w = 1) {
        return {id, space, app, x, y: 0, w, h: 1, monitor, active: id === 4}
    }
    function go(space) {
        special = typeof space === "string" ? space : ""
        if (!special) session.go(space)
    }
    function act(win, action, target) {
        const currentWindow = windows.find(w => w.id === win.id)
        if (!currentWindow || win.monitor !== monitor || currentWindow.space !== win.space) return false
        lastAction = action
        if (action === "move") windows = windows.map(w => w.id === win.id ? Object.assign({}, w, {space: target}) : w)
        if (action === "close") windows = windows.filter(w => w.id !== win.id)
        if (action === "focus") go(win.space)
        return true
    }
}
