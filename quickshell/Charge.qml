import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: charge
    visible: false

    property int limit: -1
    property bool available: false
    readonly property bool busy: starting || backend.running
    property string message: ""

    property bool starting: false
    readonly property string script: Quickshell.env("MNTG_CHARGE") || ""

    function refresh(): void {
        if (!script.startsWith("/") || busy)
            return;
        starting = true;
        backend.exec(["/usr/bin/python3", "-B", "-E", "-s", script, "status"]);
    }

    function applyLimit(value: var): void {
        if (!script.startsWith("/") || !available || busy)
            return;
        if (!Number.isInteger(value) || value < 20 || value > 100) {
            message = "El límite debe ser un entero entre 20 y 100 %.";
            return;
        }
        message = "";
        starting = true;
        backend.exec(["/usr/bin/python3", "-B", "-E", "-s", script, "set", String(value)]);
    }

    Component.onCompleted: refresh()

    Process {
        id: backend

        onStarted: charge.starting = false
        onExited: charge.starting = false

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text);
                    if (!Number.isInteger(result.limit) || typeof result.available !== "boolean"
                            || typeof result.message !== "string")
                        throw new Error("Respuesta inválida");
                    charge.limit = result.limit;
                    charge.available = result.available;
                    charge.message = result.message;
                } catch (error) {
                    charge.limit = -1;
                    charge.available = false;
                    charge.message = "No se pudo consultar el límite de carga.";
                }
            }
        }
    }
}
