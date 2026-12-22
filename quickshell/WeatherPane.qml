pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: pane
    objectName: "weatherPane"
    required property Component service
    property var forecastState: null
    property var matches: []
    property bool editing: false
    property bool busy: false
    property string error: ""
    readonly property bool configured: !!forecastState?.enabled && !!forecastState?.location
    readonly property var worker: backend.item

    function send(action, fields = {}) {
        if (busy || !worker) return
        busy = true
        error = ""
        worker.send(Object.assign({kind:"weather", action}, fields))
    }
    function edit(value) {
        editing = value
        matches = []
        query.clear()
        error = ""
        if (value) query.forceActiveFocus()
    }
    Loader { id: backend; sourceComponent: pane.service }
    Component.onCompleted: send("get")
    Timer {
        running: pane.visible && pane.configured && !pane.editing && !pane.busy
        interval: 30 * 60 * 1000
        onTriggered: pane.send("get")
    }
    Connections {
        target: pane.worker
        function onResult(req, data) {
            if (req.kind !== "weather") return
            pane.busy = false
            if (!data) {
                pane.error = qsTr("No se pudo completar la consulta. Vuelve a intentarlo.")
                return
            }
            if (req.action === "search") {
                pane.matches = data.results ?? []
                if (!pane.matches.length) pane.error = qsTr("Sin resultados. Prueba con otra localidad.")
                return
            }
            pane.forecastState = data
            if (req.action === "set") {
                pane.edit(false)
                if (data.enabled) pane.send("get")
            } else if (data.error && !data.reading) {
                pane.error = qsTr("Pronóstico no disponible. Comprueba la conexión.")
            }
        }
    }
    Keys.onEscapePressed: event => {
        if (editing && !busy) edit(false)
        else event.accepted = false
    }
    ScrollView {
        id: scroll
        anchors.fill: parent; clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        Column {
            width: scroll.availableWidth; spacing: 8
            Row {
                width: parent.width; spacing: 6
                LabelText {
                    width: parent.width - (pane.configured ? 200 : 0); height: 32
                    text: pane.editing || !pane.configured ? qsTr("Elige una localidad") : pane.forecastState.location.name
                    font.family: Ink.bold.name; font.pixelSize: 21
                }
                Tap {
                    visible: pane.configured; enabled: !pane.busy
                    compact: true; outlined: true; width: 84
                    text: pane.editing ? qsTr("Volver") : qsTr("Cambiar")
                    onClicked: pane.edit(!pane.editing)
                }
                Tap {
                    objectName: "weatherDisable"
                    visible: pane.configured; enabled: !pane.busy
                    compact: true; width: 104; text: qsTr("Desactivar")
                    onClicked: pane.send("set", {enabled:false})
                }
            }
            Column {
                visible: pane.editing || !pane.configured
                width: parent.width; spacing: 10
                LabelText {
                    width: parent.width; wrapMode: Text.Wrap; color: Ink.muted
                    text: qsTr("Open-Meteo recibe el nombre al buscar y las coordenadas al elegir una localidad. No se usa tu ubicación automática.")
                }
                Row {
                    width: parent.width; spacing: 8
                    TextField {
                        id: query
                        objectName: "weatherQuery"
                        width: parent.width - 108; height: 38
                        placeholderText: qsTr("Ciudad o municipio")
                        Accessible.name: placeholderText
                        maximumLength: 96; readOnly: pane.busy
                        color: Ink.ink; placeholderTextColor: "#585348"; font.family: Ink.regular.name
                        background: Paper { border.width: query.activeFocus ? 2 : 0; border.color: Ink.focusColor }
                        onTextChanged: pane.matches = []
                        onAccepted: if (search.enabled) search.clicked()
                    }
                    Tap {
                        id: search; objectName: "weatherSearch"
                        width: 100; outlined: true; enabled: !pane.busy && !!query.text.trim()
                        text: qsTr("Buscar")
                        onClicked: pane.send("search", {query:query.text.trim()})
                    }
                }
                Tap {
                    visible: !pane.configured && !!pane.forecastState?.location && !query.text
                    enabled: !pane.busy; width: parent.width; outlined: true
                    text: qsTr("Activar para %1").arg(pane.forecastState?.location?.name ?? "")
                    onClicked: pane.send("set", {enabled:true})
                }
                Repeater {
                    model: pane.matches
                    Tap {
                        required property var modelData
                        required property int index
                        objectName: "weatherMatch-" + index
                        width: parent.width; outlined: true; enabled: !pane.busy
                        text: [modelData.name, modelData.region].filter(Boolean).join(" · ")
                        hint: text + " (" + modelData.latitude + ", " + modelData.longitude + ")"
                        onClicked: pane.send("set", {enabled:true, location:modelData})
                    }
                }
            }
            LabelText {
                visible: pane.busy || !!pane.error
                width: parent.width; wrapMode: Text.Wrap; color: pane.busy ? Ink.muted : Ink.alert
                text: pane.busy ? qsTr("Consultando…") : pane.error
            }
            Tap {
                visible: pane.configured && !pane.editing && (!!pane.error || !!pane.forecastState?.stale)
                text: qsTr("Reintentar"); compact: true; outlined: true
                onClicked: pane.send("get")
            }
            Loader {
                active: pane.configured && !pane.editing && !!pane.forecastState?.reading
                visible: active; width: parent.width
                sourceComponent: WeatherForecast { report: pane.forecastState }
            }
            LabelText {
                width: parent.width; font.pixelSize: 12; color: Ink.muted
                textFormat: Text.StyledText; linkColor: Ink.accent; wrapMode: Text.Wrap
                text: qsTr('Datos de <a href="https://open-meteo.com/">Open-Meteo</a> y <a href="https://www.geonames.org/">GeoNames</a> · <a href="https://creativecommons.org/licenses/by/4.0/">CC BY 4.0</a> · Valores redondeados')
                onLinkActivated: link => Qt.openUrlExternally(link)
            }
        }
    }
}
