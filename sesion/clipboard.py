"""Portapapeles MNTG sobre cliphist, con búsqueda difusa y secciones."""
import argparse
import base64
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit

import fuzzy

CLIPHIST = "/usr/bin/cliphist"
WL_COPY = "/usr/bin/wl-copy"
XDG_OPEN = "/usr/bin/xdg-open"
SWAPPY = "/usr/bin/swappy"
DEFAULT_LIMIT = 150
CLIPHIST_MAX_ITEMS = 750
MAX_PREVIEW_TEXT = 4000
MAX_PREVIEW_IMAGE = 4 * 1024 * 1024
IMAGE_RE = re.compile(r"^\[\[ binary data (.+?) (\w+) (\d+)x(\d+) \]\]$")
EXTENSIONS = {"png": "png", "jpeg": "jpg", "jpg": "jpg", "webp": "webp", "gif": "gif", "bmp": "bmp"}
SECTION_NAMES = {"all": "Todo", "text": "Texto", "image": "Imágenes", "link": "Enlaces", "path": "Rutas"}


def _run(argv, input_data=None):
    # El proveedor de selección puede sobrevivir al proceso que inicia la copia.
    if argv[0] == WL_COPY:
        return subprocess.run(argv, check=True, timeout=5, input=input_data,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return subprocess.run(argv, check=True, capture_output=True, timeout=5, input=input_data)


def _env(env=None):
    return os.environ if env is None else env


def _home(env=None):
    value = _env(env).get("HOME")
    return Path(value) if value else Path.home()


def cache_home(env=None):
    value = _env(env).get("XDG_CACHE_HOME")
    return Path(value) if value else _home(env) / ".cache"


def db_path(env=None):
    override = _env(env).get("MNTG_CLIPHIST_DB")
    if override:
        return Path(override)
    return cache_home(env) / "mntg" / "cliphist" / "db"


def _preferences_path(env=None):
    value = _env(env).get("XDG_CONFIG_HOME")
    config_home = Path(value) if value else _home(env) / ".config"
    return config_home / "mntg" / "clipboard.json"


def _validated_preferences(enabled, max_rows):
    if type(enabled) is not bool:
        raise ValueError("enabled debe ser booleano")
    if type(max_rows) is not int or not 1 <= max_rows <= CLIPHIST_MAX_ITEMS:
        raise ValueError(f"maxRows debe estar entre 1 y {CLIPHIST_MAX_ITEMS}")
    return {"enabled": enabled, "maxRows": max_rows}


def preferences(env=None):
    try:
        with _preferences_path(env).open(encoding="utf-8") as source:
            data = json.load(source)
    except FileNotFoundError:
        return {"enabled": True, "maxRows": DEFAULT_LIMIT}
    if not isinstance(data, dict):
        raise ValueError("Preferencias de portapapeles inválidas")
    return _validated_preferences(data.get("enabled", True), data.get("maxRows", DEFAULT_LIMIT))


def save_preferences(enabled, max_rows, env=None):
    data = _validated_preferences(enabled, max_rows)
    path = _preferences_path(env)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    output = tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent,
                                         prefix=".clipboard-", delete=False)
    temporary = Path(output.name)
    try:
        with output:
            json.dump(data, output)
            output.write("\n")
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)
    return data


def thumbnail_dir(env=None):
    return cache_home(env) / "mntg" / "clipboard"


def storage_info(env=None):
    env = _env(env)
    database = db_path(env)
    return {
        "database": str(database),
        "related_to_caelestia": database == cache_home(env) / "cliphist" / "db",
        "cache_limit": CLIPHIST_MAX_ITEMS,
        "display_limit": preferences(env)["maxRows"],
        "thumbnails": str(thumbnail_dir(env)),
    }


