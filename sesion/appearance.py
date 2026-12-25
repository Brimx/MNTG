"""Paleta privada, generación de Lua y transacción de apariencia de MNTG."""
import argparse
from contextlib import contextmanager
import fcntl
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

VERSION = 1
SALA = "4f8bff"
ALLOWED_KEYS = (
    "primary", "secondary", "onPrimary", "surfaceContainer",
    "outline", "onSurfaceVariant", "inversePrimary",
)
MODES = ("Tinta", "Grabado", "Fijo", "Vívido", "Monocromo")
DEFAULT_THEME = {
    "primary": "abcae9",
    "secondary": "b8c8db",
    "onPrimary": "173248",
    "surfaceContainer": "151a20",
    "outline": "8d949c",
    "onSurfaceVariant": "c2c7cf",
    "inversePrimary": "406280",
}


def config_home(env=None):
    env = os.environ if env is None else env
    value = env.get("XDG_CONFIG_HOME")
    if value:
        return Path(value)
    home = env.get("HOME")
    return (Path(home) if home else Path.home()) / ".config"


def generated_path(env=None):
    env = os.environ if env is None else env
    override = env.get("MNTG_APPEARANCE")
    return Path(override) if override else config_home(env) / "mntg" / "generated" / "appearance.lua"


def foot_colors_path(env=None):
    env = os.environ if env is None else env
    override = env.get("MNTG_FOOT_COLORS")
    return Path(override) if override else config_home(env) / "mntg" / "generated" / "foot-colors.ini"


def manifest_path(env=None):
    env = os.environ if env is None else env
    override = env.get("MNTG_APPEARANCE_STATE")
    return Path(override) if override else config_home(env) / "mntg" / "state" / "appearance.json"


def parse_hex(value):
    if isinstance(value, int):
        if not 0 <= value <= 0xFFFFFF:
            raise ValueError("Color fuera de rango")
        return value
    if not isinstance(value, str):
        raise ValueError("Color inválido")
    text = value.strip().lstrip("#").lower()
    if len(text) != 6 or any(char not in "0123456789abcdef" for char in text):
        raise ValueError(f"Color hex inválido: {value}")
    return int(text, 16)


def hex_color(value):
    return f"{parse_hex(value):06x}"


def luminance(value):
    rgb = parse_hex(value)
    channels = [(rgb >> shift & 255) / 255 for shift in (16, 8, 0)]
    return sum(weight * (channel / 12.92 if channel <= 0.04045 else ((channel + 0.055) / 1.055) ** 2.4)
               for weight, channel in zip((0.2126, 0.7152, 0.0722), channels))


def contrast(first, second):
    low, high = sorted((luminance(first), luminance(second)))
    return (high + 0.05) / (low + 0.05)


def _text_on(background):
    candidates = ("06101f", "f2ede4", "000000", "ffffff")
    return max(candidates, key=lambda candidate: contrast(background, candidate))


def _mix(first, second, amount):
    a, b = parse_hex(first), parse_hex(second)
    result = 0
    for shift in (16, 8, 0):
        ca, cb = a >> shift & 255, b >> shift & 255
        result |= round(ca + (cb - ca) * amount) << shift
    return f"{result:06x}"


def _accent_from_colors(colors):
    from materialyoucolor.hct import Hct
    total = sum(colors.values())
    eligible = []
    for rgb, count in colors.items():
        hct = Hct.from_int(rgb)
        if hct.chroma >= 20 and 20 <= hct.tone <= 85 and count >= total * 0.005:
            eligible.append((count * min(60, hct.chroma), rgb))
    if not eligible:
        return None, SALA
    seed = max(eligible)[1]
    hct = Hct.from_int(seed)
    hct.chroma = min(hct.chroma, 60)
    hct.tone = 68
    accent = f"{hct.to_int() & 0xFFFFFF:06x}"
    if min(contrast(accent, surface) for surface in ("080808", "111118", "06101f")) < 4.5:
        return seed & 0xFFFFFF, SALA
    return seed & 0xFFFFFF, accent


