"""Residentes a cargo del supervisor: `mntg-daemon serve` y pickers bajo demanda."""
from contextlib import contextmanager, suppress
import os
from pathlib import Path
import selectors
import signal
import socket
import subprocess
import time

MODULES = ("recording", "gestures", "monitor-watch", "audio-inhibit")
REPLY_TIMEOUT = 5
# `serve` puede estar finalizando una grabación (15 s).
STOP_TIMEOUT = 18
PICKER_SOCKET = "mntg-pickers.sock"
PICKER_LIMIT, PICKER_WINDOW = 5, 300


def _stop_group(proc, timeout):
    """Termina el grupo del hijo, aunque el líder ya haya caído."""
    try:
        os.killpg(proc.pid, signal.SIGTERM)
        proc.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        os.killpg(proc.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    proc.wait()


class _Module:
    def __init__(self, host, name):
        self.host, self.name = host, name

    def poll(self):
        return None if self.host.running(self.name) else 1


class ServeHost:
    """Arranca `serve` al primer módulo y recuerda cuáles deben seguir activos."""
    def __init__(self, argv, env, events=None):
        self.argv, self.env, self.events = argv, env, events
        self.proc = self.channel = self.pidfd = None
        self.wanted = []

    def alive(self):
        return self.proc is not None and self.proc.poll() is None

    def _launch(self):
        self._release()
        ours, theirs = socket.socketpair()
        with theirs:
            try:
                self.proc = subprocess.Popen(self.argv, stdin=theirs, env=self.env,
                                             cwd=self.env["HOME"], start_new_session=True)
            except OSError:
                ours.close()
                raise
        ours.settimeout(REPLY_TIMEOUT)
        self.channel = ours
        if self.events is not None:
            self.pidfd = os.pidfd_open(self.proc.pid)
            self.events.register(self.pidfd, selectors.EVENT_READ, self)

    def _release(self):
        """Olvida un proceso muerto y retira a sus hijos huérfanos."""
        if self.pidfd is not None:
            self.events.unregister(self.pidfd)
            os.close(self.pidfd)
            self.pidfd = None
        if self.proc is not None:
            _stop_group(self.proc, STOP_TIMEOUT)
            self.proc = None
        if self.channel is not None:
            self.channel.close()
            self.channel = None

    def _command(self, line):
        try:
            self.channel.sendall(f"{line}\n".encode())
            reply = b""
            while not reply.endswith(b"\n"):
                if not (chunk := self.channel.recv(4096)):
                    raise OSError("mntg-daemon cerró el control")
                reply += chunk
        except OSError:
            # Sin respuesta fiable: el fin de la entrada lo detiene y se relanza.
            with suppress(OSError):
                self.channel.shutdown(socket.SHUT_RDWR)
            raise
        status, _, detail = reply.decode(errors="replace").strip().partition(" ")
        if status != "ok":
            raise OSError(detail or "Orden rechazada")
        return set(filter(None, detail.split(",")))

    def restore(self):
        if self.alive() or not self.wanted:
            return
        try:
            self._launch()
        except OSError as error:
            print(f"mntg-daemon serve: {error}", flush=True)
            return
        for name in self.wanted:
            try:
                self._command(f"start {name}")
            except OSError as error:
                print(f"No se pudo restaurar {name}: {error}", flush=True)

    def start(self, name):
        if not self.alive():
            self.restore()
        if not self.alive():
            self._launch()
        self._command(f"start {name}")
        if name not in self.wanted:
            self.wanted.append(name)

    def stop(self, name):
        if name in self.wanted:
            self.wanted.remove(name)
        if self.alive():
            with suppress(OSError):
                self._command(f"stop {name}")

    def running(self, name):
        if not self.alive():
            return False
        try:
            return name in self._command("status")
        except OSError:
            return False

    def exited(self):
        """El selector avisó de su fin: devuelve el código, o None si ya se relanzó."""
        if self.proc is None or (code := self.proc.poll()) is None:
            return None
        self._release()
        return code

    @contextmanager
    def module(self, name):
        self.start(name)
        try:
            yield _Module(self, name)
        finally:
            self.stop(name)

    def close(self):
        self.wanted.clear()
        self._release()


class PickerSocket:
    """El supervisor conserva el socket; pickers solo vive mientras hay peticiones."""
    def __init__(self, argv, env, events):
        self.argv, self.env, self.events = argv, env, events
        self.path = Path(env["XDG_RUNTIME_DIR"]) / PICKER_SOCKET
        self.sock = self.proc = self.pidfd = None
        self.failures = []

    def listen(self):
        self.path.unlink(missing_ok=True)
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.bind(str(self.path))
        self.path.chmod(0o600)
        self.sock.listen(16)
        self.events.register(self.sock, selectors.EVENT_READ, self)

    def ready(self, key):
        if self.sock is not None and key.fileobj is self.sock:
            self._spawn()
        elif self.pidfd is not None and key.fd == self.pidfd:
            self._finished()

    def _spawn(self):
        # La conexión queda en la cola del socket hasta que el hijo la acepte.
        self.events.unregister(self.sock)
        fd = self.sock.fileno()
        try:
            self.proc = subprocess.Popen([*self.argv, "serve", "--fd", str(fd)], pass_fds=(fd,),
                                         env=self.env, cwd=self.env["HOME"], start_new_session=True)
        except OSError as error:
            print(f"Pickers: {error}", flush=True)
            self._failed()
            return
        self.started = time.monotonic()
        self.pidfd = os.pidfd_open(self.proc.pid)
        self.events.register(self.pidfd, selectors.EVENT_READ, self)

    def _forget(self):
        self.events.unregister(self.pidfd)
        os.close(self.pidfd)
        self.pidfd = None

    def _finished(self):
        self._forget()
        code = self.proc.wait()
        # Una salida inmediata tampoco es inactividad: evita relanzar en bucle.
        if code or time.monotonic() - self.started < .2:
            _stop_group(self.proc, 3)
            self.proc = None
            print(f"Proceso terminado: pickers ({code})", flush=True)
            self._failed()
        else:
            # Salida por inactividad: las aplicaciones que abrió siguen su curso.
            self.proc = None
            self.events.register(self.sock, selectors.EVENT_READ, self)

    def _failed(self):
        now = time.monotonic()
        self.failures = [start for start in self.failures if now - start < PICKER_WINDOW]
        self.failures.append(now)
        if len(self.failures) < PICKER_LIMIT:
            self.events.register(self.sock, selectors.EVENT_READ, self)
            return
        # La shell pasa a un proceso por petición cuando el socket no conecta.
        print("Pickers residente desactivado: demasiados fallos.", flush=True)
        self.sock.close()
        self.sock = None
        self.path.unlink(missing_ok=True)

    def close(self):
        if self.pidfd is not None:
            self._forget()
        if self.proc is not None:
            _stop_group(self.proc, 3)
            self.proc = None
        if self.sock is not None:
            with suppress(KeyError, ValueError):
                self.events.unregister(self.sock)
            self.sock.close()
            self.sock = None
            self.path.unlink(missing_ok=True)
