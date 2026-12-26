import QtQuick

// Cierre automático del toast; queda en pausa mientras el puntero está encima.
Timer {
    property bool held: false
    function arm() { if (!held) restart() }
    onHeldChanged: if (held) stop(); else restart()
}
