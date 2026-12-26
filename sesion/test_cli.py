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


if __name__ == "__main__":
    unittest.main()
