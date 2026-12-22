pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

Column {
    id: forecast
    required property var report
    readonly property var current: report?.reading?.current ?? ({})
    readonly property var hourly: report?.reading?.hourly ?? ({})
    readonly property var daily: report?.reading?.daily ?? ({})
    readonly property var values: (hourly.temperature ?? []).filter(v => Number.isFinite(v))
    readonly property real low: values.length ? Math.min(...values) : 0
    readonly property real high: values.length ? Math.max(...values) : 1
    property int cursor: 0
    spacing: 8
    function value(n, unit = "°") { return Number.isFinite(n) ? Math.round(n) + unit : "—" }
    function condition(code) {
        if (!Number.isFinite(code)) return "—"
        if (code === 0) return qsTr("Despejado")
        if (code === 1) return qsTr("Casi despejado")
        if (code === 2) return qsTr("Parcialmente nublado")
        if (code === 3) return qsTr("Nublado")
        if (code === 45 || code === 48) return qsTr("Niebla")
        if (code >= 51 && code <= 57) return qsTr("Llovizna")
        if (code >= 61 && code <= 67) return qsTr("Lluvia")
        if ((code >= 71 && code <= 77) || [85,86].includes(code)) return qsTr("Nieve")
        if (code >= 80 && code <= 82) return qsTr("Chubascos")
        if ([95,96,99].includes(code)) return qsTr("Tormenta")
        return "—"
    }
    function weekday(s) {
        const date = new Date(s + "T12:00:00")
        return isNaN(date.getTime()) ? "—" : Qt.locale("es").toString(date, "ddd")
    }

    Paper {
        width: parent.width; height: 92
        LabelText {
            x: 12; height: parent.height; width: 125
            text: forecast.value(forecast.current.temperature)
            font.family: Ink.notch.name; font.pixelSize: 60; color: Ink.ink
        }
        Column {
            x: 139; width: parent.width-x-10; anchors.verticalCenter: parent.verticalCenter; spacing: 3
            LabelText {
                width: parent.width; font.family: Ink.bold.name; font.pixelSize: 19; color: Ink.ink
                text: forecast.condition(forecast.current.code)
            }
            LabelText {
                width: parent.width; color: Ink.ink; font.pixelSize: 13
                text: qsTr("Sensación %1 · Humedad %2").arg(forecast.value(forecast.current.apparent)).arg(forecast.value(forecast.current.humidity,"%"))
            }
            LabelText {
                width: parent.width; color: Ink.ink; font.pixelSize: 13
                text: qsTr("Viento %1").arg(forecast.value(forecast.current.wind, " km/h"))
            }
        }
    }
    LabelText {
        width: parent.width; font.pixelSize: 13
        color: forecast.report.stale ? Ink.alert : Ink.muted
        text: (forecast.report.stale ? qsTr("Datos antiguos") : qsTr("Hora de la localidad")) + " · "
              + (forecast.current.time ?? "—").replace("T", " ") + " · °C"
    }
    Item {
        id: graph
        width: parent.width; height: 128; activeFocusOnTab: true
        readonly property int count: Math.min(24, forecast.hourly.time?.length ?? 0)
        readonly property int pos: Math.max(0, Math.min(count-1, forecast.cursor))
        Accessible.name: heading.text
        Keys.onLeftPressed: forecast.cursor = Math.max(0, pos-1)
        Keys.onRightPressed: forecast.cursor = Math.min(count-1, pos+1)
        LabelText {
            id: heading; width: parent.width; height: 22
            text: !graph.count ? qsTr("Sin pronóstico horario") :
                qsTr("%1    %2    ·    Probabilidad de precipitación %3")
                    .arg(forecast.hourly.time[graph.pos].slice(11,16))
                    .arg(forecast.value(forecast.hourly.temperature?.[graph.pos]))
                    .arg(forecast.value(forecast.hourly.precipitation?.[graph.pos], "%"))
        }
        Canvas {
            id: chart
            y: 28; height: 74; width: parent.width
            property var series: forecast.hourly
            property color pen: graph.activeFocus ? Ink.paper : Ink.accent
            onSeriesChanged: requestPaint()
            onPenChanged: requestPaint()
            onPaint: {
                const g = getContext("2d")
                g.clearRect(0,0,width,height)
                if (!graph.count) return
                const step = width / graph.count
                let gap = true
                g.lineWidth = 2.5
                g.strokeStyle = pen
                g.fillStyle = Ink.accentHalo
                g.beginPath()
                for (let i=0; i<graph.count; i++) {
                    const t = series.temperature?.[i]
                    if (!Number.isFinite(t)) { gap = true; continue }
                    const x = (i+.5)*step
                    const y = height-10-(height-18)*(t-forecast.low)/Math.max(1,forecast.high-forecast.low)
                    if (gap) g.moveTo(x,y)
                    else g.lineTo(x,y)
                    gap = false
                    g.fillRect(x-step*.43,y+4,step*.86,height-y-4)
                }
                g.stroke()
            }
        }
        Rectangle {
            visible: !!graph.count; x: (graph.pos+.5)*graph.width/Math.max(1,graph.count)
            y: chart.y; height: chart.height; width: 1; color: Ink.paper
        }
        Row {
            y: 106; width: parent.width
            Repeater {
                model: Math.ceil(graph.count/4)
                LabelText {
                    required property int index
                    width: graph.width*4/Math.max(1,graph.count); color: Ink.muted
                    font.family: Ink.mono.name; font.pixelSize: 12
                    text: forecast.hourly.time[index*4].slice(11,16)
                }
            }
        }
        MouseArea {
            anchors.fill: parent; hoverEnabled: true
            onPositionChanged: mouse => forecast.cursor = Math.min(graph.count-1, Math.floor(mouse.x/width*graph.count))
            onClicked: graph.forceActiveFocus()
        }
    }
    FadeHairline { width: parent.width }
    Row {
        width: parent.width
        Repeater {
            model: forecast.daily.time ?? []
            Column {
                id: day
                required property int index
                required property string modelData
                width: forecast.width/7; spacing: 4
                LabelText { width: parent.width; horizontalAlignment: Text.AlignHCenter; color: Ink.muted; text: forecast.weekday(day.modelData) }
                LabelText { width: parent.width; horizontalAlignment: Text.AlignHCenter; font.family: Ink.bold.name; font.pixelSize: 18; text: forecast.value(forecast.daily.maximum?.[day.index]) }
                LabelText { width: parent.width; horizontalAlignment: Text.AlignHCenter; color: Ink.accent; text: forecast.value(forecast.daily.minimum?.[day.index]) }
                HoverHandler { id: hover }
                ToolTip.visible: hover.hovered
                ToolTip.text: forecast.condition(forecast.daily.code?.[day.index])
            }
        }
    }
}
