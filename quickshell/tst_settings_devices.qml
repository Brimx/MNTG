pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtTest
import "."

Item {
    width: 680
    height: 520

    Preview { id: demo; visible: false }
    SettingsDevices {
        id: devices
        desktop: demo.sampleData
        session: demo.sampleData
        page: ""
    }
    TestCase {
        name: "SettingsDevices"
        when: windowShown
        SignalSpy { id: navigation; target: devices; signalName: "openPage" }

        function control(name) {
            const item = findChild(devices, name)
            verify(item, name)
            return item
        }

        function scanButton() {
            return devices.findControl(control("settingsConnections"), item => item instanceof Tap && item.symbol === "\ue094")
        }

        function init() {
            devices.width = 350
            devices.height = 350
            devices.visible = true
            devices.page = ""
            demo.sampleData.wifiAvailable = true
            demo.sampleData.wifiOn = true
            demo.sampleData.btOn = true
            demo.sampleData.stopScan()
            demo.sampleData.charge.limit = 80
            demo.sampleData.awake = false
            demo.audioSource.active = false
            navigation.clear()
        }

        function test_wifiActionsAndEscape() {
            devices.page = "network"
            const panel = control("settingsConnections")
            verify(!demo.sampleData.scanning)
            devices.reveal("Buscar Wi-Fi")
            const scan = scanButton()
            tryVerify(() => scan.activeFocus)
            verify(!demo.sampleData.scanning)
            mouseClick(scan)
            verify(demo.sampleData.scanning)
            panel.choose("b")
            const secret = control("secret")
            const link = control("link")
            verify(!link.enabled)
            secret.text = "simulada"
            verify(link.enabled)
            keyClick(Qt.Key_Escape)
            compare(secret.text, "")
            compare(panel.selectedKey, "")
            verify(!devices.back())
            devices.page = "bluetooth"
            verify(!demo.sampleData.scanning)
            compare(panel.kind, "bt")
            compare(panel.selectedKey, "")
            verify(!secret.visible)
        }

        function test_bluetoothStopsOnHide() {
            devices.page = "bluetooth"
            verify(!demo.sampleData.scanning)
            mouseClick(scanButton())
            verify(demo.sampleData.scanning)
            mouseClick(control("bluetoothAudio"))
            compare(navigation.count, 1)
            compare(navigation.signalArguments[0][0], "audio")
            devices.visible = false
            verify(!demo.sampleData.scanning)
        }

        function test_scanOwnership() {
            devices.width = devices.implicitWidth
            devices.height = devices.implicitHeight
            demo.sampleData.scan("wifi")
            devices.page = "bluetooth"
            verify(demo.sampleData.scanning)
            devices.page = ""
            verify(demo.sampleData.scanning)
            demo.sampleData.stopScan()
            devices.page = "network"
            mouseClick(scanButton())
            verify(demo.sampleData.scanning)
            demo.sampleData.toggleWifi()
            verify(!demo.sampleData.scanning)
        }

        function test_wifiUnavailable() {
            demo.sampleData.wifiAvailable = false
            devices.page = "network"
            verify(!control("settingsConnections").visible)
            verify(!demo.sampleData.scanning)
        }

        function test_audioFocusAndActions() {
            devices.page = "audio"
            verify(!demo.audioSource.active)
            demo.audioSource.active = true
            tryCompare(demo.audioSource, "busy", false)
            const mic = control("mute-source-")
            verify(mic.selected)
            devices.reveal("Micrófono")
            tryVerify(() => mic.activeFocus)
            verify(demo.audioSource.source.mute)
            keyClick(Qt.Key_Space)
            verify(!demo.audioSource.source.mute)
            keyClick(Qt.Key_Space)
            verify(demo.audioSource.source.mute)
            devices.page = "energy"
            verify(demo.audioSource.active)
        }

        function test_energyApplyAndActions() {
            devices.page = "energy"
            const panel = control("settingsBattery")
            compare(panel.draft, 80)
            panel.draft = 60
            devices.reveal("Límite de carga")
            const slider = devices.findControl(panel, item => item instanceof Slider)
            tryVerify(() => slider.activeFocus)
            control("applyCharge").forceActiveFocus()
            compare(demo.sampleData.charge.limit, 80)
            keyClick(Qt.Key_Space)
            compare(demo.sampleData.charge.limit, 60)
            panel.draft = 100
            devices.page = "audio"
            devices.page = "energy"
            compare(control("settingsBattery").draft, 60)
            const awake = control("settingsAwake")
            devices.reveal("Vigilia")
            tryVerify(() => awake.activeFocus)
            verify(!demo.sampleData.awake)
            keyClick(Qt.Key_Space)
            verify(demo.sampleData.awake)
            const suspend = control("settingsSuspend")
            verify(suspend.enabled)
            demo.sampleData.recording = true
            verify(!suspend.enabled)
            demo.sampleData.recording = false
            demo.sampleData.page = "control"
            mouseClick(suspend)
            compare(demo.sampleData.page, "")
        }
    }
}
