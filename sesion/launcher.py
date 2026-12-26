"""Catálogo, preferencias y lanzamiento de aplicaciones para MNTG.

No usa shell para construir el comando de la aplicación. El lanzamiento final
pasa por Hyprland con argumentos ya separados y escapados.
"""
import argparse
import configparser
from contextlib import contextmanager
import fcntl
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
import unicodedata

VERSION = 1
MAX_RECENT = 30
MAX_RESULTS = 100
DISPLAY_DEFAULTS = {
    "default_tab": "recents",
    "last_tab": "recents",
    "remember_tab": False,
    "show_pins": True,
    "pin_rows": 1,
    "min_rows": 3,
    "max_rows": 7,
    "show_descriptions": False,
}
WRAPPERS = {
    "env", "flatpak", "snap", "sh", "bash", "zsh", "fish", "dash",
    "python", "python3", "node", "npm", "npx", "bunx", "uvx",
    "gtk-launch", "gio", "dbus-send", "systemd-run", "steam",
}


def _env(env=None):
    return os.environ if env is None else env


def _home(env=None):
    value = _env(env).get("HOME")
    return Path(value) if value else Path.home()


def config_home(env=None):
    value = _env(env).get("XDG_CONFIG_HOME")
    return Path(value) if value else _home(env) / ".config"


def state_home(env=None):
    value = _env(env).get("XDG_STATE_HOME")
    return Path(value) if value else _home(env) / ".local/state"


def data_dirs(env=None):
    env = _env(env)
    home = _home(env)
    data_home = Path(env.get("XDG_DATA_HOME") or home / ".local/share")
    raw = env.get("XDG_DATA_DIRS")
    dirs = [Path(item) for item in (raw if raw is not None else "/usr/local/share:/usr/share").split(":") if item]
    return [data_home, *dirs]


def desktop_dirs(env=None):
    return [directory / "applications" for directory in data_dirs(env)]


def preferences_path(env=None):
    return config_home(env) / "mntg" / "launcher.json"


def recents_path(env=None):
    return state_home(env) / "mntg" / "recientes.json"


def _locale_keys(env=None):
    env = _env(env)
    locale = env.get("LC_ALL") or env.get("LC_MESSAGES") or env.get("LANG") or ""
    locale = locale.split(".", 1)[0].split("@", 1)[0]
    keys = []
    if "_" in locale:
        keys.append(locale)
    if locale:
        keys.append(locale.split("_", 1)[0])
    return keys


def _localized(config, section, key, env=None):
    for locale in _locale_keys(env):
        value = config.get(section, f"{key}[{locale}]", fallback=None)
        if value:
            return value
    return config.get(section, key, fallback="")


def _bool(config, key):
    return config.get("Desktop Entry", key, fallback="false").strip().casefold() in {"1", "true", "yes"}


def _split_exec(text):
    """Separa Exec respetando comillas dobles/simples y escapes."""
    tokens, current = [], []
    quote = None
    escaped = False
    has_token = False
    for char in text:
        if escaped:
            current.append(char)
            escaped = False
            has_token = True
        elif char == "\\" and quote != "'":
            escaped = True
            has_token = True
        elif quote:
            if char == quote:
                quote = None
            else:
                current.append(char)
                has_token = True
        elif char in {'"', "'"}:
            quote = char
            has_token = True
        elif char.isspace():
            if has_token:
                tokens.append("".join(current))
                current, has_token = [], False
        else:
            current.append(char)
            has_token = True
    if quote:
        raise ValueError("Comillas sin cerrar en Exec")
    if escaped:
        current.append("\\")
    if has_token:
        tokens.append("".join(current))
    return tokens


def _expand_exec(tokens, *, icon="", name="", desktop_path="", files=()):
    result = []
    for token in tokens:
        if token in {"%f", "%u"}:
            if files:
                result.append(files[0])
            continue
        if token in {"%F", "%U"}:
            result.extend(files)
            continue
        if token == "%i":
            if icon:
                result.extend(["--icon", icon])
            continue
        if token in {"%c", "%k"}:
            token = token.replace("%c", name).replace("%k", str(desktop_path))
        elif "%" in token:
            out = []
            index = 0
            while index < len(token):
                if token[index] != "%":
                    out.append(token[index])
                    index += 1
                    continue
                if index + 1 >= len(token):
                    raise ValueError("Campo Exec incompleto")
                code = token[index + 1]
                if code == "%":
                    out.append("%")
                elif code in "fu":
                    if files:
                        out.append(files[0])
                elif code in "FU":
                    out.append(" ".join(files))
                elif code == "c":
                    out.append(name)
                elif code == "k":
                    out.append(str(desktop_path))
                elif code == "i":
                    if icon:
                        out.extend(["--icon", icon])
                else:
                    raise ValueError(f"Campo Exec no admitido: %{code}")
                index += 2
            token = "".join(out)
            if not token:
                continue
        result.append(token)
    if not result or not result[0]:
        raise ValueError("Exec vacío")
    return result


