import QtQuick

Item {
    id: model
    required property Component service
    property Component meter: null
    property bool active: false
    property bool settingsActive: false
    property bool launcherActive: false
    readonly property bool observing: active || settingsActive || launcherActive
    property bool busy: false
    property bool dirty: false
    // Cambios pedidos mientras había otra petición en curso: se envían al volver.
    property var queue: []
    property string inflight: ""
    readonly property bool writing: busy && inflight !== "status"
    property string error: ""
    property var snapshot: ({})
    readonly property var sinks: snapshot.sinks ?? []
    readonly property var sources: (snapshot.sources ?? []).filter(s => !s.monitor)
    readonly property var streams: snapshot.streams ?? []
    readonly property var sink: sinks.find(s => s.name === snapshot.default_sink) ?? null
    readonly property var source: sources.find(s => s.name === snapshot.default_source) ?? null
    readonly property var effects: snapshot.effects ?? ({available:false, mono:false, bands:[0,0,0,0,0]})
    // Salida física detrás de la predeterminada virtual, si el servicio pudo resolverla.
    readonly property var physical: sinks.find(s => s.name === effects.physical) ?? null
    function title(device) { return device?.label || device?.description || device?.name || "" }
    function send(action, params = {}) {
        if (busy) {
            if (action === "status") { dirty = true; return }
            const key = action + ":" + (action.startsWith("default") ? "" : params.index ?? params.target ?? "")
            queue = queue.filter(item => item.key !== key).concat([{key, action, params}])
            return
        }
        refresh.stop()
        busy = true
        inflight = action
        error = ""
        const request = Object.assign({kind:"audio", action}, params)
        if (action === "effects") request.target = sink?.name ?? ""
        worker.item.send(request)
    }
    function invalidate() { if (observing) refresh.restart() }
    onObservingChanged: {
        if (observing) send("status")
        else { refresh.stop(); dirty = false; snapshot = {}; error = "" }
    }
    Timer { id: refresh; interval: 180; onTriggered: if (model.observing) model.send("status") }
    Loader { id: worker; sourceComponent: model.service }
    Connections {
        target: worker.item
        function onResult(req, data) {
            model.busy = false
            if (model.observing) {
                if (data) model.snapshot = data
                model.error = !data ? qsTr("Audio sin conexión") : data.error ?? ""
            }
            if (model.queue.length) {
                const next = model.queue[0]
                model.queue = model.queue.slice(1)
                model.send(next.action, next.params)
            } else if (model.observing && model.dirty) { model.dirty = false; model.invalidate() }
        }
    }
}