def _target_section(text):
    if not text or any(ord(char) < 32 or ord(char) == 127 for char in text):
        return "text"
    if text.startswith(("/", "~/")) and not text.startswith("//"):
        return "path"
    if any(char.isspace() for char in text) or "\\" in text:
        return "text"
    try:
        url = urlsplit(text)
        if (url.scheme in {"http", "https"} and url.hostname and url.username is None
                and (url.port is None or url.port > 0)):
            return "link"
    except ValueError:
        pass
    return "text"


def _parse_line(line):
    if "\t" not in line:
        return None
    raw_id, preview = line.split("\t", 1)
    if not raw_id.isascii() or not raw_id.isdecimal() or len(raw_id) > 20 or int(raw_id) == 0:
        return None
    identifier = int(raw_id)
    match = IMAGE_RE.match(preview)
    image = None
    if match:
        size, fmt, width, height = match.groups()
        image = {"size": size, "format": fmt.casefold(), "width": int(width), "height": int(height)}
        section = "image"
        title = f"Imagen {fmt.upper()}"
        detail = f"{fmt.upper()} · {width}×{height} · {size}"
        icon = "image"
        openable = False
    else:
        section = _target_section(preview.strip(" "))
        if section == "link":
            title, detail, icon, openable = "Enlace", "Enlace", "link", True
        elif section == "path":
            title, detail, icon, openable = "Ruta", "Ruta", "folder", True
        else:
            title, detail, icon = "Texto", "Texto", "notes"
            openable = False
    return {
        "id": identifier,
        "line": line,
        "preview": preview,
        "section": section,
        "image": image,
        "openable": openable,
        "icon": icon,
        "title": title,
        "detail": detail,
    }


def _cliphist(database, action, *args):
    return [CLIPHIST, "-db-path", str(database), "-config-path", os.devnull, action, *args]


def list_entries(env=None, *, limit=DEFAULT_LIMIT, runner=_run, db=None):
    if limit < 1:
        raise ValueError("Limit inválido")
    database = Path(db) if db is not None else db_path(env)
    try:
        result = runner(_cliphist(database, "list"))
    except subprocess.CalledProcessError as error:
        if error.returncode == 1 and b"please store something first" in (error.stderr or b""):
            return []
        raise
    stdout = getattr(result, "stdout", result)
    if isinstance(stdout, bytes):
        stdout = stdout.decode("utf-8", errors="replace")
    entries = []
    for line in (stdout or "").split("\n"):
        parsed = _parse_line(line)
        if parsed is not None:
            entries.append(parsed)
        if len(entries) >= limit:
            break
    return entries


def sections(entries):
    counts = dict.fromkeys(SECTION_NAMES, 0)
    for entry in entries:
        counts[entry["section"]] += 1
    counts["all"] = len(entries)
    return [{"id": key, "name": name, "count": counts[key]} for key, name in SECTION_NAMES.items()]


def search_entries(query, entries=None, *, env=None, limit=100, runner=_run):
    entries = list_entries(env, limit=max(DEFAULT_LIMIT, limit), runner=runner) if entries is None else entries
    results = fuzzy.search(entries, query, lambda entry: entry["preview"], limit=limit)
    return [{"item": result["item"], "score": result["score"],
             "positions": result["positions"], "start": result["start"]}
            for result in results]


def view(env=None, *, query="", section="all", limit=None, runner=_run):
    if not isinstance(section, str) or section not in SECTION_NAMES:
        raise ValueError("Sección desconocida")
    if not isinstance(query, str):
        raise ValueError("Búsqueda inválida")
    settings = preferences(env)
    limit = settings["maxRows"] if limit is None else _validated_preferences(True, limit)["maxRows"]
    entries = list_entries(env, limit=CLIPHIST_MAX_ITEMS, runner=runner)
    sections_list = sections(entries)
    filtered = entries if section == "all" else [entry for entry in entries if entry["section"] == section]
    if query and query.strip():
        results = search_entries(query, filtered, limit=limit)
        items = []
        for result in results:
            entry = dict(result["item"])
            entry["positions"] = result["positions"]
            items.append(entry)
    else:
        items = filtered[:limit]
    return {"sections": sections_list, "items": items, "section": section, "query": query, **settings}


