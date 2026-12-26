import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import "."

// Aviso ligero de energía: al conectar o desconectar el cargador anuncia el
// perfil activo y corrige ese mismo aviso cuando el perfil cambia después
// (asus-turbo-guard lo pide a PPD unos 2 s más tarde). Usa el servidor de
// notificaciones propio: toast, historial y No molestar funcionan igual.
QtObject {
    id: root
    required property var session
    property var store: null

    property PowerNotice notice: PowerNotice {
        store: root.store
        onBattery: UPower.onBattery
        profileName: {
            switch (PowerProfiles.profile) {
            case PowerProfile.PowerSaver:
                return qsTr("Ahorro")
            case PowerProfile.Performance:
                return qsTr("Rendimiento")
            case PowerProfile.Balanced:
                return qsTr("Equilibrado")
            default:
                return qsTr("sin perfil")
            }
        }
        onPublish: argv => {
            if (!root.session || root.session.testMode) return
            sender.command = argv
            sender.running = true
        }
    }

    property Process sender: Process {
        stdout: StdioCollector { id: reply }
        onExited: root.notice.published(reply.text)
    }

    // UPower carga su estado de forma asíncrona al arrancar la shell.
    property Timer startup: Timer {
        running: true
        interval: 3000
        onTriggered: root.notice.start()
    }
}
