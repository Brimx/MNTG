"""Servicio previo de gamebar: modo juego, perfil MangoHud y límite de FPS."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

VERSION = 1
HYPRCTL = "/usr/bin/hyprctl"
MANGOHUD = "/usr/bin/mangohud"
GAME_ID_RE = re.compile(r"^[A-Za-z0-9_.:-]+$")
HYPR_OPTIONS = (
    "animations:enabled",
    "decoration:blur:enabled",
    "decoration:shadow:enabled",
)
DEFAULT_CONFIG = {
    "version": VERSION,
    "enabled": False,
    "game_mode": False,
    "fps_limit": 0,
    "show_fps": True,
    "mangohud": True,
    "profiles": {},
    "previous_hypr": {},
}
FPS_STALE_SECONDS = 5.0
MAX_TELEMETRY_BYTES = 131072


def _run(argv):
    return subprocess.run(argv, check=True, capture_output=True, text=True, timeout=5)


def _env(env=None):
    return os.environ if env is None else env


def config_home(env=None):
    value = _env(env).get("XDG_CONFIG_HOME")
    if value:
        return Path(value)
    home = _env(env).get("HOME")
    return (Path(home) if home else Path.home()) / ".config"


def config_path(env=None):
    return config_home(env) / "mntg" / "gamebar" / "config.json"


def mangohud_path(env=None):
    return config_home(env) / "mntg" / "gamebar" / "MangoHud.conf"


def telemetry_log_dir(env=None):
    override = _env(env).get("MNTG_FPS_LOG_DIR")
    if override:
        return Path(override)
    runtime = _env(env).get("XDG_RUNTIME_DIR")
    if runtime:
        return Path(runtime) / "mntg" / "mangohud"
    return None


def telemetry_json_path(env=None):
    runtime = _env(env).get("XDG_RUNTIME_DIR")
    if runtime:
        return Path(runtime) / "mntg-fps.json"
    return None


def _empty_telemetry(stale=False):
    return {
        "available": False,
        "fps": None,
        "frametime_ms": None,
        "avg_fps": None,
        "low_1pct_fps": None,
        "samples": [],
        "source": "",
        "stale": bool(stale),
    }


def _safe_float(value):
    try:
        num = float(value)
    except (TypeError, ValueError):
        return None
    if num != num or num < 0 or num > 10000:
        return None
    return num


def _summarize_samples(fps_values, frametime_values, source):
    if not fps_values:
        return _empty_telemetry()
    recent = fps_values[-60:]
    ordered = sorted(recent)
    low_index = max(0, int(len(ordered) * 0.01))
    avg = sum(recent[-30:]) / len(recent[-30:])
    frametime = frametime_values[-1] if frametime_values else (1000.0 / recent[-1] if recent[-1] > 0 else None)
    return {
        "available": True,
        "fps": round(recent[-1], 1),
        "frametime_ms": round(frametime, 2) if frametime is not None else None,
        "avg_fps": round(avg, 1),
        "low_1pct_fps": round(ordered[low_index], 1),
        "samples": [round(v, 1) for v in recent[-24:]],
        "source": source,
        "stale": False,
    }


def _parse_mangohud_csv(path):
    if path.is_symlink() or not path.is_file():
        return None
    try:
        size = path.stat().st_size
        with path.open("rb") as fh:
            head = fh.read(min(size, 4096)).decode("utf-8", errors="replace")
            if size > MAX_TELEMETRY_BYTES:
                fh.seek(size - MAX_TELEMETRY_BYTES)
                tail = fh.read(MAX_TELEMETRY_BYTES).decode("utf-8", errors="replace")
                lines = head.splitlines()[:8] + tail.splitlines()[1:]
            else:
                fh.seek(0)
                lines = fh.read(size).decode("utf-8", errors="replace").splitlines()
    except OSError:
        return None
    fps_idx = None
    ft_idx = None
    data_start = 0
    for idx, line in enumerate(lines[:10]):
        cols = [col.strip().lower() for col in line.split(",")]
        if "fps" in cols:
            fps_idx = cols.index("fps")
            ft_idx = cols.index("frametime") if "frametime" in cols else None
            data_start = idx + 1
            break
    if fps_idx is None:
        return None
    fps_values = []
    ft_values = []
    for line in lines[data_start:]:
        if not line or "," not in line:
            continue
        parts = line.split(",")
        if len(parts) <= fps_idx:
            continue
        fps = _safe_float(parts[fps_idx])
        if fps is None:
            continue
        fps_values.append(fps)
        if ft_idx is not None and len(parts) > ft_idx:
            ft = _safe_float(parts[ft_idx])
            if ft is not None:
                ft_values.append(ft)
    if not fps_values:
        return None
    return _summarize_samples(fps_values, ft_values, "mangohud-csv")


def read_fps_telemetry(env=None, now=None, stale_seconds=FPS_STALE_SECONDS):
    current = time.time() if now is None else float(now)
    stale_seen = False

    log_dir = telemetry_log_dir(env)
    if log_dir and log_dir.is_dir() and not log_dir.is_symlink():
        candidates = []
        try:
            for entry in log_dir.iterdir():
                if entry.suffix.lower() != ".csv" or entry.is_symlink() or not entry.is_file():
                    continue
                try:
                    mtime = entry.stat().st_mtime
                except OSError:
                    continue
                candidates.append((mtime, entry))
        except OSError:
            candidates = []
        candidates.sort(key=lambda item: item[0], reverse=True)
        for mtime, entry in candidates[:5]:
            if current - mtime > stale_seconds:
                stale_seen = True
                break
            parsed = _parse_mangohud_csv(entry)
            if parsed is not None:
                return parsed

    json_path = telemetry_json_path(env)
    if json_path and not json_path.is_symlink() and json_path.is_file():
        try:
            stat = json_path.stat()
            if current - stat.st_mtime > stale_seconds:
                stale_seen = True
            elif stat.st_size <= MAX_TELEMETRY_BYTES:
                data = json.loads(json_path.read_text(encoding="utf-8"))
                if isinstance(data, dict):
                    fps = _safe_float(data.get("fps"))
                    if fps is not None:
                        raw_samples = data.get("samples")
                        samples = []
                        if isinstance(raw_samples, list):
                            for item in raw_samples[-60:]:
                                val = _safe_float(item)
                                if val is not None:
                                    samples.append(val)
                        if not samples:
                            samples = [fps]
                        ft = _safe_float(data.get("frametime_ms"))
                        ft_list = [ft] if ft is not None else []
                        return _summarize_samples(samples, ft_list, "runtime-json")
        except (OSError, ValueError):
            pass

    return _empty_telemetry(stale=stale_seen)


def _valid_limit(value):
    return (type(value) is int and (value == 0 or 20 <= value <= 240))


def validate_config(data):
    if not isinstance(data, dict) or data.get("version") != VERSION:
        raise ValueError("Versión de gamebar no compatible")
    for key in ("enabled", "game_mode", "show_fps", "mangohud"):
        if not isinstance(data.get(key, False), bool):
            raise ValueError(f"{key} debe ser booleano")
    limit = data.get("fps_limit", 0)
    if not _valid_limit(limit):
        raise ValueError("Límite de FPS inválido: 0 o entre 20 y 240")
    profiles = data.get("profiles", {})
    if not isinstance(profiles, dict):
        raise ValueError("Perfiles inválidos")
    clean_profiles = {}
    for game_id, profile in profiles.items():
        if not isinstance(game_id, str) or not GAME_ID_RE.fullmatch(game_id) or not isinstance(profile, dict):
            raise ValueError("Perfil de juego inválido")
        clean = {}
        for key in ("fps_limit", "show_fps", "mangohud"):
            if key not in profile:
                continue
            value = profile[key]
            if key == "fps_limit":
                if not _valid_limit(value):
                    raise ValueError("Límite de FPS de perfil inválido")
            elif not isinstance(value, bool):
                raise ValueError(f"{key} de perfil debe ser booleano")
            clean[key] = value
        clean_profiles[game_id] = clean
    previous = data.get("previous_hypr", {})
    if not isinstance(previous, dict):
        raise ValueError("Estado previo de Hyprland inválido")
    clean_previous = {}
    for key, value in previous.items():
        if key not in HYPR_OPTIONS or not isinstance(value, (bool, type(None))):
            raise ValueError("Estado previo de Hyprland inválido")
        clean_previous[key] = value
    return {
        "version": VERSION,
        "enabled": data.get("enabled", False),
        "game_mode": data.get("game_mode", False),
        "fps_limit": limit,
        "show_fps": data.get("show_fps", True),
        "mangohud": data.get("mangohud", True),
        "profiles": clean_profiles,
        "previous_hypr": clean_previous,
        "mode_instance": str(data.get("mode_instance", "")),
    }


def _atomic_json(path, data):
    path = Path(path)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as output:
            json.dump(data, output, ensure_ascii=False, indent=2, sort_keys=True)
            output.write("\n")
        tmp.replace(path)
    except BaseException:
        try:
            tmp.unlink(missing_ok=True)
        except OSError:
            pass
        raise


def load_config(env=None):
    try:
        data = json.loads(config_path(env).read_text(encoding="utf-8"))
    except FileNotFoundError:
        return validate_config(DEFAULT_CONFIG)
    except (OSError, ValueError) as error:
        raise ValueError(f"Configuración de gamebar inválida: {error}") from error
    clean = validate_config(data)
    if clean["mode_instance"] != _env(env).get("HYPRLAND_INSTANCE_SIGNATURE", ""):
        clean.update(game_mode=False, previous_hypr={}, mode_instance="", enabled=False)
    return clean


def save_config(data, env=None):
    clean = validate_config(data)
    _atomic_json(config_path(env), clean)
    return clean


def mangohud_config(settings, log_dir=None):
    clean = validate_config(settings)
    lines = [
        "# Generado por MNTG gamebar",
        "fps",
        "fps_sampling_period=500",
        "position=top-left",
        "font_size=16",
        "background_alpha=0.35",
        "round_corner=0",
        "toggle_hud=Shift_R+F12",
    ]
    if clean["fps_limit"]:
        lines.extend([f"fps_limit={clean['fps_limit']}", "fps_limit_method=early"])
    if not clean["show_fps"]:
        lines.append("no_display")
    if log_dir:
        lines.extend([f"output_folder={log_dir}", "log_interval=100", "autostart_log=1", "permit_upload=0"])
    return "\n".join(lines) + "\n"


def _write_mangohud_config(path, settings, log_dir=None):
    contents = mangohud_config(settings, log_dir=log_dir)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    output = tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent,
                                         delete=False)
    tmp = Path(output.name)
    try:
        with output:
            output.write(contents)
        tmp.replace(path)
    finally:
        tmp.unlink(missing_ok=True)
    return path


def write_mangohud_config(settings, env=None):
    return _write_mangohud_config(mangohud_path(env), settings)


def set_limit(limit, env=None):
    config = load_config(env)
    config["fps_limit"] = limit
    config = save_config(config, env)
    write_mangohud_config(config, env)
    return config


def mangohud_available():
    return Path(MANGOHUD).is_file() and os.access(MANGOHUD, os.X_OK)


def mangohud_env(settings, env=None):
    clean = validate_config(settings)
    if not clean["enabled"] or not clean["mangohud"]:
        return {}
    path = write_mangohud_config(clean, env)
    return {"MANGOHUD_CONFIGFILE": str(path)}


def game_profile(config, game_id):
    clean = validate_config(config)
    if not isinstance(game_id, str) or not GAME_ID_RE.fullmatch(game_id):
        raise ValueError("ID de juego inválido")
    profile = dict(clean)
    profile["previous_hypr"] = {}
    profile.update(clean["profiles"].get(game_id, {}))
    return profile


def set_profile(game_id, changes, env=None):
    if not isinstance(game_id, str) or not GAME_ID_RE.fullmatch(game_id):
        raise ValueError("ID de juego inválido")
    config = load_config(env)
    if not isinstance(changes, dict):
        raise ValueError("Cambios de perfil inválidos")
    profile = dict(config["profiles"].get(game_id, {}))
    for key, value in changes.items():
        if key not in {"fps_limit", "show_fps", "mangohud"}:
            raise ValueError(f"Campo de perfil no permitido: {key}")
        if key == "fps_limit":
            if not _valid_limit(value):
                raise ValueError("Límite de FPS inválido")
        elif not isinstance(value, bool):
            raise ValueError(f"{key} debe ser booleano")
        profile[key] = value
    config["profiles"][game_id] = profile
    return save_config(config, env)


def run_game(game_id, command, env=None):
    if not command or not command[0] or command[0].startswith("-"):
        raise ValueError("Programa de juego inválido")
    profile = game_profile(load_config(env), game_id)
    launch_env = dict(_env(env))
    if profile["mangohud"]:
        if not mangohud_available():
            raise ValueError("MangoHud no está disponible")
        log_dir = telemetry_log_dir(env)
        if log_dir:
            log_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
        path = mangohud_path(env).parent / "profiles" / f"{game_id}.conf"
        _write_mangohud_config(path, profile, log_dir=log_dir)
        launch_env.pop("MANGOHUD_CONFIG", None)
        launch_env["MANGOHUD_CONFIGFILE"] = str(path.absolute())
        command = [MANGOHUD, *command]
    else:
        launch_env.pop("MANGOHUD", None)
    os.execvpe(command[0], command, launch_env)


def _option_value(name, runner):
    result = runner([HYPRCTL, "getoption", name, "-j"])
    stdout = getattr(result, "stdout", result)
    try:
        data = json.loads(stdout)
    except (TypeError, ValueError):
        return None
    if isinstance(data, dict):
        if isinstance(data.get("int"), int):
            return bool(data["int"])
        if isinstance(data.get("bool"), bool):
            return data["bool"]
        if isinstance(data.get("value"), bool):
            return data["value"]
    return None


def _hypr_config_lua(values):
    def b(value):
        return "true" if value else "false"
    return (
        "hl.config({ animations = { enabled = " + b(values["animations:enabled"])
        + " }, decoration = { blur = { enabled = " + b(values["decoration:blur:enabled"])
        + " }, shadow = { enabled = " + b(values["decoration:shadow:enabled"]) + " } } })"
    )


def set_game_mode(enable, env=None, runner=_run):
    config = load_config(env)
    if bool(enable) == config["game_mode"]:
        return config
    if enable:
        previous = {name: _option_value(name, runner) for name in HYPR_OPTIONS}
        if None in previous.values():
            raise ValueError("No se pudieron leer los efectos de Hyprland")
        config["mode_instance"] = _env(env).get("HYPRLAND_INSTANCE_SIGNATURE", "")
        config["previous_hypr"] = previous
        values = {name: False for name in HYPR_OPTIONS}
    else:
        previous = config.get("previous_hypr", {})
        if any(previous.get(name) is None for name in HYPR_OPTIONS):
            raise ValueError("Falta el estado anterior de Hyprland")
        values = previous
        config["mode_instance"] = ""
        config["previous_hypr"] = {}
    runner([HYPRCTL, "eval", _hypr_config_lua(values)])
    config["game_mode"] = bool(enable)
    try:
        save_config(config, env)
    except OSError:
        rollback = previous if enable else {name: False for name in HYPR_OPTIONS}
        runner([HYPRCTL, "eval", _hypr_config_lua(rollback)])
        raise
    return config


def toggle_gamebar(env=None, runner=_run):
    config = load_config(env)
    enabled = not config["enabled"]
    config["enabled"] = enabled
    save_config(config, env)
    config = set_game_mode(enabled, env, runner)
    write_mangohud_config(config, env)
    return config


def recording_script(env=None):
    return _env(env).get("MNTG_RECORDER") or str(Path(__file__).with_name("recording.py"))


def toggle_recording(env=None, runner=_run):
    script = Path(recording_script(env))
    if not script.is_file():
        raise ValueError("La grabación no está disponible en esta sesión")
    return runner(["/usr/bin/python3", "-B", "-E", "-s", str(script), "toggle"])


def capture(action="screenshot"):
    if action not in {"screenshot", "region", "ocr"}:
        raise ValueError("Captura inválida")
    import actions
    return actions.perform(action)


def status(env=None):
    config = load_config(env)
    recording = None
    root = _env(env).get("XDG_RUNTIME_DIR")
    if root:
        try:
            recording = json.loads((Path(root) / "mntg-recording.json").read_text())
        except (OSError, ValueError):
            recording = None
    return {
        "config": config,
        "mangohud_available": mangohud_available(),
        "config_path": str(config_path(env)),
        "mangohud_path": str(mangohud_path(env)),
        "recording": recording,
        "telemetry": read_fps_telemetry(env),
    }


def handle(request, env=None):
    action = request["action"]
    if action == "telemetry":
        return {"telemetry": read_fps_telemetry(env)}
    if action in ("mode", "capture"):
        # Las acciones gráficas usan el entorno del proceso y su compositor.
        if (env is not None or os.environ.get("MNTG_TEST")
                or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
                or not os.environ.get("WAYLAND_DISPLAY")):
            raise ValueError("No hay compositor de MNTG")
    if action == "mode":
        enabled = request["enabled"]
        if not isinstance(enabled, bool):
            raise ValueError("El modo juego requiere un valor booleano")
        set_game_mode(enabled)
    elif action == "limit":
        set_limit(request["fps_limit"], env)
    elif action == "profile":
        set_profile(request["game_id"], request["changes"], env)
    elif action == "capture":
        if request.get("capture", "screenshot") != "screenshot":
            raise ValueError("Captura inválida")
        capture("screenshot")
    elif action != "status":
        raise ValueError("Operación inválida")
    return status(env)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("status")
    sub.add_parser("toggle")
    mode = sub.add_parser("mode")
    mode.add_argument("value", choices=["on", "off"])
    limit = sub.add_parser("limit")
    limit.add_argument("value", type=int)
    sub.add_parser("mangohud-config")
    sub.add_parser("record")
    capture_cmd = sub.add_parser("capture")
    capture_cmd.add_argument("kind", choices=["screenshot", "region", "ocr"], nargs="?", default="screenshot")
    run_cmd = sub.add_parser("run", help="Lanza un juego con su perfil privado")
    run_cmd.add_argument("command", metavar="GAME_ID -- PROGRAMA [ARGS ...]",
                         nargs=argparse.REMAINDER)
    args = parser.parse_args(argv)
    try:
        if args.action == "status":
            print(json.dumps(status(), ensure_ascii=False))
        elif args.action == "toggle":
            print(json.dumps(toggle_gamebar(), ensure_ascii=False))
        elif args.action == "mode":
            print(json.dumps(set_game_mode(args.value == "on"), ensure_ascii=False))
        elif args.action == "limit":
            print(json.dumps(set_limit(args.value), ensure_ascii=False))
        elif args.action == "mangohud-config":
            print(json.dumps({"path": str(write_mangohud_config(load_config()))},
                             ensure_ascii=False))
        elif args.action == "record":
            toggle_recording()
        elif args.action == "capture":
            capture(args.kind)
        elif args.action == "run":
            if len(args.command) < 3 or args.command[1] != "--":
                run_cmd.error("usa run GAME_ID -- PROGRAMA [ARGS ...]")
            run_game(args.command[0], args.command[2:])
        return 0
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"Gamebar: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
