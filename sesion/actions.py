"""Acciones comunes para teclas, gestos de Hyprland y bordes físicos."""
import json
import os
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


def capture(action):
    if action == "screenshot":
        screens = json.loads(output("hyprctl", "-j", "monitors"))
        focused = next((m["name"] for m in screens if m.get("focused")), None)
        if not focused:
            return
        image = output("grim", "-o", focused, "-", timeout=15)
    else:
        region = output("slurp", timeout=120).decode().strip()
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