def _identifier(value):
    if isinstance(value, int) and not isinstance(value, bool) and value > 0:
        return value
    if isinstance(value, str) and value.isascii() and value.isdecimal() and len(value) <= 20 and int(value) > 0:
        return int(value)
    raise ValueError("ID de portapapeles inválido")


def decode(entry_or_id, env=None, *, runner=_run, db=None):
    identifier = _identifier(entry_or_id["id"] if isinstance(entry_or_id, dict) else entry_or_id)
    database = Path(db) if db is not None else db_path(env)
    result = runner(_cliphist(database, "decode", str(identifier)))
    return getattr(result, "stdout", result)


def copy(entry_or_id, env=None, *, runner=_run, wl_runner=None, db=None):
    entry = entry_or_id if isinstance(entry_or_id, dict) else None
    data = decode(entry_or_id, env, runner=runner, db=db)
    if isinstance(data, str):
        data = data.encode("utf-8")
    if entry is not None and entry.get("image"):
        mime = f"image/{entry['image']['format']}"
    else:
        mime = "text/plain;charset=utf-8"
    (wl_runner or runner)([WL_COPY, "--type", mime], input_data=data)
    return mime


def copy_text(text, *, runner=_run):
    if not isinstance(text, str):
        raise ValueError("Texto inválido")
    data = text.encode("utf-8")
    runner([WL_COPY, "--type", "text/plain;charset=utf-8"], input_data=data)
    return len(data)


def delete(entries_or_ids, env=None, *, runner=_run, db=None):
    if not isinstance(entries_or_ids, (list, tuple)):
        entries_or_ids = [entries_or_ids]
    lines = []
    for entry in entries_or_ids:
        if isinstance(entry, dict) and isinstance(entry.get("line"), str):
            lines.append(entry["line"])
        else:
            identifier = _identifier(entry)
            lines.append(str(identifier))
    if not lines:
        return 0
    database = Path(db) if db is not None else db_path(env)
    payload = ("\n".join(lines) + "\n").encode("utf-8")
    runner(_cliphist(database, "delete"), input_data=payload)
    return len(lines)


def wipe(env=None, *, runner=_run, db=None):
    database = Path(db) if db is not None else db_path(env)
    runner(_cliphist(database, "wipe"))
    return True


