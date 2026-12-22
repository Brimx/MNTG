import json
import unittest
from types import SimpleNamespace
from unittest.mock import Mock

import storage


class FakeStat:
    def __init__(self, total_blocks=1000, free_blocks=400, avail_blocks=350, frsize=4096):
        self.f_blocks = total_blocks
        self.f_bfree = free_blocks
        self.f_bavail = avail_blocks
        self.f_frsize = frsize


class AlmacenamientoTest(unittest.TestCase):
    def setUp(self):
        self.document = {
            "blockdevices": [
                {"name": "nvme0n1", "path": "/dev/nvme0n1", "type": "disk", "size": 512_000_000,
                 "model": "NVMe", "serial": "S1", "rota": False, "children": [
                     {"name": "nvme0n1p7", "path": "/dev/nvme0n1p7", "type": "part", "size": 206_000_000,
                      "fstype": "btrfs", "label": "Cachy", "uuid": "UUID-ROOT",
                      "mountpoints": ["/", "/home", "/var/log"]},
                     {"name": "nvme0n1p4", "path": "/dev/nvme0n1p4", "type": "part", "size": 4_000_000,
                      "fstype": "vfat", "label": "BOOT", "uuid": "UUID-BOOT", "mountpoints": ["/boot"]},
                     {"name": "nvme0n1p3", "path": "/dev/nvme0n1p3", "type": "part", "size": 300_000_000,
                      "fstype": "ntfs", "label": "Windows", "uuid": "UUID-WIN", "mountpoints": []},
                 ]},
                {"name": "sda", "path": "/dev/sda", "type": "disk", "size": 64_000_000,
                 "model": "USB", "serial": "", "rota": True, "children": [
                     {"name": "sda1", "path": "/dev/sda1", "type": "part", "size": 63_000_000,
                      "fstype": "exfat", "label": "Ventoy", "uuid": "UUID-USB", "mountpoints": []},
                 ]},
            ]
        }
        self.run = Mock(return_value=SimpleNamespace(stdout=json.dumps(self.document)))
        self.stat_calls = []

        def statvfs(path):
            self.stat_calls.append(path)
            if path == "/boot":
                return FakeStat(1000, 800, 800)
            if path == "/":
                return FakeStat(1000, 400, 350)
            raise OSError("no montado")

        self.statvfs = statvfs

    def test_inventory_groups_shared_btrfs_and_does_not_mount(self):
        result = storage.inventory(run=self.run, statvfs=self.statvfs)
        self.run.assert_called_once()
        argv = self.run.call_args.args[0]
        self.assertEqual(argv[0], "/usr/bin/lsblk")
        self.assertIn("-J", argv)
        self.assertEqual([disk["name"] for disk in result["disks"]], ["nvme0n1", "sda"])
        self.assertEqual(result["summary"]["disks"], 2)
        self.assertEqual(result["summary"]["partitions"], 4)
        self.assertEqual(result["summary"]["mounted"], 2)
        self.assertEqual(len(result["filesystems"]), 2)
        root = next(item for item in result["filesystems"] if item["id"] == "UUID-ROOT")
        self.assertEqual([mount["path"] for mount in root["mounts"]], ["/", "/home", "/var/log"])
        self.assertEqual(root["usage"]["total_bytes"], 1000 * 4096)
        self.assertEqual(root["usage"]["percent"], 60.0)
        self.assertEqual(root["usage"]["available_bytes"], 350 * 4096)
        # No intenta montar puntos no montados ni falla si statvfs falla en uno.
        self.assertNotIn("/mnt/win", self.stat_calls)
        win = result["disks"][0]["partitions"][2]
        self.assertIsNone(win["usage"])
        self.assertEqual(win["mounts"], [])
        self.assertTrue(result["disks"][1]["rotational"])

    def test_only_reads_selected_volume_and_keeps_all_mounts(self):
        result = storage.inventory(usage_for="/dev/nvme0n1p4", run=self.run, statvfs=self.statvfs)
        self.assertEqual(self.stat_calls, ["/boot"])
        root, boot, _ = result["disks"][0]["partitions"]
        self.assertIsNone(root["usage"])
        self.assertEqual(root["mounts"], ["/", "/home", "/var/log"])
        self.assertIsNotNone(boot["usage"])

    def test_whole_disk_filesystem_and_swap(self):
        document = {"blockdevices": [
            {"name": "sda", "type": "disk", "tran": "usb", "fstype": "ext4", "mountpoints": ["/media/demo"]},
            {"name": "sdb", "type": "disk", "rm": True, "children": [
                {"name": "sdb1", "type": "part", "fstype": "swap", "mountpoints": ["[SWAP]"]}
            ]},
        ]}
        run = Mock(return_value=SimpleNamespace(stdout=json.dumps(document)))
        direct, swap = storage.inventory(run=run, statvfs=self.statvfs)["disks"]
        self.assertTrue(direct["removable"])
        self.assertEqual(direct["partitions"][0]["path"], "/dev/sda")
        self.assertTrue(swap["active_swap"])
        self.assertEqual(swap["partitions"], [])

    def test_invalid_json_and_empty_result(self):
        bad = Mock(return_value=SimpleNamespace(stdout="no json"))
        with self.assertRaises(ValueError):
            storage.inventory(run=bad, statvfs=self.statvfs)
        empty = Mock(return_value=SimpleNamespace(stdout='{"blockdevices": []}'))
        result = storage.inventory(run=empty, statvfs=self.statvfs)
        self.assertEqual(result, {"disks": [], "filesystems": [],
                                  "summary": {"disks": 0, "partitions": 0,
                                              "mounted": 0, "filesystems": 0}})

    def test_mountpoints_string_and_mountpoint_fallback(self):
        self.document = {"blockdevices": [
            {"name": "sda", "path": "/dev/sda", "type": "disk", "size": 1000, "children": [
                {"name": "sda1", "path": "/dev/sda1", "type": "part", "size": 1000,
                 "fstype": "ext4", "uuid": "U", "mountpoint": "/data"},
            ]}]}
        run = Mock(return_value=SimpleNamespace(stdout=json.dumps(self.document)))
        result = storage.inventory(run=run, statvfs=lambda _path: FakeStat())
        self.assertEqual(result["filesystems"][0]["mounts"][0]["path"], "/data")


if __name__ == "__main__":
    unittest.main()
