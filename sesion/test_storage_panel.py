from copy import deepcopy
import json
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import pickers
import storage_panel


INVENTORY = {
    "disks": [
        {"name": "nvme0n1", "path": "/dev/nvme0n1", "partitions": [
            {"name": "nvme0n1p7", "path": "/dev/nvme0n1p7", "mounts": ["/"], "fstype": "btrfs"},
            {"name": "nvme0n1p4", "path": "/dev/nvme0n1p4", "mounts": [], "fstype": "vfat"}]},
        {"name": "sda", "path": "/dev/sda", "removable": True, "partitions": [
            {"name": "sda1", "path": "/dev/sda1", "mounts": [], "fstype": "exfat"},
            {"name": "sda2", "path": "/dev/sda2", "mounts": ["/run/media/demo/USB"], "fstype": "vfat"}]},
    ],
    "filesystems": [], "summary": {"disks": 2, "partitions": 4, "mounted": 2, "filesystems": 1}
}


class StoragePanelTest(unittest.TestCase):
    def setUp(self):
        self.calls = []
        self.env = {"PATH": "/usr/bin", "MNTG_TEST": "1"}
        self.inventory = deepcopy(INVENTORY)

    def runner(self, argv, env):
        self.calls.append(argv)
        return SimpleNamespace(returncode=0, stdout="", stderr="")

    def handle(self, request, env=None, runner=None, which=None):
        device = request.get("device", "")
        if device:
            request = {"id": device, "disk_id": "/dev/sda" if device.startswith("/dev/sda") else "/dev/nvme0n1",
                       "confirm": True, **request}
        return storage_panel.handle(request, self.env if env is None else env,
                                    runner=runner or self.runner, inventory_fn=lambda _env: self.inventory,
                                    which=which or (lambda name, path=None: "/usr/bin/udisksctl"))

    def test_status_and_mount_unmount_eject(self):
        status = self.handle({"action": "status"})
        self.assertTrue(status["available"])
        self.assertEqual(status["inventory"]["summary"]["partitions"], 4)
        mounted = self.handle({"action": "mount", "device": "/dev/nvme0n1p4"})
        self.assertEqual(mounted, {"ok": True, "action": "mount", "device": "/dev/nvme0n1p4", "already": False})
        self.assertEqual(self.calls[-1], ["/usr/bin/udisksctl", "mount", "-b", "/dev/nvme0n1p4",
                                          "--no-user-interaction"])
        already = self.handle({"action": "mount", "device": "/dev/nvme0n1p7"})
        self.assertTrue(already["already"])
        unmounted = self.handle({"action": "unmount", "device": "/dev/sda2"})
        self.assertTrue(unmounted["ok"])
        self.assertEqual(self.calls[-1][1:3], ["unmount", "-b"])
        self.inventory["disks"][1]["partitions"][1]["mounts"] = []
        ejected = self.handle({"action": "eject", "device": "/dev/sda"})
        self.assertTrue(ejected["ok"])
        self.assertEqual(self.calls[-1][1:3], ["power-off", "-b"])

    def test_safety_validation_and_mounted_eject_refusal(self):
        with self.assertRaisesRegex(ValueError, "completa"):
            self.handle({"action": "eject", "device": "/dev/sda1"})
        with self.assertRaisesRegex(ValueError, "montados"):
            self.handle({"action": "eject", "device": "/dev/sda"})
        self.inventory["disks"][0]["partitions"][0]["mounts"] = []
        with self.assertRaisesRegex(ValueError, "no se puede expulsar"):
            self.handle({"action": "eject", "device": "/dev/nvme0n1"})
        with self.assertRaisesRegex(ValueError, "no está montado"):
            self.handle({"action": "unmount", "device": "/dev/sda1"})
        with self.assertRaisesRegex(ValueError, "no existe"):
            self.handle({"action": "mount", "device": "/dev/sdz1"})
        for device in ("sda1", "/dev/../etc/passwd", "/tmp/sda", "/dev/a b"):
            with self.assertRaises(ValueError, msg=device):
                self.handle({"action": "mount", "device": device})
        with self.assertRaisesRegex(ValueError, "inválida"):
            self.handle({"action": "format", "device": "/dev/sda"})
        with self.assertRaisesRegex(ValueError, "Solo en la sesión"):
            storage_panel.handle({"action": "mount", "device": "/dev/sda1"},
                                 {"PATH": "/usr/bin", "MNTG_TEST": "1"}, inventory_fn=lambda _env: INVENTORY,
                                 which=lambda name, path=None: "/usr/bin/udisksctl")
        with self.assertRaisesRegex(ValueError, "udisksctl"):
            self.handle({"action": "mount", "device": "/dev/sda1"}, which=lambda name, path=None: None)

    def test_runner_failure_and_pickers_route(self):
        def fail(_argv, _env):
            raise OSError("fallo")
        with self.assertRaisesRegex(ValueError, "No se pudo"):
            self.handle({"action": "mount", "device": "/dev/sda1"}, runner=fail)
        with patch("storage_panel.storage.inventory", return_value=self.inventory), \
                patch("storage_panel._tool", return_value="/usr/bin/udisksctl"):
            response = pickers.respond(json.dumps({"kind": "storage", "action": "status"}), env=self.env)
        self.assertTrue(response["ok"])
        self.assertTrue(response["data"]["available"])
        self.assertIsNone(response["data"]["monitor"])

    def test_confirmation_identity_and_protected_mount(self):
        with self.assertRaisesRegex(ValueError, "Confirma"):
            self.handle({"action": "mount", "device": "/dev/sda1", "confirm": False})
        with self.assertRaisesRegex(ValueError, "dispositivo cambió"):
            self.handle({"action": "mount", "device": "/dev/sda1", "id": "old"})
        self.inventory["disks"][1]["sequence"] = 2
        with self.assertRaisesRegex(ValueError, "dispositivo cambió"):
            self.handle({"action": "mount", "device": "/dev/sda1", "sequence": 1})
        with self.assertRaisesRegex(ValueError, "protegido"):
            self.handle({"action": "unmount", "device": "/dev/nvme0n1p7"})
        self.assertEqual(self.calls, [])
        status = self.handle({"action": "status"})
        main, usb = status["inventory"]["disks"]
        self.assertFalse(main["can_eject"])
        self.assertFalse(main["partitions"][0]["can_unmount"])
        self.assertTrue(usb["partitions"][0]["can_mount"])
        self.assertTrue(usb["partitions"][1]["can_unmount"])
        self.assertFalse(usb["can_eject"])


if __name__ == "__main__":
    unittest.main()
