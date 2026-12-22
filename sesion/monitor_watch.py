"""Vigilante de salidas atascadas en 0x0 para Hyprland (servicio compartido)."""
import argparse
import json
import os
from pathlib import Path
import select
import socket
import subprocess
import sys
import time

HYPRCTL = "/usr/bin/hyprctl"
POLL_SEC = 3
COOLDOWN_SEC = 15
MAX_TRIES = 3


def _run(argv):
    return subprocess.run(argv, check=True, capture_output=True, text=True, timeout=3)


def _monitors(runner):
    result = runner([HYPRCTL, "-j", "monitors"])
    stdout = getattr(result, "stdout", result)
    try:
        data = json.loads(stdout)
    except (TypeError, ValueError) as error:
        raise ValueError(f"Hyprctl devolvió JSON inválido: {error}") from error
    if not isinstance(data, list):
        raise ValueError("Hyprctl monitors no devolvió una lista")
    return [item for item in data if isinstance(item, dict)]


def stuck_monitors(monitors):
    return [item.get("name") or "?" for item in monitors
            if not item.get("disabled") and (item.get("width", -1) == 0
                                             or item.get("height", -1) == 0)]


def signature(monitors):
    return ",".join(sorted(str(item.get("name") or "?") for item in monitors))


class MonitorWatch:
    def __init__(self, *, runner=_run, clock=time.monotonic,
                 cooldown=COOLDOWN_SEC, max_tries=MAX_TRIES, can_reload=None):
        self.runner = runner
        self.clock = clock
        self.cooldown = cooldown
        self.max_tries = max_tries
        self.can_reload = can_reload or (lambda: True)
        self.last_signature = ""
        self.tries = 0
        self.gave_up = False
        self.cooldown_until = 0.0

    def poll(self):
        monitors = _monitors(self.runner)
        current = signature(monitors)
        if current != self.last_signature:
            self.last_signature = current
            self.tries = 0
            self.gave_up = False
            self.cooldown_until = 0.0
        stuck = stuck_monitors(monitors)
        if not stuck or self.gave_up or self.clock() < self.cooldown_until:
            return None
        if not self.can_reload():
            return None
        if self.tries >= self.max_tries:
            self.gave_up = True
            return f"0x0 persiste en {stuck}, backoff hasta replug"
        self.tries += 1
        self.cooldown_until = self.clock() + self.cooldown
        self.runner([HYPRCTL, "reload"])
        return f"0x0 detectado en {stuck}, reload ({self.tries}/{self.max_tries})"


def _event_socket(env=None):
    env = os.environ if env is None else env
    signature_value = env.get("HYPRLAND_INSTANCE_SIGNATURE")
    runtime = env.get("XDG_RUNTIME_DIR")
    if not signature_value or not runtime:
        return None
    path = Path(runtime) / "hypr" / signature_value / ".socket2.sock"
    return path if path.is_socket() else None


def wait_for_event(path, timeout):
    if path is None:
        time.sleep(timeout)
        return
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
            client.settimeout(timeout)
            client.connect(str(path))
            readable, _, _ = select.select([client], [], [], timeout)
            if readable:
                client.recv(4096)
    except OSError:
        time.sleep(timeout)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--once", action="store_true")
    parser.add_argument("--interval", type=float, default=POLL_SEC)
    args = parser.parse_args(argv)
    watcher = MonitorWatch()
    socket_path = _event_socket()
    while True:
        try:
            message = watcher.poll()
            if message:
                print(message, flush=True)
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            print(f"monitor-watch: {error}", file=sys.stderr, flush=True)
        if args.once:
            return 0
        wait_for_event(socket_path, max(0.1, args.interval))


if __name__ == "__main__":
    raise SystemExit(main())
