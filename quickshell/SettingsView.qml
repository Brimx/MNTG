pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."
import "LauncherLogic.js" as TextLogic

FocusScope {
    id: root
    required property var session
    required property var desktop
    property string initialPage: ""
    signal dismiss()
    signal moveWindow()
    property string page: ""
    property string pending: ""
    property var history: []
    property bool returning: false
    property string storageSelection: ""
    signal storageSelected(string selection)
    property bool indexOnly: false
    property string term: ""
    readonly property var content: holder.item
    readonly property alias searchField: search
    readonly property bool narrow: width < 860
    readonly property bool indexVisible: !narrow || indexOnly
    readonly property bool detailsVisible: !narrow || !indexOnly
    readonly property bool dirty: !!content?.dirty
    readonly property var pages: [
        ["appearance",qsTr("Apariencia"),"fondos tema colores paleta acento movimiento wallpaper textura intensidad",qsTr("Personal")],
        ["panels",qsTr("Paneles"),"barra lanzador filas densidad recientes favoritos carpetas fijados",qsTr("Personal")],
        ["notifications",qsTr("Notificaciones"),"avisos silencio no molestar duracion dnd",qsTr("Personal")],
        ["shortcuts",qsTr("Atajos y gestos"),"teclas super combinaciones keyd espacios dedos touchpad",qsTr("Personal")],
        ["captures",qsTr("Capturas"),"captura pantalla grabaciones grabacion video carpeta guardar copiar portapapeles editar swappy aviso",qsTr("Personal")],
        ["apps_theme",qsTr("Aplicaciones"),"firefox thunar gtk qt tema privado perfil iconos fuentes",qsTr("Personal")],
        ["displays",qsTr("Pantallas"),"monitores resolucion escala hz salidas perfil proyectar disposicion giro duplicar",qsTr("Equipo")],
        ["network",qsTr("Red y VPN"),"wifi wi-fi ethernet conexion internet direccion ip contraseña",qsTr("Equipo")],
        ["bluetooth","Bluetooth","dispositivos auriculares buscar emparejar",qsTr("Equipo")],
        ["audio",qsTr("Audio"),"microfono volumen mezclador sonido altavoces mono balance salida entrada",qsTr("Equipo")],
        ["energy",qsTr("Energía"),"bateria carga limite perfiles vigilia bloqueo",qsTr("Equipo")],
        ["keyboard",qsTr("Teclado y RGB"),"distribucion idiomas repeticion touchpad panel tactil iluminacion brillo color",qsTr("Equipo")],
        ["apps",qsTr("Apps e inicio"),"aplicaciones arranque autoinicio fijados carpetas",qsTr("Sistema")],
        ["services",qsTr("Servicios"),"servicios procesos agentes hyprmoncfgd",qsTr("Sistema")],
        ["privacy",qsTr("Privacidad"),"portapapeles historial copias captura grabacion vista previa emoji letras canciones lrclib netease",qsTr("Sistema")],
        ["diagnostics",qsTr("Diagnóstico"),"versiones memoria rendimiento kernel sistema equipo",qsTr("Sistema")],
        ["performance",qsTr("Rendimiento"),"cpu ram memoria red temperaturas gpu bateria procesos uptime",qsTr("Sistema")],
        ["storage",qsTr("Almacenamiento"),"discos particiones sistemas archivos montaje ventoy",qsTr("Sistema")]
    ]
    readonly property var current: pages.find(p => p[0] === page) ?? pages[0]
    readonly property var filtered: {
        const words = TextLogic.fold(search.text.trim()).split(/\s+/)
        return pages.filter(p => words.every(w => TextLogic.fold(p.slice(0,3).join(" ")).includes(w) || TextLogic.fold(p[3]) === w))
    }
    property int cursor: 0
    focus: true
    function go(next, keyword = "") {
        if (pending) return
        if (next !== "close" && next !== "index" && !pages.some(p => p[0] === next)) return
        if (dirty && (next !== page || keyword)) {
            pending = next
            term = keyword
            keep.forceActiveFocus()
            return
        }
        route(next, keyword)
    }
    function route(next, keyword) {
        if (next === "close") { dismiss(); return }
        search.clear()
        if (next === "index") { indexOnly = true; search.forceActiveFocus(); return }
        term = keyword
        indexOnly = false
        if (next !== page) {
            if (returning) history = history.slice(0, -1)
            else if (!narrow) history = history.concat(page).slice(-32)
            returning = false
            holder.active = false
            page = next
            holder.active = true
        } else reveal()
        showSelection()
    }
    function showSelection() {
        const i = filtered.findIndex(p => p[0] === page)
        if (i >= 0) links.positionViewAtIndex(i,ListView.Contain)
    }
    function reveal() {
        if (!content || !detailsVisible || pending) return
        content.forceActiveFocus()
        if (term && content.reveal) content.reveal(term)
    }
    function cancelPrompt() { returning = false; pending = ""; term = ""; reveal() }
    function discard() {
        const dest = pending
        pending = ""
        if (content?.discard) content.discard()
        route(dest,term)
    }
    function back() {
        if (pending) cancelPrompt()
        else if (search.text) search.clear()
        else if (detailsVisible && content?.back && content.back() === true) return
        else if (narrow) go(indexOnly ? "close" : "index")
        else if (history.length) {
            returning = true
            go(history[history.length - 1])
        } else go("close")
    }
    Component.onCompleted: {
        indexOnly = narrow && !initialPage
        page = pages.some(p => p[0] === initialPage) ? initialPage : "appearance"
        if (!narrow && page !== "appearance") history = ["appearance"]
        holder.active = true
        showSelection()
    }
    Keys.onEscapePressed: back()
    Shortcut { sequence: "Alt+Left"; enabled: !root.pending && returnButton.visible; onActivated: root.back() }
    Shortcut {
        sequence: "Ctrl+F"; enabled: !root.pending
        onActivated: {
            if (root.narrow && root.dirty) { root.go("index"); return }
            if (root.narrow) root.indexOnly = true
            search.forceActiveFocus()
            search.selectAll()
        }
    }
    Binding {
        target: root.desktop.sound; property: "settingsActive"
        value: root.detailsVisible && root.page === "audio" && root.visible
    }
    Item {
        anchors.fill: parent
        enabled: !root.pending
        Paper {
            id: header
            width: parent.width; height: 62
            MouseArea { anchors.fill: parent; onPressed: root.moveWindow() }
            LabelText {
                visible: !root.narrow; x: returnButton.visible ? 58 : 21; height: parent.height
                text: qsTr("Ajustes"); font.family: Ink.notch.name; font.pixelSize: 25; color: Ink.ink
            }
            Tap {
                id: returnButton; objectName: "settingsBack"
                visible: root.detailsVisible && (root.narrow || root.history.length > 0
                    || root.page !== "appearance" || !!root.content?.panel?.enlarged || !!search.text)
                x: 8; y: 12; symbol: "\ue058"; tint: Ink.ink; hint: qsTr("Volver · Alt+←")
                onClicked: root.back()
            }
            TextField {
                id: search; objectName: "settingsSearch"; readOnly: root.narrow && root.dirty; height: 38; y: 12
                x: root.narrow ? (returnButton.visible ? 56 : 12) : 216
                width: Math.min(520,parent.width-x-62)
                font.family: Ink.regular.name; font.pixelSize: 15; leftPadding: 13
                color: Ink.ink; placeholderTextColor: "#56534e"
                placeholderText: width > 360 ? qsTr("Buscar micrófono, perfiles, atajos…") : qsTr("Buscar ajustes")
                Accessible.name: qsTr("Buscar ajustes")
                background: Rectangle { color: Ink.paper; border.width: parent.activeFocus ? 2 : 1; border.color: parent.activeFocus ? Ink.focusColor : "#a19b8e" }
                onTextChanged: {
                    root.cursor = 0
                    if (text && root.narrow && !root.dirty) root.indexOnly = true
                    links.positionViewAtBeginning()
                }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) root.back()
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        const row = root.filtered[root.cursor]
                        if (row) root.go(row[0],text)
                    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                        root.cursor = Math.max(0, Math.min(root.filtered.length-1,root.cursor+(event.key === Qt.Key_Down ? 1 : -1)))
                        links.positionViewAtIndex(root.cursor,ListView.Contain)
                    } else return
                    event.accepted = true
                }
            }
            Tap {
                anchors.right: parent.right; anchors.rightMargin: 10; y: 12
                symbol: "\ue4f6"; hint: qsTr("Cerrar ajustes"); tint: Ink.ink
                onClicked: root.go("close")
            }
        }
        InkSurface {
            id: sidebar
            visible: root.indexVisible
            y: header.height; width: root.narrow ? parent.width : 206; height: parent.height-y
            baseColor: Ink.ink; pattern: "seigaiha"; textureIntensity: Ink.textureOpacity * 0.65; canto: false
            ListView {
                id: links
                anchors.fill: parent; anchors.margins: 9; clip: true
                model: root.filtered
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                LabelText { anchors.centerIn: parent; visible: !links.count; text: qsTr("Sin resultados"); color: Ink.muted }
                delegate: Item {
                    id: row
                    required property int index
                    required property var modelData
                    readonly property bool heading: index === 0 || root.filtered[index-1]?.[3] !== modelData[3]
                    width: links.width; height: (heading ? 30 : 0) + (root.narrow ? 42 : 34)
                    LabelText {
                        visible: row.heading; x: 11; height: 30
                        text: row.modelData[3].toUpperCase(); font.family: Ink.mono.name; font.pixelSize: 11
                        color: Ink.muted; font.letterSpacing: 1.4
                    }
                    AbstractButton {
                        id: nav
                        objectName: "nav-"+row.modelData[0]
                        anchors.bottom: parent.bottom; width: parent.width; height: root.narrow ? 42 : 34
                        readonly property bool marked: search.activeFocus && search.text.length ? root.cursor === row.index : root.page === row.modelData[0]
                        Accessible.name: row.modelData[1]; hoverEnabled: true
                        background: Rectangle {
                            color: nav.marked || nav.hovered || nav.visualFocus ? Ink.tile : "transparent"
                            Rectangle { width: Ink.selectionBarWidth; height: parent.height; visible: nav.marked || nav.visualFocus; color: Ink.accent }
                        }
                        contentItem: LabelText { leftPadding: 12; text: row.modelData[1]; font.family: nav.marked ? Ink.bold.name : Ink.regular.name }
                        onClicked: root.go(row.modelData[0],search.text)
                    }
                }
            }
        }
        Item {
            id: right
            visible: root.detailsVisible
            x: root.narrow ? 0 : sidebar.width
            y: header.height; width: parent.width-x; height: parent.height-y; clip: true
            InkSurface { anchors.fill: parent; baseColor: Ink.ink; pattern: "seigaiha"; textureIntensity: Ink.textureOpacity * 0.65; canto: false }
            // Columna centrada común; las páginas con planos o gráficas usan más ancho.
            readonly property real column: Math.max(0, Math.min(width - 36,
                ["appearance","displays","performance","storage"].includes(root.page) ? 1280 : 900))
            readonly property real margin: (width - column) / 2
            LabelText {
                x: right.margin + 4; height: 58; text: root.current[1]
                font.family: Ink.notch.name; font.pixelSize: 23
            }
            LabelText {
                anchors.right: parent.right; anchors.rightMargin: right.margin + 2; height: 58; color: Ink.muted
                text: root.dirty ? qsTr("Sin guardar") : root.current[3]; font.family: Ink.mono.name; font.pixelSize: 12
            }
            Loader {
                id: holder
                active: false
                x: right.margin; y: 58; width: right.column; height: parent.height-y-14; focus: true
                sourceComponent: ["panels","apps"].includes(root.page) ? appComponent :
                    ["audio","energy","network","bluetooth"].includes(root.page) ? deviceComponent :
                    ["performance","storage"].includes(root.page) ? performanceComponent :
                    root.page === "displays" ? displaysComponent :
                    root.page === "apps_theme" ? appThemeComponent :
                    root.page === "captures" ? capturesComponent :
                    root.page === "appearance" ? appearanceComponent : infoComponent
                onLoaded: root.reveal()
            }
        }
        FadeHairline { y: header.height - 1; width: parent.width; z: 4 }
    }
    Component {
        id: appComponent
        SettingsApps { page: root.page; desktop: root.desktop; session: root.session; onOpenPage: name => root.go(name) }
    }
    Component {
        id: deviceComponent
        SettingsDevices { page: root.page; desktop: root.desktop; session: root.session; onOpenPage: name => root.go(name) }
    }
    Component {
        id: appearanceComponent
        SettingsAppearance { controller: root.session.appearance; desktop: root.desktop; onLeave: root.back() }
    }
    Component {
        id: performanceComponent
        SettingsPerformance {
            page: root.page
            desktop: root.desktop
            storageSelection: root.storageSelection
            onStorageSelected: selection => root.storageSelected(selection)
        }
    }
    Component {
        id: appThemeComponent
        SettingsAppTheme { desktop: root.desktop }
    }
    Component {
        id: capturesComponent
        SettingsCaptures { desktop: root.desktop }
    }
    Component {
        id: displaysComponent
        SettingsDisplays { desktop: root.desktop }
    }
    Component {
        id: infoComponent
        SettingsInfo { page: root.page; desktop: root.desktop; session: root.session }
    }
    Rectangle {
        anchors.fill: parent; visible: !!root.pending; color: "#ac000000"
        MouseArea { anchors.fill: parent }
        Paper {
            width: Math.min(parent.width-30,414); height: 148; anchors.centerIn: parent
            LabelText { x: 18; y: 14; height: 36; text: qsTr("Hay cambios sin guardar"); color: Ink.ink; font.family: Ink.notch.name; font.pixelSize: 20 }
            LabelText { x: 18; y: 49; text: qsTr("Si sales, se perderán los cambios de esta página."); color: Ink.ink; width: parent.width-36; wrapMode: Text.Wrap }
            Row {
                anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 14; spacing: 8
                Tap { id: keep; text: qsTr("Seguir editando"); tint: Ink.ink; onClicked: root.cancelPrompt() }
                Tap { text: qsTr("Descartar"); outlined: true; onClicked: root.discard() }
            }
        }
    }
}
