import threading
import unittest
from unittest.mock import Mock, patch

import libevdev

from adapters import gestures


class GestureTests(unittest.TestCase):
    def setUp(self):
        self.actions = []
        self.gestures = gestures.Gestures((0, 2000, 0, 1000), self.actions.append)

    def frames(self, *frames):
        for now, positions in frames:
            self.gestures.frame(now, {key: position for key, position in enumerate(positions)})

    def test_edge_taps_and_debounce(self):
        self.frames((0, [(40, 500)]), (100, []),
                    (150, [(1000, 30)]), (220, []),
                    (500, [(1000, 30)]), (560, []),
                    (1000, [(1000, 970)]), (1100, []),
                    (1500, [(1960, 600)]), (1550, []))
        self.assertEqual(self.actions, ["mute", "overview", "play-pause"])

    def test_top_tap_dispatches_overview_to_configured_shell(self):
        shell = "/tmp/mntg/quickshell"
        done = threading.Event()
        with patch.dict(gestures.os.environ, MNTG_SHELL=shell), patch.object(
                gestures, "active_tty", return_value=True), patch.object(
                gestures.subprocess, "run", side_effect=lambda *args, **kwargs: done.set()) as run:
            self.gestures.emit = gestures.dispatcher()
            self.frames((0, [(1000, 30)]), (100, []))
            self.assertTrue(done.wait(1))
        run.assert_called_once_with(
            ["qs", "ipc", "-p", shell, "call", "overview", "toggle"], check=True, timeout=5,
        )

    def test_slides_in_both_directions(self):
        for zone, start, engage, forward, reverse, expected in (
            ("left", (40, 600), (40, 550), (40, 475), (40, 550),
             ["volume-up", "volume-down"]),
            ("right", (1960, 600), (1960, 550), (1960, 475), (1960, 550),
             ["brightness-up", "brightness-down"]),
            ("top", (1000, 30), (1050, 30), (1125, 30), (1050, 30),
             ["seek-forward", "seek-backward"]),
        ):
            with self.subTest(zone=zone):
                self.actions.clear()
                self.frames((0, [start]), (20, [engage]), (40, [forward]),
                            (60, [reverse]), (90, []))
                self.assertEqual(self.actions, expected)

    def test_bottom_swipe_fires_only_on_release(self):
        self.frames((0, [(1000, 970)]), (50, [(1150, 970)]))
        self.assertEqual(self.actions, [])
        self.frames((100, []), (400, [(1000, 970)]), (450, [(850, 970)]), (500, []))
        self.assertEqual(self.actions, ["next", "previous"])

    def test_slide_and_return_or_click_cannot_become_tap(self):
        self.frames((0, [(40, 500)]), (25, [(40, 450)]),
                    (50, [(40, 500)]), (100, []),
                    (500, [(1000, 30)]), (525, [(1060, 90)]),
                    (550, [(1000, 30)]), (600, []))
        self.gestures.frame(700, {0: (40, 500)})
        self.gestures.frame(750, {0: (40, 500)}, click=True)
        self.gestures.frame(800, {})
        self.assertEqual(self.actions, [])

    def test_four_fingers_require_overlap_and_each_must_stay_in_center(self):
        center = [(500 + 100 * slot, 300) for slot in range(4)]
        moved = [*center[:-1], (800, 500)]
        edge = [*center[:-1], (800, 30)]
        self.gestures.frame(0, dict(enumerate(center[:3])))
        self.gestures.frame(30, dict(enumerate(center[1:], start=1)))
        self.gestures.frame(60, {})
        self.frames((0, center[:3]), (50, []),
                    (500, center), (520, moved), (550, center), (600, []),
                    (900, edge), (950, []),
                    (1200, center), (1300, []),
                    (1500, center), (1590, []),
                    (2200, center), (2300, []))
        self.assertEqual(self.actions, ["play-pause", "play-pause"])

    def test_sync_dropped_discards_contacts_until_release(self):
        device = Mock()

        def report(usec):
            return libevdev.InputEvent(libevdev.EV_SYN.SYN_REPORT, 0, 0, usec)

        def frames_before_drop():
            yield report(0)
            raise libevdev.device.EventsDroppedException()

        device.events.side_effect = [frames_before_drop(),
                                     [report(10000), report(20000), report(50000), report(90000)]]
        device.sync.return_value = iter(())
        device.value = {libevdev.EV_KEY.BTN_LEFT: 0}
        edge = {(0, 12): (40, 500)}
        with patch.object(gestures, "contacts_of", side_effect=[edge, edge, edge, {}, edge, {}]):
            gestures.read_device(device, self.gestures)
        device.sync.assert_called_once_with()
        self.assertEqual(self.actions, ["mute"])

    def test_wrong_tty(self):
        with patch.dict(gestures.os.environ, MNTG_TTY="tty2"), \
             patch.object(gestures.Path, "read_text", return_value="tty1\n"):
            self.assertFalse(gestures.active_tty())

    def test_order(self):
        done = threading.Event()
        def record(action):
            self.actions.append(action)
            if len(self.actions) == 3:
                done.set()
        with patch.object(gestures, "active_tty", return_value=True), patch.object(gestures, "perform", record):
            send = gestures.dispatcher()
            expected = ["volume-up", "volume-up", "volume-down"]
            for action in expected:
                send(action)
            self.assertTrue(done.wait(1))
            self.assertEqual(self.actions, expected)


if __name__ == "__main__":
    unittest.main()
