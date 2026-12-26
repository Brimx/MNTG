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
    function test_default_action_is_the_body() {
        let opened = 0, edited = 0
        const item = add(41, "MNTG", "Captura copiada", "Guardada en Capturas")
        item.actions = [{identifier:"default", text:"Abrir", invoke:() => opened++},
                        {identifier:"edit", text:"Editar", invoke:() => edited++}]
        add(42, "Correo", "Sin acción", "Nada que abrir")
        demo.sampleData.page = "alerts"
        wait(240)
        const body = findChild(demo.view, "open-41")
        verify(body.visible)
        verify(!findChild(demo.view, "open-42").visible)
        verify(!findChild(demo.view, "action-41-default"))
        mouseClick(findChild(demo.view, "action-41-edit"))
        compare(edited, 1)
        compare(opened, 0)
        mouseClick(body, 20, body.height - 12)
        compare(opened, 1)
        grabImage(demo.view).save("notices-default.png")
        mouseClick(findChild(demo.view, "dismiss-41"))
        compare(opened, 1)
        compare(store.count, 1)
        store.clear()
        // Como en Quickshell, el aviso llega ya con sus acciones.
        store.receive({id:43, appName:"MNTG", summary:"Grabación guardada", body:"Vídeos",
                       actions:[{identifier:"default", text:"Abrir", invoke:() => opened++}],
                       closed:{connect:() => {}}, dismiss:() => {}, expire:() => {}}, new Date())
        demo.sampleData.page = "toast"
        wait(240)
        mouseClick(findChild(demo.view, "toast-open-43"))
        compare(opened, 2)
        compare(demo.sampleData.page, "")
    }
    function test_default_action_keyboard() {
        let opened = 0
        const item = add(44, "MNTG", "Captura copiada")
        item.actions = [{identifier:"default", text:"Abrir", invoke:() => opened++}]
        demo.requestActivate()
        tryCompare(demo, "active", true)
        demo.sampleData.page = "alerts"
        wait(240)
        const body = findChild(demo.view, "open-44")
        body.forceActiveFocus(Qt.TabFocusReason)
        verify(body.visualFocus)
        keyClick(Qt.Key_Return)
        compare(opened, 1)
        keyClick(Qt.Key_Space)
        compare(opened, 2)
    }
    function test_critical_notice_passes_quiet_and_has_its_own_close() {
        const policy = demo.sampleData.notices
        demo.sampleData.quiet(-1)
        verify(!policy.shows({appName:"Sistema", urgency:1}))
        verify(policy.shows({appName:"Sistema", urgency:2}))
        const item = {id:51, appName:"Energía", summary:"Batería crítica", body:"Conecta el cargador.",
                      urgency:2, actions:[], dismiss:() => store.remove(51), expire:() => {},
                      closed:{connect:() => {}}}
        store.receive(item, new Date(2026,11,21,14,0))
        demo.sampleData.page = "toast"
        wait(240)
        const close = findChild(demo.view, "toast-dismiss-51")
        verify(close && close.visible)
        grabImage(demo.view).save("notices-critical-toast.png")
        // Un aviso posterior no tapa el crítico en pantalla.
        demo.sampleData.pinnedNotice = item
        demo.sampleData.quiet(0)
        add(52, "Chat", "Mensaje")
        verify(findChild(demo.view, "toast-dismiss-51"))
        demo.sampleData.page = "alerts"
        wait(240)
        grabImage(demo.view).save("notices-critical.png")
        demo.sampleData.pinnedNotice = null
        mouseClick(findChild(demo.view, "dismiss-51"))
        compare(store.count, 1)
    }
    function test_critical_toast_ignores_the_timer() {
        const notice = {}
        toastTimer.fired = 0
        toastTimer.arm(notice)
        toastTimer.arm()
        toastTimer.held = true
        toastTimer.held = false
        wait(120)
        compare(toastTimer.fired, 0)
        toastTimer.release()
        toastTimer.arm()
        tryCompare(toastTimer, "fired", 1)
        toastTimer.fired = 0
    }
    Component { id: recordingClock; RecordingClock {} }
    function test_recording_clock() {
        const clock = createTemporaryObject(recordingClock, suite)
        compare(clock.format(5.9), "0:05")
        compare(clock.format(754), "12:34")
        compare(clock.format(3600), "1:00:00")
        compare(clock.format(-3), "0:00")
        clock.started = Date.now() / 1000 - 65
        compare(clock.elapsed, "")
        clock.active = true
        verify(clock.running)
        compare(clock.elapsed, "1:05")
        tryCompare(clock, "elapsed", "1:06", 2000)
        // Daemon antiguo sin instante de inicio: no hay tiempo que mostrar.
        clock.started = 0
        compare(clock.elapsed, "")
        verify(!clock.running)
    }
    Component {
        id: thumbCard
        NoticeCard { width: 340; toast: true }
    }
    function test_thumbnail_shows_without_body() {
        const picture = String(Qt.resolvedUrl("../assets/wallpaper/mntg-wallpaper.jpg"))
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
    function test_missing_icon_is_not_a_picture() {
        store.receive({id:61, appName:"Energía", summary:"Cargador", body:"x", image:"image://icon/no-existe",
                       actions:[], closed:{connect:() => {}}, dismiss:() => {}, expire:() => {}}, new Date())
        compare(store.groups[0].icon, "no-existe")
        demo.sampleData.page = "alerts"
        wait(120)
        const thumbnail = findChild(demo.view, "thumbnail-61")
        verify(!thumbnail || String(thumbnail.source) === "")
    }
    function test_rec_pill_steps_aside() {
        const pill = createTemporaryObject(recPill, demo.view, {session: createTemporaryObject(recSession, suite)})
        verify(pill.shown && pill.visible)
        pill.hovered = true
        wait(4300)
        verify(pill.shown)
        pill.hovered = false
        tryVerify(() => !pill.shown && !pill.visible, 5500)
        pill.hovered = true
        tryVerify(() => pill.shown && pill.visible)
    }
    Component { id: recPill; RecPill {} }
    Component {
        id: recSession
        QtObject {
            property bool recording: true
            property string recordingElapsed: ""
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
        const button = findChild(pill, "recStop")
        compare(button.text, "REC")
        mouseClick(button)
        compare(pill.session.stops, 1)
        pill.session.recordingElapsed = "0:07"
        compare(button.text, "REC  0:07")
        wait(20)
        const width = pill.implicitWidth
        pill.session.recordingElapsed = "12:34"
        wait(20)
        compare(pill.implicitWidth, width)
        grabImage(pill).save("rec-pill.png")
    }
}
