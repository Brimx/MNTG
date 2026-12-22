"""Interfaz privada para Quickshell. Una solicitud JSON por stdin."""
import json
import os
import subprocess
import sys

import clipboard
import emoji


def store(env=None):
    env = os.environ if env is None else env
    if env.get("CLIPBOARD_STATE", "data") != "data" or not clipboard.preferences(env)["enabled"]:
        return
    db = clipboard.db_path(env)
    db.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.execv(clipboard.CLIPHIST, [clipboard.CLIPHIST, "-config-path", "/dev/null",
                                 "-db-path", str(db), "-max-items", str(clipboard.CLIPHIST_MAX_ITEMS), "store"])


def respond(line, env=None):
    try:
        request = json.loads(line)
        if not isinstance(request, dict):
            raise ValueError()
        if request["kind"] == "lyrics":
            import lyrics as module
        elif request["kind"] == "power":
            if os.environ.get("MNTG_TEST"):
                return {"ok": False}
            from adapters import power_status as module
        elif request["kind"] == "audio":
            if env is None and os.environ.get("MNTG_TEST"):
                return {"ok": False}
            import audio as module
        elif request["kind"] == "appearance":
            import appearance_panel as module
        elif request["kind"] == "gamebar":
            import gamebar as module
        elif request["kind"] == "session-services":
            import services_panel as module
        elif request["kind"] == "settings":
            import settings_info as module
        elif request["kind"] == "launcher":
            import launcher_panel as module
        elif request["kind"] == "app_theme":
            import app_theme as module
        elif request["kind"] == "display":
            import display_panel as module
            if env is None and os.environ.get("MNTG_TEST"):
                return {"ok": False}
            try:
                data = module.handle(request, env)
                return {"ok": True, "data": {"ok": True} if data is None else data}
            except ValueError as error:
                return {"ok": True, "data": {"ok": False, "error": {"message": str(error)}}}
        elif request["kind"] == "desktop":
            import desktop_panel as module
        elif request["kind"] == "weather":
            import weather as module
        elif request["kind"] == "connectivity":
            import connectivity as module
        elif request["kind"] == "storage":
            import storage_panel as module
            try:
                return {"ok": True, "data": module.handle(request, env)}
            except ValueError as error:
                return {"ok": True, "data": {"ok": False, "error": str(error)}}
        elif request["kind"] == "rgb":
            from adapters import rgb as module
        else:
            module = {"clipboard": clipboard, "emoji": emoji}[request["kind"]]
        return {"ok": True, "data": module.handle(request, env)}
    except (KeyError, TypeError, ValueError, OSError, subprocess.SubprocessError):
        # No enviar contenido del historial, búsquedas ni mensajes de subprocesos a los logs.
        return {"ok": False}


if __name__ == "__main__":
    if sys.argv[1:] == ["store"]:
        os.umask(0o077)
        store()
    else:
        print(json.dumps(respond(sys.stdin.buffer.readline(65536)), ensure_ascii=True))
