from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch

import appearance


class AparienciaTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.env = {"HOME": str(self.root), "XDG_CONFIG_HOME": str(self.root / "config")}

    def test_color_math_and_theme_validation(self):
        self.assertEqual(appearance.hex_color("#77A9E3"), "77a9e3")
        with self.assertRaises(ValueError):
            appearance.parse_hex("zzzzzz")
        self.assertGreaterEqual(appearance.contrast("f2ede4", "080808"), 4.5)
        theme = appearance.derive_theme("#77a9e3", "Tinta")
        clean = appearance.validate_theme(theme)
        self.assertEqual(clean["primary"], "77a9e3")
        self.assertGreaterEqual(appearance.contrast(clean["onPrimary"], clean["primary"]), 4.5)
        bad = dict(theme, primary="nota")
        with self.assertRaises(ValueError):
            appearance.validate_theme(bad)
        with self.assertRaises(ValueError):
            appearance.validate_theme({**theme, "extra": "000000"})
        with self.assertRaises(ValueError):
            appearance.derive_theme("77a9e3", "Inexistente")
        grabado = appearance.derive_theme("77a9e3", "Grabado")
        self.assertNotEqual(grabado["surfaceContainer"], theme["surfaceContainer"])
        vivido = appearance.derive_theme("77a9e3", "Vívido")
        self.assertGreaterEqual(appearance.contrast(vivido["onPrimary"], vivido["primary"]), 4.5)
        monocromo = appearance.derive_theme("77a9e3", "Monocromo")
        primary = monocromo["primary"]
        self.assertEqual(primary[0:2], primary[2:4])
        self.assertEqual(primary[2:4], primary[4:6])
        self.assertGreaterEqual(appearance.contrast(monocromo["onPrimary"], primary), 4.5)

    def test_tokens_cover_hyprland_borders_groupbar_shadow_and_focus(self):
        theme = appearance.derive_theme("77a9e3", "Tinta")
        tokens = appearance.theme_tokens(theme)
        self.assertEqual(tokens["active_border"], "rgba(77a9e3e6)")
        self.assertEqual(tokens["inactive_border"], f"rgba({theme['onSurfaceVariant']}11)")
        self.assertEqual(tokens["shadow"],
                         f"rgba({theme['inversePrimary']}10)")
        self.assertEqual(tokens["groupbar_active"], "rgba(77a9e3d4)")
        self.assertEqual(tokens["groupbar_inactive"], f"rgba({theme['outline']}d4)")
        self.assertEqual(tokens["groupbar_locked_inactive"], f"rgba({theme['secondary']}d4)")
        self.assertEqual(tokens["groupbar_text"], f"rgb({theme['onPrimary']})")
        self.assertEqual(tokens["selection"], "77a9e3")
        self.assertEqual(tokens["focus"], "77a9e3")

    def test_color_overrides_validate_and_preview_does_not_write(self):
        with tempfile.TemporaryDirectory() as tmp:
            image = Path(tmp) / "fondo.png"
            try:
                from PIL import Image
            except ImportError:
                self.skipTest("Pillow no disponible")
            Image.new("RGB", (32, 32), (30, 89, 142)).save(image)
            env = {"HOME": str(self.root), "XDG_CONFIG_HOME": str(self.root / "preview-config")}
            result = appearance.preview_image(image, mode="Monocromo",
                                              overrides={"surfaceContainer": "#000000",
                                                         "outline": "#303030"})
            self.assertEqual(result["theme"]["surfaceContainer"], "000000")
            self.assertEqual(result["theme"]["outline"], "303030")
            self.assertFalse(appearance.generated_path(env).exists())
            self.assertFalse(appearance.manifest_path(env).exists())
            applied = appearance.apply_image(image, env=env, mode="Monocromo",
                                             overrides={"surfaceContainer": "000000"})
            self.assertEqual(applied["theme"]["surfaceContainer"], "000000")
            self.assertIn("tokens", applied)
            self.assertTrue(appearance.generated_path(env).is_file())
            self.assertEqual(applied["metadata"]["overrides"],
                             {"surfaceContainer": "000000"})
        with self.assertRaisesRegex(ValueError, "no ajustable"):
            appearance.derive_theme("77a9e3", "Tinta", {"foo": "000000"})
        with self.assertRaises(ValueError):
            appearance.derive_theme("77a9e3", "Tinta", {"onPrimary": "77a9e3"})
        with self.assertRaises(ValueError):
            appearance._parse_override("sin-igual")

    def test_lua_generation_only_uses_whitelisted_keys(self):
        theme = appearance.derive_theme(appearance.SALA)
        lua = appearance.render_scheme_lua(theme)
        self.assertIn("-- Generado por MNTG", lua)
        self.assertIn('primary = "4f8bff"', lua)
        self.assertTrue(lua.rstrip().endswith("}"))
        for key in appearance.ALLOWED_KEYS:
            self.assertIn(f"{key} = \"", lua)

    def test_commit_rollback_and_private_files(self):
        first = appearance.commit(appearance.derive_theme("77a9e3"), env=self.env,
                                  mode="Tinta", accent="77a9e3")
        self.assertEqual(first["revision"], 1)
        self.assertIsNone(first["previous"])
        lua_path = appearance.generated_path(self.env)
        manifest_path = appearance.manifest_path(self.env)
        self.assertTrue(lua_path.is_relative_to(self.root / "config/mntg"))
        self.assertEqual(lua_path.stat().st_mode & 0o777, 0o600)
        self.assertEqual(manifest_path.stat().st_mode & 0o777, 0o600)
        self.assertIn('primary = "77a9e3"', lua_path.read_text())

        second = appearance.commit(appearance.derive_theme("4f8bff", "Grabado"), env=self.env,
                                   mode="Grabado", accent="4f8bff")
        self.assertEqual(second["revision"], 2)
        self.assertEqual(second["previous"]["primary"], "77a9e3")
        restored = appearance.rollback(self.env)
        self.assertEqual(restored["revision"], 3)
        self.assertEqual(restored["theme"]["primary"], "77a9e3")
        self.assertIn('primary = "77a9e3"', lua_path.read_text())
        # El segundo rollback vuelve a la revisión anterior y no falla.
        second_restore = appearance.rollback(self.env)
        self.assertEqual(second_restore["revision"], 4)
        self.assertEqual(second_restore["theme"]["primary"], "4f8bff")

    def test_rollback_without_previous_is_rejected(self):
        with self.assertRaises(ValueError):
            appearance.rollback(self.env)

    def _image(self, filename, color):
        try:
            from PIL import Image
        except ImportError:
            self.skipTest("Pillow no disponible")
        path = self.root / filename
        Image.new("RGB", (32, 32), color).save(path)
        return path

    def _published_files(self):
        return tuple(path.read_bytes() if path.exists() else None for path in
                     (appearance.generated_path(self.env), appearance.manifest_path(self.env)))

    def test_palette_contrast_for_light_dark_skin_red_gray_and_damaged_images(self):
        images = [self._image(f"{name}.png", color) for name, color in (
            ("claro", (250, 250, 250)), ("oscuro", (10, 10, 10)),
            ("piel", (204, 157, 127)), ("rojo", (204, 20, 20)),
            ("gris", (132, 132, 132)),
        )]
        damaged = self.root / "dañado.png"
        damaged.write_bytes(b"imagen incompleta")
        self.assertTrue(appearance.preview_image(damaged)["accent"]["fallback"])
        for path in [*images, damaged]:
            for mode in appearance.MODES:
                with self.subTest(path=path.name, mode=mode):
                    preview = appearance.preview_image(path, mode=mode)
                    theme = preview["theme"]
                    self.assertGreaterEqual(appearance.contrast(theme["onPrimary"], theme["primary"]), 4.5)
                    self.assertGreaterEqual(appearance.contrast(theme["onSurfaceVariant"],
                                                                theme["surfaceContainer"]), 4.5)
                    self.assertGreaterEqual(appearance.contrast(preview["tokens"]["focus"],
                                                                theme["surfaceContainer"]), 3)
        light = appearance.derive_theme(overrides={"surfaceContainer": "eeeeee"})
        self.assertGreaterEqual(appearance.contrast(light["onSurfaceVariant"], "eeeeee"), 4.5)
        self.assertGreaterEqual(appearance.contrast(light["primary"], "eeeeee"), 3)
        with self.assertRaisesRegex(ValueError, "foco"):
            appearance.derive_theme(overrides={"primary": "151a20"})

    def test_rapid_changes_and_rollback_restore_full_state(self):
        first_path = self._image("uno.png", (204, 20, 20))
        second_path = self._image("dos.png", (30, 89, 142))
        preview = appearance.preview_image(first_path)
        first = appearance.apply_image(first_path, env=self.env, mode="Grabado",
                                       overrides={"outline": "#444444"},
                                       expected_hash=preview["source_hash"])
        self.assertEqual(first["metadata"]["path"], str(first_path.resolve()))
        self.assertEqual(first["metadata"]["overrides"], {"outline": "#444444"})
        second = appearance.apply_image(second_path, env=self.env, mode="Monocromo")
        self.assertEqual(second["revision"], 2)
        runner = Mock()
        result = appearance.rollback(self.env, runner)
        self.assertTrue(result["reloaded"])
        runner.assert_called_once_with(["/usr/bin/hyprctl", "reload"])
        for key in ("mode", "accent", "source_hash", "theme", "tokens", "metadata"):
            self.assertEqual(result[key], first[key])
        self.assertEqual(result["revision"], 3)

    def test_first_rollback_clears_wallpaper_and_restores_default_theme(self):
        image = self._image("fondo.png", (204, 20, 20))
        first = appearance.apply_image(image, env=self.env, mode="Vívido")
        restored = appearance.rollback(self.env)
        self.assertEqual(restored["theme"], appearance.DEFAULT_THEME)
        self.assertEqual(restored["tokens"], appearance.theme_tokens(appearance.DEFAULT_THEME))
        self.assertEqual(restored["source_hash"], "")
        self.assertEqual(restored["metadata"], {"path": None, "overrides": {}})
        self.assertEqual(appearance.rollback(self.env)["metadata"], first["metadata"])

    def test_apply_rejects_changed_image_before_publication(self):
        image = self._image("fondo.png", (204, 20, 20))
        preview = appearance.preview_image(image)
        self._image("fondo.png", (30, 89, 142))
        runner = Mock()
        with self.assertRaisesRegex(ValueError, "cambió"):
            appearance.apply_image(image, env=self.env, runner=runner,
                                   expected_hash=preview["source_hash"])
        self.assertEqual(self._published_files(), (None, None))
        runner.assert_not_called()

    def test_preview_detects_image_replacement_during_extraction(self):
        image = self._image("fondo.png", (204, 20, 20))
        extract = appearance.extract_accent

        def replace_image(path):
            result = extract(path)
            self._image(path.name, (30, 89, 142))
            return result

        with patch.object(appearance, "extract_accent", side_effect=replace_image):
            with self.assertRaisesRegex(ValueError, "durante la vista previa"):
                appearance.preview_image(image)

    def test_simultaneous_applies_keep_both_revisions(self):
        images = [self._image("uno.png", (204, 20, 20)),
                  self._image("dos.png", (30, 89, 142))]
        with ThreadPoolExecutor(max_workers=2) as executor:
            documents = list(executor.map(lambda path: appearance.apply_image(path, env=self.env), images))
        first, second = sorted(documents, key=lambda document: document["revision"])
        self.assertEqual((first["revision"], second["revision"]), (1, 2))
        self.assertEqual(appearance.load_manifest(self.env), second)
        self.assertEqual(second["previous_state"]["metadata"], first["metadata"])
        self.assertEqual(appearance.generated_path(self.env).read_text(),
                         appearance.render_scheme_lua(second["theme"]))

    def test_writing_or_reloading_failure_preserves_published_files(self):
        image = self._image("fondo.png", (204, 20, 20))
        other = self._image("otro.png", (30, 89, 142))
        failed_reload = Mock(return_value=subprocess.CompletedProcess([], 1))
        with self.assertRaisesRegex(ValueError, "recarga"):
            appearance.apply_image(image, env=self.env, runner=failed_reload)
        self.assertEqual(self._published_files(), (None, None))
        appearance.apply_image(image, env=self.env)
        original = self._published_files()
        atomic_write = appearance._atomic_write

        def fail_manifest(path, data, *args):
            if path == appearance.manifest_path(self.env):
                raise OSError("fallo de escritura")
            atomic_write(path, data, *args)

        for action in (lambda **kwargs: appearance.apply_image(other, env=self.env, **kwargs),
                       lambda **kwargs: appearance.rollback(self.env, **kwargs)):
            with patch.object(appearance, "_atomic_write", side_effect=fail_manifest):
                with self.assertRaisesRegex(OSError, "escritura"):
                    action()
                self.assertEqual(self._published_files(), original)
            with self.assertRaisesRegex(ValueError, "recarga"):
                action(runner=failed_reload)
            self.assertEqual(self._published_files(), original)

    def test_manifest_corrupt_or_unknown_version_rejected(self):
        path = appearance.manifest_path(self.env)
        path.parent.mkdir(parents=True)
        path.write_text("{no json")
        with self.assertRaises(ValueError):
            appearance.load_manifest(self.env)
        path.write_text(json.dumps({"version": 99, "revision": 1, "theme": {}}))
        with self.assertRaises(ValueError):
            appearance.load_manifest(self.env)

    def test_extract_accent_from_png_and_fallback(self):
        try:
            from PIL import Image
        except ImportError:
            self.skipTest("Pillow no disponible")
        image = self.root / "fondo.png"
        picture = Image.new("RGB", (64, 64), (30, 89, 142))
        picture.save(image)
        result = appearance.extract_accent(image)
        self.assertRegex(result["accent"], r"^[0-9a-f]{6}$")
        self.assertGreaterEqual(min(
            appearance.contrast(result["accent"], surface)
            for surface in ("080808", "111118", "06101f")), 4.5)
        missing = appearance.extract_accent(self.root / "no-existe.png")
        self.assertEqual(missing["accent"], appearance.SALA)
        self.assertTrue(missing["fallback"])
        applied = appearance.apply_image(image, env=self.env, mode="Tinta")
        self.assertEqual(applied["revision"], 1)
        self.assertTrue(Path(appearance.generated_path(self.env)).is_file())


if __name__ == "__main__":
    unittest.main()
