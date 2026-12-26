import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: panel
    required property var session
    readonly property var game: session.game
    readonly property var settings: game.config
    readonly property string profile: identifier.text
    readonly property var overrides: settings?.profiles?.[profile]
    readonly property int limit: overrides?.fps_limit ?? settings?.fps_limit ?? 0
    readonly property var telemetry: game.telemetry
    readonly property bool hasFps: !!telemetry?.available && Number.isFinite(telemetry?.fps)
    readonly property real maxSample: {
        const list = telemetry?.samples ?? []
        let peak = Math.max(limit || 60, 60)
        for (let i = 0; i < list.length; i++) peak = Math.max(peak, list[i])
        return peak
    }
    readonly property bool ready: !!settings && !game.busy
    function save(value) {
        if (profile) game.send("profile", {game_id:profile, changes:{fps_limit:value}})
        else game.send("limit", {fps_limit:value})
    }
    Component.onCompleted: game.send("status")
    Timer {
        interval: 1000
        repeat: true
        running: panel.visible && !panel.game.busy
        onTriggered: panel.game.send("telemetry")
    }
    Column {
        anchors.fill: parent; anchors.margins: 16
        spacing: 10
        Row {
            width: parent.width; spacing: 8
            LabelText { height: 36; width: parent.width-160; text: qsTr("Gamebar"); font.family: Ink.notch.name; font.pixelSize: 24 }
            LabelText {
                objectName: "fpsReadout"
                width: 104; height: 36; horizontalAlignment: Text.AlignRight
                text: panel.hasFps ? Math.round(panel.telemetry.fps) + "  FPS" : "—  FPS"
                color: panel.hasFps ? Ink.paper : Ink.muted
                font.family: Ink.notch.name; font.pixelSize: 19
                Accessible.name: panel.hasFps
                    ? qsTr("%1 cuadros por segundo").arg(Math.round(panel.telemetry.fps))
                    : qsTr("Sin telemetría de FPS")
            }
            Tap {
                compact: true; width: 32; text: "×"; hint: qsTr("Cerrar")
                onClicked: {
                    if (panel.session.closePage) panel.session.closePage("gamebar")
                    else panel.session.page = ""
                }
            }
        }
        Rectangle {
            objectName: "fpsTelemetry"
            visible: panel.hasFps
            width: parent.width
            height: visible ? 42 : 0
            color: Ink.tile
            border.color: Ink.line
            Row {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 12
                LabelText {
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    font.family: Ink.mono.name; font.pixelSize: 12; color: Ink.muted
                    text: panel.telemetry?.frametime_ms != null
                        ? qsTr("%1 ms").arg(Number(panel.telemetry.frametime_ms).toFixed(1)) : "— ms"
                }
                LabelText {
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    font.family: Ink.mono.name; font.pixelSize: 12; color: Ink.muted
                    text: panel.telemetry?.avg_fps != null
                        ? qsTr("Prom %1").arg(Math.round(panel.telemetry.avg_fps)) : ""
                }
                LabelText {
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    font.family: Ink.mono.name; font.pixelSize: 12; color: Ink.muted
                    text: panel.telemetry?.low_1pct_fps != null
                        ? qsTr("1% %1").arg(Math.round(panel.telemetry.low_1pct_fps)) : ""
                }
                Item {
                    width: Math.max(40, parent.width - 230)
                    height: parent.height
                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Repeater {
                            model: panel.telemetry?.samples ?? []
                            delegate: Rectangle {
                                required property real modelData
                                width: 4
                                height: Math.max(3, Math.round(24 * Math.min(1, modelData / panel.maxSample)))
                                anchors.bottom: parent ? parent.bottom : undefined
                                color: panel.limit > 0 && modelData >= panel.limit - 2 ? Ink.accent : Ink.paper
                                opacity: 0.85
                            }
                        }
                    }
                }
            }
        }
        Row {
            width: parent.width; spacing: 6
            Tap {
                objectName: "gameMode"
                width: (parent.width-12)/3; outlined: true; enabled: panel.ready
                selected: !!panel.settings?.game_mode
                symbol: "\ue2de"
                text: selected ? qsTr("Activo") : qsTr("Modo juego")
                hint: qsTr("Desactivar o restaurar animaciones, desenfoque y sombras")
                onClicked: panel.game.send("mode", {enabled:!selected})
            }
            Tap {
                objectName: "gameCapture"
                width: (parent.width-12)/3; outlined: true; enabled: !panel.game.busy
                symbol: "\ue10e"
                text: qsTr("Capturar"); hint: qsTr("Copiar el monitor activo al portapapeles")
                onClicked: panel.game.captureScreen()
            }
            Tap {
                objectName: "gameRecord"
                width: (parent.width-12)/3; outlined: true
                enabled: panel.session.canRecord || panel.session.recording
                symbol: "\ue3ee"
                text: !panel.session.recording ? qsTr("Grabar")
                    : panel.session.recordingElapsed ? qsTr("Detener %1").arg(panel.session.recordingElapsed) : qsTr("Detener")
                tint: panel.session.recording ? Ink.alert : Ink.paper
                onClicked: panel.session.record()
            }
        }
        Rectangle { width: parent.width; height: 1; color: Ink.line }
        Row {
            width: parent.width; spacing: 8
            LabelText { height: 34; text: qsTr("Perfil"); width: 44; color: Ink.muted }
            TextField {
                id: identifier; objectName: "gameId"; width: parent.width-100; height: 34
                enabled: panel.ready; selectByMouse: true
                placeholderText: qsTr("General · escribe un ID de juego")
                Accessible.name: qsTr("ID de juego, vacío para el perfil general")
                color: Ink.paper; placeholderTextColor: Ink.muted; font.family: Ink.regular.name
                validator: RegularExpressionValidator { regularExpression: /[a-zA-Z0-9_.:-]{0,128}/ }
                background: Rectangle { color: Ink.tile; border.color: identifier.activeFocus ? Ink.focusColor : Ink.lineControl }
            }
            Tap { compact: true; width: 40; text: "×"; enabled: !!panel.profile; hint: qsTr("Volver al perfil general"); onClicked: identifier.clear() }
        }
        Row {
            width: parent.width; spacing: 4
            Repeater {
                model: [0, 30, 60, 90, 120, 144]
                Tap {
                    required property int modelData
                    objectName: "limit" + modelData
                    compact: true; outlined: true; enabled: panel.ready
                    width: (parent.width-20)/6
                    text: modelData ? String(modelData) : qsTr("Libre")
                    hint: modelData ? qsTr("Limitar a %1 FPS").arg(modelData) : qsTr("Quitar límite de FPS")
                    selected: !!panel.settings && panel.limit === modelData
                    onClicked: panel.save(modelData)
                }
            }
        }
        LabelText {
            width: parent.width; height: 24; font.pixelSize: 13
            color: panel.game.error ? Ink.alert : Ink.muted
            text: panel.game.error || (panel.game.busy ? qsTr("Actualizando…")
                : !panel.game.installed ? qsTr("MangoHud no está instalado")
                : (panel.limit ? qsTr("Límite de %1 FPS").arg(panel.limit) : qsTr("Sin límite"))
                  + (panel.telemetry?.stale && !panel.hasFps ? qsTr(" · telemetría sin datos recientes")
                     : qsTr(" · próximo inicio con MangoHud")))
        }
    }
}