def _read_desktop(path):
    parser = configparser.ConfigParser(interpolation=None, strict=False, delimiters=("=",))
    parser.optionxform = str
    parser.read(path, encoding="utf-8")
    if not parser.has_section("Desktop Entry"):
        raise ValueError("Falta [Desktop Entry]")
    return parser


def _desktop_id(path, base):
    relative = path.relative_to(base).with_suffix("")
    return "-".join(relative.parts)


def parse_desktop(path, base, env=None, *, config=None):
    path = Path(path)
    if config is None:
        config = _read_desktop(path)
    entry = config["Desktop Entry"]
    if entry.get("Type", "Application").strip() != "Application":
        return None
    if _bool(config, "Hidden"):
        return None
    desktop_id = _desktop_id(path, Path(base))
    name = _localized(config, "Desktop Entry", "Name", env).strip()
    if not name:
        raise ValueError("Nombre vacío")
    icon = entry.get("Icon", "").strip()
    dbus_activatable = _bool(config, "DBusActivatable")
    try:
        exec_argv = _expand_exec(
            _split_exec(entry.get("Exec", "")),
            icon=icon, name=name, desktop_path=path,
        )
    except ValueError:
        if not dbus_activatable:
            return None
        exec_argv = []
    actions = []
    action_names = [item for item in entry.get("Actions", "").split(";") if item]
    for action_id in action_names:
        section = f"Desktop Action {action_id}"
        if not config.has_section(section):
            continue
        action_name = _localized(config, section, "Name", env).strip() or action_id
        try:
            action_argv = _expand_exec(
                _split_exec(config.get(section, "Exec", fallback="")),
                icon=config.get(section, "Icon", fallback=icon).strip() or icon,
                name=name, desktop_path=path,
            )
        except ValueError:
            continue
        actions.append({"id": action_id, "name": action_name, "exec_argv": action_argv})
    try_exec = entry.get("TryExec", "").strip()
    try_exec_ok = True
    if try_exec:
        resolved = _which(try_exec, env)
        try_exec_ok = resolved is not None
    return {
        "id": desktop_id,
        "path": str(path),
        "name": name,
        "alias": _localized(config, "Desktop Entry", "GenericName", env).strip(),
        "comment": _localized(config, "Desktop Entry", "Comment", env).strip(),
        "icon": icon,
        "categories": [item for item in entry.get("Categories", "").split(";") if item],
        "keywords": [item for item in _localized(config, "Desktop Entry", "Keywords", env).split(";") if item],
        "terminal": _bool(config, "Terminal"),
        "dbus_activatable": dbus_activatable,
        "exec_argv": exec_argv,
        "working_dir": entry.get("Path", "").strip() or None,
        "actions": actions,
        "no_display": _bool(config, "NoDisplay"),
        "try_exec_ok": try_exec_ok,
        "available": try_exec_ok and bool(exec_argv),
    }


def _which(command, env=None):
    if not command:
        return None
    if "/" in command:
        path = Path(command)
        if not path.is_absolute():
            return None
        return str(path) if path.is_file() and os.access(path, os.X_OK) else None
    return shutil.which(command, path=_env(env).get("PATH"))


def catalog(env=None, *, include_no_display=False, dirs=None):
    seen = set()
    entries = []
    for base in (dirs if dirs is not None else desktop_dirs(env)):
        base = Path(base)
        if not base.is_dir():
            continue
        try:
            paths = sorted(base.rglob("*.desktop"))
        except OSError:
            continue
        for path in paths:
            try:
                if path.is_symlink() and not path.exists():
                    continue
                desktop_id = _desktop_id(path, base)
                if desktop_id in seen:
                    continue
                config = _read_desktop(path)
                if _bool(config, "Hidden"):
                    seen.add(desktop_id)
                    continue
                entry = parse_desktop(path, base, env, config=config)
            except (OSError, ValueError, configparser.Error):
                continue
            if entry is None:
                continue
            seen.add(desktop_id)
            if entry["no_display"] and not include_no_display:
                continue
            entries.append(entry)
    entries.sort(key=lambda item: (item["name"].casefold(), item["id"]))
    return entries


