"""Control privado de grabación para la sesión Wayland de MNTG."""
import argparse
import ctypes
from datetime import datetime
import fcntl
import json
import os
from pathlib import Path
import re
import select
import signal
import socket
import subprocess
import sys
import time
from uuid import uuid4

import actions
import capture_prefs

ENDPOINT = "mntg-recording.sock"
STATE = "mntg-recording.json"
RECORDER = "/usr/bin/gpu-screen-recorder"
SLURP = "/usr/bin/slurp"
HYPRCTL = "/usr/bin/hyprctl"
# cycle.child() espera 18 s a los procesos "serve": debe superar este plazo.
STOP_TIMEOUT = 15
ACTIONS = ("serve", "status", "toggle", "toggle-audio", "toggle-region", "stop", "bar-ready")
PR_SET_PDEATHSIG = 1
LIBC = ctypes.CDLL(None, use_errno=True)


def start_child(argv, env, **kwargs):
    parent = os.getpid()

    def stop_if_parent_dies():
        if LIBC.prctl(PR_SET_PDEATHSIG, signal.SIGINT, 0, 0, 0) or os.getppid() != parent:
            os._exit(1)

    return subprocess.Popen(argv, env=env, start_new_session=True, umask=0o077,
                            preexec_fn=stop_if_parent_dies, **kwargs)


def notify(env, title, body, folder, target=""):
    try:
        actions.send_notice(title, body, folder, env=env, target=target)
    except OSError as error:
        print(f"Grabación: no se pudo avisar ({error})", file=sys.stderr)


def focused_monitor(env):
    result = subprocess.run([HYPRCTL, "-j", "monitors"], env=env, check=True,
                            capture_output=True, text=True, timeout=1)
    for monitor in json.loads(result.stdout):
        name = monitor.get("name")
        if monitor.get("focused") and isinstance(name, str) and re.fullmatch(r"[\w.-]+", name):
            return name
    raise RuntimeError("Hyprland no informó un monitor activo")


def region_arg(geometry):
    match = re.fullmatch(r"(-?\d+),(-?\d+) ([1-9]\d*)x([1-9]\d*)", geometry.strip())
    if match is None:
        raise RuntimeError("El selector devolvió una región inválida")
    x, y, width, height = match.groups()
    return f"{width}x{height}+{x}+{y}"


def bar_pidfd(pid, env):
    keys = ("XDG_RUNTIME_DIR", "WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE")
    if pid <= 0 or any(not env.get(key) for key in keys):
        raise RuntimeError("Se requiere el PID de Quickshell de esta sesión")
    fd = os.pidfd_open(pid)
    try:
        path = Path("/proc") / str(pid)
        expected = (f"{key}={env[key]}".encode() for key in keys)
        arguments = (path / "environ").read_bytes().split(b"\0")
        if (path.stat().st_uid != os.getuid()
                or (path / "exe").resolve(strict=True).name not in {"qs", "quickshell"}
                or not all(value in arguments for value in expected)
                or select.select([fd], [], [], 0)[0]):
            raise RuntimeError("El PID no corresponde a Quickshell de esta sesión")
    except Exception:
        os.close(fd)
        raise
    return fd


