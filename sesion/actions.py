"""Acciones comunes para teclas, gestos de Hyprland y bordes físicos."""
from datetime import datetime
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

# Con python -I la carpeta del script no entra en sys.path.
sys.path.append(str(Path(__file__).resolve().parent))
import capture_prefs  # noqa: E402

SINK = "@DEFAULT_AUDIO_SINK@"
# Plazo máximo de un aviso con botones: acota los notify-send --wait vivos.
NOTICE_TIMEOUT = 600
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


def notify_capture(title, body):
    if not shutil.which("notify-send"):
        return
    try:
        subprocess.run(["notify-send", "-a", "MNTG", title, body], check=False, timeout=2)
    except (OSError, subprocess.SubprocessError) as error:
        print(f"Aviso: {error}", file=sys.stderr)


def screenshot_directory(env=None):
    env = os.environ if env is None else env
    override = env.get("MNTG_SCREENSHOT_DIR")
    if override:
        return Path(override).expanduser()
    chosen = capture_prefs.folder(env, capture_prefs.load(env)["screenshotDir"])
    return chosen or default_screenshot_directory()


def default_screenshot_directory():
    home = Path.home()
    try:
        pictures = Path(output("xdg-user-dir", "PICTURES", timeout=2).decode().strip())
    except (OSError, ValueError, subprocess.SubprocessError):
        pictures = Path()
    # xdg-user-dir devuelve HOME cuando el directorio no está definido.
    if not pictures.is_absolute() or pictures == home:
        pictures = home / "Imágenes" if (home / "Imágenes").is_dir() else home / "Pictures"
    return pictures / "Capturas"


def save_screenshot(image):
    folder = screenshot_directory()
    folder.mkdir(parents=True, exist_ok=True)
    name = f"Captura {datetime.now():%Y-%m-%d %H.%M.%S}"
    path, number = folder / f"{name}.png", 1
    while True:
        try:
            with path.open("xb") as target:
                target.write(image)
            return path.resolve()
        except FileExistsError:
            number += 1
            path = folder / f"{name} ({number}).png"


def launch(*argv):
    subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, start_new_session=True)


def edit_image(path, image):
    """Abre swappy con el archivo guardado o, en solo copiar, con los bytes."""
    if not shutil.which("swappy"):
        notify_capture("No se pudo editar", "Falta swappy; la captura está en el portapapeles.")
        return
    if path:
        launch("swappy", "-f", str(path))
        return
    editor = subprocess.Popen(["swappy", "-f", "-"], stdin=subprocess.PIPE,
                              stdout=subprocess.DEVNULL, start_new_session=True)
    editor.stdin.write(image)
    editor.stdin.close()


def send_notice(title, body, folder="", image="", env=None, target=""):
    """Lanza en segundo plano un aviso con botones; no bloquea a quien lo pide."""
    subprocess.Popen([sys.executable, "-I", str(Path(__file__).resolve()), "notice",
                      title, body, str(folder), str(image), *([str(target)] if target else [])], env=env,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, start_new_session=True)


def notice(title, body, folder="", image="", target=""):
    """Publica el aviso, espera su botón (con plazo) y ejecuta la acción."""
    base = ["notify-send", "-a", "MNTG"]
    if image:
        base += ["-h", f"string:image-path:{Path(image).as_uri()}"]
    buttons = []
    opened = target or image
    if opened:
        # "default" es la acción al pulsar el cuerpo del aviso; no se pinta como botón.
        buttons += ["-A", "default=Abrir"]
    if image:
        buttons += ["-A", "edit=Editar"]
    if folder:
        buttons += ["-A", "folder=Abrir carpeta"]
    if not buttons:
        subprocess.run([*base, title, body], check=True, timeout=5)
        return
    started = time.monotonic()
    result = subprocess.run([*base, "-p", "--wait", "-t", str(NOTICE_TIMEOUT * 1000),
                             *buttons, title, body],
                            stdout=subprocess.PIPE, text=True, check=True, timeout=NOTICE_TIMEOUT + 15)
    reply = result.stdout.split()
    if "default" in reply[1:]:
        launch("xdg-open", opened)
    elif "edit" in reply[1:]:
        launch("swappy", "-f", image)
    elif "folder" in reply[1:]:
        launch("xdg-open", folder)
    elif reply and time.monotonic() - started >= NOTICE_TIMEOUT:
        # Nadie escucha ya: se reemplaza por el mismo aviso sin botones muertos.
        subprocess.run([*base, "-r", reply[0], title, body], check=True, timeout=5)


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
    ocr = action == "ocr"
    if ocr:
        data = output("tesseract", "stdin", "stdout", "-l", "spa+eng", data=image, timeout=30)
        mime = "text/plain;charset=utf-8"
    if not data.strip():
        return
    subprocess.run(["wl-copy", "--type", mime], input=data, check=True, timeout=5)
    prefs = capture_prefs.load(os.environ)
    if ocr:
        if prefs["notify"]:
            notify_capture("Texto copiado", "El texto reconocido se copió al portapapeles.")
        return
    path = None
    if prefs["save"]:
        try:
            path = save_screenshot(image)
        except OSError as error:
            notify_capture("Captura copiada", f"Está en el portapapeles, pero no se guardó: {error}")
            return
    if prefs["notify"] and shutil.which("notify-send"):
        if path:
            send_notice("Captura copiada", f"Guardada en {path}", path.parent, path)
        else:
            send_notice("Captura copiada", "Está en el portapapeles.")
    if prefs["edit"]:
        edit_image(path, image)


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
    args = sys.argv[1:]
    if not args or (len(args) != 1 and not (args[0] == "notice" and len(args) in (5, 6))):
        sys.exit(2)
    try:
        if args[0] == "notice":
            notice(*args[1:])
        else:
            perform(args[0])
    except (KeyError, ValueError, OSError, subprocess.SubprocessError):
        sys.exit(1)
