"""Inventario de Ajustes bajo demanda y tamaño privado de la ventana."""
import configparser
import fcntl
import json
import math
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time

import actions
import capture_prefs
import clipboard
import connectivity
import display
import launcher
import performance
import storage

DEFAULT_SIZE = {"width": 960, "height": 660}
TEXTURE_LEVELS = {"subtle", "normal", "vivid"}
KEY_PATTERN = re.compile(r"(?:(?:CTRL|ALT|SHIFT|SUPER) \+ )*(?:[A-Z0-9]|F(?:[1-9]|1[0-2])|PERIOD)")
FUNCTION_KEY = re.compile(r"F(?:[1-9]|1[0-2])")
UNKNOWN = "Desconocido"
HYPR_DIR = Path(__file__).resolve().parent / "hypr"
# Carga únicamente los módulos de entrada del proyecto. Los despachadores
# devuelven descripciones y los callbacks de los atajos nunca se ejecutan.
# Audio y brillo se lanzan sin Python: se reconocen por su orden completa.
INPUT_LUA = "local DIRECT = {%s}\n" % ", ".join(
    f'[{json.dumps(" ".join(argv))}] = "{name}"' for name, argv in actions.COMMANDS.items()) + r"""
package.path = "./?.lua"
package.cpath = ""
package.loaded.scheme = setmetatable({}, { __index = function() return "" end })

local function dispatcher(name)
    return setmetatable({}, {
        __index = function(_, key) return dispatcher(name .. "." .. key) end,
        __call = function(_, arg)
            if name == ".exec_cmd" and type(arg) == "string" then
                return DIRECT[arg]
                    or arg:match("^/usr/bin/python3 %-I .- (%S+)$")
                    or arg:match('^"%$MNTG_DAEMON" media (%S+)$')
                    or arg:match('^"%$MNTG_DAEMON" volume (%S+)$')
                    or arg:match("call drawers toggle (%w+)$")
                    or arg:match("call desktop (%w+)$")
                    or (arg:find("^hyprctl switchxkblayout") and "layout")
                    or "exec_cmd"
            end
            return name
        end,
    })
end
hl = {
    dsp = dispatcher(""),
    bind = function(key, action)
        print("bind", key, type(action) == "string" and action or "callback")
    end,
    gesture = function(gesture)
        local action = gesture.action
        if type(action) == "function" then
            -- media_action retiene el nombre, sin necesidad de disparar el gesto.
            for index = 1, debug.getinfo(action, "u").nups do
                local name, value = debug.getupvalue(action, index)
                if name == "name" then
                    action = value
                    break
                end
            end
        end
        print("gesture", gesture.fingers .. ":" .. gesture.direction,
            type(action) == "string" and action or "callback")
    end,
    device = function() end,
    config = function(config)
        local input = config.input
        if input then
            for _, name in ipairs({"kb_layout", "repeat_delay", "repeat_rate"}) do
                print("input", name, input[name])
            end
            for _, name in ipairs({"natural_scroll", "tap_to_click", "disable_while_typing"}) do
                print("input", name, input.touchpad[name])
            end
        end
    end,
}
local editable = require(arg[1])
if arg[1] == "keybinds" then
    for _, key in ipairs(editable) do print("editable", key, "-") end
    require("gestures")
end
"""
BIND_ACTIONS = {
    ".exit": "Salir de Hyprland", ".window.close": "Cerrar ventana",
    ".window.fullscreen": "Cambiar modo de pantalla", ".window.float": "Cambiar modo flotante",
    ".window.pin": "Fijar ventana", ".window.drag": "Arrastrar ventana",
    ".window.resize": "Redimensionar ventana", ".window.center": "Centrar ventana",
    ".window.move": "Mover ventana", ".window.cycle_next": "Recorrer ventanas",
    ".group.next": "Siguiente ventana del grupo", ".group.prev": "Ventana anterior del grupo",
    ".group.toggle": "Agrupar ventanas", ".group.lock": "Bloquear grupo",
    ".focus": "Cambiar foco", ".workspace.toggle_special": "Alternar espacio especial",
    "layout": "Cambiar distribución de teclado", "overview": "Vista general",
    "launcher": "Lanzador", "clipboard": "Historial del portapapeles", "emoji": "Selector de emojis",
    "gamebar": "Gamebar", "control": "Centro de control", "alerts": "Notificaciones",
    "restartShell": "Reiniciar shell", "session": "Menú de sesión",
    "freeze": "Congelar captura", "screenshot": "Captura de pantalla",
    "region": "Capturar una región", "ocr": "Reconocer texto", "picker": "Selector de color",
    "next": "Siguiente pista", "previous": "Pista anterior", "play-pause": "Reproducir o pausar",
    "stop": "Detener reproducción", "mute": "Silenciar audio", "mic-mute": "Silenciar micrófono",
    "volume-up": "Subir volumen", "volume-down": "Bajar volumen",
    "brightness-up": "Subir brillo", "brightness-down": "Bajar brillo",
}
KEY_ACTIONS = {
    "SUPER + P": "Proyectar", "SUPER + I": "Abrir Ajustes", "SUPER + SUPER_L": "Abrir lanzador al soltar",
    "CTRL + SUPER + R": "Reiniciar shell",
    "SUPER + T": "Abrir terminal", "SUPER + W": "Abrir navegador",
    "SUPER + C": "Abrir editor", "SUPER + E": "Abrir gestor de archivos",
    "CTRL + ALT + V": "Abrir ajustes de audio", "SUPER + L": "Bloquear sesión",
    "SUPER + SHIFT + L": "Bloquear y suspender", "CTRL + ALT + R": "Alternar grabación",
    "SUPER + ALT + R": "Alternar grabación con audio",
    "SUPER + SHIFT + ALT + R": "Alternar grabación de región",
    "SUPER + ALT + G": "Ir al espacio 10 o volver",
    "SUPER + S": "Alternar el espacio especial activo", "CTRL + SHIFT + ESCAPE": "Monitor del sistema",
    "CTRL + SUPER + SHIFT + DOWN": "Mover ventana al espacio normal",
    "CTRL + SUPER + ALT + BACKSLASH": "Redimensionar y centrar ventana",
    "SUPER + ALT + BACKSLASH": "Fijar ventana flotante en una esquina",
}
NUMBER_ACTIONS = {
    "SUPER": "Ir al espacio dentro de la decena",
    "SUPER + ALT": "Mover ventana dentro de la decena",
    "SUPER + SHIFT": "Enviar ventana sin seguirla",
    "CTRL + SUPER": "Cambiar de decena manteniendo la posición",
    "CTRL + SUPER + ALT": "Mover ventana a otra decena",
}
GESTURES = {
    "horizontal": ("Horizontal", "Cambiar de espacio"),
    "up": ("Arriba", "Mostrar espacio especial"),
    "down": ("Abajo", "Alternar espacio especial"),
    "left": ("Izquierda", "Pista anterior"),
    "right": ("Derecha", "Siguiente pista"),
}
# Categorías de Atajos, en el orden en que se muestran. Cada etiqueta de acción
# cae en la primera cuyo patrón coincide; el resto son aplicaciones.
SHORTCUT_GROUPS = ("Paneles de MNTG", "Aplicaciones", "Ventanas", "Espacios de trabajo",
                   "Capturas y grabación", "Multimedia y brillo", "Sesión y teclado", "Otros")
