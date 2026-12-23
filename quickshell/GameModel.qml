import QtQuick

Item {
    id: game
    required property Component service
    required property var session
    property var config: null
    property var telemetry: null
    property bool installed: false
    property bool busy: false
    property bool telemetryBusy: false
    property string error: ""
    property bool pendingStatus: false
    function send(action, fields = {}) {
        if (action === "telemetry") {
            if (busy || telemetryBusy) return
            telemetryBusy = true
            worker.item.send(Object.assign({kind:"gamebar", action}, fields))
            return
        }
        if (busy) {
            if (action === "status") pendingStatus = true
            return
        }
        busy = true
        error = ""
        worker.item.send(Object.assign({kind:"gamebar", action}, fields))
    }
    // Keep the process alive after dismissing the panel. Wait for the compositor to unmap it.
    function captureScreen() {
        if (busy || session.page !== "gamebar") return
        session.page = ""
        delay.restart()
    }
    Timer {
        id: delay
        interval: 180
        onTriggered: if (!game.session.page && !game.session.drawers?.locked) game.send("capture", {capture:"screenshot"})
    }
    Loader { id: worker; sourceComponent: game.service }
    Connections {
        target: worker.item
        function onResult(req, data) {
            if (req.action === "telemetry") {
                game.telemetryBusy = false
            } else {
                game.busy = false
            }
            if (data && data.telemetry !== undefined)
                game.telemetry = data.telemetry
            if (data?.config) {
                game.config = data.config
                game.installed = !!data.mangohud_available
            } else if (req.action !== "telemetry" || !data || data.telemetry === undefined) {
                if (req.action !== "telemetry") {
                    game.error = qsTr("Falló la acción. Vuelve a intentarlo.")
                }
                if (req.action === "status") game.config = null
                if (req.action === "capture" && !game.session.page && !game.session.drawers?.locked)
                    game.session.page = "gamebar"
            }
            if (game.pendingStatus) {
                game.pendingStatus = false
                game.send("status")
            }
        }
    }
}
