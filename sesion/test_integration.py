from pathlib import Path
from types import SimpleNamespace
import tempfile
import unittest
from unittest.mock import patch

import supervisor as s


class Features(unittest.TestCase):
    def setUp(self):
        tmp = self.enterContext(tempfile.TemporaryDirectory())
        self.base = Path(tmp)
        self.env = s.environment(self.base)
        self.args = SimpleNamespace(energy=False, no_shell=False, record_dir=None)

    def test_defaults(self):
        s.features(self.env, self.args)
        self.assertTrue((Path(self.env["MNTG_SHELL"]) / "shell.qml").is_file())
        self.assertIn("MNTG_RECORDER", self.env)
        self.assertTrue(Path(self.env["MNTG_RECORDER"]).is_file())
        record_dir = Path(self.env["MNTG_RECORD_DIR"])
        self.assertTrue(record_dir.is_dir())
        self.assertTrue(record_dir.is_relative_to(self.base))
        self.assertNotIn("MNTG_POWER", self.env)

    def test_no_invisible_recording(self):
        self.args.no_shell = True
        self.args.record_dir = self.base
        with self.assertRaises(RuntimeError):
            s.features(self.env, self.args)

    def test_missing_locker(self):
        self.args.energy = True
        with patch.object(s.energy, "optional", return_value=[]), self.assertRaises(RuntimeError):
            s.features(self.env, self.args)
        self.assertNotIn("MNTG_POWER", self.env)

    def test_all_lua_bindings(self):
        self.args.energy = True
        self.args.record_dir = self.base
        with patch.object(s.energy, "optional", return_value=[["test"]]):
            s.features(self.env, self.args)
        s.stage(self.env, s.CONFIG, None)
        s.verify(self.env)
