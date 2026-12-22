import json
from pathlib import Path
import tempfile
import unittest
from types import SimpleNamespace
from unittest.mock import patch

import emoji


class EmojiTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.env = {
            "HOME": str(self.root),
            "XDG_DATA_HOME": str(self.root / "share"),
            "XDG_CONFIG_HOME": str(self.root / "config"),
        }
        data_dir = self.root / "share/mntg"
        data_dir.mkdir(parents=True)
        self.data = data_dir / "emoji-categorized.json"
        self.data.write_text(json.dumps({
            "groups": [
                {"id": 0, "name": "Smileys"},
                {"id": 1, "name": "People"},
                {"id": 10, "name": "Glyphs"},
                {"id": 11, "name": "Text"},
            ],
            "items": [
                {"c": "😀", "label": "grinning face", "tags": "happy smile", "g": 0, "o": 1},
                {"c": "👩‍💻", "label": "woman technologist", "tags": "code developer", "g": 1, "o": 2},
                {"c": "⏻", "label": "nf-iec-power", "tags": "", "g": 10, "o": 0},
                {"c": "¿?", "label": "question upside down", "tags": "spanish", "g": 11, "o": 0},
            ],
        }, ensure_ascii=False))
        self.runner_calls = []

    def runner(self, argv, input_data=None):
        self.runner_calls.append((argv, input_data))
        return SimpleNamespace(stdout=b"")

    def test_sections_fonts_and_items(self):
        index = emoji.load_index(self.env)
        sections = emoji.sections(index)
        self.assertEqual([section["id"] for section in sections],
                         ["all", "recents", "0", "1", "10", "11"])
        self.assertEqual(sections[0]["count"], 4)
        by_id = {section["id"]: section for section in sections}
        self.assertEqual(by_id["0"]["font"], "Noto Color Emoji")
        self.assertEqual(by_id["10"]["font"], "JetBrainsMono Nerd Font Mono")
        self.assertEqual(by_id["11"]["font"], "")
        self.assertEqual(index["items"][1]["c"], "👩‍💻")
        self.assertEqual(index["items"][2]["font"], "JetBrainsMono Nerd Font Mono")

    def test_fuzzy_search_across_categories_and_sequences(self):
        result = emoji.view(self.env, query="grin")
        self.assertEqual([item["c"] for item in result["items"]], ["😀"])
        result = emoji.view(self.env, query="code")
        self.assertEqual([item["c"] for item in result["items"]], ["👩‍💻"])
        result = emoji.view(self.env, query="power")
        self.assertEqual([item["c"] for item in result["items"]], ["⏻"])
        result = emoji.view(self.env, query="down")
        self.assertEqual([item["c"] for item in result["items"]], ["¿?"])

    def test_handle_keeps_section_positions_and_filtered_total(self):
        request = {"action": "list", "section": "1", "query": "cd", "limit": 1}
        result = emoji.handle(request, self.env)
        self.assertEqual(result["section"], "1")
        self.assertEqual(result["total"], 1)
        item, = result["items"]
        self.assertEqual(item["c"], "👩‍💻")
        self.assertEqual(item["searchText"], "👩‍💻 woman technologist code developer")
        self.assertEqual("".join(item["searchText"][p] for p in item["positions"]), "cd")
        self.assertEqual(emoji.handle({**request, "section": "0"}, self.env)["total"], 0)
        self.assertEqual(emoji.handle({**request, "limit": 0}, self.env)["items"], [])
        emoji.touch("😀", self.env)
        self.assertEqual(emoji.handle({**request, "section": "recents"}, self.env)["total"], 0)

    def test_bundled_data_is_installed_and_category_can_expand(self):
        self.data.unlink()
        initial = emoji.handle({"action": "list", "section": "10"}, self.env)
        self.assertTrue(self.data.is_file())
        self.assertGreater(initial["total"], 300)
        self.assertEqual(len(initial["items"]), 300)
        expanded = emoji.handle({
            "action": "list", "section": "10", "limit": initial["total"],
        }, self.env)
        self.assertEqual(len(expanded["items"]), initial["total"])
        self.assertEqual(expanded["items"][:300], initial["items"])
        self.assertTrue(all(item["font"] == "JetBrainsMono Nerd Font Mono"
                            for item in expanded["items"]))
        nerd_matches = emoji.handle({"action": "list", "section": "10", "query": "a",
                                     "limit": 450}, self.env)
        self.assertGreater(nerd_matches["total"], 450)
        self.assertEqual(len(nerd_matches["items"]), 450)
        query = emoji.handle({"action": "list", "section": "2", "query": "perro"}, self.env)
        self.assertIn("🐕", [item["c"] for item in query["items"]])
        self.assertTrue(all(item["g"] == 2 for item in query["items"]))
        dogs = emoji.handle({"action": "list", "section": "2", "query": "perro",
                             "limit": 1}, self.env)
        self.assertEqual(dogs["total"], query["total"])
        self.assertEqual(dogs["items"], query["items"][:1])

    def test_sections_filter_and_recents(self):
        result = emoji.view(self.env, section="10")
        self.assertEqual([item["c"] for item in result["items"]], ["⏻"])
        self.assertEqual(emoji.load_recents(self.env), [])
        for char in ["😀", "👩‍💻", "😀"] + [chr(0x1F600 + index) for index in range(30)]:
            emoji.touch(char, self.env)
        recents = emoji.load_recents(self.env)
        self.assertEqual(len(recents), emoji.MAX_RECENT)
        self.assertEqual(recents[0], chr(0x1F600 + 29))
        result = emoji.view(self.env, section="recents")
        self.assertEqual(len(result["items"]), emoji.MAX_RECENT)
        self.assertTrue(all(item["g"] in {-2, 0, 1} for item in result["items"]))
        path = emoji.recents_path(self.env)
        self.assertTrue(path.is_relative_to(self.root / "config/mntg/emoji"))
        self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        with self.assertRaises(ValueError):
            emoji.view(self.env, section="99")
        with self.assertRaises(ValueError):
            emoji.touch("", self.env)
        with self.assertRaises(ValueError):
            emoji.touch("a\nb", self.env)

    def test_copy_uses_wl_copy_argv_and_touches_recent(self):
        size = emoji.copy("😀", self.env, runner=self.runner)
        self.assertGreater(size, 0)
        argv, data = self.runner_calls[-1]
        self.assertEqual(argv, ["/usr/bin/wl-copy", "--type", "text/plain;charset=utf-8"])
        self.assertEqual(data, "😀".encode("utf-8"))
        self.assertEqual(emoji.load_recents(self.env), ["😀"])
        self.assertEqual(len(emoji.view(self.env, section="recents")["items"]), 1)
        with patch.object(emoji.subprocess, "run", return_value=SimpleNamespace(stdout=b"")) as run:
            self.assertEqual(emoji.handle({"action": "copy", "char": "⏻"}, self.env), {})
        self.assertEqual(run.call_args.kwargs["input"], "⏻".encode("utf-8"))
        self.assertEqual(emoji.load_recents(self.env), ["⏻", "😀"])

    def test_invalid_data_is_rejected(self):
        self.data.write_text("{malo")
        with self.assertRaises(ValueError):
            emoji.load_index(self.env)
        missing = dict(self.env, MNTG_EMOJI_DATA=str(self.root / "no-existe.json"))
        with self.assertRaisesRegex(ValueError, "No existe"):
            emoji.load_index(missing)


if __name__ == "__main__":
    unittest.main()