class Recording:
    def __init__(self, env):
        self.env = env
        self.root = Path(env["XDG_RUNTIME_DIR"])
        self.bar = None
        self.process = None
        self.phase = "idle"
        self.audio = False
        self.pending = None
        self.output = None
        self.error = None
        self.folder = None
        self.started = None

    def directory(self):
        """MNTG_RECORD_DIR manda; si es el valor por defecto, manda Ajustes."""
        location = self.env.get("MNTG_RECORD_DIR")
        if location and location == self.env.get("MNTG_RECORD_DIR_DEFAULT"):
            chosen = capture_prefs.folder(self.env, capture_prefs.load(self.env)["recordDir"])
            if chosen:
                try:
                    chosen.mkdir(parents=True, exist_ok=True)
                except OSError as error:
                    raise RuntimeError(f"La carpeta de grabaciones de Ajustes no sirve: {error}")
                return str(chosen)
        return location

    def status(self):
        return {
            "active": self.phase in {"recording", "stopping"},
            "phase": self.phase,
            "audio": self.audio,
            "started": self.started,
            "output": str(self.output) if self.output else None,
            "error": self.error,
        }

    def publish(self):
        temporary = self.root / f"{STATE}.tmp"
        temporary.write_text(json.dumps(self.status()) + "\n", encoding="utf-8")
        temporary.replace(self.root / STATE)

    def bar_alive(self):
        return self.bar is not None and not select.select([self.bar], [], [], 0)[0]

    def register_bar(self, pid):
        fd = bar_pidfd(pid, self.env)
        if self.bar is not None:
            os.close(self.bar)
        self.bar = fd

    def start(self, action):
        if not self.bar_alive():
            raise RuntimeError("La barra de MNTG no está disponible")
        location = self.directory()
        if not location or not Path(location).is_dir():
            raise RuntimeError("MNTG no tiene un directorio de grabación configurado")
        self.folder = Path(location)
        self.error = None
        self.output = None
        self.audio = action == "toggle-audio"
        if action == "toggle-region":
            self.process = start_child([SLURP], self.env, stdout=subprocess.PIPE, text=True)
            self.phase = "selecting"
            self.publish()
        else:
            self.capture(["-w", focused_monitor(self.env)])

    def capture(self, source):
        if not self.bar_alive():
            raise RuntimeError("La barra de MNTG dejó de estar disponible")
        name = f"Grabación {datetime.now():%Y-%m-%d %H.%M.%S} {uuid4().hex}"
        directory = self.folder
        self.output = directory / f"{name}.mp4"
        self.pending = directory / f".{name}.partial"
        arguments = [RECORDER, *source, "-c", "mp4"]
        if self.audio:
            arguments += ["-a", "default_output"]
        self.phase = "recording"
        self.started = time.time()
        self.publish()
        self.process = start_child([*arguments, "-o", str(self.pending)], self.env)

    def complete(self, error=None):
        attempted = self.pending is not None
        if attempted:
            error = self.keep(error)
        self.pending = None
        self.process = None
        self.phase = "idle"
        self.audio = False
        self.started = None
        self.error = error
        self.publish()
        self.announce(attempted)

    def announce(self, attempted):
        folder = str(self.folder or "")
        if self.error is not None:
            title = "Grabación incompleta" if self.output else "La grabación falló"
            body = self.error
        elif attempted and self.output and capture_prefs.load(self.env)["notify"]:
            title, body = "Grabación guardada", str(self.output)
        else:
            return
        video = ""
        if self.output:
            folder = str(self.output.parent)
            # Un parcial que no se pudo renombrar no se ofrece para abrir.
            if self.output.suffix == ".mp4" and self.output.is_file():
                video = str(self.output)
        notify(self.env, title, body, folder if folder and Path(folder).is_dir() else "", video)

    def keep(self, error):
        """Publica el archivo parcial; nunca elimina una grabación con contenido."""
        target, self.output = self.output, None
        try:
            size = self.pending.stat().st_size
        except FileNotFoundError:
            return error or "GPU Screen Recorder no creó el archivo"
        except OSError as failure:
            return f"{error or failure}. Revise {self.pending}"
        if size == 0:
            try:
                self.pending.unlink()
            except OSError as failure:
                print(f"Grabación: {failure}", file=sys.stderr)
            return error or "GPU Screen Recorder devolvió un archivo vacío"
        if error is not None:
            target = target.with_name(f"{target.stem} (incompleta){target.suffix}")
        try:
            self.pending.rename(target)
        except OSError as failure:
            target = self.pending
            error = f"{error + '. ' if error else ''}No se pudo renombrar ({failure})"
        self.output = target
        return None if error is None else f"{error}. Grabación conservada en {target}"

    def tick(self):
        if self.process is None:
            return
        if not self.bar_alive():
            self.stop()
            return
        code = self.process.poll()
        if code is None:
            return
        if self.phase == "selecting":
            geometry, _ = self.process.communicate()
            self.process = None
            if code != 0:
                self.complete(None if code == 1 else f"El selector de región terminó ({code})")
                return
            try:
                self.capture(["-w", "region", "-region", region_arg(geometry)])
            except (OSError, RuntimeError) as error:
                self.complete(str(error))
        else:
            self.complete(f"GPU Screen Recorder terminó antes de detener la grabación ({code})")

    def stop(self):
        if self.process is None:
            return
        process = self.process
        selecting = self.phase == "selecting"
        error = None
        if not selecting:
            self.phase = "stopping"
            try:
                self.publish()
            except OSError as failure:
                print(f"Grabación: {failure}", file=sys.stderr)
        try:
            process.send_signal(signal.SIGTERM if selecting else signal.SIGINT)
            code = process.wait(timeout=STOP_TIMEOUT)
            if code != 0 and not selecting:
                error = f"GPU Screen Recorder no finalizó correctamente ({code})"
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
            if not selecting:
                error = "GPU Screen Recorder no finalizó en el plazo establecido"
        finally:
            if selecting:
                process.stdout.close()
            self.complete(error)

    def handle(self, request):
        action = request[0]
        if action == "bar-ready" and len(request) == 2:
            self.register_bar(int(request[1]))
        elif action == "stop":
            self.stop()
        elif action in {"toggle", "toggle-audio", "toggle-region"}:
            if self.process is not None:
                self.stop()
            else:
                try:
                    self.start(action)
                except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as error:
                    self.complete(str(error))
                    raise
        else:
            raise RuntimeError("Acción de grabación inválida")

    def close(self):
        try:
            self.stop()
        finally:
            if self.bar is not None:
                os.close(self.bar)


