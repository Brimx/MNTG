pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Controls.impl
import "."

Row {
    id: tray
    required property var model
    property Component platformMenu: null
    required property bool locked
    required property real availableWidth
    property bool expanded: false
    readonly property int cellSize: toggle.width

    visible: !locked && items.count > 0 && availableWidth >= cellSize * 2
    onVisibleChanged: if (!visible) expanded = false

    Tap {
        id: toggle
        objectName: "trayToggle"
        compact: true
        showTooltip: false
        text: tray.expanded ? "‹" : "›"
        hint: tray.expanded ? qsTr("Ocultar bandeja del sistema") : qsTr("Mostrar bandeja del sistema")
        selected: tray.expanded
        onClicked: tray.expanded = !tray.expanded
    }

    Flickable {
        id: viewport
        readonly property real targetWidth: tray.expanded
            ? Math.max(0, Math.min(iconRow.width, tray.availableWidth - tray.cellSize))
            : 0
        visible: width > 0
        width: targetWidth
        opacity: tray.expanded ? 1 : 0
        height: toggle.height
        contentWidth: iconRow.width
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        Behavior on width {
            enabled: Ink.motion > 0
            NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
        }
        Behavior on opacity {
            enabled: Ink.motion > 0
            NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
        }

        Row {
            id: iconRow
            Repeater {
                id: items
                model: tray.model

                Tap {
                    id: button
                    required property var modelData
                    required property int index
                    objectName: "trayItem" + index
                    property var nativeMenu: null
                    readonly property Menu demoMenu: previewMenu.item as Menu
                    compact: true
                    showTooltip: false
                    width: tray.cellSize
                    hint: modelData.tooltipTitle || modelData.title || modelData.id
                    symbol: appIcon.status === Image.Ready ? "" : modelData.fallbackSymbol ?? "\ue3d4"
                    selected: nativeMenu?.visible === true || demoMenu?.visible === true
                    onClicked: {
                        if (modelData.onlyMenu) showContextMenu()
                        else modelData.activate()
                    }
                    onVisibleChanged: {
                        if (!visible) {
                            nativeMenu?.close()
                            demoMenu?.close()
                        }
                    }
                    onActiveFocusChanged: {
                        if (!activeFocus) return
                        if (x < viewport.contentX) viewport.contentX = x
                        else if (x + width > viewport.contentX + viewport.width)
                            viewport.contentX = x + width - viewport.width
                    }
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Menu
                            || (event.key === Qt.Key_F10 && event.modifiers & Qt.ShiftModifier)) {
                            showContextMenu()
                            event.accepted = true
                        }
                    }

                    function showContextMenu() {
                        if (!modelData.hasMenu) {
                            modelData.secondaryActivate()
                            return
                        }
                        if (demoMenu) {
                            demoMenu.open()
                            return
                        }
                        if (!nativeMenu && tray.platformMenu)
                            nativeMenu = tray.platformMenu.createObject(button, {trigger: button, sourceItem: modelData})
                        nativeMenu?.open()
                    }

                    IconImage {
                        id: appIcon
                        anchors.centerIn: parent
                        width: 18; height: 18
                        sourceSize.width: width; sourceSize.height: height
                        name: button.modelData.iconName ?? ""
                        source: button.modelData.icon ?? ""
                        fillMode: Image.PreserveAspectFit
                    }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.RightButton | Qt.MiddleButton
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) button.showContextMenu()
                            else button.modelData.secondaryActivate()
                        }
                        onWheel: wheel => {
                            const delta = wheel.angleDelta
                            if (delta.x || delta.y)
                                button.modelData.scroll(delta.y || delta.x, !delta.y)
                            else wheel.accepted = false
                        }
                    }
                    Loader {
                        id: previewMenu
                        active: button.modelData.hasMenu && !!button.modelData.demoActions
                        sourceComponent: Menu {
                            objectName: "trayDemoMenu"
                            parent: button
                            y: button.height
                            Repeater {
                                model: button.modelData.demoActions
                                MenuItem {
                                    required property string modelData
                                    text: modelData
                                    font.family: Ink.regular.name
                                    font.pixelSize: 13
                                    onTriggered: button.modelData.choose(text)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
