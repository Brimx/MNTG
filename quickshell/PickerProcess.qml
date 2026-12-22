import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: service
    signal result(var request, var data)
    signal storageChanged()
    property string storageMonitor: ""

    function watchStorage(program) { storageMonitor = program }

    Process {
        command: [service.storageMonitor, "monitor"]
        running: !!service.storageMonitor
        stdout: SplitParser {
            onRead: line => {
                if (/Added |Removed |MountPoints|IdUsage|name-owner/.test(line)) service.storageChanged()
            }
        }
    }
    readonly property string script: Quickshell.env("MNTG_PICKERS") ?? ""
    property var reading: null
    function send(request) {
        if (!script.startsWith("/")) { result(request, null); return }
        if (reading) {
            reading.running = false
            reading = null
        }
        const job = worker.createObject(service, {request})
        if (["list", "preview", "catalog", "lyrics"].includes(request.action)) reading = job
        job.running = true
    }
    Component {
        id: worker
        Process {
            id: proc
            required property var request
            command: ["/usr/bin/python3", "-B", "-E", "-s", service.script]
            stdinEnabled: true
            onStarted: write(JSON.stringify(request) + "\n")
            stdout: StdioCollector {
                onStreamFinished: {
                    let reply = null
                    try { reply = JSON.parse(text) } catch (e) {}
                    if (service.reading === proc) service.reading = null
                    service.result(proc.request, reply?.ok ? reply.data : null)
                    proc.destroy()
                }
            }
        }
    }
}