def extract_accent(path):
    from materialyoucolor.quantize import ImageQuantizeCelebi
    try:
        colors = ImageQuantizeCelebi(str(path), 1, 128)
        seed, accent = _accent_from_colors(colors)
    except Exception:
        seed, accent = None, SALA
    return {
        "seed": f"{seed:06x}" if seed is not None else None,
        "accent": accent,
        "fallback": accent == SALA and seed is None,
    }


def derive_theme(accent=SALA, mode="Tinta", overrides=None):
    if mode not in MODES:
        raise ValueError(f"Modalidad desconocida: {mode}")
    if overrides is not None and not isinstance(overrides, dict):
        raise ValueError("Los ajustes de color deben ser un objeto")
    overrides = dict(overrides or {})
    unknown = set(overrides) - set(ALLOWED_KEYS)
    if unknown:
        raise ValueError(f"Color no ajustable: {sorted(unknown)[0]}")
    primary = hex_color(SALA if mode == "Fijo" else accent)
    surface = DEFAULT_THEME["surfaceContainer"]
    if mode == "Vívido":
        try:
            from materialyoucolor.hct import Hct
            hct = Hct.from_int(parse_hex(primary))
            hct.chroma = min(80, hct.chroma * 1.25 + 5)
            candidate = f"{hct.to_int() & 0xFFFFFF:06x}"
            if min(contrast(candidate, value) for value in ("080808", "111118", "06101f")) >= 4.5:
                primary = candidate
        except Exception:
            pass
    elif mode == "Monocromo":
        try:
            from materialyoucolor.hct import Hct
            hct = Hct.from_int(parse_hex(primary))
            hct.chroma = 0
            hct.tone = max(70, min(88, hct.tone))
            primary = f"{hct.to_int() & 0xFFFFFF:06x}"
        except Exception:
            primary = "c9ced6"
    # La paleta acompaña al fondo en todos los modos salvo Fijo; el papel y el
    # texto siguen siendo claros y el contraste se revalida al final.
    if mode != "Fijo":
        tint = {"Tinta": 0.07, "Grabado": 0.11, "Vívido": 0.08, "Monocromo": 0.03}.get(mode, 0.07)
        surface = _mix(surface, primary, tint)
    theme = dict(DEFAULT_THEME)
    theme["primary"] = primary
    theme["surfaceContainer"] = surface
    theme["secondary"] = _mix(primary, "f2ede4", 0.35)
    theme["outline"] = _mix(DEFAULT_THEME["outline"], primary, 0.35)
    theme["onSurfaceVariant"] = _mix(DEFAULT_THEME["onSurfaceVariant"], primary, 0.12)
    for key, value in overrides.items():
        theme[key] = hex_color(value)
    primary, surface = theme["primary"], theme["surfaceContainer"]
    if "primary" not in overrides and contrast(primary, surface) < 3:
        endpoint = _text_on(surface)
        for step in range(1, 101):
            candidate = _mix(primary, endpoint, step / 100)
            if contrast(candidate, surface) >= 3:
                theme["primary"] = primary = candidate
                break
    if "onPrimary" not in overrides:
        theme["onPrimary"] = _text_on(primary)
    if "inversePrimary" not in overrides:
        theme["inversePrimary"] = _mix(primary, "000000", 0.45)
    if "onSurfaceVariant" not in overrides and contrast(theme["onSurfaceVariant"], surface) < 4.5:
        theme["onSurfaceVariant"] = _text_on(surface)
    if mode == "Monocromo" and "secondary" not in overrides:
        theme["secondary"] = _mix(primary, surface, 0.35)
    validate_theme(theme)
    return theme


