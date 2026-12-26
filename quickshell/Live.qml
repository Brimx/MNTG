import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower

Item {
    id: live
    readonly property QtObject tray: QtObject {
        readonly property var items: SystemTray.items
        readonly property Component menu: Component {
            QsMenuAnchor {
                required property Item trigger
                required property var sourceItem
                menu: sourceItem.menu
                anchor.item: trigger
                anchor.edges: Edges.Bottom | Edges.Right
                anchor.gravity: Edges.Bottom | Edges.Left
            }
        }
    }
    function appIcon(icon) {
        if (!icon) return ""
        return icon.startsWith("/") ? "file://" + icon : Quickshell.iconPath(icon, true)
    }
    readonly property Component pickerService: Component { PickerProcess {} }
    readonly property alias sound: soundModel
    AudioModel {
        id: soundModel
        service: Component { PickerProcess {} }
        meter: Component { PipePeak {} }
    }
    Process {
        running: soundModel.observing && Quickshell.env("MNTG_TEST") !== "1"
        command: ["/usr/bin/env", "LC_ALL=C", "/usr/bin/pactl", "subscribe"]
        stdout: SplitParser {
            onRead: line => {
                if (/ on (sink-input|sink|source|server|card) #/.test(line)) soundModel.invalidate()
            }
        }
    }
    property bool showOverview: false
    readonly property var overview: overviewLoader.item
    Loader {
        id: overviewLoader
        active: live.showOverview
        sourceComponent: OverviewSource { onNavigate: id => live.go(id) }
    }
    visible: false

    readonly property string clock: Qt.formatTime(systemClock.date, "hh:mm")
    readonly property int workspace: Hyprland.focusedWorkspace?.id ?? 0
    readonly property var spaces: {
        const ids = [];
        for (const space of Hyprland.workspaces.values) {
            if (space.id > 0)
                ids.push(space.id);
        }
        return ids.sort((a, b) => a - b);
    }

    readonly property var wifiDevices: {
        const devices = [];
        for (const device of Networking.devices.values) {
            if (device.type === DeviceType.Wifi)
                devices.push(device);
        }
        return devices;
    }
    readonly property bool wifiAvailable: wifiDevices.length > 0
    readonly property bool wifiOn: wifiAvailable && Networking.wifiHardwareEnabled && Networking.wifiEnabled
    readonly property var connectedWifi: {
        if (!wifiOn)
            return null;
        for (const device of wifiDevices) {
            for (const network of device.networks.values) {
                if (network.connected)
                    return network;
            }
        }
        return null;
    }
    readonly property bool wifiConnected: connectedWifi !== null
    readonly property int wifiStrength: {
        if (!wifiConnected || !Number.isFinite(connectedWifi.signalStrength))
            return 0;
        return percent(connectedWifi.signalStrength * 100);
    }
    readonly property string wifiSymbol: {
        if (!wifiOn || !wifiConnected)
            return "\ue4f2";
        return wifiStrength > 65 ? "\ue4ea" : wifiStrength > 35 ? "\ue4ee" : "\ue4ec";
    }
    readonly property string wifi: {
        if (!wifiAvailable)
            return "No disponible";
        if (!Networking.wifiHardwareEnabled)
            return "Bloqueado";
        if (!wifiOn)
            return "Apagado";
        return connectedWifi?.name || (wifiConnected ? "Conectado" : "Sin conexión");
    }

    readonly property BluetoothAdapter btAdapter: Bluetooth.defaultAdapter
    readonly property bool btAvailable: btAdapter !== null
    readonly property bool btOn: btAvailable && btAdapter.enabled
    readonly property string bluetooth: {
        if (!btAvailable)
            return "No disponible";
        if (btAdapter.state === BluetoothAdapterState.Blocked)
            return "Bloqueado";
        if (!btOn)
            return "Apagado";
        const connected = [];
        for (const device of btAdapter.devices.values) {
            if (device.connected && device.name)
                connected.push(device.name);
        }
        return connected.length ? connected.join(", ") : "Encendido";
    }

    readonly property UPowerDevice batteryDevice: UPower.displayDevice
    readonly property bool hasBattery: batteryDevice !== null && batteryDevice.ready && batteryDevice.isPresent
        && batteryDevice.type === UPowerDeviceType.Battery
    readonly property int battery: hasBattery ? percent(batteryDevice.percentage * 100) : -1
    readonly property bool charging: hasBattery && batteryDevice.state === UPowerDeviceState.Charging
    readonly property var powerOptions: profile === "No disponible" ? [] :
        (PowerProfiles.hasPerformanceProfile ? ["Ahorro","Equilibrado","Rendimiento"] : ["Ahorro","Equilibrado"])
    readonly property var powerIds: ({"Ahorro":"power-saver","Equilibrado":"balanced","Rendimiento":"performance"})
    property var powerState: null
    property bool powerPending: false
    property int powerGeneration: 0
    property int powerAttempt: 0
    property string requestedPower: ""
    function inspectPower(name) {
        if (!powerOptions.includes(name) || Quickshell.env("MNTG_TEST") === "1") return
        powerGeneration++
        requestedPower = powerIds[name]
        powerState = null
        powerAttempt = 0
        powerPending = true
        powerDelay.restart()
    }
    Timer {
        id: powerDelay
        interval: live.powerAttempt ? 1250 : 300
        onTriggered: powerProbe.send({kind:"power",action:"status",target:live.requestedPower,generation:live.powerGeneration})
    }
    PickerProcess {
        id: powerProbe
        onResult: (req,data) => {
            if (req.generation !== live.powerGeneration) return
            live.powerState = data
            if ((!data || data.issues.length) && ++live.powerAttempt < 6) powerDelay.restart()
            else live.powerPending = false
        }
    }
    function selectPower(name) {
        if (!powerOptions.includes(name) || Quickshell.env("MNTG_TEST") === "1") return
        inspectPower(name)
        PowerProfiles.profile = name === "Ahorro" ? PowerProfile.PowerSaver :
            name === "Rendimiento" ? PowerProfile.Performance : PowerProfile.Balanced
    }
    readonly property string profile: {
        switch (PowerProfiles.profile) {
        case PowerProfile.PowerSaver:
            return "Ahorro";
        case PowerProfile.Balanced:
            return "Equilibrado";
        case PowerProfile.Performance:
            return "Rendimiento";
        default:
            return "No disponible";
        }
    }

    // Con el filtro de mono o ecualizador, el volumen que cuenta es el de la salida física.
    readonly property PwNode sink: {
        const node = Pipewire.defaultAudioSink
        if (!node?.name.startsWith("mntg_effect_")) return node
        return Pipewire.nodes.values.find(other => other.name === node.nickname) ?? node
    }
    readonly property PwNode source: Pipewire.defaultAudioSource
    readonly property PwNodeAudio outputAudio: sink?.ready ? sink.audio : null
    readonly property PwNodeAudio inputAudio: source?.ready ? source.audio : null
    readonly property int volume: outputAudio ? Math.round(peak * 100) : -1
    // El canal más alto, como el mezclador; la media bajaría con el balance.
    readonly property real peak: Math.max(0, ...(outputAudio?.volumes ?? []))
    readonly property bool muted: outputAudio?.muted ?? false
    readonly property bool micAvailable: inputAudio !== null
    readonly property bool micMuted: inputAudio?.muted ?? false

    readonly property int brightness: brightnessInfo.level
    readonly property string batteryRemaining: batteryEta.eta
    readonly property string batteryWatts: batteryEta.watts
    readonly property var wifiRows: menuState.wifiEntries.map(entry => entry.row)
    readonly property var btRows: menuState.btEntries.map(entry => entry.row)
    readonly property string linkMessage: menuState.message
    readonly property bool scanning: menuState.scanKind !== ""

    QtObject {
        id: menuState

        property string message: ""
        property string scanKind: ""
        property var scanWifiDevices: []
        property BluetoothAdapter scanBtAdapter: null
        property var pendingTarget: null
        property bool pendingConnect: false
        property string pendingKind: ""

        readonly property var wifiEntries: {
            const entries = [];
            if (!live.wifiOn)
                return entries;
            for (const device of live.wifiDevices) {
                for (const network of device.networks.values) {
                    if (!network.name)
                        continue;
                    const open = network.security === WifiSecurityType.Open;
                    const supportsPsk = network.security === WifiSecurityType.WpaPsk
                        || network.security === WifiSecurityType.Wpa2Psk
                        || network.security === WifiSecurityType.Sae;
                    entries.push({ target: network, row: {
                        key: JSON.stringify([device.name, network.name]),
                        name: network.name,
                        connected: network.connected,
                        known: network.known,
                        secured: !open,
                        unsupported: !network.connected && !network.known && !open && !supportsPsk,
                        strength: Number.isFinite(network.signalStrength)
                            ? live.percent(network.signalStrength * 100) : -1
                    } });
                }
            }
            return entries.sort((a, b) => Number(b.row.connected) - Number(a.row.connected)
                || Number(b.row.known) - Number(a.row.known) || b.row.strength - a.row.strength
                || a.row.name.localeCompare(b.row.name));
        }

        readonly property var btEntries: {
            const entries = [];
            if (!live.btOn)
                return entries;
            for (const device of live.btAdapter.devices.values) {
                entries.push({ target: device, row: {
                    key: device.dbusPath,
                    name: device.name || device.address || "Dispositivo Bluetooth",
                    connected: device.connected,
                    known: device.paired,
                    secured: false,
                    unsupported: device.blocked && !device.connected,
                    strength: -1
                } });
            }
            return entries.sort((a, b) => Number(b.row.connected) - Number(a.row.connected)
                || Number(b.row.known) - Number(a.row.known) || a.row.name.localeCompare(b.row.name));
        }

        function finish(message: string): void {
            linkTimeout.stop();
            pendingTarget = null;
            pendingKind = "";
            menuState.message = message;
        }

        function checkLink(): void {
            if (!pendingTarget)
                return;
            if (pendingTarget.connected === pendingConnect) {
                finish(pendingConnect ? "Conectado." : "Desconectado.");
            } else if (pendingKind === "bt"
                    && pendingTarget.state === (pendingConnect ? BluetoothDeviceState.Disconnected
                                                               : BluetoothDeviceState.Connected)) {
                finish(pendingConnect ? "No se pudo conectar el dispositivo."
                                      : "No se pudo desconectar el dispositivo.");
            }
        }
    }

    function scan(kind: string): void {
        if (kind !== "wifi" && kind !== "bt")
            return;
        if (menuState.scanKind === kind) {
            scanTimeout.restart();
            return;
        }
        stopScan();
        if ((kind === "wifi" && !wifiOn) || (kind === "bt" && !btOn)) {
            menuState.message = kind === "wifi" ? "Activa el Wi-Fi para buscar redes."
                                               : "Activa el Bluetooth para buscar dispositivos.";
            return;
        }
        menuState.scanKind = kind;
        menuState.message = "";
        if (kind === "wifi") {
            menuState.scanWifiDevices = wifiDevices.filter(device => !device.scannerEnabled);
            for (const device of menuState.scanWifiDevices)
                device.scannerEnabled = true;
        } else if (!btAdapter.discovering) {
            menuState.scanBtAdapter = btAdapter;
            btAdapter.discovering = true;
        }
        scanTimeout.restart();
    }

    function stopScan(): void {
        scanTimeout.stop();
        const devices = menuState.scanWifiDevices;
        const adapter = menuState.scanBtAdapter;
        menuState.scanWifiDevices = [];
        menuState.scanBtAdapter = null;
        menuState.scanKind = "";
        for (const device of devices) {
            try {
                device.scannerEnabled = false;
            } catch (error) {
                // El dispositivo puede desaparecer durante un escaneo.
            }
        }
        if (adapter) {
            try {
                adapter.discovering = false;
            } catch (error) {
                // El adaptador puede desaparecer durante un escaneo.
            }
        }
    }

    // false: hay otra operación en curso y la petición no se usó.
    function link(kind: string, key: string, secret: string): bool {
        if (kind !== "wifi" && kind !== "bt")
            return true;
        if (menuState.pendingKind !== "")
            return false;

        const entries = kind === "wifi" ? menuState.wifiEntries : menuState.btEntries;
        const selected = entries.find(entry => entry.row.key === key);
        if (!selected) {
            menuState.message = kind === "wifi" ? "La red ya no está disponible."
                                               : "El dispositivo ya no está disponible.";
            return true;
        }
        if (selected.row.unsupported) {
            menuState.message = kind === "wifi" ? "Este tipo de seguridad requiere un perfil de red."
                                               : "El dispositivo está bloqueado.";
            return true;
        }
        const connecting = !selected.row.connected;
        const target = selected.target;
        const needsSecret = kind === "wifi" && connecting && !selected.row.known && selected.row.secured;
        if (needsSecret && !secret) {
            menuState.message = "Introduce la contraseña de la red.";
            return true;
        }
        if (kind === "wifi" ? target.stateChanging
            : target.state === BluetoothDeviceState.Connecting || target.state === BluetoothDeviceState.Disconnecting) {
            menuState.message = "Ya hay una operación en curso.";
            return false;
        }
        if (kind === "bt" && connecting && !selected.row.known) {
            stopScan();
            if (blueman.running) {
                menuState.message = "Completa el emparejamiento en Blueman.";
            } else {
                blueman.startedSuccessfully = false;
                blueman.running = true;
            }
            return true;
        }

        menuState.pendingKind = kind;
        menuState.pendingConnect = connecting;
        menuState.pendingTarget = target;
        menuState.message = connecting ? "Conectando…" : "Desconectando…";
        linkTimeout.restart();
        if (!connecting)
            target.disconnect();
        else if (needsSecret)
            target.connectWithPsk(secret);
        else
            target.connect();
        return true;
    }

    onWifiOnChanged: {
        if (!wifiOn && menuState.scanKind === "wifi")
            stopScan();
    }
    onBtOnChanged: {
        if (!btOn && menuState.scanKind === "bt")
            stopScan();
    }
    onBtAdapterChanged: {
        if (menuState.scanKind === "bt")
            stopScan();
    }

    Timer {
        id: scanTimeout
        interval: 20000
        onTriggered: live.stopScan()
    }

    Timer {
        id: linkTimeout
        interval: 60000
        onTriggered: menuState.finish("No se confirmó el cambio de conexión.")
    }

    Connections {
        target: menuState.pendingTarget
        ignoreUnknownSignals: true

        function onConnectedChanged() {
            Qt.callLater(menuState.checkLink);
        }

        function onStateChanged() {
            Qt.callLater(menuState.checkLink);
        }

        function onConnectionFailed() {
            menuState.finish("No se pudo conectar a la red. Revisa la contraseña o vuelve a intentarlo.");
        }
    }

    Process {
        id: blueman
        command: ["/usr/bin/blueman-manager"]

        property bool startedSuccessfully: false

        onStarted: {
            startedSuccessfully = true;
            menuState.message = "Completa el emparejamiento en Blueman.";
        }
        onRunningChanged: {
            if (!running && !startedSuccessfully)
                menuState.message = "No se pudo abrir Blueman.";
        }
        onExited: exitCode => {
            if (exitCode !== 0 && menuState.message === "Completa el emparejamiento en Blueman.")
                menuState.message = "Blueman no se abrió correctamente.";
        }
    }

    function percent(value: real): int {
        return Math.round(Math.max(0, Math.min(100, value)));
    }

    function go(id: int): void {
        if (id <= 0 || !Hyprland.requestSocketPath)
            return;
        for (const space of Hyprland.workspaces.values) {
            if (space.id === id) {
                space.activate();
                return;
            }
        }
        if (Hyprland.usingLua)
            Hyprland.dispatch('hl.dsp.focus({ workspace = "' + id + '" })');
        else
            Hyprland.dispatch("workspace " + id);
    }

    function setVolume(value: real): void {
        if (!outputAudio || !Number.isFinite(value))
            return;
        const levels = outputAudio.volumes;
        // En el cero exacto se olvidaría el balance; .0045 es inaudible.
        const next = Math.max(percent(value) / 100, levels.some(level => level !== peak) ? .0045 : 0);
        outputAudio.volumes = levels.map(level => peak > 0 ? next * level / peak : next);
    }

    function setBrightness(value: real): void {
        if (brightness < 0 || !Number.isFinite(value))
            return;
        const target = Math.max(1, percent(value));
        brightnessInfo.level = target;
        brightnessWrite.pending = target;
        brightnessWrite.applyPending();
    }

    function mute(): void {
        if (outputAudio)
            outputAudio.muted = !muted;
    }

    function mic(): void {
        if (inputAudio)
            inputAudio.muted = !micMuted;
    }

    function toggleWifi(): void {
        if (wifiAvailable && Networking.wifiHardwareEnabled)
            Networking.wifiEnabled = !wifiOn;
    }

    function toggleBt(): void {
        if (btAvailable && btAdapter.state !== BluetoothAdapterState.Blocked)
            btAdapter.enabled = !btOn;
    }

    SystemClock {
        id: systemClock
        precision: SystemClock.Minutes
    }

    PwObjectTracker {
        objects: [live.sink, live.source].filter(node => node !== null)
    }

    Process {
        id: brightnessInfo

        property int level: -1

        command: ["sh", "-c", "for d in /sys/class/backlight/*; do [ -r \"$d/brightness\" ] && [ -r \"$d/max_brightness\" ] || continue; b=$(cat \"$d/brightness\"); m=$(cat \"$d/max_brightness\"); [ \"$m\" -gt 0 ] && echo $(( (b * 100 + m / 2) / m )) && exit 0; done; exit 1"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const n = Number(text.trim());
                if (Number.isFinite(n) && text.trim().length > 0)
                    brightnessInfo.level = live.percent(n);
            }
        }
    }

    // El fin de brightnessctl y su evento de udev llegan juntos: una sola relectura.
    Timer {
        id: brightnessRead
        interval: 40
        onTriggered: {
            if (brightnessWrite.running) return;
            if (brightnessInfo.running) restart();
            else brightnessInfo.running = true;
        }
    }

    Process {
        id: brightnessWrite

        property int pending: -1

        function applyPending(): void {
            if (running || pending < 0)
                return;
            const next = pending;
            pending = -1;
            exec(["brightnessctl", "-c", "backlight", "--min-value=1", "set", next + "%"]);
        }

        onExited: Qt.callLater(() => {
            if (brightnessWrite.pending >= 0)
                brightnessWrite.applyPending();
            else
                brightnessRead.start();
        })
    }

    Process {
        command: ["stdbuf", "-oL", "udevadm", "monitor", "--kernel", "--subsystem-match=backlight"]
        running: true
        stdout: SplitParser {
            onRead: data => {
                if (data.startsWith("KERNEL") && !brightnessWrite.running)
                    brightnessRead.start();
            }
        }
    }

    Process {
        id: batteryEta
        property string eta: ""
        property string watts: ""
        command: [
            "sh", "-c",
            "for d in /sys/class/power_supply/BAT*; do " +
            "[ -r \"$d/status\" ] || continue; " +
            "st=$(cat \"$d/status\"); " +
            "now=$(cat \"$d/energy_now\" 2>/dev/null || cat \"$d/charge_now\" 2>/dev/null || echo 0); " +
            "full=$(cat \"$d/energy_full\" 2>/dev/null || cat \"$d/charge_full\" 2>/dev/null || echo 0); " +
            "pnow=$(cat \"$d/power_now\" 2>/dev/null || echo 0); " +
            "cnow=$(cat \"$d/current_now\" 2>/dev/null || echo 0); " +
            "vnow=$(cat \"$d/voltage_now\" 2>/dev/null || echo 0); " +
            "rate=$pnow; [ \"$rate\" -le 0 ] && rate=$cnow; " +
            "watts=''; " +
            "if [ \"$pnow\" -gt 10000 ]; then watts=$(awk -v p=\"$pnow\" 'BEGIN{printf \"%.1f W\", p/1e6}'); " +
            "elif [ \"$cnow\" -gt 1000 ] && [ \"$vnow\" -gt 1000 ]; then watts=$(awk -v c=\"$cnow\" -v v=\"$vnow\" 'BEGIN{printf \"%.1f W\", (c*v)/1e12}'); fi; " +
            "eta=''; " +
            "if [ \"$rate\" -gt 1000 ]; then " +
            "  if [ \"$st\" = Discharging ]; then mins=$(( now * 60 / rate )); pre='~'; " +
            "  elif [ \"$st\" = Charging ] && [ \"$full\" -gt \"$now\" ]; then mins=$(( (full - now) * 60 / rate )); pre='Carga ~'; " +
            "  else mins=0; pre=''; fi; " +
            "  if [ \"$mins\" -gt 0 ]; then h=$(( mins / 60 )); m=$(( mins % 60 )); " +
            "    if [ \"$h\" -gt 0 ]; then eta=\"${pre}${h}h ${m}m\"; else eta=\"${pre}${m}m\"; fi; " +
            "  fi; " +
            "fi; " +
            "printf '%s|%s' \"$eta\" \"$watts\"; exit 0; done"
        ]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("|")
                batteryEta.eta = parts[0] ?? ""
                batteryEta.watts = parts[1] ?? ""
            }
        }
    }
    Timer {
        interval: 60000
        repeat: true
        running: live.battery >= 0
        onTriggered: if (!batteryEta.running) batteryEta.running = true
    }
    onChargingChanged: if (!batteryEta.running) batteryEta.running = true
    onBatteryChanged: if (!batteryEta.running) batteryEta.running = true
}
