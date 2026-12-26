import QtQuick
import QtTest
import "OverviewLogic.js" as Logic
import "."
TestCase {
    name: "Desktop"
    when: windowShown
    Preview { id: demo }
    function capture(name) {
        wait(220)
        grabImage(demo.view).save(name+".png")
    }
    function init() {
        demo.sampleData.page="control"
        demo.controls.detail=""
        mouseMove(demo.view,300,300)
        wait(30)
    }
    ScreenState { id: drawers }
    Component {
        id: slotComponent
        SurfaceSlot {
            slotId: "main"
            session: demo.sampleData
            dataSource: demo.sampleData
            music: demo.music
            notifications: demo.noticeSource
            requestedPage: ""
            activeScreen: true
            viewData: ({rect: {x:0, y:32, width:404, height:540}})
        }
    }
    function test_lazyPanelSwitch() {
        const slot = createTemporaryObject(slotComponent, demo.view)
        compare(slot.panels, null)
        slot.requestedPage = "control"
        const panels = slot.panels
        verify(!!panels)
        compare(panels.page, "control")
        slot.requestedPage = "clock"
        compare(slot.panels, panels)
        compare(panels.page, "clock")
        slot.requestedPage = ""
        tryCompare(slot,"currentPage","")
        slot.requestedPage = "control"
        compare(slot.panels, panels)
        compare(panels.controls.detail,"")
    }
    function test_workspaceSlots() {
        const source = demo.sampleData
        const previous = source.spaces
        const active = source.workspace
        try {
            source.workspace = 1
            source.spaces = [1]
            wait(30)
            const first = findChild(demo.view, "workspace-1")
            const fifth = findChild(demo.view, "workspace-5")
            verify(first && first.active && fifth)
            const overview = findChild(demo.view, "overviewButton")
            const x = overview.x
            mouseClick(fifth)
            compare(source.workspace, 5)
            source.spaces = [5]
            wait(30)
            compare(findChild(demo.view, "workspace-1"), first)
            compare(findChild(demo.view, "workspace-5"), fifth)
            compare(overview.x, x)
            verify(fifth.active && !first.active)
            source.workspace = 0
            wait(20)
            verify(fifth.active)
            source.workspace = 12
            tryVerify(() => !!findChild(demo.view, "workspace-12")?.active)
            source.spaces = [12, 8]
            tryVerify(() => !!findChild(demo.view, "workspace-8"))
            compare(findChild(demo.view, "workspace-1"), first)
        } finally {
            source.workspace = active
            source.spaces = previous
        }
    }
    function test_exclusive() {
        for (const name of ["launcher", "clipboard", "emoji", "overview", "clock", "control", "alerts"]) {
            verify(drawers.toggle(name))
            compare(drawers.list(), "bar\n" + name)
            if (name === "clipboard") drawers.clipboardDeleteMode = true
            else verify(!drawers.clipboardDeleteMode)
        }
        verify(!drawers.toggle("missing"))
        compare(drawers.page, "alerts")
        drawers.fullscreen = true
        compare(drawers.page, "")
        verify(!drawers.toggle("overview"))
        verify(drawers.toggle("gamebar"))
        verify(drawers.hasPanel && drawers.interactive)
        verify(!drawers.toggle("control"))
        drawers.locked = true
        compare(drawers.page, "")
        verify(!drawers.toggle("gamebar"))
        drawers.fullscreen = false
        verify(!drawers.toggle("control"))
        drawers.locked = false
        compare(drawers.page, "")
        drawers.toggle("toast")
        verify(drawers.hasPanel && !drawers.interactive)
        drawers.closeAll()
    }
    function test_frameVisibility() {
        const drawers = demo.sampleData.drawers
        const frame = findChild(demo.view,"surfaceFrame")
        verify(frame.visible)
        drawers.fullscreen = true
        verify(!frame.visible)
        drawers.fullscreen = false
        drawers.locked = true
        verify(!frame.visible)
        drawers.locked = false
        drawers.bar = false
        verify(!frame.visible)
        drawers.bar = true
        verify(frame.visible)
    }
    function test_barAutoHideAndUnifiedSurface() {
        const drawers = demo.sampleData.drawers
        demo.currentPage = ""
        drawers.bar = true
        drawers.barAutoHide = true
        drawers.barThreshold = 10
        drawers.barHovered = false
        compare(drawers.barEffective, false)
        drawers.barHovered = true
        compare(drawers.barEffective, true)
        drawers.barHovered = false
        demo.currentPage = "control"
        compare(drawers.barEffective, true)

        drawers.barUnified = true
        wait(60)
        verify(!!demo.mainView)
        verify(demo.mainView.rect.width > 300)

        drawers.barUnified = false
        drawers.barAutoHide = false
        drawers.barThreshold = 6
        drawers.barHovered = false
        demo.currentPage = ""
    }
    function test_gamebar() {
        demo.currentPage = "gamebar"
        const game = demo.gameSource
        tryVerify(() => !!game.config)
        const mode = findChild(demo.view, "gameMode")
        wait(220)
        verify(mode.visible && mode.enabled)
        mouseClick(mode)
        compare(game.config.game_mode, true)
        const readout = findChild(demo.view, "fpsReadout")
        const strip = findChild(demo.view, "fpsTelemetry")
        verify(!!readout && readout.text === "118  FPS")
        verify(!!strip && strip.visible)
        capture("gamebar")
        const field = findChild(demo.view, "gameId")
        field.text = "test_42"
        mouseClick(findChild(demo.view, "limit120"))
        compare(game.config.profiles.test_42.fps_limit, 120)
        compare(game.config.fps_limit, 60)
        field.clear()
        mouseClick(findChild(demo.view, "limit0"))
        compare(game.config.fps_limit, 0)
        const rec = findChild(demo.view, "gameRecord")
        mouseClick(rec)
        verify(demo.sampleData.recording)
        mouseClick(rec)
        verify(!demo.sampleData.recording)
        mouseClick(findChild(demo.view, "gameCapture"))
        compare(demo.currentPage, "")
        wait(210)
    }
    function test_escape() {
        demo.requestActivate()
        tryVerify(() => demo.active)
        demo.sampleData.page = "clock"
        demo.sampleData.page = "control"
        demo.controls.detail = "Wi-Fi"
        const panel = findChild(demo.controls, "connections")
        panel.choose("b")
        const secret = findChild(panel, "secret")
        secret.text = "simulada"
        secret.forceActiveFocus()
        tryVerify(() => secret.activeFocus)
        keyClick(Qt.Key_Escape)
        compare(secret.text, "")
        compare(demo.controls.detail, "Wi-Fi")
        keyClick(Qt.Key_Escape)
        compare(demo.controls.detail, "")
        keyClick(Qt.Key_Escape)
        compare(demo.sampleData.page, "")
        demo.sampleData.page = "clock"
        keyClick(Qt.Key_Escape)
        compare(demo.sampleData.page, "")
    }
    function test_control() {
        tryVerify(() => demo.visible)
        verify(demo.controls.height > 300)
        verify(demo.controls.height + 32 < demo.height)
        capture("preview")
        demo.controls.detail = "Audio"
        demo.controls.back()
        compare(demo.controls.detail,"")
        demo.controls.back()
        compare(demo.sampleData.page,"")
    }
    function test_radios() {
        demo.controls.detail="Wi-Fi"
        const panel=findChild(demo.controls,"connections")
        const key=findChild(panel,"secret")
        const submit=findChild(panel,"link")
        panel.choose("b")
        verify(!submit.enabled)
        key.text="simulada"
        verify(submit.enabled)
        wait(550)
        capture("wifi")
        mouseClick(submit)
        compare(key.text,"")
        key.text="temporal"
        demo.controls.back()
        compare(key.text,"")
        demo.controls.detail="Bluetooth"
        panel.choose("e")
        wait(550)
        verify(!key.visible)
        capture("bluetooth")
        mouseClick(submit)
        compare(demo.sampleData.linkMessage,"Simulación completada")
        demo.sampleData.page=""
        verify(!demo.sampleData.scanning)
    }
    function test_battery() {
        demo.controls.detail="Batería"
        const panel = findChild(demo.controls,"battery")
        const submit = findChild(panel,"applyCharge")
        compare(panel.draft,80)
        panel.draft=60
        wait(200)
        verify(submit.enabled)
        capture("battery")
        mouseClick(submit)
        compare(demo.sampleData.charge.limit,60)
        demo.sampleData.charge.limit=80
    }
    function test_overviewLogic() {
        const outputs = [{x: -960, y: 0, width: 1080, height: 1920, scale: 2, lastIpcObject: {transform: 1}}]
        const top = {address: "af30", monitor: outputs[0], workspace: {id: 20},
            lastIpcObject: {at: [-480, 0], size: [480, 540]}}
        const entry = Logic.describe(top)
        compare(entry.x, .5)
        compare(entry.w, .5)
        compare(entry.h, 1)
        compare(Logic.resolve(entry, [top], outputs), top)
        compare(Logic.resolve(entry, [], outputs), null)
        compare(Logic.resolve(entry, [top], []), null)
        top.workspace.id = 21
        compare(Logic.resolve(entry, [top], outputs), null)
        const spaces = ["special:music", "special:bad'"]
        compare(Logic.moveCommand("af30", spaces[0], spaces),
            'hl.dsp.window.move({window = "address:0xaf30", workspace = "special:music", follow = false})')
        verify(Logic.moveCommand("0xaf30", 20, spaces).includes('workspace = "20"'))
        compare(Logic.moveCommand("af30", spaces[1], spaces), "")
        compare(Logic.moveCommand("af30", spaces[0], []), "")
        compare(Logic.moveCommand("not-a-window", 3, spaces), "")
    }
    function test_overview() {
        demo.requestActivate()
        tryVerify(() => demo.active)
        const api = demo.sampleData.overview
        api.reset()
        demo.sampleData.workspace = 3
        mouseClick(findChild(demo.view, "overviewButton"))
        compare(demo.sampleData.page, "overview")
        const view = findChild(demo.view, "overview")
        verify(view)
        compare(view.spaces.length, 14)
        mouseMove(demo.view, 10, 550)
        capture("overview")
        view.forceActiveFocus()
        keyClick(Qt.Key_Tab)
        compare(api.monitor, "HDMI-A-1")
        keyClick(Qt.Key_Tab)
        compare(api.monitor, "Portátil")
        keyClick(Qt.Key_0)
        compare(api.current, 10)
        keyClick(Qt.Key_L)
        compare(view.base, 10)
        compare(view.spaces[0], 11)
        keyClick(Qt.Key_0)
        compare(api.current, 20)
        compare(view.spaces[0], 16)
        keyClick(Qt.Key_H)
        compare(api.current, 19)
        keyClick(Qt.Key_Return)
        compare(demo.sampleData.page, "")
        demo.sampleData.workspace = 3
    }
    function test_activityMetrics() {
        demo.requestActivate()
        tryVerify(() => demo.active)
        demo.sampleData.page = "clock"
        const card = demo.playerCard
        wait(220)
        verify(!findChild(card, "activityMetrics"))
        mouseMove(demo.view, 10, 550)
        capture("dashboard")
        mouseClick(findChild(card, "clockPerformance"))
        verify(card.performanceOpen)
        verify(!card.musicOpen && !card.calendarOpen && !card.weatherOpen)
        const panel = findChild(card, "activityMetrics")
        tryVerify(() => !!panel.sample)
        const network = findChild(panel, "performanceNetwork")
        network.activated(2)
        compare(panel.sample.network.interface, "eth0")
        verify(panel.history[0].rx === undefined)
        compare(panel.history[0].cpu, 24.6)
        network.activated(0)
        for (let i=0; i<60; i++) {
            const d = (59 - i) / 59, k = 59 - i
            const cpu = 24.6 + d * (5.5*Math.sin(k*.27) + 1.4*Math.sin(k*.62+1))
            const gpu = 17.0 + d * (3.4*Math.sin(k*.24+.6) + .9*Math.sin(k*.53))
            const rx = Math.max(0, 18432.5 + d * (6200*Math.sin(k*.25+.4) + 2100*Math.sin(k*.55)))
            const tx = Math.max(0, 4096.0 + d * (1300*Math.sin(k*.27+1.1) + 450*Math.sin(k*.6)))
            panel.record({cpu_percent:cpu, gpu_busy_percent:gpu,
                          network:{interface:"wlan0", rx_rate:rx, tx_rate:tx}})
        }
        mouseMove(demo.view, 10, 550)
        capture("activity-performance")
        card.music.available = false
        verify(card.performanceOpen && !card.calendarOpen)
        mouseClick(findChild(card, "clockCalendar"))
        verify(card.calendarOpen)
        tryVerify(() => !findChild(card, "activityMetrics"))
        card.music.available = true
        wait(220)
        mouseClick(findChild(card, "clockMusic"))
        verify(card.musicOpen)
        keyClick(Qt.Key_Escape)
        compare(demo.sampleData.page, "")
    }
    function test_overviewEmpty() {
        const api = demo.sampleData.overview
        api.reset()
        api.windows = []
        demo.sampleData.page = "overview"
        const view = findChild(demo.view, "overview")
        compare(view.spaces.slice(0, 5), [1,2,3,4,5])
        compare(view.spaces.length, 9)
        demo.sampleData.workspace = 10
        compare(view.spaces.slice(0, 5), [6,7,8,9,10])
        let many = []
        for (let i = 1; i <= 30; i++) many.push(api.entry(i, 10, "Foot"))
        api.windows = many
        compare(view.captureIds.length, 20)
        demo.sampleData.page = ""
        tryVerify(() => !findChild(demo.view, "overview"))
        demo.sampleData.workspace = 3
        api.reset()
    }
    function test_overviewDrag() {
        const api = demo.sampleData.overview
        api.reset()
        demo.sampleData.page = "overview"
        wait(200)
        function drag(dest, interrupt) {
            const win = findChild(demo.view, "win-4")
            const tile = findChild(demo.view, "space-" + dest)
            const a = win.mapToItem(demo.view, 12, 12)
            const b = tile.mapToItem(demo.view, 16, 16)
            mousePress(demo.view, a.x, a.y)
            mouseMove(demo.view, b.x, b.y)
            if (interrupt) interrupt()
            mouseRelease(demo.view, b.x, b.y)
        }
        drag("special:music")
        compare(api.windows[3].space, "special:music")
        api.reset()
        drag(4, () => { api.monitor = "HDMI" })
        compare(api.lastAction, "")
        api.reset()
        drag(4, () => { api.windows = api.windows.filter(w => w.id !== 4) })
        compare(api.lastAction, "")
        api.reset()
        mouseClick(findChild(demo.view, "win-4"), 10, 10, Qt.MiddleButton)
        compare(api.lastAction, "close")
        mouseClick(findChild(demo.view, "win-3"))
        compare(api.lastAction, "focus")
        compare(demo.sampleData.page, "")
        demo.sampleData.workspace = 3
        api.reset()
    }
    function test_appearance() {
        demo.requestActivate()
        tryVerify(() => demo.active)
        demo.sampleData.toggle("appearance")
        compare(demo.sampleData.page,"appearance")
        let editor = findChild(demo.view, "appearance")
        tryVerify(() => editor.ready)
        compare(editor.chosen.name, "Duna")
        mouseMove(demo.view, 5, 570)
        capture("appearance")
        keyClick(Qt.Key_Right)
        keyClick(Qt.Key_Right)
        tryVerify(() => editor.ready)
        compare(editor.chosen.name, "Océano")
        compare(editor.draft.theme.primary, "7eaff2")
        keyClick(Qt.Key_Space)
        verify(editor.enlarged)
        keyClick(Qt.Key_Escape)
        verify(!editor.enlarged)
        editor.setColor("ee8844")
        tryVerify(() => editor.ready)
        compare(editor.draft.theme.primary, "ee8844")
        keyClick(Qt.Key_Escape)
        compare(demo.sampleData.page,"")
        compare(demo.sampleData.appearance.applied.revision,0)
        demo.sampleData.page="appearance"
        editor = findChild(demo.view, "appearance")
        tryVerify(() => editor.ready)
        mouseClick(findChild(editor, "mode-Fijo"))
        keyClick(Qt.Key_Right)
        tryVerify(() => editor.ready)
        compare(editor.draft.theme.primary, "e59b71")
        keyClick(Qt.Key_Return)
        compare(demo.sampleData.page,"")
        compare(Ink.applied.theme.primary, "e59b71")
        demo.sampleData.page="appearance"
        wait(170)
        mouseClick(findChild(demo.view,"undoAppearance"))
        compare(demo.sampleData.page,"")
        compare(Ink.wallpaper, "")
        verify(!Ink.tokens.focus)
    }
    function test_clipboard() {
        demo.requestActivate()
        tryVerify(() => demo.active)
        demo.sampleData.page = "clipboard"
        const picker = findChild(demo.view, "picker")
        const query = findChild(picker, "query")
        tryVerify(() => query.activeFocus)
        compare(picker.items.length, 5)
        capture("clipboard")
        compare(picker.mapToItem(demo.view,0,picker.height).y, demo.height)
        verify(picker.showPreview)
        mouseClick(findChild(picker, "togglePreview"))
        verify(!picker.showPreview)
        verify(findChild(picker, "delete").visible)
        mouseClick(findChild(picker, "togglePreview"))
        keyClick(Qt.Key_Down)
        compare(picker.selected.id, 2)
        mouseClick(findChild(picker, "delete"))
        compare(picker.dialog, "delete")
        keyClick(Qt.Key_Escape)
        compare(picker.items.length, 5)
        compare(picker.dialog, "")
        mouseClick(findChild(picker, "delete"))
        mouseClick(findChild(picker, "confirm"))
        compare(picker.items.length, 4)
        mouseClick(findChild(picker, "preferences"))
        wait(50)
        mouseClick(findChild(picker, "capture"))
        compare(findChild(picker, "capture").checked, false)
        findChild(picker, "maxRows").text = "50"
        mouseClick(findChild(picker, "confirm"))
        compare(picker.maxRows, 50)
        verify(!picker.recording)
        mouseClick(findChild(picker, "preferences"))
        wait(50)
        mouseClick(findChild(picker, "wipe"))
        compare(picker.dialog, "wipe")
        mouseClick(findChild(picker, "confirm"))
        compare(picker.items.length, 0)
        verify(!findChild(picker,"copy").enabled)
        keyClick(Qt.Key_Escape)
        compare(demo.sampleData.page, "")
    }
    function test_clipboardKeyboard() {
        demo.requestActivate()
        tryVerify(() => demo.active)
        demo.sampleData.page = "clipboard"
        const picker = findChild(demo.view, "picker")
        const query = findChild(picker, "query")
        tryVerify(() => query.activeFocus)
        tryCompare(picker.items, "length", 5)
        const second = picker.sections[1].id
        keyClick(Qt.Key_Right)
        compare(picker.section, second)
        keyClick(Qt.Key_Left)
        compare(picker.section, "all")
        keyClick(Qt.Key_Left)
        compare(picker.section, picker.sections[picker.sections.length - 1].id)
        keyClick(Qt.Key_Right)
        compare(picker.section, "all")
        // Con texto, las flechas mueven el cursor hasta llegar al borde.
        keyClick(Qt.Key_A)
        tryVerify(() => !picker.pending)
        keyClick(Qt.Key_Left)
        compare(picker.section, "all")
        compare(query.cursorPosition, 0)
        query.text = ""
        picker.reload()
        tryCompare(picker.items, "length", 5)
        picker.moveTo(0)
        keyClick(Qt.Key_Down, Qt.ShiftModifier)
        keyClick(Qt.Key_Down, Qt.ShiftModifier)
        compare(picker.marks.slice().sort(), [1, 2, 3])
        wait(120)
        capture("clipboard-marks")
        keyClick(Qt.Key_Escape)
        compare(picker.marks.length, 0)
        compare(demo.sampleData.page, "clipboard")
        picker.moveTo(3)
        keyClick(Qt.Key_Up, Qt.ShiftModifier)
        keyClick(Qt.Key_Delete)
        compare(picker.dialog, "delete")
        compare(picker.doomed.length, 2)
        keyClick(Qt.Key_Return)
        tryVerify(() => picker.items.length === 3 && !picker.dialog)
        compare(picker.items.map(item => item.id), [1, 2, 5])
        compare(picker.marks.length, 0)
    }
    function test_clipboardEditImage() {
        demo.requestActivate()
        tryVerify(() => demo.active)
        demo.sampleData.page = "clipboard"
        const picker = findChild(demo.view, "picker")
        const query = findChild(picker, "query")
        tryVerify(() => query.activeFocus)
        tryCompare(picker.items, "length", 5)
        const edit = findChild(picker, "edit")
        verify(!edit.visible)
        for (let i = 0; i < 4; i++) keyClick(Qt.Key_Down)
        verify(picker.selected.image)
        tryVerify(() => edit.visible)
        // El selector se cierra y destruye su backend al recibir la respuesta.
        let sent = null
        picker.backend.result.connect(request => sent = [request.action, request.id])
        keyClick(Qt.Key_E, Qt.ControlModifier)
        tryVerify(() => sent !== null)
        compare(sent, ["edit", 5])
        tryCompare(demo.sampleData, "page", "")
    }
    function test_emoji() {
        demo.requestActivate()
        tryVerify(() => demo.active)
        demo.sampleData.page = "clipboard"
        const picker = findChild(demo.view,"picker")
        const query = findChild(picker,"query")
        keyClick(Qt.Key_P)
        demo.sampleData.page = "emoji"
        tryVerify(() => query.activeFocus)
        compare(query.text, "")
        compare(picker.items.length, 60)
        capture("emoji")
        compare(picker.mapToItem(demo.view,0,picker.height).y, demo.height)
        verify(!picker.showPreview)
        const grid = findChild(picker, "results")
        const fullWidth = grid.width
        mouseClick(findChild(picker,"togglePreview"))
        verify(picker.showPreview && grid.width < fullWidth)
        mouseClick(findChild(picker,"togglePreview"))
        compare(grid.width, fullWidth)
        keyClick(Qt.Key_Right)
        compare(picker.selected.c, "😃")
        keyClick(Qt.Key_C)
        keyClick(Qt.Key_A)
        tryCompare(picker, "total", 1)
        compare(picker.selected.c, "😀")
        keyClick(Qt.Key_Escape)
        compare(query.text, "")
        compare(picker.marked("😃<b>", [1]), '😃<b><font color="#98c0ff">&lt;</font></b>b&gt;')
        mouseClick(findChild(picker, "tab-recents"))
        compare(picker.items.length, 0)
        mouseClick(findChild(picker, "tab-all"))
        keyClick(Qt.Key_Return)
        compare(demo.sampleData.page, "")
    }
    Component {
        id: menuComponent
        DesktopMenu {
            outputName: "eDP-1"; barVisible: true
            width: implicitWidth; height: implicitHeight
            x: place(1700, width, 1920, 0); y: place(800, height, 1080, 32)
            service: Component {
                Item {
                    signal result(var req, var data)
                    function send(req) {
                        const prefs = {rounding:15,border:1,music:1,shadow:1,blur:1,communication:1,todo:1,sysmon:1}
                        result(req, {values:req.values ?? prefs, defaults:prefs})
                    }
                }
            }
            onDismiss: visible = false
            onChosen: action => demo.sampleData.toggle(action)
        }
    }
    function test_desktopMenu() {
        demo.requestActivate()
        tryVerify(() => demo.active)
        demo.sampleData.page = ""
        const menu = createTemporaryObject(menuComponent, demo.view)
        verify(menu)
        menu.forceActiveFocus()
        compare(menu.place(-12, 288, 800, 0), 0)
        verify(menu.x + menu.width <= 1920 && menu.y + menu.height <= 1080)
        verify(menu.x < 1700 && menu.y < 800)
        mouseMove(demo.view, 20, 540)
        capture("desktop-menu")
        mouseClick(findChild(menu, "desktop-windows"))
        tryVerify(() => menu.editing)
        const toggle = findChild(menu,"window-music")
        mouseClick(toggle)
        compare(menu.values.music, 0)
        compare(menu.original.music, 1)
        capture("desktop-windows")
        keyClick(Qt.Key_Escape)
        verify(!menu.editing)
        keyClick(Qt.Key_Home)
        keyClick(Qt.Key_Down)
        keyClick(Qt.Key_Down)
        keyClick(Qt.Key_Return)
        compare(demo.sampleData.page, "overview")
        menu.destroy()
    }
    function test_weather() {
        demo.requestActivate()
        demo.sampleData.page = "clock"
        wait(190)
        const card = demo.playerCard
        mouseClick(findChild(card, "clockWeather"))
        const pane = findChild(card, "weatherPane")
        verify(pane)
        compare(pane.worker.queries, 0)
        const query = findChild(pane, "weatherQuery")
        query.text = "?"
        findChild(pane, "weatherSearch").clicked()
        verify(!!pane.error)
        query.text = "Bogotá"
        findChild(pane, "weatherSearch").clicked()
        tryVerify(() => !!findChild(pane, "weatherMatch-0"))
        findChild(pane, "weatherMatch-0").clicked()
        verify(pane.configured)
        compare(pane.forecastState.reading.hourly.time.length, 24)
        compare(pane.forecastState.reading.daily.time.length, 7)
        mouseMove(demo.view, 10, 550)
        capture("weather")
        pane.worker.offline = true
        pane.send("get")
        verify(pane.forecastState.stale && !!pane.forecastState.reading)
        const before = pane.worker.queries
        findChild(pane, "weatherDisable").clicked()
        verify(!pane.configured)
        compare(pane.worker.queries, before)
        card.music.available = false
        verify(card.weatherOpen && !card.calendarOpen)
        card.music.available = true
        mouseClick(findChild(card, "clockCalendar"))
        verify(card.calendarOpen)
        tryVerify(() => !findChild(card, "weatherPane"))
    }
    function test_calendar() {
        demo.requestActivate()
        tryVerify(() => demo.active)
        demo.sampleData.page = "clock"
        wait(200)
        const card = demo.playerCard
        mouseClick(findChild(card, "clockCalendar"))
        const pane = findChild(card, "calendarPane")
        verify(pane)
        pane.choose(new Date(2024, 0, 31, 12))
        keyClick(Qt.Key_PageDown)
        compare(pane.selected.getDate(), 29)
        keyClick(Qt.Key_PageDown, Qt.ShiftModifier)
        compare(pane.selected.getDate(), 28)
        compare(pane.selected.getFullYear(), 2025)
        pane.choose(new Date(2026, 11, 31, 12))
        keyClick(Qt.Key_Right)
        compare(pane.selected.getFullYear(), 2027)
        keyClick(Qt.Key_Home)
        compare(pane.selected.getDay(), 1)
        keyClick(Qt.Key_End)
        compare(pane.selected.getDay(), 0)
        mouseClick(findChild(pane, "today"))
        verify(pane.equalDay(pane.selected, pane.today))
        pane.updateToday(new Date(2026, 11, 21, 12))
        compare(pane.selected.getDate(), 21)
        mouseMove(demo.view, 10, 550)
        capture("calendar")
        mouseClick(findChild(pane, "calendarDay-1"))
        compare(pane.selected.getDate(), 1)
        pane.updateToday(new Date(2026, 11, 22, 12))
        compare(pane.selected.getDate(), 1)
        mouseClick(findChild(card, "clockMusic"))
        verify(!card.calendarOpen)
        card.music.available = false
        tryVerify(() => !!findChild(card, "calendarPane"))
        card.music.available = true
        keyClick(Qt.Key_Escape)
        compare(demo.sampleData.page, "")
    }
    function test_musicSections() {
        demo.sampleData.page = "clock"
        wait(180)
        mouseClick(findChild(demo.playerCard, "clockMusic"))
        wait(120)
        for (const [index, label] of ["Audio", "Letras", "Ecualizador"].entries()) {
            const tab = findChild(demo.playerCard, "musicTab-" + index)
            compare(tab.hint, label)
            compare(tab.text, "")
            verify(tab.symbol.length === 1)
        }
        const sound = demo.sampleData.sound
        const seek = findChild(demo.view,"seekBand")
        const start = seek.music.position
        mouseClick(seek, seek.width * .75, seek.height / 2)
        verify(Math.abs(seek.music.position - seek.music.duration*.75) < 4)
        seek.music.jump(start)
        mouseClick(findChild(demo.view, "musicTab-1"))
        const lyrics = findChild(demo.view, "lyricsPane")
        tryCompare(lyrics, "stateName", "ready")
        compare(lyrics.current, 2)
        verify(!sound.active)
        capture("lyrics")
        seek.music.jump(120)
        compare(lyrics.current, 3)
        seek.music.jump(start)
        mouseClick(findChild(demo.view, "musicTab-2"))
        verify(sound.active)
        const eq = findChild(demo.view, "equalizer")
        verify(eq.available)
        const band = findChild(eq, "gain-0")
        mouseClick(band,band.width/2,band.height/4)
        verify(eq.draft && eq.draft[0] > 0)
        capture("equalizer")
        mouseClick(findChild(eq, "applyEq"))
        verify(sound.effects.bands[0] > 0)
        mouseClick(findChild(demo.view, "musicTab-0"))
        verify(!sound.active)
        mouseClick(findChild(demo.view, "mixShortcut"))
        compare(demo.controls.detail, "Audio")
        verify(sound.active)
        const mixer = findChild(demo.view,"mixer")
        verify(mixer)
        capture("mixer")
        verify(demo.controls.height <= demo.height-32)
        mouseClick(findChild(mixer, "mute-stream-7"))
        verify(sound.streams[0].mute)
        findChild(mixer,"route-7").choose("speakers")
        compare(sound.streams[0].target_name, "speakers")
        mouseClick(findChild(mixer, "mono"))
        verify(sound.effects.mono)
        const balance = findChild(mixer,"balance")
        mouseClick(balance, balance.width*.75, balance.height/2)
        verify(sound.sink.balance > .3)
        demo.controls.back()
        verify(!sound.active)
        compare(sound.streams.length,0)
    }
    function test_privateTextAndStableSearchHeight() {
        demo.requestActivate()
        tryVerify(() => demo.active)
        demo.sampleData.page = "clipboard"
        const picker = findChild(demo.view, "picker")
        const query = findChild(picker, "query")
        const height = picker.height
        keyClick(Qt.Key_S)
        keyClick(Qt.Key_E)
        verify(query.text.length > 0)
        compare(picker.height, height)
        demo.sampleData.page = ""
        tryVerify(() => !findChild(demo.view, "picker"))
        demo.sampleData.page = "clipboard"
        const again = findChild(demo.view, "picker")
        compare(findChild(again, "query").text, "")
        compare(again.height, height)
        demo.sampleData.page = ""
        tryVerify(() => !findChild(demo.view, "picker"))
    }
    function test_music() {
        demo.sampleData.page="clock"
        wait(120)
        mouseClick(findChild(demo.playerCard, "clockMusic"))
        wait(120)
        capture("activity")
        const row=findChild(demo.view,"transport")
        verify(Math.abs(row.x*2 + row.width - row.parent.width) <= 1)
        const shuffle=findChild(row,"shuffle")
        const repeatButton=findChild(row,"repeat")
        mouseClick(shuffle)
        verify(shuffle.selected)
        mouseClick(shuffle)
        verify(!shuffle.selected)
        mouseClick(repeatButton)
        verify(repeatButton.selected)
        mouseClick(repeatButton)
        compare(repeatButton.symbol,"\ue3f8")
        mouseClick(repeatButton)
        verify(!repeatButton.selected)
    }
    function test_surfaceShowcase() {
        demo.requestActivate()
        tryVerify(() => demo.active)
        demo.width = 1920
        demo.height = 1080
        demo.sampleData.page = "control"
        demo.controls.detail = ""
        demo.surfaceCompanion = "clipboard"
        demo.surfaceOsd = true
        wait(360)
        compare(demo.mainView.rect.height,demo.controls.implicitHeight)
        verify(demo.companionView.rect.y >= demo.mainView.rect.y1)
        compare(demo.companionView.rect.y + demo.companionView.rect.height, demo.height)
        const image = grabImage(demo.view)
        const panel = demo.mainView.rect
        const osd = demo.osdView.rect
        // Sample the unoccupied padding, away from labels and the contact marker.
        // El cristal translúcido varía con el fondo; basta comprobar que no hay
        // costuras locales en la zona superior de cada superficie.
        function similar(a, b) {
            return Math.abs(a.r-b.r) <= 0.05 && Math.abs(a.g-b.g) <= 0.05 && Math.abs(a.b-b.b) <= 0.05
        }
        for (const rect of [panel, osd]) {
            const x = Math.round(rect.x) + 14
            const y = Math.round(rect.y) + 14
            verify(similar(image.pixel(x, y), image.pixel(x, y + 26)))
        }
        capture("surface")
        demo.surfaceCompanion = ""
        demo.surfaceOsd = false
        demo.height = 1080
        demo.sampleData.page = "control"
        wait(120)
    }
}
