pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "."
import "PinOrder.js" as Pins

FocusScope {
    id: editor
    implicitWidth: 590
    implicitHeight: 350
    focus: true

    required property var entries
    required property var order
    property var iconSource: icon => icon && (/^(\/|file:|image:|qrc:)/).test(icon) ? icon : ""
    signal apply(var updated)
    signal cancel()

    property var draft: []
    property var history: []
    property int folder: -1
    property int selected: 0
    property int moveSource: -1
    property int nameIndex: -1
    property int mergeSource: -1
    property bool renaming: false
    property bool initialized: false
    readonly property bool naming: nameIndex >= 0
    readonly property bool choosingFolder: moveSource >= 0
    readonly property var visiblePins: folder < 0 ? draft : draft[folder].apps.map(Pins.app)
    readonly property var current: visiblePins[selected] ?? null
    readonly property bool canChooseFolder: folder < 0 && current?.type === "app"
        && draft.some(pin => pin.type === "folder")
    readonly property var catalog: {
        const lookup = Object.create(null)
        for (const entry of entries)
            lookup[entry.id] = entry
        return lookup
    }
    component PinDragProxy: Item {
        required property int pinIndex
    }

    Component.onCompleted: {
        reset()
        initialized = true
    }
    onOrderChanged: if (initialized && !history.length && !naming && !choosingFolder) reset()
    Keys.onEscapePressed: back()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Z && event.modifiers === Qt.ControlModifier && !naming && !choosingFolder) {
            undo()
            event.accepted = true
        }
    }

    function reset() {
        folder = -1
        draft = Pins.copy(order)
        select(0)
    }

    function discard() {
        nameIndex = -1
        moveSource = -1
        history = []
        reset()
        cancel()
    }

    function select(index) {
        selected = Math.max(0, Math.min(visiblePins.length - 1, index))
        list.positionViewAtIndex(selected, ListView.Contain)
    }

    function record(next, nextFolder, nextIndex) {
        history = history.concat([{ order: draft, folder, selected }])
        setView(next, nextFolder, nextIndex)
    }

    function setView(next, nextFolder, nextIndex) {
        folder = -1
        draft = next
        folder = nextFolder
        select(nextIndex)
        list.forceActiveFocus()
    }

    function undo() {
        if (!history.length)
            return
        const previous = history[history.length - 1]
        history = history.slice(0, -1)
        setView(previous.order, previous.folder, previous.selected)
    }

    function back() {
        if (naming) {
            nameIndex = -1
        } else if (choosingFolder) {
            const previous = moveSource
            moveSource = -1
            select(previous)
        } else if (folder >= 0) {
            const previous = folder
            folder = -1
            select(previous)
        } else {
            discard()
            return
        }
        list.forceActiveFocus()
    }

    function activate() {
        if (choosingFolder) {
            if (current?.type !== "folder")
                return
            const source = moveSource
            const target = selected
            moveSource = -1
            select(source)
            record(Pins.moveInto(draft, source, target), -1, target - (source < target ? 1 : 0))
        } else if (current?.type === "folder") {
            folder = selected
            select(0)
        }
    }

    function reorder(from, to) {
        if (from === to || to < 0 || to >= visiblePins.length)
            return
        record(Pins.move(draft, folder, from, to), folder, to)
    }

    function remove() {
        if (current?.type !== "app")
            return
        const next = Pins.remove(draft, folder, selected)
        if (folder >= 0 && next.length < draft.length)
            record(next, -1, folder)
        else
            record(next, folder, selected)
    }

    function startNaming(index, rename, source = -1) {
        renaming = rename
        mergeSource = source
        nameIndex = index
        nameInput.text = rename ? draft[index].name : ""
        nameInput.forceActiveFocus()
        nameInput.selectAll()
    }

    function saveName() {
        const name = nameInput.text.trim()
        if (!name)
            return
        const index = nameIndex
        nameIndex = -1
        const next = renaming ? Pins.renameFolder(draft, index, name)
            : Pins.createFolder(draft, index, name, mergeSource)
        record(next, -1, index - (mergeSource >= 0 && mergeSource < index ? 1 : 0))
    }

    InkSurface {
        anchors.fill: parent
        baseColor: Ink.panel
        border.color: Ink.line
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            Tap {
                visible: editor.folder >= 0 || editor.choosingFolder
                compact: true
                text: qsTr("Volver")
                onClicked: editor.back()
            }
            LabelText {
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                font.family: Ink.bold.name
                font.pixelSize: 20
                text: editor.choosingFolder ? qsTr("Elige una carpeta") :
                    editor.folder >= 0 ? editor.draft[editor.folder].name : qsTr("Organizar fijados")
            }
        }

        ListView {
            id: list
            objectName: "pinList"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            focus: true
            activeFocusOnTab: true
            keyNavigationEnabled: false
            boundsBehavior: Flickable.StopAtBounds
            model: editor.visiblePins
            ScrollBar.vertical: ScrollBar {}
            Keys.onUpPressed: event => {
                if (event.modifiers === Qt.ControlModifier && !editor.naming && !editor.choosingFolder)
                    editor.reorder(editor.selected, editor.selected - 1)
                else
                    editor.select(editor.selected - 1)
            }
            Keys.onDownPressed: event => {
                if (event.modifiers === Qt.ControlModifier && !editor.naming && !editor.choosingFolder)
                    editor.reorder(editor.selected, editor.selected + 1)
                else
                    editor.select(editor.selected + 1)
            }
            Keys.onReturnPressed: editor.activate()
            Keys.onEnterPressed: editor.activate()
            Keys.onDeletePressed: if (!editor.naming && !editor.choosingFolder) editor.remove()

            delegate: Item {
                id: pinRow
                required property int index
                required property var modelData
                readonly property bool isFolder: modelData.type === "folder"
                readonly property var entry: isFolder ? null : editor.catalog[modelData.id]
                readonly property bool available: !!entry && (entry.available ?? true)
                readonly property string title: isFolder ? modelData.name : entry?.name || modelData.id
                readonly property bool canDrop: drop.containsDrag && drop.drag.source !== dragProxy
                width: ListView.view.width - 10
                height: 34

                Tap {
                    id: rowButton
                    anchors.fill: parent
                    anchors.rightMargin: handle.visible ? handle.width + 3 : 0
                    compact: true
                    selected: pinRow.index === editor.selected
                    hint: details.text
                    enabled: !editor.naming
                    contentItem: RowLayout {
                        spacing: 6
                        LabelText {
                            visible: !appIcon.visible
                            Layout.preferredWidth: 25
                            horizontalAlignment: Text.AlignHCenter
                            color: rowButton.pen
                            font.family: Ink.icons.name
                            text: pinRow.isFolder ? "\ue24a" : "\ue5d0"
                        }
                        Image {
                            id: appIcon
                            Layout.preferredWidth: 25
                            Layout.preferredHeight: 22
                            source: pinRow.available ? editor.iconSource(pinRow.entry.icon) : ""
                            sourceSize: Qt.size(50, 44)
                            fillMode: Image.PreserveAspectFit
                            visible: status === Image.Ready
                        }
                        LabelText {
                            id: details
                            Layout.fillWidth: true
                            color: rowButton.pen
                            text: pinRow.isFolder ? qsTr("%1 (%2)").arg(pinRow.title).arg(pinRow.modelData.apps.length) :
                                pinRow.available ? pinRow.title : qsTr("%1 · no disponible").arg(pinRow.title)
                        }
                    }
                    onClicked: {
                        const alreadySelected = editor.selected === pinRow.index
                        editor.select(pinRow.index)
                        list.forceActiveFocus()
                        if (editor.choosingFolder || (alreadySelected && pinRow.isFolder))
                            editor.activate()
                    }
                }

                Rectangle {
                    id: handle
                    objectName: "pinDragHandle" + pinRow.index
                    width: 33
                    height: 30
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    visible: !editor.choosingFolder && !editor.naming
                    color: drag.active ? Ink.selection : Ink.tile
                    LabelText {
                        anchors.fill: parent
                        horizontalAlignment: Text.AlignHCenter
                        text: "⋮⋮"
                    }
                    DragHandler {
                        id: drag
                        target: dragProxy
                        onActiveChanged: {
                            if (active) {
                                editor.select(pinRow.index)
                                dragProxy.x = handle.width / 2
                                dragProxy.y = handle.height / 2
                            } else {
                                dragProxy.Drag.drop()
                            }
                        }
                    }
                    PinDragProxy {
                        id: dragProxy
                        pinIndex: pinRow.index
                        Drag.active: drag.active
                        Drag.keys: ["mntg-pin"]
                    }
                }

                DropArea {
                    id: drop
                    anchors.fill: parent
                    keys: ["mntg-pin"]
                    onDropped: event => {
                        const proxy = event.source as PinDragProxy
                        if (proxy && proxy !== dragProxy) {
                            const source = proxy.pinIndex
                            if (merge.ready && pinRow.canMerge(source, event.y)) {
                                if (pinRow.isFolder) {
                                    editor.record(Pins.moveInto(editor.draft, source, pinRow.index), -1,
                                        pinRow.index - (source < pinRow.index ? 1 : 0))
                                } else {
                                    editor.startNaming(pinRow.index, false, source)
                                }
                            } else {
                                const after = event.y >= height / 2
                                editor.reorder(source, pinRow.index + (after ? 1 : 0) - (source < pinRow.index ? 1 : 0))
                            }
                            event.accept()
                        }
                    }
                    onEntered: event => pinRow.trackMerge(event)
                    onPositionChanged: event => pinRow.trackMerge(event)
                    onExited: pinRow.resetMerge()
                }

                function canMerge(source, y) {
                    return editor.folder < 0 && y >= height / 4 && y <= height * 3 / 4
                        && editor.draft[source]?.type === "app"
                }

                function trackMerge(event) {
                    const proxy = event.source as PinDragProxy
                    if (proxy && proxy !== dragProxy && canMerge(proxy.pinIndex, event.y)) {
                        if (!merge.running && !merge.ready)
                            merge.start()
                    } else {
                        resetMerge()
                    }
                }

                function resetMerge() {
                    merge.stop()
                    merge.ready = false
                }

                Timer {
                    id: merge
                    property bool ready: false
                    interval: 500
                    onTriggered: ready = true
                }

                Rectangle {
                    visible: pinRow.canDrop
                    color: "transparent"
                    border.color: Ink.focusColor
                    border.width: 2
                    width: parent.width
                    height: merge.ready ? parent.height : 2
                    y: height > 2 || drop.drag.y < parent.height / 2 ? 0 : parent.height - height
                }
            }

            LabelText {
                anchors.centerIn: parent
                visible: list.count === 0
                color: Ink.muted
                text: editor.folder < 0 ? qsTr("Aún no hay aplicaciones fijadas") : qsTr("Carpeta vacía")
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: editor.naming
            TextField {
                id: nameInput
                objectName: "pinFolderName"
                Layout.fillWidth: true
                placeholderText: qsTr("Nombre de la carpeta")
                Accessible.name: placeholderText
                onAccepted: editor.saveName()
                Keys.onEscapePressed: editor.back()
            }
            Tap {
                compact: true
                text: qsTr("Aceptar")
                enabled: nameInput.text.trim().length > 0
                onClicked: editor.saveName()
            }
            Tap {
                compact: true
                text: qsTr("Volver")
                onClicked: editor.back()
            }
        }

        Flow {
            id: actions
            Layout.fillWidth: true
            Layout.preferredHeight: implicitHeight
            spacing: 4
            visible: !editor.naming && !editor.choosingFolder
            Tap {
                compact: true
                text: "↑"
                hint: qsTr("Subir (Ctrl+↑)")
                enabled: editor.selected > 0
                onClicked: editor.reorder(editor.selected, editor.selected - 1)
            }
            Tap {
                compact: true
                text: "↓"
                hint: qsTr("Bajar (Ctrl+↓)")
                enabled: editor.selected < editor.visiblePins.length - 1
                onClicked: editor.reorder(editor.selected, editor.selected + 1)
            }
            Tap {
                compact: true
                text: qsTr("Quitar")
                hint: qsTr("Quitar de fijados (Supr)")
                enabled: editor.current?.type === "app"
                onClicked: editor.remove()
            }
            Tap {
                compact: true
                visible: editor.folder < 0 && editor.current?.type === "app"
                text: qsTr("Crear carpeta")
                onClicked: editor.startNaming(editor.selected, false)
            }
            Tap {
                compact: true
                visible: editor.canChooseFolder
                text: qsTr("Mover a carpeta")
                onClicked: {
                    editor.moveSource = editor.selected
                    editor.select(editor.draft.findIndex(pin => pin.type === "folder"))
                    list.forceActiveFocus()
                }
            }
            Tap {
                compact: true
                visible: editor.current?.type === "folder"
                text: qsTr("Abrir")
                onClicked: editor.activate()
            }
            Tap {
                compact: true
                visible: editor.current?.type === "folder"
                text: qsTr("Renombrar")
                onClicked: editor.startNaming(editor.selected, true)
            }
            Tap {
                compact: true
                visible: editor.current?.type === "folder"
                text: qsTr("Disolver")
                onClicked: editor.record(Pins.dissolveFolder(editor.draft, editor.selected), -1, editor.selected)
            }
            Tap {
                compact: true
                visible: editor.folder >= 0
                text: qsTr("Sacar de carpeta")
                enabled: editor.current !== null
                onClicked: {
                    const next = Pins.moveOut(editor.draft, editor.folder, editor.selected)
                    // Si la carpeta quedó vacía desaparece y la app ocupa su lugar.
                    editor.record(next, -1, editor.folder + next.length - editor.draft.length)
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            Layout.preferredHeight: implicitHeight
            visible: !editor.naming && !editor.choosingFolder
            spacing: 4
            Tap {
                compact: true
                text: qsTr("Deshacer")
                hint: qsTr("Deshacer (Ctrl+Z)")
                enabled: editor.history.length > 0
                onClicked: editor.undo()
            }
            Tap {
                compact: true
                text: qsTr("Cancelar")
                onClicked: editor.discard()
            }
            Tap {
                compact: true
                outlined: true
                objectName: "pinApply"
                text: qsTr("Aplicar")
                onClicked: editor.apply(Pins.copy(editor.draft))
            }
        }
    }
}
