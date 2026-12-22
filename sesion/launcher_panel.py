"""Puente JSON del lanzador para la shell privada."""
import os
from pathlib import Path
import re
import subprocess

import launcher


ENTRY_FIELDS = ("id", "name", "alias", "comment", "icon", "categories", "keywords", "available")
WORKSPACE = re.compile(r"[1-9][0-9]*|current|special(?::[\w.-]+)?|name:[\w.-]+")


def _public_entry(entry):
    return {
        **{field: entry[field] for field in ENTRY_FIELDS},
        "actions": [{"id": item["id"], "name": item["name"]} for item in entry["actions"]],
    }


def _state(env, query=None):
    entries = launcher.catalog(env)
    if query is not None:
        entries = launcher.search(query, env, entries=entries)
    return {
        "entries": [_public_entry(entry) for entry in entries],
        "preferences": launcher.load_preferences(env),
        "recents": launcher.load_recents(env),
    }


def _app_id(request):
    app_id = request.get("id")
    if not isinstance(app_id, str) or not app_id:
        raise ValueError("ID de aplicación inválido")
    return app_id


def _test_mode(env):
    if env.get("MNTG_TEST") or os.environ.get("MNTG_TEST"):
        return True
    if not env.get("HYPRLAND_INSTANCE_SIGNATURE") or not env.get("WAYLAND_DISPLAY"):
        raise ValueError("No hay una sesión gráfica de MNTG")
    return False


def _launch(request, env):
    workspace = request.get("workspace")
    if type(workspace) is int:
        workspace = str(workspace)
    if workspace is not None and (not isinstance(workspace, str) or not WORKSPACE.fullmatch(workspace)):
        raise ValueError("Espacio de trabajo inválido")
    follow = request.get("follow", True)
    desktop_action = request.get("desktopAction")
    if not isinstance(follow, bool):
        raise ValueError("La opción de seguir requiere un valor booleano")
    if desktop_action is not None and (not isinstance(desktop_action, str) or not desktop_action):
        raise ValueError("Acción de escritorio inválida")
    launcher.launch(_app_id(request), env, workspace=workspace, follow=follow,
                    desktop_action=desktop_action, dry_run=_test_mode(env))
    return {"launched": True}


def _reveal(request, env):
    which = request.get("which")
    copy = request.get("copy", False)
    if which not in ("desktop", "executable") or not isinstance(copy, bool):
        raise ValueError("Ubicación inválida")
    entry = launcher.lookup(_app_id(request), env)
    if entry is None:
        raise ValueError("Aplicación no encontrada")
    if which == "desktop":
        path = entry["path"]
    else:
        info = launcher.executable_info(entry, env)
        path = info["path"]
        if not path:
            raise ValueError(info["reason"])
    if not _test_mode(env):
        if copy:
            subprocess.run(["/usr/bin/wl-copy", "--type", "text/plain;charset=utf-8"],
                           env=env, input=path.encode(), stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL, check=True, timeout=5)
        else:
            manager = "/usr/bin/thunar" if Path("/usr/bin/thunar").is_file() else "/usr/bin/xdg-open"
            subprocess.Popen([manager, str(Path(path).parent)], env=env,
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
    return {"path": path}


def handle(request, env=None):
    env = os.environ if env is None else env
    action = request.get("action")
    try:
        if action == "launch":
            return _launch(request, env)
        if action == "reveal":
            return _reveal(request, env)
        if action == "search":
            query = request.get("query")
            if not isinstance(query, str):
                raise ValueError("Consulta inválida")
            return _state(env, query)
        if action == "save":
            launcher.save_preferences(request.get("preferences"), env)
        elif action == "clear":
            launcher.clear_recents(env)
        elif action == "forget":
            launcher.forget_recent(_app_id(request), env)
        elif action != "list":
            raise ValueError("Operación del lanzador inválida")
        return _state(env)
    except ValueError as error:
        return {"error": str(error)}
    except (OSError, subprocess.SubprocessError):
        return {"error": "No se pudo completar la operación del lanzador"}
