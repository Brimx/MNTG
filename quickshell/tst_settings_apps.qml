pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "."

Item {
    id: fixture
    width: 680
    height: 520

    property var requests: []
    property var saved
    property bool failSave: false
    property bool launchGestures: true
    property int unhandledEscapes: 0
    Keys.onEscapePressed: ++unhandledEscapes

    QtObject {
        id: fakeDrawers
        property bool bar: true
        property bool barAutoHide: false
    }

    QtObject {
        id: fakeSession
        readonly property QtObject drawers: fakeDrawers
        function toggle(name) {
            if (name === "bar")
                fakeDrawers.bar = !fakeDrawers.bar
        }
    }

    QtObject {
        id: fakeDesktop
        readonly property Component pickerService: Component {
            Item {
                signal result(var request, var data)
                function send(request) {
                    fixture.requests = fixture.requests.concat([request])
                    if (request.kind === "session-services") {
                        if (request.action === "autostart") fixture.launchGestures = request.enabled
                        result(request, {available: true, entries: [{id: "gestures", title: "Gestos",
                            installed: true, running: true, autostart: fixture.launchGestures}]})
                        return
                    }
                    if (request.kind === "settings") {
                        result(request, {rows: [{title: "XDG", value: "Activa", detail: "/inicio"}]})
                        return
                    }
                    if (request.action === "save") {
                        if (fixture.failSave) {
                            result(request, {error: "Error de prueba"})
                            return
                        }
                        fixture.saved = request.preferences
                    }
                    result(request, {preferences: fixture.saved, entries: [
                        {id: "app.desktop", name: "Aplicación", icon: "", available: true}
                    ]})
                }
            }
        }
        function appIcon(icon) { return "" }
    }

    Component {
        id: paneComponent
        SettingsApps {
            anchors.fill: parent
            desktop: fakeDesktop
            session: fakeSession
            page: "panels"
        }
    }

    TestCase {
        name: "SettingsApps"
        when: windowShown
        property var pane
        SignalSpy { id: navigation; target: parent.pane; signalName: "openPage" }

        function init() {
            fixture.width = 680
            fixture.height = 520
            fixture.requests = []
            fixture.unhandledEscapes = 0
            fixture.failSave = false
            fixture.launchGestures = true
            fixture.saved = {order: [{type: "app", id: "app.desktop"}], default_tab: "recents"}
            fakeDrawers.bar = true
            pane = createTemporaryObject(paneComponent, fixture)
            verify(pane)
            navigation.clear()
        }

        function test_panelsAndStartup() {
            const bar = findChild(pane, "settingsAppsBar")
            verify(bar.visible)
            const autoHide = findChild(pane, "settingsAppsBarAutoHide")
            verify(autoHide.visible)
            const hidden = !!fakeDrawers.barAutoHide
            mouseClick(autoHide)
            compare(fakeDrawers.barAutoHide, !hidden)
            mouseClick(autoHide)
            grabImage(pane).save("settings-apps-panels.png")
            mouseClick(bar)
            compare(fakeDrawers.bar, false)
            compare(fixture.requests, [{kind: "launcher", action: "list"}])
            mouseClick(findButton(pane, "Apps e inicio"))
            compare(navigation.count, 1)
            compare(navigation.signalArguments[0][0], "apps")
            pane.page = "apps"
            verify(!bar.visible)
            compare(fixture.requests.find(request => request.kind === "settings"),
                    {kind: "settings", action: "info", page: "apps"})
            const toggle = findChild(pane, "service-autostart-gestures")
            verify(toggle.active)
            toggle.forceActiveFocus()
            tryVerify(() => toggle.activeFocus)
            keyClick(Qt.Key_Space)
            tryVerify(() => !fixture.launchGestures)
            verify(!toggle.active)
            compare(pane.startupRows, [{title: "XDG", value: "Activa", detail: "/inicio"}])
            verify(!pane.back())
        }

        function test_preferencesAndHistory() {
            fixture.width = 350
            fixture.height = 350
            pane.reveal("densidad del lanzador")
            const editor = findChild(pane, "settingsAppsPreferences")
            verify(editor)
            editor.set("default_tab", "az")
            verify(pane.dirty)
            compare(fixture.saved.default_tab, "recents")
            const button = findButton(editor, "Vaciar recientes")
            verify(button)
            button.forceActiveFocus()
            keyClick(Qt.Key_Space)
            verify(editor.confirmClear)
            compare(fixture.requests.length, 1)
            verify(pane.back())
            verify(!editor.confirmClear)
            verify(!pane.back())
            keyClick(Qt.Key_Space)
            keyClick(Qt.Key_Space)
            compare(fixture.requests[1].action, "clear")
            verify(!editor.confirmClear)
            verify(pane.dirty)
            fixture.failSave = true
            editor.save(editor.draft)
            compare(pane.error, "Error de prueba")
            verify(pane.dirty)
            fixture.failSave = false
            fixture.launchGestures = true
            editor.save(editor.draft)
            compare(fixture.saved.default_tab, "az")
            verify(!pane.dirty)
            verify(!pane.back())
        }

        function findButton(item, value) {
            if (item instanceof Tap && item.text === value)
                return item
            for (const child of item.children) {
                const found = findButton(child, value)
                if (found)
                    return found
            }
            return null
        }

        function test_pins() {
            pane.page = "apps"
            pane.reveal("carpetas fijadas")
            const editor = findChild(pane, "settingsAppsPinEditor")
            verify(editor)
            findChild(editor, "pinList").forceActiveFocus()
            keyClick(Qt.Key_Delete)
            verify(pane.dirty)
            keyClick(Qt.Key_Escape)
            compare(fixture.unhandledEscapes, 1)
            verify(pane.dirty)
            compare(fixture.saved.order.length, 1)
            keyClick(Qt.Key_Z, Qt.ControlModifier)
            verify(!pane.dirty)
            keyClick(Qt.Key_Delete)
            pane.discard()
            verify(!pane.dirty)
            compare(fixture.saved.order.length, 1)
            mouseClick(findChild(pane, "settingsAppsPins"))
            const reopened = findChild(pane, "settingsAppsPinEditor")
            verify(reopened)
            reopened.remove()
            mouseClick(findChild(reopened, "pinApply"))
            compare(fixture.saved.order, [])
            verify(!pane.dirty)
        }
    }
}
