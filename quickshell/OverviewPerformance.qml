pragma ComponentBehavior: Bound
import QtQuick
import "."

Column {
    id: overview
    required property var monitor
    readonly property var reading: monitor.sample
    readonly property var net: reading?.network
    readonly property real scale: Math.max(1, ...monitor.history.map(p => Math.max(p?.rx ?? 0, p?.tx ?? 0)))
    readonly property bool wide: width >= 430
    spacing: 14

    Grid {
        width: parent.width; columns: overview.wide ? 2 : 1; spacing: 24
        Column {
            width: overview.wide ? (parent.width - 24) * .56 : parent.width
            spacing: 12
            Repeater {
                model: ["cpu", "gpu"]
                Item {
                    id: load
                    required property string modelData
                    readonly property bool cpu: modelData === "cpu"
                    readonly property var value: cpu ? overview.reading?.cpu_percent : overview.reading?.gpu_busy_percent
                    width: parent.width; height: 72
                    LabelText {
                        text: load.modelData.toUpperCase(); color: Ink.muted
                        font.family: Ink.mono.name
                    }
                    LabelText {
                        y: 20; text: overview.monitor.fmtPercent(load.value)
                        font.family: Ink.notch.name; font.pixelSize: 30
                    }
                    Rectangle {
                        x: 108; width: parent.width - x; height: parent.height
                        color: Ink.ink
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                y: (index+1)*18; width: parent.width; height: 1; color: Ink.line
                            }
                        }
                        PerformanceHistory {
                            anchors.fill: parent; history: overview.monitor.history
                            metric: load.modelData; stroke: load.cpu ? Ink.accent : Ink.paper
                        }
                        LabelText {
                            visible: !Number.isFinite(load.value)
                            anchors.centerIn: parent; text: qsTr("Sin lectura"); color: Ink.muted
                        }
                    }
                }
            }
        }
        Column {
            width: overview.wide ? (parent.width - 24) * .44 : parent.width
            spacing: 12
            Repeater {
                model: [qsTr("Memoria RAM"), qsTr("Disco raíz")]
                Item {
                    id: capacity
                    required property string modelData
                    required property int index
                    readonly property var source: index ? overview.reading?.storage_root : overview.reading?.ram
                    width: parent.width; height: 72
                    LabelText { text: capacity.modelData; font.family: Ink.bold.name; font.pixelSize: 16 }
                    LabelText {
                        anchors.right: parent.right; text: overview.monitor.fmtPercent(capacity.source?.percent)
                        font.family: Ink.mono.name; color: Ink.accent
                    }
                    Row {
                        y: 27; width: parent.width; spacing: 3
                        Repeater {
                            model: 32
                            Rectangle {
                                required property int index
                                width: (parent.width-93)/32; height: 13; color: Ink.line
                                Rectangle {
                                    height: parent.height; color: Ink.stock
                                    width: parent.width * Math.max(0, Math.min(1, (capacity.source?.percent ?? 0)*.32 - index))
                                }
                            }
                        }
                    }
                    LabelText {
                        y: 48; color: Ink.muted
                        text: qsTr("%1 de %2").arg(overview.monitor.fmtBytes(capacity.source?.used_bytes))
                              .arg(overview.monitor.fmtBytes(capacity.source?.total_bytes))
                    }
                }
            }
        }
    }
    FadeHairline { width: parent.width }
    Row {
        width: parent.width; height: 68; spacing: 16
        Column {
            width: Math.min(135, parent.width * .23); spacing: 6
            LabelText { text: qsTr("Red"); font.family: Ink.bold.name; font.pixelSize: 18 }
            LabelText { width: parent.width; text: overview.net?.interface || "—"; color: Ink.muted }
        }
        Column {
            width: parent.width - x; spacing: 4
            Repeater {
                model: ["rx", "tx"]
                Item {
                    id: traffic
                    required property string modelData
                    readonly property bool down: modelData === "rx"
                    width: parent.width; height: 30
                    Rectangle { anchors.fill: trace; color: Ink.ink }
                    PerformanceHistory {
                        id: trace
                        width: Math.max(0, parent.width - 158); height: parent.height
                        history: overview.monitor.history; metric: traffic.modelData
                        maximum: overview.scale; stroke: traffic.down ? Ink.accent : Ink.paper
                    }
                    LabelText {
                        anchors.right: parent.right; height: parent.height; font.family: Ink.mono.name
                        text: (traffic.down ? "↓ " : "↑ ") + overview.monitor.fmtRate(
                              traffic.down ? overview.net?.rx_rate : overview.net?.tx_rate)
                    }
                }
            }
        }
    }
    Paper {
        width: parent.width; height: 54
        Row {
            x: 14; height: parent.height; spacing: 12
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 44; height: 20; color: "transparent"; border.width: 2; border.color: Ink.ink
                Rectangle { x: 44; y: 6; width: 3; height: 8; color: Ink.ink }
                Rectangle {
                    x: 4; y: 4; height: 12; width: 36 * Math.min(1, Math.max(0, (overview.reading?.battery?.percent ?? 0)/100))
                    color: Ink.ink
                }
            }
            LabelText {
                height: parent.height; font.family: Ink.notch.name; font.pixelSize: 21; color: Ink.ink
                text: overview.monitor.fmtPercent(overview.reading?.battery?.percent)
            }
            LabelText {
                height: parent.height; color: Ink.ink; width: Math.max(0, overview.width - 325)
                text: overview.monitor.metrics[5]?.detail ?? ""
            }
        }
        LabelText {
            anchors.right: parent.right; anchors.rightMargin: 14; height: parent.height
            font.family: Ink.mono.name; color: Ink.ink
            text: qsTr("Máx. %1").arg(overview.monitor.metrics[2]?.value ?? "—")
        }
    }
}
