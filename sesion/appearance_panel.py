"""Operaciones del selector sobre el entorno privado de MNTG."""
from hashlib import sha256
import os
from pathlib import Path
import subprocess

import appearance
import wallpapers


def _reload(command):
    if os.environ.get("MNTG_TEST") or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        raise ValueError("No hay compositor de MNTG")
    subprocess.run(command, check=True, timeout=6, capture_output=True)


def _default_state(env):
    entry = wallpapers.default_entry(env)
    if entry:
        try:
            preview = appearance.preview_image(entry["path"], mode="Tinta", catalog_env=env)
            return {"url": entry["url"], "path": entry["path"], "mode": "Tinta", "revision": 0,
                    "overrides": {}, "theme": preview["theme"], "tokens": preview["tokens"],
                    "default": True}
        except (ValueError, OSError):
            pass
    return {"url": "", "mode": "Tinta", "revision": 0, "overrides": {}, "tokens": {}}


def state(document, env):
    if not document or not document.get("metadata", {}).get("path"):
        return _default_state(env)
    theme = document["theme"]
    meta = document.get("metadata", {})
    path = meta.get("path")
    url = ""
    if path:
        try:
            url = Path(wallpapers.validate_path(path, env)).as_uri()
        except (ValueError, OSError):
            pass
    return {"theme": theme, "tokens": appearance.theme_tokens(theme) if path else {},
            "revision": document["revision"], "mode": document["mode"], "url": url,
            "path": path, "overrides": meta.get("overrides", {})}


def handle(request, env=None, runner=_reload):
    env = os.environ if env is None else env
    action = request["action"]
    if action == "status":
        return state(appearance.load_manifest(env), env)
    if action == "catalog":
        return {"items": wallpapers.catalog(env, lazy=True), "modes": list(appearance.MODES)}
    if action == "variants":
        current = state(appearance.load_manifest(env), env)
        if not current.get("path"):
            return {"items": []}
        base = appearance.preview_image(current["path"], catalog_env=env)
        items = []
        for mode in appearance.MODES:
            overrides = current["theme"] if mode == "Fijo" else (
                {} if current["mode"] == "Fijo" else current["overrides"])
            theme = appearance.derive_theme(base["accent"]["accent"], mode, overrides)
            items.append(dict(name=mode, mode=mode, path=current["path"], url=current["url"],
                              source_hash=base["source_hash"], overrides=overrides,
                              theme=theme, tokens=appearance.theme_tokens(theme)))
        return {"items": items}
    if action in ("apply", "rollback"):
        current = appearance.load_manifest(env) or {}
        if request.get("revision") != current.get("revision", 0):
            raise ValueError("Revisión obsoleta")
        if action == "rollback":
            previous = current.get("previous_state") or {}
            path = previous.get("metadata", {}).get("path")
            if path:
                original = wallpapers.validate_path(path, env)
                if sha256(original.read_bytes()).hexdigest() != previous["source_hash"]:
                    raise ValueError("Cambió el fondo anterior")
            return state(appearance.rollback(env=env, runner=runner, expected_revision=request["revision"]), env)
    if action not in ("preview", "apply"):
        raise ValueError("Operación inválida")
    path = request["path"]
    mode, overrides = request["mode"], request.get("overrides", {})
    if mode not in appearance.MODES or not isinstance(overrides, dict):
        raise ValueError("Borrador inválido")
    # Mantener legible la tinta clara fija de los paneles MNTG.
    if "surfaceContainer" in overrides and appearance.contrast(overrides["surfaceContainer"], "f2ede4") < 4.5:
        raise ValueError("Contraste insuficiente con el texto del panel")
    if action == "preview":
        return appearance.preview_image(path, mode=mode, overrides=overrides, catalog_env=env)
    if not request.get("hash"):
        raise ValueError("Falta la vista previa")
    path = wallpapers.validate_path(path, env)
    return state(appearance.apply_image(path, env=env, runner=runner, mode=mode, catalog_env=env,
                                        overrides=overrides, expected_hash=request["hash"],
                                        expected_revision=request["revision"]), env)