def lookup(app_id, env=None, *, dirs=None):
    for entry in catalog(env, include_no_display=True, dirs=dirs):
        if entry["id"] == app_id:
            return entry
    return None


def executable_info(entry, env=None):
    if entry.get("dbus_activatable"):
        return {"path": None, "reason": "Activación mediante D-Bus"}
    argv = entry.get("exec_argv") or []
    if not argv:
        return {"path": None, "reason": "Exec vacío"}
    command = argv[0]
    base = Path(command).name
    if base in WRAPPERS:
        return {"path": None, "reason": f"Activación indirecta mediante {base}"}
    if "/" in command:
        path = Path(command)
        if not path.is_absolute() and entry.get("working_dir"):
            path = Path(entry["working_dir"]) / path
        if not path.is_file() or not os.access(path, os.X_OK):
            return {"path": None, "reason": "El ejecutable indicado no existe"}
        target = path.resolve()
        try:
            with target.open("rb") as stream:
                head = stream.read(2)
        except OSError:
            return {"path": None, "reason": "No se pudo leer el ejecutable"}
        if head == b"#!":
            return {"path": None, "reason": "Script intermediario"}
        return {"path": str(target), "reason": ""}
    found = _which(command, env)
    if not found:
        return {"path": None, "reason": "No se encontró el ejecutable"}
    try:
        with Path(found).open("rb") as stream:
            if stream.read(2) == b"#!":
                return {"path": None, "reason": "Script intermediario"}
    except OSError:
        return {"path": None, "reason": "No se pudo leer el ejecutable"}
    return {"path": found, "reason": ""}


def normalize(text):
    decomposed = unicodedata.normalize("NFKD", str(text))
    return "".join(char for char in decomposed if not unicodedata.combining(char)).casefold().strip()


def _score(entry, query):
    name = normalize(entry["name"])
    if name == query:
        return 1000
    if name.startswith(query):
        return 800
    if query in name:
        return 600
    fields = [entry.get("alias", ""), entry.get("comment", ""), " ".join(entry.get("keywords", [])),
              " ".join(entry.get("categories", [])), entry["id"]]
    if any(query in normalize(field) for field in fields):
        return 400
    tokens = query.split()
    haystack = normalize(" ".join([entry["name"], entry.get("alias", ""),
                                   entry.get("comment", ""), entry["id"],
                                   " ".join(entry.get("keywords", [])),
                                   " ".join(entry.get("categories", []))]))
    if tokens and all(token in haystack for token in tokens):
        return 300
    return 0


def search(query, env=None, *, entries=None, limit=MAX_RESULTS, dirs=None):
    query = normalize(query)
    if not query:
        return []
    entries = catalog(env, dirs=dirs) if entries is None else entries
    scored = []
    for entry in entries:
        if not entry.get("available", True):
            continue
        score = _score(entry, query)
        if score:
            scored.append((score, len(entry["name"]), entry["id"], entry))
    scored.sort(key=lambda item: (-item[0], item[1], item[2]))
    return [item[3] for item in scored[:max(1, min(limit, MAX_RESULTS))]]


def _empty_preferences():
    return {"version": VERSION, "order": [], "recents_enabled": True, **DISPLAY_DEFAULTS}


