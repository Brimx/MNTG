import QtQuick
import "."

FocusScope {
    id: panels
    required property var session
    required property var dataSource
    required property var music
    required property var notifications
    readonly property alias editor: appearanceLoader.item
    readonly property alias picker: pickerLoader.item
    readonly property alias playerCard: activity
    readonly property alias launcher: launcherLoader.item
    function restoreFocus(id) {
        if (!id) return
        if (launcher) { launcher.focusSearch(); return }
        if (id === "search" && picker && picker.focusSearch) {
            picker.focusSearch()
            return
        }
        forceActiveFocus(Qt.ShortcutFocusReason)
    }
    readonly property alias controls: controls
    property string pageOverride: ""
    property string forcedPage: ""
    property bool isolatedPage: false
    property bool focusOwner: true
    property bool soundOwner: true
    readonly property string page: isolatedPage ? (forcedPage || pageOverride)
        : (forcedPage || session.page || pageOverride)
    property real availableWidth: 1024
    property real availableHeight: 568
    readonly property bool picking: page === "launcher" || page === "emoji" || page === "clipboard"
    readonly property bool compactSession: page === "control" && controls.detail === "Sesión"
    readonly property bool styling: page === "appearance"
    readonly property bool centered: page === "gamebar" || styling || picking || page === "clock" || page === "overview"
    implicitWidth: compactSession ? 204 : page === "launcher" ? Math.min(availableWidth, 622)
        : page === "gamebar" ? Math.min(availableWidth, 552) : styling ? Math.min(availableWidth, 840) : picking ? Math.min(availableWidth, 744) : page === "overview" ? Math.min(availableWidth, Math.round(availableWidth * 0.8) + 64) : page === "clock" ? Math.min(availableWidth, activity.implicitWidth) : 404
    implicitHeight: page === "launcher" ? Math.min(availableHeight, launcher?.implicitHeight ?? 420)
        : page === "gamebar" ? Math.min(availableHeight, 308) : styling ? Math.min(availableHeight, 526) : picking ? Math.min(availableHeight, 474) : page === "overview" ? Math.min(availableHeight, overviewLoader.item?.implicitHeight ?? 260) : page === "control" ? controls.implicitHeight
        : page === "clock" ? activity.implicitHeight : Math.min(availableHeight, notices.item?.implicitHeight ?? 130)
    clip: true
    focus: focusOwner
    function dismissSelf() {
        if (session.closePage) session.closePage(page)
        else if (session.drawers?.closePage) session.drawers.closePage(page)
        else session.page = ""
    }
    Keys.onEscapePressed: {
        if (page === "control") controls.back()
        else dismissSelf()
    }
    onPageChanged: {
        if (!page || page === "toast") return
        if (Ink.motion > 0 && visible) pageFade.restart()
        if (focusOwner) forceActiveFocus(Qt.ShortcutFocusReason)
    }
    NumberAnimation {
        id: pageFade
        target: panels
        property: "opacity"
        from: 0.45; to: 1
        duration: 130
        easing.type: Easing.OutCubic
    }
    onFocusOwnerChanged: {
        if (focusOwner && page && page !== "toast")
            forceActiveFocus(Qt.ShortcutFocusReason)
    }
    InkSurface {
        anchors.fill: parent; joinedPanel: true
        visible: panels.page === "gamebar" || panels.page === "alerts" || panels.page === "toast"
    }
    Control {
        id: controls; width: parent.width
        visible: panels.page === "control"
        dataSource: panels.dataSource; session: panels.session
    }
    Binding {
        target: panels.dataSource.sound
        property: "active"
        when: panels.soundOwner
        value: (panels.page === "control" && controls.detail === "Audio") ||
               (panels.page === "clock" && activity.section === 2 && panels.music.available)
    }
    Activity {
        id: activity
        liveStats: panels.dataSource.liveStats !== false
        desktop: panels.dataSource
        weatherService: panels.dataSource.weatherService ?? panels.dataSource.pickerService
        onOpenMixer: {
            if (panels.session.toggle) panels.session.toggle("control")
            else panels.session.page = "control"
            controls.detail = "Audio"
        }
        anchors.fill: parent; visible: panels.page === "clock"; music: panels.music; clock: panels.dataSource.clock; sound: panels.dataSource.sound }
    Loader {
        anchors.fill: parent
        active: panels.page === "gamebar"
        focus: active
        sourceComponent: GameBar { session: panels.session }
    }
    Loader {
        id: overviewLoader
        anchors.fill: parent
        active: panels.page === "overview" && !!panels.dataSource.overview
        focus: active
        sourceComponent: Overview {
            backend: panels.dataSource.overview
            onDismiss: panels.dismissSelf()
        }
    }
    Loader {
        id: launcherLoader
        anchors.fill: parent
        active: panels.page === "launcher"
        focus: active
        sourceComponent: Launcher {
            appearance: panels.session.appearance
            service: panels.dataSource.pickerService
            desktop: panels.dataSource
            availableHeight: panels.availableHeight
            onNavigate: name => {
                panels.dismissSelf()
                if (name && panels.session.page !== name) panels.session.toggle(name)
            }
        }
    }
    Loader {
        id: pickerLoader
        anchors.fill: parent
        active: panels.picking && panels.page !== "launcher"
        focus: active
        sourceComponent: Picker {
            kind: panels.page
            service: panels.dataSource.pickerService
            onDismiss: panels.dismissSelf()
        }
    }
    Loader {
        id: appearanceLoader
        anchors.fill: parent
        active: panels.styling
        focus: active
        sourceComponent: AppearanceEditor {
            controller: panels.session.appearance
            onDismiss: panels.dismissSelf()
        }
    }
    Loader {
        id: notices
        anchors.fill: parent
        active: panels.page === "alerts" || panels.page === "toast"
        focus: panels.page === "alerts"
        sourceComponent: NoticeCenter {
            store: panels.notifications
            session: panels.session
            toast: panels.page === "toast"
        }
    }
}
