pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: calendar
    objectName: "calendarPane"
    required property date localDate
    signal navigated()
    readonly property var localeEs: Qt.locale("es")
    property date today: new Date()
    property date selected: today
    readonly property bool wide: width >= 400
    readonly property date first: new Date(selected.getFullYear(), selected.getMonth(), 1, 12)
    readonly property int offset: (first.getDay() + 6) % 7

    function equalDay(a, b) {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth()
               && a.getDate() === b.getDate()
    }
    function updateToday(now) {
        if (equalDay(today, now)) return
        const follow = equalDay(selected, today)
        today = now
        if (follow) selected = today
    }
    onLocalDateChanged: updateToday(localDate)
    function choose(date) {
        if (date.getFullYear() < 100 || date.getFullYear() > 9999) return
        navigated()
        selected = date
        forceActiveFocus(Qt.ShortcutFocusReason)
    }
    function shiftDays(n) {
        choose(new Date(selected.getFullYear(), selected.getMonth(), selected.getDate() + n, 12))
    }
    function shiftMonth(n) {
        const year = selected.getFullYear(), month = selected.getMonth() + n
        const last = new Date(year, month + 1, 0, 12).getDate()
        choose(new Date(year, month, Math.min(last, selected.getDate()), 12))
    }
    Keys.onPressed: event => {
        const weekday = (selected.getDay() + 6) % 7
        const jump = event.modifiers & Qt.ShiftModifier ? 12 : 1
        switch (event.key) {
        case Qt.Key_Left: shiftDays(-1); break
        case Qt.Key_Right: shiftDays(1); break
        case Qt.Key_Up: shiftDays(-7); break
        case Qt.Key_Down: shiftDays(7); break
        case Qt.Key_Home: shiftDays(-weekday); break
        case Qt.Key_End: shiftDays(6-weekday); break
        case Qt.Key_PageUp: shiftMonth(-jump); break
        case Qt.Key_PageDown: shiftMonth(jump); break
        default: return
        }
        event.accepted = true
    }

    Paper {
        visible: calendar.wide
        width: 130; height: parent.height
        Rectangle { width: parent.width; height: 6; color: Ink.stamp }
        LabelText {
            y: 26; width: parent.width; horizontalAlignment: Text.AlignHCenter
            text: calendar.localeEs.toString(calendar.selected, "dddd").toUpperCase()
            font.family: Ink.mono.name; font.letterSpacing: 1.2; color: Ink.ink
        }
        LabelText {
            anchors.centerIn: parent; anchors.verticalCenterOffset: -29
            text: calendar.localeEs.toString(calendar.selected,"dd")
            font.family: Ink.notch.name; font.pixelSize: 84; color: Ink.stamp
        }
        LabelText {
            y: parent.height * .59; width: parent.width; horizontalAlignment: Text.AlignHCenter
            text: calendar.localeEs.toString(calendar.selected, "MMMM")
            font.family: Ink.bold.name; font.pixelSize: 18; color: Ink.ink
        }
        Rectangle { x: 14; width: parent.width - 28; y: parent.height - 66; height: 1; color: Ink.paperCanto }
        LabelText {
            anchors.bottom: parent.bottom; height: 66; width: parent.width; horizontalAlignment: Text.AlignHCenter
            text: calendar.localeEs.toString(calendar.selected, "yyyy")
            font.family: Ink.mono.name; font.pixelSize: 18; color: Ink.ink
        }
    }
    Item {
        x: calendar.wide ? 146 : 0; width: parent.width - x; height: parent.height
        LabelText {
            height: 32; width: parent.width - actions.width
            text: calendar.localeEs.toString(calendar.selected, "MMM yyyy").toUpperCase()
            font.family: Ink.bold.name; font.pixelSize: 17
        }
        Row {
            id: actions
            anchors.right: parent.right; spacing: 4
            Tap { compact: true; text: "‹"; hint: qsTr("Mes anterior"); onClicked: calendar.shiftMonth(-1) }
            Tap { objectName: "today"; compact: true; outlined: true; text: qsTr("Hoy"); onClicked: calendar.choose(calendar.today) }
            Tap { compact: true; text: "›"; hint: qsTr("Mes siguiente"); onClicked: calendar.shiftMonth(1) }
        }
        Grid {
            id: month
            y: 42; columns: 7; width: parent.width
            Repeater {
                model: ["L", "M", "X", "J", "V", "S", "D"]
                LabelText {
                    required property string modelData
                    width: month.width/7; height: 26; horizontalAlignment: Text.AlignHCenter
                    text: modelData; color: Ink.muted; font.family: Ink.mono.name; font.pixelSize: 12
                }
            }
            Repeater {
                model: 42
                AbstractButton {
                    id: day
                    required property int index
                    readonly property date dateValue: new Date(calendar.first.getFullYear(),
                        calendar.first.getMonth(), index + 1 - calendar.offset, 12)
                    readonly property bool chosen: calendar.equalDay(dateValue, calendar.selected)
                    readonly property bool current: calendar.equalDay(dateValue, calendar.today)
                    objectName: "calendarDay-" + index
                    width: month.width/7; height: (calendar.height-68)/6
                    focusPolicy: chosen ? Qt.StrongFocus : Qt.NoFocus
                    Accessible.name: calendar.localeEs.toString(dateValue, "dddd d MMMM yyyy") + (current ? qsTr(", hoy") : "")
                    Accessible.selected: chosen
                    onClicked: calendar.choose(dateValue)
                    background: Item {
                        Rectangle {
                            anchors.centerIn: parent; width: parent.width-4; height: parent.height-4
                            radius: Ink.radiusSharp
                            color: day.chosen ? Ink.stamp : day.hovered ? Ink.hover : "transparent"
                            border.width: day.visualFocus || (day.chosen && calendar.activeFocus) ? 2 : 0
                            border.color: Ink.focusColor
                        }
                        Rectangle {
                            visible: day.current
                            anchors.horizontalCenter: parent.horizontalCenter; y: parent.height-8
                            width: 12; height: 2; color: day.chosen ? Ink.paper : Ink.accent
                        }
                    }
                    contentItem: LabelText {
                        horizontalAlignment: Text.AlignHCenter
                        text: day.dateValue.getDate()
                        color: day.chosen || day.dateValue.getMonth() === calendar.selected.getMonth() ? Ink.paper : Ink.muted
                        font.family: day.chosen ? Ink.bold.name : Ink.regular.name
                        font.pixelSize: 16
                    }
                }
            }
        }
    }
}