GROUP_PATTERNS = (
    ("Capturas y grabación", r"[Cc]aptur|grabación|Reconocer texto|Selector de color"),
    ("Sesión y teclado", r"sesión|Sesión|Salir de Hyprland|Bloquear y suspender|distribución|Reiniciar shell"),
    ("Paneles de MNTG", r"Centro de control|Gamebar|Notificaciones|Abrir Ajustes|portapapeles|emojis"
                        r"|Vista general|[Ll]anzador|Proyectar"),
    ("Multimedia y brillo", r"volumen|Silenciar|[Pp]ista|[Rr]eproduc|brillo"),
    ("Espacios de trabajo", r"espacio|decena|sin seguirla"),
    ("Ventanas", r"[Vv]entana|grupo|foco|pantalla|flotante|Agrupar"),
    ("Aplicaciones", r"Abrir|Monitor"),
)


def _shortcut_group(label):
    return next((group for group, pattern in GROUP_PATTERNS if re.search(pattern, label)), "Otros")


def _row(title, value, detail=None):
    row = {"title": title, "value": str(value)}
    if detail:
        row["detail"] = detail
    return row


def _test_mode(env):
    return bool(os.environ.get("MNTG_TEST") or env.get("MNTG_TEST"))


def _command(env, *args, stdin=None, cwd=None):
    try:
        return subprocess.run(args, env=env, input=stdin, cwd=cwd, encoding="utf-8",
                              errors="replace", capture_output=True, check=True,
                              timeout=0.8).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def _hypr(env, request):
    if not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return None
    try:
        return json.loads(_command(env, "/usr/bin/hyprctl", "-j", request))
    except ValueError:
        return None


