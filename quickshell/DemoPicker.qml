import QtQuick

Item {
    id: sample
    signal result(var request, var data)
    property DemoPicker settingsState: sample
    property bool recording: true
    property int limit: 150
    property string lastAction: ""
    property bool appFirefox: false
    property bool appThunar: false
    property bool appFirefoxPrepared: false
    property bool appThunarPrepared: false
    property var demoCaptures: ({screenshotDir:"", recordDir:"", save:true, notify:true, edit:false})
    property var demoBindings: [
        {title:"SUPER + I", group:"Paneles de MNTG", default:"SUPER + I", value:"Abrir Ajustes", customized:false},
        {title:"SUPER + V", group:"Paneles de MNTG", default:"SUPER + V", value:"Historial del portapapeles", customized:false},
        {title:"SUPER + PERIOD", group:"Paneles de MNTG", default:"SUPER + PERIOD", value:"Selector de emojis", customized:false},
        {title:"SUPER + A", group:"Paneles de MNTG", default:"SUPER + A", value:"Centro de control", customized:false},
        {title:"SUPER + Tab", group:"Paneles de MNTG", default:"SUPER + TAB", value:"Vista general", customized:false},
        {title:"F12", group:"Capturas y grabación", default:"F12", value:"Captura de pantalla", customized:false},
        {title:"SUPER + SHIFT + S", group:"Capturas y grabación", default:"SUPER + SHIFT + S", value:"Congelar captura", customized:false},
        {title:"SUPER + SHIFT + ALT + S", group:"Capturas y grabación", default:"SUPER + SHIFT + ALT + S", value:"Capturar una región", customized:false},
        {title:"SUPER + ALT + O", group:"Capturas y grabación", default:"SUPER + ALT + O", value:"Reconocer texto", customized:false},
        {title:"SUPER + SHIFT + C", group:"Capturas y grabación", default:"SUPER + SHIFT + C", value:"Selector de color", customized:false},
        {title:"SUPER + Q", group:"Ventanas", value:"Cerrar ventana"},
        {gesture:true,title:"3 dedos · Izquierda", value:"Pista anterior"},
        {gesture:true,title:"3 dedos · Derecha", value:"Siguiente pista"},
        {gesture:true,title:"3 dedos · Arriba", value:"Mostrar espacio especial"},
        {gesture:true,title:"3 dedos · Abajo", value:"Alternar espacio especial"},
        {gesture:true,title:"4 dedos · Horizontal", value:"Cambiar de espacio"},
        {gesture:true,title:"4 dedos · Abajo", value:"Silenciar audio"}
    ]
    property var demoRgb: { return {available:true,provider:"vrgb",model:"Teclado de prueba",
        color:"7ca9fb",brightness:64,rainbow:true,mode:"static"} }
    property var demoServices: [
        {id:"polkit",title:"Agente de autorización",detail:"Solicita autorización para operaciones del sistema.",installed:true,running:true,autostart:true},
        {id:"mpris",title:"Multimedia",detail:"Expone los controles de reproducción.",installed:true,running:true,autostart:true},
        {id:"gestures",title:"Gestos",detail:"Gestiona los gestos auxiliares de entrada.",installed:false,running:false,autostart:false},
        {id:"monitor_watch",title:"Vigía de monitores",detail:"Recarga el compositor al conectar o desconectar salidas.",installed:true,running:true,autostart:true},
        {id:"audio_inhibit",title:"Inhibidor de suspensión por audio",detail:"Etiqueta ventanas con audio activo para evitar suspensión.",installed:true,running:true,autostart:true}
    ]
    property var clips: [
        {id:1, title:"Texto", section:"text", preview:"Preparar la revisión de las ventanas y los atajos."},
        {id:2, title:"Enlace", section:"link", preview:"https://quickshell.org/docs/", openable:true},
        {id:3, title:"Ruta", section:"path", preview:"~/Documentos/Apuntes", openable:true},
        {id:4, title:"Texto", section:"text", preview:"Paleta · papel, tinta y sello"},
        {id:5, title:"Imagen", section:"image", preview:"PNG · 1280 × 720", image:true}]
    readonly property var faces: "😀😃😄😁😆😅🤣😂🙂🙃😉😊😇🥰😍🤩😘😗😚😋😛😜🤪😝🤑🤗🤭🤫🤔🤐🤨😐😑😶😏😒🙄😬🤥😌😔😪🤤😴😷🤒🤕🤢🥶🥵😎🤓🧐😕😟🙁😮😯😲😳".match(/[\uD800-\uDBFF][\uDC00-\uDFFF]|[\s\S]/g).map((c,i) => ({
        c, label: i ? "Expresión " + i : "Cara sonriente", font:"Noto Color Emoji", section:"0"}))


    function demoAppTheme() {
        return {version:1, palette:{ink:"#0b0c0e", surface:"#151a20", accent:"#77a5ff", paper:"#f2ede4", muted:"#c2c7cf", line:"#343840"},
            apps:{
                firefox:{label:"Firefox", available:true, enabled:appFirefox, prepared:appFirefoxPrepared,
                    path:"/tmp/mntg/apps/firefox/profile", files:["profile/user.js","profile/chrome/userChrome.css","profile/chrome/userContent.css"],
                    command:["/usr/bin/firefox","--new-instance","--profile","/tmp/mntg/apps/firefox/profile"]},
                thunar:{label:"Thunar", available:true, enabled:appThunar, prepared:appThunarPrepared,
                    path:"/tmp/mntg/apps/thunar/config", files:["config/gtk-3.0/gtk.css","config/gtk-3.0/settings.ini","config/gtk-4.0/gtk.css","config/gtk-4.0/settings.ini"],
                    command:["/usr/bin/thunar"]}
            }}
    }
    function demoPerformance(networkName) {
        const gib = 1024 ** 3
        return {available:true, sample:{
            cpu_percent:24.6,
            ram:{used_bytes:10256306176, total_bytes:16242278400, percent:63.1},
            interfaces:["wlan0", "eth0"],
            network:{interface:networkName || "wlan0", rx_rate:18432.5, tx_rate:4096.0},
            temperatures:[{name:"coretemp",label:"Package",celsius:51.0},{name:"nvme",label:"Composite",celsius:36.8}],
            gpu_busy_percent:17.0,
            battery:{percent:80,status:"Cargando",power_w:null},
            storage_root:{percent:73.6,used_bytes:151497183232,total_bytes:205822885888},
            uptime_seconds:10444
        }, processes:[
            {pid:2140,name:"firefox",rss_bytes:356*gib/1024},
            {pid:1585,name:"quickshell",rss_bytes:182*gib/1024},
            {pid:2976,name:"foot",rss_bytes:42*gib/1024}
        ]}
    }
    property bool demoUsbPresent: true
    property bool demoUsbMounted: false
    function demoStorage(device) {
        const gib = 1024 ** 3
        const mib = 1024 ** 2
        const disks = [
            {id:"nvme-demo", name:"nvme0n1", path:"/dev/nvme0n1", size_bytes:476.9*gib,
             model:"Samsung NVMe", partitions:[
                {id:"root-demo", name:"nvme0n1p7", path:"/dev/nvme0n1p7", size_bytes:192*gib,
                 fstype:"Btrfs", label:"CachyOS", mounts:["/","/home","/srv","/root","/var/cache","/var/log","/var/tmp"],
                 usage:!device || device === "/dev/nvme0n1p7"
                    ? {used_bytes:141*gib,total_bytes:192*gib,free_bytes:51*gib,available_bytes:49*gib,percent:73.4} : null},
                {id:"efi-demo", name:"nvme0n1p4", path:"/dev/nvme0n1p4", size_bytes:4*gib,
                 fstype:"FAT", label:"Arranque", mounts:["/boot"],
                 usage:device === "/dev/nvme0n1p4"
                    ? {used_bytes:734*mib,total_bytes:4*gib,free_bytes:3362*mib,available_bytes:3362*mib,percent:17.9} : null},
                {id:"ntfs-demo", name:"nvme0n1p3", path:"/dev/nvme0n1p3", size_bytes:279.4*gib,
                 fstype:"NTFS", label:"Windows", mounts:[], can_mount:true},
                {id:"recovery-demo", name:"nvme0n1p2", path:"/dev/nvme0n1p2", size_bytes:1.5*gib,
                 fstype:"NTFS", label:"Recuperación", mounts:[], can_mount:true}
            ]}
        ]
        if (demoUsbPresent) disks.push({
            id:"usb-demo", name:"sda", path:"/dev/sda", size_bytes:58.4*gib, model:"Kingston DataTraveler",
            removable:true, can_eject:!demoUsbMounted, partitions:[
                {id:"ventoy-demo", name:"sda1", path:"/dev/sda1", size_bytes:58.3*gib,
                 fstype:"exFAT", label:"Ventoy", mounts:demoUsbMounted ? ["/run/media/demo/Ventoy"] : [],
                 can_mount:!demoUsbMounted, can_unmount:demoUsbMounted,
                 usage:demoUsbMounted && device === "/dev/sda1"
                    ? {used_bytes:18.3*gib,total_bytes:58.3*gib,free_bytes:40*gib,available_bytes:40*gib,percent:31.4} : null},
                {id:"ventoy-efi-demo", name:"sda2", path:"/dev/sda2", size_bytes:32*mib,
                 fstype:"FAT", label:"VTOYEFI", mounts:[], can_mount:true}
            ]
        })
        return {available:true, inventory:{disks}}
    }
    function demoStorageRequest(req) {
        if (req.action === "status") {
            result(req, demoStorage(req.device))
            return
        }
        if (!req.confirm || !demoUsbPresent || req.disk_id !== "usb-demo"
            || (req.action === "eject" && demoUsbMounted)) {
            result(req, {ok:false,error:qsTr("La operación simulada no está disponible.")})
            return
        }
        if (req.action === "eject") demoUsbPresent = false
        else demoUsbMounted = req.action === "mount"
        result(req, {ok:true})
    }
    DemoLauncher { id: launcher; onResult: (req, data) => sample.result(req, data) }
    function send(req) {
        if (req.kind === "session-services") {
            settingsState.demoServices = settingsState.demoServices.map(entry => entry.id !== req.id ? entry : Object.assign({},entry,
                req.action === "autostart" ? {autostart:req.enabled} : {running:req.action === "start"}))
            result(req,{available:true,autostartWritable:true,entries:settingsState.demoServices})
            return
        }
        if (req.kind === "rgb") {
            if (req.action === "status") { result(req,settingsState.demoRgb); return }
            if (req.action === "color") settingsState.demoRgb = Object.assign({},settingsState.demoRgb,{color:req.color,mode:"static"})
            if (req.action === "brightness") settingsState.demoRgb = Object.assign({},settingsState.demoRgb,{brightness:req.percent})
            if (req.action === "rainbow") settingsState.demoRgb = Object.assign({},settingsState.demoRgb,{mode:req.enabled ? "rainbow" : "static"})
            result(req,{ok:true})
            return
        }
        if (req.kind === "app_theme") {
            if (req.action === "set") {
                if (req.app === "firefox") { appFirefox = !!req.enabled; appFirefoxPrepared = !!req.enabled }
                if (req.app === "thunar") { appThunar = !!req.enabled; appThunarPrepared = !!req.enabled }
            } else if (req.action === "reset") {
                if (!req.app || req.app === "firefox") { appFirefox = false; appFirefoxPrepared = false }
                if (!req.app || req.app === "thunar") { appThunar = false; appThunarPrepared = false }
            }
            result(req, demoAppTheme())
            return
        }
        if (req.kind === "storage") { demoStorageRequest(req); return }
        if (req.kind === "settings") {
            if (req.action === "captures") {
                if (req.key?.endsWith("Dir") && req.value && !/^(\/|~)/.test(req.value)) {
                    result(req,{error:qsTr("Escribe una ruta completa, por ejemplo ~/Imágenes/Capturas."), key:req.key}); return
                }
                if (req.key) settingsState.demoCaptures = Object.assign({},settingsState.demoCaptures,{[req.key]:req.value})
                const prefs = settingsState.demoCaptures
                result(req,{captures:Object.assign({},prefs,{
                    screenshotResolved:prefs.screenshotDir || "/home/demo/Imágenes/Capturas",
                    recordResolved:prefs.recordDir || "/home/demo/Vídeos/Recordings",
                    screenshotLocked:false, recordLocked:false, recorder:true})})
                return
            }
            if (req.action === "texture") { result(req,{level:req.level ?? Ink.textureIntensity}); return }
            if (req.action === "info" && req.page === "shortcuts") { result(req,{rows:settingsState.demoBindings}); return }
            if (req.action === "info" && req.page === "keyboard") {
                result(req,{rows:[{title:"Distribución activa",value:"Español (Latinoamérica)"},
                    {title:"Demora de repetición",value:"250 ms"}, {title:"Frecuencia de repetición",value:"35 Hz"}]})
                return
            }
            if (req.action === "shortcut") {
                if (req.all) {
                    settingsState.demoBindings = settingsState.demoBindings.map(row => !row.default ? row :
                        Object.assign({},row,{title:row.default,customized:false}))
                    result(req,{ok:true})
                    return
                }
                const key = req.key ?? req.default
                const canonical = combo => combo.split(" + ").sort().join(" + ")
                const collision = settingsState.demoBindings.find(row => row.default !== req.default &&
                    (canonical(row.title) === canonical(key) || row.default && canonical(row.default) === canonical(key)))
                if (collision) { result(req,{error:qsTr("Ya está reservado para «%1».").arg(collision.value)}); return }
                const bare = /^F\d+$/.test(key) && /^F\d+$/.test(req.default)
                if (key !== req.default && !bare && !/^(?=.*(?:CTRL|ALT|SUPER) \+ )(?:(?:CTRL|ALT|SHIFT|SUPER) \+ )*(?:[A-Z0-9]|F(?:[1-9]|1[0-2])|PERIOD)$/.test(key)) {
                    result(req,{error:qsTr("Usa Ctrl, Alt o Super con una letra, número, F1–F12 o punto.")})
                    return
                }
                settingsState.demoBindings = settingsState.demoBindings.map(row => row.default !== req.default ? row :
                    Object.assign({},row,{title:key,customized:canonical(key) !== canonical(row.default)}))
                result(req,{ok:true})
                return
            }
            if (req.action === "performance") { result(req, demoPerformance(req.interface)); return }
            result(req, req.action === "geometry" ? {width:req.width || 960,height:req.height || 660}
                : {rows:[{title:"MNTG",value:"Simulación",detail:"Datos de prueba"}]})
            return
        }
        if (req.action === "preferences") { result(req,{enabled:recording,maxRows:limit}); return }
        if (req.kind === "launcher") { launcher.send(req); return }
        const emoji = req.kind === "emoji"
        if (req.action === "list") {
            const labels = emoji ? {all:"Todo",recents:"Recientes", "0":"Caras", "1":"Naturaleza", "2":"Objetos"} :
                {all:"Todo",text:"Texto",image:"Imágenes",link:"Enlaces",path:"Rutas"}
            const rows = emoji ? faces : clips
            const sections = Object.keys(labels).sort((a,b) => a === "all" ? -1 : b === "all" ? 1 : 0)
                .map(id => ({id, name:labels[id], count:rows.filter(r => id === "all" || r.section === id).length}))
            const items = rows.filter(r => req.section === "all" || req.section === r.section).filter(r =>
                (r.label ?? r.preview).toLowerCase().includes(req.query.toLowerCase()))
            result(req, {items,sections,enabled:recording,maxRows:limit,total:items.length})
        } else if (req.action === "preview") {
            result(req, {text:clips.find(c => c.id === req.id).preview})
        } else {
            lastAction = req.action
            if (req.action === "settings") { recording = req.enabled; limit = req.maxRows }
            if (req.action === "delete" && req.confirm) clips = clips.filter(c => !(req.ids ?? [req.id]).includes(c.id))
            if (req.action === "wipe" && req.confirm) clips = []
            result(req, {})
        }
    }
}
