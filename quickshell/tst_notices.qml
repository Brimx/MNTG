import QtQuick
import QtTest
import "."

TestCase {
    id: suite
    name: "Notices"
    when: windowShown
    Preview { id: demo }
    property var store: demo.noticeSource
    property int invoked: 0
    Component {
        id: source
        QtObject {
            property int number
            property string appName
            property string summary
            property string body: ""
            property var actions: []
            property string image: ""
            signal closed()
            function dismiss() { closed() }
            function expire() { closed() }
        }
    }
    function add(number, app, title, body = "") {
        const obj = createTemporaryObject(source, suite, {number, appName:app, summary:title, body})
        const item = {id:number, appName:app, summary:title, body, closed:obj.closed, actions:[],
                      dismiss:() => obj.dismiss(), expire:() => obj.expire()}
        store.receive(item, new Date(2026,11,21,14,number%60))
        return item
    }
    function cleanup() {
        demo.sampleData.page = ""
        demo.sampleData.quiet(0)
        store.clear()
    }
    function test_history() {
        for (let i=0; i<120; i++) add(i,"App "+(i%5),"Mensaje")
        compare(store.count,100)
        for (let i=0; i<28; i++) add(i+120,"Chat","Aviso")
        compare(store.groups[0].entries.length,25)
        const old = store.items[0].notice
        add(old.id,"Chat","Edición")
        old.dismiss()
        compare(store.items[0].notice.summary,"Edición")
        store.clear("Chat")
        verify(!store.groups.some(g => g.app === "Chat"))
    }
    function test_panel() {
        add(6,"Archivos","Copia completada","Se copiaron 24 archivos a Proyectos.")
        add(10,"Correo","Ensayo del viernes","La sala está reservada de 16:00 a 18:00.")
        const recent = add(12,"Correo","Partituras para el ensayo","Ya puedes revisar la nueva versión del arreglo.")
        recent.actions = [{identifier:"open",text:"Abrir correo",invoke:() => suite.invoked++}]
        demo.sampleData.page = "alerts"
        wait(240)
        const heading = findChild(demo.view,"noticeHeading")
        const badge = findChild(demo.view,"noticeCount")
        verify(heading.x + heading.width < badge.x)
        verify(badge.x + badge.width < findChild(demo.view,"quietNotices").x)
        grabImage(demo.view).save("notices.png")
        compare(demo.sampleData.noticeCount,3)
        mouseClick(findChild(demo.view,"action-12-open"))
        compare(invoked,1)
        mouseClick(findChild(demo.view,"quietNotices"))
        verify(demo.sampleData.dnd)
        mouseClick(findChild(demo.view,"dismiss-12"))
        compare(store.count,2)
        mouseClick(findChild(demo.view,"group-Correo"))
        tryVerify(() => !findChild(demo.view,"dismiss-10"))
        mouseClick(findChild(demo.view,"clearNotices"))
        compare(store.count,2)
        mouseClick(findChild(demo.view,"clearNotices"))
        compare(store.count,0)
    }

    function test_toast_actions_and_thumbnail() {
        const item = add(31, "MNTG", "Captura copiada", "Guardada en Capturas")
        let edited = 0
        item.actions = [{identifier:"edit", text:"Editar", invoke:() => edited++}]
        demo.sampleData.page = "toast"
        wait(240)
        const button = findChild(demo.view, "toast-action-31-edit")
        verify(button && button.visible)
        mouseMove(button, button.width/2, button.height/2)
        tryVerify(() => demo.sampleData.toastHeld)
        mouseClick(button)
        compare(edited, 1)
        compare(demo.sampleData.page, "")
    }
    Component {
        id: thumbCard
        NoticeCard { width: 340; toast: true }
    }
    function test_thumbnail_shows_without_body() {
        const picture = String(Qt.resolvedUrl("../assets/screenshots/preview.png"))
        const notice = {summary:"Captura", body:"", actions:[], image:picture}
        const view = createTemporaryObject(thumbCard, demo.view, {entry:{id:5, notice, time:new Date()}})
        verify(view.hasPicture)
        const image = findChild(view, "toast-thumbnail-5")
        tryCompare(image, "status", Image.Ready)
        verify(image.visible)
        verify(view.height > 90)
        const plain = createTemporaryObject(thumbCard, demo.view, {entry:{id:6, notice:{summary:"Sin imagen", body:"", actions:[]}, time:new Date()}})
        verify(!plain.hasPicture)
        verify(plain.height < 60)
        const path = createTemporaryObject(thumbCard, demo.view, {entry:{id:7, notice:{summary:"Ruta", image:"/tmp/Imágenes/a #1.png"}, time:new Date()}})
        compare(path.picture, "file:///tmp/Im%C3%A1genes/a%20%231.png")
    }
    ToastTimer { id: toastTimer; interval: 60; property int fired: 0; onTriggered: fired++ }
    function test_toast_waits_while_hovered() {
        toastTimer.arm()
        toastTimer.held = true
        toastTimer.arm()
        wait(120)
        compare(toastTimer.fired, 0)
        toastTimer.held = false
        tryCompare(toastTimer, "fired", 1)
    }
    Component {
        id: powerNotice
        PowerNotice {
            property var sent: []
            profileName: "Rendimiento"
            onPublish: argv => sent.push(argv)
        }
    }
    function test_power_notice_announces_at_once_and_replaces() {
        const fake = {items:[{id:9}]}
        // Arranca enchufado: el primer cambio también avisa.
        const power = createTemporaryObject(powerNotice, suite, {onBattery:false, store:fake})
        power.start()
        power.onBattery = true
        compare(power.sent.length, 1)
        verify(power.sent[0].includes("Cargador desconectado"))
        verify(!power.sent[0].includes("-r"))
        power.profileName = "Ahorro"
        compare(power.sent.length, 1)
        power.published("9\n")
        compare(power.sent.length, 2)
        compare(power.sent[1][power.sent[1].indexOf("-r") + 1], "9")
        verify(power.sent[1].includes("Perfil activo: Ahorro"))
        power.published("9\n")
        power.store = {items:[]}
        power.profileName = "Equilibrado"
        compare(power.sent.length, 2)
        power.onBattery = false
        compare(power.sent.length, 3)
        verify(!power.sent[2].includes("-r"))
    }
    function test_power_notice_silent_until_started() {
        const power = createTemporaryObject(powerNotice, suite, {onBattery:false})
        power.onBattery = true
        power.profileName = "Ahorro"
        compare(power.sent.length, 0)
        power.start()
        power.onBattery = false
        compare(power.sent.length, 1)
    }
    Component { id: recPill; RecPill {} }
    Component {
        id: recSession
        QtObject {
            property bool recording: true
            property bool testMode: false
            property var drawers: ({locked:false, fullscreen:false, bar:true, barEffective:false})
            property int stops: 0
            function record() { stops++ }
        }
    }
    function test_rec_indicator_only_when_bar_hidden() {
        const make = (extra = {}) => createTemporaryObject(recPill, demo.view,
            {session: createTemporaryObject(recSession, suite, extra)})
        const drawers = (locked, fullscreen, barEffective) => ({drawers:{locked, fullscreen, bar:true, barEffective}})
        verify(!make({recording:false}).needed)
        verify(!make(drawers(false, false, true)).needed)
        verify(!make(drawers(true, false, false)).needed)
        verify(make(drawers(false, true, true)).needed)
        const pill = make()
        pill.z = 100  // por encima de la barra simulada
        verify(pill.needed)
        wait(50)
        mouseClick(findChild(pill, "recStop"))
        compare(pill.session.stops, 1)
    }
}