def _input_config(env, module):
    flags = {key: env[key] for key in ("MNTG_LAB", "MNTG_SHELL", "MNTG_FREEZE",
                                       "MNTG_POWER", "MNTG_RECORDER", "MNTG_GAME",
                                       "MNTG_DAEMON") if key in env}
    raw = _command(flags, "/usr/bin/lua", "-", module, stdin=INPUT_LUA, cwd=HYPR_DIR)
    return [fields for line in raw.splitlines() if len(fields := line.split("\t")) == 3]


def _binding_label(key, action):
    upper = key.upper()
    if upper in KEY_ACTIONS:
        return KEY_ACTIONS[upper]
    modifiers, _, trigger = upper.rpartition(" + ")
    if len(trigger) == 1 and trigger in "0123456789" and modifiers in NUMBER_ACTIONS:
        return NUMBER_ACTIONS[modifiers]
    if action == "callback":
        arrow = trigger in {"LEFT", "RIGHT", "UP", "DOWN"}
        if modifiers == "SUPER + ALT" and arrow:
            return "Redimensionar ventana"
        if arrow or trigger.startswith("MOUSE_"):
            if modifiers == "CTRL + SUPER" and trigger.startswith("MOUSE_"):
                return "Cambiar de decena"
            return ("Mover ventana al espacio adyacente" if "ALT" in modifiers or "SHIFT" in modifiers
                    else "Ir al espacio adyacente")
    return BIND_ACTIONS.get(action, "Acción de Hyprland")


def _key_id(key):
    *mods, trigger = (part.strip().upper() for part in key.split("+"))
    return (*sorted(set(mods)), trigger)


def _shortcut_path(env):
    if not env.get("XDG_CONFIG_HOME"):
        return None
    config = Path(env["XDG_CONFIG_HOME"])
    staged = config / "mntg" / "hypr" / "hyprland.lua"
    if not config.is_absolute() or env.get("HYPRLAND_CONFIG") != str(staged) or not staged.is_file():
        return None
    durable = Path(env.get("MNTG_SHORTCUT_PREFS") or "")
    return durable if durable.is_absolute() else staged.with_name("shortcuts.tsv")


def _shortcut_config(env):
    """Atajos, gestos y teclas que keybinds.lua declara personalizables."""
    entries = _input_config(env, "keybinds")
    binds = [(key, action) for kind, key, action in entries if kind == "bind"]
    return entries, binds, {key for kind, key, _ in entries if kind == "editable"}


def _shortcut_edits(path, binds, editable):
    if path is None:
        return {}
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except (FileNotFoundError, UnicodeError):
        return {}
    edits = {}
    defaults = {original.upper() for original, _ in binds}
    for line in lines:
        default, _, key = line.partition("\t")
        if (default in editable and default in defaults and default not in edits
                and _valid_shortcut(key, default) and _key_id(key) != _key_id(default)
                and not _shortcut_conflict(binds, edits, default, key)):
            edits[default] = key
    return edits


