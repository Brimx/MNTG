import QtQuick

Item {
    id: demo
    signal result(var request, var data)
    property var profiles: [
        {uuid:"home", name:"Casa", wireless:true, active:true, autoconnect:true, device:"wlan0"},
        {uuid:"work", name:"Estudio", wireless:true, active:false, autoconnect:false},
        {uuid:"wire", name:"Red cableada", type:"802-3-ethernet", active:false, autoconnect:true},
        {uuid:"vpn", name:"VPN de trabajo", type:"wireguard", active:false, autoconnect:false}
    ]
    property var details: ({})
    property var devices: [
        {mac:"02:00:00:00:00:01", name:"Auriculares", alias:"Auriculares", paired:true, trusted:true, connected:true},
        {mac:"02:00:00:00:00:02", name:"Teclado", alias:"Teclado", paired:false, trusted:false, connected:false}
    ]
    property string adapterAlias: "MNTG"
    property string error: ""
    property var lastRequest: null

    function send(req) {
        lastRequest = req
        if (req.kind !== "connectivity" || error) {
            result(req, {ok:false, error: error || qsTr("Operación no disponible.")})
            return
        }
        const bt = req.section === "bluetooth"
        if (req.action === "status") {
            result(req, {ok:true, state:bt
                ? {devices, adapter:{mac:"02:00:00:00:00:00", powered:true, name:adapterAlias}}
                : {profiles, ethernet:[{device:"enp2s0", state:"unavailable"}]}})
        } else if (req.action === "details") {
            result(req, {ok:true, details:details[req.id] ?? {ipv4_method:"auto"}})
        } else if (["block", "forget"].includes(req.action) && req.confirm !== true) {
            result(req, {ok:false, error:qsTr("Confirma la operación.")})
        } else {
            if (req.action === "adapter-alias") adapterAlias = req.alias
            else if (bt) devices = devices.filter(item => req.action !== "forget" || item.mac !== req.id)
                .map(item => item.mac === req.id ? Object.assign({}, item, {
                    pair:{paired:true, connected:true}, connect:{connected:true}, disconnect:{connected:false},
                    trust:{trusted:true}, untrust:{trusted:false}, block:{blocked:true, connected:false},
                    unblock:{blocked:false}, alias:{alias:req.alias}
                }[req.action]) : item)
            else if (req.action === "forget") profiles = profiles.filter(item => item.uuid !== req.id)
            else if (req.action === "save") {
                details = Object.assign({}, details, {[req.id]:req.changes})
                profiles = profiles.map(item => item.uuid === req.id ? Object.assign({}, item, {
                    autoconnect:req.changes.autoconnect
                }) : item)
            } else profiles = profiles.map(item => item.uuid === req.id
                ? Object.assign({}, item, {active:req.action === "connect"}) : item)
            result(req, {ok:true})
        }
    }
}
