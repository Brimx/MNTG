pragma ComponentBehavior: Bound
import QtQuick
import "."

FocusScope {
    id: menu
    required property var host
    readonly property var app: host.contextApp
    property string section: ""
    property bool follow: true
    property int block: Math.floor(Math.max(0,host.desktop.workspace-1)/10)
    function back() {
        if (section) section = ""
        else host.closeOverlay()
    }
    function request(action, values) {
        host.send(action, Object.assign({id:app.id},values))
    }
    function rows() {
        if (!app) return []
        if (section === "spaces") {
            const items = [{name:follow ? qsTr("Seguir la ventana  ✓") : qsTr("Abrir en segundo plano"), run:() => follow = !follow},
                {name:qsTr("Decena anterior"), run:() => block--, disabled:block === 0},
                {name:qsTr("Decena siguiente"), run:() => block++}]
            for (let i=1;i<=10;i++) {
                const n = block*10+i
                items.push({name:qsTr("Espacio %1").arg(n) + (n === host.desktop.workspace ? qsTr("  ·  actual") : ""),
                    run:() => request("launch", {workspace:n, follow})})
            }
            for (const name of ["music","communication","todo","sysmon"])
                items.push({name:qsTr("Especial  ·  %1").arg(name),run:() => request("launch",{workspace:"special:"+name,follow})})
            return items
        }
        if (section === "actions") return app.actions.map(a => ({name:a.name,run:() => request("launch",{desktopAction:a.id})}))
        if (section === "paths") {
            const items = []
            for (const which of ["desktop","executable"]) {
                const label = which === "desktop" ? ".desktop" : qsTr("ejecutable")
                items.push({name:qsTr("Mostrar ubicación del %1").arg(label),run:() => request("reveal",{which})})
                items.push({name:qsTr("Copiar ruta del %1").arg(label),run:() => request("reveal",{which,copy:true})})
            }
            return items
        }
        const items = [
            {name:qsTr("Abrir"), run:() => request("launch",{})},
            {name:qsTr("Abrir en espacio  ›"),run:() => section = "spaces"}]
        if (app.actions?.length) items.push({name:qsTr("Acciones de la aplicación  ›"),run:() => section = "actions"})
        items.push({name:host.pinned(app.id) ? qsTr("Quitar de fijados") : qsTr("Fijar"),run:() => host.togglePin(app.id)})
        items.push({name:qsTr("Ubicaciones  ›"),run:() => section = "paths"})
        if (host.recents.includes(app.id)) items.push({name:qsTr("Quitar de recientes"),run:() => request("forget",{})})
        return items
    }
    Column {
        anchors.fill: parent; spacing: 6
        Row {
            width: parent.width; spacing: 8
            Tap { width: 38; text: "‹"; hint: qsTr("Volver"); onClicked: menu.back() }
            LabelText { width: parent.width-50; height: 38; text: menu.app?.name ?? ""; font.family: Ink.bold.name; font.pixelSize: 19 }
        }
        FadeHairline { width: parent.width }
        ListView {
            id: options
            width: parent.width; height: parent.height-44; clip: true; focus: true
            model: menu.rows()
            onModelChanged: currentIndex = 0
            Keys.onReturnPressed: if (currentItem?.enabled) model[currentIndex].run()
            Keys.onLeftPressed: menu.back()
            delegate: Tap {
                required property int index
                required property var modelData
                width: options.width; height: 38; text: modelData.name
                enabled: !modelData.disabled && !menu.host.busy
                selected: ListView.isCurrentItem
                onClicked: modelData.run()
            }
        }
    }
    Component.onCompleted: options.forceActiveFocus()
}
