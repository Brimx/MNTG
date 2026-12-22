pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: root
    required property var desktop
    readonly property var appIds: ["firefox", "thunar"]
    property bool loading: false
    property string error: ""
    property var payload: null

    function refresh() {
        if (root.loading || !worker.item) return
        root.loading = true
        root.error = ""
        worker.item.send({kind: "app_theme", action: "status"})
    }

    function setEnabled(app, enabled) {
        if (root.loading || !worker.item) return
        root.loading = true
        root.error = ""
        worker.item.send({kind: "app_theme", action: "set", app: app, enabled: enabled})
    }

    function resetApp(app) {
        if (root.loading || !worker.item) return
        root.loading = true
        root.error = ""
        worker.item.send({kind: "app_theme", action: "reset", app: app})
    }

    onVisibleChanged: if (visible) refresh()
    Component.onCompleted: refresh()

    Connections {
        target: worker.item
        function onResult(req, data) {
            if (!req || req.kind !== "app_theme") return
            root.loading = false
            if (!data) {
                root.error = qsTr("No se pudo consultar o preparar la configuración privada.")
                return
            }
            root.payload = data
        }
    }
    Loader { id: worker; sourceComponent: root.desktop.pickerService }

    ScrollView {
        id: area
        anchors.fill: parent; clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        Column {
            width: area.availableWidth
            spacing: 12
            Row {
                width: parent.width; spacing: 8
                LabelText {
                    width: parent.width - 120; height: 38
                    text: qsTr("Aplicaciones externas")
                    font.family: Ink.bold.name; font.pixelSize: 20
                }
                Tap {
                    id: refreshButton; objectName: "appThemeRefresh"
                    width: 112; outlined: true; enabled: !root.loading
                    text: root.loading ? qsTr("Leyendo…") : qsTr("Actualizar")
                    onClicked: root.refresh()
                }
            }
            LabelText {
                width: parent.width; wrapMode: Text.Wrap; color: Ink.muted; font.pixelSize: 13
                text: qsTr("Perfiles privados para Firefox y Thunar con la paleta actual. No escribe temas globales GTK/Qt, GSettings, MIME ni configuraciones compartidas.")
            }
            LabelText {
                visible: !!root.error; width: parent.width; wrapMode: Text.Wrap
                color: Ink.alert; text: root.error
            }
            Row {
                visible: !!root.payload && !!root.payload.palette
                width: parent.width; spacing: 8; height: 26
                LabelText { width: parent.width - 180; height: parent.height; text: qsTr("Paleta aplicada"); color: Ink.muted }
                Repeater {
                    model: root.payload && root.payload.palette
                        ? [root.payload.palette.ink, root.payload.palette.surface, root.payload.palette.accent, root.payload.palette.paper]
                        : []
                    Rectangle {
                        required property string modelData
                        width: 22; height: 22; color: modelData
                        border.color: Ink.line; radius: Ink.radiusSharp
                    }
                }
            }
            Repeater {
                model: root.appIds
                InkSurface {
                    id: card
                    required property string modelData
                    readonly property var info: root.payload && root.payload.apps ? root.payload.apps[modelData] : null
                    width: parent.width
                    height: 184
                    baseColor: Ink.tile
                    border.color: Ink.line; radius: Ink.radiusSharp
                    Column {
                        anchors.fill: parent; anchors.margins: 12; spacing: 7
                        Row {
                            width: parent.width; spacing: 8
                            LabelText {
                                width: parent.width - 140; height: 36
                                text: card.info?.label ?? card.modelData
                                font.family: Ink.bold.name; font.pixelSize: 18
                            }
                            Toggle {
                                objectName: "toggle-" + card.modelData
                                width: 132
                                enabled: !root.loading && !!card.info
                                active: !!card.info?.enabled
                                text: !card.info ? "—" : card.info.enabled ? qsTr("Activo") : qsTr("Inactivo")
                                onClicked: root.setEnabled(card.modelData, !card.info.enabled)
                            }
                        }
                        LabelText {
                            width: parent.width; wrapMode: Text.Wrap; color: Ink.muted; font.pixelSize: 13
                            text: card.modelData === "firefox"
                                ? qsTr("Perfil privado con userChrome.css, userContent.css y user.js. Se lanza con --new-instance --profile; tu perfil compartido no se toca.")
                                : qsTr("Overlay GTK 3/4, ajustes y fuentes privadas para el proceso de Thunar. Conserva una copia de accesos y marcadores; no modifica ~/.config/Thunar ni GTK global.")
                        }
                        LabelText {
                            width: parent.width; height: 18; color: Ink.muted; font.pixelSize: 12
                            text: card.info
                                ? (card.info.available
                                    ? (card.info.enabled ? qsTr("Perfil listo: ") : qsTr("Perfil: ")) + card.info.path
                                    : qsTr("Ejecutable no encontrado en esta sesión"))
                                : "—"
                        }
                        LabelText {
                            width: parent.width; height: 16; color: Ink.muted; font.family: Ink.mono.name; font.pixelSize: 11
                            text: card.info && card.info.files ? card.info.files.join(" · ") : "—"
                        }
                        Row {
                            spacing: 8
                            Tap {
                                objectName: "reset-" + card.modelData
                                visible: !!card.info && (card.info.enabled || card.info.prepared)
                                outlined: true; enabled: !root.loading
                                text: qsTr("Quitar perfil privado")
                                onClicked: root.resetApp(card.modelData)
                            }
                            LabelText {
                                height: 38; color: Ink.muted; visible: !!card.info
                                text: !card.info ? "" : card.info.enabled ? qsTr("Activo para lanzamientos desde MNTG") : qsTr("Sin aplicar")
                            }
                        }
                    }
                }
            }
        }
    }
}
