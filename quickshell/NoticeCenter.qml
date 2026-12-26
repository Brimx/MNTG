pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Controls.impl
import "."

FocusScope {
    id: center
    required property var store
    required property var session
    required property bool toast
    function critical(entry): bool { return !!entry && !!session.critical?.(entry.notice) }
    // Un crítico en pantalla no lo tapa el siguiente aviso. En No molestar el toast
    // solo puede mostrar críticos y apps exceptuadas.
    readonly property var latest: (toast && session.pinnedNotice
            ? store.items.find(entry => entry.notice === session.pinnedNotice) : null)
        ?? store.items.find(entry => !toast || !session.dnd || critical(entry)
            || (session.dndAllow ?? []).includes(entry.notice?.appName?.trim() || qsTr("Sistema"))) ?? null
    property var folded: []
    property bool confirming: false
    implicitHeight: toast ? popup.implicitHeight + 28 : Math.min(516, Math.max(206, list.contentHeight + 112))
    function fold(app) {
        folded = folded.includes(app) ? folded.filter(x => x !== app) : folded.concat([app])
    }
    Keys.onEscapePressed: event => {
        if (confirming) confirming = false
        else event.accepted = false
    }
    Column {
        id: popup
        x: 16; y: 12; width: parent.width - 32
        visible: center.toast && !!center.latest && !center.session.drawers?.locked
        Row {
            width: parent.width; spacing: 8
            Rectangle {
                width: 20; height: 20; radius: Ink.radiusSharp
                anchors.verticalCenter: parent.verticalCenter
                color: Ink.tile; border.color: Ink.line
                IconImage {
                    id: toastIcon
                    anchors.centerIn: parent; width: 14; height: 14
                    name: center.store.iconOf(center.latest?.notice)
                    fillMode: Image.PreserveAspectFit
                }
                LabelText {
                    anchors.centerIn: parent
                    visible: toastIcon.status !== Image.Ready
                    text: (center.latest?.notice?.appName || "S").slice(0, 1).toUpperCase()
                    font.family: Ink.bold.name; font.pixelSize: 10; color: Ink.accent
                }
            }
            LabelText {
                width: parent.width - 28; height: 22
                text: (center.latest?.notice?.appName || qsTr("Sistema"))
                    + (center.critical(center.latest) ? qsTr(" · Crítico") : "")
                color: center.critical(center.latest) ? Ink.alert : Ink.accent
                font.family: Ink.mono.name; font.pixelSize: 13
            }
        }
        NoticeCard {
            width: parent.width; entry: center.latest; toast: true
            critical: center.critical(center.latest)
            // Sin esto, el toast pasaría a mostrar el aviso anterior.
            onActionInvoked: center.session.drawers?.closePage
                ? center.session.drawers.closePage("toast") : center.session.page = ""
        }
    }
    HoverHandler {
        enabled: center.toast
        onHoveredChanged: center.session.holdToast?.(hovered)
    }
    Item {
        anchors.fill: parent; visible: !center.toast && !center.session.drawers?.locked
        Paper {
            width: parent.width; height: 54
            LabelText {
                id: heading
                objectName: "noticeHeading"
                x: 16; height: parent.height; font.family: Ink.notch.name; font.pixelSize: 22
                width: Math.max(0,Math.min(implicitWidth,quietToggle.x-countBadge.width-40))
                color: Ink.ink; text: qsTr("Notificaciones")
            }
            Rectangle {
                id: countBadge
                objectName: "noticeCount"
                x: heading.x+heading.width+10; y: 14; width: 44; height: 26; color: Ink.stamp
                LabelText { anchors.centerIn: parent; text: center.store.count; font.family: Ink.mono.name }
            }
            Toggle {
                id: quietToggle; objectName: "quietNotices"
                anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                onPaper: true
                active: center.session.dnd
                text: qsTr("No molestar")
                onClicked: center.session.quiet(center.session.dnd ? 0 : -1)
            }
        }
        ListView {
            id: list
            x: 14; y: 64; width: parent.width-28; height: Math.max(0, parent.height-y-48)
            clip: true; spacing: 12
            model: center.toast ? [] : center.store.groups
            ScrollBar.vertical: ScrollBar {}
            LabelText {
                anchors.centerIn: parent; visible: !list.count
                text: center.session.dnd ? qsTr("Sin notificaciones · No molestar activo") : qsTr("Sin notificaciones")
                color: Ink.muted
            }
            delegate: Column {
                id: group
                required property var modelData
                required property int index
                width: list.width-6; spacing: 6
                DashedDivider {
                    visible: group.index > 0
                    width: parent.width
                    tint: Ink.accent
                    dashLength: 7; gapLength: 5
                }
                Row {
                    width: parent.width; spacing: 8
                    AbstractButton {
                        id: toggle
                        width: parent.width-86; height: 32
                        objectName: "group-" + group.modelData.app
                        text: group.modelData.app
                        contentItem: Row {
                            spacing: 8
                            LabelText {
                                height: toggle.height
                                text: center.folded.includes(toggle.text) ? "›" : "⌄"
                                font.family: Ink.bold.name; color: toggle.visualFocus ? Ink.paper : Ink.accent
                            }
                            Rectangle {
                                width: 22; height: 22; radius: Ink.radiusSharp
                                anchors.verticalCenter: parent.verticalCenter
                                color: Ink.tile; border.color: Ink.line
                                IconImage {
                                    id: appIcon
                                    anchors.centerIn: parent; width: 15; height: 15
                                    name: group.modelData.icon ?? ""
                                    fillMode: Image.PreserveAspectFit
                                }
                                LabelText {
                                    anchors.centerIn: parent
                                    visible: appIcon.status !== Image.Ready
                                    text: (group.modelData.app || "S").slice(0, 1).toUpperCase()
                                    font.family: Ink.bold.name; font.pixelSize: 11; color: Ink.accent
                                }
                            }
                            LabelText {
                                height: toggle.height
                                width: Math.max(0, toggle.width - 48)
                                text: toggle.text + "  ·  " + group.modelData.entries.length
                                font.family: Ink.bold.name; color: toggle.visualFocus ? Ink.paper : Ink.accent
                            }
                        }
                        background: Rectangle { color: toggle.hovered || toggle.visualFocus ? Ink.hover : "transparent" }
                        onClicked: center.fold(text)
                    }
                    Tap {
                        compact: true; width: 78; text: qsTr("Quitar")
                        hint: qsTr("Descartar notificaciones de %1").arg(group.modelData.app)
                        onClicked: center.store.clear(group.modelData.app)
                    }
                }
                DashedDivider { width: parent.width; tint: Ink.line }
                Repeater {
                    model: center.folded.includes(group.modelData.app) ? [] : group.modelData.entries
                    Column {
                        id: entryBox
                        required property var modelData
                        required property int index
                        x: 10; width: group.width - 10; spacing: 6
                        DashedDivider {
                            visible: entryBox.index > 0
                            width: parent.width
                            tint: Ink.line
                            dashLength: 4; gapLength: 4
                        }
                        NoticeCard {
                            entry: entryBox.modelData; width: parent.width
                            critical: center.critical(entryBox.modelData)
                        }
                    }
                }
            }
        }
        Row {
            x: 12; anchors.bottom: parent.bottom; anchors.bottomMargin: 8
            width: parent.width-24; spacing: 4
            Tap {
                compact: true; width: 144
                text: center.confirming ? qsTr("Cancelar") : qsTr("Preferencias")
                onClicked: {
                    if (center.confirming) center.confirming = false
                    else center.session.openSettings("notifications")
                }
            }
            Item { width: parent.width-304; height: 1 }
            Tap {
                objectName: "clearNotices"; compact: true; width: 152; outlined: true
                enabled: center.store.count > 0
                text: center.confirming ? qsTr("Confirmar borrado") : qsTr("Borrar todo")
                tint: center.confirming ? Ink.alert : Ink.paper
                onClicked: {
                    if (center.confirming) center.store.clear()
                    center.confirming = !center.confirming
                }
            }
        }
    }
}
