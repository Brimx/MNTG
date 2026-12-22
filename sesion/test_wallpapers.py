import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from urllib.parse import unquote, urlsplit

import wallpapers


class WallpapersTest(unittest.TestCase):
    def setUp(self):
        try:
            from PIL import Image
        except ImportError:
            self.skipTest("Pillow no disponible")
        self.Image = Image
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.home = Path(directory.name)
        self.root = self.home / "Fondos"
        self.root.mkdir()
        self.cache = self.home / "cache"
        self.env = {"HOME": str(self.home), "MNTG_WALLPAPERS": str(self.root),
                    "XDG_CACHE_HOME": str(self.cache)}

    def image(self, path, size=(480, 240), color="red", **kwargs):
        path.parent.mkdir(parents=True, exist_ok=True)
        with self.Image.new("RGB", size, color) as image:
            image.save(path, **kwargs)
        return path

    def test_catalog_caches_exif_oriented_thumbnail_and_encodes_uris(self):
        exif = self.Image.Exif()
        exif[274] = 6
        original = self.image(self.root / "Montañas" / "Sol #1.JPG", (200, 500), exif=exif)
        damaged = self.root / "roto.png"
        damaged.write_bytes(b"imagen corrupta")
        (self.root / "notas.txt").write_text("texto")

        rows = wallpapers.catalog(self.env)
        self.assertEqual(len(rows), 1)
        row = rows[0]
        self.assertEqual(row["path"], str(original))
        self.assertEqual(row["name"], "Sol #1")
        self.assertEqual(row["url"], original.as_uri())
        self.assertIn("%231.JPG", row["url"])
        thumbnail = Path(unquote(urlsplit(row["thumbnail"]).path))
        self.assertEqual(thumbnail.parent, self.cache / "mntg" / "wallpapers")
        with self.Image.open(thumbnail) as image:
            self.assertEqual(image.size, (320, 128))
        with patch.object(wallpapers, "_read_image", wraps=wallpapers._read_image) as read_image:
            self.assertEqual(wallpapers.catalog(self.env), rows)
        self.assertEqual([call.args[0] for call in read_image.call_args_list], [damaged])

    def test_cache_invalidates_on_mtime_and_size_independently(self):
        original = self.image(self.root / "fondo.png")
        first = wallpapers.catalog(self.env)[0]["thumbnail"]
        old = original.stat()
        os.utime(original, ns=(old.st_atime_ns, old.st_mtime_ns + 1_000_000))
        second = wallpapers.catalog(self.env)[0]["thumbnail"]
        self.assertNotEqual(first, second)

        touched = original.stat()
        with original.open("ab") as source:
            source.write(b"\0")
        os.utime(original, ns=(touched.st_atime_ns, touched.st_mtime_ns))
        third = wallpapers.catalog(self.env)[0]["thumbnail"]
        self.assertNotEqual(second, third)

    def test_validate_and_catalog_skip_links_escapes_and_nonstatic_formats(self):
        inside = self.image(self.root / "legítimo.png")
        outside = self.image(self.home / "fuera" / "externo.png")
        file_link = self.root / "enlace.png"
        file_link.symlink_to(inside)
        dir_link = self.root / "enlace-dir"
        dir_link.symlink_to(outside.parent, target_is_directory=True)
        wrong_format = self.image(self.root / "formato.png", format="JPEG")
        damaged = self.root / "roto.jpg"
        damaged.write_bytes(b"\xff\xd8\xff\xe0")
        animated = self.root / "animado.gif"
        with self.Image.new("RGB", (10, 10), "red") as red, self.Image.new("RGB", (10, 10), "blue") as blue:
            red.save(animated, save_all=True, append_images=[blue])
        self.assertEqual(wallpapers.validate_path(str(inside), self.env), inside)
        for path in (outside, file_link, dir_link / outside.name, "legítimo.png",
                     self.root / ".." / self.root.name / inside.name,
                     self.root / "ausente.png", wrong_format, damaged, animated):
            with self.subTest(path=path), self.assertRaises(ValueError):
                wallpapers.validate_path(path, self.env)
        self.assertFalse(self.cache.exists())
        self.assertEqual([row["path"] for row in wallpapers.catalog(self.env)], [str(inside)])
        linked_root = {**self.env, "MNTG_WALLPAPERS": str(dir_link)}
        self.assertEqual(wallpapers.catalog(linked_root), [])
        with self.assertRaises(ValueError):
            wallpapers.validate_path(dir_link / outside.name, linked_root)

    def test_fallback_paths_and_missing_root(self):
        env = {"HOME": str(self.home)}
        self.assertEqual(wallpapers.catalog(env), [])
        self.assertFalse((self.home / ".cache").exists())
        original = self.image(self.home / "Imágenes" / "Wallpapers" / "Fondo.png")
        self.assertEqual(wallpapers.validate_path(original, env), original)
        row = wallpapers.catalog(env)[0]
        thumbnail = Path(unquote(urlsplit(row["thumbnail"]).path))
        self.assertEqual(thumbnail.parent, self.home / ".cache" / "mntg" / "wallpapers")


if __name__ == "__main__":
    unittest.main()
