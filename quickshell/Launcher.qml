pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."
import "LauncherLogic.js" as Logic

FocusScope {
    id: root
    required property Component service
    required property var desktop
    required property var appearance
    property real availableHeight: 568
    signal navigate(string name)
    property bool busy: false
    property bool ready: false
    property string error: ""
    property var entries: []
    property var recents: []
    readonly property var defaults: ({version:1,order:[],recents_enabled:true,default_tab:"recents",remember_tab:false,
        last_tab:"recents",show_pins:true,pin_rows:1,min_rows:3,max_rows:7,show_descriptions:false})
    property var prefs: defaults
    property string tab: "recents"
    property var folder: null
    property var contextApp: null
    property string overlay: ""

    readonly property var byId: {
        const index = Object.create(null)
        for (const item of entries) index[item.id] = item
        return index
    }
    readonly property bool historyEnabled: prefs.recents_enabled
    readonly property var history: historyEnabled ? recents.map(id => byId[id]).filter(Boolean) : []
    readonly property string query: input.text.trim()
    readonly property bool commands: query.startsWith(">")
    readonly property alias wallGallery: gallery.item
    readonly property var actions: [
        {name:"> wallpaper",id:"wallpaper",alias:qsTr("Fondos"),keywords:["wall","fondos"]},
        {name:"> theme",id:"theme",alias:qsTr("Variantes de color"),keywords:["palette","tema"]},
        {name:"> power",id:"power",alias:qsTr("Perfiles de energía"),keywords:["profiles","energía"]},
        {name:"> monitors",id:"monitors",alias:qsTr("Pantallas activas"),keywords:["displays","pantallas"]},
        {name:"> audio",id:"audio",alias:qsTr("Salidas y micrófonos"),keywords:["sound","sonido"]}]
    readonly property string command: {
        if (!commands) return ""
        const word = query.slice(1).trim().split(/\s+/)[0].toLowerCase()
        return word === "wall" ? "wallpaper" : actions.find(a => a.id === word)?.id ?? ""
    }
    readonly property bool walls: command === "wallpaper"
    readonly property bool styling: walls || command === "theme"
    readonly property string term: query.replace(/^>\s*\S+\s*/,"")
    readonly property var commandView: styling ? gallery.item : devices.item
    function showCommand(name) {
        input.text = "> " + name + " "
        input.cursorPosition = input.text.length
        focusSearch()
    }
    readonly property var results: commands ? Logic.search(Logic.catalog(actions),query.slice(1))
        : query ? Logic.search(entries,query) : []
    readonly property var members: folder ? folder.apps.map(id => byId[id]).filter(Boolean) : []
    readonly property var list: query ? matchesView : folder ? folderView : tab === "recents" ? recentView : alphaView
    readonly property var items: list?.model ?? []
    readonly property var current: items[list?.currentIndex ?? 0] ?? null
    readonly property var pins: prefs.order.filter(p => p.type === "folder" || byId[p.id])
    readonly property int pinRows: (!pins.length || !prefs.show_pins || availableHeight < 290 || folder || query)
        ? 0 : Math.min(prefs.pin_rows,availableHeight < 370 ? 1 : 2,Math.ceil(pins.length/Math.max(1,Math.floor((width-90)/48))))
    // Fijado elegido con las flechas; -1 deja la selección en la lista.
    property int pin: -1
    readonly property var pinItem: pins[pin] ?? null
    onPinRowsChanged: if (!pinRows) pin = -1
    onPinsChanged: pin = -1
    onTabChanged: pin = -1
    readonly property int rowHeight: prefs.show_descriptions && availableHeight >= 350 ? 52 : 40
    readonly property int fixed: 136 + pinRows*48 + (error ? 30 : 0)
    implicitHeight: Math.min(availableHeight,overlay ? 410 : styling ? 262 : command ? 300
        : fixed + rowHeight*Math.max(prefs.min_rows,Math.min(prefs.max_rows,items.length)))
    focus: true
    function send(action, values = {}) {
        if (busy) return
        busy = true
        error = ""
        backend.item.send(Object.assign({kind:"launcher", action},values))
    }
    function save(values) { send("save",{preferences:Object.assign({},prefs,values)}) }
    function pinned(id) { return Logic.contains(prefs.order,id) }
    function togglePin(id) {
        save({order:pinned(id) ? Logic.without(prefs.order,id) : prefs.order.concat([{type:"app",id}])})
    }
    function focusSearch() { if (!overlay) input.forceActiveFocus() }
    function closeOverlay() {
        overlay = ""
        contextApp = null
        error = ""
        focusSearch()
    }
    function menu(app) {
        if (!app || commands || busy) return
        contextApp = app
        overlay = "menu"
    }
    function selectPin(index) {
        pin = Math.max(0,Math.min(pins.length-1,index))
        strip.positionViewAtIndex(pin,GridView.Contain)
    }
    function openPin(item) {
        if (item.type === "folder") { folder = item; select(0); focusSearch() }
        else open(byId[item.id])
    }
    function pinMenu(item) {
        if (item.type === "folder") overlay = "pins"
        else menu(byId[item.id])
    }
    // Devuelve false si la tecla corresponde a la lista.
    function pinKey(key) {
        const columns = Math.max(1,Math.floor(strip.width/strip.cellWidth))
        if (pin < 0) {
            if (key === Qt.Key_Right) selectPin(0)
            else if (key === Qt.Key_Left) selectPin(pins.length-1)
            else if (key === Qt.Key_Up && list.currentIndex <= 0) selectPin(0)
            else return false
        }
        else if (key === Qt.Key_Right) selectPin((pin+1)%pins.length)
        else if (key === Qt.Key_Left) selectPin((pin+pins.length-1)%pins.length)
        else if (key === Qt.Key_Up) selectPin(pin < columns ? pin : pin-columns)
        else if (key === Qt.Key_Down) {
            if (Math.floor(pin/columns) < Math.floor((pins.length-1)/columns)) selectPin(pin+columns)
            else pin = -1
        }
        else return false
        return true
    }
    function open(app) {
        if (!app || busy) return
        if (commands) { showCommand(app.id); return }
        send("launch",{id:app.id})
    }
    function back() {
        if (overlay === "pins") editor.item.back()
        else if (overlay === "menu") context.item.back()
        else if (overlay) closeOverlay()
        else if (input.text) input.clear()
        else if (folder) { folder = null; focusSearch() }
        else navigate("")
    }
    function switchTab(next) {
        folder = null
        input.clear()
        tab = next
        focusSearch()
        if (prefs.remember_tab && prefs.last_tab !== tab) save({last_tab:tab})
    }
    function select(index) {
        pin = -1
        list.currentIndex = Math.max(0,Math.min(items.length-1,index))
        list.positionViewAtIndex(list.currentIndex,ListView.Contain)
    }
    function keyboard(event) {
        if (event.key === Qt.Key_Escape) back()
        else if (overlay) return
        else if (event.key === Qt.Key_Tab && event.modifiers & Qt.ControlModifier) switchTab(tab === "az" && history.length ? "recents" : "az")
        else if (command && commandView) {
            if (event.key === Qt.Key_Right || (!styling && event.key === Qt.Key_Down)) commandView.move(1)
            else if (event.key === Qt.Key_Left || (!styling && event.key === Qt.Key_Up)) commandView.move(-1)
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) commandView.choose()
            else return
        }
        else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers & Qt.ShiftModifier)
                 || ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && event.modifiers & Qt.ControlModifier)) {
            if (pinItem) pinMenu(pinItem)
            else menu(current)
        }
        else if (pinRows && !(event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier)) && pinKey(event.key)) {}
        else if (event.key === Qt.Key_Up) select(list.currentIndex-1)
        else if (event.key === Qt.Key_Down) select(list.currentIndex+1)
        else if (event.key === Qt.Key_PageUp) select(list.currentIndex-Math.max(1,Math.floor(list.height/rowHeight)))
        else if (event.key === Qt.Key_PageDown) select(list.currentIndex+Math.max(1,Math.floor(list.height/rowHeight)))
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (pinItem) openPin(pinItem)
            else open(current)
        }
        else return
        event.accepted = true
    }
    Keys.onEscapePressed: back()
    Component.onCompleted: { send("list"); focusSearch() }
    Loader { id: backend; sourceComponent: root.service }
    Connections {
        target: backend.item
        function onResult(req, data) {
            root.busy = false
            if (!data || data.error) { root.error = data?.error || qsTr("Catálogo sin conexión"); return }
            if (data.launched || data.path) { root.navigate(""); return }
            root.prefs = Object.assign({},root.defaults,data.preferences)
            if (req.action === "list" || !root.ready) root.entries = Logic.catalog(data.entries)
            if (req.action !== "save") root.recents = data.recents
            if (!root.ready) root.tab = root.prefs.remember_tab ? root.prefs.last_tab : root.prefs.default_tab
            if (root.tab === "recents" && !root.history.length) root.tab = "az"
            root.ready = true
            root.folder = null
            root.closeOverlay()
            root.focusSearch()
        }
    }
    InkSurface {
        anchors.fill: parent; joinedPanel: true; fadeTop: false; pattern: "seigaiha"; textureIntensity: 0.28; canto: false
    }
    component AppIcon: Item {
        required property var app
        Image {
            id: icon
            anchors.fill: parent; sourceSize: Qt.size(40,40); asynchronous: true
            source: parent.app?.icon ? root.desktop.appIcon(parent.app.icon) : ""
        }
        LabelText { anchors.centerIn: parent; visible: icon.status !== Image.Ready; text: parent.app?.name?.slice(0,1) ?? ""; font.family: Ink.bold.name }
    }
    Item {
        id: body
        anchors.fill: parent; anchors.margins: 14
        anchors.bottomMargin: root.error ? 44 : 14
        visible: !root.overlay
        GridView {
            id: strip; width: parent.width-62; height: 48*root.pinRows
            visible: height > 0; clip: true; cellWidth: 48; cellHeight: 48
            model: root.pins
            delegate: AbstractButton {
                id: pin
                required property var modelData
                required property int index
                readonly property bool chosen: root.pin === index
                objectName: "launcherPin-" + index
                readonly property bool group: modelData.type === "folder"
                readonly property var app: root.byId[modelData.id]
                width: 44; height: 44; hoverEnabled: true
                Accessible.name: group ? modelData.name : app?.name ?? ""
                background: Rectangle {
                    color: pin.hovered || pin.visualFocus || pin.chosen ? Ink.line : "transparent"
                    border.width: pin.visualFocus || pin.chosen ? Ink.focusRingWidth : 0
                    border.color: Ink.focusColor
                    Behavior on color { enabled: Ink.motion > 0; ColorAnimation { duration: Ink.motionHover } }
                }
                contentItem: Item {
                    AppIcon { visible: !pin.group; app: pin.app; anchors.centerIn: parent; width: 30; height: 30 }
                    Grid {
                        anchors.centerIn: parent; columns: 2; spacing: 2
                        Repeater {
                            model: pin.group ? pin.modelData.apps.slice(0,4) : []
                            AppIcon { required property string modelData; app: root.byId[modelData]; width: 15; height: 15 }
                        }
                    }
                    Rectangle { visible: pin.group; width: 14; height: 4; color: Ink.accent; x: 4; y: 39 }
                }
                onClicked: root.openPin(modelData)
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: root.pinMenu(pin.modelData) }
            }
        }
        Tap {
            anchors.right: parent.right; y: 4; visible: root.pinRows > 0
            property bool overflow: strip.contentHeight > strip.height
            symbol: overflow ? "" : "\ue3b4"; text: overflow ? qsTr("Todos") : ""
            compact: overflow
            hint: qsTr("Organizar fijados y carpetas")
            onClicked: root.overlay = "pins"
        }
        Row {
            id: tabs; y: strip.height; width: parent.width; spacing: 6; height: 36
            Tap {
                visible: !!root.folder && !root.query; text: "‹  " + (root.folder?.name ?? ""); compact: true
                width: Math.min(implicitWidth,tabs.width-56); clip: true; onClicked: root.back()
            }
            Tap {
                visible: !root.folder && !root.query; text: qsTr("Recientes"); selected: root.tab === "recents"
                enabled: !!root.history.length; compact: true; onClicked: root.switchTab("recents")
            }
            Tap { visible: !root.folder && !root.query; text: "A–Z"; selected: root.tab === "az"; compact: true; onClicked: root.switchTab("az") }
            LabelText {
                width: Math.max(0,parent.width-222); height: 32; color: Ink.muted; font.pixelSize: 13
                text: root.query ? (root.command ? root.actions.find(a => a.id === root.command).alias : root.commands ? qsTr("Acciones") : qsTr("Resultados"))
                    : !root.folder && !root.history.length ? qsTr("Sin recientes") : ""
            }
        }
        Tap {
            anchors.right: parent.right; anchors.rightMargin: 42; y: tabs.y
            visible: !root.command && root.pinRows === 0 && !!root.prefs.order.length
            compact: true; symbol: "\ue3b4"; hint: qsTr("Organizar fijados")
            onClicked: root.overlay = "pins"
        }
        Tap { visible: !root.command; anchors.right: parent.right; y: tabs.y; compact: true; symbol: "\ue272"; hint: qsTr("Preferencias del lanzador"); onClicked: root.overlay = "settings" }
        LabelText {
            visible: !!root.command
            anchors.right: parent.right; y: tabs.y; height: tabs.height
            font.family: Ink.mono.name; font.pixelSize: 12; color: Ink.muted
            text: root.commandView?.counter ?? ""
        }
        FadeHairline { width: parent.width; y: tabs.y+tabs.height }
        // Each list owns its selection and scroll offset, including while it is hidden.
        Results { id: recentView; model: root.history }
        Results { id: alphaView; model: root.entries }
        Results { id: folderView; model: root.members }
        Results { id: matchesView; model: root.results }
        component Results: ListView {
            id: view
            y: tabs.y + tabs.height + 5
            height: Math.max(0,search.y-y-7)
            width: parent.width; clip: true; visible: root.list === view && !root.command
            boundsBehavior: Flickable.StopAtBounds
            onModelChanged: currentIndex = 0
            highlightMoveDuration: Ink.motion ? 110 : 0
            ScrollBar.vertical: ScrollBar {}
            LabelText {
                anchors.centerIn: parent; visible: !view.count; color: Ink.muted
                text: !root.ready ? qsTr("Cargando catálogo…") : root.query ? qsTr("Sin coincidencias. Prueba otra búsqueda.") : qsTr("Sin aplicaciones disponibles")
            }
            delegate: AbstractButton {
                id: row
                required property var modelData
                required property int index
                width: view.width; height: root.rowHeight
                hoverEnabled: true; focusPolicy: Qt.NoFocus
                readonly property bool marked: ListView.isCurrentItem && root.pin < 0
                Accessible.name: modelData.name
                background: Rectangle {
                    color: row.hovered || row.marked ? Ink.tile : "transparent"
                    Behavior on color { enabled: Ink.motion > 0; ColorAnimation { duration: Ink.motionHover } }
                    Rectangle {
                        width: Ink.selectionBarWidth; height: parent.height-6; y: 3; color: Ink.accent
                        opacity: row.marked ? 1 : 0
                        Behavior on opacity { enabled: Ink.motion > 0; NumberAnimation { duration: Ink.motionPress } }
                    }
                    Rectangle {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        height: Ink.rowDividerWidth; color: Ink.rowDivider
                    }
                }
                contentItem: Item {
                    LabelText {
                        x: 9; height: parent.height; color: Ink.muted; font.family: Ink.mono.name; font.pixelSize: 11
                        text: !root.query && !root.folder && root.tab === "az" && view.model[row.index-1]?.initial !== row.modelData.initial ? row.modelData.initial : ""
                    }
                    AppIcon { visible: !root.commands; x: 28; anchors.verticalCenter: parent.verticalCenter; width: 23; height: 23; app: row.modelData }
                    LabelText {
                        x: root.commands ? 16 : 64; width: parent.width*0.6-x; height: parent.height
                        text: row.modelData.name; font.family: row.marked ? Ink.bold.name : Ink.regular.name
                    }
                    LabelText {
                        anchors.right: parent.right; anchors.rightMargin: 16; width: parent.width*0.38; height: parent.height
                        text: root.prefs.show_descriptions ? (row.modelData.comment || row.modelData.alias || "") : (row.modelData.alias || row.modelData.comment || ""); color: Ink.muted; horizontalAlignment: Text.AlignRight
                        font.pixelSize: 13; maximumLineCount: root.rowHeight === 52 ? 2 : 1; wrapMode: Text.Wrap
                    }
                }
                onClicked: root.open(modelData)
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { root.select(row.index); root.menu(row.modelData) } }
            }
        }
        FadeHairline {
            width: parent.width
            anchors.bottom: search.top
            anchors.bottomMargin: 4
        }
        Paper {
            id: search; width: parent.width; height: 40; anchors.bottom: parent.bottom
            Rectangle {
                x: 11; y: 12; width: 12; height: 12; radius: 6
                color: "transparent"; border.color: Ink.ink; border.width: 2
                Rectangle {
                    x: 9; y: 9; width: 7; height: 2; radius: 1
                    color: Ink.ink; rotation: 45; transformOrigin: Item.Left
                }
            }
            TextField {
                id: input; objectName: "launcherQuery"; x: 28; width: parent.width-56-status.implicitWidth; height: parent.height
                focus: true; color: Ink.ink; font.family: Ink.regular.name; font.pixelSize: 15
                placeholderText: qsTr("Buscar aplicaciones o escribir >"); placeholderTextColor: "#494845"
                Accessible.name: placeholderText; background: null
                Keys.onPressed: event => { root.keyboard(event) }
                onTextChanged: { root.pin = -1; if (root.query) matchesView.currentIndex = 0 }
                onTextEdited: root.error = ""
            }
            LabelText {
                id: status
                anchors.right: parent.right; anchors.rightMargin: 12; height: parent.height
                font.family: Ink.mono.name; font.pixelSize: 12; color: Ink.ink
                text: root.command || !root.list ? "" : (root.commands ? "" : qsTr("Ctrl+↵ opciones  ·  ")) + (root.list.count ? root.list.currentIndex+1 : 0) + "/" + root.list.count
            }
        }
        Loader {
            id: devices; active: !!root.command && !root.styling && root.visible
            anchors.top: tabs.bottom; anchors.bottom: search.top; width: parent.width
            sourceComponent: LauncherDevices {
                desktop: root.desktop
                command: root.command
                filter: root.term
            }
        }
        Loader {
            id: gallery; active: root.styling && root.visible
            anchors.top: tabs.bottom; anchors.bottom: search.top; width: parent.width
            sourceComponent: LauncherWalls {
                controller: root.appearance
                filter: root.term
                variants: root.command === "theme"
                onNeedWallpaper: root.showCommand("wallpaper")
                onDismiss: root.navigate("")
            }
        }
    }
    Loader {
        id: context; anchors.fill: body; active: root.overlay === "menu"; focus: active
        sourceComponent: LauncherMenu { host: root }
    }
    Loader {
        id: editor; anchors.fill: body; active: root.overlay === "pins"; focus: active
        sourceComponent: PinEditor {
            entries: root.entries; order: root.prefs.order
            iconSource: icon => root.desktop.appIcon(icon)
            onApply: updated => root.save({order:updated})
            onCancel: root.closeOverlay()
        }
    }
    Loader {
        anchors.fill: body; active: root.overlay === "settings"; focus: active
        sourceComponent: LauncherSettings {
            preferences: root.prefs
            onCancel: root.closeOverlay()
            onClearHistory: root.send("clear")
            onSave: updated => root.save(updated)
        }
    }
    LabelText { visible: !!root.error; anchors.bottom: parent.bottom; x: 14; width: parent.width-28; height: 32; text: root.error; color: Ink.alert }
}
