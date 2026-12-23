"""Acciones comunes para teclas, gestos de Hyprland y bordes físicos."""
import json
import os
import shutil
import subprocess
import sys
import time

SINK = "@DEFAULT_AUDIO_SINK@"
COMMANDS = {
    "volume-up": ["wpctl", "set-volume", "-l", "1.0", SINK, "5%+"],
    "volume-down": ["wpctl", "set-volume", SINK, "5%-"],
    "mute": ["wpctl", "set-mute", SINK, "toggle"],
    "mic-mute": ["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"],
    "brightness-up": ["brightnessctl", "-c", "backlight", "set", "+5%"],
    "brightness-down": ["brightnessctl", "-c", "backlight", "--min-value=1", "set", "5%-"],
    "picker": ["hyprpicker", "-a"],
}
MEDIA = {"next": ["next"], "previous": ["previous"], "play-pause": ["play-pause"],
         "stop": ["stop"], "seek-forward": ["position", "5+"], "seek-backward": ["position", "5-"]}


def output(*args, data=None, timeout=6):
    return subprocess.run(args, input=data, stdout=subprocess.PIPE, check=True, timeout=timeout).stdout


def player():
    names = output("playerctl", "-l").decode().splitlines()
    for name in names:
        try:
            if output("playerctl", "-p", name, "status", timeout=1).strip() == b"Playing":
                return name
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
            continue
    return names[0] if names else None


def window_boxes():
    try:
        monitors = json.loads(output("hyprctl", "-j", "monitors", timeout=2))
        clients = json.loads(output("hyprctl", "-j", "clients", timeout=2))
    except (OSError, ValueError, subprocess.SubprocessError):
        return b""
    active = set()
    for m in monitors:
        ws = (m.get("activeWorkspace") or {}).get("id")
        if ws is not None:
            active.add(ws)
        sw = (m.get("specialWorkspace") or {}).get("id")
        if sw:
            active.add(sw)
    lines = []
    for c in clients:
        if not c.get("mapped") or c.get("hidden"):
            continue
        ws = (c.get("workspace") or {}).get("id")
        if active and ws not in active:
            continue
        at = c.get("at") or []
        size = c.get("size") or []
        if len(at) == 2 and len(size) == 2 and size[0] > 0 and size[1] > 0:
            lines.append(f"{at[0]},{at[1]} {size[0]}x{size[1]}")
    return ("\n".join(lines) + "\n").encode() if lines else b""


def notify_capture(action):
    if not shutil.which("notify-send"):
        return
    if action == "ocr":
        title, body = "Texto copiado", "El texto reconocido se copió al portapapeles."
    else:
        title, body = "Captura copiada", "La captura se copió al portapapeles."
    try:
        subprocess.run(["notify-send", "-a", "MNTG", title, body], check=False, timeout=2)
    except (OSError, subprocess.SubprocessError):
        pass


def capture(action):
    if action == "screenshot":
        screens = json.loads(output("hyprctl", "-j", "monitors"))
        focused = next((m["name"] for m in screens if m.get("focused")), None)
        if not focused:
            return
        image = output("grim", "-o", focused, "-", timeout=15)
    else:
        boxes = window_boxes()
        region = output("slurp", data=boxes or None, timeout=120).decode().strip()
        if not region:
            return
        image = output("grim", "-g", region, "-", timeout=15)
    if not image:
        return
    data, mime = image, "image/png"
    if action == "ocr":
        data = output("tesseract", "stdin", "stdout", "-l", "spa+eng", data=image, timeout=30)
        mime = "text/plain;charset=utf-8"
    if data.strip():
        subprocess.run(["wl-copy", "--type", mime], input=data, check=True, timeout=5)
        notify_capture(action)


def frozen():
    # Hyprpicker mantiene la imagen hasta que grim termina o se cancela slurp.
    with subprocess.Popen(["hyprpicker", "-r", "-z", "-d", "-q"],
                          stdout=subprocess.DEVNULL) as overlay:
        try:
            time.sleep(.25)
            if overlay.poll() is None:
                capture("region")
        finally:
            if overlay.poll() is None:
                overlay.terminate()
                try:
                    overlay.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    overlay.kill()


def perform(action):
    if action == "freeze":
        return frozen()
    if action in ("screenshot", "region", "ocr"):
        return capture(action)
    if action in MEDIA:
        selected = player()
        if not selected:
            return
        cmd = ["playerctl", "-p", selected, *MEDIA[action]]
    elif action == "overview":
        shell = os.getenv("MNTG_SHELL")
        if not shell:
            return
        cmd = ["qs", "ipc", "-p", shell, "call", "overview", "toggle"]
    elif action == "gamebar":
        shell = os.getenv("MNTG_SHELL")
        if not shell or not shell.startswith("/"):
            return
        cmd = ["qs", "ipc", "-p", shell, "call", "drawers", "toggle", "gamebar"]
    else:
        cmd = COMMANDS[action]
    subprocess.run(cmd, check=True, timeout=120 if action == "picker" else 5)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(2)
    try:
        perform(sys.argv[1])
    except (KeyError, ValueError, OSError, subprocess.SubprocessError):
        sys.exit(1)
