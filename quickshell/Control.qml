pragma ComponentBehavior: Bound
import QtQuick
import "."
InkSurface {
    id: box
    required property var dataSource
    required property var session
    readonly property var d: dataSource
    readonly property var s: session
    property string detail: ""
    readonly property string settingsPage: ({"Wi-Fi":"network", "Bluetooth":"bluetooth", "Audio":"audio",
        "Batería":"energy", "Pantalla":"displays", "Proyectar":"displays"})[detail] ?? ""
    readonly property bool radio: detail === "Wi-Fi" || detail === "Bluetooth"
    readonly property real unit: (width - 40)/2
    readonly property bool reverting: projection.retaining
    function openProject() {
        detail = "Proyectar"
        projection.item?.forceActiveFocus()
    }
    function back() {
        if (detail === "Proyectar" && projection.item?.back()) return
        else if (radio && links.item?.selectedKey) links.item.clearSelection()
        else if (detail) detail = ""
        else s.page = ""
    }
    onDetailChanged: {
        links.item?.clearSelection()
        d.stopScan()
        if (detail === "Wi-Fi" || detail === "Bluetooth") d.scan(detail === "Wi-Fi" ? "wifi" : "bt")
        if (detail === "Batería") s.charge.refresh()
        if (Ink.motion > 0 && visible) detailFade.restart()
    }
    NumberAnimation {
        id: detailFade
        target: content
        property: "opacity"
        from: 0.35; to: 1
        duration: 140
        easing.type: Easing.OutCubic
    }
    onVisibleChanged: if (!visible) {
        if (detail === "Proyectar") projection.item?.discard()
        detail = ""
    }
    joinedPanel: true
    implicitWidth: 404; implicitHeight: content.height + 32
    component Rule: FadeHairline { width: content.width }
    // Se crea la primera vez que hace falta y se conserva mientras viva Control.
    component Section: Loader {
        id: section
        required property bool wanted
        width: parent.width; visible: wanted; active: false
        onWantedChanged: if (wanted) active = true
        Component.onCompleted: if (wanted) active = true
    }
    Column {
        id: content
        x: 16; y: 16; width: box.width - 32; spacing: 12
        Item {
            width: parent.width; height: 38
            Tap { visible: !!box.detail; symbol: "\ue058"; hint: qsTr("Volver"); onClicked: box.back() }
            LabelText {
                x: box.detail ? 46 : 1; height: parent.height
                text: box.detail === "Audio" ? qsTr("Mezclador") : box.detail || qsTr("Control"); font.family: Ink.notch.name; font.pixelSize: 24
                Behavior on x { enabled: Ink.motion > 0; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            }
            Tap {
                anchors.right: parent.right; anchors.rightMargin: 42
                visible: !!box.settingsPage && !!box.s.openSettings && !projection.item?.dirty
                objectName: "detailSettings"; symbol: "\ue272"; hint: qsTr("Abrir en Ajustes")
                onClicked: box.s.openSettings(box.settingsPage)
            }
            Tap { anchors.right: parent.right; symbol: box.detail ? "\ue4f6" : "\ue272"; objectName: "settingsButton"; hint: box.detail ? qsTr("Cerrar") : qsTr("Ajustes")
                visible: !!box.detail || !!box.s.openSettings
                onClicked: {
                    if (box.detail === "Proyectar" && projection.item?.back()) return
                    if (box.detail) box.s.page = ""
                    else box.s.openSettings()
                } }
        }
        Rule {}
        Grid {
            columns: 2; spacing: 8; visible: !box.detail
            QuickTile {
                width: box.unit; title: "Wi-Fi"; subtitle: box.d.wifi
                glyph: box.d.wifiSymbol ?? (active ? "\ue4ea" : "\ue4f2")
                active: box.d.wifiOn; enabled: box.d.wifiAvailable; split: true
                onRun: box.d.toggleWifi(); onMore: box.detail = title
            }
            QuickTile {
                width: box.unit; title: "Bluetooth"; subtitle: box.d.bluetooth; glyph: active ? "\ue0da" : "\ue0de"
                active: box.d.btOn; enabled: box.d.btAvailable; split: true
                onRun: box.d.toggleBt(); onMore: box.detail = title
            }
            QuickTile {
                width: box.unit; toggleable: false; title: qsTr("Batería"); glyph: box.d.charging ? "\ue0ba" : "\ue0c2"
                subtitle: box.d.battery < 0 ? qsTr("No disponible")
                    : box.d.battery + "%" + (box.d.batteryRemaining ? "  ·  " + box.d.batteryRemaining
                        : (box.s.charge.limit > 0 ? qsTr("  ·  Límite ") + box.s.charge.limit + "%" : ""))
                enabled: box.d.battery >= 0; onRun: box.detail = "Batería"
            }
            QuickTile {
                width: box.unit; title: qsTr("Vigilia"); glyph: "\ue1c2"; active: box.s.awake
                subtitle: !box.s.canAwake ? qsTr("No disponible") : active ? qsTr("En curso · Cancelar") : qsTr("Indefinido")
                enabled: box.s.canAwake; onRun: box.s.wake()
            }
            QuickTile {
                width: box.unit; title: box.s.recording ? qsTr("Detener") : qsTr("Grabar"); glyph: "\ue3ee"; active: box.s.recording
                subtitle: !box.s.canRecord ? qsTr("No disponible") : !active ? qsTr("Pantalla activa")
                    : box.s.recordingElapsed ? qsTr("En curso · %1").arg(box.s.recordingElapsed) : qsTr("En curso")
                enabled: box.s.canRecord; onRun: box.s.record()
            }
            QuickTile {
                width: box.unit; title: qsTr("No molestar"); glyph: "\ue0d4"; active: box.s.dnd
                subtitle: active ? qsTr("Sin interrupciones") : qsTr("Desactivado")
                enabled: box.s.canDnd; onRun: box.s.dnd = !box.s.dnd
            }
            QuickTile {
                objectName: "projectTile"
                width: box.unit; title: qsTr("Proyectar"); glyph: "\ue32e"
                toggleable: false; subtitle: qsTr("Modos de pantalla")
                onRun: box.openProject()
            }
            QuickTile {
                objectName: "gamebarTile"
                width: box.unit; title: qsTr("Gamebar"); glyph: "\ue26e"
                toggleable: false; subtitle: qsTr("FPS y capturas")
                onRun: box.s.toggle("gamebar")
            }
        }
        Section {
            id: links
            wanted: box.radio
            sourceComponent: ConnectionsPane {
                objectName: "connections"
                backend: box.d; kind: box.detail === "Wi-Fi" ? "wifi" : "bt"
            }
        }
        Section {
            wanted: box.detail === "Batería"
            sourceComponent: BatteryPane { objectName: "battery"; backend: box.d; charge: box.s.charge }
        }
        Section {
            wanted: box.detail === "Sesión"
            sourceComponent: Column {
                width: parent.width; spacing: 6
                Tap {
                    objectName: "session-lock"; width: parent.width; symbol: "\ue2fe"; outlined: true
                    text: qsTr("Bloquear"); alignLeft: true
                    hint: qsTr("Bloquear la pantalla"); enabled: box.s.canLock; onClicked: box.s.lock()
                }
                Tap {
                    objectName: "session-suspend"; width: parent.width; symbol: "\ue330"; outlined: true
                    text: qsTr("Suspender"); alignLeft: true
                    hint: qsTr("Suspender el equipo"); enabled: box.s.canLock && !box.s.recording; onClicked: box.s.suspend()
                }
                Repeater {
                    model: [
                        {name: "logout", icon: "\ue42a", action: "Cerrar sesión", label: qsTr("Cerrar sesión"), hint: qsTr("Cerrar la sesión actual")},
                        {name: "restart", icon: "\ue036", action: "Reiniciar", label: qsTr("Reiniciar"), hint: qsTr("Reiniciar el equipo")},
                        {name: "shutdown", icon: "\ue3da", action: "Apagar", label: qsTr("Apagar"), hint: qsTr("Apagar el equipo")}
                    ]
                    Tap {
                        required property var modelData
                        objectName: "session-" + modelData.name
                        width: content.width; outlined: true
                        symbol: modelData.icon; text: modelData.label; alignLeft: true
                        tint: modelData.name === "shutdown" ? Ink.alert : Ink.paper
                        enabled: !box.s.recording
                        hint: modelData.hint
                        onClicked: box.s.power(modelData.action)
                    }
                }
            }
        }
        LabelText {
            width: parent.width; wrapMode: Text.Wrap; visible: box.detail === "Pantalla"
            text: box.s.displayInfo
        }
        Loader {
            id: projection
            width: parent.width
            height: visible ? Math.min(implicitHeight, 372) : 0
            visible: box.detail === "Proyectar"
            // Dejar terminar una reversión antes de descargar el editor.
            property bool retaining: false
            active: visible || retaining
            onVisibleChanged: if (!visible) releaseProjection.restart()
            Timer {
                id: releaseProjection; interval: 0
                onTriggered: projection.retaining = !!projection.item?.dirty
            }
            onLoaded: item.forceActiveFocus()
            sourceComponent: SettingsDisplays {
                desktop: box.d; compact: true
                onDirtyChanged: {
                    if (dirty) projection.retaining = true
                    else releaseProjection.restart()
                }
            }
        }
        Loader {
            width: parent.width
            active: box.detail === "Audio" && box.visible
            visible: active
            sourceComponent: MixerPane { sound: box.d.sound }
        }
        Rule { visible: !box.detail }
        Column {
            width: parent.width
            visible: !box.detail || box.detail === "Pantalla"
            Rail {
                visible: !box.detail || box.detail === "Pantalla"
                width: parent.width; level: box.d.brightness; title: qsTr("Brillo"); glyph: level < 45 ? "\ue474" : "\ue472"
                onSetLevel: percent => box.d.setBrightness(percent)
                onActivate: box.detail = "Pantalla"; onDetail: box.detail = "Pantalla"
            }
            Rail {
                visible: !box.detail
                width: parent.width; level: box.d.volume; title: qsTr("Volumen"); dimmed: box.d.muted
                glyph: box.d.muted || level <= 0 ? "\ue45a" : level < 50 ? "\ue44c" : "\ue44a"
                onSetLevel: percent => box.d.setVolume(percent)
                onActivate: box.d.mute(); onDetail: box.detail = "Audio"
            }
        }
        LabelText { width: parent.width; visible: !!box.s.error; text: box.s.error; wrapMode: Text.Wrap; color: Ink.alert }
        Rule { visible: footer.visible }
        Row {
            id: footer
            visible: box.detail !== "Proyectar" && box.detail !== "Sesión"
            spacing: 6
            Tap { symbol: box.d.micMuted ? "\ue328" : "\ue326"; hint: qsTr("Micrófono"); selected: box.d.micMuted; enabled: box.d.micAvailable; onClicked: box.d.mic() }
            Tap { symbol: "\ue32e"; hint: qsTr("Pantalla"); selected: box.detail === "Pantalla"; onClicked: box.detail = "Pantalla" }
            Tap { symbol: "\ue434"; hint: qsTr("Audio"); selected: box.detail === "Audio"; onClicked: box.detail = "Audio" }
            Item { width: content.width - 176; height: 38 }
            Tap { symbol: "\ue3da"; hint: qsTr("Sesión"); selected: box.detail === "Sesión"; tint: Ink.alert; onClicked: box.detail = "Sesión" }
        }
    }
}
