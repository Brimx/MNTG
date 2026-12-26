import QtQuick
import Quickshell
import Quickshell.Io

// Una consulta de letra por proceso: `mntg-daemon lyrics`.
Item {
    id: service
    signal result(var request, var data)
    property var job: null
    function cancel() {
        if (!job) return
        const old = job
        job = null
        old.running = false
        old.destroy()
    }
    function send(request) {
        cancel()
        job = worker.createObject(service, {request})
        job.running = true
    }
    Component {
        id: worker
        Process {
            id: proc
            required property var request
            command: [Quickshell.env("MNTG_DAEMON"), "lyrics"]
            stdinEnabled: true
            onStarted: write(JSON.stringify(request) + "\n")
            stdout: StdioCollector {
                onStreamFinished: {
                    if (service.job !== proc) return
                    let data = null
                    try { data = JSON.parse(text) } catch (e) {}
                    service.job = null
                    service.result(proc.request, data)
                    proc.destroy()
                }
            }
        }
    }
}
