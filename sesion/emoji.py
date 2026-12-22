"""Índice de emoji con secciones, fuente por grupo y búsqueda difusa."""
import argparse
import gzip
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

import fuzzy

WL_COPY = "/usr/bin/wl-copy"
MAX_RECENT = 24
MAX_VISIBLE = 300
BUNDLED_INDEX = Path(__file__).with_name("emoji-categorized.json.gz")
GROUP_FONTS = {
    10: "JetBrainsMono Nerd Font Mono",
    11: "",
}
DEFAULT_FONT = "Noto Color Emoji"


def _run(argv, input_data=None):
    # El proveedor de selección puede sobrevivir al proceso que inicia la copia.
    return subprocess.run(argv, check=True, timeout=5, input=input_data,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def _env(env=None):
    return os.environ if env is None else env


def _home(env=None):
    value = _env(env).get("HOME")
    return Path(value) if value else Path.home()


def data_home(env=None):
    value = _env(env).get("XDG_DATA_HOME")
    return Path(value) if value else _home(env) / ".local/share"


def config_home(env=None):
    value = _env(env).get("XDG_CONFIG_HOME")
    return Path(value) if value else _home(env) / ".config"


def data_path(env=None):
    override = _env(env).get("MNTG_EMOJI_DATA")
    if override:
        return Path(override)
    return data_home(env) / "mntg" / "emoji-categorized.json"


def recents_path(env=None):
    override = _env(env).get("MNTG_EMOJI_RECENTS")
    if override:
        return Path(override)
    return config_home(env) / "mntg" / "emoji" / "recientes.txt"


def font_for_group(group):
    try:
        group = int(group)
    except (TypeError, ValueError):
        return ""
    return GROUP_FONTS.get(group, DEFAULT_FONT)


def load_index(env=None):
    path = data_path(env)
    try:
        try:
            raw = path.read_bytes()
        except FileNotFoundError:
            if _env(env).get("MNTG_EMOJI_DATA"):
                raise ValueError(f"No existe el índice de emoji: {path}") from None
            raw = gzip.decompress(BUNDLED_INDEX.read_bytes())
            _atomic_write(path, raw)
        document = json.loads(raw)
    except (OSError, ValueError, EOFError) as error:
        raise ValueError(f"Índice de emoji inválido: {error}") from error
    if not isinstance(document, dict):
        raise ValueError("Índice de emoji inválido")
    groups = document.get("groups")
    items = document.get("items")
    if not isinstance(groups, list) or not isinstance(items, list):
        raise ValueError("Índice de emoji sin groups/items")
    clean_groups = []
    for group in groups:
        if not isinstance(group, dict) or not isinstance(group.get("id"), int) or isinstance(group.get("id"), bool):
            raise ValueError("Grupo de emoji inválido")
        name = group.get("name")
        if not isinstance(name, str) or not name:
            raise ValueError("Nombre de grupo inválido")
        font = group.get("font")
        if not isinstance(font, str):
            font = font_for_group(group["id"])
        clean_groups.append({"id": group["id"], "name": name, "font": font})
    group_fonts = {group["id"]: group["font"] for group in clean_groups}
    clean_items = []
    for item in items:
        if not isinstance(item, dict) or not isinstance(item.get("c"), str) or not item["c"]:
            continue
        group = item.get("g", -1)
        if not isinstance(group, int) or isinstance(group, bool):
            group = -1
        font = group_fonts[group] if group in group_fonts else font_for_group(group)
        clean_items.append({
            "c": item["c"],
            "label": item.get("label") if isinstance(item.get("label"), str) else "",
            "tags": item.get("tags") if isinstance(item.get("tags"), str) else "",
            "g": group,
            "o": item.get("o", 0) if isinstance(item.get("o"), (int, float)) else 0,
            "font": font,
        })
    return {"groups": clean_groups, "items": clean_items, "path": str(path)}


def load_recents(env=None):
    try:
        lines = recents_path(env).read_text(encoding="utf-8").splitlines()
    except FileNotFoundError:
        return []
    except OSError:
        return []
    return [line for line in lines if line][:MAX_RECENT]


def _atomic_write(path, data):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    tmp = Path(name)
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


def touch(char, env=None):
    if not isinstance(char, str) or not char or "\n" in char or "\r" in char:
        raise ValueError("Emoji inválido")
    next_items = [char] + [item for item in load_recents(env) if item != char]
    next_items = next_items[:MAX_RECENT]
    _atomic_write(recents_path(env), ("\n".join(next_items) + "\n").encode("utf-8"))
    return next_items


def copy(char, env=None, *, runner=_run):
    if not isinstance(char, str) or not char or "\n" in char or "\r" in char:
        raise ValueError("Emoji inválido")
    data = char.encode("utf-8")
    runner([WL_COPY, "--type", "text/plain;charset=utf-8"], input_data=data)
    touch(char, env)
    return len(data)


def sections(index, recents=()):
    result = [
        {"id": "all", "name": "Todo", "count": len(index["items"]), "font": None},
        {"id": "recents", "name": "Recientes", "count": len(recents), "font": None},
    ]
    counts = {}
    for item in index["items"]:
        counts[item["g"]] = counts.get(item["g"], 0) + 1
    for group in index["groups"]:
        result.append({
            "id": str(group["id"]),
            "name": group["name"],
            "count": counts.get(group["id"], 0),
            "font": group["font"],
        })
    return result


def _search_text(item):
    return f"{item['c']} {item['label']} {item['tags']}"


def _token_match(text, token):
    # Una coincidencia contigua precede a cualquier subsecuencia del mismo término.
    start = text.find(token)
    if start >= 0:
        boundary = start == 0 or not text[start - 1].isalnum()
        return (2 if boundary else 1), 0, range(start, start + len(token))

    indexes = []
    start = 0
    for char in token:
        match = text.find(char, start)
        if match == -1:
            return None
        indexes.append(match)
        start = match + 1
    # Acorta la primera coincidencia sin volver a recorrer todo el texto.
    end = indexes[-1]
    start = end
    for index in range(len(token) - 2, -1, -1):
        start = text.rfind(token[index], 0, start)
        indexes[index] = start
    return 0, end - start + 1 - len(token), indexes


def search_items(query, items, *, limit=MAX_VISIBLE):
    tokens = fuzzy.fold(query).split()
    if not tokens:
        return [{**item, "searchText": _search_text(item), "positions": []}
                for item in items[:limit]], len(items)
    matches = []
    for order, item in enumerate(items):
        original = _search_text(item)
        folded = fuzzy.fold(original)
        score = gaps = 0
        positions = []
        for token in tokens:
            match = _token_match(folded, token)
            if match is None:
                break
            strength, skipped, found = match
            score += strength
            gaps += skipped
            positions.extend(found)
        else:
            rank = (-score, gaps, item["g"] == 10, len(original), min(positions), order)
            matches.append((rank, item, original, positions))
    matches.sort(key=lambda match: match[0])
    selected = []
    for _, item, original, positions in matches[:limit]:
        _, indexes = fuzzy._fold_map(original)
        selected.append({**item, "searchText": original,
                         "positions": sorted({indexes[position] for position in positions})})
    return selected, len(matches)


def view(env=None, *, query="", section="all", limit=MAX_VISIBLE, index=None, recents=None):
    index = load_index(env) if index is None else index
    recents = load_recents(env) if recents is None else list(recents)
    section_name = str(section)
    if section_name not in {"all", "recents"} and not any(
            str(group["id"]) == section_name for group in index["groups"]):
        raise ValueError("Sección de emoji desconocida")
    sections_list = sections(index, recents)
    if section_name == "recents":
        by_char = {}
        for item in index["items"]:
            by_char.setdefault(item["c"], item)
        base = [by_char.get(char, {"c": char, "label": "", "tags": "", "g": -2, "o": 0,
                                  "font": DEFAULT_FONT})
                for char in recents]
    elif section_name == "all":
        base = index["items"]
    else:
        group_id = int(section_name)
        base = [item for item in index["items"] if item["g"] == group_id]
    selected, total = search_items(query, base, limit=limit)
    return {"sections": sections_list, "items": selected,
            "section": section_name, "query": query, "total": total}


def handle(request, env=None):
    """Atiende el selector. Las posiciones son puntos de código de searchText."""
    action = request.get("action")
    if action == "copy":
        copy(request.get("char"), env)
        return {}
    if action != "list":
        raise ValueError("Acción de emoji desconocida")
    query = request.get("query", "")
    limit = request.get("limit", MAX_VISIBLE)
    if not isinstance(query, str):
        raise ValueError("Consulta de emoji inválida")
    if type(limit) is not int or limit < 0:
        raise ValueError("Límite de emoji inválido")
    return view(env, query=query, section=request.get("section", "all"), limit=limit)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    show = sub.add_parser("list")
    show.add_argument("--query", default="")
    show.add_argument("--section", default="all")
    show.add_argument("--limit", type=int, default=MAX_VISIBLE)
    sub.add_parser("sections")
    args = parser.parse_args(argv)
    try:
        if args.action == "list":
            result = handle({"action": "list", "query": args.query,
                             "section": args.section, "limit": args.limit})
            print(json.dumps(result, ensure_ascii=False))
        else:
            index = load_index()
            print(json.dumps(sections(index, load_recents()), ensure_ascii=False))
        return 0
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"Emoji: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