def _shortcut_conflict(binds, edits, default, candidate):
    key_id = _key_id(candidate)
    for original, action in binds:
        if original.upper() == default:
            continue
        effective = edits.get(original.upper(), original)
        if key_id in (_key_id(original), _key_id(effective)):
            return _binding_label(original, action)
    return None


def _valid_shortcut(key, default):
    """El valor original siempre vale; una tecla de función sola solo reemplaza a otra."""
    if key == default:
        return True
    if not (isinstance(key, str) and KEY_PATTERN.fullmatch(key)
            and len(key.split("+")) == len(_key_id(key))):
        return False
    if any(mod in _key_id(key)[:-1] for mod in ("CTRL", "ALT", "SUPER")):
        return True
    return bool(FUNCTION_KEY.fullmatch(key) and FUNCTION_KEY.fullmatch(default))


def _change_shortcut(request, env):
    path = _shortcut_path(env)
    if path is None or _test_mode(env) or not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return {"error": "Los atajos solo se aplican en la sesión privada de MNTG."}
    restore_all = request.get("all") is True
    default = request.get("default")
    if not restore_all and not isinstance(default, str):
        raise ValueError("Acción de atajo inválida")
    key = request.get("key", default)
    if not restore_all and not _valid_shortcut(key, default):
        return {"error": "Usa Ctrl, Alt o Super con una letra, número, F1–F12 o punto."}
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with open(path.with_suffix(".lock"), "a", opener=lambda name, flags: os.open(
            name, flags | os.O_NOFOLLOW, 0o600)) as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if _display_transaction(env) == "En prueba":
            return {"error": "Finaliza la prueba de pantallas antes de cambiar un atajo."}
        previous = path.read_bytes() if path.exists() else None
        edits = {}
        if not restore_all:
            _, binds, editable = _shortcut_config(env)
            if not binds:
                return {"error": "No se pudo comprobar la configuración de atajos."}
            if default not in editable:
                raise ValueError("Acción de atajo inválida")
            edits = _shortcut_edits(path, binds, editable)
            conflict = _shortcut_conflict(binds, edits, default, key)
            if conflict:
                return {"error": f"Ya está reservado para «{conflict}»."}
            if _key_id(default) == _key_id(key):
                edits.pop(default, None)
            else:
                edits[default] = key
        current = "".join(f"{original}\t{value}\n" for original, value in edits.items()).encode()
        if (previous or b"") != current:
            _write_private(path, current)
            if _command(env, "/usr/bin/hyprctl", "reload").strip() != "ok":
                if previous is None:
                    path.unlink(missing_ok=True)
                else:
                    _write_private(path, previous)
                _command(env, "/usr/bin/hyprctl", "reload")
                return {"error": "No se pudo recargar Hyprland. Se recuperó la configuración anterior."}
    return {"ok": True}


def _shortcuts(env):
    entries, binds, editable = _shortcut_config(env)
    path = _shortcut_path(env)
    edits = _shortcut_edits(path, binds, editable)
    counts = {}
    for key, _action in binds:
        normalized = _key_id(edits.get(key.upper(), key))
        counts[normalized] = counts.get(normalized, 0) + 1
    rows = []
    for key, action in sorted(binds, key=lambda item: item[0].casefold()):
        active = edits.get(key.upper(), key)
        row = _row(active, _binding_label(key, action),
                   "Colisión en Lua" if counts[_key_id(active)] > 1 else None)
        if path is not None and key.upper() in editable:
            row.update(default=key.upper(), customized=key.upper() in edits)
        row["group"] = _shortcut_group(row["value"])
        rows.append(row)
    # Orden estable: dentro de cada categoría se conserva el orden por tecla.
    rows.sort(key=lambda item: SHORTCUT_GROUPS.index(item["group"]))
    for kind, key, action in sorted(entries):
        if kind == "gesture":
            fingers, _, direction = key.partition(":")
            if direction in GESTURES:
                label, meaning = GESTURES[direction]
                rows.append(dict(_row(f"{fingers} dedos · {label}", BIND_ACTIONS.get(action, meaning)), gesture=True))
    return rows or [_row("Atajos y gestos Lua", UNKNOWN, "No se pudo leer la configuración de MNTG.")]


