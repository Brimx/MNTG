from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import tempfile
import unittest

from profiles import prepare


class Profiles(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.source = self.root / "original"
        self.original = self.source / "profiles"
        self.original.mkdir(parents=True)
        self.base = self.root / "private"
        self.private = self.base / "profiles"

    def test_copies_only_regular_profiles_without_fallbacks(self):
        profiles = {
            "solo-laptop.lua": b"-- perfil\n",
            "dupli.json": b'{"outputs": []}\n',
            "mirror.conf": b"# perfil\n",
        }
        for name, data in profiles.items():
            (self.original / name).write_bytes(data)
        (self.original / "FALLBACK.json").write_bytes(b"ignorar aunque no sea JSON")
        (self.original / "fallback.lua").write_bytes(b"-- ignorar\n")
        (self.original / "fallback.conf").write_bytes(b"# ignorar\n")
        (self.original / "README.md").write_bytes(b"# ignorar\n")
        (self.original / "linked.lua").symlink_to(self.original / "solo-laptop.lua")
        (self.original / "dangling.conf").symlink_to(self.root / "absent")
        (self.original / "directory.conf").mkdir()
        (self.source / "elsewhere.lua").write_bytes(b"-- ignorar\n")

        prepare(self.source, self.base)

        self.assertEqual({p.name: p.read_bytes() for p in self.private.iterdir()}, profiles)
        self.assertEqual(self.base.stat().st_mode & 0o777, 0o700)

    def test_preserves_local_edits_and_deletions(self):
        (self.original / "local.conf").write_text("original")
        (self.original / "deleted.lua").write_text("original")
        prepare(self.source, self.base)
        (self.private / "local.conf").write_text("privado")
        (self.private / "deleted.lua").unlink()
        (self.original / "added.lua").write_text("nuevo en el original")

        prepare(self.source, self.base)

        self.assertEqual(list(self.private.iterdir()), [self.private / "local.conf"])
        self.assertEqual((self.private / "local.conf").read_text(), "privado")
        self.assertEqual((self.original / "local.conf").read_text(), "original")
        (self.private / "local.conf").unlink()
        self.private.rmdir()
        prepare(self.root / "missing", self.base)
        self.assertFalse(self.private.exists())

    def test_invalid_json_leaves_no_partial_copy_and_can_retry(self):
        (self.original / "first.lua").write_text("-- primero")
        invalid = self.original / "last.json"
        for content in ('{"outputs":', '{"outputs": NaN}', b"\xff"):
            with self.subTest(content=content):
                data = content.encode() if isinstance(content, str) else content
                invalid.write_bytes(data)
                with self.assertRaisesRegex(ValueError, r"last\.json"):
                    prepare(self.source, self.base)
                self.assertEqual(list(self.root.iterdir()), [self.source])
        invalid.write_text('{"outputs": []}')
        prepare(self.source, self.base)
        self.assertEqual({p.name for p in self.private.iterdir()}, {"first.lua", "last.json"})

    def test_missing_source_and_linked_directories_are_rejected(self):
        linked = self.root / "linked"
        linked.symlink_to(self.source, target_is_directory=True)
        with self.assertRaises(OSError):
            prepare(linked, self.base)
        with self.assertRaises(FileNotFoundError):
            prepare(self.root / "missing", self.base)
        self.assertFalse(self.base.exists())

        self.original.rmdir()
        self.original.symlink_to(self.root, target_is_directory=True)
        with self.assertRaises(OSError):
            prepare(self.source, self.base)
        self.assertFalse(self.base.exists())

        self.base.symlink_to(self.source, target_is_directory=True)
        with self.assertRaises(NotADirectoryError):
            prepare(self.source, self.base)
        self.assertTrue(self.base.is_symlink())

    def test_concurrent_preparations_leave_one_complete_copy(self):
        (self.original / "one.lua").write_text("-- uno")
        other = self.root / "other"
        (other / "profiles").mkdir(parents=True)
        (other / "profiles" / "two.lua").write_text("-- dos")

        with ThreadPoolExecutor(max_workers=2) as workers:
            first = workers.submit(prepare, self.source, self.base)
            second = workers.submit(prepare, other, self.base)
            first.result()
            second.result()

        self.assertIn({p.name for p in self.private.iterdir()}, ({"one.lua"}, {"two.lua"}))


if __name__ == "__main__":
    unittest.main()
