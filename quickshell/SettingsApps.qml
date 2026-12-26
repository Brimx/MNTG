pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "."

FocusScope {
    id: root
    objectName: "settingsApps"
    required property var desktop
    required property string page
    required property var session
    signal openPage(string name)

    implicitWidth: 680
    implicitHeight: 520
    focus: true

    readonly property LauncherSettings launcherEditor: launcher.item as LauncherSettings
    readonly property PinEditor pinEditor: pins.item as PinEditor
    readonly property var launcherService: backend.item
    readonly property var startupService: startupBackend.item
    readonly property bool dirty: (launcherEditor && preferenceKeys.some(
        key => launcherEditor.draft[key] !== preferences[key])) ||
        (pinEditor && (pinEditor.naming ||
            JSON.stringify(pinEditor.draft) !== JSON.stringify(preferences.order))) || false

    readonly property var preferenceKeys: ["default_tab", "remember_tab", "show_descriptions",
        "recents_enabled", "pin_rows", "show_pins", "min_rows", "max_rows"]
    property var preferences: null
    property var entries: []
    property var startupRows: []
    property string startupStatus: ""
    property string error: ""
    property string view: ""
    property string deferredView: ""
    property string operation: ""
    property bool startupLoading: false
    property bool initialized: false

    function send(action, values = {}) {
        if (operation)
            return
        operation = action
        error = ""
        launcherService.send(Object.assign({kind: "launcher", action}, values))
    }

    function readStartup() {
        if (page !== "apps" || startupLoading)
            return
        startupLoading = true
        startupRows = []
        startupStatus = qsTr("Cargando orígenes de inicio…")
        startupService.send({kind: "settings", action: "info", page: "apps"})
    }

    function enter(next) {
        if (!preferences || operation) {
            deferredView = next
            return
        }
        deferredView = ""
        error = ""
        view = next
        const editor = next === "pins" ? pins : launcher
        editor.forceActiveFocus()
    }

    function reveal(term) {
        const query = term.toLowerCase()
        if (/favoritos|fijados|carpeta/.test(query))
            enter("pins")
        else if (/lanzador|filas|densidad|recientes/.test(query))
            enter("launcher")
    }

    function discard() {
        deferredView = ""
        view = ""
        error = ""
        root.forceActiveFocus()
    }

    function back() {
        if (!view)
            return false
        if (operation)
            return true
        if (launcherEditor?.confirmClear) {
            launcherEditor.confirmClear = false
            return true
        }
        if (pinEditor && (pinEditor.naming || pinEditor.choosingFolder || pinEditor.folder >= 0)) {
            pinEditor.back()
            return true
        }
        if (dirty)
            return false
        discard()
        return true
    }

    Component.onCompleted: {
        initialized = true
        send("list")
        readStartup()
    }
    onPageChanged: if (initialized) {
        discard()
        readStartup()
    }
    Keys.onEscapePressed: event => { event.accepted = back() }
    Keys.onPressed: event => {
        if (pinEditor && !pinEditor.naming && !pinEditor.choosingFolder &&
                event.key === Qt.Key_Z && event.modifiers === Qt.ControlModifier) {
            pinEditor.undo()
            event.accepted = true
        }
    }

    Loader {
        id: backend
        sourceComponent: root.desktop.pickerService
    }

    Loader {
        id: startupBackend
        sourceComponent: root.desktop.pickerService
    }

    Connections {
        target: root.startupService
        function onResult(request, data) {
            root.startupLoading = false
            root.startupRows = data?.rows ?? []
            root.startupStatus = data?.error || (!data ? qsTr("No se pudieron consultar los orígenes de inicio")
                : root.startupRows.length ? "" : qsTr("No se encontraron orígenes de inicio"))
        }
    }

    Connections {
        target: root.launcherService
        function onResult(request, data) {
            if (request.kind !== "launcher" || request.action !== root.operation)
                return
            root.operation = ""
            if (!data || data.error) {
                root.error = data?.error || qsTr("No se pudo actualizar el lanzador")
                return
            }
            root.preferences = Object.assign({version: 1, order: [], recents_enabled: true,
                default_tab: "recents", remember_tab: false, last_tab: "recents",
                show_pins: true, pin_rows: 1, min_rows: 3, max_rows: 7, show_descriptions: false},
                data.preferences)
            root.entries = data.entries ?? []
            if (request.action === "save")
                root.discard()
            else if (root.deferredView)
                root.enter(root.deferredView)
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 6

        Flickable {
            id: index
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !root.view
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: rows.implicitHeight
            ScrollBar.vertical: ScrollBar {}
            FocusFollow { view: index }

            ColumnLayout {
                id: rows
                width: index.width - 10
                spacing: 2

                SectionTitle { visible: root.page === "panels"; title: qsTr("Barra superior") }
                SettingsRow {
                    Layout.fillWidth: true; inset: 14
                    visible: root.page === "panels"
                    title: qsTr("Barra")
                    Toggle {
                        objectName: "settingsAppsBar"
                        accessibleName: qsTr("Barra")
                        active: !!root.session.drawers.bar
                        onClicked: root.session.toggle("bar")
                    }
                }
                SettingsRow {
                    Layout.fillWidth: true; inset: 14
                    visible: root.page === "panels" && root.session.drawers.bar
                    title: qsTr("Auto-ocultar barra")
                    Toggle {
                        objectName: "settingsAppsBarAutoHide"
                        accessibleName: qsTr("Auto-ocultar barra")
                        active: !!root.session.drawers.barAutoHide
                        onClicked: root.session.drawers.barAutoHide = !active
                    }
                }
                SettingRow {
                    objectName: "settingsAppsBarThreshold"
                    visible: root.page === "panels" && root.session.drawers.bar && !!root.session.drawers.barAutoHide
                    title: qsTr("Umbral superior")
                    value: qsTr("%1 px").arg(root.session.drawers.barThreshold ?? 6)
                    onClicked: {
                        const steps = [4, 6, 10, 16]
                        const cur = root.session.drawers.barThreshold ?? 6
                        const idx = steps.indexOf(cur)
                        root.session.drawers.barThreshold = steps[(idx + 1) % steps.length]
                    }
                }
                SettingRow {
                    objectName: "settingsAppsBarUnified"
                    visible: root.page === "panels" && root.session.drawers.bar
                    title: qsTr("Estilo de barra")
                    value: root.session.drawers.barUnified ? qsTr("Unificada") : qsTr("Islas")
                    onClicked: root.session.drawers.barUnified = !root.session.drawers.barUnified
                }
                SectionTitle { title: qsTr("Lanzador") }
                SettingRow {
                    objectName: "settingsAppsLauncher"
                    title: qsTr("Lanzador")
                    value: root.preferences ? qsTr("%1–%2 filas").arg(root.preferences.min_rows)
                        .arg(root.preferences.max_rows) : ""
                    enabled: !!root.preferences && !root.operation
                    onClicked: root.enter("launcher")
                }
                SettingRow {
                    objectName: "settingsAppsPins"
                    title: qsTr("Organizar fijados")
                    enabled: !!root.preferences && !root.operation
                    onClicked: root.enter("pins")
                }
                Tap {
                    visible: !root.preferences && !!root.error
                    compact: true
                    text: qsTr("Reintentar")
                    onClicked: root.send("list")
                }
                SectionTitle { visible: root.page === "apps"; title: qsTr("Inicio automático") }
                Loader {
                    Layout.fillWidth: true
                    active: root.page === "apps"
                    visible: active
                    sourceComponent: SettingsServices { desktop: root.desktop; mode: "autostart" }
                }
                SectionTitle { visible: root.page === "apps"; title: qsTr("Orígenes de inicio") }
                LabelText {
                    Layout.fillWidth: true
                    visible: root.page === "apps" && !!root.startupStatus
                    text: root.startupStatus
                    wrapMode: Text.Wrap
                    elide: Text.ElideNone
                    color: Ink.muted
                }
                Repeater {
                    model: root.page === "apps" ? root.startupRows : []
                    delegate: ColumnLayout {
                        id: startupRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            LabelText {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 2
                                text: startupRow.modelData.title ?? ""
                                wrapMode: Text.Wrap
                                elide: Text.ElideNone
                            }
                            LabelText {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                horizontalAlignment: Text.AlignRight
                                text: startupRow.modelData.value ?? ""
                                wrapMode: Text.Wrap
                                elide: Text.ElideNone
                            }
                        }
                        LabelText {
                            Layout.fillWidth: true
                            visible: !!text
                            text: startupRow.modelData.detail ?? ""
                            wrapMode: Text.Wrap
                            elide: Text.ElideNone
                            color: Ink.muted
                        }
                    }
                }
                Tap {
                    compact: true
                    text: root.page === "panels" ? qsTr("Apps e inicio") : qsTr("Paneles")
                    onClicked: root.openPage(root.page === "panels" ? "apps" : "panels")
                }
            }
        }

        Loader {
            id: launcher
            Layout.fillWidth: true
            Layout.fillHeight: true
            active: root.view === "launcher"
            visible: active
            enabled: !root.operation
            sourceComponent: LauncherSettings {
                objectName: "settingsAppsPreferences"
                preferences: root.preferences
                onCancel: root.discard()
                onSave: updated => root.send("save", {preferences: updated})
                onClearHistory: {
                    confirmClear = false
                    root.send("clear")
                }
            }
        }

        Loader {
            id: pins
            Layout.fillWidth: true
            Layout.fillHeight: true
            active: root.view === "pins"
            visible: active
            enabled: !root.operation
            sourceComponent: PinEditor {
                objectName: "settingsAppsPinEditor"
                entries: root.entries
                order: root.preferences.order
                iconSource: icon => root.desktop.appIcon(icon)
                Keys.enabled: false
                onApply: updated => root.send("save", {
                    preferences: Object.assign({}, root.preferences, {order: updated})
                })
                onCancel: root.discard()
            }
        }

        LabelText {
            Layout.fillWidth: true
            visible: !!root.error
            color: Ink.alert
            text: root.error
            wrapMode: Text.Wrap
            elide: Text.ElideNone
        }
    }

    component SectionTitle: SettingsSection { Layout.fillWidth: true }

    component SettingRow: Tap {
        id: row
        required property string title
        property string value: ""
        Layout.fillWidth: true
        leftPadding: 14
        rightPadding: 14
        implicitHeight: 46
        Rectangle {
            anchors.bottom: parent.bottom; width: parent.width
            height: Ink.rowDividerWidth; color: Ink.rowDivider
        }
        hint: value ? qsTr("%1, %2").arg(title).arg(value) : title
        contentItem: RowLayout {
            LabelText {
                Layout.fillWidth: true
                text: row.title
                color: row.pen
            }
            LabelText {
                visible: !!row.value
                text: row.value
                color: row.light ? row.pen : Ink.muted
            }
            LabelText {
                text: "›"
                font.pixelSize: 19
                color: row.light ? row.pen : Ink.muted
            }
        }
    }
}
