import QtQuick
Item {
    id: sample
    signal result(var request, var data)
    readonly property var entries: [
        ["Obsidian","Notas","obsidian"],["Steam","Juegos","steam"],["Firefox","Navegador","firefox"],
        ["Krita","Ilustración","org.kde.krita"],["Blender","Modelado 3D","blender"],
        ["Foot","Terminal","foot"],["ONLYOFFICE","Documentos","onlyoffice-desktopeditors"],
        ["Calculadora","Utilidades","org.gnome.Calculator"],["Code","Desarrollo","code"]
    ].map((s,i) => ({id:s[2]+".desktop", name:s[0], comment:s[1], icon:s[2], available:true,
        actions:i === 2 ? [{id:"new",name:"Nueva ventana"}] : [], keywords:i === 2 ? ["web"] : []}))
    property var recents: [0,1,2,3,6,4,5,8].map(i => entries[i].id)
    property var preferences: ({version:1,recents_enabled:true,order:[
        ...[2,0,8,5].map(i => ({type:"app",id:entries[i].id})),
        {type:"folder",name:"Creación",apps:[3,4,6,7].map(i => entries[i].id)}
    ]})
    function send(req) {
        if (req.action === "save") preferences = req.preferences
        if (req.action === "forget") recents = recents.filter(id => req.id !== id)
        if (req.action === "clear") recents = []
        if (req.action === "launch") { result(req,{launched:true}); return }
        if (req.action === "reveal") { result(req,{path:req.id}); return }
        result(req, {entries, recents, preferences})
    }
}
