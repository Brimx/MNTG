#!/usr/bin/python3
"""Sesión MNTG sobre Hyprland. Nunca cambia unidades del usuario."""
import argparse
import fcntl
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
from contextlib import contextmanager

import energy
import services
from cycle import launch, stage


def _adapter_disabled(env, name):
    raw = env.get("MNTG_DISABLE_ADAPTERS", "")
    return name in {item.strip().lower() for item in raw.split(",") if item.strip()}
from profiles import prepare

ROOT = Path(__file__).resolve().parent / "hypr"
CONFIG = ROOT / "hyprland.lua"


def query(*args):
    return subprocess.check_output(args, text=True, timeout=5).strip()


def parent_name():
    try:
        return Path(f"/proc/{os.getppid()}/comm").read_text().strip()
    except OSError:
        return ""


def inactive_units():
    for unit in ("graphical-session.target", "hyprland-session.target",
                 "monitor-watch.service", "trackpad-gestures.service"):
        if query("systemctl", "--user", "show", unit, "-p", "ActiveState", "--value") != "inactive":
            raise RuntimeError(f"{unit} sigue en uso.")


def admit(sddm=False):
    forbidden = ("WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE") if sddm else (
        "DISPLAY", "WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE")
    if any(os.getenv(k) for k in forbidden):
        raise RuntimeError("Entorno gráfico heredado. Arranque rechazado.")
    uid = str(os.getuid())
    ids = query("loginctl", "show-user", uid, "-p", "Sessions", "--value").split()
    if not ids:
        raise RuntimeError("No hay una sesión de logind verificable.")
    if sddm:
        if parent_name() != "sddm-helper":
            raise RuntimeError("La entrada SDDM debe iniciarse desde sddm-helper.")
        own = query("loginctl", "show-session", "self", "-p", "Id", "--value")
        if own not in ids:
            raise RuntimeError("No se pudo verificar la sesión actual.")
        for sid in ids:
            if sid == own:
                continue
            kind = query("loginctl", "show-session", sid, "-p", "Type", "--value")
            active = query("loginctl", "show-session", sid, "-p", "Active", "--value")
            if kind not in ("tty", "unspecified") and active == "yes":
                raise RuntimeError(f"Sesión {sid} de tipo {kind}. Arranque rechazado.")
        for prop, expected in (("Type", "wayland"), ("Active", "yes"), ("Remote", "no"),
                               ("User", uid), ("Service", "sddm")):
            if query("loginctl", "show-session", "self", "-p", prop, "--value") != expected:
                raise RuntimeError("Se requiere una sesión Wayland local activa iniciada por SDDM.")
        inactive_units()
        return
    for sid in ids:
        kind = query("loginctl", "show-session", sid, "-p", "Type", "--value")
        if kind not in ("tty", "unspecified"):
            raise RuntimeError(f"Sesión {sid} de tipo {kind}. Arranque rechazado.")
    for prop, expected in (("Type", "tty"), ("Active", "yes"), ("Remote", "no"), ("User", uid)):
        if query("loginctl", "show-session", "self", "-p", prop, "--value") != expected:
            raise RuntimeError("Se requiere una TTY local activa del mismo usuario.")
    inactive_units()


@contextmanager
def exclusive(runtime):
    info = runtime.stat()
    if info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o700:
        raise RuntimeError("Directorio de ejecución no privado.")
    with open(runtime / "mntg.lock", "a", opener=lambda p, f: os.open(p, f | os.O_NOFOLLOW, 0o600)) as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield


def environment(base=None):
    if base is None:
        # Sesión normal: mismo HOME/XDG y bus del usuario; MNTG solo separa
        # sus propias rutas bajo ~/.config/mntg.
        env = dict(os.environ)
        for key in ("DISPLAY", "WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE", "MNTG_LAB"):
            env.pop(key, None)
        home = env.get("HOME") or str(Path.home())
        runtime = env.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
        env.update({
            "HOME": home,
            "PATH": env.get("PATH") or "/usr/local/bin:/usr/bin:/bin",
            "LANG": env.get("LANG") or "C.UTF-8",
            "SHELL": env.get("SHELL") or "/bin/bash",
            "XDG_RUNTIME_DIR": runtime,
            "XDG_CONFIG_HOME": env.get("XDG_CONFIG_HOME") or str(Path(home) / ".config"),
            "XDG_CACHE_HOME": env.get("XDG_CACHE_HOME") or str(Path(home) / ".cache"),
            "XDG_DATA_HOME": env.get("XDG_DATA_HOME") or str(Path(home) / ".local/share"),
            "XDG_STATE_HOME": env.get("XDG_STATE_HOME") or str(Path(home) / ".local/state"),
            "MNTG_HYPR_DIR": str(ROOT),
            "MNTG_TERMINAL": str(ROOT.parent.parent / "Terminal" / "mntg-foot"),
            "MNTG_ACTIONS": str(ROOT.parent / "actions.py"),
            "XDG_SESSION_TYPE": "wayland",
            "XDG_CURRENT_DESKTOP": "Hyprland",
            "HYPRLAND_NO_SD_TARGET": "1",
            "HYPRLAND_NO_SD_VARS": "1",
            "HYPRLAND_NO_SD_NOTIFY": "1",
            "XCURSOR_THEME": env.get("XCURSOR_THEME") or "Vimix-cursors",
            "XCURSOR_SIZE": env.get("XCURSOR_SIZE") or "24",
            "HYPRCURSOR_SIZE": env.get("HYPRCURSOR_SIZE") or "24",
        })
        starship = Path(home) / ".config" / "starship.toml"
        if starship.is_file():
            env["MNTG_STARSHIP_CONFIG"] = str(starship)
        else:
            bundled = ROOT.parent.parent / "Terminal" / "starship.toml"
            if bundled.is_file():
                env["MNTG_STARSHIP_CONFIG"] = str(bundled)
        if os.access("/usr/bin/hyprpicker", os.X_OK):
            env["MNTG_FREEZE"] = "1"
        return env
    # Laboratorio aislado para pruebas automáticas.
    host_home = os.environ.get("HOME")
    env = {"XDG_RUNTIME_DIR": str(base), "PATH": os.environ.get("PATH") or "/usr/local/bin:/usr/bin:/bin",
           "LANG": os.environ.get("LANG") or "C.UTF-8", "HOME": str(base),
           "SHELL": os.environ.get("SHELL") or "/bin/bash",
           "MNTG_HYPR_DIR": str(ROOT), "MNTG_LAB": "1",
           "MNTG_TERMINAL": str(ROOT.parent.parent / "Terminal" / "mntg-foot"),
           "MNTG_ACTIONS": str(ROOT.parent / "actions.py"), "XDG_SESSION_TYPE": "wayland",
           "XDG_CURRENT_DESKTOP": "Hyprland", "HYPRLAND_NO_SD_TARGET": "1",
           "HYPRLAND_NO_SD_VARS": "1", "HYPRLAND_NO_SD_NOTIFY": "1",
           "GSETTINGS_BACKEND": "memory",
           "XCURSOR_THEME": "Vimix-cursors", "XCURSOR_SIZE": "24", "HYPRCURSOR_SIZE": "24"}
    for key in ("EDITOR", "VISUAL", "BROWSER", "USER", "LOGNAME", "XDG_DATA_DIRS"):
        if os.environ.get(key):
            env[key] = os.environ[key]
    if host_home:
        starship = Path(host_home) / ".config" / "starship.toml"
        if starship.is_file():
            env["MNTG_STARSHIP_CONFIG"] = str(starship)
        else:
            bundled = ROOT.parent.parent / "Terminal" / "starship.toml"
            if bundled.is_file():
                env["MNTG_STARSHIP_CONFIG"] = str(bundled)
    for key, name in (("XDG_CONFIG_HOME", ".config"),
                      ("XDG_CACHE_HOME", ".cache"), ("XDG_DATA_HOME", ".local/share"),
                      ("XDG_STATE_HOME", ".local/state")):
        path = base / name
        path.mkdir(mode=0o700, parents=True)
        env[key] = str(path)
    if os.access("/usr/bin/hyprpicker", os.X_OK):
        env["MNTG_FREEZE"] = "1"
    return env


def verify(env):
    result = subprocess.run(["/usr/bin/Hyprland", "--verify-config", "-c", env.get("HYPRLAND_CONFIG", CONFIG)],
                            env=env, cwd=env["HOME"], capture_output=True, text=True, timeout=15)
    output = result.stdout + result.stderr
    if result.returncode or "config ok" not in output:
        raise RuntimeError(output)
    print("Lua validado por Hyprland.", flush=True)