def _keyboard(env):
    config = {key: value for _, key, value in _input_config(env, "input")}
    live = None if _test_mode(env) else _hypr(env, "devices")
    keyboards = live.get("keyboards", []) if isinstance(live, dict) else []
    active = next((item.get("active_keymap") for item in keyboards
                   if isinstance(item, dict) and item.get("main") is True), None)
    rows = [_row("Distribución activa", active if isinstance(active, str) and active else UNKNOWN),
            _row("Distribuciones configuradas", config.get("kb_layout", UNKNOWN)),
            _row("Demora de repetición", f'{config["repeat_delay"]} ms' if "repeat_delay" in config else UNKNOWN),
            _row("Frecuencia de repetición", f'{config["repeat_rate"]} Hz' if "repeat_rate" in config else UNKNOWN)]
    for key, label in (("natural_scroll", "Desplazamiento natural"), ("tap_to_click", "Toque para hacer clic"),
                       ("disable_while_typing", "Pausar touchpad al escribir")):
        rows.append(_row(label, {"true": "Sí", "false": "No"}.get(config.get(key), UNKNOWN), "Configuración Lua"))
    if not _test_mode(env):
        try:
            layers = re.findall(r"^\[([a-z][a-z0-9_+-]*)\]$", Path("/etc/keyd/default.conf").read_text(),
                                re.MULTILINE)
        except (OSError, UnicodeError):
            layers = []
        rows.append(_row("Capas keyd", ", ".join(layer for layer in layers if layer != "ids") or UNKNOWN))
    return rows


def _unit(env, scope, name):
    raw = _command(env, "/usr/bin/systemctl", scope, "show", "--property=LoadState,ActiveState,Result", name)
    fields = dict(line.split("=", 1) for line in raw.splitlines() if "=" in line)
    state = {"active": "Activo", "inactive": "Inactivo", "failed": "Falló",
             "activating": "Iniciando", "deactivating": "Deteniéndose"}.get(fields.get("ActiveState"), UNKNOWN)
    if fields.get("LoadState") == "not-found":
        state = "No encontrado"
    result = fields.get("Result")
    detail = "Error reciente: " + result if result in {"exit-code", "signal", "timeout", "resources", "start-limit-hit"} else None
    return state, detail


def _portal(env):
    if not env.get("DBUS_SESSION_BUS_ADDRESS"):
        return UNKNOWN
    result = _command(env, "/usr/bin/gdbus", "call", "--session", "--dest", "org.freedesktop.DBus",
                      "--object-path", "/org/freedesktop/DBus",
                      "--method", "org.freedesktop.DBus.NameHasOwner", "org.freedesktop.portal.Desktop").strip()
    return {"(true,)": "Activo", "(false,)": "Sin iniciar"}.get(result, UNKNOWN)


def _display_transaction(env):
    try:
        with display.Client(env=env, timeout=0.35) as client:
            state = client.status()
    except display.PantallasError:
        return UNKNOWN
    daemon = state.get("daemon") if isinstance(state, dict) else None
    if isinstance(daemon, dict) and "preview" in daemon:
        return "En prueba" if isinstance(daemon["preview"], dict) else "Sin prueba"
    return UNKNOWN


def _services(env):
    test = _test_mode(env)
    state, error = (UNKNOWN, None) if test or env.get("MNTG_LAB") == "1" else _unit(env, "--user", "hyprmoncfgd.service")
    keyd, keyd_error = (UNKNOWN, None) if test else _unit(env, "--system", "keyd.service")
    return [_row("hyprmoncfgd", state, error or "Servicio de usuario"),
            _row("Prueba de pantallas", UNKNOWN if test else _display_transaction(env), "Socket de la sesión"),
            _row("keyd", keyd, keyd_error or "Servicio del sistema"),
            _row("Portal de escritorio", UNKNOWN if test else _portal(env), "Bus de la sesión")]


def _number(value):
    return type(value) in (int, float) and math.isfinite(value)


