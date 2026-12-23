import QtQuick
import QtTest
import "."

TestCase {
    id: test
    name: "SystemTray"
    when: windowShown && preview.visible

    Preview { id: preview }

    function init() {
        preview.currentPage = ""
        preview.sampleData.drawers.locked = false
    }

    function test_empty() {
        const backend = preview.sampleData.tray
        const saved = backend.items
        backend.items = []
        tryVerify(() => !findChild(preview.view, "trayToggle").visible)
        backend.items = saved
        tryVerify(() => findChild(preview.view, "trayToggle").visible)
    }

    function test_interactions() {
        const toggle = findChild(preview.view, "trayToggle")
        const first = findChild(preview.view, "trayItem0")
        const second = findChild(preview.view, "trayItem1")
        const last = findChild(preview.view, "trayItem2")
        const backend = preview.sampleData.tray

        verify(toggle.visible)
        verify(!first.visible)
        mouseClick(toggle)
        tryVerify(() => first.visible)
        tryVerify(() => first.mapToItem(preview.view, 0, 0).x > toggle.mapToItem(preview.view, 0, 0).x)
        wait(220)
        mouseClick(first)
        compare(backend.lastAction, first.hint)
        mouseWheel(first, first.width / 2, first.height / 2, 0, 120)
        compare(backend.lastScroll, 120)
        compare(backend.horizontal, false)
        mouseWheel(first, first.width / 2, first.height / 2, -120, 0)
        compare(backend.lastScroll, -120)
        compare(backend.horizontal, true)
        mouseClick(last, last.width / 2, last.height / 2, Qt.RightButton)
        compare(backend.lastAction, "Steam:secondary")

        mouseClick(second)
        const menu = findChild(second, "trayDemoMenu")
        tryVerify(() => menu.opened)
        compare(menu.count, 2)
        mouseClick(menu.itemAt(0))
        compare(backend.lastAction, "Abrir KeePassXC")

        mouseClick(second, second.width / 2, second.height / 2, Qt.RightButton)
        tryVerify(() => menu.opened)
        mouseMove(preview.view, 600, 300)
        wait(200)
        grabImage(preview.view).save("tray.png")

        preview.sampleData.drawers.locked = true
        tryVerify(() => !menu.visible)
        verify(!toggle.visible)
        preview.sampleData.drawers.locked = false
        verify(toggle.visible)
        tryVerify(() => !first.visible)
    }
}