def record_directory(env, explicit=None):
    if explicit is not None:
        folder = explicit.expanduser().resolve(strict=True)
        if not folder.is_dir() or not os.access(folder, os.W_OK):
            raise RuntimeError("La grabación requiere un directorio existente con escritura")
        return folder
    override = env.get("MNTG_RECORD_DIR")
    if override:
        folder = Path(override).expanduser()
    else:
        home = Path(env.get("HOME") or Path.home())
        videos = None
        try:
            result = subprocess.run(["/usr/bin/xdg-user-dir", "VIDEOS"], env=env,
                                    capture_output=True, text=True, timeout=2, check=True)
            candidate = Path(result.stdout.strip())
            if candidate.is_absolute():
                videos = candidate
        except (OSError, subprocess.SubprocessError):
            pass
        if videos is None:
            for name in ("Vídeos", "Videos"):
                if (home / name).is_dir():
                    videos = home / name
                    break
            videos = videos or home / "Videos"
        folder = videos / "Recordings"
    folder = folder.resolve()
    folder.mkdir(parents=True, exist_ok=True)
    if not folder.is_dir() or not os.access(folder, os.W_OK):
        raise RuntimeError("No se pudo preparar el directorio de grabación")
    return folder


def features(env, args):
    env.pop("MNTG_DAEMON", None)
    if services.native():
        env["MNTG_DAEMON"] = str(services.DAEMON)
    if not args.no_shell:
        home = Path(env.get("HOME") or Path.home())
        pictures = home / "Imágenes" if (home / "Imágenes").is_dir() else home / "Pictures"
        env["MNTG_WALLPAPERS"] = str(Path(env.get("MNTG_WALLPAPERS") or pictures / "Wallpapers").expanduser().absolute())
        music_root = home / "Música" if (home / "Música").is_dir() else home / "Music"
        music = Path(env.get("MNTG_MUSIC_DIR") or music_root).expanduser().absolute()
        env["MNTG_MUSIC_DIR"] = str(music)
        lyrics = env.get("MNTG_LYRICS_DIR") or (music / "Letras" if (music / "Letras").is_dir() else music / "Lyrics")
        env["MNTG_LYRICS_DIR"] = str(Path(lyrics).expanduser().absolute())
        rgb = os.environ.get("MNTG_RGB")
        if rgb and Path(rgb).is_absolute():
            env["MNTG_RGB"] = rgb
        env["MNTG_PICKERS"] = str(ROOT.parent / "pickers.py")
        if not _adapter_disabled(env, "charge"):
            from adapters import charge as charge_adapter
            if charge_adapter.available():
                env["MNTG_CHARGE"] = str(ROOT.parent / "adapters" / "charge.py")
        env["MNTG_GAME"] = str(ROOT.parent / "gamebar.py")
        env["MNTG_SHELL"] = str(ROOT.parent.parent / "quickshell")
        fonts = ROOT.parent.parent / "assets" / "fonts"
        if fonts.is_dir():
            env["MNTG_FONTS"] = str(fonts)
        malorian = ROOT.parent.parent / "local" / "malorian"
        if malorian.is_dir():
            env["MNTG_MALORIAN_DIR"] = str(malorian)
    env.pop("MNTG_RECORD_DIR_DEFAULT", None)
    if args.record_dir:
        if args.no_shell:
            raise RuntimeError("La grabación requiere la barra de MNTG")
        folder = record_directory(env, args.record_dir)
        env.update(MNTG_RECORD_DIR=str(folder), MNTG_RECORDER=str(ROOT.parent / "recording.py"))
    elif not args.no_shell:
        chosen = env.get("MNTG_RECORD_DIR")
        try:
            folder = record_directory(env)
        except (OSError, RuntimeError) as error:
            print(f"Grabación no disponible: {error}", file=sys.stderr, flush=True)
        else:
            env.update(MNTG_RECORD_DIR=str(folder), MNTG_RECORDER=str(ROOT.parent / "recording.py"))
            if not chosen:
                # Marca la carpeta por defecto: Ajustes puede cambiarla en caliente.
                env["MNTG_RECORD_DIR_DEFAULT"] = str(folder)
    if args.energy:
        env["MNTG_ENERGY"] = "1"
        energy.stage(env)
        if not list(energy.optional(env)):
            raise RuntimeError("No se habilitó la política de energía")
        env["MNTG_POWER"] = str(energy.SCRIPT)