def validate_preferences(data):
    if not isinstance(data, dict) or data.get("version") != VERSION:
        raise ValueError("Versión de preferencias no compatible")
    if not isinstance(data.get("recents_enabled", True), bool):
        raise ValueError("recents_enabled debe ser booleano")
    order = data.get("order")
    if not isinstance(order, list):
        raise ValueError("order debe ser una lista")
    seen = set()
    clean = []
    for item in order:
        if not isinstance(item, dict) or item.get("type") not in ("app", "folder"):
            raise ValueError("Elemento de order inválido")
        if item["type"] == "app":
            app_id = item.get("id")
            if not isinstance(app_id, str) or not app_id or app_id in seen:
                raise ValueError("Aplicación duplicada o inválida")
            seen.add(app_id)
            clean.append({"type": "app", "id": app_id})
        else:
            name = item.get("name")
            apps = item.get("apps")
            if not isinstance(name, str) or not name.strip() or not isinstance(apps, list):
                raise ValueError("Carpeta inválida")
            folder_apps = []
            for app_id in apps:
                if not isinstance(app_id, str) or not app_id or app_id in seen:
                    raise ValueError("Aplicación duplicada o inválida en carpeta")
                seen.add(app_id)
                folder_apps.append(app_id)
            clean.append({"type": "folder", "name": name.strip(), "apps": folder_apps})
    display = {key: data.get(key, default) for key, default in DISPLAY_DEFAULTS.items()}
    for key, value in display.items():
        if type(value) is not type(DISPLAY_DEFAULTS[key]):
            raise ValueError(f"Preferencia inválida: {key}")
    if any(display[key] not in ("recents", "az") for key in ("default_tab", "last_tab")):
        raise ValueError("Pestaña del lanzador inválida")
    if not 0 <= display["pin_rows"] <= 2:
        raise ValueError("Las filas de fijados deben estar entre 0 y 2")
    if not (1 <= display["min_rows"] <= 8 and display["min_rows"] <= display["max_rows"] <= 12):
        raise ValueError("Rango de filas visibles inválido")
    return {"version": VERSION, "order": clean,
            "recents_enabled": data.get("recents_enabled", True), **display}


def _atomic_json(path, data):
    path = Path(path)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    tmp = Path(temporary)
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


def load_preferences(env=None):
    path = preferences_path(env)
    try:
        return validate_preferences(json.loads(path.read_text(encoding="utf-8")))
    except FileNotFoundError:
        return _empty_preferences()
    except OSError as error:
        raise ValueError(f"Preferencias inválidas: {error}") from error
    except ValueError as error:
        # Un archivo dañado no debe impedir abrir apps: se aparta sin borrarlo.
        damaged = path.with_name(f"{path.name}.corrupto-{time.time_ns()}")
        try:
            path.replace(damaged)
        except OSError:
            damaged = path
        print(f"Lanzador: preferencias inválidas ({error}); se conservan en {damaged}", file=sys.stderr)
        return _empty_preferences()


def save_preferences(data, env=None):
    clean = validate_preferences(data)
    _atomic_json(preferences_path(env), clean)
    return clean


def resolved_pins(preferences, entries):
    by_id = {entry["id"]: entry for entry in entries}
    result = []
    for item in preferences["order"]:
        if item["type"] == "app":
            entry = by_id.get(item["id"])
            result.append({"type": "app", "id": item["id"], "available": entry is not None,
                           "entry": entry})
        else:
            apps = []
            for app_id in item["apps"]:
                entry = by_id.get(app_id)
                apps.append({"id": app_id, "available": entry is not None, "entry": entry})
            result.append({"type": "folder", "name": item["name"], "apps": apps})
    return result


def load_recents(env=None):
    path = recents_path(env)
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return []
    except (OSError, ValueError) as error:
        raise ValueError(f"Historial inválido: {error}") from error
    if (not isinstance(data, dict) or data.get("version") != VERSION
            or not isinstance(data.get("ids"), list)
            or not all(isinstance(item, str) and item for item in data["ids"])):
        raise ValueError("Historial inválido")
    return data["ids"][:MAX_RECENT]


def add_recent(app_id, env=None, *, max_items=MAX_RECENT):
    if not isinstance(app_id, str) or not app_id:
        raise ValueError("ID de aplicación inválido")
    if max_items < 1:
        raise ValueError("max_items debe ser positivo")
    with _lock_recents(env) as path:
        ids = [item for item in load_recents(env) if item != app_id]
        ids.insert(0, app_id)
        ids = ids[:min(max_items, MAX_RECENT)]
        _atomic_json(path, {"version": VERSION, "ids": ids})
        return ids


@contextmanager
def _lock_recents(env):
    path = recents_path(env)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    lock = path.with_suffix(".lock")
    fd = os.open(lock, os.O_WRONLY | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield path
    finally:
        os.close(fd)


def clear_recents(env=None):
    with _lock_recents(env) as path:
        _atomic_json(path, {"version": VERSION, "ids": []})


def forget_recent(app_id, env=None):
    with _lock_recents(env) as path:
        ids = load_recents(env)
        if app_id in ids:
            _atomic_json(path, {"version": VERSION, "ids": [item for item in ids if item != app_id]})


def _lua_quote(value):
    return '"' + str(value).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "\\r") + '"'


