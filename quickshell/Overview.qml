pragma ComponentBehavior: Bound
import QtQuick
import "."

FocusScope {
    id: view
    objectName: "overview"
    required property var backend
    signal dismiss()
    focus: true
    readonly property int base: Math.floor((backend.current - 1) / 10) * 10
    readonly property var numbers: Array.from({length: 10}, (_, i) => base + i + 1)
    readonly property var captureIds: backend.windows.filter(w => spaces.includes(w.space)).slice(-20).map(w => w.id)
    readonly property var spaces: {
        const used = backend.windows.map(w => w.space).concat(backend.current)
        return numbers.filter(n => used.some(u => typeof u === "number" &&
            Math.floor((u - 1) / 5) === Math.floor((n - 1) / 5))).concat(backend.specials)
    }
    readonly property int rows: Math.ceil(spaces.length / 5)
    readonly property real cellWidth: Math.floor((width - 64) / 5)
    readonly property real cellHeight: Math.floor((height - grid.y - 32) / rows) - 6
    implicitHeight: grid.y + 32 + rows * (32 + Math.round(cellWidth * .56))
    property var pressedWindow: null
    property var destination: null
    property point origin
    property bool dragging: false
    property string hoverApp: ""
    function pad(n) { return String(n).padStart(2, "0") }
    function step(delta) {
        const next = backend.current + delta
        if (next > 0) backend.go(next)
    }
    function resetDrag() {
        dragging = false
        pressedWindow = destination = null
    }
    Keys.onPressed: event => {
        const k = event.key
        if (k === Qt.Key_Escape) dismiss()
        else if (k === Qt.Key_Tab && event.modifiers === Qt.NoModifier && backend.nextMonitor) {
            resetDrag()
            hoverApp = ""
            backend.cycleMonitor()
        }
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) dismiss()
        else if (k === Qt.Key_Left || k === Qt.Key_H) step(-1)
        else if (k === Qt.Key_Right || k === Qt.Key_L) step(1)
        else if (k === Qt.Key_Up || k === Qt.Key_K) step(-5)
        else if (k === Qt.Key_Down || k === Qt.Key_J) step(5)
        else if (k >= Qt.Key_0 && k <= Qt.Key_9 || ((event.modifiers & Qt.ShiftModifier) && "!@#$%^&*()".includes(String.fromCharCode(k)))) {
            const digit = k >= Qt.Key_0 && k <= Qt.Key_9 ? k - Qt.Key_0 : "!@#$%^&*()".indexOf(String.fromCharCode(k)) + 1
            const space = base + (digit || 10)
            if (event.modifiers & Qt.ShiftModifier) {
                const active = backend.windows.find(w => w.active)
                if (active) backend.act(active, "move", space)
            } else backend.go(space)
        } else return
        event.accepted = true
    }
    Component.onCompleted: forceActiveFocus(Qt.ShortcutFocusReason)
    InkSurface { anchors.fill: parent; baseColor: Ink.panel; border.color: Ink.line }
    Grid {
        id: grid
        y: 20; anchors.horizontalCenter: parent.horizontalCenter
        columns: 5; spacing: 6
        Repeater {
            model: view.spaces
            delegate: Rectangle {
                id: tile
                required property var modelData
                readonly property var space: modelData
                readonly property bool special: typeof space === "string"
                readonly property bool selected: space === (view.backend.special || view.backend.current)
                readonly property bool target: view.destination === space
                readonly property var wins: view.backend.windows.filter(w => w.space === space)
                objectName: "space-" + space
                width: view.cellWidth; height: view.cellHeight
                color: target ? "#263956" : Ink.ink
                border.color: target ? Ink.accent : selected ? Ink.activeBorder : Ink.inactiveBorder
                border.width: target || selected ? 2 : 1
                Behavior on color { ColorAnimation { duration: Ink.motion } }
                Rectangle {
                    x: 1; y: 1; width: parent.width - 2; height: 23
                    color: tile.selected ? Ink.groupActive : Ink.groupInactive
                    Rectangle {
                        visible: !tile.special; width: 31; height: parent.height
                        color: tile.selected ? Ink.stamp : "transparent"
                        LabelText { anchors.centerIn: parent; text: view.pad(tile.space); font.family: Ink.mono.name; font.pixelSize: 12 }
                    }
                    LabelText {
                        x: tile.special ? 8 : 35; width: parent.width - x - 6; height: parent.height
                        font.pixelSize: 12; color: Ink.tokens.groupbar_active ? "#" + Ink.applied.theme.onPrimary : tile.selected ? Ink.ink : tile.special ? Ink.accent : Ink.paper
                        text: tile.special ? "◇  " + (String(tile.space).slice(8) || qsTr("Especial")) : tile.wins[tile.wins.length - 1]?.app ?? ""
                    }
                }
                Item {
                    id: canvas
                    x: 5; y: 28; width: parent.width - 10; height: parent.height - 33; clip: true
                    LabelText { anchors.centerIn: parent; visible: !tile.wins.length; text: "+"; color: Ink.muted; font.pixelSize: 20 }
                    Repeater {
                        model: tile.wins
                        delegate: Rectangle {
                            id: mini
                            required property var modelData
                            readonly property var entry: modelData
                            objectName: "win-" + entry.id
                            x: Math.max(0, Math.min(canvas.width - 12, entry.x * canvas.width))
                            y: Math.max(0, Math.min(canvas.height - 12, entry.y * canvas.height))
                            width: Math.max(12, entry.w * canvas.width - 1)
                            height: Math.max(12, entry.h * canvas.height - 1)
                            color: entry.active ? "#29374a" : Ink.tile
                            border.color: entry.active ? Ink.accent : "#464a53"
                            opacity: view.dragging && view.pressedWindow?.id === entry.id ? .35 : 1
                            Loader {
                                anchors.fill: parent; anchors.margins: 2
                                readonly property var entry: mini.entry
                                readonly property bool capture: view.captureIds.includes(entry.id)
                                sourceComponent: view.backend.preview
                            }
                        }
                    }
                }
                function windowAt(x, y) {
                    const child = canvas.childAt(x - canvas.x, y - canvas.y)
                    return child?.entry ?? null
                }
            }
        }
    }
    MouseArea {
        id: pointer
        x: grid.x; y: grid.y; width: grid.width; height: grid.height
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        cursorShape: view.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
        property var startSpace: null
        function hit(mouse) {
            const tile = grid.childAt(mouse.x, mouse.y)
            if (!tile) return null
            return {space: tile.space, win: tile.windowAt(mouse.x - tile.x, mouse.y - tile.y)}
        }
        onPressed: mouse => {
            const hit = pointer.hit(mouse)
            startSpace = hit?.space ?? null
            view.origin = Qt.point(mouse.x, mouse.y)
            view.pressedWindow = hit?.win ?? null
        }
        onPositionChanged: mouse => {
            const hit = pointer.hit(mouse)
            view.hoverApp = hit?.win?.app ?? ""
            if (pressed && (pressedButtons & Qt.LeftButton) && view.pressedWindow &&
                Math.hypot(mouse.x - view.origin.x, mouse.y - view.origin.y) >= 6) view.dragging = true
            view.destination = hit?.space ?? null
        }
        onExited: { view.destination = null; view.hoverApp = "" }
        onCanceled: view.resetDrag()
        onReleased: mouse => {
            const hit = pointer.hit(mouse), win = view.pressedWindow, drag = view.dragging
            view.resetDrag()
            if (!hit) return
            if (drag) {
                if (win && hit.space !== win.space) view.backend.act(win, "move", hit.space)
            } else if (win && win.id === hit.win?.id) {
                if (mouse.button === Qt.MiddleButton) view.backend.act(win, "close")
                else if (view.backend.act(win, "focus")) view.dismiss()
            } else if (!win && hit.space === startSpace && mouse.button === Qt.LeftButton) {
                view.backend.go(hit.space)
                view.dismiss()
            }
        }
        onWheel: wheel => { if (wheel.angleDelta.y) view.step(wheel.angleDelta.y > 0 ? -1 : 1) }
    }
    LabelText {
        readonly property string movementHint: qsTr("1–0  Espacio    ↑ ↓ ← →  Navegar    Mayús + número  Mover")
        x: grid.x; y: grid.y + grid.height; height: view.height - y; width: Math.max(0, exitHint.x - x - 16)
        text: view.dragging ? qsTr("Mover · ") + (view.pressedWindow?.app ?? "") :
            view.hoverApp ? view.hoverApp + qsTr("    ·    Arrastra para mover    ·    Clic central para cerrar") :
            view.backend.nextMonitor ? qsTr("Tab  Cambiar de monitor") + "    ·    " + movementHint : movementHint
        font.pixelSize: 12; color: Ink.muted
    }
    LabelText {
        id: exitHint
        anchors.right: grid.right; anchors.bottom: parent.bottom; height: view.height - grid.y - grid.height
        text: qsTr("Esc  Salir"); font.family: Ink.mono.name; font.pixelSize: 12; color: Ink.muted
    }
    Rectangle {
        visible: view.dragging
        x: pointer.x + pointer.mouseX + 12; y: pointer.y + pointer.mouseY + 10
        color: Ink.stock; width: Math.min(160, dragName.implicitWidth + 18); height: 26
        LabelText { id: dragName; anchors.centerIn: parent; width: parent.width - 12; text: view.pressedWindow?.app ?? ""; color: Ink.ink }
    }
}
