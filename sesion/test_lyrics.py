import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import lyrics


EMPTY = {"state": "empty", "lines": [], "synced": False}
ERROR = {"state": "error", "lines": [], "synced": False}


class LyricsTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.music = self.root / "Música"
        self.lyrics = self.music / "Letras"
        self.lyrics.mkdir(parents=True)
        self.env = {
            "HOME": str(self.root),
            "MNTG_MUSIC_DIR": "~/Música",
            "MNTG_LYRICS_DIR": "~/Música/Letras",
        }

    def test_lrc_multiple_timestamps_offset_sorting_and_bom(self):
        (self.lyrics / "Artista - Título.lrc").write_text(
            "[ar:Artista]\n[00:12.25][00:20.002]Estribillo\n"
            "[00:00.2]Inicio\n[00:16]\n[offset:-500]\n",
            encoding="utf-8-sig",
        )
        (self.lyrics / "Título.txt").write_text("Letra genérica", encoding="utf-8")
        self.assertEqual(
            lyrics.handle({"artist": "Artista", "title": "Título"}, self.env),
            {
                "state": "ready",
                "lines": [
                    {"time": 0, "text": "Inicio"},
                    {"time": 11.75, "text": "Estribillo"},
                    {"time": 15.5, "text": ""},
                    {"time": 19.502, "text": "Estribillo"},
                ],
                "synced": True,
            },
        )

    def test_title_fallback_after_empty_lrc(self):
        (self.lyrics / "Artista - Título.lrc").write_text("[ar:Artista]\n")
        (self.lyrics / "Título.txt").write_text("  Primera\n\nSegunda \n")
        self.assertEqual(
            lyrics.handle({"artist": "Artista", "title": "Título"}, self.env),
            {
                "state": "ready",
                "lines": [
                    {"time": -1, "text": "Primera"},
                    {"time": -1, "text": "Segunda"},
                ],
                "synced": False,
            },
        )

    def test_local_sibling_takes_priority_without_opening_track(self):
        album = self.music / "Álbum"
        album.mkdir()
        track = album / "Canción #1.flac"
        (self.lyrics / "Título.lrc").write_text("[00:01]Metadatos\n")
        track.with_suffix(".lrc").write_text("[00:02]Pista\n")
        with patch.object(lyrics.os, "open", wraps=os.open) as opened:
            response = lyrics.handle({"title": "Título", "url": track.as_uri()}, self.env)
        self.assertEqual(response, {
            "state": "ready", "lines": [{"time": 2, "text": "Pista"}], "synced": True,
        })
        self.assertNotIn(track.name, [call.args[0] for call in opened.call_args_list])

    def test_no_lyrics_configured_or_no_match(self):
        for env in ({}, self.env):
            with self.subTest(env=env):
                self.assertEqual(lyrics.handle({"title": "Ausente"}, env), EMPTY)

    def test_use_process_environment_when_no_mapping_passed(self):
        (self.lyrics / "Título.txt").write_text("Letra")
        with patch.dict(os.environ, self.env, clear=True):
            self.assertEqual(lyrics.handle({"title": "Título"})["state"], "ready")

    def test_metadata_cannot_escape_lyrics_directory(self):
        (self.music / "Secreto.txt").write_text("Privado")
        for title in ("../Secreto", str(self.music / "Secreto"), "Secreto\0"):
            with self.subTest(title=title):
                self.assertEqual(lyrics.handle({"title": title}, self.env), EMPTY)
        self.assertEqual(
            lyrics.handle({"artist": "../", "title": "Secreto"}, self.env), EMPTY,
        )

    def test_sibling_must_be_local_and_inside_music_root(self):
        other = self.root / "Música privada"
        other.mkdir()
        (other / "Secreto.lrc").write_text("[00:01]Privado\n")
        (self.music / "Secreto.lrc").write_text("[00:01]Local\n")
        local_uri = (self.music / "Secreto.flac").as_uri()
        urls = (
            (other / "Secreto.flac").as_uri(),
            local_uri.replace("file:///", "file://servidor/"),
            local_uri.replace("file:", "https:"),
            self.music.as_uri() + "/%2e%2e/M%C3%BAsica%20privada/Secreto.flac",
        )
        for url in urls:
            with self.subTest(url=url):
                self.assertEqual(lyrics.handle({"url": url}, self.env), EMPTY)

    def test_does_not_follow_symlinks_or_read_fifo(self):
        outside = self.root / "fuera"
        outside.mkdir()
        secret = outside / "Secreto.txt"
        secret.write_text("Privado")
        (self.lyrics / "Secreto.txt").symlink_to(secret)
        (self.music / "Enlace").symlink_to(outside, target_is_directory=True)
        os.mkfifo(self.lyrics / "Bloqueo.txt")
        self.assertEqual(lyrics.handle({"title": "Secreto"}, self.env), EMPTY)
        self.assertEqual(
            lyrics.handle({"url": (self.music / "Enlace/Secreto.flac").as_uri()}, self.env),
            EMPTY,
        )
        env = {**self.env, "MNTG_LYRICS_DIR": "~/Música/Enlace"}
        self.assertEqual(lyrics.handle({"title": "Secreto"}, env), EMPTY)
        self.assertEqual(lyrics.handle({"title": "Bloqueo"}, self.env), EMPTY)

    def test_invalid_or_oversized_content_and_valid_fallback(self):
        path = self.lyrics / "Artista - Título.txt"
        request = {"artist": "Artista", "title": "Título"}
        for invalid in (b"\xff", b"a" * (lyrics.MAX_BYTES + 1)):
            with self.subTest(size=len(invalid)):
                path.write_bytes(invalid)
                self.assertEqual(lyrics.handle(request, self.env), ERROR)
        (self.lyrics / "Título.txt").write_text("Letra")
        self.assertEqual(lyrics.handle(request, self.env)["state"], "ready")

    def test_track_cannot_be_its_own_lyrics_file(self):
        track = self.lyrics / "Título.txt"
        track.write_text("Mismo archivo")
        request = {"title": "Título", "url": track.as_uri()}
        self.assertEqual(lyrics.handle(request, self.env), EMPTY)

    def test_repeated_timestamps_cannot_expand_into_unbounded_text(self):
        content = "[00:01]" * 1025 + "a" * 1024
        (self.lyrics / "Título.lrc").write_text(content)
        self.assertEqual(lyrics.handle({"title": "Título"}, self.env), ERROR)
