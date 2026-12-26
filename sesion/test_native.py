"""Binario nativo en un entorno aislado: bus privado y ejecutables falsos.

No toca /run/user, hyprlock, hypridle, la suspensión ni el grabador reales.
"""
import json
import os
from pathlib import Path
import selectors
import shutil
import signal
import socket
import subprocess
import tempfile
import time
import unittest
from unittest.mock import patch

import cycle
import hosts
import services
import services_panel
import supervisor

SESSION = Path(__file__).resolve().parent
BINARY = str(services.DAEMON)

# Sustituye a hypridle: posee ScreenSaver en el bus privado y anota las llamadas.
HYPRIDLE = """#!/usr/bin/python3
import os
from pathlib import Path
from gi.repository import Gio, GLib
root = Path(os.environ["XDG_RUNTIME_DIR"])
XML = '''<node><interface name="org.freedesktop.ScreenSaver">
<method name="Inhibit"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="u" direction="out"/></method>
<method name="UnInhibit"><arg type="u" direction="in"/></method>
<method name="GetActive"><arg type="b" direction="out"/></method></interface></node>'''
def log(line):
    with (root / "saver.log").open("a") as out:
        out.write(line + "\\n")
def call(bus, sender, path, interface, method, args, invocation):
    if method == "GetActive":
        invocation.return_value(GLib.Variant("(b)", ((root / "locked").exists(),)))
    elif method == "Inhibit":
        log("Inhibit")
        invocation.return_value(GLib.Variant("(u)", (7,)))
    else:
        log("UnInhibit %d" % args.unpack()[0])
        invocation.return_value(None)
def acquired(bus, name):
    bus.register_object("/org/freedesktop/ScreenSaver",
                        Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], call, None, None)
    log("ready")
Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.ScreenSaver", 0, acquired, None, None)
GLib.MainLoop().run()
"""

FAKES = {
    "hyprlock": 'echo "$$" >> "$XDG_RUNTIME_DIR/hyprlock.pids"; exec /usr/bin/sleep 30 >/dev/null 2>&1',
    "hyprctl": '''echo "$*" >> "$XDG_RUNTIME_DIR/hyprctl.log"
case "$*" in *monitors*) echo '[{"name":"eDP-1","focused":true,"width":1920,"height":1200}]';;
*clients*) echo '[]';; *) echo ok;; esac''',
    "pactl": 'case "$*" in subscribe) exec /usr/bin/sleep 120;; *) echo "[]";; esac',
    "busctl": '''echo "$*" >> "$XDG_RUNTIME_DIR/busctl.log"
case "$*" in *CanSuspend) echo 's "yes"';; esac''',
    "gpu-screen-recorder": '''while [ $# -gt 1 ]; do shift; done
trap 'exit 0' INT
printf video > "$1"; : > "$XDG_RUNTIME_DIR/recording.ready"
while :; do /usr/bin/sleep 0.02; done''',
    "slurp": "echo '0,0 10x10'",
}


def until(condition, message, timeout=6):
    deadline = time.monotonic() + timeout
    while not (result := condition()):
        if time.monotonic() >= deadline:
            raise AssertionError(message)
        time.sleep(.02)
    return result


def switches(pid):
    """Cambios de contexto voluntarios por hilo (nombre, tid)."""
    counts = {}
    for task in Path(f"/proc/{pid}/task").iterdir():
        fields = dict(line.split(":\t", 1) for line in (task / "status").read_text().splitlines()
                      if ":\t" in line)
        counts[fields["Name"], task.name] = int(fields["voluntary_ctxt_switches"])
    return counts


def stop(proc):
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


