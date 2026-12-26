import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import actions as a


class Actions(unittest.TestCase):
    def setUp(self):
        # Ninguna prueba escribe en la carpeta real ni lanza el aviso en segundo plano.
        self.folder = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.config = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.dict(os.environ, {"MNTG_SCREENSHOT_DIR": str(self.folder),
                                                  "XDG_CONFIG_HOME": str(self.config)}))
        self.popen = self.enterContext(patch.object(a.subprocess, "Popen"))

    @patch("subprocess.run")
    def test_gamebar_only_opens_drawer(self, run):
        with patch.dict(os.environ, {"MNTG_SHELL": "/tmp/private shell"}, clear=True):
            a.perform("gamebar")
        run.assert_called_once_with(["qs", "ipc", "-p", "/tmp/private shell", "call",
                                     "drawers", "toggle", "gamebar"], check=True, timeout=5)

    @patch("subprocess.run")
    def test_active_player(self, run):
        with patch.object(a, "output", side_effect=[b"one\ntwo\n", b"Paused", b"Playing"]):
            a.perform("seek-backward")
        self.assertEqual(run.call_args.args[0], ["playerctl", "-p", "two", "position", "5-"])

    @patch("subprocess.run")
    def test_overview_targets_configured_shell(self, run):
        shell = "/tmp/MNTG session/quickshell"
        command = ["qs", "ipc", "-p", shell, "call", "overview", "toggle"]
        run.side_effect = subprocess.CalledProcessError(1, command)
        with patch.dict(os.environ, {"MNTG_SHELL": shell}, clear=True):
            with self.assertRaises(subprocess.CalledProcessError):
                a.perform("overview")
        run.assert_called_once_with(command, check=True, timeout=5)

    @patch("subprocess.run")
    def test_overview_without_shell_skips_ipc(self, run):
        for env in ({}, {"MNTG_SHELL": ""}):
            with self.subTest(env=env), patch.dict(os.environ, env, clear=True):
                a.perform("overview")
        run.assert_not_called()

    @patch("subprocess.run")
    def test_no_write_on_empty_or_cancel(self, run):
        with patch.object(a, "window_boxes", return_value=b""), \
                patch.object(a, "output", side_effect=[b"0,0 10x10", b"png", b" \n"]):
            a.perform("ocr")
        with patch.object(a, "window_boxes", return_value=b""), \
                patch.object(a, "output", return_value=b""):
            a.perform("region")
        run.assert_not_called()

    @patch("subprocess.run")
    def test_screenshot(self, run):
        with patch.object(a, "output", side_effect=[b'[{"name":"DP-4","focused":true}]', b"png"]) as read, \
                patch("shutil.which", return_value="/usr/bin/notify-send"):
            a.perform("screenshot")
            self.assertEqual(read.call_args.args, ("grim", "-o", "DP-4", "-"))
        self.assertEqual(run.call_args.kwargs["input"], b"png")
        run.assert_called_once()
        saved, = self.folder.iterdir()
        self.assertEqual(saved.read_bytes(), b"png")
        argv = self.popen.call_args.args[0]
        self.assertEqual(argv[3:5], ["notice", "Captura copiada"])
        self.assertEqual(argv[-2:], [str(self.folder.resolve()), str(saved.resolve())])
        self.assertTrue(self.popen.call_args.kwargs["start_new_session"])

    @patch("subprocess.run")
    def test_screenshot_reports_save_failure(self, run):
        with patch.object(a, "output", side_effect=[b'[{"name":"DP-4","focused":true}]', b"png"]), \
                patch.object(a, "save_screenshot", side_effect=OSError("sin espacio")), \
                patch("shutil.which", return_value="/usr/bin/notify-send"):
            a.perform("screenshot")
        self.assertIn("sin espacio", run.call_args.args[0][-1])
        self.popen.assert_not_called()

    @patch("subprocess.run")
    def test_ocr_copies_text_without_saving_image(self, run):
        with patch.object(a, "window_boxes", return_value=b""), \
                patch.object(a, "output", side_effect=[b"0,0 10x10", b"png", b"texto\n"]), \
                patch("shutil.which", return_value="/usr/bin/notify-send"):
            a.perform("ocr")
        self.assertEqual(list(self.folder.iterdir()), [])
        self.popen.assert_not_called()

    def test_screenshot_names_never_overwrite(self):
        now = a.datetime(2026, 12, 25, 10, 0, 0)
        with patch.object(a, "datetime") as clock:
            clock.now.return_value = now
            first, second = a.save_screenshot(b"uno"), a.save_screenshot(b"dos")
        self.assertEqual(second.name, "Captura 2026-12-25 10.00.00 (2).png")
        self.assertEqual(first.read_bytes(), b"uno")

    def test_screenshot_directory_follows_xdg_pictures(self):
        with patch.dict(os.environ, {"HOME": str(self.folder)}, clear=True):
            with patch.object(a, "output", return_value=b"/srv/fotos\n"):
                self.assertEqual(a.screenshot_directory(), Path("/srv/fotos/Capturas"))
            with patch.object(a, "output", return_value=f"{self.folder}\n".encode()):
                self.assertEqual(a.screenshot_directory(), self.folder / "Pictures" / "Capturas")

    def prefs(self, **values):
        (self.config / "mntg").mkdir(exist_ok=True)
        (self.config / "mntg" / "capture.json").write_text(json.dumps(values), encoding="utf-8")

    def screenshot(self):
        with patch.object(a, "output", side_effect=[b'[{"name":"DP-4","focused":true}]', b"png"]), \
                patch("shutil.which", return_value="/usr/bin/tool"), patch("subprocess.run"):
            a.perform("screenshot")

    def test_copy_only_saves_nothing_and_can_stay_silent(self):
        self.prefs(save=False, notify=False)
        self.screenshot()
        self.assertEqual(list(self.folder.iterdir()), [])
        self.popen.assert_not_called()

    def test_auto_edit_opens_swappy_with_file_or_bytes(self):
        self.prefs(notify=False, edit=True)
        self.screenshot()
        saved, = self.folder.iterdir()
        self.assertEqual(self.popen.call_args.args[0], ("swappy", "-f", str(saved.resolve())))
        self.prefs(save=False, notify=False, edit=True)
        self.screenshot()
        self.assertEqual(self.popen.call_args.args[0], ["swappy", "-f", "-"])
        self.popen.return_value.stdin.write.assert_called_once_with(b"png")

    def test_saved_folder_applies_but_environment_wins(self):
        chosen = str(self.folder / "elegida")
        self.prefs(screenshotDir=chosen)
        self.assertEqual(a.screenshot_directory(), self.folder)
        del os.environ["MNTG_SCREENSHOT_DIR"]
        self.assertEqual(a.screenshot_directory(), Path(chosen))

    def notice(self, reply, clock=(0, 1), image="/tmp/Imágenes/a.png", target=""):
        done = subprocess.CompletedProcess([], 0, stdout=reply)
        with patch.object(a.subprocess, "run", return_value=done) as run, \
                patch.object(a.time, "monotonic", side_effect=list(clock)):
            a.notice("Título", "Cuerpo", "/tmp/Imágenes", image, target)
        return run

    def test_notice_buttons_run_their_action(self):
        run = self.notice("7\nedit\n")
        argv = run.call_args_list[0].args[0]
        self.assertIn("string:image-path:file:///tmp/Im%C3%A1genes/a.png", argv)
        self.assertIn("folder=Abrir carpeta", argv)
        self.assertEqual(run.call_args_list[0].kwargs["timeout"], a.NOTICE_TIMEOUT + 15)
        self.assertEqual(self.popen.call_args.args[0], ("swappy", "-f", "/tmp/Imágenes/a.png"))
        self.notice("7\nfolder\n")
        self.assertEqual(self.popen.call_args.args[0], ("xdg-open", "/tmp/Imágenes"))

    def test_notice_default_action_opens_capture_or_video(self):
        run = self.notice("7\ndefault\n")
        argv = run.call_args_list[0].args[0]
        self.assertIn("default=Abrir", argv)
        self.assertEqual(self.popen.call_args.args[0], ("xdg-open", "/tmp/Imágenes/a.png"))
        run = self.notice("7\ndefault\n", image="", target="/tmp/Vídeos/a.mp4")
        argv = run.call_args_list[0].args[0]
        self.assertIn("default=Abrir", argv)
        self.assertIn("folder=Abrir carpeta", argv)
        self.assertNotIn("edit=Editar", argv)
        self.assertEqual(self.popen.call_args.args[0], ("xdg-open", "/tmp/Vídeos/a.mp4"))
        # Sin archivo no hay acción principal.
        run = self.notice("7\n", image="")
        self.assertNotIn("default=Abrir", run.call_args_list[0].args[0])

    def test_send_notice_passes_the_target_to_the_waiting_process(self):
        a.send_notice("Título", "Cuerpo", "/tmp", target="/tmp/a.mp4")
        argv = self.popen.call_args.args[0]
        self.assertEqual(argv[3:], ["notice", "Título", "Cuerpo", "/tmp", "", "/tmp/a.mp4"])

    def test_notice_removes_dead_buttons_only_after_timeout(self):
        dismissed = self.notice("7\n")
        self.assertEqual(dismissed.call_count, 1)
        expired = self.notice("7\n", clock=(0, a.NOTICE_TIMEOUT + 1))
        replace = expired.call_args.args[0]
        self.assertEqual(replace[replace.index("-r") + 1], "7")
        self.assertNotIn("-A", replace)
        self.popen.assert_not_called()

    @patch("subprocess.run")
    def test_region_passes_window_boxes_to_slurp(self, run):
        boxes = b"10,20 300x200\n"
        with patch.object(a, "window_boxes", return_value=boxes), \
                patch.object(a, "output", side_effect=[b"10,20 300x200", b"png"]) as read, \
                patch("shutil.which", return_value=None):
            a.perform("region")
            self.assertEqual(read.call_args_list[0].kwargs["data"], boxes)
        self.assertEqual(run.call_args.kwargs["input"], b"png")
        self.popen.assert_not_called()

    def test_cancel_stops_overlay(self):
        with patch("subprocess.Popen") as popen, patch("time.sleep"), patch.object(
                a, "capture", side_effect=subprocess.CalledProcessError(1, "slurp")):
            overlay = popen.return_value.__enter__.return_value
            overlay.poll.return_value = None
            with self.assertRaises(subprocess.CalledProcessError):
                a.perform("freeze")
            overlay.terminate.assert_called_once()

    @patch("subprocess.run")
    def test_unknown_action(self, run):
        with self.assertRaises(KeyError):
            a.perform("unlisted")
        run.assert_not_called()
