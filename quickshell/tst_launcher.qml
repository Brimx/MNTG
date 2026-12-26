import QtQuick
import QtTest
import "."
import "LauncherLogic.js" as Logic

TestCase {
    name: "Launcher06"
    when: windowShown
    Preview { id: demo }
    readonly property var panel: demo.launcher
    function init() {
        demo.currentPage = ""
        wait(30)
        demo.currentPage = "launcher"
        demo.requestActivate()
        mouseMove(demo.view,100,120)
        tryVerify(() => demo.active && !!panel?.ready)
        panel.focusSearch()
        wait(200)
    }
    function test_search() {
        const field = findChild(panel,"launcherQuery")
        verify(field.activeFocus)
        compare(panel.tab,"recents")
        compare(panel.current.name,"Obsidian")
        grabImage(demo.view).save("launcher.png")
        keyClick(Qt.Key_Down)
        compare(panel.current.name,"Steam")
        keyClick(Qt.Key_W)
        compare(panel.current.name,"Firefox")
        keyClick(Qt.Key_Escape)
        tryVerify(() => panel.current?.name === "Steam")
        keyClick(Qt.Key_Tab,Qt.ControlModifier)
        compare(panel.tab,"az")
        compare(panel.current.name,"Blender")
        keyClick(Qt.Key_F10,Qt.ShiftModifier)
        compare(panel.overlay,"menu")
        keyClick(Qt.Key_Escape)
        compare(panel.overlay,"")
        keyClick(Qt.Key_Menu)
        compare(panel.overlay,"menu")
        keyClick(Qt.Key_Escape)
        compare(panel.overlay,"")
        keyClick(Qt.Key_Escape)
        compare(demo.currentPage,"")
    }
    function test_preferences() {
        panel.overlay = "pins"
        wait(50)
        grabImage(demo.view).save("pins.png")
        panel.back()
        compare(panel.overlay,"")
        panel.overlay = "settings"
        wait(40)
        panel.back()
        panel.togglePin("steam.desktop")
        verify(panel.pinned("steam.desktop"))
        panel.togglePin("steam.desktop")
        verify(!panel.pinned("steam.desktop"))
        panel.send("clear")
        compare(panel.tab,"az")
        compare(panel.history.length,0)
        wait(80)
    }
    function test_pins_keyboard() {
        verify(panel.pinRows > 0 && panel.pins.length > 1)
        const last = panel.pins.length-1
        keyClick(Qt.Key_Right)
        compare(panel.pin,0)
        verify(findChild(panel,"launcherPin-0").chosen)
        wait(80)
        grabImage(demo.view).save("launcher-pins-keyboard.png")
        keyClick(Qt.Key_Left)
        compare(panel.pin,last)
        keyClick(Qt.Key_Right)
        compare(panel.pin,0)
        while (panel.pin >= 0) keyClick(Qt.Key_Down)
        compare(panel.list.currentIndex,0)
        keyClick(Qt.Key_Up)
        compare(panel.pin,0)
        const app = panel.pins.findIndex(p => p.type === "app")
        const group = panel.pins.findIndex(p => p.type === "folder")
        verify(app >= 0 && group >= 0)
        panel.selectPin(app)
        keyClick(Qt.Key_Return,Qt.ControlModifier)
        compare(panel.overlay,"menu")
        compare(panel.contextApp.id,panel.pins[app].id)
        keyClick(Qt.Key_Escape)
        compare(panel.overlay,"")
        panel.selectPin(group)
        keyClick(Qt.Key_Return)
        verify(panel.folder)
        compare(panel.pin,-1)
        keyClick(Qt.Key_Escape)
        verify(!panel.folder)
        // Al escribir, las flechas vuelven a mover el cursor del texto.
        keyClick(Qt.Key_Right)
        keyClick(Qt.Key_F)
        compare(panel.pin,-1)
        const field = findChild(panel,"launcherQuery")
        compare(field.cursorPosition,1)
        keyClick(Qt.Key_Left)
        compare(field.cursorPosition,0)
        compare(panel.pin,-1)
        const found = panel.current
        keyClick(Qt.Key_Return,Qt.ControlModifier)
        compare(panel.contextApp.id,found.id)
    }
    function test_commands() {
        const field = findChild(panel,"launcherQuery")
        field.text = "> theme"
        tryVerify(() => panel.wallGallery && !panel.wallGallery.loading)
        compare(panel.wallGallery.entries.length,0)
        keyClick(Qt.Key_Return)
        tryVerify(() => panel.wallGallery?.ready)
        const original = Ink.committed
        compare(Ink.wallpaperPreview.path, "Duna")
        verify(panel.walls)
        grabImage(demo.view).save("launcher-walls.png")
        const gallery = panel.wallGallery
        const grid = findChild(gallery,"wallGrid")
        for (let n=0; n<4; n++) keyClick(Qt.Key_Right)
        tryVerify(() => grid.contentX > 0)
        keyClick(Qt.Key_Escape)
        tryCompare(Ink,"wallpaperPreview",null)
        compare(Ink.committed,original)
        field.text = "> pow"
        keyClick(Qt.Key_Return)
        compare(demo.currentPage,"launcher")
        compare(panel.command,"power")
    }
    function test_devices() {
        const field = findChild(panel,"launcherQuery")
        field.text = ">"
        compare(panel.results.map(a => a.id).sort(),["audio","monitors","power","theme","wallpaper"])
        field.text = "> power"
        const desktop = panel.desktop
        compare(panel.commandView.selected.name,"Equilibrado")
        wait(160)
        grabImage(demo.view).save("launcher-power.png")
        keyClick(Qt.Key_Left)
        compare(desktop.profile,"Equilibrado")
        keyClick(Qt.Key_Return)
        compare(desktop.profile,"Ahorro")
        compare(demo.currentPage,"launcher")
        keyClick(Qt.Key_Right)
        keyClick(Qt.Key_Return)
        compare(desktop.profile,"Equilibrado")
        field.text = "> monitors"
        tryVerify(() => panel.commandView.rows.length === 2)
        verify(panel.commandView.rows[1].detail.includes("120 Hz"))
        wait(160)
        grabImage(demo.view).save("launcher-monitors.png")
        keyClick(Qt.Key_Return)
        tryVerify(() => !panel.commandView.reading)
        field.text = "> audio"
        tryVerify(() => panel.commandView.rows.length === 3)
        wait(160)
        grabImage(demo.view).save("launcher-audio.png")
        keyClick(Qt.Key_Down)
        compare(desktop.sound.sink.name,"usb")
        desktop.sound.send("status")
        compare(panel.commandView.selected.target,"speakers")
        keyClick(Qt.Key_Return)
        tryVerify(() => desktop.sound.sink.name === "speakers")
        compare(demo.currentPage,"launcher")
        field.text = "> audio mic"
        compare(panel.commandView.selected.action,"defaultSource")
        keyClick(Qt.Key_Escape)
        tryVerify(() => !desktop.sound.launcherActive)
    }
    function test_wallpaper() {
        const field = findChild(panel,"launcherQuery")
        const controller = panel.appearance
        const revision = controller.applied.revision
        field.text = "> fond"
        keyClick(Qt.Key_Return)
        tryVerify(() => panel.wallGallery?.ready)
        const gallery = panel.wallGallery
        const grid = findChild(gallery,"wallGrid")
        compare(grid.orientation,ListView.Horizontal)
        compare(grid.currentItem.height,grid.height)
        keyClick(Qt.Key_Left)
        compare(grid.currentIndex,0)
        keyClick(Qt.Key_Right)
        compare(gallery.selected.name,"Cordillera")
        keyClick(Qt.Key_Left)
        compare(gallery.selected.name,"Duna")
        keyClick(Qt.Key_Right)
        keyClick(Qt.Key_Right)
        tryVerify(() => gallery.ready && Ink.applied.path === "Océano")
        keyClick(Qt.Key_Left)
        tryVerify(() => gallery.ready && gallery.selected.name === "Cordillera")
        keyClick(Qt.Key_Right)
        verify(gallery.ready && Ink.applied.path === "Océano")
        const cell = grid.itemAtIndex(1)
        mouseDoubleClickSequence(cell,30,30)
        tryVerify(() => gallery.ready && Ink.applied.path === "Cordillera")
        compare(controller.applied.revision,revision)
        field.text = "> wallpaper inexistente"
        tryCompare(Ink,"wallpaperPreview",null)
        field.text = "> wallpaper oceano"
        tryVerify(() => gallery.ready && Ink.applied.path === "Océano")
        demo.currentPage = ""
        tryCompare(Ink,"wallpaperPreview",null)
        compare(controller.applied.revision,revision)
        init()
        findChild(panel,"launcherQuery").text = "> wallpaper"
        tryVerify(() => panel.wallGallery?.ready)
        keyClick(Qt.Key_Right)
        keyClick(Qt.Key_Right)
        keyClick(Qt.Key_Return)
        tryVerify(() => controller.applied.revision === revision+1)
        tryCompare(Ink,"wallpaperPreview",null)
        compare(Ink.committed.path,"Océano")
        init()
        const query = findChild(panel,"launcherQuery")
        query.text = "> theme"
        tryVerify(() => panel.wallGallery?.ready)
        compare(panel.wallGallery.entries.length,5)
        keyClick(Qt.Key_Right)
        compare(Ink.applied.mode,"Grabado")
        compare(Ink.committed.mode,"Tinta")
        wait(180)
        grabImage(demo.view).save("launcher-theme.png")
        keyClick(Qt.Key_Escape)
        tryCompare(Ink,"wallpaperPreview",null)
        compare(Ink.applied.mode,"Tinta")
        query.text = "> theme vivid"
        tryVerify(() => panel.wallGallery?.ready)
        keyClick(Qt.Key_Return)
        tryVerify(() => controller.applied.mode === "Vívido")
        compare(controller.applied.path,"Océano")
        controller.submit("rollback")
    }
    ScreenState { id: state }
    function test_surfaceIntegration() {
        state.closeAll()
        verify(state.toggle("launcher"))
        verify(state.hasPanel && state.interactive)
        verify(state.toggle("control"))
        compare(state.mainPage,"control")
        compare(state.bottomPage,"launcher")
        compare(state.focusPage,"launcher")
        state.closePage("launcher")
        compare(state.mainPage,"control")
        compare(state.bottomPage,"")
        state.toggle("gamebar")
        compare(state.mainPage,"gamebar")
        compare(state.activePages.length,1)
        state.closeAll()
    }
    function test_historyDisabled() {
        panel.save({recents_enabled:false})
        compare(panel.tab,"az")
        compare(panel.history.length,0)
        panel.save({recents_enabled:true})
        compare(panel.history.length,8)
    }
    function test_actions() {
        panel.menu(panel.entries.find(e => e.name === "Firefox"))
        wait(220)
        compare(panel.overlay,"menu")
        keyClick(Qt.Key_Down)
        keyClick(Qt.Key_Return)
        wait(80)
        compare(panel.overlay,"menu")
        keyClick(Qt.Key_Escape)
        compare(panel.overlay,"menu")
        keyClick(Qt.Key_Escape)
        compare(panel.overlay,"")
    }
    function test_logic() {
        const rows = Logic.catalog([{id:"3",name:"30 días"},{id:"2",name:"Música",keywords:["player"]}])
        compare(rows[0].initial,"#")
        compare(Logic.search(rows,"musica player")[0].id,"2")
        compare(Logic.search(rows,"imposible").length,0)
    }
}
