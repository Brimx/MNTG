pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."
import "LauncherLogic.js" as Logic

Item {
    id: pane
    required property var desktop
    required property string command
    required property string filter
    readonly property bool monitors: command === "monitors"
    readonly property bool power: command === "power"
    readonly property var status: power ? desktop.powerState : null
    function deviceIcon(d,input) {
        if (input) return d.mute ? "\ue328" : "\ue326"
        const info = Logic.fold(d.name + " " + d.label + " " + d.description)
        if (/headphone|headset|auricul|audifono/.test(info)) return "\ue2a6"
        if (/bluez|bluetooth/.test(info)) return "\ue0da"
        if (/hdmi|displayport/.test(info)) return "\ue32e"
        return d.mute ? "\ue45a" : "\ue44a"
    }
    readonly property bool audio: command === "audio"
    readonly property var sound: desktop.sound
    property var outputs: []
    property bool reading: false
    property string failure: ""
    readonly property var rows: {
        if (monitors) return outputs.map(o => ({
            name:o.name, detail:o.width + " × " + o.height + "   ·   " +
                Number(o.refresh ?? o.mode?.split("@")[1]).toFixed(2).replace(/\.00$/,"") +
                " Hz   ·   " + Math.round(o.scale*100) + " %",
            extra:qsTr("Posición %1, %2").arg(o.x).arg(o.y), active:false
        }))
        if (audio) {
            const devices = (items,input) => items.map(d => ({
                name:d.label || d.description || d.name, description:d.description ?? "",
                target:d.name, icon:deviceIcon(d,input),
                action:input ? "defaultSource" : "defaultSink",
                detail:input ? qsTr("Micrófono") : qsTr("Salida"), volume:d.volume,
                extra:d.mute ? qsTr("Silenciado") : d.volume + " %",
                active:d.name === (input ? sound.source : sound.sink)?.name
            }))
            return devices(sound.sinks,false).concat(devices(sound.sources,true))
        }
        return desktop.powerOptions.map(name => ({
            name, active:name === desktop.profile, icon:name === "Ahorro" ? "\ue2da" : name === "Equilibrado" ? "\ue750" : "\ue2de",
            detail:name === "Ahorro" ? qsTr("Menor consumo") :
                name === "Equilibrado" ? qsTr("Uso diario") : qsTr("Máxima potencia"),
            extra:""
        }))
    }
    readonly property string devicesKey: JSON.stringify(matches.map(row => [row.target ?? row.name,row.action]))
    readonly property var matches: rows.filter(r => Logic.fold(r.name+" "+r.detail).includes(Logic.fold(filter)))
    readonly property var selected: matches[list.currentIndex] ?? null
    readonly property string counter: selected ? (list.currentIndex+1)+" / "+matches.length : ""
    function move(step) {
        if (!matches.length) return
        list.highlighted = Math.max(0,Math.min(matches.length-1,list.currentIndex+step))
        list.currentIndex = list.highlighted
        list.positionViewAtIndex(list.currentIndex,ListView.Contain)
    }
    function choose() {
        if (monitors) { refresh(); return }
        if (!selected || (audio && selected.active)) return
        if (audio) {
            sound.send(selected.action,{target:selected.target})
        } else desktop.selectPower(selected.name)
    }
    function refresh() {
        if (!worker.item || reading) return
        reading = true
        failure = ""
        worker.item.send({kind:"display",action:"editor"})
    }
    Loader {
        id: worker; active: pane.monitors
        sourceComponent: pane.desktop.displayService ?? pane.desktop.pickerService
        onLoaded: pane.refresh()
        // Al salir de "> monitors" la respuesta se pierde junto con el servicio.
        onActiveChanged: if (!active) { pane.reading = false; pane.failure = "" }
    }
    Timer {
        interval: 10000; running: pane.reading
        onTriggered: { pane.reading = false; pane.failure = qsTr("No se pudieron consultar las pantallas") }
    }
    Connections {
        target: worker.item
        function onResult(req,data) {
            pane.reading = false
            const editor = data?.editor
            if (!editor) pane.failure = qsTr("No se pudieron consultar las pantallas")
            pane.outputs = (editor?.profile?.outputs ?? []).filter(o => o.enabled &&
                editor.displays.some(d => d.key === o.key))
        }
    }
    function watchAudio() { sound.launcherActive = audio && visible }
    function checkPower() {
        if (power && visible && desktop && !desktop.powerPending) desktop.inspectPower(desktop.profile)
    }
    Component.onCompleted: { watchAudio(); checkPower() }
    onPowerChanged: checkPower()
    Connections {
        target: pane.power ? pane.desktop : null
        function onProfileChanged() { pane.checkPower() }
    }
    onVisibleChanged: watchAudio()
    onAudioChanged: if (sound) watchAudio()
    Component.onDestruction: if (sound) sound.launcherActive = false

    ListView {
        id: list; width: parent.width; y: 6; height: Math.max(1,parent.height-(pane.power ? 69 : 42))
        orientation: pane.power ? ListView.Horizontal : ListView.Vertical
        model: pane.matches; clip: true; boundsBehavior: Flickable.StopAtBounds
        property string selectionKey: ""
        property int highlighted: 0
        onModelChanged: {
            if (selectionKey !== pane.devicesKey) {
                selectionKey = pane.devicesKey
                highlighted = Math.max(0,model.findIndex(r => r.active))
            }
            currentIndex = Math.min(highlighted,model.length-1)
        }
        ScrollBar.vertical: ScrollBar {}
        delegate: AbstractButton {
            id: row
            required property var modelData
            required property int index
            width: pane.power ? Math.max(132,list.width/Math.max(1,list.count)) : list.width
            height: pane.power ? list.height : 51
            hoverEnabled: true; focusPolicy: Qt.NoFocus
            Accessible.name: modelData.name + " " + modelData.detail
            Accessible.description: modelData.description ?? ""
            ToolTip.visible: hovered && !!modelData.description
            ToolTip.delay: 650
            ToolTip.text: modelData.description ?? ""
            Accessible.selected: modelData.active
            onClicked: { list.highlighted = index; list.currentIndex = index }
            background: Rectangle {
                color: row.ListView.isCurrentItem || row.hovered ? Ink.tile : "transparent"
                Rectangle {
                    visible: row.ListView.isCurrentItem
                    width: pane.power ? parent.width : 3; height: pane.power ? 3 : parent.height
                    color: Ink.accent
                }
            }
            contentItem: Loader {
                sourceComponent: pane.power ? powerCard : deviceLine
            }
            Component {
                id: powerCard
                Column {
                    spacing: 2
                    LabelText {
                        width: parent.width; height: Math.max(26,parent.height-58)
                        text: row.modelData.icon ?? ""; color: row.modelData.active ? Ink.accent : Ink.paper
                        font.family: Ink.icons.name; font.pixelSize: 33; horizontalAlignment: Text.AlignHCenter
                    }
                    LabelText {
                        width: parent.width; height: 24; horizontalAlignment: Text.AlignHCenter
                        text: row.modelData.name; font.family: Ink.bold.name; font.pixelSize: 16
                    }
                    LabelText {
                        width: parent.width; height: 20; horizontalAlignment: Text.AlignHCenter
                        text: row.modelData.active ? qsTr("Activo") : row.modelData.detail
                        color: row.modelData.active ? Ink.accent : Ink.muted; font.pixelSize: 12
                    }
                }
            }
            Component {
                id: deviceLine
                Item {
                    LabelText {
                        visible: pane.audio; x: 12; height: parent.height
                        font.family: Ink.icons.name; font.pixelSize: 23
                        text: row.modelData.icon ?? ""; color: row.modelData.active ? Ink.accent : Ink.muted
                    }
                    Rectangle {
                        visible: pane.monitors; x: 14; anchors.verticalCenter: parent.verticalCenter
                        width: pane.monitors ? 24 : 13; height: 14; radius: pane.monitors ? 1 : 7
                        color: row.modelData.active ? Ink.accent : "transparent"
                        border.width: 2; border.color: row.modelData.active ? Ink.accent : Ink.muted
                    }
                    LabelText {
                        x: 48; height: parent.height; width: parent.width*.37-52
                        text: row.modelData.name; font.family: Ink.bold.name
                    }
                    LabelText {
                        x: parent.width*.37; height: parent.height; width: parent.width*.41
                        text: row.modelData.detail; color: Ink.muted; font.pixelSize: 13
                    }
                    Rectangle {
                        visible: pane.audio; x: parent.width*.55; width: parent.width*.18; height: 4; y: parent.height/2
                        color: Ink.line
                        Rectangle { width: parent.width*Math.min(1,(row.modelData.volume ?? 0)/100); height: 4; color: Ink.accent }
                    }
                    LabelText {
                        anchors.right: parent.right; anchors.rightMargin: 12; height: parent.height
                        width: parent.width*.22; horizontalAlignment: Text.AlignRight
                        text: row.modelData.extra || (row.modelData.active ? qsTr("Activo") : "")
                        font.pixelSize: 12; color: row.modelData.active ? Ink.accent : Ink.muted
                    }
                }
            }
        }
    }
    LabelText {
        visible: pane.power; width: parent.width; y: list.y+list.height+4; height: 26
        color: pane.status?.issues.length ? Ink.alert : Ink.paper; font.pixelSize: 12
        horizontalAlignment: Text.AlignHCenter
        text: !pane.power ? "" : pane.desktop.powerPending ? qsTr("Comprobando el perfil…")
            : !pane.status ? qsTr("Sin lectura del sistema")
            : pane.status.issues.length ? qsTr("Sin confirmar · ") + pane.status.issues.join(" · ")
            : [pane.status.asus ? "ASUS " + pane.status.asus : "",
               pane.status.epp.length ? "EPP " + pane.status.epp.join("/") : "",
               pane.status.lavd ? "LAVD " + pane.status.lavd : "",
               pane.status.no_turbo === "1" ? qsTr("Turbo desactivado") : pane.status.no_turbo === "0" ? qsTr("Turbo activo") : ""].filter(Boolean).join("   ·   ")
    }
    LabelText {
        anchors.bottom: parent.bottom; height: 36; width: parent.width; font.pixelSize: 13; color: Ink.muted
        text: pane.failure || (pane.audio && pane.sound.error ? pane.sound.error :
            pane.reading || (pane.audio && pane.sound.busy) ? qsTr("Consultando…") :
            !pane.matches.length ? (pane.filter ? qsTr("Sin coincidencias") : qsTr("Sin opciones disponibles")) :
            pane.monitors ? qsTr("Resolución · Frecuencia · Escala      Enter  Actualizar") :
            pane.power ? qsTr("← →  Elegir     Enter  Activar     Esc  Volver") :
            qsTr("↑ ↓  Elegir     Enter  Activar     Esc  Volver"))
    }
}
