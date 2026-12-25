import QtQuick
import Quickshell.Io
QtObject {
    id: stats
    property string uptime: "—"
    property string ramText: "—"
    property int ramPct: 0
    property int diskPct: 0
    property Process dashStats: Process {
        command: [
            "sh", "-c",
            "up=$(awk '{m=int($1/60); h=int(m/60); r=m%60; if(h>0) printf \"%dh %dm\", h, r; else printf \"%dm\", r}' /proc/uptime); " +
            "ram=$(awk '/MemTotal:/{t=$2} /MemAvailable:/{a=$2} END{u=t-a; printf \"%.1f / %.1f GiB|%d\", u/1048576, t/1048576, (t>0 ? int(u*100/t) : 0)}' /proc/meminfo); " +
            "dk=$(df -P / | awk 'NR==2{gsub(/%/,\"\",$5); print $5}'); " +
            "printf '%s|%s|%s\\n' \"$up\" \"$ram\" \"$dk\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("|")
                if (parts.length >= 4) {
                    stats.uptime = parts[0] || "—"
                    stats.ramText = parts[1] || "—"
                    stats.ramPct = Math.max(0, Math.min(100, Number(parts[2]) || 0))
                    stats.diskPct = Math.max(0, Math.min(100, Number(parts[3]) || 0))
                }
            }
        }
    }
    property Timer timer: Timer {
        interval: 3000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!stats.dashStats.running) stats.dashStats.running = true
    }
}
