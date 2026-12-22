import unittest
from types import SimpleNamespace

import connectivity


class FakeSystem:
    def __init__(self):
        self.calls = []
        self.connections = [
            ("Familia Montenegro", "uuid-1", "802-11-wireless", "wlan0", "yes"),
            ("Casa", "uuid-2", "802-11-wireless", "", "yes"),
            ("lo", "uuid-3", "loopback", "lo", "yes"),
        ]
        self.devices = [
            ("41:42:F4:CE:09:A2", "AirPods Pro"),
            ("D1:10:38:40:02:1F", "Mouse"),
        ]

    def __call__(self, argv, input_data=None, env=None):
        self.calls.append((list(argv), input_data))
        cmd = " ".join(argv)
        if argv[:3] == [connectivity.NMCLI, "radio", "wifi"] and len(argv) == 3:
            return SimpleNamespace(stdout="enabled\n")
        if argv[:4] == [connectivity.NMCLI, "-t", "-f", "NAME,UUID,TYPE,DEVICE,AUTOCONNECT"]:
            return SimpleNamespace(stdout="\n".join(
                ":".join(fields) for fields in self.connections) + "\n")
        if "device wifi list" in cmd:
            return SimpleNamespace(stdout=(
                "*:Familia Montenegro:WPA2:72:5500 MHz:sí\n"
                " :MELISA:WPA2:24:2412 MHz:no\n"
                " ::WPA2:50:2412 MHz:no\n"
                " :Casa:--:100:2412 MHz:no\n"
            ))
        if "device status" in cmd:
            return SimpleNamespace(stdout=(
                "wlan0:wifi:connected:Familia Montenegro\n"
                "lo:loopback:connected (externally):lo\n"))
        if argv[:3] == [connectivity.BLUETOOTHCTL, "devices", "Paired"]:
            return SimpleNamespace(stdout="Device 41:42:F4:CE:09:A2 AirPods Pro\n")
        if argv[:2] == [connectivity.BLUETOOTHCTL, "devices"]:
            return SimpleNamespace(stdout="\n".join(
                f"Device {mac} {name}" for mac, name in self.devices) + "\n")
        if argv[:2] == [connectivity.BLUETOOTHCTL, "info"]:
            mac = argv[2]
            if mac == "41:42:F4:CE:09:A2":
                return SimpleNamespace(stdout=(
                    "Device 41:42:F4:CE:09:A2 (public)\n"
                    "\tName: AirPods Pro\n\tAlias: AirPods Pro\n\tIcon: audio-headset\n"
                    "\tPaired: yes\n\tBonded: yes\n\tTrusted: yes\n\tBlocked: no\n"
                    "\tConnected: yes\n"
                    "\tUUID: Audio Sink                (0000110b-0000-1000-8000-00805f9b34fb)\n"))
            return SimpleNamespace(stdout=(
                "Device D1:10:38:40:02:1F (public)\n"
                "\tName: Mouse\n\tIcon: input-mouse\n\tPaired: no\n\tConnected: yes\n"))
        if argv[:2] == [connectivity.BLUETOOTHCTL, "show"]:
            return SimpleNamespace(stdout=(
                "Controller 68:C6:AC:B9:3E:B6 (public)\n"
                "\tName: AsusS14\n\tPowered: yes\n\tDiscovering: no\n"
                "\tDiscoverable: yes\n\tPairable: no\n"))
        return SimpleNamespace(stdout="")