def launch_command(entry, env=None, *, workspace=None, follow=True, terminal=None):
    if not entry.get("exec_argv"):
        raise ValueError("La aplicación no tiene Exec")
    if not entry.get("try_exec_ok", True):
        raise ValueError("TryExec no está disponible")
    argv = list(entry["exec_argv"])
    extra_env = {}
    try:
        import app_theme
        override = app_theme.launch_override(entry, env)
        if override:
            argv = list(override["argv"])
            extra_env = dict(override.get("env") or {})
    except (ImportError, ValueError, OSError):
        extra_env = {}
    if entry.get("terminal"):
        term = terminal or _env(env).get("MNTG_TERMINAL") or "foot"
        argv = [term, "-e", *argv]
    if extra_env:
        argv = ["/usr/bin/env", *[f"{key}={value}" for key, value in sorted(extra_env.items())], *argv]
    if workspace in (None, "", "current"):
        if not follow:
            raise ValueError("Abrir en segundo plano requiere un espacio explícito")
        workspace = None
    command = shlex.join(argv)
    working_dir = entry.get("working_dir")
    if working_dir:
        if not Path(working_dir).is_dir():
            raise ValueError("El directorio de trabajo no existe")
        command = f"cd -- {shlex.quote(working_dir)} && exec {command}"
    else:
        command = f"exec {command}"
    if workspace is None:
        lua = f"hl.dsp.exec_cmd({_lua_quote(command)})"
    else:
        rule_workspace = str(workspace) + ("" if follow else " silent")
        lua = f"hl.dsp.exec_cmd({_lua_quote(command)}, {{ workspace = {_lua_quote(rule_workspace)} }})"
    return ["/usr/bin/hyprctl", "eval", f"hl.dispatch({lua})"]


def launch(app_id, env=None, *, workspace=None, follow=True, runner=None, dry_run=False,
           terminal=None, dirs=None, record_recent=True, desktop_action=None):
    entry = lookup(app_id, env, dirs=dirs)
    if entry is None:
        raise ValueError(f"Aplicación no encontrada: {app_id}")
    if desktop_action is not None:
        selected = next((action for action in entry["actions"] if action["id"] == desktop_action), None)
        if selected is None:
            raise ValueError("Acción de escritorio no encontrada")
        entry = dict(entry, exec_argv=selected["exec_argv"])
    command = launch_command(entry, env, workspace=workspace, follow=follow, terminal=terminal)
    if dry_run:
        return {"id": app_id, "command": command, "argv": entry["exec_argv"]}
    remember = record_recent and load_preferences(env)["recents_enabled"]
    run = runner or (lambda argv: subprocess.run(argv, env=env, check=True, capture_output=True, timeout=5))
    run(command)
    if remember:
        add_recent(app_id, env)
    return {"id": app_id, "command": command, "argv": entry["exec_argv"]}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("list")
    search_cmd = sub.add_parser("search")
    search_cmd.add_argument("query")
    search_cmd.add_argument("--limit", type=int, default=MAX_RESULTS)
    show = sub.add_parser("show")
    show.add_argument("id")
    launch_cmd = sub.add_parser("launch")
    launch_cmd.add_argument("id")
    launch_cmd.add_argument("--workspace")
    launch_cmd.add_argument("--no-follow", action="store_true")
    launch_cmd.add_argument("--dry-run", action="store_true")
    sub.add_parser("recents")
    sub.add_parser("clear-recents")
    args = parser.parse_args(argv)
    try:
        if args.action == "list":
            print(json.dumps(catalog(), ensure_ascii=False))
        elif args.action == "search":
            print(json.dumps(search(args.query, limit=args.limit), ensure_ascii=False))
        elif args.action == "show":
            entry = lookup(args.id)
            if entry is None:
                raise ValueError(f"Aplicación no encontrada: {args.id}")
            entry = dict(entry, location=executable_info(entry))
            print(json.dumps(entry, ensure_ascii=False))
        elif args.action == "launch":
            print(json.dumps(launch(args.id, workspace=args.workspace,
                                    follow=not args.no_follow, dry_run=args.dry_run),
                             ensure_ascii=False))
        elif args.action == "recents":
            print(json.dumps(load_recents(), ensure_ascii=False))
        elif args.action == "clear-recents":
            clear_recents()
        return 0
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"Lanzador: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
