import QtQuick

// Tiempo transcurrido de la grabación; sin dependencias de Quickshell para poder probarlo.
Timer {
    id: clock
    property bool active: false
    // Inicio de la captura en segundos desde la época; 0 si el daemon no lo publica.
    property double started: 0
    property double now: 0
    readonly property string elapsed: active && started > 0 ? format(now / 1000 - started) : ""

    function format(seconds): string {
        const total = Math.max(0, Math.floor(seconds))
        const h = Math.floor(total / 3600), m = Math.floor(total / 60) % 60
        const two = value => String(value).padStart(2, "0")
        return (h ? h + ":" + two(m) : String(m)) + ":" + two(total % 60)
    }

    function tick(): void {
        now = Date.now()
        // Se alinea con el segundo de la grabación: un intervalo fijo puede saltarse cifras.
        interval = 1020 - Math.max(0, now - started * 1000) % 1000
    }

    repeat: true
    running: active && started > 0
    onRunningChanged: if (running) tick()
    onStartedChanged: if (running) tick()
    onTriggered: tick()
    Component.onCompleted: if (running) tick()
}