def _diagnostics(env):
    test = _test_mode(env)
    version = None if test else _hypr(env, "version")
    tag = version.get("version", version.get("tag")) if isinstance(version, dict) else None
    battery = None if test else performance.battery_info(Path("/sys"))
    percent = battery.get("percent") if battery else None
    memory = None if test else performance.memory_info(Path("/proc"))
    used = (f"{memory['used_bytes'] / 2**30:.1f} de {memory['total_bytes'] / 2**30:.1f} GiB"
            if memory else UNKNOWN)
    return [_row("Memoria en uso", used),
            _row("Hyprland", tag if isinstance(tag, str) and re.fullmatch(r"v?[\w.+-]{1,48}", tag) else UNKNOWN),
            _row("Kernel", UNKNOWN if test else os.uname().release),
            _row("Portal de escritorio", UNKNOWN if test else _portal(env)),
            _row("Batería", f"{percent:g} %" if _number(percent) else UNKNOWN),
            _row("FPS", UNKNOWN, "La sesión no tiene una fuente de telemetría de FPS.")]


def _displays(env):
    monitors = None if _test_mode(env) else _hypr(env, "monitors")
    rows = []
    if isinstance(monitors, list):
        for monitor in monitors:
            if not isinstance(monitor, dict):
                continue
            name = monitor.get("name")
            if not isinstance(name, str) or not re.fullmatch(r"[\w.-]{1,48}", name):
                continue
            width, height, rate, scale, x, y, transform = (
                monitor.get(key) for key in ("width", "height", "refreshRate", "scale", "x", "y", "transform"))
            value = f"{width:g} × {height:g}" if _number(width) and _number(height) else UNKNOWN
            if _number(rate):
                value += f" · {rate:g} Hz"
            detail = []
            if _number(scale):
                detail.append(f"Escala {scale:g}×")
            if _number(x) and _number(y):
                detail.append(f"Posición {x:g}, {y:g}")
            if type(transform) is int and 0 <= transform <= 7:
                detail.append(f"Giro {(transform % 4) * 90}°" + (" con reflejo" if transform >= 4 else ""))
            if monitor.get("mirrorOf") not in (None, "", "none"):
                detail.append("Espejo activo")
            rows.append(_row(name, value, " · ".join(detail)))
    return rows or [_row("Pantallas activas", UNKNOWN if monitors is None else "Ninguna")]


def _autostart(env):
    desktop = set(env.get("XDG_CURRENT_DESKTOP", "").split(":")) - {""}
    roots = [launcher.config_home(env) / "autostart"]
    roots.extend(Path(path) / "autostart" for path in (env.get("XDG_CONFIG_DIRS") or "/etc/xdg").split(":")
                 if Path(path).is_absolute())
    seen = set()
    rows = []
    for index, root in enumerate(roots):
        for path in sorted(root.glob("*.desktop")):
            if path.name in seen:
                continue
            seen.add(path.name)
            try:
                entry = launcher._read_desktop(path)["Desktop Entry"]
            except (OSError, ValueError, configparser.Error):
                continue
            if entry.get("Hidden", "").lower() == "true" or entry.get("Type") != "Application":
                continue
            only = set(entry.get("OnlyShowIn", "").split(";")) - {""}
            never = set(entry.get("NotShowIn", "").split(";")) - {""}
            if (only and not only & desktop) or never & desktop:
                continue
            name = entry.get("Name", "").strip()
            if name and name.isprintable():
                rows.append(_row(name[:96], "Autoinicio XDG de usuario" if index == 0 else "Autoinicio XDG del sistema"))
    return rows


def _apps(env):
    test = _test_mode(env)
    lab = env.get("MNTG_LAB") == "1"
    try:
        preferences = launcher.load_preferences(env) if not test else None
    except ValueError:
        preferences = None
    count = sum(1 if item["type"] == "app" else len(item["apps"]) for item in preferences["order"]) if preferences else UNKNOWN
    rows = [_row("Fijados del lanzador", count), _row("Terminal de MNTG", "foot"),
            _row("Inicio XDG", "Omitido en esta sesión" if lab else "Inventario de entradas aplicables")]
    return rows + ([] if test else _autostart(env))


