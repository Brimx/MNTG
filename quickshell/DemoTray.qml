pragma ComponentBehavior: Bound
import QtQuick

QtObject {
    id: tray
    property string lastAction: ""
    property int lastScroll: 0
    property bool horizontal: false
    property var items: [sync, passwords, games]

    component DemoIcon: QtObject {
        required property string title
        required property string iconName
        required property string fallbackSymbol
        readonly property string tooltipTitle: title
        property bool onlyMenu: false
        property var demoActions: []
        readonly property bool hasMenu: demoActions.length > 0

        function activate() { tray.lastAction = title }
        function secondaryActivate() { tray.lastAction = title + ":secondary" }
        function choose(action) { tray.lastAction = action }
        function scroll(delta, sideways) {
            tray.lastScroll = delta
            tray.horizontal = sideways
        }
    }

    property QtObject sync: DemoIcon {
        title: qsTr("Sincronización")
        iconName: "folder-sync"
        fallbackSymbol: "\ue40c"
        demoActions: [qsTr("Abrir sincronización"), qsTr("Pausar")]
    }
    property QtObject passwords: DemoIcon {
        title: "KeePassXC"
        iconName: "keepassxc"
        fallbackSymbol: "\ue308"
        onlyMenu: true
        demoActions: [qsTr("Abrir KeePassXC"), qsTr("Bloquear base de datos")]
    }
    property QtObject games: DemoIcon { title: "Steam"; iconName: "steam"; fallbackSymbol: "\ue1cc" }
}
