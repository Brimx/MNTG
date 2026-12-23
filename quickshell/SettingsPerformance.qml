pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: root
    required property var desktop
    required property string page
    readonly property bool performancePage: page === "performance"
    property bool loading: false
    property string error: ""
    property var performance: null
    property string storageSelection: ""
    signal storageSelected(string selection)
    readonly property alias storagePanel: storageLoader.item
    property bool compactView: false
    property bool paused: false
    property var history: []
    property string networkName: ""
    property int generation: 0
    property var networks: [""]

    function record(s) {
        if (s && s.network?.interface !== sample?.network?.interface) {
            history = history.map(p => p && ({cpu:p.cpu, gpu:p.gpu, ram:p.ram}))
        }
        const point = s ? {cpu: s.cpu_percent, ram: s.ram?.percent, gpu: s.gpu_busy_percent,
                           rx: s.network?.rx_rate, tx: s.network?.tx_rate} : null
        history = history.slice(-59).concat([point])
    }

    function invalidate() {
        generation++
        loading = false
    }

    function togglePause() {
        paused = !paused
        invalidate()
        if (!paused) {
            if (history.length) record(null)
            refresh()
        }
    }
    readonly property var sample: performance && performance.available ? performance.sample : null
    readonly property var processes: performance && performance.available ? (performance.processes ?? []) : []
    readonly property var temperatures: sample && sample.temperatures ? sample.temperatures : []

    function fmtBytes(value) {
        if (typeof value !== "number" || !Number.isFinite(value) || value < 0) return "—"
        const units = ["B", "KiB", "MiB", "GiB", "TiB"]
        let amount = value
        let unit = 0
        while (amount >= 1024 && unit < units.length - 1) {
            amount /= 1024
            unit++
        }
        const digits = unit === 0 ? 0 : amount >= 10 ? 1 : 2
        return amount.toFixed(digits) + " " + units[unit]
    }

    function fmtPercent(value) {
        if (typeof value !== "number" || !Number.isFinite(value)) return "—"
        return (Math.round(value * 10) / 10) + "%"
    }

    function fmtRate(value) {
        if (typeof value !== "number" || !Number.isFinite(value) || value < 0) return "—"
        return fmtBytes(value) + "/s"
    }

    function fmtUptime(seconds) {
        if (typeof seconds !== "number" || !Number.isFinite(seconds) || seconds < 0) return "—"
        const total = Math.floor(seconds)
        const days = Math.floor(total / 86400)
        const hours = Math.floor(total % 86400 / 3600)
        const minutes = Math.floor(total % 3600 / 60)
        if (days > 0) return days + " d " + hours + " h"
        if (hours > 0) return hours + " h " + minutes + " min"
        return minutes + " min"
    }

    function refresh() {
        if (!visible || !performancePage || paused || root.loading || !worker.item) return
        root.loading = true
        worker.item.send({kind: "settings", action: "performance",
                          generation: generation, interface: networkName})
    }

    onPageChanged: {
        invalidate()
        paused = false
        history = []
        networkName = ""
        networks = [""]
        performance = null
        error = ""
        refresh()
    }
    onVisibleChanged: {
        if (visible) refresh()
        else {
            invalidate()
            if (history.length && !paused) record(null)
        }
    }
    Component.onCompleted: refresh()

    readonly property var metrics: {
        const s = root.sample
        if (!s) return []
        const ram = s.ram
        const temps = root.temperatures
        const hottest = temps.length
            ? temps.reduce((best, item) => typeof item.celsius === "number" && (!best || item.celsius > best) ? item.celsius : best, null)
            : null
        const battery = s.battery
        const network = s.network
        const disk = s.storage_root
        return [
            {label: qsTr("CPU"), series: "cpu", value: fmtPercent(s.cpu_percent),
                detail: typeof s.cpu_percent === "number" ? qsTr("Uso instantáneo") : qsTr("Primera lectura"),
                progress: typeof s.cpu_percent === "number" ? s.cpu_percent : -1},
            {label: qsTr("Memoria RAM"), series: "ram",
                value: ram ? fmtBytes(ram.used_bytes) + " / " + fmtBytes(ram.total_bytes) : "—",
                detail: ram ? fmtPercent(ram.percent) + qsTr(" en uso") : qsTr("Sin lectura"),
                progress: ram && typeof ram.percent === "number" ? ram.percent : -1},
            {label: qsTr("Temperatura máx."),
                value: typeof hottest === "number" ? hottest.toFixed(1) + " °C" : "—",
                detail: temps.length ? temps.slice(0, 2).map(item => item.label || item.name).join(" · ") : qsTr("Sin sensores"),
                progress: -1},
            {label: "GPU", series: "gpu", value: fmtPercent(s.gpu_busy_percent),
                detail: typeof s.gpu_busy_percent === "number" ? qsTr("Carga reportada") : qsTr("Sin telemetría"),
                progress: typeof s.gpu_busy_percent === "number" ? s.gpu_busy_percent : -1},
            {label: qsTr("Red"), value: network ? fmtRate(network.rx_rate) : "—",
                detail: network ? (network.interface || "—") + " · " + fmtRate(network.tx_rate) + " ↑" : qsTr("Sin interfaz"),
                progress: -1},
            {label: qsTr("Batería"),
                value: battery && typeof battery.percent === "number" ? Math.round(battery.percent) + "%" : "—",
                detail: battery ? [battery.status || "", typeof battery.power_w === "number" ? battery.power_w.toFixed(1) + " W" : ""].filter(Boolean).join(" · ") : qsTr("Sin batería"),
                progress: battery && typeof battery.percent === "number" ? battery.percent : -1},
            {label: qsTr("Raíz"), value: disk ? fmtPercent(disk.percent) : "—",
                detail: disk ? fmtBytes(disk.used_bytes) + " / " + fmtBytes(disk.total_bytes) : qsTr("Sin lectura"),
                progress: disk && typeof disk.percent === "number" ? disk.percent : -1},
            {label: qsTr("Actividad"), value: fmtUptime(s.uptime_seconds),
                detail: qsTr("Tiempo encendido"), progress: -1}
        ]
    }

    Connections {
        target: worker.item
        function onResult(req, data) {
            if (!req || req.generation !== root.generation || req.kind !== "settings") return
            if (!root.performancePage || req.action !== "performance") return
            root.loading = false
            root.record(data?.available ? data.sample : null)
            if (!data) {
                root.performance = null
                root.error = qsTr("No se pudo consultar el estado del sistema.")
                return
            }
            root.performance = data
            const names = ["", ...(root.sample?.interfaces ?? [])]
            if (names.length !== root.networks.length || names.some((v,i) => v !== root.networks[i]))
                root.networks = names
            if (data.available && root.networkName && !root.networks.includes(root.networkName)) {
                root.networkName = ""
                root.refresh()
                return
            }
            root.error = data.available ? "" : qsTr("Rendimiento no disponible en esta sesión.")
        }
    }
    Timer {
        interval: 1000; repeat: true
        running: root.visible && root.performancePage && !root.paused && !root.loading
        onTriggered: root.refresh()
    }
    Loader { id: worker; objectName: "metricsWorker"; sourceComponent: root.desktop.pickerService }

    Loader {
        id: storageLoader
        anchors.fill: parent
        active: !root.performancePage
        sourceComponent: SettingsStorage {
            desktop: root.desktop
            remembered: root.storageSelection
            onSelected: selection => root.storageSelected(selection)
        }
    }

    ScrollView {
        id: area
        visible: root.performancePage
        anchors.fill: parent; clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        Column {
            width: area.availableWidth
            spacing: 12
            Row {
                width: parent.width; spacing: 8
                LabelText {
                    visible: parent.width >= 540
                    width: Math.max(0, parent.width - 292); height: 38
                    text: root.compactView ? (root.paused ? qsTr("En pausa") : qsTr("Últimas 60 lecturas"))
                         : qsTr("Rendimiento del sistema")
                    font.family: Ink.bold.name; font.pixelSize: 20
                }
                ComboBox {
                    id: networkChoice
                    objectName: "performanceNetwork"
                    visible: root.performancePage
                    width: parent.width < 540 ? parent.width - 120 : 164; height: 38
                    enabled: !root.paused && count > 1
                    Accessible.name: qsTr("Interfaz de red")
                    model: root.networks.map(name => name || qsTr("Automática"))
                    currentIndex: Math.max(0, root.networks.indexOf(root.networkName))
                    contentItem: LabelText {
                        leftPadding: 8
                        text: qsTr("Red · %1").arg(networkChoice.currentText)
                    }
                    font.family: Ink.regular.name; font.pixelSize: 14
                    background: Rectangle {
                        color: Ink.tile
                        border.color: networkChoice.visualFocus ? Ink.focusColor : Ink.lineControl
                        radius: Ink.radiusSharp
                    }
                    delegate: ItemDelegate {
                        id: netOpt
                        required property var modelData
                        required property int index
                        width: networkChoice.width; height: 34
                        background: Rectangle { color: netOpt.hovered || netOpt.index === networkChoice.highlightedIndex ? Ink.tile : Ink.ink }
                        contentItem: LabelText { leftPadding: 10; text: String(netOpt.modelData); font.family: Ink.regular.name; font.pixelSize: 13 }
                    }
                    indicator: LabelText { x: parent.width - 20; height: parent.height; text: "⌄" }
                    onActivated: index => {
                        root.invalidate()
                        root.networkName = root.networks[index]
                        root.refresh()
                    }
                }
                Tap {
                    objectName: "performancePause"
                    visible: root.performancePage
                    width: 112; outlined: true; selected: root.paused
                    text: root.paused ? qsTr("Reanudar") : qsTr("Pausar")
                    onClicked: root.togglePause()
                }

            }
            LabelText {
                width: parent.width; wrapMode: Text.Wrap; color: Ink.muted; font.pixelSize: 13
                visible: !root.compactView
                text: (root.paused ? qsTr("En pausa") : qsTr("En vivo")) + qsTr(" · Últimas 60 lecturas de CPU, RAM y GPU · Escala de 0 a 100 %")
            }
            LabelText {
                visible: !!root.error; width: parent.width; wrapMode: Text.Wrap
                color: Ink.alert; text: root.error
            }

            Loader {
                width: parent.width
                active: root.compactView && !!root.sample
                visible: active
                sourceComponent: OverviewPerformance { monitor: root }
            }
            Column {
                visible: root.performancePage && !root.compactView
                width: parent.width; spacing: 12
                Grid {
                    id: metricGrid
                    width: parent.width; columns: width < 550 ? 1 : 2; columnSpacing: 8; rowSpacing: 8
                    Repeater {
                        model: root.compactView ? [] : root.metrics
                        InkSurface {
                            required property var modelData
                            width: metricGrid.columns === 1 ? metricGrid.width : (metricGrid.width - metricGrid.columnSpacing) / 2
                            height: 98
                            PerformanceHistory {
                                visible: !!modelData.series
                                anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 11
                                width: Math.min(128, parent.width * .44); height: 16
                                history: visible ? root.history : []
                                metric: modelData.series ?? ""
                            }
                            baseColor: Ink.tile
                            border.color: Ink.line; radius: Ink.radiusSharp
                            Column {
                                anchors.fill: parent; anchors.margins: 11; spacing: 3
                                LabelText {
                                    width: modelData.series ? parent.width * .5 : parent.width; height: 16; color: Ink.muted
                                    text: modelData.label; font.family: Ink.mono.name
                                    font.pixelSize: 11; font.letterSpacing: 1.1
                                }
                                LabelText {
                                    width: parent.width; height: 28; text: modelData.value
                                    font.family: Ink.notch.name; font.pixelSize: 22
                                }
                                LabelText {
                                    width: parent.width; height: 16; text: modelData.detail
                                    color: Ink.muted; font.pixelSize: 12
                                }
                                Item {
                                    width: parent.width; height: 4; visible: modelData.progress >= 0
                                    Rectangle { anchors.fill: parent; color: Ink.line }
                                    Rectangle {
                                        width: parent.width * Math.max(0, Math.min(1, modelData.progress / 100))
                                        height: parent.height; color: Ink.accent
                                    }
                                }
                            }
                        }
                    }
                }
                LabelText {
                    visible: root.temperatures.length > 0; width: parent.width
                    text: qsTr("Sensores de temperatura")
                    font.family: Ink.bold.name; font.pixelSize: 18
                }
                Repeater {
                    model: root.compactView ? [] : root.temperatures
                    Item {
                        required property var modelData
                        width: parent.width; height: 30
                        LabelText {
                            width: parent.width * .62; height: parent.height
                            text: (modelData.name || "—") + (modelData.label ? " · " + modelData.label : "")
                        }
                        LabelText {
                            anchors.right: parent.right; width: parent.width * .34; height: parent.height
                            horizontalAlignment: Text.AlignRight; font.family: Ink.mono.name
                            color: Ink.muted
                            text: typeof modelData.celsius === "number" ? modelData.celsius.toFixed(1) + " °C" : "—"
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom; width: parent.width
                            height: Ink.rowDividerWidth; color: Ink.rowDivider
                        }
                    }
                }
                LabelText {
                    visible: root.processes.length > 0; width: parent.width
                    text: qsTr("Procesos con más memoria")
                    font.family: Ink.bold.name; font.pixelSize: 18
                }
                Repeater {
                    model: root.compactView ? [] : root.processes
                    Item {
                        required property var modelData
                        width: parent.width; height: 30
                        LabelText {
                            width: parent.width * .62; height: parent.height
                            text: modelData.name || "—"
                        }
                        LabelText {
                            anchors.right: parent.right; width: parent.width * .34; height: parent.height
                            horizontalAlignment: Text.AlignRight; font.family: Ink.mono.name
                            color: Ink.muted
                            text: (modelData.pid !== undefined ? "#" + modelData.pid + " · " : "") + fmtBytes(modelData.rss_bytes)
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom; width: parent.width
                            height: Ink.rowDividerWidth; color: Ink.rowDivider
                        }
                    }
                }
            }

        }
    }
}
