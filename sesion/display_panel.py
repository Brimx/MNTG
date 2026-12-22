"""Puente seguro entre la UI de Pantallas/Proyectar y hyprmoncfg."""
import os

import display

PRIVATE_KEYS = {"serial", "serial_number", "edid", "private", "token"}


def _clean(value):
    if isinstance(value, dict):
        return {str(key): _clean(item) for key, item in value.items()
                if str(key).lower() not in PRIVATE_KEYS}
    if isinstance(value, list):
        return [_clean(item) for item in value]
    return value


def _connect(env):
    return display.Client(env=env, timeout=20.0)


def _error(error):
    return {"connected": False,
            "error": {"code": error.code, "message": error.message, "data": _clean(error.data)}}


def _require_text(value, label, limit=128):
    if not isinstance(value, str) or not value.strip() or len(value) > limit:
        raise ValueError(f"{label} inválido")
    return value.strip()


def handle(request, env=None, connect=None):
    env = os.environ if env is None else env
    factory = connect or _connect
    action = request.get("action")
    try:
        with factory(env) as client:
            if action == "status":
                return {"connected": True, "status": _clean(client.status())}
            if action == "editor":
                return {"connected": True, "editor": _clean(client.editor_state())}
            if action == "edit":
                profile, edit = request.get("profile"), request.get("edit")
                if not isinstance(profile, dict) or not isinstance(edit, dict):
                    raise ValueError("Edición de pantalla inválida")
                return _clean(client.call("edit_profile", {"profile": profile, "edit": edit}))
            if action == "scale_info":
                width, height, scale = request.get("width"), request.get("height"), request.get("scale")
                if not all(isinstance(value, int) and not isinstance(value, bool) and value > 0
                           for value in (width, height)):
                    raise ValueError("Modo inválido")
                if isinstance(scale, bool) or not isinstance(scale, (int, float)):
                    raise ValueError("Escala inválida")
                return _clean(client.scale_info(width, height, float(scale)))
            if action == "preview":
                monitor_set = request.get("monitorSetHash")
                if monitor_set and client.status().get("monitor_set_hash") != monitor_set:
                    raise ValueError("Cambió la conexión de pantallas. Actualiza la disposición.")
                name = request.get("profileName")
                profile = request.get("profile")
                if (name is None) == (profile is None):
                    raise ValueError("Indica perfil o nombre, no ambos")
                if name is not None:
                    name = _require_text(name, "Perfil")
                elif not isinstance(profile, dict):
                    raise ValueError("Perfil inválido")
                timeout = request.get("timeoutSeconds")
                if timeout is not None and (isinstance(timeout, bool) or not isinstance(timeout, (int, float))
                                            or not 5 <= timeout <= 300):
                    raise ValueError("Plazo de prueba inválido")
                save_on_commit = request.get("saveOnCommit")
                if save_on_commit is not None and not isinstance(save_on_commit, bool):
                    raise ValueError("Opción de guardado inválida")
                return _clean(client.preview(
                    profile_name=name, profile=profile if name is None else None,
                    timeout_seconds=timeout, save_on_commit=save_on_commit))
            if action in ("confirm", "commit", "revert"):
                transaction = _require_text(request.get("transaction"), "Transacción")
                if action == "confirm":
                    return _clean(client.confirm(transaction))
                if action == "revert":
                    return _clean(client.revert(transaction))
                save = request.get("save", False)
                if not isinstance(save, bool):
                    raise ValueError("Opción de guardado inválida")
                return _clean(client.commit(transaction, save=save))
            if action == "save":
                profile = request.get("profile")
                if not isinstance(profile, dict):
                    raise ValueError("Perfil inválido")
                return _clean(client.save(profile))
            if action == "delete":
                return _clean(client.delete(_require_text(request.get("name"), "Perfil")))
            if action == "auto":
                enabled = request.get("enabled")
                if not isinstance(enabled, bool):
                    raise ValueError("Estado inválido")
                return _clean(client.set_profile_auto(enabled))
            raise ValueError("Operación de pantallas inválida")
    except display.PantallasError as error:
        if action in ("status", "editor"):
            return _error(error)
        raise ValueError(f"{error.code}: {error.message}") from error
