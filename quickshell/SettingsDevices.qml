pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "."

FocusScope {
    id: settings
    required property var desktop
    required property var session
    required property string page
    signal openPage(string name)
    implicitWidth: 680
    implicitHeight: 520
    focus: true

    readonly property var charge: session?.charge ?? desktop?.charge ?? null

    property bool savedNetworks: false
    property bool advancedBluetooth: false
    property string bluetoothKey: ""
    property string bluetoothName: ""
    onPageChanged: {
        savedNetworks = false
        advancedBluetooth = false
    }

    function openBluetooth(row): void {
        bluetoothKey = row?.key ?? ""
        bluetoothName = row?.name ?? ""
        advancedBluetooth = true
    }

    function closeConnectivity(): void {
        savedNetworks = false
        advancedBluetooth = false
        refocusRadio.restart()
    }
    Timer {
        id: refocusRadio; interval: 0
        onTriggered: {
            const radio = radios.item as RadioPage
            if (radio) {
                const button = findControl(radio, item =>
                    ["savedNetworks", "bluetoothDetails"].includes(item.objectName))
                button?.forceActiveFocus()
            }
        }
    }
    readonly property var batteryPane: (energy.item as EnergyPage)?.battery ?? null
    readonly property bool dirty: !!batteryPane && batteryPane.draft !== charge.limit
    function discard() { batteryPane?.reset() }
    function back(): bool {
        if (savedNetworks || advancedBluetooth) {
            if (!(advanced.item as AdvancedConnectivity)?.back()) closeConnectivity()
            return true
        }
        const radio = radios.item as RadioPage
        if (radio?.pane.selectedKey) {
            radio.pane.clearSelection()
            return true
        }
        return false
    }

    function reveal(term: string): void {
        const query = term.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "")
        if (page === "network" && /vpn|ethernet|guardad/.test(query)) { savedNetworks = true; return }
        if (page === "bluetooth" && /alias|bloque|confia|olvid/.test(query)) { openBluetooth(null); return }
        if (radios.item) (radios.item as RadioPage).reveal(query)
        else if (audio.item) (audio.item as AudioPage).reveal(query)
        else if (energy.item) (energy.item as EnergyPage).reveal(query)
        else forceActiveFocus()
    }

    function findControl(item: Item, matches: var): Item {
        if (matches(item) && item.visible && item.enabled) return item
        for (const child of item.children) {
            const match = findControl(child, matches)
            if (match) return match
        }
        return null
    }

    Keys.onEscapePressed: event => event.accepted = back()

    component Detail: LabelText {
        width: parent.width
        color: Ink.muted
        wrapMode: Text.Wrap
    }

    component ScrollPage: ScrollView {
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        FocusFollow { view: contentItem as Flickable }
        function showControl(control: Item): void {
            control.forceActiveFocus()
            const viewport = contentItem as Flickable
            const y = control.mapToItem(viewport.contentItem, 0, 0).y
            if (y < viewport.contentY)
                viewport.contentY = y
            else if (y + control.height > viewport.contentY + availableHeight)
                viewport.contentY = y + control.height - availableHeight
        }
    }

    component RadioPage: Item {
        id: radio
        required property string kind
        readonly property alias pane: links
        readonly property bool wireless: kind === "wifi"
        readonly property bool available: wireless ? settings.desktop.wifiAvailable : settings.desktop.btAvailable
        property var scanOwner: null

        function stopScan(): void {
            const owner = scanOwner
            scanOwner = null
            if (owner?.scanning) owner.stopScan()
        }

        function reveal(query: string): void {
            const toggle = wireless ? "\ue4ea" : "\ue0da"
            const wantsScan = /buscar|actualiz|escane|dispositivo/.test(query)
            const scan = wantsScan ? settings.findControl(links, item => item instanceof Tap && item.symbol === "\ue094") : null
            const target = scan ?? settings.findControl(links, item => item instanceof Tap && item.symbol === toggle) ?? status
            target.forceActiveFocus()
        }

        onKindChanged: {
            stopScan()
            links.clearSelection()
        }
        onAvailableChanged: if (!available) stopScan()
        Component.onDestruction: stopScan()
        Connections {
            target: radio.scanOwner
            function onScanningChanged() {
                if (!radio.scanOwner?.scanning) radio.scanOwner = null
            }
        }
        QtObject {
            id: radioBackend
            readonly property bool wifiOn: settings.desktop.wifiOn
            readonly property bool btOn: settings.desktop.btOn
            readonly property var wifiRows: settings.desktop.wifiRows
            readonly property var btRows: settings.desktop.btRows
            readonly property bool scanning: settings.desktop.scanning
            readonly property string linkMessage: settings.desktop.linkMessage
            onWifiOnChanged: if (radio.wireless && !wifiOn) radio.stopScan()
            onBtOnChanged: if (!radio.wireless && !btOn) radio.stopScan()
            function toggleWifi() { settings.desktop.toggleWifi() }
            function toggleBt() { settings.desktop.toggleBt() }
            function link(kind, key, secret) { return settings.desktop.link(kind, key, secret) }
            function scan(kind) {
                if (scanning) return
                const desktop = settings.desktop
                desktop.scan(kind)
                if (desktop.scanning) radio.scanOwner = desktop
            }
        }

        SettingsSection { id: heading; title: radio.wireless ? qsTr("Wi-Fi") : qsTr("Bluetooth") }
        Detail {
            id: status
            anchors.top: heading.bottom; anchors.topMargin: 8
            text: radio.available
                ? (radio.wireless ? settings.desktop.wifi : settings.desktop.bluetooth)
                : (radio.wireless ? qsTr("No se detectó un adaptador Wi-Fi.") : qsTr("No se detectó un adaptador Bluetooth."))
        }

        ConnectionsPane {
            id: links
            objectName: "settingsConnections"
            anchors.top: status.bottom
            anchors.topMargin: 8
            anchors.bottom: footer.top
            anchors.bottomMargin: 8
            width: parent.width
            kind: radio.kind
            backend: radioBackend
            visible: radio.available
            enabled: radio.available
        }

        Column {
            id: footer
            anchors.bottom: parent.bottom
            width: parent.width
            spacing: 4
            Tap {
                visible: radio.wireless; objectName: "savedNetworks"
                width: parent.width; outlined: true
                text: qsTr("Redes guardadas, Ethernet y VPN")
                onClicked: settings.savedNetworks = true
            }
            Tap {
                objectName: "bluetoothDetails"
                visible: !radio.wireless
                width: parent.width
                outlined: true
                text: links.chosen ? qsTr("Detalles del dispositivo") : qsTr("Dispositivos y adaptador")
                onClicked: settings.openBluetooth(links.chosen)
            }
            Tap {
                objectName: "bluetoothAudio"
                visible: !radio.wireless
                width: parent.width
                text: qsTr("Cambiar salida de audio")
                outlined: true
                onClicked: settings.openPage("audio")
            }
        }
    }

    Loader {
        id: radios
        anchors.fill: parent
        active: settings.visible && !settings.savedNetworks && !settings.advancedBluetooth && (settings.page === "network" || settings.page === "bluetooth")
        sourceComponent: RadioPage { kind: settings.page === "network" ? "wifi" : "bt" }
    }

    Loader {
        id: advanced
        anchors.fill: parent
        active: settings.visible && (settings.savedNetworks || settings.advancedBluetooth)
        sourceComponent: AdvancedConnectivity {
            objectName: "settingsAdvancedConnectivity"
            section: settings.advancedBluetooth ? "bluetooth" : "network"
            serviceFactory: settings.desktop.connectivityService ?? settings.desktop.pickerService ?? null
            initialKey: settings.bluetoothKey
            initialName: settings.bluetoothName
            onClosed: settings.closeConnectivity()
        }
    }

    component AudioPage: ScrollPage {
        id: audioPage
        readonly property var sound: settings.desktop.sound
        function reveal(query: string): void {
            const mixer = mixerLoader.item
            if (mixer) {
                const name = /microfono|entrada/.test(query) ? "mute-source-" :
                    /balance/.test(query) ? "balance" : /mono/.test(query) ? "mono" : "outputRoute"
                const control = settings.findControl(mixer, item => item.objectName === name)
                if (control) {
                    showControl(control)
                    return
                }
            }
            showControl(audioStatus.visible ? audioStatus : audioHelp)
        }
        Column {
            width: audioPage.availableWidth
            spacing: 12
            SettingsSection { title: qsTr("Mezclador") }
            Detail {
                id: audioStatus
                visible: !!text
                text: !audioPage.sound ? qsTr("El servicio de audio no está disponible.") :
                    audioPage.sound.busy ? qsTr("Consultando audio…") :
                    audioPage.sound.sinks.length === 0 && audioPage.sound.sources.length === 0
                        ? qsTr("No se detectaron dispositivos de audio.") : ""
            }
            Loader {
                id: mixerLoader
                width: parent.width
                active: !!audioPage.sound
                sourceComponent: MixerPane { sound: audioPage.sound }
            }
            SettingsTool {
                id: audioHelp; width: parent.width
                desktop: settings.desktop; name: "audio"; label: qsTr("Perfiles y puertos en pwvucontrol")
            }
        }
    }

    component EnergyPage: ScrollPage {
        id: energyPage
        readonly property alias battery: batteryLoader.item
        function reveal(query: string): void {
            const limit = /carga|bateria|limite/.test(query) && battery
                ? settings.findControl(battery, item => item instanceof Slider) : null
            const summary = battery ? settings.findControl(battery,
                item => item instanceof LabelText && item.text === settings.desktop.profile) : profile
            showControl(limit ?? (/vigilia|inact|suspens/.test(query) && awake.enabled ? awake :
                /bloque/.test(query) && lock.enabled ? lock : summary ?? battery ?? profile))
        }
        Component.onCompleted: settings.charge?.refresh()
        Column {
            width: energyPage.availableWidth
            spacing: 12
            SettingsSection { title: qsTr("Batería y sesión") }
            LabelText {
                id: profile
                width: parent.width
                visible: !settings.charge
                text: qsTr("Perfil de energía · %1").arg(settings.desktop.profile)
                font.family: Ink.bold.name
            }
            Loader {
                id: batteryLoader
                width: parent.width
                active: !!settings.charge
                sourceComponent: BatteryPane {
                    objectName: "settingsBattery"
                    sectioned: true
                    backend: settings.desktop
                    charge: settings.charge
                }
            }
            Detail {
                visible: !settings.charge
                text: qsTr("No hay servicio de límite de carga en esta sesión.")
            }
            Row {
                width: parent.width
                spacing: 6
                Tap {
                    id: awake
                    objectName: "settingsAwake"
                    width: (parent.width - 12) / 3
                    outlined: true
                    enabled: !!settings.session?.canAwake
                    selected: !!settings.session?.awake
                    text: selected ? qsTr("Cancelar vigilia") : qsTr("Vigilia · 30 min")
                    onClicked: settings.session.wake()
                }
                Tap {
                    id: lock
                    width: awake.width
                    outlined: true
                    enabled: !!settings.session?.canLock
                    text: qsTr("Bloquear")
                    onClicked: settings.session.lock()
                }
                Tap {
                    objectName: "settingsSuspend"
                    width: awake.width
                    outlined: true
                    enabled: !!settings.session?.canLock && !settings.session?.recording
                    text: qsTr("Suspender")
                    hint: qsTr("Suspender el equipo")
                    onClicked: settings.session.suspend()
                }
            }
            Detail {
                visible: !awake.enabled || !lock.enabled
                text: qsTr("La vigilia, el bloqueo y la suspensión requieren el servicio de energía de la sesión.")
            }
        }
    }

    Loader {
        id: audio
        anchors.fill: parent
        active: settings.visible && settings.page === "audio"
        sourceComponent: AudioPage {}
    }

    Loader {
        id: energy
        anchors.fill: parent
        active: settings.visible && settings.page === "energy"
        sourceComponent: EnergyPage {}
    }
}
