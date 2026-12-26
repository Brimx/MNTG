import argparse
from importlib.machinery import SourceFileLoader
import importlib.util
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


def load_cli():
    loader = SourceFileLoader("mntg_cli", str(Path(__file__).resolve().parent.parent / "bin/mntg"))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    with patch("sys.dont_write_bytecode", True):
        loader.exec_module(module)
    return module


class RollbackTest(unittest.TestCase):
    def test_restoring_config_backs_up_the_current_one_first(self):
        cli = load_cli()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            env = {"XDG_CONFIG_HOME": str(root / "config"), "MNTG_INSTALL_ROOT": str(root / "share")}
            config = root / "config/mntg"
            (config / "backups/pre-2").mkdir(parents=True)
            (config / "backups/pre-2/launcher.json").write_text("antes")
            (config / "launcher.json").write_text("actual")
            (config / "install.json").write_text(json.dumps({"version": "2", "previous": "1"}))
            for version in ("1", "2"):
                (root / "share/versions" / version).mkdir(parents=True)
            with patch.dict(os.environ, env), patch("builtins.print"):
                cli.rollback(argparse.Namespace(restore_config=True))
            self.assertEqual((config / "launcher.json").read_text(), "antes")
            saved = list((config / "backups").glob("pre-rollback-1-*/launcher.json"))
            self.assertEqual([item.read_text() for item in saved], ["actual"])

    def test_forced_reinstall_keeps_the_rollback_target(self):
        cli = load_cli()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            env = {"XDG_CONFIG_HOME": str(root / "config"), "MNTG_INSTALL_ROOT": str(root / "share")}
            config = root / "config/mntg"
            config.mkdir(parents=True)
            (config / "install.json").write_text(json.dumps({"version": "3", "previous": "2"}))
            args = argparse.Namespace(source=tmp, force=True, sddm=False, install_deps=False)
            with patch.dict(os.environ, env), patch("builtins.print"), \
                    patch.object(cli, "version_of", return_value="3"), \
                    patch.object(cli, "install_version", side_effect=lambda *a, **k: ("3", k["previous"])):
                self.assertEqual(cli.update(args), 0)
            saved = json.loads((config / "install.json").read_text())
            self.assertEqual((saved["version"], saved["previous"]), ("3", "2"))

    def test_unchanged_sddm_entry_is_not_rewritten(self):
        cli = load_cli()
        with tempfile.TemporaryDirectory() as tmp, patch("builtins.print"), \
                patch.object(cli, "sddm_path", return_value=Path(tmp)):
            target = cli.install_sddm()
            target.chmod(0o444)
            Path(tmp).chmod(0o555)
            try:
                with patch.object(cli.subprocess, "run") as sudo:
                    self.assertEqual(cli.install_sddm(), target)
                sudo.assert_not_called()
            finally:
                Path(tmp).chmod(0o755)


if __name__ == "__main__":
    unittest.main()