def theme_tokens(theme):
    """Tokens derivados para Hyprland y superficies MNTG."""
    clean = validate_theme(theme)
    primary = clean["primary"]
    return {
        "primary": primary,
        "active_border": f"rgba({primary}e6)",
        "inactive_border": f"rgba({clean['onSurfaceVariant']}11)",
        "shadow": f"rgba({clean['inversePrimary']}10)",
        "groupbar_active": f"rgba({primary}d4)",
        "groupbar_inactive": f"rgba({clean['outline']}d4)",
        "groupbar_locked_active": f"rgba({primary}d4)",
        "groupbar_locked_inactive": f"rgba({clean['secondary']}d4)",
        "groupbar_text": f"rgb({clean['onPrimary']})",
        "selection": primary,
        "focus": primary,
        "surface": clean["surfaceContainer"],
    }


def validate_theme(theme):
    if not isinstance(theme, dict):
        raise ValueError("Tema inválido")
    if set(theme) != set(ALLOWED_KEYS):
        raise ValueError("Claves de tema no admitidas")
    clean = {}
    for key in ALLOWED_KEYS:
        clean[key] = hex_color(theme[key])
    if contrast(clean["onPrimary"], clean["primary"]) < 4.5:
        raise ValueError("Contraste insuficiente entre primary y onPrimary")
    if contrast(clean["onSurfaceVariant"], clean["surfaceContainer"]) < 4.5:
        raise ValueError("Contraste insuficiente en texto secundario")
    if contrast(clean["primary"], clean["surfaceContainer"]) < 3:
        raise ValueError("Contraste insuficiente entre el foco y la superficie")
    return clean


def render_scheme_lua(theme):
    clean = validate_theme(theme)
    lines = ["-- Generado por MNTG. No editar a mano.", "return {"]
    for key in ALLOWED_KEYS:
        lines.append(f'    {key} = "{clean[key]}",')
    lines.append("}")
    return "\n".join(lines) + "\n"


def _atomic_write(path, data, mode=0o600):
    path = Path(path)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=path.name + ".", dir=path.parent)
    tmp = Path(name)
    try:
        with os.fdopen(fd, "wb") as output:
            os.fchmod(output.fileno(), mode)
            output.write(data.encode("utf-8") if isinstance(data, str) else data)
        tmp.replace(path)
    except BaseException:
        try:
            tmp.unlink(missing_ok=True)
        except OSError:
            pass
        raise


def load_manifest(env=None):
    path = manifest_path(env)
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return None
    except (OSError, ValueError) as error:
        raise ValueError(f"Manifiesto inválido: {error}") from error
    if not isinstance(data, dict) or data.get("version") != VERSION:
        raise ValueError("Versión de manifiesto no compatible")
    validate_theme(data.get("theme"))
    if not isinstance(data.get("revision"), int):
        raise ValueError("Revisión inválida")
    return data


@contextmanager
def _publication_lock(env):
    path = manifest_path(env).with_suffix(".lock")
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        os.close(fd)


def _blend_hex(a, b, ratio):
    va, vb = parse_hex(a), parse_hex(b)
    r = round(((va >> 16) & 255) * (1 - ratio) + ((vb >> 16) & 255) * ratio)
    g = round(((va >> 8) & 255) * (1 - ratio) + ((vb >> 8) & 255) * ratio)
    bl = round((va & 255) * (1 - ratio) + (vb & 255) * ratio)
    return f"{max(0, min(255, r)):02x}{max(0, min(255, g)):02x}{max(0, min(255, bl)):02x}"


