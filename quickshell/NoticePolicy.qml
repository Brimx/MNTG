import QtQuick

// No molestar: estado persistente, hora de fin y apps que pueden saltárselo.
// Sin dependencias de Quickshell para poder probarlo.
QtObject {
    id: root
    property bool dnd: false
    property int quietMinutes: 0
    // Hora de fin en milisegundos; 0 es "hasta que se desactive".
    property double quietUntil: 0
    property var allowed: []
    property var seen: []
    // NotificationUrgency.Critical; lo fija shell.qml para no depender aquí de Quickshell.
    property int criticalUrgency: 2
    signal changed()

    function critical(notice): bool { return notice?.urgency === criticalUrgency }

    function appName(notice): string { return notice?.appName?.trim() || qsTr("Sistema") }

    function quiet(minutes): void {
        quietUntil = minutes > 0 ? Date.now() + minutes * 60000 : 0
        quietMinutes = minutes
        dnd = minutes !== 0
        changed()
    }

    function expire(): void {
        if (dnd && quietUntil > 0 && Date.now() >= quietUntil) quiet(0)
    }

    function allow(name, on): void {
        const rest = allowed.filter(app => app !== name)
        allowed = on ? rest.concat([name]) : rest
        changed()
    }

    // Recuerda quién avisa (para ofrecerlo en Ajustes) y dice si puede mostrarse.
    function shows(notice): bool {
        const name = appName(notice)
        if (!seen.includes(name)) {
            seen = seen.concat([name]).slice(-40)
            changed()
        }
        expire()
        return !dnd || critical(notice) || allowed.includes(name)
    }

    function state() {
        return {dnd: dnd, quietMinutes: quietMinutes, quietUntil: quietUntil,
                dndAllow: allowed, seenApps: seen}
    }

    function restore(cfg): void {
        const names = value => Array.isArray(value) ? value.filter(v => typeof v === "string" && v) : null
        const allow = names(cfg.dndAllow), apps = names(cfg.seenApps)
        if (allow) allowed = allow
        if (apps) seen = apps.concat(seen.filter(app => !apps.includes(app))).slice(-40)
        if (typeof cfg.dnd !== "boolean") return
        const until = Number(cfg.quietUntil) || 0
        const active = cfg.dnd && (until === 0 || until > Date.now())
        quietUntil = active ? until : 0
        quietMinutes = active ? Math.round(Number(cfg.quietMinutes) || 0) : 0
        dnd = active
    }

    onDndChanged: {
        if (!dnd) { quietUntil = 0; quietMinutes = 0 }
        changed()
    }

    // Se compara con la hora real: un temporizador largo no avanza en suspensión.
    property Timer clock: Timer {
        interval: 5000; repeat: true
        running: root.dnd && root.quietUntil > 0
        onTriggered: root.expire()
    }
}