def user_config():
    base = os.environ.get("XDG_CONFIG_HOME")
    return Path(base) if base else Path.home() / ".config"


def private_profiles(env):
    return Path(env["XDG_CONFIG_HOME"]) / "mntg" / "hyprmoncfg"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["check", "admit", "lab", "session"], nargs="?", default="check")
    parser.add_argument("--profiles", action="store_true", help="Activar los perfiles privados de hyprmoncfg")
    parser.add_argument("--energy", action="store_true", help="Habilitar hypridle y hyprlock en la sesión")
    parser.add_argument("--no-shell", action="store_true", help="Solo compositor y servicios")
    parser.add_argument("--record-dir", type=Path, help="Carpeta persistente para MP4, grabación manual")
    parser.add_argument("--sddm", action="store_true", help="Aceptar arranque desde una sesión SDDM")
    args = parser.parse_args()
    mode = args.mode
    if mode == "admit":
        admit(args.sddm)
        print("Admisión permitida.")
        return 0
    if mode == "check":
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            env = environment(base)
            features(env, args)
            profiles = None
            if args.profiles:
                profiles = private_profiles(env)
                prepare(user_config() / "hyprmoncfg", profiles)
            stage(env, CONFIG, profiles)
            verify(env)
        return 0
    admit(args.sddm)
    runtime = Path(os.environ["XDG_RUNTIME_DIR"]).resolve()
    if mode == "session":
        with exclusive(runtime):
            env = environment()
            preferences = user_config() / "mntg"
            env.update(MNTG_SERVICE_PREFS=str(preferences / "session-services.json"),
                       MNTG_TEXTURE_PREFS=str(preferences / "texture.json"),
                       MNTG_WINDOW_PREFS=str(preferences / "windows.conf"),
                       MNTG_WEATHER_PREFS=str(preferences / "weather.json"),
                       MNTG_SHORTCUT_PREFS=str(preferences / "shortcuts.tsv"),
                       MNTG_APPEARANCE=str(preferences / "generated" / "appearance.lua"),
                       MNTG_APPEARANCE_STATE=str(preferences / "state" / "appearance.json"))
            features(env, args)
            profiles = None
            if args.profiles:
                profiles = private_profiles(env)
                prepare(user_config() / "hyprmoncfg", profiles)
            stage(env, CONFIG, profiles)
            verify(env)
            admit(args.sddm)
            env["MNTG_TTY"] = query("loginctl", "show-session", "self", "-p", "TTY", "--value")
            return launch(env)
    with exclusive(runtime), tempfile.TemporaryDirectory(dir=runtime, prefix="") as tmp:
        env = environment(Path(tmp))
        preferences = user_config() / "mntg"
        env.update(MNTG_SERVICE_PREFS=str(preferences / "session-services.json"),
                   MNTG_TEXTURE_PREFS=str(preferences / "texture.json"),
                   MNTG_WINDOW_PREFS=str(preferences / "windows.conf"),
                   MNTG_WEATHER_PREFS=str(preferences / "weather.json"),
                   MNTG_SHORTCUT_PREFS=str(preferences / "shortcuts.tsv"),
                   MNTG_APPEARANCE=str(preferences / "generated" / "appearance.lua"),
                   MNTG_APPEARANCE_STATE=str(preferences / "state" / "appearance.json"))
        features(env, args)
        if (runtime / "pulse/native").is_socket():
            env["PULSE_SERVER"] = "unix:" + str(runtime / "pulse/native")
        profiles = None
        if args.profiles:
            profiles = private_profiles(env)
            prepare(user_config() / "hyprmoncfg", profiles)
        if (runtime / "pipewire-0").is_socket():
            env["PIPEWIRE_RUNTIME_DIR"] = str(runtime)
        stage(env, CONFIG, profiles)
        verify(env)
        admit(args.sddm)
        env["MNTG_TTY"] = query("loginctl", "show-session", "self", "-p", "TTY", "--value")
        return launch(env)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (RuntimeError, OSError, KeyError, subprocess.SubprocessError, ValueError) as error:
        sys.exit(f"MNTG: {error}")
