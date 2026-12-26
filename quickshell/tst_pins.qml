import QtQuick
import QtTest
import "."
import "PinOrder.js" as Pins

Item {
    width: 590
    height: 350

    Component {
        id: editorComponent
        PinEditor { anchors.fill: parent }
    }

    TestCase {
        id: tests
        name: "PinEditor"
        when: windowShown

        property var editor
        property var original
        property var entries: [{id: "a.desktop", name: "A", icon: ""},
            {id: "b.desktop", name: "B", icon: ""}]

        SignalSpy { id: applied; target: tests.editor; signalName: "apply" }
        SignalSpy { id: cancelled; target: tests.editor; signalName: "cancel" }

        function init() {
            original = [
                Pins.app("a.desktop"),
                {type: "folder", name: "Trabajo", apps: ["missing.desktop"]},
                Pins.app("b.desktop")
            ]
            editor = createTemporaryObject(editorComponent, tests.parent, {entries, order: original})
            verify(editor)
            editor.forceActiveFocus()
            applied.clear()
            cancelled.clear()
        }

        function test_keyboardDraftAndUndo() {
            const list = findChild(editor, "pinList")
            list.forceActiveFocus()
            keyClick(Qt.Key_Down, Qt.ControlModifier)
            compare(editor.draft[1].id, "a.desktop")
            keyClick(Qt.Key_Delete)
            compare(editor.draft.length, 2)
            keyClick(Qt.Key_Z, Qt.ControlModifier)
            compare(editor.draft[1].id, "a.desktop")
            compare(original[0].id, "a.desktop")
            keyClick(Qt.Key_Escape)
            compare(cancelled.count, 1)
            compare(applied.count, 0)
            compare(editor.draft, original)
        }

        function test_moveAndDissolvePreserveUnavailableApps() {
            editor.select(2)
            editor.moveSource = 2
            editor.select(1)
            editor.activate()
            compare(editor.draft[1].apps, ["missing.desktop", "b.desktop"])
            compare(original[1].apps, ["missing.desktop"])
            editor.activate()
            compare(editor.folder, 1)
            editor.select(1)
            editor.record(Pins.moveOut(editor.draft, editor.folder, editor.selected), -1, 2)
            compare(editor.draft[2].id, "b.desktop")
            const disbanded = Pins.dissolveFolder(editor.draft, 1)
            compare(disbanded.map(pin => pin.id), ["a.desktop", "missing.desktop", "b.desktop"])
        }

        function test_removingLastAppDropsTheFolder() {
            const order = [{type: "app", id: "a.desktop"}, {type: "folder", name: "C", apps: ["b.desktop"]}]
            compare(Pins.remove(order, 1, 0).length, 1)
            const out = Pins.moveOut(order, 1, 0)
            compare(out.map(pin => pin.id), ["a.desktop", "b.desktop"])
            editor.draft = Pins.copy(order)
            editor.folder = 1
            editor.select(0)
            editor.remove()
            compare(editor.folder, -1)
            compare(editor.draft.length, 1)
            editor.undo()
            compare(editor.folder, 1)
            compare(editor.draft[1].apps, ["b.desktop"])
        }

        function test_dragReorderAndApply() {
            const handle = findChild(editor, "pinDragHandle0")
            verify(handle)
            mouseDrag(handle, handle.width / 2, handle.height / 2, 0, 46)
            compare(editor.draft[1].id, "a.desktop")
            mouseClick(findChild(editor, "pinApply"))
            compare(applied.count, 1)
            compare(applied.signalArguments[0][0][1].id, "a.desktop")
            compare(original[0].id, "a.desktop")
        }

        function test_dragIntoFolderAfterPause() {
            const handle = findChild(editor, "pinDragHandle0")
            verify(handle)
            const x = handle.width / 2
            const y = handle.height / 2
            mousePress(handle, x, y)
            mouseMove(handle, x, y + 17)
            mouseMove(handle, x, y + 35)
            wait(530)
            mouseRelease(handle, x, y + 35)
            compare(editor.draft[0], {type: "folder", name: "Trabajo", apps: ["missing.desktop", "a.desktop"]})
        }

        function test_nameAndEscape() {
            editor.startNaming(0, false, 2)
            const nameField = findChild(editor, "pinFolderName")
            nameField.text = "   "
            keyClick(Qt.Key_Return)
            verify(editor.naming)
            nameField.text = "  Personal  "
            keyClick(Qt.Key_Return)
            compare(editor.draft[0], {type: "folder", name: "Personal", apps: ["b.desktop", "a.desktop"]})
            editor.startNaming(0, true)
            nameField.text = "Casa"
            keyClick(Qt.Key_Return)
            compare(editor.draft[0].name, "Casa")
            editor.activate()
            compare(editor.folder, 0)
            keyClick(Qt.Key_Escape)
            compare(editor.folder, -1)
            compare(cancelled.count, 0)
        }
    }
}