def render_foot_colors(theme):
    clean = validate_theme(theme)
    bg = _blend_hex("07090d", clean["surfaceContainer"], 0.38)
    fg = "f2ede4"
    p = clean["primary"]
    s = clean["secondary"]
    inv = clean["inversePrimary"]
    muted = clean["onSurfaceVariant"]
    out = clean["outline"]
    selection = _blend_hex(inv, p, 0.4)
    reg0 = _blend_hex(bg, out, 0.12)
    reg1 = _blend_hex("e86a62", p, 0.18)
    reg2 = _blend_hex("7bbf8e", s, 0.28)
    reg3 = _blend_hex("e5b567", p, 0.20)
    reg4 = p
    reg5 = _blend_hex(s, "c6a8e8", 0.35)
    reg6 = _blend_hex(p, "7fd4de", 0.35)
    reg7 = _blend_hex(fg, muted, 0.25)
    br0 = out
    br1 = _blend_hex(reg1, fg, 0.25)
    br2 = _blend_hex(reg2, fg, 0.25)
    br3 = _blend_hex(reg3, fg, 0.25)
    br4 = _blend_hex(reg4, fg, 0.22)
    br5 = _blend_hex(reg5, fg, 0.22)
    br6 = _blend_hex(reg6, fg, 0.22)
    br7 = "fffaf2"
    lines = [
        "# Generado por MNTG. No editar a mano.",
        "[colors-dark]",
        f"background={bg}",
        f"foreground={fg}",
        f"cursor={fg} {p}",
        f"selection-background={selection}",
        f"selection-foreground={fg}",
        f"regular0={reg0}",
        f"regular1={reg1}",
        f"regular2={reg2}",
        f"regular3={reg3}",
        f"regular4={reg4}",
        f"regular5={reg5}",
        f"regular6={reg6}",
        f"regular7={reg7}",
        f"bright0={br0}",
        f"bright1={br1}",
        f"bright2={br2}",
        f"bright3={br3}",
        f"bright4={br4}",
        f"bright5={br5}",
        f"bright6={br6}",
        f"bright7={br7}",
        "",
    ]
    return "\n".join(lines)


