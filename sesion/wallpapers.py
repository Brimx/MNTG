"""Catálogo de fondos estáticos con miniaturas locales."""
import hashlib
import os
from pathlib import Path
import stat
import tempfile


FORMATS = {
    ".avif": "AVIF",
    ".bmp": "BMP",
    ".gif": "GIF",
    ".jpeg": "JPEG",
    ".jpg": "JPEG",
    ".png": "PNG",
    ".webp": "WEBP",
}
THUMBNAIL_SIZE = 320


def _home(env):
    return Path(env["HOME"]) if env.get("HOME") else Path.home()


def _root(env):
    override = env.get("MNTG_WALLPAPERS")
    if override:
        return Path(override).absolute()
    home = _home(env)
    pictures = home / "Imágenes" if (home / "Imágenes").is_dir() else home / "Pictures"
    return (pictures / "Wallpapers").absolute()


def _cache_dir(env):
    override = env.get("XDG_CACHE_HOME")
    base = Path(override) if override else _home(env) / ".cache"
    return base.absolute() / "mntg" / "wallpapers"


def _is_directory(path):
    return stat.S_ISDIR(path.lstat().st_mode)


def _check_root(root):
    if ".." in root.parts or not all(_is_directory(path) for path in (*reversed(root.parents), root)):
        raise ValueError("La carpeta de fondos debe ser un directorio sin enlaces simbólicos")


def _check_path(path, root):
    if (not path.is_absolute() or ".." in path.parts or root not in path.parents
            or path.suffix.lower() not in FORMATS):
        raise ValueError("Ruta de fondo inválida")
    for parent in reversed(path.parent.relative_to(root).parents):
        if not _is_directory(root / parent):
            raise ValueError("La ruta del fondo contiene un enlace simbólico")
    if not _is_directory(path.parent):
        raise ValueError("La ruta del fondo contiene un enlace simbólico")
    metadata = path.lstat()
    if not stat.S_ISREG(metadata.st_mode):
        raise ValueError("El fondo debe ser un archivo regular")
    return metadata


def _read_image(path, metadata, *, header_only=False):
    from PIL import Image, ImageOps

    # O_NONBLOCK evita bloquear si se reemplaza el archivo por una tubería.
    with open(path, "rb", opener=lambda name, flags: os.open(
            name, flags | os.O_NOFOLLOW | os.O_NONBLOCK)) as source:
        if not os.path.samestat(metadata, os.fstat(source.fileno())):
            raise ValueError("El fondo cambió durante la lectura")
        with Image.open(source, formats=[FORMATS[path.suffix.lower()]]) as image:
            if getattr(image, "n_frames", 1) != 1:
                raise ValueError("El fondo debe ser una imagen estática")
            if header_only:
                return None
            return ImageOps.exif_transpose(image)


def validate_path(path, env=None):
    """Valida una ruta absoluta del catálogo sin generar archivos."""
    from PIL import Image

    env = os.environ if env is None else env
    root = _root(env)
    try:
        path = Path(path)
        _check_root(root)
        metadata = _check_path(path, root)
        with _read_image(path, metadata):
            return path
    except (OSError, SyntaxError, EOFError, OverflowError, TypeError, ValueError,
            Image.DecompressionBombError) as error:
        raise ValueError(f"Fondo inválido: {error}") from error


def _thumbnail(path, metadata, cache_dir, *, lazy=False):
    from PIL import Image

    stamp = (metadata.st_dev, metadata.st_ino, metadata.st_size, metadata.st_mtime_ns, metadata.st_ctime_ns)
    key = hashlib.sha256(os.fsencode(path) + repr(stamp).encode())
    target = cache_dir / f"{key.hexdigest()}.png"
    try:
        if stat.S_ISREG(target.lstat().st_mode):
            return target
    except FileNotFoundError:
        pass

    if lazy:
        # Qt loads only the visible cells at their requested sourceSize.
        _read_image(path, metadata, header_only=True)
        return path

    with _read_image(path, metadata) as image:
        image.thumbnail((THUMBNAIL_SIZE, THUMBNAIL_SIZE), Image.Resampling.LANCZOS)
        mode = "RGBA" if "A" in image.getbands() or "transparency" in image.info else "RGB"
        cache_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
        output = tempfile.NamedTemporaryFile(dir=cache_dir, prefix=".wallpaper-", delete=False)
        temporary = Path(output.name)
        try:
            with output, image.convert(mode) as converted:
                converted.save(output, format="PNG")
            temporary.replace(target)
        finally:
            temporary.unlink(missing_ok=True)
    return target


def palette_sample(path, env):
    """Use only a thumbnail produced for this exact version of a catalog file."""
    from PIL import Image

    root = _root(env)
    try:
        _check_root(root)
        metadata = _check_path(path, root)
        sample = _thumbnail(path, metadata, _cache_dir(env))
        return sample, metadata.st_ctime_ns
    except (OSError, SyntaxError, EOFError, OverflowError, TypeError, ValueError,
            Image.DecompressionBombError) as error:
        raise ValueError(f"Fondo inválido: {error}") from error


def default_entry(env=None):
    """Primer fondo válido del catálogo, sin generar miniaturas."""
    env = os.environ if env is None else env
    root = _root(env)
    try:
        _check_root(root)
    except (OSError, ValueError):
        return None
    for directory, subdirs, filenames in os.walk(root, followlinks=False):
        subdirs.sort(key=str.casefold)
        for filename in sorted(filenames, key=str.casefold):
            path = Path(directory) / filename
            if path.suffix.lower() not in FORMATS:
                continue
            try:
                _check_path(path, root)
            except (OSError, ValueError):
                continue
            return {"path": str(path), "name": path.stem, "url": path.as_uri()}
    return None


def catalog(env=None, *, lazy=False):
    """Devuelve los fondos disponibles y las URI de sus miniaturas y originales."""
    from PIL import Image

    env = os.environ if env is None else env
    root = _root(env)
    try:
        _check_root(root)
    except (OSError, ValueError):
        return []

    cache_dir = _cache_dir(env)
    results = []
    for directory, subdirs, filenames in os.walk(root, followlinks=False):
        subdirs.sort(key=str.casefold)
        for filename in sorted(filenames, key=str.casefold):
            path = Path(directory) / filename
            if path.suffix.lower() not in FORMATS:
                continue
            try:
                metadata = _check_path(path, root)
                thumbnail = _thumbnail(path, metadata, cache_dir, lazy=lazy)
            except (OSError, SyntaxError, EOFError, OverflowError, ValueError,
                    Image.DecompressionBombError):
                continue
            results.append({
                "path": str(path),
                "name": path.stem,
                "thumbnail": thumbnail.as_uri(),
                "url": path.as_uri(),
            })
    return results
