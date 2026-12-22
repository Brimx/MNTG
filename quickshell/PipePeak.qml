import QtQuick
import Quickshell.Services.Pipewire

Item {
    id: root
    readonly property var stream: parent?.stream ?? null
    readonly property var candidates: stream ? Pipewire.nodes.values.filter(n =>
        (stream.nodeId != null && stream.nodeId !== "" ?
        n.id === Number(stream.nodeId) : !!stream.node && n.name === stream.node)) : []
    PwObjectTracker { objects: root.candidates }
    readonly property PwNode output: {
        if (!stream) return Pipewire.defaultAudioSink
        const matches = candidates.filter(n => n.ready && n.type === PwNodeType.AudioOutStream && (stream.serial ?
            String(n.properties["object.serial"]) === String(stream.serial) : n.name === stream.node))
        return matches.length === 1 ? matches[0] : null
    }
    PwNodePeakMonitor {
        id: monitor
        enabled: !!root.output && root.visible
        node: enabled ? root.output : null
    }
    readonly property real level: monitor.enabled && monitor.peaks.length ? Math.min(1, Math.max(0, monitor.peak)) : -1
}
