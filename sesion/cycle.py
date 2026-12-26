"""Supervisión del compositor y sus auxiliares en la sesión MNTG."""
from contextlib import ExitStack, contextmanager, suppress
import json
import os
from pathlib import Path
import re
import selectors
import signal
import socket
import struct
import subprocess
import time

import audio
import energy
import hosts
import services
import services_panel

PASTE = "/usr/bin/wl-paste"
MONITOR = "/usr/bin/hyprmoncfgd"
QS = "/usr/bin/qs"
COMPOSITOR = ["/usr/bin/start-hyprland", "--", "-c"]
# La espera deja que se libere el nombre ScreenSaver; el tope evita un bucle de reinicios.
RESTART_DELAY = 2
RESTART_LIMIT, RESTART_WINDOW = 5, 300
# Quickshell enlaza jemalloc: pocas arenas y memoria libre devuelta pronto.
MALLOC_CONF = "narenas:2,background_thread:true,dirty_decay_ms:2000,muzzy_decay_ms:0"


def monitor_args(env):
    return ["--config-dir", env["MNTG_PROFILES"], "--hypr-config", env["HYPRLAND_CONFIG"],
            "--monitors-conf", env["HYPRMONCFG_MONITORS_CONF"]]


def stage(env, template, profiles):
    # doctor solo puede modificar la copia de MNTG, nunca la plantilla ni la configuración de otra sesión.
    base = Path(env["XDG_CONFIG_HOME"]) / "mntg" / "hypr"
    base.mkdir(parents=True, exist_ok=True)
    config = base / "hyprland.lua"
    config.write_bytes(template.read_bytes())
    env.update(HYPRLAND_CONFIG=str(config), MNTG_READY=str(Path(__file__).resolve().with_name("ready.py")))
    if profiles is None:
        return
    env.update(MNTG_PROFILES=str(profiles.resolve()),
               HYPRMONCFG_MONITORS_CONF=str(base / "hyprmoncfg-monitors.lua"))
    Path(env["HYPRMONCFG_MONITORS_CONF"]).touch(exist_ok=True)
    doctor = ["/usr/bin/hyprmoncfg", "doctor", *monitor_args(env)]
    for flags in (["--fix"], []):
        result = subprocess.run(doctor + flags, cwd=base, env=env, check=True, timeout=5,
                       stdout=subprocess.PIPE, text=True)
    if not result.stdout.startswith("OK "):
        raise RuntimeError("El archivo de monitores no quedó al final del Lua privado")


def instance(env, packet):
    data = json.loads(packet)
    if not isinstance(data, dict):
        raise RuntimeError("Aviso de inicio inválido")
    root = Path(env["XDG_RUNTIME_DIR"])
    signature = data.get("HYPRLAND_INSTANCE_SIGNATURE")
    display = data.get("WAYLAND_DISPLAY")
    if not isinstance(signature, str) or not re.fullmatch(r"[a-zA-Z0-9_-]+", signature):
        raise RuntimeError("Firma de Hyprland inválida")
    if not isinstance(display, str) or not re.fullmatch(r"wayland-[0-9]+", display):
        raise RuntimeError("Salida Wayland inválida")
    for path in (root / display, root / "hypr" / signature / ".socket.sock",
                 root / "hypr" / signature / ".socket2.sock"):
        if not path.is_socket() or path.resolve() != path or path.stat().st_uid != os.getuid():
            raise RuntimeError(f"Socket fuera de la sesión o ausente: {path.name}")
    return dict(env, HYPRLAND_INSTANCE_SIGNATURE=signature, WAYLAND_DISPLAY=display)


@contextmanager
def child(argv, env):
    proc = subprocess.Popen(argv, env=env, cwd=env["HOME"], start_new_session=True)
    try:
        yield proc
    finally:
        # Incluye descendientes aunque haya caído el líder del grupo.
        try:
            os.killpg(proc.pid, signal.SIGTERM)
            proc.wait(timeout=18 if argv[-1] == "serve" else 3)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.wait()


@contextmanager
def signals():
    def stop(sig, frame):
        raise SystemExit(128 + sig)
    previous = {sig: signal.signal(sig, stop) for sig in
                (signal.SIGHUP, signal.SIGTERM, signal.SIGINT)}
    try:
        yield
    finally:
        for sig, handler in previous.items():
            signal.signal(sig, handler)


def confirm_daemon(endpoint, daemon):
    # Un archivo de socket por sí solo no acredita la propiedad del servidor.
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        client.settimeout(1)
        client.connect(str(endpoint))
        pid, uid, _ = struct.unpack("3i", client.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))
        if pid != daemon.pid or uid != os.getuid():
            raise RuntimeError("El socket de monitores pertenece a otra instancia")


