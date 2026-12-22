import QtQuick

Item {
    signal result(var request, var data)
    property var config: ({game_mode:false, fps_limit:60, profiles:{}})
    property var telemetry: ({
        available: true,
        fps: 118.4,
        frametime_ms: 8.44,
        avg_fps: 115.6,
        low_1pct_fps: 94.0,
        samples: [108, 112, 115, 119, 117, 114, 96, 109, 116, 120, 118, 119, 115, 117, 118, 118.4],
        source: "mangohud-csv",
        stale: false
    })
    function send(req) {
        if (req.action === "telemetry") {
            result(req, {telemetry})
            return
        }
        const next = Object.assign({}, config)
        if (req.action === "mode") next.game_mode = req.enabled
        if (req.action === "limit") next.fps_limit = req.fps_limit
        if (req.action === "profile") next.profiles = Object.assign({}, config.profiles, {[req.game_id]:req.changes})
        config = next
        result(req, {config, mangohud_available:true, telemetry})
    }
}
