"""Pruebas simuladas. No se invocan Hyprland, Slurp ni GPU Screen Recorder."""
import json
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import MagicMock, patch

import recording


class RecordingTests(unittest.TestCase):
    def setUp(self):
        temporary = self.enterContext(tempfile.TemporaryDirectory())
        self.root = Path(temporary)
        self.recording = recording.Recording({
            "XDG_RUNTIME_DIR": temporary,
            "MNTG_RECORD_DIR": temporary,
        })
        self.bar_alive = self.enterContext(patch.object(self.recording, "bar_alive", return_value=True))
        self.monitor = self.enterContext(patch.object(recording, "focused_monitor", return_value="eDP-1"))
        self.child = self.enterContext(patch.object(recording, "start_child"))
        self.process = self.child.return_value
        self.process.poll.return_value = None
        self.process.wait.return_value = 0

    def state(self):
        return json.loads((self.root / recording.STATE).read_text())

    def test_requires_bar_and_explicit_record_directory(self):
        self.bar_alive.return_value = False
        with self.assertRaisesRegex(RuntimeError, "barra"):
            self.recording.handle(["toggle"])
        self.assertFalse(self.state()["active"])
        self.bar_alive.return_value = True
        del self.recording.env["MNTG_RECORD_DIR"]
        with self.assertRaisesRegex(RuntimeError, "directorio"):
            self.recording.handle(["toggle"])
        self.child.assert_not_called()

    def test_monitor_default_is_silent_and_file_published_on_stop(self):
        self.recording.handle(["toggle"])
        argv = self.child.call_args.args[0]
        self.assertEqual(argv[:5], [recording.RECORDER, "-w", "eDP-1", "-c", "mp4"])
        self.assertNotIn("-a", argv)
        self.assertTrue(self.state()["active"])
        output = Path(self.state()["output"])
        self.assertFalse(output.exists())
        self.recording.pending.write_bytes(b"video simulado")
        self.recording.handle(["stop"])
        self.process.send_signal.assert_called_once_with(signal.SIGINT)
        self.assertEqual(output.read_bytes(), b"video simulado")
        self.assertFalse(self.state()["active"])
        self.assertIsNone(self.state()["error"])

    def test_audio_opt_in_and_loss_of_bar_stops_recording(self):
        self.recording.handle(["toggle-audio"])
        self.assertIn("default_output", self.child.call_args.args[0])
        self.assertTrue(self.state()["audio"])
        self.recording.pending.write_bytes(b"video simulado")
        self.bar_alive.return_value = False
        self.recording.tick()
        self.process.send_signal.assert_called_once_with(signal.SIGINT)
        self.assertFalse(self.state()["active"])
        self.assertFalse(self.state()["audio"])

    def test_region_starts_after_selection(self):
        selector = MagicMock()
        selector.poll.return_value = 0
        selector.communicate.return_value = ("-1920,20 800x600\n", None)
        self.child.side_effect = [selector, self.process]
        self.recording.handle(["toggle-region"])
        self.assertEqual(self.child.call_args.args[0], [recording.SLURP])
        self.assertEqual(self.state()["phase"], "selecting")
        self.assertFalse(self.state()["active"])
        self.recording.tick()
        self.assertEqual(self.child.call_args.args[0][1:5],
                         ["-w", "region", "-region", "800x600+-1920+20"])
        self.assertTrue(self.state()["active"])
        self.assertFalse(self.state()["audio"])
        self.monitor.assert_not_called()

    def test_cancelling_region_does_not_launch_recorder(self):
        self.recording.handle(["toggle-region"])
        self.process.poll.return_value = 1
        self.process.communicate.return_value = ("", None)
        self.recording.tick()
        self.child.assert_called_once()
        self.assertEqual(self.state()["phase"], "idle")
        self.assertIsNone(self.state()["error"])

    def test_failure_discards_incomplete_file(self):
        self.recording.handle(["toggle"])
        pending = self.recording.pending
        pending.write_bytes(b"video incompleto")
        self.process.poll.return_value = 1
        self.recording.tick()
        self.assertFalse(pending.exists())
        self.assertIsNone(self.state()["output"])
        self.assertIn("(1)", self.state()["error"])

    def test_shutdown_kills_stuck_process_and_discards_output(self):
        self.recording.handle(["toggle"])
        self.process.wait.side_effect = [subprocess.TimeoutExpired("simulado", 4), -9]
        pending = self.recording.pending
        pending.write_bytes(b"video incompleto")
        self.recording.close()
        self.process.kill.assert_called_once()
        self.assertFalse(pending.exists())
        self.assertFalse(self.state()["active"])
        self.assertIn("plazo", self.state()["error"])

    def test_bar_registration_replaces_old_process_reference(self):
        with patch.object(recording, "bar_pidfd", return_value=8) as verify:
            with patch.object(recording.os, "close") as close:
                self.recording.bar = 7
                self.recording.handle(["bar-ready", "101"])
                verify.assert_called_once_with(101, self.recording.env)
                close.assert_called_once_with(7)
                self.assertEqual(self.recording.bar, 8)


class RecordingCliTests(unittest.TestCase):
    def test_private_ipc_reports_idle_and_refuses_capture_without_bar(self):
        temporary = self.enterContext(tempfile.TemporaryDirectory())
        root = Path(temporary)
        env = {"XDG_RUNTIME_DIR": temporary, "MNTG_RECORD_DIR": temporary}
        cli = [sys.executable, "-B", recording.__file__]
        controller = self.enterContext(subprocess.Popen([*cli, "serve"], env=env))
        try:
            deadline = time.monotonic() + 2
            while not (root / recording.STATE).exists():
                if controller.poll() is not None or time.monotonic() >= deadline:
                    self.fail("El controlador no publicó su estado inicial")
                time.sleep(.02)
            attempt = subprocess.run([*cli, "toggle"], env=env, text=True,
                                     capture_output=True, timeout=2)
            self.assertEqual(attempt.returncode, 1)
            self.assertIn("barra", attempt.stderr)
            status = subprocess.check_output([*cli, "status"], env=env, timeout=2)
            self.assertEqual(json.loads(status)["phase"], "idle")
            subprocess.run([*cli, "stop"], env=env, check=True, timeout=2)
        finally:
            controller.terminate()
            try:
                controller.wait(timeout=2)
            except subprocess.TimeoutExpired:
                controller.kill()
                controller.wait()
        self.assertFalse((root / recording.ENDPOINT).exists())


if __name__ == "__main__":
    unittest.main()
