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
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") ?? ""
    readonly property bool useSocket: Quickshell.env("MNTG_TEST") !== "1" && runtimeDir.startsWith("/")
    readonly property string socketPath: useSocket ? (runtimeDir + "/mntg-pickers.sock") : ""
    property var reading: null
    function send(request) {
        if (!script.startsWith("/")) { result(request, null); return }
        if (reading) {
            if (reading.connected !== undefined) {
                reading.cancelled = true
                reading.connected = false
            }
            else reading.running = false
            reading = null
        }
        if (useSocket) {
            const job = socketWorker.createObject(service, {request})
            if (["list", "preview", "catalog", "lyrics"].includes(request.action)) reading = job
            job.connected = true
            return
        }
        sendProcess(request)
    }
    function sendProcess(request) {
        const job = worker.createObject(service, {request})
        if (["list", "preview", "catalog", "lyrics"].includes(request.action)) reading = job
        job.running = true
    }
    Component {
        id: socketWorker
        Socket {
            id: sock
            required property var request
            property bool sent: false
            property bool replied: false
            property bool cancelled: false
            path: service.socketPath
            // Sin respuesta: la petición pasa a un proceso propio, salvo que otra la haya sustituido.
            function lost() {
                if (replied) return
                replied = true
                if (service.reading === sock) service.reading = null
                const req = request, retry = !cancelled
                sock.destroy()
                if (retry) service.sendProcess(req)
            }
            // Si el socket no existe, connectionStateChanged no llega a emitirse.
            onError: if (!connected) lost()
            onConnectionStateChanged: {
                if (connected && !sent) {
                    sent = true
                    write(JSON.stringify(request) + "\n")
                } else if (!connected) lost()
            }
            parser: SplitParser {
                onRead: line => {
                    if (sock.replied) return
                    sock.replied = true
                    let reply = null
                    try { reply = JSON.parse(line) } catch (e) {}
                    if (service.reading === sock) service.reading = null
                    service.result(sock.request, reply?.ok ? reply.data : null)
                    sock.connected = false
                    sock.destroy()
                }
            }
        }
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
