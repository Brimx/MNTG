import os
import subprocess
import unittest
from unittest.mock import patch

import actions as a


class Actions(unittest.TestCase):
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
        self.assertEqual(run.call_args_list[0].kwargs["input"], b"png")
        self.assertEqual(run.call_args_list[1].args[0][:3], ["notify-send", "-a", "MNTG"])

    @patch("subprocess.run")
    def test_region_passes_window_boxes_to_slurp(self, run):
        boxes = b"10,20 300x200\n"
        with patch.object(a, "window_boxes", return_value=boxes), \
                patch.object(a, "output", side_effect=[b"10,20 300x200", b"png"]) as read, \
                patch("shutil.which", return_value=None):
            a.perform("region")
            self.assertEqual(read.call_args_list[0].kwargs["data"], boxes)
        self.assertEqual(run.call_args.kwargs["input"], b"png")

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