def thumbnail(entry, env=None, *, runner=_run, db=None):
    if not isinstance(entry, dict) or not entry.get("image"):
        raise ValueError("La entrada no es una imagen")
    data = decode(entry, env, runner=runner, db=db)
    if isinstance(data, str):
        data = data.encode("utf-8")
    fmt = entry["image"]["format"]
    extension = EXTENSIONS.get(fmt, fmt)
    if data.startswith(b"\x89PNG"):
        extension = "png"
    elif data.startswith(b"\xff\xd8"):
        extension = "jpg"
    elif data[:6] in (b"GIF87a", b"GIF89a"):
        extension = "gif"
    elif data.startswith(b"RIFF") and data[8:12] == b"WEBP":
        extension = "webp"
    directory = thumbnail_dir(env)
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    path = directory / f"{entry['id']}.{extension}"
    tmp = path.with_name(path.name + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    try:
        with os.fdopen(fd, "wb") as output:
            output.write(data)
        tmp.replace(path)
    except BaseException:
        try:
            tmp.unlink(missing_ok=True)
        except OSError:
            pass
        raise
    return path


def _launch(target):
    subprocess.Popen([XDG_OPEN, target], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL, start_new_session=True)


def _open_entry(entry, env):
    target = decode(entry, env, runner=_run).decode("utf-8").strip(" ")
    section = _target_section(target)
    if section == "path":
        path = _home(env) / target[2:] if target.startswith("~/") else Path(target)
        path = path.resolve(strict=True)
        mode = path.stat().st_mode
        if (not stat.S_ISDIR(mode) and
                (not stat.S_ISREG(mode) or mode & 0o111 or path.suffix.casefold() == ".desktop")):
            raise ValueError("La ruta no corresponde a un archivo o directorio que se pueda abrir")
        target = str(path)
    elif section != "link":
        raise ValueError("La entrada no es un enlace HTTP(S) o una ruta local")
    _launch(target)


def _edit_image(entry, env):
    if not entry.get("image"):
        raise ValueError("La entrada no es una imagen")
    data = decode(entry, env, runner=_run)
    # Por stdin: no deja copias de la imagen en disco.
    editor = subprocess.Popen([SWAPPY, "-f", "-"], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL, start_new_session=True)
    with editor.stdin:
        editor.stdin.write(data)


def _preview(entry, env):
    data = decode(entry, env, runner=_run)
    if not entry["image"]:
        return {"text": data[:MAX_PREVIEW_TEXT * 4].decode("utf-8", errors="replace")[:MAX_PREVIEW_TEXT]}
    if len(data) > MAX_PREVIEW_IMAGE:
        raise ValueError("La imagen supera el tamaño máximo de vista previa")
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        mime = "png"
    elif data.startswith(b"\xff\xd8\xff"):
        mime = "jpeg"
    elif data.startswith((b"GIF87a", b"GIF89a")):
        mime = "gif"
    elif data.startswith(b"RIFF") and data[8:12] == b"WEBP":
        mime = "webp"
    elif data.startswith(b"BM"):
        mime = "bmp"
    else:
        raise ValueError("Formato de imagen no compatible con la vista previa")
    encoded = base64.b64encode(data).decode("ascii")
    return {"image": f"data:image/{mime};base64,{encoded}"}


def handle(request, env=None):
    if not isinstance(request, dict):
        raise ValueError("Solicitud de portapapeles inválida")
    action = request.get("action")
    if action == "list":
        return view(env, query=request.get("query", ""), section=request.get("section", "all"), runner=_run)
    if action == "preferences":
        return preferences(env)
    if action == "settings":
        save_preferences(request.get("enabled"), request.get("maxRows"), env)
        return {}
    if action in ("delete", "wipe") and request.get("confirm") is not True:
        raise ValueError("La acción requiere confirmación")
    if action == "wipe":
        wipe(env, runner=_run)
        return {}
    if action not in ("copy", "delete", "edit", "open", "preview"):
        raise ValueError("Acción de portapapeles desconocida")
    batch = request.get("ids") if action == "delete" else None
    if batch is not None:
        if not isinstance(batch, list) or not batch:
            raise ValueError("Selección de portapapeles inválida")
        wanted = {_identifier(item) for item in batch}
        # Las que ya no existan se ignoran: el resultado pedido es el mismo.
        delete([item for item in list_entries(env, limit=CLIPHIST_MAX_ITEMS, runner=_run)
                if item["id"] in wanted], env, runner=_run)
        return {}
    identifier = _identifier(request.get("id"))
    entries = list_entries(env, limit=CLIPHIST_MAX_ITEMS, runner=_run)
    entry = next((item for item in entries if item["id"] == identifier), None)
    if entry is None:
        raise ValueError("La entrada de portapapeles ya no existe")
    if action == "preview":
        return _preview(entry, env)
    if action == "copy":
        copy(entry, env, runner=_run)
    elif action == "delete":
        delete(entry, env, runner=_run)
    elif action == "edit":
        _edit_image(entry, env)
    else:
        _open_entry(entry, env)
    return {}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    show = sub.add_parser("list")
    show.add_argument("--query", default="")
    show.add_argument("--section", choices=SECTION_NAMES, default="all")
    show.add_argument("--limit", type=int)
    sub.add_parser("info")
    args = parser.parse_args(argv)
    try:
        if args.action == "list":
            print(json.dumps(view(query=args.query, section=args.section, limit=args.limit),
                             ensure_ascii=False))
        else:
            print(json.dumps(storage_info(), ensure_ascii=False))
        return 0
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"Portapapeles: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