def _publish(document, env, runner):
    files = {
        generated_path(env): render_scheme_lua(document["theme"]),
        foot_colors_path(env): render_foot_colors(document["theme"]),
        manifest_path(env): json.dumps(document, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
    }
    originals = {}
    for path in files:
        try:
            originals[path] = (path.read_bytes(), path.stat().st_mode & 0o777)
        except FileNotFoundError:
            originals[path] = None
    written = []
    try:
        for path, data in files.items():
            _atomic_write(path, data)
            written.append(path)
        if runner is not None:
            result = runner(["/usr/bin/hyprctl", "reload"])
            code = getattr(result, "returncode", 0)
            if isinstance(code, int) and code != 0:
                raise ValueError(f"La recarga de Hyprland falló con código {code}")
    except BaseException:
        for path in reversed(written):
            original = originals[path]
            if original is None:
                path.unlink(missing_ok=True)
            else:
                _atomic_write(path, *original)
        raise
    return {**document, "reloaded": True} if runner is not None else document


def _revision_state(theme, mode="Tinta", accent=SALA, source_hash="", metadata=None):
    clean = validate_theme(theme)
    return {
        "mode": mode,
        "accent": hex_color(accent),
        "source_hash": source_hash,
        "theme": clean,
        "tokens": theme_tokens(clean),
        "metadata": dict(metadata or {}),
    }


def _next_revision(state, current):
    previous_state = None
    if current is not None:
        previous_state = _revision_state(
            current["theme"], current.get("mode", "Tinta"), current.get("accent", SALA),
            current.get("source_hash", ""), current.get("metadata"),
        )
        previous_state["tokens"] = current.get("tokens", previous_state["tokens"])
    return {
        "version": VERSION,
        "revision": (current or {}).get("revision", 0) + 1,
        **state,
        "previous": previous_state["theme"] if previous_state else None,
        "previous_state": previous_state,
    }


def commit(theme, *, env=None, mode="Tinta", accent=SALA, source_hash="", metadata=None):
    state = _revision_state(theme, mode, accent, source_hash, metadata)
    with _publication_lock(env):
        return _publish(_next_revision(state, load_manifest(env)), env, None)


def rollback(env=None, runner=None, *, expected_revision=None):
    with _publication_lock(env):
        current = load_manifest(env)
        if current is None:
            raise ValueError("No hay una revisión anterior para restaurar")
        if expected_revision is not None and current["revision"] != expected_revision:
            raise ValueError("Revisión obsoleta")
        previous = current.get("previous_state")
        if previous is None:
            previous = _revision_state(current.get("previous") or DEFAULT_THEME,
                                       metadata={"path": None, "overrides": {}})
        return _publish(_next_revision(previous, current), env, runner)


def preview_image(path, *, mode="Tinta", overrides=None, catalog_env=None):
    path = Path(path)
    try:
        sample = path
        if catalog_env is not None:
            import wallpapers
            sample, stamp = wallpapers.palette_sample(path, catalog_env)
        digest = sha256(path.read_bytes()).hexdigest()
        accent = extract_accent(sample)
        if catalog_env is not None and path.lstat().st_ctime_ns != stamp:
            raise ValueError("La imagen cambió durante la vista previa")
        if sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError("La imagen cambió durante la vista previa")
    except OSError as error:
        raise ValueError(f"No se pudo leer la imagen: {error}") from error
    theme = derive_theme(accent["accent"], mode, overrides)
    return {
        "accent": accent,
        "theme": theme,
        "tokens": theme_tokens(theme),
        "mode": mode,
        "overrides": dict(overrides or {}),
        "source_hash": digest,
    }


def apply_image(path, *, env=None, mode="Tinta", overrides=None, runner=None, expected_hash=None,
                expected_revision=None, catalog_env=None):
    path = Path(path).expanduser().resolve()
    with _publication_lock(env):
        current = load_manifest(env)
        if expected_revision is not None and (current or {}).get("revision", 0) != expected_revision:
            raise ValueError("Revisión obsoleta")
        preview = preview_image(path, mode=mode, overrides=overrides, catalog_env=catalog_env)
        if expected_hash is not None and preview["source_hash"] != expected_hash:
            raise ValueError("La imagen cambió desde la vista previa")
        state = _revision_state(
            preview["theme"], mode, preview["accent"]["accent"], preview["source_hash"],
            {"path": str(path), "seed": preview["accent"]["seed"],
             "fallback": preview["accent"]["fallback"], "overrides": preview["overrides"]},
        )
        return _publish(_next_revision(state, current), env, runner)


def _parse_override(text):
    if "=" not in text:
        raise ValueError("Ajuste inválido; usa CLAVE=COLOR")
    key, value = text.split("=", 1)
    return key.strip(), value.strip()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    preview = sub.add_parser("preview")
    preview.add_argument("image")
    preview.add_argument("--mode", choices=MODES, default="Tinta")
    preview.add_argument("--override", action="append", default=[])
    apply_cmd = sub.add_parser("apply")
    apply_cmd.add_argument("image")
    apply_cmd.add_argument("--mode", choices=MODES, default="Tinta")
    apply_cmd.add_argument("--override", action="append", default=[])
    apply_cmd.add_argument("--reload", action="store_true",
                           help="Recargar Hyprland tras publicar appearance.lua")
    sub.add_parser("show")
    sub.add_parser("rollback")
    args = parser.parse_args(argv)
    try:
        overrides = dict(_parse_override(item) for item in getattr(args, "override", []))
        if args.action == "preview":
            print(json.dumps(preview_image(args.image, mode=args.mode, overrides=overrides),
                             ensure_ascii=False))
        elif args.action == "apply":
            runner = (lambda argv: subprocess.run(argv, check=True, capture_output=True, timeout=5)) \
                if args.reload else None
            print(json.dumps(apply_image(args.image, mode=args.mode, overrides=overrides,
                                         runner=runner), ensure_ascii=False))
        elif args.action == "show":
            manifest = load_manifest()
            if manifest is None:
                print(json.dumps({"theme": DEFAULT_THEME}, ensure_ascii=False))
            else:
                print(json.dumps(manifest, ensure_ascii=False))
        elif args.action == "rollback":
            print(json.dumps(rollback(), ensure_ascii=False))
        return 0
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"Apariencia: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
