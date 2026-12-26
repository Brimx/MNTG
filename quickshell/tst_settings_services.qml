pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "."

Rectangle {
    width: 570
    height: 400
    color: Ink.panel

    QtObject {
        id: sample
        property bool active: true
        property bool startup: true
        property bool available: true
        property string error: ""
        property Component pickerService: Component {
            Item {
                id: adapter
                signal result(var request, var data)
                function send(request) {
                    Qt.callLater(() => {
                        if (!sample.error) {
                            if (request.action === "start") sample.active = true
                            if (request.action === "stop") sample.active = false
                            if (request.action === "autostart") sample.startup = request.enabled
                        }
                        adapter.result(request, {available: sample.available, error: sample.error,
                            entries: sample.available ? [
                                {id: "polkit", title: "Agente de autorización", detail: "Solicita autorización en el bus privado.",
                                 installed: true, running: sample.active, autostart: sample.startup},
                                {id: "mpris", title: "Controles multimedia Bluetooth", detail: "Expone reproductores a dispositivos Bluetooth.",
                                 installed: true, running: false, autostart: false},
                                {id: "gestures", title: "Gestos del panel táctil", detail: "Aplica los gestos de MNTG en la TTY activa.",
                                 installed: false, running: false, autostart: true}
                            ] : []})
                    })
                }
            }
        }
    }

    SettingsServices {
        id: panel
        x: 22
        y: 22
        width: parent.width - 44
        desktop: sample
    }

    TestCase {
        name: "SettingsServices"
        when: windowShown

        function init() {
            sample.active = true
            sample.startup = true
            sample.available = true
            sample.error = ""
            panel.mode = "services"
            panel.refresh()
            tryCompare(panel, "pending", "")
            // init() puede recrear las filas: el clic necesita que ya estén colocadas.
            waitForRendering(panel)
        }

        function test_runtime() {
            const button = findChild(panel, "service-action-polkit")
            compare(button.text, "Detener")
            verify(!findChild(panel, "service-action-gestures").enabled)
            panel.send("stop", panel.entries[0])
            compare(panel.pending, "stop")
            verify(!button.enabled)
            tryCompare(button, "text", "Iniciar")
            button.forceActiveFocus()
            keyClick(Qt.Key_Space)
            tryCompare(button, "text", "Detener")
            mouseClick(button)
            tryCompare(button, "text", "Iniciar")
            verify(sample.startup)
        }

        function test_autostart() {
            panel.mode = "autostart"
            const button = findChild(panel, "service-autostart-polkit")
            verify(button.active)
            button.forceActiveFocus()
            keyClick(Qt.Key_Space)
            tryCompare(button, "active", false)
            verify(sample.active)
            mouseClick(button)
            tryCompare(button, "active", true)
        }

        function test_errorAndUnavailable() {
            sample.error = "Error de prueba"
            const button = findChild(panel, "service-action-polkit")
            mouseClick(button)
            tryCompare(panel, "error", sample.error)
            compare(button.text, "Detener")
            sample.available = false
            sample.error = ""
            panel.refresh()
            tryCompare(panel, "available", false)
            compare(panel.entries.length, 0)
            compare(panel.error, "")
        }
    }
}