@unittest.skipUnless(services.native(), "bin/mntg-daemon no está compilado")
class Sandbox(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.root.chmod(0o700)
        self.fake = self.root / "bin"
        energy_dir = self.root / "energy"
        for folder in (self.fake, energy_dir, self.root / "input/sys", self.root / "input/dev",
                       self.root / "videos", self.root / "hypr/test_1"):
            folder.mkdir(parents=True)
        for name, body in FAKES.items():
            self.script(name, "#!/bin/sh\n" + body + "\n")
        self.script("hypridle", HYPRIDLE)
        (self.fake / "python3").symlink_to("/usr/bin/python3")
        self.env = {
            "HOME": str(self.root), "PATH": str(self.fake), "LANG": "C.UTF-8",
            "XDG_RUNTIME_DIR": str(self.root), "XDG_CONFIG_HOME": str(self.root / "config"),
            "DBUS_SESSION_BUS_ADDRESS": f"unix:path={self.root / 'bus'}",
            "MNTG_TEST": "1", "MNTG_TEST_BIN": str(self.fake),
            "MNTG_TEST_INPUT": str(self.root / "input"),
            "MNTG_ENERGY": "1", "MNTG_ENERGY_DIR": str(energy_dir),
            "MNTG_POWER": str(SESSION / "energy.py"),
            "MNTG_RECORD_DIR": str(self.root / "videos"),
            "MNTG_RECORDER": str(SESSION / "recording.py"),
            "MNTG_WALLPAPERS": str(self.root / "walls"),
            "MNTG_APPEARANCE_STATE": str(self.root / "appearance.json"),
            "WAYLAND_DISPLAY": "wayland-1", "HYPRLAND_INSTANCE_SIGNATURE": "test_1",
        }
        # Solo se terminan procesos que estos falsos han anotado.
        self.addCleanup(self.stop_lockers)
        events = socket.socket(socket.AF_UNIX)
        self.addCleanup(events.close)
        events.bind(str(self.root / "hypr/test_1/.socket2.sock"))
        events.listen()

    def script(self, name, text):
        path = self.fake / name
        path.write_text(text)
        path.chmod(0o700)

    def lockers(self):
        try:
            return [int(pid) for pid in (self.root / "hyprlock.pids").read_text().split()]
        except FileNotFoundError:
            return []

    def alive(self, pid):
        try:
            return "sleep" in Path(f"/proc/{pid}/cmdline").read_text() \
                or "hyprlock" in Path(f"/proc/{pid}/cmdline").read_text()
        except OSError:
            return False

    def stop_lockers(self):
        for pid in self.lockers():
            if self.alive(pid):
                os.kill(pid, signal.SIGKILL)

    def spawn(self, argv, **kwargs):
        proc = subprocess.Popen(argv, env=self.env, start_new_session=True, **kwargs)
        self.addCleanup(stop, proc)
        return proc

    def client(self, *args):
        return subprocess.run([BINARY, *args], env=self.env, capture_output=True, text=True, timeout=10)

    def read(self, name):
        try:
            return (self.root / name).read_text()
        except FileNotFoundError:
            return ""


def power_session(sandbox):
    sandbox.spawn(["/usr/bin/dbus-daemon", "--session", "--nofork", "--nopidfile",
                   "--address=" + sandbox.env["DBUS_SESSION_BUS_ADDRESS"]])
    until((sandbox.root / "bus").is_socket, "sin bus privado")
    proc = sandbox.spawn([BINARY, "energy", "--script", str(SESSION / "energy.py")])
    until(lambda: sandbox.client("energy-call", "status").returncode == 0, "daemon sin socket")
    return proc


idle = None


def setUpModule():
    """Sesión en reposo que se observa mientras corren las demás pruebas."""
    global idle
    if not services.native():
        return
    idle = Sandbox()
    idle.setUp()
    host = hosts.ServeHost([BINARY, "serve"], idle.env)
    idle.addCleanup(host.close)
    for module in hosts.MODULES:
        host.start(module)
    power = power_session(idle)
    time.sleep(.6)
    idle.before = {pid: switches(pid) for pid in (host.proc.pid, power.pid)}
    idle.since = time.monotonic()


def tearDownModule():
    if idle is not None:
        idle.doCleanups()


@unittest.skipUnless(services.native(), "bin/mntg-daemon no está compilado")
class ZIdleTest(unittest.TestCase):
    def test_idle_processes_do_not_wake(self):
        time.sleep(max(0, 5 - (time.monotonic() - idle.since)))
        self.assertEqual({pid: switches(pid) for pid in idle.before}, idle.before)


class EnergyTest(Sandbox):
    def start(self):
        proc = power_session(self)
        until(lambda: "ready" in self.read("saver.log"), "hypridle falso sin ScreenSaver")
        return proc

    def status(self):
        return json.loads(self.client("energy-call", "status").stdout)

    def test_lock_restart_and_survival(self):
        daemon = self.start()
        self.assertEqual((self.root / "mntg-energy.json").stat().st_mode & 0o777, 0o600)
        # El cliente Python que usa la shell habla el mismo protocolo.
        python = subprocess.run(["/usr/bin/python3", "-B", str(SESSION / "energy.py"), "lock"],
                                env=self.env, capture_output=True, timeout=10)
        self.assertEqual(python.returncode, 0, python.stderr)
        first, = until(self.lockers, "no se lanzó hyprlock")
        self.assertIn("input-field", self.read("energy/hyprlock.conf"))
        self.assertEqual(os.getsid(first), first)
        # No hereda sockets del daemon (ni la conexión D-Bus de la cookie).
        inherited = [os.readlink(fd) for fd in Path(f"/proc/{first}/fd").iterdir() if int(fd.name) > 2]
        self.assertEqual([link for link in inherited if link.startswith("socket:")], [])
        self.assertEqual(self.client("energy-call", "lock").returncode, 0)
        self.assertEqual(self.lockers(), [first])
        # Caída del cliente de bloqueo: relanzado acotado a tres veces.
        for count in range(2, 5):
            os.kill(self.lockers()[-1], signal.SIGKILL)
            until(lambda: len(self.lockers()) == count, "hyprlock no se relanzó")
            time.sleep(.55)
        os.kill(self.lockers()[-1], signal.SIGKILL)
        until(lambda: "repetidamente" in str(self.status()["error"]), "sin aviso de límite")
        self.assertEqual(len(self.lockers()), 4)
        self.assertEqual(self.client("energy-call", "lock").returncode, 0)
        survivor = self.lockers()[-1]
        stop(daemon)
        self.assertTrue(self.alive(survivor), "hyprlock murió con el daemon")
        self.assertFalse((self.root / "mntg-energy.sock").exists())
        self.assertFalse((self.root / "mntg-energy.json").exists())

    def test_awake_cookie_and_suspend_only_when_confirmed(self):
        self.start()
        self.assertEqual(self.client("energy-call", "awake", "30m").returncode, 0)
        self.assertTrue(self.status()["awake"])
        self.assertIsNotNone(self.status()["awake_until"])
        self.assertEqual(self.client("energy-call", "awake", "off").returncode, 0)
        self.assertEqual(self.read("saver.log").split("\n")[1:3], ["Inhibit", "UnInhibit 7"])
        bad = self.client("energy-call", "awake", "siempre")
        self.assertEqual(bad.returncode, 1)
        self.assertEqual(self.client("energy-call", "lock-suspend").returncode, 0)
        time.sleep(.6)
        self.assertNotIn("Suspend", self.read("busctl.log"))
        (self.root / "locked").touch()
        self.assertEqual(self.client("energy-call", "lock-changed").returncode, 0)
        until(lambda: "SuspendWithFlags t 1" in self.read("busctl.log"), "no suspendió")
        self.assertTrue(self.status()["locked"])

    def test_direct_lock_without_daemon(self):
        self.assertEqual(self.client("energy-call", "status").returncode, 1)
        self.assertEqual(self.lockers(), [])
        codes = {"lock": 0, "lock-suspend": 1, "external-lock": 0, "idle-lock": 0, "idle-suspend": 1}
        # Cada cliente bloquea por su cuenta; en paralelo solo para no alargar la suite.
        clients = {action: self.spawn([BINARY, "energy-call", action], stdout=subprocess.DEVNULL,
                                      stderr=subprocess.DEVNULL) for action in codes}
        self.assertEqual({action: proc.wait(10) for action, proc in clients.items()}, codes)
        self.assertEqual(len(self.lockers()), len(codes))
        self.assertNotIn("Suspend", self.read("busctl.log"))
        # Si Python no puede regenerar la configuración, se conserva y se bloquea igual.
        (self.fake / "python3").unlink()
        self.script("python3", "#!/bin/sh\nexec /usr/bin/sleep 20\n")
        (self.root / "energy/hyprlock.conf").write_text("anterior")
        started = time.monotonic()
        self.assertEqual(self.client("energy-call", "lock").returncode, 0)
        self.assertLess(time.monotonic() - started, 3.5)
        self.assertEqual(self.read("energy/hyprlock.conf"), "anterior")


class ServeTest(Sandbox):
    def setUp(self):
        super().setUp()
        self.events = self.enterContext(selectors.DefaultSelector())
        self.host = hosts.ServeHost([BINARY, "serve"], self.env, self.events)
        self.addCleanup(self.host.close)

    def bar(self):
        shutil.copy("/usr/bin/sleep", self.fake / "qs")
        return self.spawn([str(self.fake / "qs"), "30"])

    def recording(self):
        return json.loads(self.read("mntg-recording.json"))

    def test_record_and_stop_before_lock(self):
        self.host.start("recording")
        refused = self.client("record", "toggle")
        self.assertEqual(refused.returncode, 1)
        self.assertIn("barra", refused.stderr)
        bar = self.bar()
        self.assertEqual(self.client("record", "bar-ready", str(bar.pid)).returncode, 0)
        self.assertEqual(self.client("record", "toggle").returncode, 0)
        until((self.root / "recording.ready").exists, "el grabador falso no arrancó")
        self.assertTrue(self.recording()["active"])
        self.assertEqual(self.client("energy-call", "lock").returncode, 0)
        state = self.recording()
        self.assertEqual((state["active"], state["error"]), (False, None))
        self.assertEqual(Path(state["output"]).read_bytes(), b"video")

        # serve cae: se relanza, recuerda la barra y restaura sus módulos.
        (self.root / "recording.ready").unlink()
        self.host.proc.kill()
        self.assertTrue(self.events.select(3))
        self.assertEqual(self.host.exited(), -signal.SIGKILL)
        self.host.restore()
        self.assertEqual(self.client("record", "toggle").returncode, 0)
        until((self.root / "recording.ready").exists, "no grabó tras el relanzado")
        python = subprocess.run(["/usr/bin/python3", "-B", str(SESSION / "recording.py"), "stop"],
                                env=self.env, capture_output=True, timeout=10)
        self.assertEqual(python.returncode, 0, python.stderr)
        self.assertFalse(self.recording()["active"])
        (self.root / "recording.ready").unlink()
        self.assertEqual(self.client("record", "toggle").returncode, 0)
        until((self.root / "recording.ready").exists, "no volvió a grabar")
        self.host.close()
        self.assertFalse(self.recording()["active"])
        self.assertFalse((self.root / "mntg-recording.sock").exists())

    def test_panel_controls_each_module(self):
        env = dict(self.env, MNTG_SERVICE_PREFS=str(self.root / "prefs.json"))
        keys = {"gestures": "gestures", "monitor_watch": "monitor-watch", "audio_inhibit": "audio-inhibit"}
        controls = services_panel.Controller(
            env, lambda argv, variables: self.host.module(argv[-1]),
            {key: [BINARY, module] for key, module in keys.items()})
        self.addCleanup(controls.close)

        def running():
            return {row["id"] for row in controls.snapshot()["entries"] if row["running"]}

        controls.boot()
        self.assertEqual(running(), set(keys))
        pid = self.host.proc.pid
        controls.request({"action": "stop", "id": "gestures"})
        self.assertEqual(running(), {"monitor_watch", "audio_inhibit"})
        controls.request({"action": "start", "id": "gestures"})
        self.assertEqual((running(), self.host.proc.pid), (set(keys), pid))
        self.host.proc.kill()
        self.host.proc.wait()
        self.assertEqual(running(), set())
        self.host.restore()
        self.assertEqual(running(), set(keys))

    def test_panic_is_contained_and_bounded(self):
        self.env["MNTG_TEST_PANIC"] = "monitor-watch"
        self.host = hosts.ServeHost([BINARY, "serve"], self.env)
        self.addCleanup(self.host.close)
        self.host.start("audio-inhibit")
        self.host.start("monitor-watch")
        until(lambda: not self.host.running("monitor-watch"), "sin límite de reinicios")
        self.assertTrue(self.host.running("audio-inhibit"))


class PickersTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.env = {"HOME": str(self.root), "PATH": "/usr/bin", "LANG": "C.UTF-8",
                    "XDG_RUNTIME_DIR": str(self.root), "MNTG_TEST": "1", "MNTG_PICKERS_IDLE": "0.3"}
        self.events = self.enterContext(selectors.DefaultSelector())

    def pickers(self, argv):
        pickers = hosts.PickerSocket(argv, self.env, self.events)
        self.addCleanup(pickers.close)
        pickers.listen()
        return pickers

    def pump(self, condition, client=None):
        def step():
            for key, _ in self.events.select(.02):
                key.data.ready(key)
            return condition()
        until(step, "pickers no respondió")

    def ask(self):
        with socket.socket(socket.AF_UNIX) as client:
            client.settimeout(3)
            client.connect(str(self.root / hosts.PICKER_SOCKET))
            client.sendall(b'{"kind":"desconocido"}\n')
            client.setblocking(False)
            reply = []

            def answered():
                try:
                    reply.append(client.recv(4096))
                    return True
                except BlockingIOError:
                    return False
            self.pump(answered)
            return reply[0]

    def test_on_demand_and_idle_exit(self):
        pickers = self.pickers(["/usr/bin/python3", "-B", "-E", "-s", str(SESSION / "pickers.py")])
        self.assertEqual((self.root / hosts.PICKER_SOCKET).stat().st_mode & 0o777, 0o600)
        self.assertIsNone(pickers.proc)
        for _ in range(2):
            self.assertEqual(json.loads(self.ask()), {"ok": False})
            self.assertIsNotNone(pickers.proc)
            self.pump(lambda: pickers.proc is None)
            self.assertTrue((self.root / hosts.PICKER_SOCKET).is_socket())
        self.assertEqual(pickers.failures, [])

    def test_broken_start_closes_the_socket(self):
        pickers = self.pickers(["/usr/bin/false"])
        with socket.socket(socket.AF_UNIX) as client:
            client.connect(str(self.root / hosts.PICKER_SOCKET))
            self.pump(lambda: pickers.sock is None)
        self.assertEqual(len(pickers.failures), hosts.PICKER_LIMIT)
        self.assertFalse((self.root / hosts.PICKER_SOCKET).exists())


# Compositor falso: pide algo a pickers, tumba `serve` y espera su relanzado.
COMPOSITOR = """
import json, os, signal, socket, subprocess, time
from pathlib import Path
os.environ.update(WAYLAND_DISPLAY="wayland-1", HYPRLAND_INSTANCE_SIGNATURE="test_1")
root = Path.cwd()
(root / "hypr/test_1").mkdir(parents=True)
sockets = []
for path in (root / "wayland-1", root / "hypr/test_1/.socket.sock", root / "hypr/test_1/.socket2.sock"):
    sock = socket.socket(socket.AF_UNIX)
    sock.bind(str(path))
    sock.listen()
    sockets.append(sock)
subprocess.run(["/usr/bin/python3", "-I", os.environ["MNTG_READY"]], check=True)

def until(condition):
    for _ in range(300):
        if result := condition():
            return result
        time.sleep(.02)
    raise SystemExit(90)

def serve():
    for path in Path("/proc").glob("[0-9]*"):
        try:
            argv = (path / "cmdline").read_bytes().split(bytes(1))
            parent = int((path / "stat").read_text().rsplit(")", 1)[1].split()[1])
            environ = (path / "environ").read_bytes().split(bytes(1))
        except OSError:
            continue
        # Solo el de esta sesión: otras pruebas tienen su propio serve.
        ours = bytes("XDG_RUNTIME_DIR=" + str(root), "utf-8") in environ
        if ours and parent == os.getppid() and argv[1:2] == [b"serve"]:
            return int(path.name)

def recorder():
    try:
        return subprocess.run([os.environ["MNTG_DAEMON"], "record", "stop"],
                              capture_output=True, timeout=5).returncode == 0
    except OSError:
        return False

until(lambda: (root / "qs.env").exists() and (root / "mntg-pickers.sock").is_socket())
with socket.socket(socket.AF_UNIX) as client:
    client.settimeout(5)
    client.connect(str(root / "mntg-pickers.sock"))
    client.sendall(bytes('{"kind":"desconocido"}', "ascii") + bytes([10]))
    (root / "pickers.reply").write_bytes(client.recv(4096))
until(recorder)
first = until(serve)
os.kill(first, signal.SIGKILL)
until(lambda: serve() not in (None, first) and recorder())
(root / "restarted").touch()
raise SystemExit(23)
"""


@unittest.skipUnless(services.native(), "bin/mntg-daemon no está compilado")
class CycleTest(unittest.TestCase):
    def test_supervisor_wires_serve_pickers_and_shell(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        env = supervisor.environment(root)
        env["PATH"] = str(root)
        for name, body in (("hyprctl", 'echo "[]"'), ("paste", "exec /usr/bin/sleep 20"),
                           ("qs", 'echo "$MALLOC_CONF" > "$XDG_RUNTIME_DIR/qs.env"; exec /usr/bin/sleep 20')):
            (root / name).write_text("#!/bin/sh\n" + body + "\n")
            (root / name).chmod(0o700)
        env.update(MNTG_TEST="1", MNTG_TEST_BIN=str(root), MNTG_DAEMON=BINARY,
                   MNTG_SHELL=str(root), MNTG_RECORDER=str(SESSION / "recording.py"),
                   MNTG_RECORD_DIR=str(root))
        env.pop("MALLOC_CONF", None)
        cycle.stage(env, supervisor.CONFIG, None)
        with (patch("services.optional", return_value=[]),
              patch.object(cycle, "COMPOSITOR", ["/usr/bin/python3", "-c", COMPOSITOR]),
              patch.object(cycle, "PASTE", str(root / "paste")), patch.object(cycle, "QS", str(root / "qs")),
              patch.object(cycle, "RESTART_DELAY", .05), patch("audio.cleanup")):
            self.assertEqual(cycle.launch(env), 23)
        self.assertTrue((root / "restarted").exists())
        self.assertEqual(json.loads((root / "pickers.reply").read_text()), {"ok": False})
        self.assertEqual((root / "qs.env").read_text().strip(), cycle.MALLOC_CONF)
        for name in (hosts.PICKER_SOCKET, "mntg-recording.sock", "services.sock"):
            self.assertFalse((root / name).exists(), name)


if __name__ == "__main__":
    unittest.main()
