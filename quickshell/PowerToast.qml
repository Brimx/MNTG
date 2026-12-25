import QtQuick
import Quickshell
import Quickshell.Services.UPower

// Aviso ligero de energía: al conectar o desconectar el cargador anuncia el
// perfil activo. Reutiliza el servidor de notificaciones propio, así que el
// toast, el historial y No molestar funcionan igual que con un aviso externo.
QtObject {
    id: root
    required property var session

    // El guard de ASUS espera DEBOUNCE=2 s antes de pedir el perfil a PPD:
    // leerlo antes anunciaría el perfil anterior.
    property int settleMs: 2500
    // UPower carga su estado de forma asíncrona al arrancar la shell: durante
    // el arranque no se anuncia nada, solo se sincroniza el valor de referencia.
    property bool listening: false
    property bool lastOnBattery: UPower.onBattery
    readonly property bool onBattery: UPower.onBattery

    function profileName(): string {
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

    function announce(): void {
        if (!root.session || root.session.testMode)
            return
        const summary = root.lastOnBattery ? qsTr("Cargador desconectado") : qsTr("Cargador conectado")
        Quickshell.execDetached(["/usr/bin/notify-send", "-a", qsTr("Energía"), "-i", "battery",
            summary, qsTr("Perfil activo: %1").arg(root.profileName())])
    }

    // Registra la fuente y avisa si cambió respecto a la última conocida.
    function transition(onBattery): bool {
        if (onBattery === root.lastOnBattery)
            return false
        root.lastOnBattery = onBattery
        return true
    }

    onOnBatteryChanged: {
        // UPower carga su estado de forma asíncrona al arrancar la shell: durante
        // el arranque no se anuncia nada, solo se sincroniza el valor de referencia.
        if (!root.listening) {
            root.lastOnBattery = root.onBattery
            return
        }
        if (root.transition(root.onBattery))
            settle.restart()
    }

    property Timer startup: Timer {
        running: true
        interval: 3000
        onTriggered: root.listening = true
    }

    property Timer settle: Timer {
        interval: root.settleMs
        onTriggered: root.announce()
    }
}