class ConectividadTest(unittest.TestCase):
    def setUp(self):
        self.system = FakeSystem()

    def test_wifi_networks_saved_and_icons(self):
        networks = connectivity.wifi_networks(self.system)
        self.assertEqual([item["ssid"] for item in networks],
                         ["Familia Montenegro", "Casa", "MELISA"])
        active = networks[0]
        self.assertTrue(active["active"])
        self.assertTrue(active["known"])
        self.assertEqual(active["icon"], "wifi-3")
        self.assertEqual(active["signal"], 72)
        self.assertFalse(networks[1]["secured"])
        self.assertEqual(networks[1]["icon"], "wifi-4")
        self.assertFalse(networks[2]["known"])
        saved = connectivity.saved_connections(self.system)
        self.assertEqual([item["name"] for item in saved if item["wireless"]],
                         ["Familia Montenegro", "Casa"])
        self.assertTrue(saved[0]["active"])
        self.assertFalse(saved[1]["active"])
        self.assertTrue(connectivity.wifi_enabled(self.system))
        connectivity.wifi_switch(False, self.system)
        self.assertEqual(self.system.calls[-1][0], [connectivity.NMCLI, "radio", "wifi", "off"])
        self.assertEqual(connectivity.wifi_icon(90, True), "wifi-4")
        self.assertEqual(connectivity.wifi_icon(0), "wifi-0")

    def test_wifi_connect_rejects_password_in_argv_and_edit_validates(self):
        with self.assertRaisesRegex(ValueError, "D-Bus"):
            connectivity.wifi_connect("Casa", "secreto", self.system)
        connectivity.wifi_connect("Casa", runner=self.system)
        self.assertEqual(self.system.calls[-1][0],
                         [connectivity.NMCLI, "connection", "up", "id", "Casa"])
        result = connectivity.edit_connection("Familia Montenegro", {
            "autoconnect": False,
            "ipv4_method": "manual",
            "ipv4_addresses": ["192.168.1.20/24"],
            "ipv4_gateway": "192.168.1.1",
            "ipv4_dns": ["1.1.1.1", "8.8.8.8"],
        }, self.system)
        self.assertEqual(result["uuid"], "uuid-1")
        argv = self.system.calls[-1][0]
        self.assertEqual(argv[:4], [connectivity.NMCLI, "connection", "modify", "uuid-1"])
        self.assertIn("connection.autoconnect", argv)
        self.assertIn("no", argv)
        self.assertIn("192.168.1.20/24", argv)
        with self.assertRaisesRegex(ValueError, "secretos"):
            connectivity.edit_connection("Casa", {"wifi-sec.psk": "x"}, self.system)
        with self.assertRaisesRegex(ValueError, "no permitido"):
            connectivity.edit_connection("Casa", {"foo": "bar"}, self.system)
        with self.assertRaisesRegex(ValueError, "IPv4"):
            connectivity.edit_connection("Casa", {"ipv4_gateway": "999.1.1.1"}, self.system)
        with self.assertRaisesRegex(ValueError, "no encontrada"):
            connectivity.edit_connection("No existe", {"autoconnect": True}, self.system)
        connectivity.delete_connection("Casa", self.system)
        self.assertEqual(self.system.calls[-1][0],
                         [connectivity.NMCLI, "connection", "delete", "uuid-2"])

    def test_bluetooth_devices_icons_and_multipoint(self):
        snapshot = connectivity.bluetooth_snapshot(self.system)
        self.assertEqual(snapshot["adapter"]["name"], "AsusS14")
        self.assertTrue(snapshot["adapter"]["powered"])
        self.assertEqual(len(snapshot["devices"]), 2)
        by_mac = {item["mac"]: item for item in snapshot["devices"]}
        airpods = by_mac["41:42:F4:CE:09:A2"]
        self.assertTrue(airpods["paired"])
        self.assertTrue(airpods["connected"])
        self.assertEqual(airpods["icon"], "headphones")
        self.assertEqual(by_mac["D1:10:38:40:02:1F"]["icon"], "mouse")
        self.assertTrue(snapshot["multipoint"])
        self.assertEqual(len(snapshot["connected"]), 2)
        self.assertEqual(len(snapshot["paired"]), 1)
        icons = {
            "audio-headphones": "headphones",
            "audio-speaker": "speaker",
            "phone": "smartphone",
            "input-mouse": "mouse",
            "input-keyboard": "keyboard",
            "computer": "bluetooth",
        }
        for raw, expected in icons.items():
            self.assertEqual(connectivity.bluetooth_icon(raw), expected)
        self.assertEqual(connectivity.bluetooth_icon("", (), "AirPods de Juan"), "headphones")
        self.assertEqual(connectivity.bluetooth_icon("", ("0000110b-0000-1000-8000-00805f9b34fb",)), "speaker")

    def test_bluetooth_commands_and_validation(self):
        connectivity.bluetooth_power(True, self.system)
        connectivity.bluetooth_scan(8, self.system)
        connectivity.bluetooth_connect("41:42:F4:CE:09:A2", self.system)
        connectivity.bluetooth_disconnect("41:42:f4:ce:09:a2", self.system)
        connectivity.bluetooth_pair("41:42:F4:CE:09:A2", self.system)
        connectivity.bluetooth_trust("41:42:F4:CE:09:A2", False, self.system)
        connectivity.bluetooth_block("41:42:F4:CE:09:A2", True, self.system)
        connectivity.bluetooth_forget("41:42:F4:CE:09:A2", self.system)
        connectivity.bluetooth_alias("AsusS14", self.system)
        cmds = [call[0] for call in self.system.calls]
        self.assertIn([connectivity.BLUETOOTHCTL, "power", "on"], cmds)
        self.assertIn([connectivity.BLUETOOTHCTL, "pairable", "on"], cmds)
        self.assertIn([connectivity.BLUETOOTHCTL, "--agent", "NoInputNoOutput",
                       "pair", "41:42:F4:CE:09:A2"], cmds)
        self.assertIn([connectivity.BLUETOOTHCTL, "--timeout", "8", "scan", "on"], cmds)
        self.assertIn([connectivity.BLUETOOTHCTL, "connect", "41:42:F4:CE:09:A2"], cmds)
        self.assertIn([connectivity.BLUETOOTHCTL, "untrust", "41:42:F4:CE:09:A2"], cmds)
        self.assertIn([connectivity.BLUETOOTHCTL, "block", "41:42:F4:CE:09:A2"], cmds)
        self.assertIn([connectivity.BLUETOOTHCTL, "remove", "41:42:F4:CE:09:A2"], cmds)
        for invalid in ("no", "", "41:42:F4", "41:42:F4:CE:09:ZZ"):
            with self.assertRaises(ValueError):
                connectivity.bluetooth_connect(invalid, self.system)
        with self.assertRaises(ValueError):
            connectivity.bluetooth_scan(0, self.system)
        with self.assertRaises(ValueError):
            connectivity.bluetooth_alias("--help", self.system)

    def test_advanced_profiles_use_uuid_and_hide_secrets(self):
        self.system.connections.append(("VPN", "vpn-id", "wireguard", "--", "no"))
        profile = connectivity.handle({"section": "network", "action": "status"},
                                      runner=self.system)["state"]["profiles"][-1]
        self.assertEqual(profile["type"], "wireguard")
        self.assertFalse(profile["active"])
        self.assertEqual(connectivity.connection_details("vpn-id", self.system), {})
        self.assertNotIn("--show-secrets", self.system.calls[-1][0])
        self.assertTrue(connectivity.handle({"section": "network", "action": "connect", "id": "vpn-id"},
                                            runner=self.system)["ok"])
        self.assertEqual(self.system.calls[-1][0][-3:], ["up", "uuid", "vpn-id"])

    def test_advanced_mutations_require_confirmation(self):
        for request in (
            {"section": "network", "action": "forget", "id": "uuid-1"},
            {"section": "bluetooth", "action": "block", "id": "41:42:F4:CE:09:A2"},
            {"section": "bluetooth", "action": "forget", "id": "41:42:F4:CE:09:A2",
             "confirm": "yes"},
        ):
            self.assertFalse(connectivity.handle(request, runner=self.system)["ok"])
        self.assertEqual(self.system.calls, [])
        self.assertTrue(connectivity.handle({
            "section": "network", "action": "save", "id": "uuid-1",
            "changes": {"ipv4_gateway": ""},
        }, runner=self.system)["ok"])
        self.assertEqual(self.system.calls[-1][0][-2:], ["ipv4.gateway", ""])

    def test_advanced_bluetooth_alias_targets_device_only(self):
        mac = "41:42:F4:CE:09:A2"
        path = "/org/bluez/hci0/dev_41_42_F4_CE_09_A2"

        def runner(argv):
            self.system.calls.append(argv)
            return SimpleNamespace(stdout=path + "\n")

        result = connectivity.handle({"section": "bluetooth", "action": "alias",
                                      "id": mac, "alias": "Mis auriculares"}, runner=runner)
        self.assertTrue(result["ok"])
        self.assertEqual(self.system.calls[-1][-5:],
                         [path, "org.bluez.Device1", "Alias", "s", "Mis auriculares"])

    def test_status_combines_read_only_state(self):
        data = connectivity.status(self.system)
        self.assertEqual(data["wifi"]["enabled"], True)
        self.assertEqual(len(data["wifi"]["saved"]), 2)
        self.assertEqual(data["devices"][0]["device"], "wlan0")
        self.assertTrue(data["bluetooth"]["multipoint"])


if __name__ == "__main__":
    unittest.main()