def _privacy(env):
    test = _test_mode(env)
    try:
        preferences = clipboard.preferences(env) if not test else None
    except (OSError, ValueError):
        preferences = None
    capture = "Disponible" if env.get("MNTG_RECORDER") else "Sin configurar"
    lock = "Disponible" if env.get("MNTG_POWER") else "Sin configurar"
    howdy = (any(os.access(path, os.X_OK) for path in ("/usr/bin/howdy", "/usr/local/bin/howdy"))
             if not test else None)
    return [_row("Historial del portapapeles", {True: "Activo", False: "Pausado"}.get(
                preferences["enabled"] if preferences else None, UNKNOWN),
                 "Ocultar una entrada no impide que cliphist la almacene."),
            _row("Límite visible", preferences["maxRows"] if preferences else UNKNOWN),
            _row("Grabación de pantalla", capture),
            _row("Bloqueo de sesión", lock),
            _row("Howdy", "Herramienta detectada" if howdy else UNKNOWN,
                 "La detección del ejecutable no verifica el estado de PAM o de la cámara IR.")]


def _profiles(env):
    if _test_mode(env):
        return [_row("NetworkManager", UNKNOWN)]
    try:
        profiles = connectivity.saved_connections(
            runner=lambda argv: subprocess.run(argv, env=env, capture_output=True,
                                               text=True, timeout=3, check=True))
    except (OSError, subprocess.SubprocessError):
        return [_row("NetworkManager", "Sin conexión")]
    kinds = {"802-11-wireless": "Wi-Fi", "802-3-ethernet": "Ethernet", "vpn": "VPN",
             "wireguard": "WireGuard", "wifi": "Wi-Fi", "ethernet": "Ethernet"}
    return [_row(item["name"], kinds[item["type"]],
                 "Conectada" if item["active"] else "Guardada")
            for item in profiles if item["type"] in kinds]


def _tool(request, env):
    tools = {"network": ["/usr/bin/foot", "-e", "/usr/bin/nmtui"],
             "audio": ["/usr/bin/pwvucontrol"]}
    command = tools[request["name"]]
    if _test_mode(env):
        return {"opened": False}
    if not env.get("WAYLAND_DISPLAY") or not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        raise ValueError("Solo en la sesión MNTG")
    if not all(os.access(path, os.X_OK) for path in command if path.startswith("/")):
        return {"opened": False}
    subprocess.Popen(command, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL, start_new_session=True)
    return {"opened": True}


PAGES = {
    "profiles": _profiles,
    "shortcuts": _shortcuts, "keyboard": _keyboard, "services": _services,
    "diagnostics": _diagnostics, "displays": _displays, "apps": _apps, "privacy": _privacy,
}



def _performance(env, interface=None):
    if _test_mode(env):
        return {"available": False, "sample": None, "processes": []}
    sampler = performance.Sampler()
    if interface is not None and not isinstance(interface, str):
        raise ValueError("interface")
    sampler.select_interface(interface)
    first = sampler.sample()
    if first is None:
        return {"available": False, "sample": None, "processes": []}
    time.sleep(0.15)
    sample = sampler.sample()
    if sample is None:
        return {"available": False, "sample": None, "processes": []}
    return {"available": True, "sample": sample, "processes": performance.processes()}


def _storage(env):
    if _test_mode(env):
        return {"available": False}
    try:
        return {"available": True, **storage.inventory()}
    except (OSError, ValueError, subprocess.SubprocessError):
        return {"available": False}


def _size(data):
    result = {key: data.get(key) for key in DEFAULT_SIZE}
    if any(type(value) is not int or not 1 <= value <= 2**24 - 1 for value in result.values()):
        raise ValueError("Tamaño de ventana inválido")
    return result


def _geometry(request, env):
    write = "width" in request or "height" in request
    if _test_mode(env) and not env.get("XDG_CONFIG_HOME"):
        return _size(request) if write else DEFAULT_SIZE.copy()
    path = launcher.config_home(env) / "mntg" / "settings-window.json"
    if not write:
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
            return _size(data) if isinstance(data, dict) else DEFAULT_SIZE.copy()
        except (OSError, ValueError):
            return DEFAULT_SIZE.copy()
    data = _size(request)
    _write_private(path, (json.dumps(data) + "\n").encode())
    return data


