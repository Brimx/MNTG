"""Inhibición de idle por audio usando etiquetas de Hyprland (servicio compartido)."""
import argparse
import json
import re
import subprocess
import sys
import time

HYPRCTL = "/usr/bin/hyprctl"
PACTL = "/usr/bin/pactl"
POLL_SEC = 2
SYSTEM_BINARIES = {
    "pipewire", "wireplumber", "pulseaudio", "pipewire-pulse",
    "speech-dispatcher", "mpris-proxy",
}
RULED_CLASSES = re.compile(
    r"^(firefox|com\.stremio\.stremio|stremio|celluloid|mpv|"
    r"steam_app_([a-z]+|[0-9]+)|gamescope|steam_proton|"
    r"com\.usebottles\.bottles|bottles|wine.*|proton.*|.*\.exe)$"
)
ADDRESS_RE = re.compile(r"^(?:0x)?[0-9a-fA-F]+$")


def _run(argv):
    return subprocess.run(argv, check=True, capture_output=True, text=True, timeout=4)


def _rows(argv, runner):
    result = runner(argv)
    stdout = getattr(result, "stdout", result)
    try:
        data = json.loads(stdout)
    except (TypeError, ValueError) as error:
        raise ValueError(f"Pactl devolvió JSON inválido: {error}") from error
    if not isinstance(data, list):
        raise ValueError("Pactl no devolvió una lista")
    return data


def active_audio_pids(runner=_run):
    pids = set()
    for kind in ("sink-inputs", "source-outputs"):
        rows = _rows([PACTL, "-f", "json", "list", kind], runner)
        for row in rows:
            if not isinstance(row, dict) or row.get("corked", True):
                continue
            properties = row.get("properties") if isinstance(row.get("properties"), dict) else {}
            binary = str(properties.get("application.process.binary") or "")
            if binary in SYSTEM_BINARIES:
                continue
            raw_pid = properties.get("application.process.id")
            try:
                pid = int(raw_pid)
            except (TypeError, ValueError):
                continue
            if pid > 0:
                pids.add(pid)
    return pids


def clients(runner=_run):
    result = runner([HYPRCTL, "clients", "-j"])
    stdout = getattr(result, "stdout", result)
    try:
        data = json.loads(stdout or "[]")
    except (TypeError, ValueError):
        return []
    return [item for item in data if isinstance(item, dict)] if isinstance(data, list) else []


def tag_window(address, inhibit, runner=_run):
    if not isinstance(address, str) or not ADDRESS_RE.match(address):
        raise ValueError("Dirección de ventana inválida")
    sign = "+" if inhibit else "-"
    action = (f'hl.dispatch(hl.dsp.window.tag({{ tag = "{sign}audio_active", '
              f'window = "address:{address}" }}))')
    runner([HYPRCTL, "eval", action])


def step(runner=_run, managed=None):
    managed = set() if managed is None else managed
    pids = active_audio_pids(runner)
    windows = clients(runner)
    by_address = {str(item.get("address")): item for item in windows if item.get("address")}
    changes = []
    for window in windows:
        address = str(window.get("address") or "")
        if not address:
            continue
        if (window.get("pid") in pids and not window.get("inhibitingIdle")
                and address not in managed
                and not RULED_CLASSES.match(str(window.get("class") or ""))):
            tag_window(address, True, runner)
            managed.add(address)
            changes.append(("inhibit", address, window.get("class") or ""))
    sounding = {str(item.get("address")) for item in windows if item.get("pid") in pids}
    for address in list(managed):
        if address not in sounding or address not in by_address:
            if address in by_address:
                tag_window(address, False, runner)
                changes.append(("release", address, by_address[address].get("class") or ""))
            managed.discard(address)
    return changes


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--once", action="store_true")
    parser.add_argument("--interval", type=float, default=POLL_SEC)
    args = parser.parse_args(argv)
    managed = set()
    while True:
        try:
            for action, address, klass in step(managed=managed):
                print(f"{action} {klass}: {address}", flush=True)
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            print(f"audio-inhibit: {error}", file=sys.stderr, flush=True)
        if args.once:
            return 0
        time.sleep(max(0.1, args.interval))


if __name__ == "__main__":
    raise SystemExit(main())
