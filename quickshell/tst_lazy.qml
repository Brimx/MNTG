import QtQuick
import QtTest
import "."

// Carga diferida: cada página crea solo lo suyo y las miniaturas conservan su delegado.
TestCase {
    name: "Lazy"
    when: windowShown
    Preview { id: demo }

    Component {
        id: panelComponent
        Panels {
            isolatedPage: true; soundOwner: false
            session: demo.sampleData; dataSource: demo.sampleData
            music: demo.music; notifications: demo.noticeSource
        }
    }
    Component {
        id: slotComponent
        SurfaceSlot {
            slotId: "main"
            session: demo.sampleData; dataSource: demo.sampleData
            music: demo.music; notifications: demo.noticeSource
            requestedPage: ""; activeScreen: true
            viewData: ({rect: {x: 0, y: 32, width: 680, height: 420}})
        }
    }

    function parts(panels) {
        return [!!panels.controls, !!panels.playerCard, !!panels.launcher, !!findChild(panels, "quietNotices")]
    }
    function test_pageCreatesOnlyItsOwn_data() {
        return [
            {tag: "toast", expected: [false, false, false, true]},
            {tag: "control", expected: [true, false, false, false]},
            {tag: "clock", expected: [false, true, false, false]},
            {tag: "launcher", expected: [false, false, true, false]}
        ]
    }
    function test_pageCreatesOnlyItsOwn(row) {
        demo.sampleData.page = ""
        const panels = createTemporaryObject(panelComponent, demo.view, {forcedPage: row.tag})
        compare(parts(panels), row.expected)
    }
    function test_coldMixer() {
        const slot = createTemporaryObject(slotComponent, demo.view)
        demo.sampleData.page = "clock"
        slot.requestedPage = Qt.binding(() => demo.sampleData.page)
        const panels = slot.panels
        compare(panels.controls, null)
        panels.playerCard.openMixer()
        compare(demo.sampleData.page, "control")
        compare(panels.controls.detail, "Audio")
        tryVerify(() => !panels.playerCard)
        demo.sampleData.page = ""
    }
    function test_coldProjectAndSession() {
        for (const detail of ["Proyectar", "Sesión"]) {
            demo.sampleData.page = ""
            tryVerify(() => !demo.controls)
            demo.sampleData.openControl(detail)
            tryCompare(demo.controls, "detail", detail)
        }
        demo.sampleData.page = ""
        tryVerify(() => !demo.controls)
        demo.sampleData.page = "control"
        demo.controls.openProject()
        compare(demo.controls.detail, "Proyectar")
        demo.sampleData.page = ""
    }
    function test_closingKeepsContent() {
        const slot = createTemporaryObject(slotComponent, demo.view)
        for (const page of ["control", "clock"]) {
            slot.requestedPage = page
            tryCompare(slot, "progress", 1)
            slot.requestedPage = ""
            verify(slot.closing)
            const panels = slot.panels
            verify(page === "control" ? panels.controls : panels.playerCard)
            tryCompare(slot, "currentPage", "")
            tryVerify(() => !panels.controls && !panels.playerCard)
        }
    }
    function test_thumbnailsKeepTheirDelegate() {
        demo.overviewSource.reset()
        demo.sampleData.page = "overview"
        const view = findChild(demo.view, "overview")
        const tile = () => findChild(view, "space-1")
        const win = id => findChild(view, "win-" + id)
        tryVerify(() => !!win(1))
        const space = tile(), zed = win(1), foot = win(2), firefox = win(3)
        const list = () => demo.overviewSource.windows
        demo.overviewSource.windows = list().map(w => Object.assign({}, w, w.id === 3 ? {active: true} : {}))
        compare(win(1), zed)
        compare(win(3), firefox)
        compare(firefox.entry.active, true)
        demo.overviewSource.windows = list().map(w => w.id === 2 ? Object.assign({}, w, {space: 7}) : w)
        compare(tile(), space)
        compare(win(1), zed)
        compare(win(3), firefox)
        verify(win(2) !== foot)
        compare(win(2).entry.space, 7)
        // Un cambio de orden de apilado reordena sin recrear.
        const five = win(5), six = win(6)
        const stacked = () => Array.from(five.parent.children).filter(c => c === five || c === six)
        compare(stacked(), [five, six])
        demo.overviewSource.windows = list().slice().reverse()
        compare(win(1), zed)
        compare(stacked(), [six, five])
        demo.overviewSource.windows = list().filter(w => w.id !== 1)
        tryVerify(() => !win(1))
        demo.sampleData.page = ""
    }
}
