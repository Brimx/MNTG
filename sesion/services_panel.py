"""Control de auxiliares enumerados en el supervisor privado de MNTG."""
from contextlib import ExitStack, contextmanager
import json
import os
from pathlib import Path
import socket
import stat

from launcher import _atomic_json
import services

SOCKET_NAME = "services.sock"
LIMIT = 4096
ENTRIES = {
    "polkit": ("Agente de autorización", "Solicita autorización en el bus privado."),
    "mpris": ("Controles multimedia Bluetooth", "Expone reproductores a dispositivos Bluetooth."),
    "gestures": ("Gestos del panel táctil", "Aplica los gestos de MNTG en la TTY activa."),
    "monitor_watch": ("Vigía de monitores", "Recarga el compositor al conectar o desconectar salidas."),
    "audio_inhibit": ("Inhibidor de suspensión por audio", "Etiqueta ventanas con audio activo para evitar suspensión."),
}


def commands(env):
    matchers = (
        ("polkit", (services.POLKIT,)),
        ("mpris", (services.MPRIS,)),
        ("gestures", (str(services.GESTOS), "gestures")),
        ("monitor_watch", (str(services.MONITOR_WATCH), "monitor-watch")),
        ("audio_inhibit", (str(services.AUDIO_INHIBIT), "audio-inhibit")),
    )
    return {key: command for command in services.optional(env)
            for key, tokens in matchers
            if command[0] in tokens or command[-1] in tokens}


class Controller:
    def __init__(self, env, spawn, catalog=None):
        self.env = env
        self.spawn = spawn
        self.catalog = commands(env) if catalog is None else catalog
        self.path = Path(env.get("MNTG_SERVICE_PREFS") or
                         Path(env["XDG_CONFIG_HOME"]) / "mntg" / "session-services.json")
        self.children = {}
        self.autostart = dict.fromkeys(ENTRIES, True)
        self.preference_error = ""
        self.command_error = ""
        try:
            with self.path.open(encoding="utf-8") as source:
                stored = json.loads(source.read(LIMIT))
            if (not isinstance(stored, dict) or stored.get("version") != 1
                    or not isinstance(stored.get("entries"), dict)
                    or any(type(value) is not bool for value in stored["entries"].values())):
                raise ValueError()
            self.autostart.update({key: value for key, value in stored["entries"].items() if key in ENTRIES})
        except FileNotFoundError:
            pass
        except (OSError, ValueError):
            self.preference_error = "No se pudieron leer las preferencias de autoinicio."

    def running(self, key):
        return key in self.children and self.children[key][0].poll() is None

    def start(self, key):
        if self.running(key):
            return
        self.stop(key)
        with ExitStack() as stack:
            process = stack.enter_context(self.spawn(self.catalog[key], self.env))
            if process.poll() is not None:
                raise OSError("El proceso terminó al iniciar")
            self.children[key] = (process, stack.pop_all())

    def stop(self, key):
        if key in self.children:
            self.children[key][1].close()
            del self.children[key]

    def close(self):
        with ExitStack() as cleanup:
            for key in self.children:
                cleanup.callback(self.stop, key)

    def boot(self):
        for key in self.catalog:
            if self.autostart[key]:
                try:
                    self.start(key)
                except OSError:
                    self.command_error = "No se pudo iniciar: " + ENTRIES[key][0] + "."

    def snapshot(self, error=""):
        return {"available": True, "entries": [
            {"id": key, "title": title, "detail": detail, "installed": key in self.catalog,
             "running": self.running(key), "autostart": self.autostart[key]}
            for key, (title, detail) in ENTRIES.items()],
            "error": error or self.command_error or self.preference_error,
            "autostartWritable": not self.preference_error}

    def request(self, data):
        action = data.get("action")
        if action == "list":
            return self.snapshot()
        key = data.get("id")
        if not isinstance(key, str) or key not in self.catalog:
            return self.snapshot("El auxiliar no está disponible en esta sesión.")
        self.command_error = ""
        try:
            if action == "start":
                self.start(key)
            elif action == "stop":
                self.stop(key)
            elif action == "autostart" and type(data.get("enabled")) is bool:
                if self.preference_error:
                    return self.snapshot()
                updated = dict(self.autostart, **{key: data["enabled"]})
                _atomic_json(self.path, {"version": 1, "entries": updated})
                self.autostart = updated
            else:
                return self.snapshot("Acción no válida.")
        except OSError:
            return self.snapshot({"start": "No se pudo iniciar el auxiliar.",
                                  "stop": "No se pudo detener el auxiliar.",
                                  "autostart": "No se pudo guardar la preferencia."}[action])
        return self.snapshot()


def endpoint(env):
    root = Path(env["XDG_RUNTIME_DIR"])
    info = root.stat()
    if (not root.is_absolute() or root.resolve() != root
            or info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o700):
        raise ValueError("Directorio de ejecución de MNTG requerido")
    return root / SOCKET_NAME


@contextmanager
def server(env):
    path = endpoint(env)
    with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as sock:
        if os.path.lexists(path):
            if not path.is_socket() or path.is_symlink():
                raise RuntimeError("El socket de servicios está ocupado")
            path.unlink()
        sock.bind(str(path))
        try:
            path.chmod(0o600)
            sock.listen(4)
            yield sock
        finally:
            path.unlink(missing_ok=True)


def serve_one(sock, controller):
    client, _ = sock.accept()
    with client:
        client.settimeout(.2)
        try:
            packet = client.recv(LIMIT + 1)
            if len(packet) > LIMIT:
                return
            data = json.loads(packet)
            if isinstance(data, dict):
                client.sendall(json.dumps(controller.request(data)).encode())
        except (OSError, ValueError):
            pass


def handle(request, env=None):
    env = os.environ if env is None else env
    if not env.get("MNTG_TEST"):
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as client:
                client.settimeout(5)
                client.connect(str(endpoint(env)))
                client.sendall(json.dumps(request).encode())
                return json.loads(client.recv(LIMIT))
        except (KeyError, OSError, ValueError):
            return {"available": False, "entries": [], "error": "El supervisor privado no responde."}
    return {"available": False, "entries": []}
