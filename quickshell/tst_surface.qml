import QtQuick
import QtTest
import "SurfaceMath.js" as SM
import "SurfaceLayout.js" as SL
import "SurfaceViews.js" as SV
import "."

TestCase {
    name: "SurfaceEngine"
    when: windowShown

    ScreenState { id: screenState }
    Component { id: osdComponent; Osd {} }
    SurfaceEngine {
        id: engine
        autoSolve: false
        screenWidth: 1024
        screenHeight: 600
        screenScale: 1
        barVisible: true
        barHeight: 32
        barIslands: [{x: 470, y: 0, width: 84, height: 32}]
    }

    function resetEngine(width, height, scale, islands) {
        engine.autoSolve = false
        engine.screenWidth = width === undefined ? 1024 : width
        engine.screenHeight = height === undefined ? 600 : height
        engine.screenScale = scale === undefined ? 1 : scale
        engine.barVisible = true
        engine.barHeight = 32
        engine.barReserve = 32
        engine.barIslands = islands || [{x: (engine.screenWidth - 84) / 2, y: 0, width: 84, height: 32}]
        engine.sensors = []
        engine.bottomBar = {visible: false}
        engine.views = []
        engine.joinedMap = ({})
        engine.progressMap = ({})
    }

    function coveredByBands(bands, x, y) {
        return bands.some(b => x >= b.x - 1e-6 && x < b.x + b.width - 1e-6
            && y >= b.y - 1e-6 && y < b.y + b.height - 1e-6)
    }

    function test_screenFrame() {
        for (const scale of [1,1.25,1.5,2]) {
            resetEngine(1024,600,scale)
            engine.barVisible = false
            engine.barReserve = 0
            let res = engine.solve()
            compare(res.frame.thickness,0)
            compare(res.frame.corners.length,0)
            compare(res.regionBands.length,0)
            compare(engine.focusTarget(),null)
            engine.views = [{id:"osd",kind:"osd"},{id:"apps",kind:"apps",anchor:"bottom",desiredHeight:120}]
            res = engine.solve()
            compare(res.frame.corners.length,4)
            verify(res.frame.corners.some(c => c.x === 0 && c.y === 192 && c.bottom && c.material === "panel"))
            verify(res.frame.corners.some(c => Math.abs(c.x - 201) < .5 && c.y === 600 && c.right && c.material === "panel"))
            verify(!coveredByBands(res.regionBands,1,300))
            verify(!coveredByBands(res.regionBands,198,598))
            verify(coveredByBands(res.regionBands,512,598))
            engine.progressMap = {osd:0,apps:0}
            res = engine.solve()
            verify(!res.frame.corners.some(c => c.x === 0 && c.y === 192))
        }
        resetEngine(1024,600,1,[{x:0,width:1024,height:32}])
        const res = engine.solve()
        compare(res.frame.corners.length,2)
        verify(res.frame.corners.some(c => c.x === 0 && c.y === 32 && c.material === "ink"))
        verify(!res.frame.corners.some(c => c.y === 0))
    }

    function test_defaultsAndWidths() {
        compare(SL.record({id: "top", kind: "top"}).desiredWidth, 820)
        compare(SL.record({id: "apps", kind: "apps"}).desiredWidth, 622)
        compare(SL.record({id: "history", kind: "history"}).desiredWidth, 1120)
        compare(SL.record({id: "emoji", kind: "emoji"}).desiredWidth, 620)
        compare(SL.record({id: "side", kind: "sidebar"}).desiredWidth, 404)
        compare(SL.record({id: "wide", kind: "sidebar", desiredWidth: 900}).desiredWidth, 428)
        compare(SL.record({id: "narrow", kind: "sidebar", desiredWidth: 200}).desiredWidth, 360)
        const split = SM.splitHistory(1120)
        verify(Math.abs(split.list - 616) < 1e-6)
        verify(Math.abs(split.detail - 504) < 1e-6)
        const res = SL.layoutScreen({
            screen: {width: 1024, height: 600, scale: 1},
            bar: {visible: true, height: 32, islands: []},
            views: [{id: "top", kind: "top", desiredHeight: 300, minHeight: 200}]
        })
        compare(res.views[0].rect.width, 820)
        compare(res.views[0].rect.x, 102)
        compare(res.views[0].rect.y, 32)
        compare(res.views.length, 1)
        compare(res.suspendedIds.length, 0)
    }

    function test_lateralShiftAndPriority() {
        let res = SL.layoutScreen({
            screen: {width: 1024, height: 600, scale: 1},
            bar: {visible: true, height: 32, islands: []},
            views: [
                {id: "top", kind: "top", align: "center", desiredWidth: 600, desiredHeight: 300, minHeight: 200, priority: 1},
                {id: "side", kind: "sidebar", align: "right", desiredWidth: 404, desiredHeight: 400, minHeight: 200, priority: 1}
            ]
        })
        const top = res.views.find(v => v.id === "top")
        const side = res.views.find(v => v.id === "side")
        verify(top && side)
        compare(top.rect.x, 6)
        compare(side.rect.x, 620)
        verify(top.rect.x + top.rect.width <= side.rect.x - 8 + 1e-6)
        compare(res.suspendedIds.length, 0)

        res = SL.layoutScreen({
            screen: {width: 1024, height: 600, scale: 1},
            bar: {visible: true, height: 32, islands: []},
            views: [
                {id: "top", kind: "top", align: "center", desiredWidth: 820, desiredHeight: 300, minHeight: 200, priority: 2},
                {id: "side", kind: "sidebar", align: "right", desiredWidth: 404, desiredHeight: 400, minHeight: 200, priority: 1, model: "sidebar-model"}
            ]
        })
        compare(res.views.length, 1)
        compare(res.views[0].id, "top")
        compare(res.suspendedIds, ["side"])
        compare(res.suspended[0].model, "sidebar-model")

        res = SL.layoutScreen({
            screen: {width: 1024, height: 600, scale: 1},
            bar: {visible: true, height: 32, islands: []},
            views: [
                {id: "top", kind: "top", align: "center", desiredWidth: 820, desiredHeight: 300, minHeight: 200, priority: 1, model: "top-model"},
                {id: "side", kind: "sidebar", align: "right", desiredWidth: 404, desiredHeight: 400, minHeight: 200, priority: 2}
            ]
        })
        compare(res.views.length, 1)
        compare(res.views[0].id, "side")
        compare(res.suspendedIds, ["top"])
        compare(res.suspended[0].model, "top-model")
    }

    function test_verticalRedistributionAndAlternates() {
        let res = SL.layoutScreen({
            screen: {width: 1024, height: 600, scale: 1},
            bar: {visible: true, height: 32, islands: []},
            views: [
                {id: "top", kind: "top", anchor: "top", desiredHeight: 400, minHeight: 300, priority: 1},
                {id: "bottom", kind: "emoji", anchor: "bottom", desiredHeight: 300, minHeight: 200, priority: 2}
            ]
        })
        const top = res.views.find(v => v.id === "top")
        const bottom = res.views.find(v => v.id === "bottom")
        verify(top && bottom)
        compare(top.rect.height, 300)
        verify(Math.abs(bottom.rect.height - 268) < 1e-6)
        compare(top.rect.y, 32)
        compare(bottom.rect.y + bottom.rect.height, 600)
        verify(top.rect.y + top.rect.height <= bottom.rect.y + 1e-6)
        verify(top.resized && bottom.resized)
        compare(res.suspendedIds.length, 0)

        res = SL.layoutScreen({
            screen: {width: 1024, height: 600, scale: 1},
            bar: {visible: true, height: 32, islands: []},
            views: [
                {id: "top", kind: "top", anchor: "top", desiredHeight: 400, minHeight: 350, priority: 1, model: "top"},
                {id: "bottom", kind: "emoji", anchor: "bottom", desiredHeight: 300, minHeight: 250, priority: 2, model: "bottom"}
            ]
        })
        compare(res.views.length, 1)
        compare(res.views[0].id, "bottom")
        compare(res.suspendedIds, ["top"])
        compare(res.suspended[0].model, "top")
    }

    function test_contactHysteresis() {
        verify(SM.stepContact(false, 5, 32, true))
        verify(SM.stepContact(false, 6, 32, true))
        verify(!SM.stepContact(false, 6.01, 32, true))
        verify(!SM.stepContact(false, 0, 31, true))
        verify(SM.stepContact(false, 0, 32, true))
        verify(SM.stepContact(true, 10, 32, true))
        verify(SM.stepContact(true, 14, 32, true))
        verify(!SM.stepContact(true, 14.01, 32, true))
        verify(!SM.stepContact(true, 15, 32, true))
        verify(!SM.stepContact(true, 0, 32, false))

        resetEngine()
        engine.views = [{id: "panel", kind: "clock", align: "center", desiredWidth: 490, desiredHeight: 322, minHeight: 200, priority: 1}]
        engine.progressMap = {panel: 0}
        let res = engine.solve()
        let view = res.views[0]
        verify(!view.joined)
        compare(res.contacts.length, 0)
        compare(view.gap, 24)
        verify(view.rect.y > 32)

        engine.progressMap = {panel: 0.8}
        res = engine.solve()
        view = res.views[0]
        verify(view.joined)
        verify(view.gap <= 6)
        compare(view.rect.y, 32)
        compare(res.contacts.length, 1)
        compare(res.contacts[0].width, 84)
        compare(res.contacts[0].y, 32)
        compare(view.shoulders.length, 2)
        verify(view.shoulders.every(s => s.radius <= 12))

        engine.progressMap = {panel: 0.5}
        res = engine.solve()
        view = res.views[0]
        verify(view.joined)
        verify(view.gap > 6 && view.gap <= 14)

        engine.progressMap = {panel: 0.3}
        res = engine.solve()
        view = res.views[0]
        verify(!view.joined)
        verify(view.gap > 14)
        verify(view.rect.y > 32)

        resetEngine(1024, 600, 1, [{x: 496, y: 0, width: 31, height: 32}])
        engine.views = [{id: "panel", kind: "clock", align: "center", desiredWidth: 490, desiredHeight: 322, minHeight: 200, priority: 1}]
        engine.progressMap = {panel: 1}
        res = engine.solve()
        verify(!res.views[0].joined)
        compare(res.contacts.length, 0)
        compare(res.views[0].overlap, 31)

        resetEngine(1024, 600, 1, [{x: 496, y: 0, width: 32, height: 32}])
        engine.views = [{id: "panel", kind: "clock", align: "center", desiredWidth: 490, desiredHeight: 322, minHeight: 200, priority: 1}]
        engine.progressMap = {panel: 1}
        res = engine.solve()
        verify(res.views[0].joined)
        compare(res.contacts[0].width, 32)
        compare(res.views[0].overlap, 32)
    }

    function test_contourAndShoulders() {
        const island = {x: 100, y: 0, width: 84, height: 32}
        const panel = {x: 0, y: 32, width: 490, height: 322}
        const shape = SM.contour([island, panel])
        compare(shape.componentCount, 1)
        verify(Math.abs(shape.perimeter - 1688) < 1e-6)
        verify(shape.loops.length >= 1)
        for (const loop of shape.loops) {
            verify(loop.length >= 4)
            verify(Math.abs(loop[0].x - loop[loop.length - 1].x) < 1e-6
                && Math.abs(loop[0].y - loop[loop.length - 1].y) < 1e-6)
        }
        const seam = shape.segments.filter(s => Math.abs(s.y0 - 32) < 1e-6 && Math.abs(s.y1 - 32) < 1e-6)
        for (const seg of seam) {
            verify(!(seg.x0 < 120 && seg.x1 > 150))
        }
        const shoulders = SM.shouldersForJoin(island, panel, 32, 12)
        compare(shoulders.length, 2)
        for (const shoulder of shoulders) {
            verify(shoulder.radius <= 12)
            verify(shoulder.radius <= Math.min(island.height / 2, 50) + 1e-6)
            compare(shoulder.quadrant.indexOf("top"), 0)
        }
        verify(SM.containsPoint([island, panel], shoulders, 99, 31))
        verify(!SM.containsPoint([island, panel], shoulders, 88, 20))

        const equal = SM.shouldersForJoin({x: 0, y: 0, width: 490, height: 32}, panel, 32, 12)
        compare(equal.length, 0)

        const inverted = SM.shouldersForJoin(
            {x: 0, y: 0, width: 500, height: 32},
            {x: 100, y: 32, width: 300, height: 200}, 32, 12)
        compare(inverted.length, 2)
        verify(inverted.every(s => s.quadrant.indexOf("bottom") === 0 && s.radius <= 12))
        verify(SM.containsPoint(
            [{x: 0, y: 0, width: 500, height: 32}, {x: 100, y: 32, width: 300, height: 200}],
            inverted, 99, 33))

        const disjoint = SM.contour([{x: 0, y: 0, width: 20, height: 20}, {x: 60, y: 0, width: 20, height: 20}])
        compare(disjoint.componentCount, 2)
    }

    function test_contourBoundsAndRegions() {
        const rects = [{x: 0, y: 0, width: 100, height: 100}]
        resetEngine(1024,600,1,[{x:0,width:100,height:32}])
        const bounds = engine.solve().bounds
        compare(bounds.bottom,32)
        compare(bounds.right,100)
        const bands = SM.inputBands(rects, [], 1)
        verify(!coveredByBands(bands, 101, 101))
        verify(coveredByBands(bands, 50, 50))

        const gapBands = SM.inputBands(
            [{x: 0, y: 0, width: 20, height: 20}, {x: 60, y: 0, width: 20, height: 20}], [], 1)
        verify(!coveredByBands(gapBands, 40, 10))
        verify(coveredByBands(gapBands, 10, 10))
        verify(coveredByBands(gapBands, 70, 10))
    }

    function test_scalesAndMonitorRemoval() {
        const scales = [1, 1.25, 1.5, 2]
        for (const scale of scales) {
            resetEngine(1024, 600, scale)
            engine.views = [{id: "panel", kind: "clock", align: "center", desiredWidth: 490, desiredHeight: 322, minHeight: 200, priority: 1}]
            engine.progressMap = {panel: 1}
            const res = engine.solve()
            const view = res.views[0]
            verify(view.joined)
            verify(Math.abs(res.bar.edge * scale - Math.round(res.bar.edge * scale)) < 1e-6)
            verify(Math.abs(view.rect.y * scale - res.bar.edge * scale) < 1e-6)
            verify(res.regionPhysical.every(b => Number.isInteger(b.x) && Number.isInteger(b.y)
                && Number.isInteger(b.width) && Number.isInteger(b.height)))
            verify(res.regionBands.length <= 48)
            for (const band of res.regionBands) {
                const cx = band.x + band.width / 2
                const cy = band.y + band.height / 2
                verify(SM.containsPoint(res.views.map(v => v.rect).concat(res.bar.islands), res.shoulders, cx, cy))
            }
            const shapeRects = res.bar.islands.concat(res.views.map(v => v.rect))
            verify(!SM.containsPoint(shapeRects, res.shoulders, view.rect.x + view.rect.width + 1, view.rect.y + view.rect.height + 1))
            verify(!coveredByBands(res.regionBands, view.rect.x + view.rect.width + 1, view.rect.y + view.rect.height + 1))
        }

        resetEngine(1920, 1080, 1)
        engine.views = [{id: "panel", kind: "top", align: "center", desiredWidth: 1000, desiredHeight: 700, minHeight: 300, priority: 1}]
        engine.progressMap = {panel: 0.5}
        let res = engine.solve()
        verify(res.views[0].rect.width <= 1920 && res.views[0].rect.height <= 1048)
        engine.screenWidth = 800
        engine.screenHeight = 480
        res = engine.solve()
        const view = res.views[0]
        verify(view.rect.width <= 800 + 1e-6)
        verify(view.rect.height <= 448 + 1e-6)
        verify(view.rect.x >= -1e-6 && view.rect.x + view.rect.width <= 800 + 1e-6)
        verify(view.rect.y >= 32 - 1e-6)
        compare(view.progress, 0.5)
    }

    function test_inputAndZeroClicksInGap() {
        resetEngine()
        engine.views = [{id: "osd", kind: "top", align: "center", desiredWidth: 400, desiredHeight: 120, minHeight: 80, priority: 1, input: false}]
        engine.progressMap = {osd: 1}
        let res = engine.solve()
        verify(!coveredByBands(res.regionBands, 512, 80))
        verify(res.regionBands.every(b => b.y + b.height <= 32 + 1e-6))
        verify(res.bounds.bottom >= 152)
        verify(res.shape.componentCount >= 1)

        resetEngine()
        engine.views = [{id: "panel", kind: "clock", align: "center", desiredWidth: 490, desiredHeight: 322, minHeight: 200, priority: 1}]
        engine.progressMap = {panel: 0.8}
        res = engine.solve()
        verify(res.views[0].joined)
        verify(coveredByBands(res.regionBands, 512, 31))
        verify(coveredByBands(res.regionBands, 512, 33))
        engine.progressMap = {panel: 0.3}
        res = engine.solve()
        verify(!res.views[0].joined)
        const shapeRects = res.bar.islands.concat(res.views.map(v => v.rect))
        verify(!SM.containsPoint(shapeRects, res.shoulders, 512, 40))
        verify(!coveredByBands(res.regionBands, 512, 40))
        verify(!coveredByBands(res.regionBands, 512, 33))
        verify(coveredByBands(res.regionBands, 512, 31))
    }

    function test_motionAndTwoPanels() {
        let spec = SM.motionSpec(true, 0.4, false)
        compare(spec.duration, 240)
        compare(spec.from, 0.4)
        compare(spec.to, 1)
        spec = SM.motionSpec(false, 0.6, false)
        compare(spec.duration, 167)
        compare(spec.from, 0.6)
        compare(spec.to, 0)
        spec = SM.motionSpec(true, 0.2, true)
        compare(spec.duration, 0)
        compare(spec.to, 1)
        compare(spec.from, 1)
        const snapped = SM.snapSeam(32, 37, 1.25)
        verify(snapped.aligned)
        compare(snapped.barEdge, snapped.panelEdge)

        resetEngine()
        engine.barVisible = false
        engine.barReserve = 32
        engine.views = [{id: "panel", kind: "clock", align: "center", desiredWidth: 490, desiredHeight: 322, minHeight: 200, priority: 1}]
        engine.progressMap = {panel: 1}
        const hidden = engine.solve()
        verify(!hidden.views[0].joined)
        compare(hidden.views[0].rect.y, 32)
        verify(hidden.regionBands.every(b => b.x >= hidden.views[0].rect.x - 1e-6
            && b.y >= 32 - 1e-6))

        resetEngine(1024, 600, 1)
        engine.views = [
            {id: "top", kind: "top", align: "center", desiredWidth: 820, desiredHeight: 400, minHeight: 250, priority: 1},
            {id: "bottom", kind: "emoji", anchor: "bottom", align: "center", desiredWidth: 620, desiredHeight: 300, minHeight: 200, priority: 2}
        ]
        engine.progressMap = {top: 1, bottom: 1}
        const res = engine.solve()
        const top = res.views.find(v => v.id === "top")
        const bottom = res.views.find(v => v.id === "bottom")
        verify(top && bottom)
        verify(top.joined)
        verify(top.rect.y + top.rect.height <= bottom.rect.y + 1e-6)
        verify(top.rect.height >= 250)
        verify(bottom.rect.height >= 200)
        verify(Math.abs(bottom.rect.y + bottom.rect.height - 600) < 1e-6)
        compare(res.suspendedIds.length, 0)
        verify(res.regionBands.length <= 48)
    }

    function test_viewPairs() {
        let r = SV.togglePair("", "", "clipboard")
        compare(r.page, "clipboard")
        compare(r.companion, "")
        r = SV.togglePair(r.page, r.companion, "control")
        compare(r.page, "control")
        compare(r.companion, "clipboard")
        r = SV.togglePair(r.page, r.companion, "alerts")
        compare(r.page, "alerts")
        compare(r.companion, "clipboard")
        r = SV.togglePair(r.page, r.companion, "launcher")
        compare(r.page, "alerts")
        compare(r.companion, "launcher")
        compare(SV.focusPage(r.page, r.companion), "launcher")
        r = SV.closePair(r.page, r.companion, "alerts")
        compare(r.page, "launcher")
        compare(r.companion, "")
        r = SV.togglePair("", "", "overview")
        compare(r.page, "overview")
        r = SV.togglePair(r.page, r.companion, "clipboard")
        compare(r.page, "clipboard")
        compare(r.companion, "")
        compare(SV.activePages("control", "control"), ["control"])
    }

    function test_multipanelState() {
        screenState.closeAll()
        verify(screenState.toggle("clipboard"))
        compare(screenState.page, "clipboard")
        compare(screenState.companion, "")
        compare(screenState.list(), "bar\nclipboard")
        verify(screenState.toggle("control"))
        compare(screenState.page, "control")
        compare(screenState.companion, "clipboard")
        compare(screenState.activePages.length, 2)
        compare(screenState.focusPage, "clipboard")
        compare(screenState.mainPage, "control")
        compare(screenState.bottomPage, "clipboard")
        verify(screenState.isOpen("control") && screenState.isOpen("clipboard"))
        verify(screenState.interactive)
        verify(screenState.toggle("alerts"))
        compare(screenState.page, "alerts")
        compare(screenState.companion, "clipboard")
        screenState.closePage("clipboard")
        compare(screenState.page, "alerts")
        compare(screenState.companion, "")
        verify(!screenState.isOpen("clipboard"))
        verify(screenState.toggle("clipboard"))
        verify(screenState.toggle("clock"))
        compare(screenState.page, "clock")
        compare(screenState.companion, "clipboard")
        screenState.closePage("clock")
        compare(screenState.page, "clipboard")
        compare(screenState.companion, "")
        verify(screenState.toggle("launcher"))
        compare(screenState.page, "launcher")
        compare(screenState.bottomPage, "launcher")
        verify(screenState.toggle("control"))
        compare(screenState.page, "control")
        compare(screenState.companion, "launcher")
        compare(screenState.focusPage, "launcher")
        screenState.closeAll()
        verify(screenState.toggle("clipboard"))
        verify(screenState.toggle("overview"))
        compare(screenState.page, "overview")
        compare(screenState.companion, "")
        verify(screenState.isOpen("overview") && !screenState.isOpen("clipboard"))
        screenState.closeAll()
        verify(screenState.toggle("control"))
        verify(screenState.toggle("osd"))
        verify(screenState.isOpen("osd"))
        screenState.fullscreen = true
        compare(screenState.page, "")
        verify(screenState.toggle("gamebar"))
        verify(screenState.toggle("osd"))
        verify(screenState.isOpen("osd"))
        screenState.fullscreen = false
        screenState.closeAll()
        verify(!screenState.isOpen("osd"))
    }

    function test_engineMultipanelAndFocus() {
        resetEngine(1920, 1080, 1)
        engine.views = [
            {id: "main", kind: "sidebar", align: "right", desiredWidth: 404, desiredHeight: 360,
                minHeight: 200, priority: 1, focus: "panel", model: "control"},
            {id: "bottom", kind: "emoji", anchor: "bottom", align: "center", desiredWidth: 620,
                desiredHeight: 300, minHeight: 200, priority: 2, focus: "search", model: "emoji"}
        ]
        engine.progressMap = {main: 1, bottom: 1}
        let res = engine.solve()
        compare(res.views.length, 2)
        compare(res.suspendedIds.length, 0)
        const main = res.views.find(v => v.id === "main")
        const bottom = res.views.find(v => v.id === "bottom")
        verify(main && bottom)
        verify(main.rect.y + main.rect.height <= bottom.rect.y + 1e-6)
        compare(engine.focusTarget(), "search")
        compare(engine.focusView().id, "bottom")
        verify(res.regionBands.length <= 48)

        resetEngine(1024, 600, 1)
        engine.views = [
            {id: "main", kind: "sidebar", align: "right", desiredWidth: 404, desiredHeight: 360,
                minHeight: 200, priority: 1, focus: "panel", model: "control"},
            {id: "bottom", kind: "emoji", anchor: "bottom", align: "center", desiredWidth: 620,
                desiredHeight: 300, minHeight: 200, priority: 2, focus: "search", model: "emoji"}
        ]
        engine.progressMap = {main: 1, bottom: 1}
        res = engine.solve()
        compare(res.views.length, 2)
        compare(res.suspendedIds.length, 0)
        verify(res.views.find(v => v.id === "main").rect.height < 360)
        verify(res.views.find(v => v.id === "main").rect.y
            + res.views.find(v => v.id === "main").rect.height
            <= res.views.find(v => v.id === "bottom").rect.y + 1e-6)
        compare(engine.focusTarget(), "search")

        resetEngine(1024, 600, 1)
        engine.views = [
            {id: "main", kind: "sidebar", align: "right", desiredWidth: 404, desiredHeight: 360,
                minHeight: 350, priority: 1, focus: "panel", model: "control"},
            {id: "bottom", kind: "emoji", anchor: "bottom", align: "center", desiredWidth: 620,
                desiredHeight: 300, minHeight: 250, priority: 2, focus: "search", model: "emoji"}
        ]
        engine.progressMap = {main: 1, bottom: 1}
        res = engine.solve()
        compare(res.views.length, 1)
        compare(res.views[0].id, "bottom")
        compare(res.suspendedIds, ["main"])
        compare(res.suspended[0].model, "control")
        compare(engine.focusTarget(), "search")
    }

    function test_declaredSensorsAndInputlessOsd() {
        resetEngine()
        engine.barVisible = false
        engine.barReserve = 32
        engine.views = []
        engine.sensors = [
            {x: 100, y: 0, width: 200, height: 8},
            {x: -10, y: 598, width: 500, height: 5}
        ]
        let res = engine.solve()
        compare(res.sensors.length, 2)
        compare(res.sensors[0].height, 2)
        compare(res.sensors[1].height, 2)
        compare(res.sensors[1].x, 0)
        verify(coveredByBands(res.regionBands, 150, 1))
        verify(!coveredByBands(res.regionBands, 150, 3))
        verify(!coveredByBands(res.regionBands, 50, 1))
        compare(res.shape.bands.length, 0)

        resetEngine()
        engine.barVisible = false
        engine.barReserve = 0
        engine.views = [{id: "osd", kind: "osd", input: true, focus: "panel"}]
        engine.progressMap = {osd: 1}
        res = engine.solve()
        compare(res.views.length, 1)
        compare(res.regionBands.length, 0)
        const view = res.views[0]
        compare(view.inputZone, null)
        compare(engine.focusTarget(), null)
        compare(view.rect.x, 0)
        compare(view.rect.width, 56)
        compare(view.rect.height, 216)
        compare(view.rect.y + view.rect.height / 2, engine.screenHeight / 2)
        verify(!view.joined)
        verify(res.shape.componentCount >= 1)

        engine.screenHeight = 900
        engine.screenScale = 1.25
        engine.progressMap = {osd: 0.5}
        res = engine.solve()
        compare(res.views[0].rect.x, -view.rect.width / 2)
        compare(res.views[0].rect.y + view.rect.height / 2, 450)
    }

    function test_osdDoesNotMovePanels() {
        resetEngine()
        const panel = {id: "panel", kind: "overview", desiredWidth: 960,
            desiredHeight: 400, minHeight: 360, focus: "panel"}
        engine.views = [panel]
        const baseline = engine.solve()
        engine.views = [panel, {id: "osd", kind: "osd"}]
        let res = engine.solve()
        compare(res.suspendedIds, ["osd"])
        compare(engine.view("panel").rect, baseline.views[0].rect)
        compare(res.regionBands, baseline.regionBands)
        compare(engine.focusTarget(), "panel")

        engine.screenWidth = 1440
        res = engine.solve()
        compare(res.suspendedIds.length, 0)
        compare(engine.view("osd").rect.x, 0)
        compare(engine.focusTarget(), "panel")
    }

    function test_osdValues() {
        const osd = createTemporaryObject(osdComponent, null,
            {width:56, height:216, metric: "volume", volume: 68, brightness: 54, muted: false})
        verify(osd)
        const track = findChild(osd,"osdTrack")
        const fill = findChild(osd,"osdFill")
        tryVerify(() => track.height > track.width)
        compare(fill.y + fill.height,track.height)
        compare(fill.width,track.width)
        compare(osd.display, "68%")
        compare(osd.glyph, "\ue44a")
        verify(Math.abs(osd.fraction - .68) < 1e-6)
        osd.muted = true
        compare(osd.display, "0%")
        compare(osd.glyph, "\ue45a")
        compare(osd.fraction, 0)
        osd.muted = false
        osd.volume = 34
        compare(osd.glyph, "\ue44c")
        osd.volume = 125
        compare(osd.display, "125%")
        compare(osd.fraction, 1)
        osd.volume = -1
        compare(osd.display, "—")
        compare(osd.fraction, 0)
        osd.metric = "brightness"
        osd.muted = true
        compare(osd.display, "54%")
        compare(osd.label, "Brillo")
        compare(osd.glyph, "\ue472")
        osd.brightness = 24
        compare(osd.glyph, "\ue474")
        osd.brightness = -1
        compare(osd.display, "—")
    }
}
