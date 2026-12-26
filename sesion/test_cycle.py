import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch

import cycle
import supervisor as s


# Sin acceso al hyprctl real, al bus de usuario ni al clipboard de la sesión.
FAKE = """
import os, socket, subprocess, time
from pathlib import Path
os.environ.update(WAYLAND_DISPLAY="wayland-1", HYPRLAND_INSTANCE_SIGNATURE="test_1")
root = Path.cwd()
events = root / "hypr/test_1"
events.mkdir(parents=True)
sockets = []
for path in (root / "wayland-1", events/".socket.sock", events/".socket2.sock"):
    sock = socket.socket(socket.AF_UNIX)
    sock.bind(str(path))
    sock.listen()
    sockets.append(sock)
subprocess.run(["/usr/bin/python3", "-I", os.environ["MNTG_READY"]], check=True)
for _ in range(250):
    if all((root/name).exists() for name in ("text", "image", "hyprmoncfg.writer.lock")):
        break
    time.sleep(.02)
else:
    raise SystemExit(90)
raise SystemExit(23)
"""


class Cycle(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.enterContext(patch("services.optional", return_value=[]))
        self.base = Path(tmp.name)
        self.env = s.environment(self.base)
        self.env["PATH"] = tmp.name
        self.script("hyprctl", 'echo "[]"')
        self.paste = self.script("paste", 'echo "$$" > "$2"; exec /usr/bin/sleep 20')
        cycle.stage(self.env, s.CONFIG, self.base / "profiles")

    def script(self, name, body):
        path = self.base / name
        path.write_text("#!/bin/sh\n" + body + "\n")
        path.chmod(0o700)
        return str(path)

    def test_private_include(self):
        root = Path(self.env["HYPRLAND_CONFIG"])
        self.assertTrue(root.is_relative_to(self.base))
        self.assertIn("hyprmoncfg-monitors.lua", root.read_text().splitlines()[-1])
        s.verify(self.env)

    def test_instance_rejected(self):
        for signature in ("test", "../test", "", None):
            with self.assertRaises(RuntimeError):
                cycle.instance(self.env, json.dumps({"WAYLAND_DISPLAY": "wayland-1",
                                                    "HYPRLAND_INSTANCE_SIGNATURE": signature}))

    def test_socket_owner(self):
        with socket.socket(socket.AF_UNIX) as server:
            endpoint = self.base / "other.sock"
            server.bind(str(endpoint))
            server.listen()
            with self.assertRaisesRegex(RuntimeError, "otra instancia"):
                cycle.confirm_daemon(endpoint, Mock(pid=-1))

    def test_start_failure(self):
        with patch.object(cycle, "COMPOSITOR", ["/usr/bin/false"]), self.assertRaises(RuntimeError):
            cycle.launch(self.env)
        self.assertFalse((self.base / "hyprmoncfg.writer.lock").exists())

    def test_daemon_failure(self):
        with patch.object(cycle, "COMPOSITOR", ["/usr/bin/python3", "-c", FAKE]), \
             patch.object(cycle, "MONITOR", "/usr/bin/false"), self.assertRaisesRegex(RuntimeError, "daemon"):
            cycle.launch(self.env)

    def test_supervisor_term(self):
        # La señal se envía dentro de un intérprete de prueba independiente.
        code = """
import os, signal, sys
import cycle
with cycle.signals(), cycle.child(["/usr/bin/sleep", "15"], os.environ) as proc:
    print(proc.pid, flush=True)
    os.kill(os.getpid(), signal.SIGTERM)
"""
        result = subprocess.run(["/usr/bin/python3", "-B", "-c", code], env=self.env,
                                cwd=Path(__file__).parent, capture_output=True, timeout=5)
        self.assertEqual(result.returncode, 143, result.stderr)
        with self.assertRaises(ProcessLookupError):
            os.kill(int(result.stdout), 0)

    def test_native_without_daemon(self):
        for key in ("MNTG_PROFILES", "HYPRMONCFG_MONITORS_CONF"):
            self.env.pop(key)
        fake = FAKE.replace(', "hyprmoncfg.writer.lock"', '')
        with patch.object(cycle, "COMPOSITOR", ["/usr/bin/python3", "-c", fake]), \
             patch.object(cycle, "MONITOR", "/nonexistent"), patch.object(cycle, "PASTE", self.paste):
            self.assertEqual(cycle.launch(self.env), 23)
        self.assertFalse((self.base / "hyprmoncfg.writer.lock").exists())

    def test_power_daemon_restarts_are_bounded(self):
        for key in ("MNTG_PROFILES", "HYPRMONCFG_MONITORS_CONF"):
            self.env.pop(key)
        fake = FAKE.replace(', "hyprmoncfg.writer.lock"', '').replace(
            "raise SystemExit(23)", "time.sleep(1)\nraise SystemExit(23)")
        power = [self.script("power", 'echo x >> "$1"; exit 1'), str(self.base / "starts")]
        with patch.object(cycle, "COMPOSITOR", ["/usr/bin/python3", "-c", fake]), \
             patch.object(cycle, "PASTE", self.paste), patch.object(cycle, "RESTART_DELAY", .05), \
             patch.object(cycle, "RESTART_LIMIT", 2), \
             patch("energy.optional", return_value=[power]):
            self.assertEqual(cycle.launch(self.env), 23)
        self.assertEqual((self.base / "starts").read_text().split(), ["x"] * 3)

    def test_real_daemon_private_socket_and_cleanup(self):
        with patch.object(cycle, "COMPOSITOR", ["/usr/bin/python3", "-c", FAKE]), \
             patch.object(cycle, "PASTE", self.paste):
            self.assertEqual(cycle.launch(self.env), 23)
        self.assertFalse((self.base / "hyprmoncfgd.sock").exists())
        for mime in ("image", "text"):
            with self.assertRaises(ProcessLookupError):
                os.kill(int((self.base / mime).read_text()), 0)