def serve(env):
    recording = Recording(env)
    endpoint = recording.root / ENDPOINT
    with (recording.root / f"{ENDPOINT}.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        endpoint.unlink(missing_ok=True)
        with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as server:
            server.bind(str(endpoint))
            server.listen()
            server.settimeout(.15)
            closing = False

            def shutdown(sig, frame):
                nonlocal closing
                closing = True

            previous = {sig: signal.signal(sig, shutdown) for sig in
                        (signal.SIGTERM, signal.SIGINT, signal.SIGHUP)}
            try:
                recording.publish()
                while not closing:
                    recording.tick()
                    try:
                        client, _ = server.accept()
                    except TimeoutError:
                        continue
                    with client:
                        client.settimeout(.3)
                        try:
                            request = client.recv(256).decode().split()
                            if not request or closing:
                                continue
                            recording.handle(request)
                            reply = ""
                        except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as error:
                            reply = str(error)
                        try:
                            client.send((reply + "\n").encode())
                        except OSError:
                            continue
            finally:
                try:
                    recording.close()
                finally:
                    endpoint.unlink(missing_ok=True)
                    for sig, handler in previous.items():
                        signal.signal(sig, handler)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=ACTIONS)
    parser.add_argument("pid", type=int, nargs="?")
    args = parser.parse_args(argv)
    if (args.action == "bar-ready") != (args.pid is not None):
        parser.error("bar-ready requiere el PID de Quickshell")
    try:
        root = Path(os.environ["XDG_RUNTIME_DIR"])
        if args.action == "serve":
            serve(os.environ)
        elif args.action == "status":
            state = root / STATE
            try:
                print(state.read_text(encoding="utf-8"), end="")
            except FileNotFoundError:
                print(json.dumps(Recording(os.environ).status()))
        else:
            with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as client:
                client.settimeout(STOP_TIMEOUT + 5)
                client.connect(str(root / ENDPOINT))
                command = args.action if args.pid is None else f"{args.action} {args.pid}"
                client.send(command.encode())
                packet = client.recv(4096)
                if not packet:
                    raise RuntimeError("El controlador cerró antes de confirmar la acción")
                reply = packet.decode().strip()
                if reply:
                    raise RuntimeError(reply)
        return 0
    except (KeyError, OSError, RuntimeError) as error:
        print(f"Grabación: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
