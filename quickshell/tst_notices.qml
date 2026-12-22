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
}
