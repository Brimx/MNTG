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
    width: 960; height: 660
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
            win.width = Math.min(data?.width ?? 960, win.screen?.width ?? 960)
            win.height = Math.min(data?.height ?? 660, (win.screen?.height ?? 700)-40)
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
