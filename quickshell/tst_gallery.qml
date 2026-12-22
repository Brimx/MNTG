import QtQuick
import QtTest
import "."

TestCase {
    id: suite
    name: "Gallery"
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
    function shot(name) {
        wait(330)
        grabImage(demo.view).save(name+".png")
    }
    function test_gallery() {
        demo.currentPage = ""
        shot("desktop")
        demo.surfaceOsd = true
        shot("osd-volume")
        demo.surfaceOsdMetric = "brightness"
        shot("osd-brightness")
        demo.surfaceOsd = false
        add(6,"Archivos","Copia completada","Se copiaron 24 archivos a Proyectos.")
        demo.currentPage = "toast"
        shot("toast")
        demo.currentPage = "control"
        wait(250)
        for (const [key,title] of [["sound","Audio"],["screen","Pantalla"],["session","Sesión"]]) {
            demo.controls.detail = title
            wait(160)
            if (key === "sound") findChild(demo.view,"outputRoute")?.popup.open()
            shot("control-"+key)
            if (key === "session") { demo.controls.pending = "Reiniciar"; shot("control-confirm") }
            if (key === "sound") findChild(demo.view,"outputRoute")?.popup.close()
        }
        demo.currentPage = "launcher"
        tryVerify(() => demo.launcher?.ready)
        demo.launcher.overlay = "settings"
        shot("launcher-settings")
        demo.launcher.back()
        demo.launcher.menu(demo.launcher.entries.find(e => e.name === "Firefox"))
        shot("launcher-menu")
        demo.launcher.closeOverlay()
        const field = findChild(demo.launcher,"launcherQuery")
        field.text = ">"
        shot("launcher-commands")
        field.text = "fire"
        shot("launcher-search")
        field.text = ""
        demo.launcher.switchTab("az")
        shot("launcher-az")
        demo.currentPage = "clipboard"
        wait(360)
        for (const name of ["settings","delete","wipe"]) {
            demo.picker.showDialog(name)
            shot("clip-"+name)
        }
        demo.currentPage = "emoji"
        Ink.emojiPreview = true
        shot("emoji-detail")
        demo.currentPage = "gamebar"
        wait(300)
        findChild(demo.view,"gameId").text = "demo"
        shot("game-profile")
    }
}
