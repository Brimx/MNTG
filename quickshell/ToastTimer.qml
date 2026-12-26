import QtQuick

// Cierre automático del toast; queda en pausa mientras el puntero está encima
// y no corre con un aviso crítico en pantalla.
Timer {
    property bool held: false
    property var pinned: null
    function arm(critical = null) {
        if (critical) pinned = critical
        if (pinned) stop()
        else if (!held) restart()
    }
    function release() { pinned = null; held = false }
    onHeldChanged: if (held) stop(); else if (!pinned) restart()
}
