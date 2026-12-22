import tempfile
import unittest
from pathlib import Path

from PIL import Image

import appearance
import appearance_panel


class Editor(unittest.TestCase):
    def setUp(self):
        tmp = self.enterContext(tempfile.TemporaryDirectory())
        self.env = {"HOME": tmp, "MNTG_WALLPAPERS": str(Path(tmp) / "Imágenes")}
        self.path = Path(self.env["MNTG_WALLPAPERS"]) / "Duna #2.jpg"
        self.path.parent.mkdir()
        Image.new("RGB", (40, 30), "#dc8e61").save(self.path)
        self.reloads = []

    def call(self, action, **values):
        return appearance_panel.handle(dict(action=action, **values), self.env, self.reloads.append)

    def test_lazy_gallery_and_palette_cache(self):
        from hashlib import sha256
        from unittest.mock import patch
        import wallpapers

        row, = self.call("catalog")["items"]
        self.assertEqual(row["thumbnail"], row["url"])
        args = dict(path=row["path"], mode="Tinta")
        first = self.call("preview", **args)
        self.assertEqual(first["source_hash"], sha256(self.path.read_bytes()).hexdigest())
        with patch.object(wallpapers, "_read_image", side_effect=AssertionError("decoded twice")):
            cached, = self.call("catalog")["items"]
            self.assertNotEqual(cached["thumbnail"], row["url"])
            self.assertEqual(first, self.call("preview", **args))
        self.path.unlink()
        self.path.symlink_to(Path(self.env["HOME"]) / "missing")
        with self.assertRaises(ValueError):
            self.call("preview", **args)

    def test_variants(self):
        default = self.call("status")
        self.assertTrue(default.get("default"))
        self.assertEqual(default["path"], str(self.path))
        items = self.call("variants")["items"]
        self.assertEqual([row["mode"] for row in items], list(appearance.MODES))
        args = dict(path=str(self.path), mode="Tinta")
        digest = self.call("preview", **args)["source_hash"]
        saved = self.call("apply", **args, hash=digest, revision=0)
        items = self.call("variants")["items"]
        self.assertEqual([row["mode"] for row in items], list(appearance.MODES))
        for row in items:
            preview = self.call("preview", path=row["path"], mode=row["mode"], overrides=row["overrides"])
            self.assertEqual(preview["tokens"], row["tokens"])
            self.assertEqual(row["source_hash"], digest)
        self.assertEqual(self.call("status"), saved)

    def test_roundtrip(self):
        self.assertEqual(self.call("status")["revision"], 0)
        entry, = self.call("catalog")["items"]
        args = dict(path=entry["path"], mode="Grabado", overrides={"surfaceContainer": "000000"})
        preview = self.call("preview", **args)
        self.assertFalse(appearance.manifest_path(self.env).exists())
        self.assertFalse(appearance.generated_path(self.env).exists())
        self.assertFalse(self.reloads)
        args.update(hash=preview["source_hash"], revision=0)
        saved = self.call("apply", **args)
        self.assertEqual(saved["url"], self.path.as_uri())
        self.assertEqual(saved["tokens"], preview["tokens"])
        self.assertEqual(saved, self.call("status"))
        self.assertEqual(saved["tokens"]["surface"], "000000")
        with self.assertRaises(ValueError):
            self.call("apply", **args)
        self.assertEqual(self.call("rollback", revision=1)["url"], self.path.as_uri())
        self.assertEqual(self.call("rollback", revision=2)["overrides"], args["overrides"])
        self.assertEqual(self.reloads, [["/usr/bin/hyprctl", "reload"]] * 3)

    def test_fixed_and_missing_previous(self):
        self.assertEqual(appearance.derive_theme("aa9911", "Fijo"), appearance.derive_theme("884400", "Fijo"))
        args = dict(path=str(self.path), mode="Fijo")
        draft = self.call("preview", **args)
        self.call("apply", **args, revision=0, hash=draft["source_hash"])
        other = self.path.with_name("dos.png")
        Image.new("RGB", (20, 30), "blue").save(other)
        args["path"] = str(other)
        draft = self.call("preview", **args)
        self.call("apply", **args, revision=1, hash=draft["source_hash"])
        self.path.unlink()
        with self.assertRaises(ValueError):
            self.call("rollback", revision=2)
        self.assertEqual(self.call("status")["url"], other.as_uri())
        self.assertEqual(len(self.reloads), 2)

    def test_reject_invalid(self):
        request = dict(path=str(self.path), mode="Tinta", revision=0)
        with self.assertRaises(ValueError):
            self.call("apply", **request)
        with self.assertRaises(ValueError):
            self.call("preview", **request, overrides={"primary": "131313"})
        preview = self.call("preview", **request)
        Image.new("RGB", (60, 40), "#328aaa").save(self.path)
        with self.assertRaises(ValueError):
            self.call("apply", **request, hash=preview["source_hash"])
        self.assertFalse(self.reloads)
        self.assertFalse(appearance.manifest_path(self.env).exists())
