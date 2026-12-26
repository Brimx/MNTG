import QtQuick

// Lógica del aviso de energía, sin dependencias de Quickshell para poder probarla.
QtObject {
    id: root
    property bool onBattery: false
    property string profileName: ""
    property var store: null
    // Margen en el que un cambio de perfil todavía corrige el aviso del cargador.
    property int followMs: 10000
    property bool listening: false
    property bool lastOnBattery: false
    property int noticeId: 0
    property bool sending: false
    property bool dirty: false
    property bool superseded: false
    signal publish(var argv)

    // Al arrancar solo se toma la referencia; copiarla (sin binding) permite ver el primer cambio.
    function start() {
        lastOnBattery = onBattery
        listening = true
    }

    onOnBatteryChanged: {
        if (!listening || onBattery === lastOnBattery) return
        lastOnBattery = onBattery
        noticeId = 0
        superseded = sending
        follow.restart()
        announce()
    }
    onProfileNameChanged: if (follow.running) announce()

    function announce(): void {
        if (sending) { dirty = true; return }
        // Descartado por el usuario: no se recrea.
        if (noticeId > 0 && store && !store.items.some(entry => entry.id === noticeId)) return
        const argv = ["/usr/bin/notify-send", "-p", "-a", qsTr("Energía"), "-i", "battery"]
        if (noticeId > 0) argv.push("-r", String(noticeId))
        argv.push(lastOnBattery ? qsTr("Cargador desconectado") : qsTr("Cargador conectado"),
                  qsTr("Perfil activo: %1").arg(profileName))
        sending = true
        publish(argv)
    }

    // Salida de notify-send -p: el id del aviso publicado.
    function published(output): void {
        sending = false
        const id = parseInt(output, 10)
        if (!superseded && id > 0) noticeId = id
        superseded = false
        if (dirty) { dirty = false; announce() }
    }

    property Timer follow: Timer { interval: root.followMs }
}
