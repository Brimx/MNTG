import QtQuick
import "."

// One panel slot with its own progress, closing animation and live model.
// The geometry comes from SurfaceEngine; hiding a suspended view keeps the slot alive.
Item {
    id: slot
    required property string slotId
    required property var session
    required property var dataSource
    required property var music
    required property var notifications
    required property var requestedPage
    required property bool activeScreen
    property bool focusOwner: false
    property var viewData: null
    property real availableWidth: 1024
    property real availableHeight: 568

    property string currentPage: ""
    property bool initialized: false
    property bool wasOpen: false
    property bool closing: false
    property real progress: 1
    readonly property bool reducedMotion: Ink.motion === 0
    readonly property bool pageActive: !!currentPage && !closing
    readonly property var panels: content.item
    signal metricsChanged()
    signal opened()
    signal focusRequested()

    x: viewData ? viewData.rect.x : 0
    y: viewData ? viewData.rect.y : 0
    width: viewData ? viewData.rect.width : Math.max(1, panels?.implicitWidth ?? 1)
    height: viewData ? viewData.rect.height : Math.max(1, panels?.implicitHeight ?? 1)
    clip: true
    opacity: reducedMotion ? 1 : Math.max(0, Math.min(1, progress * 1.25))
    visible: !!currentPage && !!viewData
    readonly property bool animateSize: !reducedMotion && wasOpen && !closing && progress >= 0.95
    Behavior on x {
        enabled: slot.animateSize
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    Behavior on y {
        enabled: slot.animateSize
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    Behavior on width {
        enabled: slot.animateSize
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    Behavior on height {
        enabled: slot.animateSize
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

    function syncRequested() {
        if (!initialized || session.testMode) return
        if (session.drawers.blocked && wasOpen) {
            finishClose()
            return
        }
        const next = requestedPage || ""
        if (next) {
            idleUnload.stop()
            // Create the slot on demand and retain it briefly across subsequent opens.
            if (!String(content.source)) load()
            const reopen = closing || progress < 1
            if (closing) closeAnim.stop()
            closing = false
            const opening = !wasOpen
            if (currentPage !== next) currentPage = next
            if (opening) {
                wasOpen = true
                progress = reducedMotion ? 1 : 0
                if (!reducedMotion) openAnim.restart()
            } else if (reopen && !reducedMotion && !openAnim.running) {
                openAnim.restart()
            } else if (reopen && reducedMotion) {
                progress = 1
            }
        } else if (wasOpen && currentPage) {
            if (closing) return
            if (session.drawers.blocked || reducedMotion) {
                finishClose()
            } else {
                openAnim.stop()
                closing = true
                closeAnim.restart()
            }
        }
    }

    // Por URL y no como tipo: Panels arrastra casi toda la shell y compilarlo retrasaba la barra.
    function load() {
        content.setSource("Panels.qml", {
            visible: Qt.binding(() => !!slot.currentPage),
            forcedPage: Qt.binding(() => slot.currentPage),
            pageOverride: Qt.binding(() => slot.currentPage),
            isolatedPage: true,
            focusOwner: Qt.binding(() => slot.focusOwner && !slot.closing),
            soundOwner: false,
            session: Qt.binding(() => slot.session),
            dataSource: Qt.binding(() => slot.dataSource),
            music: Qt.binding(() => slot.music),
            notifications: Qt.binding(() => slot.notifications),
            availableWidth: Qt.binding(() => slot.availableWidth),
            availableHeight: Qt.binding(() => slot.availableHeight)
        })
    }

    function finishClose() {
        openAnim.stop()
        closeAnim.stop()
        wasOpen = false
        closing = false
        // Las páginas ya se destruyen al cerrar; esto suelta el contenedor y recoge su basura.
        if (currentPage) idleUnload.interval = currentPage === "toast" ? 2000 : 15000
        currentPage = ""
        progress = 0
        if (!session.testMode && content.item) idleUnload.restart()
    }
    Timer {
        id: idleUnload
        onTriggered: {
            if (!slot.wasOpen && !slot.currentPage && content.item) {
                content.source = ""
                // Con otro panel abierto la recogida podría cortar su animación.
                if (!slot.session.drawers.hasPanel) Qt.callLater(gc)
            }
        }
    }

    function restoreFocus(id) {
        if (!currentPage || closing || !focusOwner) return
        panels?.restoreFocus(id)
    }

    onRequestedPageChanged: syncRequested()
    onFocusOwnerChanged: if (focusOwner && pageActive) focusRequested()
    onVisibleChanged: if (visible && pageActive && focusOwner) focusRequested()
    Component.onCompleted: { initialized = true; syncRequested() }

    Connections {
        target: slot.session.drawers
        function onBlockedChanged() { slot.syncRequested() }
    }
    Connections {
        target: slot.panels
        function onImplicitWidthChanged() { slot.metricsChanged() }
        function onImplicitHeightChanged() { slot.metricsChanged() }
        function onPickingChanged() { slot.metricsChanged() }
        function onCenteredChanged() { slot.metricsChanged() }
    }

    NumberAnimation {
        id: openAnim
        target: slot
        property: "progress"
        to: 1
        duration: slot.reducedMotion ? 0 : 320
        easing.type: Easing.OutBack
        easing.overshoot: 0.8
        onFinished: slot.opened()
    }
    NumberAnimation {
        id: closeAnim
        target: slot
        property: "progress"
        to: 0
        duration: slot.reducedMotion ? 0 : 180
        easing.type: Easing.InCubic
        onFinished: slot.finishClose()
    }

    Loader {
        id: content
        x: 0
        y: slot.reducedMotion || !slot.viewData ? 0
            : slot.viewData.anchor === "top"
                ? -(1 - slot.progress) * Math.min(slot.height, 140)
                : (1 - slot.progress) * Math.min(slot.height, 120)
        width: slot.width
        height: slot.height
        focus: slot.focusOwner
        onLoaded: slot.metricsChanged()
    }
}
