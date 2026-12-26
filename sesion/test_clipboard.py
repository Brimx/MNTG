import base64
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from types import SimpleNamespace

import clipboard


class FakeCliphist:
    def __init__(self, lines):
        self.lines = list(lines)
        self.calls = []
        self.payloads = {
            "43": b"\x89PNG\r\n\x1a\nresto",
            "42": b"https://example.com/x",
            "41": b"hola mundo",
        }

    def __call__(self, argv, input_data=None):
        self.calls.append((list(argv), input_data))
        if "list" in argv:
            return SimpleNamespace(stdout=("\n".join(self.lines) + "\n").encode())
        if "decode" in argv:
            identifier = argv[-1]
            return SimpleNamespace(stdout=self.payloads[identifier])
        if "delete" in argv:
            targets = set((input_data or b"").decode().splitlines())
            self.lines = [line for line in self.lines if line not in targets]
            return SimpleNamespace(stdout=b"")
        if "wipe" in argv:
            self.lines.clear()
            return SimpleNamespace(stdout=b"")
        if argv and argv[0].endswith("wl-copy"):
            return SimpleNamespace(stdout=b"")
        return SimpleNamespace(stdout=b"")


class PortapapelesTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.env = {
            "HOME": str(self.root),
            "XDG_CACHE_HOME": str(self.root / "cache"),
            "XDG_CONFIG_HOME": str(self.root / "config"),
        }
        self.runner = FakeCliphist([
            "43\t[[ binary data 18 KiB png 498x73 ]]",
            "42\thttps://example.com/x",
            "41\thola mundo",
            "40\t/home/prueba/archivo.txt",
        ])

    def test_parse_sections_and_storage_paths(self):
        entries = clipboard.list_entries(self.env, runner=self.runner)
        self.assertEqual([entry["id"] for entry in entries], [43, 42, 41, 40])
        self.assertEqual(entries[0]["section"], "image")
        self.assertEqual(entries[0]["image"],
                         {"size": "18 KiB", "format": "png", "width": 498, "height": 73})
        self.assertEqual(entries[1]["title"], "Enlace")
        self.assertEqual(entries[1]["section"], "link")
        self.assertTrue(entries[1]["openable"])
        self.assertEqual(entries[2]["title"], "Texto")
        self.assertFalse(entries[2]["openable"])
        self.assertEqual(entries[3]["title"], "Ruta")
        self.assertEqual(entries[3]["section"], "path")
        self.assertEqual(clipboard.sections(entries), [
            {"id": "all", "name": "Todo", "count": 4},
            {"id": "text", "name": "Texto", "count": 1},
            {"id": "image", "name": "Imágenes", "count": 1},
            {"id": "link", "name": "Enlaces", "count": 1},
            {"id": "path", "name": "Rutas", "count": 1},
        ])
        info = clipboard.storage_info(self.env)
        self.assertEqual(info["database"], str(self.root / "cache/mntg/cliphist/db"))
        self.assertFalse(info["related_to_caelestia"])
        self.assertEqual(info["thumbnails"], str(self.root / "cache/mntg/clipboard"))
        self.assertEqual(info["cache_limit"], 750)
        explicit = dict(self.env, MNTG_CLIPHIST_DB=str(self.root / "db"))
        self.assertFalse(clipboard.storage_info(explicit)["related_to_caelestia"])
        argv = self.runner.calls[0][0]
        self.assertEqual(argv, ["/usr/bin/cliphist", "-db-path", info["database"], "-config-path", "/dev/null", "list"])

    def test_fuzzy_search_and_section_filter(self):
        result = clipboard.view(self.env, query="hola", runner=self.runner)
        self.assertEqual([item["id"] for item in result["items"]], [41])
        self.assertEqual(result["items"][0]["positions"], [0, 1, 2, 3])
        result = clipboard.view(self.env, section="image", runner=self.runner)
        self.assertEqual([item["id"] for item in result["items"]], [43])
        result = clipboard.view(self.env, query="example", runner=self.runner)
        self.assertEqual([item["id"] for item in result["items"]], [42])
        with self.assertRaises(ValueError):
            clipboard.view(self.env, section="otra", runner=self.runner)

    def test_decode_copy_delete_wipe_and_thumbnail(self):
        entries = clipboard.list_entries(self.env, runner=self.runner)
        text = next(item for item in entries if item["id"] == 41)
        self.assertEqual(clipboard.decode(text, self.env, runner=self.runner), b"hola mundo")
        mime = clipboard.copy(text, self.env, runner=self.runner, wl_runner=self.runner)
        self.assertEqual(mime, "text/plain;charset=utf-8")
        copy_call = self.runner.calls[-1]
        self.assertEqual(copy_call[0][:4], ["/usr/bin/wl-copy", "--type", "text/plain;charset=utf-8"])
        self.assertEqual(copy_call[1], b"hola mundo")
        image = next(item for item in entries if item["id"] == 43)
        mime = clipboard.copy(image, self.env, runner=self.runner, wl_runner=self.runner)
        self.assertEqual(mime, "image/png")
        self.assertEqual(clipboard.copy_text("abc", runner=self.runner), 3)
        self.assertEqual(clipboard.delete([text], self.env, runner=self.runner), 1)
        self.assertEqual([item["id"] for item in clipboard.list_entries(self.env, runner=self.runner)],
                         [43, 42, 40])
        path = clipboard.thumbnail(image, self.env, runner=self.runner)
        self.assertEqual(path.suffix, ".png")
        self.assertTrue(path.is_relative_to(self.root / "cache/mntg/clipboard"))
        self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        self.assertTrue(clipboard.wipe(self.env, runner=self.runner))
        self.assertEqual(clipboard.list_entries(self.env, runner=self.runner), [])
        for invalid in ("abc", 0, True, None):
            with self.assertRaises(ValueError):
                clipboard.decode(invalid, self.env, runner=self.runner)

    def test_settings_read_without_clipboard_contents(self):
        with patch.object(clipboard, "list_entries", side_effect=AssertionError):
            self.assertEqual(clipboard.handle({"action": "preferences"}, self.env),
                             {"enabled": True, "maxRows": 150})

    def test_preferences_and_list_limit(self):
        self.assertEqual(clipboard.preferences(self.env), {"enabled": True, "maxRows": 150})
        settings = {"enabled": False, "maxRows": 1}
        with patch.object(clipboard, "_run", self.runner):
            self.assertEqual(clipboard.handle({"action": "settings", **settings}, self.env), {})
            view = clipboard.handle({"action": "list"}, self.env)
            self.assertEqual({key: view[key] for key in settings}, settings)
            self.assertEqual([entry["id"] for entry in view["items"]], [43])
            self.assertEqual(view["sections"][0]["count"], 4)
            view = clipboard.handle({"action": "list", "section": "link", "query": "example"}, self.env)
            self.assertEqual([entry["id"] for entry in view["items"]], [42])
        path = self.root / "config/mntg/clipboard.json"
        self.assertEqual(json.loads(path.read_text()), settings)
        self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        for enabled, limit in ((1, 10), (True, 0), (True, 751), (True, True), (False, "1")):
            with self.assertRaises(ValueError):
                clipboard.save_preferences(enabled, limit, self.env)
        self.assertEqual(clipboard.preferences(self.env), settings)
        env = {"HOME": str(self.root)}
        clipboard.save_preferences(True, 750, env)
        self.assertTrue((self.root / ".config/mntg/clipboard.json").is_file())
        self.assertEqual(clipboard.db_path(env), self.root / ".cache/mntg/cliphist/db")

    def test_edit_pipes_image_to_swappy_without_files(self):
        with patch.object(clipboard, "_run", self.runner), \
                patch.object(clipboard.subprocess, "Popen") as popen:
            self.assertEqual(clipboard.handle({"action": "edit", "id": 43}, self.env), {})
            with self.assertRaisesRegex(ValueError, "no es una imagen"):
                clipboard.handle({"action": "edit", "id": 41}, self.env)
        popen.assert_called_once()
        self.assertEqual(popen.call_args.args[0], [clipboard.SWAPPY, "-f", "-"])
        popen.return_value.stdin.write.assert_called_once_with(self.runner.payloads["43"])
        self.assertFalse((self.root / "cache").exists())

    def test_handle_requires_current_id_and_confirmation(self):
        with patch.object(clipboard, "_run", self.runner):
            for request in (
                {"action": "delete", "id": 41},
                {"action": "wipe", "confirm": 1},
                {"action": "delete", "id": 41, "confirm": "true"},
            ):
                with self.assertRaisesRegex(ValueError, "confirmación"):
                    clipboard.handle(request, self.env)
            self.assertEqual(self.runner.calls, [])
            for action in ("copy", "delete", "open", "preview"):
                with self.assertRaisesRegex(ValueError, "ya no existe"):
                    clipboard.handle({"action": action, "id": 99, "confirm": True}, self.env)
            self.assertTrue(all(argv[-1] == "list" for argv, _ in self.runner.calls))
            self.assertEqual(clipboard.handle({"action": "copy", "id": "41"}, self.env), {})
            self.assertEqual(self.runner.calls[-1], ([clipboard.WL_COPY, "--type", "text/plain;charset=utf-8"], b"hola mundo"))
            self.assertEqual(clipboard.handle({"action": "delete", "id": 41, "confirm": True}, self.env), {})
            self.assertEqual(clipboard.handle({"action": "wipe", "confirm": True}, self.env), {})
            self.assertEqual(clipboard.handle({"action": "list"}, self.env)["items"], [])

    def test_handle_deletes_several_entries_at_once(self):
        with patch.object(clipboard, "_run", self.runner):
            for ids in ([], "41", [0], ["x"]):
                with self.assertRaises(ValueError):
                    clipboard.handle({"action": "delete", "ids": ids, "confirm": True}, self.env)
            with self.assertRaisesRegex(ValueError, "confirmación"):
                clipboard.handle({"action": "delete", "ids": [41]}, self.env)
            self.assertEqual(clipboard.handle({"action": "delete", "ids": [41, 43, 999], "confirm": True}, self.env), {})
            left = clipboard.handle({"action": "list"}, self.env)["items"]
        self.assertEqual([item["id"] for item in left], [42, 40])

    def test_handle_opens_only_decoded_http_links_and_safe_paths(self):
        file = self.root / "archivo con espacios.txt"
        file.touch()
        executable = self.root / "script.sh"
        executable.touch(mode=0o700)
        launcher = self.root / "app.desktop"
        launcher.touch()
        self.runner.payloads["40"] = b"~/archivo con espacios.txt"
        with patch.object(clipboard, "_run", self.runner), patch.object(clipboard, "_launch") as launch:
            self.assertEqual(clipboard.handle({"action": "open", "id": 42}, self.env), {})
            launch.assert_called_once_with("https://example.com/x")
            launch.reset_mock()
            self.assertEqual(clipboard.handle({"action": "open", "id": 40}, self.env), {})
            launch.assert_called_once_with(str(file))
            launch.reset_mock()
            for unsafe in (b"ftp://example.com", b"file:///tmp/a", b"https://user@host",
                           b"https://host\nargumento", b"texto https://host", b"-opcion",
                           bytes(executable), bytes(launcher), b"https://host:99999"):
                self.runner.payloads["42"] = unsafe
                with self.assertRaises(ValueError):
                    clipboard.handle({"action": "open", "id": 42}, self.env)
            launch.assert_not_called()
        with patch.object(clipboard.subprocess, "Popen") as popen:
            clipboard._launch(str(file))
        self.assertEqual(popen.call_args.args[0], [clipboard.XDG_OPEN, str(file)])
        self.assertFalse(popen.call_args.kwargs.get("shell", False))

    def test_handle_previews_without_creating_files(self):
        def preview(identifier):
            return clipboard.handle({"action": "preview", "id": identifier}, self.env)

        with patch.object(clipboard, "_run", self.runner):
            self.runner.payloads["41"] = ("ñ" * 5000).encode()
            self.assertEqual(preview(41), {"text": "ñ" * clipboard.MAX_PREVIEW_TEXT})
            data = base64.b64encode(self.runner.payloads["43"]).decode()
            self.assertEqual(preview(43), {"image": f"data:image/png;base64,{data}"})
            self.runner.payloads["43"] = b"\x89PNG\r\n\x1a\n" + b"a" * clipboard.MAX_PREVIEW_IMAGE
            with self.assertRaisesRegex(ValueError, "tamaño"):
                preview(43)
            self.runner.payloads["43"] = b"<svg></svg>"
            with self.assertRaisesRegex(ValueError, "Formato"):
                preview(43)
        self.assertEqual(list(self.root.iterdir()), [])

    def test_missing_db_is_empty_and_other_errors_propagate(self):
        argv = [clipboard.CLIPHIST, "list"]
        with patch.object(clipboard, "_run", side_effect=subprocess.CalledProcessError(
                1, argv, stderr=b"opening db: please store something first")):
            self.assertEqual(clipboard.handle({"action": "list"}, self.env)["items"], [])
        with patch.object(clipboard, "_run", side_effect=subprocess.CalledProcessError(
                1, argv, stderr=b"permission denied")):
            with self.assertRaises(subprocess.CalledProcessError):
                clipboard.handle({"action": "list"}, self.env)


if __name__ == "__main__":
    unittest.main()