def _write_private(path, data):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=f".{path.name}-", dir=path.parent)
    temporary = Path(name)
    try:
        with os.fdopen(fd, "wb") as output:
            output.write(data)
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)


def _texture(request, env):
    path = launcher.config_home(env) / "mntg" / "texture.json"
    durable = Path(env.get("MNTG_TEXTURE_PREFS") or "")
    if not _test_mode(env) and durable.is_absolute():
        path = durable
    if "level" in request:
        level = request["level"]
        if not isinstance(level, str) or level not in TEXTURE_LEVELS:
            raise ValueError("Intensidad de textura inválida")
        if not _test_mode(env) or env.get("XDG_CONFIG_HOME"):
            _write_private(path, (json.dumps(level) + "\n").encode())
        return {"level": level}
    if not _test_mode(env) or env.get("XDG_CONFIG_HOME"):
        try:
            level = json.loads(path.read_text(encoding="utf-8"))
            if isinstance(level, str) and level in TEXTURE_LEVELS:
                return {"level": level}
        except (OSError, ValueError):
            pass
    return {"level": "normal"}


def _captures(request, env):
    writable = not _test_mode(env) or bool(env.get("XDG_CONFIG_HOME"))
    values = capture_prefs.load(env) if writable else dict(capture_prefs.DEFAULTS)
    key = request.get("key")
    if key is not None:
        value = request.get("value")
        if key not in capture_prefs.DEFAULTS or type(value) is not type(capture_prefs.DEFAULTS[key]):
            raise ValueError("Ajuste de captura inválido")
        if key.endswith("Dir") and value.strip():
            chosen = capture_prefs.folder(env, value)
            if chosen is None:
                return {"error": "Escribe una ruta completa, por ejemplo ~/Imágenes/Capturas.", "key": key}
            try:
                chosen.mkdir(parents=True, exist_ok=True)
            except OSError as error:
                return {"error": f"No se pudo usar la carpeta: {error.strerror or error}.", "key": key}
            if not os.access(chosen, os.W_OK):
                return {"error": "No tienes permiso para escribir en esa carpeta.", "key": key}
            value = str(chosen)
        values[key] = value.strip() if isinstance(value, str) else value
        if writable:
            _write_private(capture_prefs.path(env), (json.dumps(values, ensure_ascii=False) + "\n").encode())
    record_env = env.get("MNTG_RECORD_DIR") or ""
    record_default = env.get("MNTG_RECORD_DIR_DEFAULT") or ""
    screenshot_override = env.get("MNTG_SCREENSHOT_DIR") or ""
    record_locked = bool(record_env) and record_env != record_default
    try:
        screenshot_resolved = screenshot_override or str(
            capture_prefs.folder(env, values["screenshotDir"]) or actions.default_screenshot_directory())
    except (OSError, RuntimeError):
        screenshot_resolved = ""
    chosen = capture_prefs.folder(env, values["recordDir"])
    return {"captures": dict(
        values,
        screenshotResolved=screenshot_resolved,
        recordResolved=record_env if record_locked else str(chosen or record_default),
        screenshotLocked=bool(screenshot_override),
        recordLocked=record_locked,
        recorder=bool(env.get("MNTG_RECORDER")),
    )}


def handle(request, env=None):
    env = os.environ if env is None else env
    action = request["action"]
    if action == "tool":
        return _tool(request, env)
    if action == "geometry":
        return _geometry(request, env)
    if action == "captures":
        return _captures(request, env)
    if action == "texture":
        return _texture(request, env)
    if action == "shortcut":
        return _change_shortcut(request, env)
    if action == "performance":
        return _performance(env, request.get("interface"))
    if action == "storage":
        return _storage(env)
    if action != "info":
        raise ValueError("Acción de Ajustes inválida")
    return {"rows": PAGES[request["page"]](env)}
