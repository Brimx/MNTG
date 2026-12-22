import QtQuick

Item {
    signal result(var request, var data)
    property var current: ({revision:0, mode:"Tinta", overrides:{}, url:"", tokens:{}})
    property var previous: current
    readonly property var modes: ["Tinta", "Grabado", "Fijo", "Vívido", "Monocromo"]
    readonly property var items: ["Duna", "Cordillera", "Océano", "Bruma", "Cobre", "Páramo"].map((name,i) =>
        Object.assign({path:name, name, tone:["e59b71","9ac3af","7eaff2","c2bce4","ef8471","dac186"][i]},
            i === 0 ? {url:"../assets/wallpaper/mntg-wallpaper.jpg"} : {}))
    function send(req) {
        if (req.action === "variants") {
            const saved = req.current
            const variants = saved.path ? modes.map(mode => {
                const data = preview({path:saved.path, mode, overrides:mode === "Fijo" ? saved.theme : {}})
                return Object.assign(data, {name:mode})
            }) : []
            result(req,{items:variants})
            return
        }
        if (req.action === "catalog") { result(req, {items,modes}); return }
        if (req.action === "status") { result(req, current); return }
        if (req.action === "rollback") {
            const old = current
            current = Object.assign({}, previous, {revision:old.revision + 1})
            previous = old
            result(req,current)
            return
        }
        const data = preview(req)
        if (req.action === "apply") {
            previous = current
            current = Object.assign({}, data, {revision:current.revision + 1})
            result(req, current)
        } else result(req, data)
    }
    function preview(req) {
        const item = items.find(i => i.path === req.path)
        const tone = item.tone
        const theme = Object.assign({primary:[tone,"bba590","8db7ff","ff8264","c9c9c9"][modes.indexOf(req.mode)],
            secondary:"b8c8db", onPrimary:"151a20", surfaceContainer:"151a20", outline:"8d949c",
            onSurfaceVariant:"c2c7cf", inversePrimary:"66463c"}, req.overrides)
        const tokens = {focus:theme.primary, selection:theme.primary, surface:theme.surfaceContainer,
            active_border:"rgba("+theme.primary+"e6)", inactive_border:"rgba(c2c7cf11)",
            groupbar_active:"rgba("+theme.primary+"d4)", groupbar_inactive:"rgba(8d949cd4)",
            shadow:"rgba(66463c10)"}
        return {theme, tokens, tone, url:item.url ?? "", path:req.path, mode:req.mode, source_hash:"demo", overrides:req.overrides}
    }
}
