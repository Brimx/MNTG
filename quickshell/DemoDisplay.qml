import QtQuick

Item {
    id: demo
    signal result(var request, var data)
    property bool connected: true
    property var active: ({
        name: "Portátil y monitor",
        outputs: [
            {key: "internal", name: "eDP-1", enabled: true, mode: "1920x1200@60.00", width: 1920, height: 1200, refresh: 60, x: 0, y: 0, scale: 1.5, transform: 0},
            {key: "external", name: "DP-1", enabled: true, mode: "1920x1080@120.00", width: 1920, height: 1080, refresh: 120, x: 1280, y: 0, scale: 1, transform: 0}
        ]
    })
    property var attached: [
        {key: "internal", internal: true, available_modes: ["1920x1200@60.00", "1920x1080@60.00"]},
        {key: "external", internal: false, available_modes: ["1920x1080@120.00", "1920x1080@60.00", "1280x720@60.00"]}
    ]
    property var saved: [active]
    property var preview: null
    property string override: ""
    property int transactionNumber: 0
    property int previewMs: 30000
    property var lastRequest: null
    property string monitorHash: "simulated"

    function send(request) {
        lastRequest = request
        Qt.callLater(() => demo.reply(request))
    }
    function reply(request) {
        if (!connected) { result(request, {connected: false}); return }
        const ok = {ok: true}
        switch (request.action) {
        case "status":
            result(request, {connected: true, status: {
                monitor_set_hash: monitorHash,
                daemon: {preview: preview ? {transaction_id: preview.id} : null, profile_override: override},
                profiles: saved.map(profile => ({
                    name: profile.name,
                    connected_enabled_outputs: profile.outputs.filter(output => output.enabled && attached.some(display => display.key === output.key)).length
                }))
            }})
            return
        case "editor":
            result(request, {connected: true, editor: {monitor_set_hash: monitorHash, profile: active, displays: attached}})
            return
        case "edit": {
            const draft = JSON.parse(JSON.stringify(request.profile))
            const change = Object.assign({}, request.edit)
            const output = draft.outputs.find(output => output.key === change.output_key)
            delete change.output_key
            delete change.snap_distance
            if (change.mode) {
                const [,w,h,hz] = change.mode.match(/(\d+)x(\d+)@([\d.]+)/)
                Object.assign(change, {width: Number(w), height: Number(h), refresh: Number(hz)})
            }
            Object.assign(output, change)
            result(request, {profile: draft})
            return
        }
        case "scale_info": {
            const scale = request.scale
            const sharp = Number.isInteger(request.width / scale) && Number.isInteger(request.height / scale)
            result(request, {sharp, apply: sharp ? scale : 1.5})
            return
        }
        case "preview": {
            const profile = request.profile ?? saved.find(profile => profile.name === request.profileName)
            preview = {id: "demo-" + ++transactionNumber, deadline: new Date(Date.now() + previewMs).toISOString(), profile}
            expiry.restart()
            result(request, preview)
            return
        }
        case "confirm":
        case "commit":
        case "revert":
            if (preview?.id === request.transaction && request.action !== "revert") {
                active = preview.profile
                override = active.name
                if (request.action === "commit") store(active)
            }
            expiry.stop()
            preview = null
            break
        case "save": store(request.profile); break
        case "delete": saved = saved.filter(profile => profile.name !== request.name); break
        case "auto": override = ""; break
        }
        result(request, ok)
    }
    function store(profile) {
        saved = saved.filter(entry => entry.name !== profile.name).concat([profile])
    }
    Timer {
        id: expiry
        interval: demo.previewMs
        onTriggered: demo.preview = null
    }
}
