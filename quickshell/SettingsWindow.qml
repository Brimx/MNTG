pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import "."

Window {
    id: win
    required property var desktop
    required property var session
    required property bool locked
    property bool opening: false
    property string requested: ""
    property string storageSelection: ""
    readonly property SettingsView view: body.item as SettingsView
    readonly property var geometryWorker: geometryService.item
    readonly property string currentPage: view?.page ?? ""
    title: qsTr("Ajustes de MNTG")
    color: Ink.ink
    minimumWidth: 350
    minimumHeight: 360
    width: 1480; height: 912
    visible: false
    function present(name = "") {
        if (locked || !desktop) return
        requested = name
        if (visible) {
            if (name) view?.go(name)
            if (visibility === Window.Minimized) showNormal()
            raise()
            requestActivate()
            return
        }
        if (opening) return
        opening = true
        geometryWorker.send({kind:"settings",action:"geometry"})
    }
    function finish() {
        if (visible && visibility === Window.Windowed && !locked)
            geometryWorker.send({kind:"settings",action:"geometry",width,height})
        opening = false
        hide()
        Qt.callLater(gc)
    }
    onLockedChanged: if (locked) finish()
    onClosing: event => {
        event.accepted = false
        if (view) view.go("close")
        else finish()
    }
    Loader {
        id: geometryService
        sourceComponent: win.desktop?.pickerService ?? null
        onLoaded: win.geometryWorker.send({kind:"settings",action:"texture"})
    }
    Connections {
        target: geometryService.item
        function onResult(req,data) {
            if (req.action === "texture") {
                if (data?.level) Ink.textureIntensity = data.level
                return
            }
            if (req.width !== undefined || !win.opening || win.locked) return
            win.opening = false
            const maxW = Math.max(350, (win.screen?.width ?? 1600) - 40)
            const maxH = Math.max(360, (win.screen?.height ?? 1000) - 48)
            win.width = Math.min(Math.max(data?.width ?? 1480, 1400), maxW)
            win.height = Math.min(Math.max(data?.height ?? 912, 860), maxH)
            win.show()
            win.requestActivate()
        }
    }
    Loader {
        id: body
        anchors.fill: parent
        active: win.visible && !win.locked && !!win.desktop
        focus: true
        sourceComponent: SettingsView {
            session: win.session
            desktop: win.desktop
            initialPage: win.requested
            storageSelection: win.storageSelection
            onStorageSelected: selection => win.storageSelection = selection
            onDismiss: win.finish()
            onMoveWindow: win.startSystemMove()
        }
    }
}
