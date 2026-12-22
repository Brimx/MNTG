pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "."

Rectangle {
    id: surface
    width: 1920
    height: 1080
    color: Ink.ink

    Component { id: factory; DemoConnectivity {} }
    AdvancedConnectivity {
        id: pane
        anchors.fill: parent
        anchors.margins: 20
        section: "network"
        serviceFactory: factory
    }

    TestCase {
        name: "AdvancedConnectivity"
        when: windowShown

        function control(name) {
            const item = findChild(pane, name)
            verify(!!item, name)
            return item
        }

        function click(name) {
            wait(30)
            const item = control(name)
            verify(item.visible && item.enabled, name)
            mouseClick(item)
        }

        function test_1_profilesEditAndDelete() {
            tryVerify(() => !!pane.snapshot)
            compare(pane.groups[0].profiles.length, 2)
            compare(pane.groups[1].interfaces[0].device, "enp2s0")
            click("connectivity-entry-home")
            compare(pane.selected.uuid, "home")
            click("connectivityEdit")
            compare(pane.details.ipv4_method, "auto")
            click("connectivitySave")
            compare(pane.details, null)
            compare(pane.notice, "Cambios aplicados.")
            click("connectivityForget")
            compare(pane.confirmation, "forget")
            compare(pane.groups[0].profiles.length, 2)
            verify(pane.back())
            compare(pane.groups[0].profiles.length, 2)
            click("connectivityForget")
            click("connectivityConfirm")
            compare(pane.groups[0].profiles.length, 1)
            compare(pane.selected, null)
        }

        function test_2_vpnConnection() {
            pane.choose("vpn")
            verify(!pane.selected.active)
            click("connectivityToggle")
            verify(pane.selected.active)
            click("connectivityToggle")
            verify(!pane.selected.active)
            verify(pane.back())
        }

        function test_3_bluetooth() {
            pane.section = "bluetooth"
            pane.initialKey = "/org/bluez/hci0/dev_02_00_00_00_00_02"
            pane.request("status")
            compare(pane.selected.name, "Teclado")
            pane.request("pair")
            verify(pane.selected.paired)
            pane.request("trust")
            verify(pane.selected.trusted)
            pane.request("alias", {alias:"Teclado del estudio"})
            compare(pane.selected.alias, "Teclado del estudio")
            pane.request("block")
            verify(!pane.selected.blocked)
            verify(!!pane.error)
            pane.confirmation = "block"
            click("connectivityConfirm")
            verify(pane.selected.blocked)
            verify(!pane.selected.connected)
            pane.request("unblock")
            verify(!pane.selected.blocked)
            pane.confirmation = "forget"
            click("connectivityConfirm")
            compare(pane.entries.length, 1)
            compare(pane.selected, null)
        }

        function test_4_capture() {
            pane.section = "network"
            pane.request("status")
            pane.notice = ""
            pane.request("connect", {id:"vpn"})
            pane.notice = ""
            wait(40)
            compare(pane.groups[2].profiles.length, 1)
            const images = grabImage(surface)
            compare(images.width, surface.width)
            images.save("settings-connectivity.png")
        }
    }
}