def launch(env):
    root = Path(env["XDG_RUNTIME_DIR"])
    with signals(), ExitStack() as stack:
        events = stack.enter_context(selectors.DefaultSelector())
        channel = stack.enter_context(socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM))
        if os.path.lexists(root / "mntg.sock"):
            (root / "mntg.sock").unlink()
        channel.bind(str(root / "mntg.sock"))
        events.register(channel, selectors.EVENT_READ, None)

        def watch(argv, variables):
            proc = stack.enter_context(child(argv, variables))
            fd = os.pidfd_open(proc.pid)
            stack.callback(os.close, fd)
            events.register(fd, selectors.EVENT_READ, proc)
            return proc

        bus, env = services.bus(watch, env)
        compositor = watch([*COMPOSITOR, env["HYPRLAND_CONFIG"]], env)
        ready = events.select(timeout=30)
        if not ready:
            raise RuntimeError("Hyprland no confirmó el arranque en 30 s")
        if bus is not None and any(key.data is bus for key, _ in ready):
            raise RuntimeError("El bus privado terminó durante el arranque")
        if any(key.data is compositor for key, _ in ready):
            raise RuntimeError(f"El compositor terminó antes del inicio ({compositor.wait()})")
        active = instance(env, channel.recv(4096))
        events.unregister(channel)
        channel.close()
        services.configure(active)
        daemon = None
        if "MNTG_PROFILES" in active:
            endpoint = root / "hyprmoncfgd.sock"
            if os.path.lexists(endpoint):
                raise RuntimeError("Socket de monitores ocupado")
            daemon = watch([MONITOR, *monitor_args(active)], active)
            deadline = time.monotonic() + 5
            while not endpoint.is_socket():
                if daemon.poll() is not None or time.monotonic() >= deadline:
                    raise RuntimeError("El daemon privado no abrió su socket")
                time.sleep(.05)

            confirm_daemon(endpoint, daemon)
        native = services.native()
        host = hosts.ServeHost([str(services.DAEMON), "serve"], active, events)

        def spawn(argv, variables):
            if argv[0] == str(services.DAEMON) and argv[-1] in hosts.MODULES:
                return host.module(argv[-1])
            return child(argv, variables)

        controls = services_panel.Controller(active, spawn)
        stack.callback(controls.close)
        service_socket = stack.enter_context(services_panel.server(active))
        events.register(service_socket, selectors.EVENT_READ)
        controls.boot()
        stack.callback(host.close)
        if recorder := active.get("MNTG_RECORDER"):
            if native:
                try:
                    host.start("recording")
                except OSError as error:
                    print(f"Grabación no disponible: {error}", flush=True)
            else:
                watch([*energy.PYTHON, recorder, "serve"], active)
        power_command = power = None
        for command in energy.optional(active):
            power_command, power = command, watch(command, active)
        pickers = None
        if shell := active.get("MNTG_SHELL"):
            # ExitStack detiene primero la interfaz, luego restaura las rutas propias.
            stack.callback(audio.cleanup, active)
            pickers = hosts.PickerSocket(
                [*energy.PYTHON, str(Path(__file__).with_name("pickers.py"))], active, events)
            stack.callback(pickers.close)
            pickers.listen()
            # Solo para qs; si el usuario ya fijó MALLOC_CONF, se respeta.
            watch([QS, "-n", "-p", shell], {"MALLOC_CONF": MALLOC_CONF, **active})
            # Aparte para no frenar el arranque; se cierra antes de que cleanup retire las rutas.
            watch([*energy.PYTHON, str(Path(__file__).with_name("audio.py")), "restore"], active)
        for mime in ("text", "image"):
            watch([PASTE, "--type", mime, "--watch", *energy.PYTHON,
                   str(Path(__file__).with_name("pickers.py")), "store"], active)
        restarts, pending = {"energy": [], "serve": []}, {}

        def schedule(name, message):
            now = time.monotonic()
            restarts[name] = [start for start in restarts[name] if now - start < RESTART_WINDOW]
            if len(restarts[name]) < RESTART_LIMIT:
                restarts[name].append(now)
                pending[name] = now + RESTART_DELAY
            else:
                print(message, flush=True)

        while True:
            wait = max(0, min(pending.values()) - time.monotonic()) if pending else None
            for key, _ in events.select(wait):
                if key.fileobj is service_socket:
                    services_panel.serve_one(service_socket, controls)
                    continue
                if pickers is not None and key.data is pickers:
                    pickers.ready(key)
                    continue
                if key.data is host:
                    if (code := host.exited()) is not None:
                        print(f"Proceso terminado: mntg-daemon serve ({code})", flush=True)
                        if host.wanted:
                            schedule("serve", "Auxiliares inactivos: demasiados reinicios.")
                    continue
                proc = key.data
                if proc is compositor:
                    return proc.wait()
                events.unregister(key.fd)
                if bus is not None and proc is bus:
                    raise RuntimeError("Se perdió el bus privado")
                print(f"Proceso terminado: {Path(proc.args[0]).name} ({proc.wait()})", flush=True)
                if proc is daemon:
                    # Conservar el último diseño en memoria, sin cerrar las aplicaciones.
                    print("Perfiles automáticos inactivos hasta el siguiente inicio.", flush=True)
                if proc is power:
                    # Retira hypridle y pactl huérfanos; hyprlock corre en otra sesión.
                    with suppress(ProcessLookupError):
                        os.killpg(proc.pid, signal.SIGTERM)
                    schedule("energy", "Energía inactiva: demasiados reinicios. "
                                       "El bloqueo manual sigue disponible.")
            now = time.monotonic()
            for name, when in list(pending.items()):
                if now >= when:
                    del pending[name]
                    if name == "energy":
                        power = watch(power_command, active)
                    else:
                        host.restore()
