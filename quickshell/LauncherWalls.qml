pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."
import "LauncherLogic.js" as Logic

FocusScope {
    id: gallery
    required property var controller
    required property string filter
    required property bool variants
    signal needWallpaper()
    signal dismiss()
    property var entries: []
    property string error: ""
    property bool loading: true
    property bool applying: false
    property bool confirmPending: false
    property int generation: 0
    property var draft: null
    property var previews: new Map()
    readonly property var service: backend.item
    readonly property var matches: {
        const term = Logic.fold(filter.trim())
        return term ? entries.filter(e => Logic.fold(e.name).includes(term)) : entries
    }
    readonly property var selected: matches[grid.currentIndex] ?? null
    readonly property var style: controller.applied
    readonly property string counter: selected ? (grid.currentIndex + 1) + " / " + matches.length : ""
    readonly property bool ready: !!draft && draft.path === selected?.path && (!variants || draft.mode === selected?.mode) && !applying

    // El Loader puede destruir la galería sin pasar por visible=false.
    property var published: null
    function clearPreview() {
        if (published && Ink.wallpaperPreview === published) Ink.wallpaperPreview = null
        published = null
    }
    onDraftChanged: {
        if (!draft) { clearPreview(); return }
        published = draft
        Ink.wallpaperPreview = draft
    }
    Component.onDestruction: clearPreview()

    function select(index) {
        if (applying || !matches.length) return
        grid.currentIndex = Math.max(0, Math.min(matches.length-1, index))
        grid.positionViewAtIndex(grid.currentIndex, ListView.Contain)
    }
    function move(step) {
        select(grid.currentIndex + step)
    }
    function schedule() {
        generation++
        delay.stop()
        confirmPending = false
        error = ""
        if (!selected || !visible) { draft = null; return }
        if (variants) { draft = selected; return }
        const cached = previews.get(selected.path)
        if (cached) { draft = cached; return }
        if (!applying) delay.restart()
    }
    function preview() {
        if (!selected || !visible || controller.busy) return
        service.send({kind:"appearance",action:"preview",generation,
            path:selected.path,mode:style.mode,
            overrides:style.mode === "Fijo" ? style.theme ?? {} : style.overrides ?? {}})
    }
    function choose() {
        if (variants && !style.path && !loading) { needWallpaper(); return }
        if (!selected || applying || controller.busy) return
        if (!ready) {
            confirmPending = true
            if (delay.running || error) { delay.stop(); error = ""; preview() }
            return
        }
        applying = true
        controller.submit("apply", {path:draft.path,mode:draft.mode,overrides:draft.overrides,hash:draft.source_hash})
    }
    onMatchesChanged: {
        const index = matches.findIndex(item => variants ? item.mode === style.mode : item.path === style.path)
        select(index < 0 ? 0 : index)
    }
    onSelectedChanged: schedule()
    onVisibleChanged: schedule()
    property bool initialized: false
    function load() {
        if (!initialized || controller.busy) return
        loading = true
        previews.clear()
        draft = null
        error = ""
        entries = []
        service.send(variants ? {action:"variants",kind:"appearance",current:style} : {action:"catalog",kind:"appearance"})
    }
    onVariantsChanged: load()
    Component.onCompleted: { initialized = true; load() }
    Timer { id: delay; interval: 40; onTriggered: gallery.preview() }
    Loader { id: backend; sourceComponent: gallery.controller.service }
    Connections {
        target: gallery.service
        function onResult(req,data) {
            if (req.action === "catalog" || req.action === "variants") {
                if ((req.action === "variants") !== gallery.variants) return
                gallery.loading = false
                gallery.entries = data?.items ?? []
                if (!data) gallery.error = gallery.variants ? qsTr("No se pudo leer el fondo actual.") : qsTr("No se pudo leer la carpeta de fondos.")
                return
            }
            if (req.generation !== gallery.generation || gallery.selected?.path !== req.path || !gallery.visible) return
            if (!data?.source_hash || !data.theme || !data.tokens) {
                gallery.draft = null
                gallery.confirmPending = false
                gallery.error = qsTr("No se pudo previsualizar el fondo.")
                return
            }
            gallery.draft = Object.assign({}, data, {path:req.path, url:gallery.selected.url ?? "",
                                                    mode:req.mode, overrides:req.overrides})
            if (gallery.previews.size >= 24) gallery.previews.delete(gallery.previews.keys().next().value)
            gallery.previews.set(req.path, gallery.draft)
            if (gallery.confirmPending) {
                gallery.confirmPending = false
                gallery.choose()
            }
        }
    }
    Connections {
        target: gallery.controller
        function onCompleted(action,success) {
            if (action !== "apply" || !gallery.applying) { gallery.load(); return }
            gallery.applying = false
            gallery.draft = null
            if (success) gallery.dismiss()
            else gallery.error = qsTr("No se pudo aplicar el fondo. Enter para reintentar.")
        }
    }
    ListView {
        id: grid; objectName: "wallGrid"
        y: 6; width: parent.width; height: Math.max(1,parent.height-44)
        clip: true; orientation: ListView.Horizontal
        readonly property real itemWidth: width / Math.max(1, Math.floor(width/(gallery.variants ? 112 : 177)))
        boundsBehavior: Flickable.StopAtBounds
        model: gallery.matches
        ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }
        WheelHandler {
            orientation: Qt.Vertical
            onWheel: event => {
                if (event.angleDelta.y) gallery.move(event.angleDelta.y < 0 ? 1 : -1)
                event.accepted = true
            }
        }
        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            objectName: "wall-" + index
            width: grid.itemWidth; height: grid.height
            Accessible.name: modelData.name
            Accessible.role: Accessible.ListItem
            Accessible.selected: ListView.isCurrentItem
            Accessible.onPressAction: gallery.select(index)
            Rectangle {
                anchors.fill: parent; anchors.margins: 3
                color: cell.ListView.isCurrentItem ? Ink.accent : hover.hovered ? Ink.paper : Ink.line
                Loader {
                    anchors.fill: parent; anchors.margins: 3
                    active: gallery.variants
                    sourceComponent: Rectangle {
                        readonly property var paletteData: cell.modelData.theme ?? ({})
                        color: "#" + (paletteData.surfaceContainer ?? "151a20")
                        Row {
                            x: 8; y: 10; width: parent.width-16; height: parent.height*0.43
                            Repeater {
                                model: ["primary","secondary","inversePrimary"]
                                Rectangle {
                                    required property string modelData
                                    width: parent.width/3; height: parent.height
                                    color: "#" + (parent.parent.paletteData[modelData] ?? "151a20")
                                }
                            }
                        }
                        LabelText {
                            anchors.centerIn: parent; anchors.verticalCenterOffset: parent.height*0.22
                            text: cell.modelData.name; font.pixelSize: 13
                        }
                    }
                }
                WallpaperArt {
                    visible: !gallery.variants
                    anchors.fill: parent; anchors.margins: cell.ListView.isCurrentItem ? 3 : 1
                    entry: cell.modelData
                }
                Rectangle {
                    visible: cell.ListView.isCurrentItem
                    anchors.right: parent.right; anchors.bottom: parent.bottom
                    width: 25; height: 22; color: Ink.accent
                    LabelText { anchors.centerIn: parent; text: "✓"; color: Ink.ink }
                }
            }
            HoverHandler { id: hover }
            TapHandler { onTapped: gallery.select(cell.index) }
        }
    }
    Item {
        anchors.bottom: parent.bottom; width: parent.width; height: 38
        LabelText {
            width: parent.width - (help.visible ? help.width+12 : 0); height: parent.height
            text: gallery.error || (gallery.loading ? qsTr("Cargando…")
                : gallery.variants && !gallery.style.path ? qsTr("Elige un fondo primero · Enter para abrir > wallpaper")
                : gallery.applying ? qsTr("Aplicando…") : !gallery.selected ? qsTr("Sin coincidencias")
                : gallery.selected.name + (gallery.ready ? "" : "…"))
            color: gallery.error ? Ink.alert : Ink.paper
        }
        LabelText {
            id: help; visible: !!gallery.selected && !gallery.error && parent.width > 340
            anchors.right: parent.right; height: parent.height
            text: qsTr("← →  Elegir     Enter  Aplicar     Esc  Cancelar")
            font.pixelSize: 12; color: Ink.muted
        }
    }
}
