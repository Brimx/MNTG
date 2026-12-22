import json
import unittest
from types import SimpleNamespace

import audio_inhibit
import monitor_watch


class MonitorWatchTest(unittest.TestCase):
    def test_backoff_resets_on_signature_change(self):
        state = {"monitors": [{"name": "eDP-1", "width": 0, "height": 0, "disabled": False}],
                 "reloads": 0, "now": 0.0}

        def runner(argv):
            if argv[-1] == "monitors":
                return SimpleNamespace(stdout=json.dumps(state["monitors"]))
            state["reloads"] += 1
            return SimpleNamespace(stdout="")

        watcher = monitor_watch.MonitorWatch(runner=runner, clock=lambda: state["now"],
                                             cooldown=15, max_tries=3)
        self.assertIn("reload (1/3)", watcher.poll())
        state["now"] = 10
        self.assertIsNone(watcher.poll())
        state["now"] = 16
        self.assertIn("reload (2/3)", watcher.poll())
        state["now"] = 32
        self.assertIn("reload (3/3)", watcher.poll())
        state["now"] = 48
        self.assertIn("backoff", watcher.poll())
        state["now"] = 60
        self.assertIsNone(watcher.poll())
        self.assertEqual(state["reloads"], 3)
        # Un monitor nuevo/desconectado resetea el backoff.
        state["monitors"] = [{"name": "HDMI-A-1", "width": 0, "height": 1080, "disabled": False}]
        state["now"] = 61
        self.assertIn("reload (1/3)", watcher.poll())

    def test_blocked_reload_and_healthy_monitors(self):
        state = {"monitors": [{"name": "eDP-1", "width": 0, "height": 0, "disabled": False}]}
        calls = []

        def runner(argv):
            calls.append(argv)
            return SimpleNamespace(stdout=json.dumps(state["monitors"]))

        watcher = monitor_watch.MonitorWatch(runner=runner, can_reload=lambda: False)
        self.assertIsNone(watcher.poll())
        self.assertEqual(len(calls), 1)
        state["monitors"] = [{"name": "eDP-1", "width": 1920, "height": 1200, "disabled": False}]
        watcher.can_reload = lambda: True
        self.assertIsNone(watcher.poll())


class AudioInhibitTest(unittest.TestCase):
    def test_step_tags_only_new_unruled_windows_and_releases(self):
        state = {
            "pids": {100},
            "clients": [
                {"address": "0xabc", "pid": 100, "class": "spotify", "inhibitingIdle": False},
                {"address": "0xdef", "pid": 100, "class": "firefox", "inhibitingIdle": False},
                {"address": "0x123", "pid": 200, "class": "zed", "inhibitingIdle": False},
            ],
            "calls": [],
        }

        def runner(argv):
            state["calls"].append(argv)
            if argv[:3] == ["/usr/bin/pactl", "-f", "json"]:
                kind = argv[-1]
                if kind == "sink-inputs":
                    return SimpleNamespace(stdout=json.dumps([{
                        "corked": False, "mute": False,
                        "properties": {"application.process.id": "100",
                                       "application.process.binary": "spotify"}}]))
                return SimpleNamespace(stdout="[]")
            if argv[:2] == ["/usr/bin/hyprctl", "clients"]:
                return SimpleNamespace(stdout=json.dumps(state["clients"]))
            return SimpleNamespace(stdout="")

        managed = set()
        changes = audio_inhibit.step(runner, managed)
        self.assertEqual(changes, [("inhibit", "0xabc", "spotify")])
        self.assertEqual(managed, {"0xabc"})
        tag_call = state["calls"][-1]
        self.assertEqual(tag_call[0], "/usr/bin/hyprctl")
        self.assertEqual(tag_call[1], "eval")
        self.assertIn('tag = "+audio_active"', tag_call[2])
        self.assertIn('address:0xabc', tag_call[2])
        # Siguiente cycle no duplica; si deja de sonar, libera.
        state["calls"].clear()
        self.assertEqual(audio_inhibit.step(runner, managed), [])
        self.assertEqual(managed, {"0xabc"})
        state["clients"][0]["pid"] = 999
        changes = audio_inhibit.step(runner, managed)
        self.assertEqual(changes, [("release", "0xabc", "spotify")])
        self.assertEqual(managed, set())

    def test_system_binaries_and_muted_are_ignored(self):
        def runner(argv):
            if argv[-1] == "sink-inputs":
                return SimpleNamespace(stdout=json.dumps([
                    {"corked": False, "properties": {"application.process.id": "1",
                                                     "application.process.binary": "mpris-proxy"}},
                    {"corked": True, "properties": {"application.process.id": "2",
                                                    "application.process.binary": "firefox"}},
                ]))
            return SimpleNamespace(stdout="[]")

        self.assertEqual(audio_inhibit.active_audio_pids(runner), set())
        with self.assertRaises(ValueError):
            audio_inhibit.tag_window("--help", True, runner=lambda _argv: None)


if __name__ == "__main__":
    unittest.main()
