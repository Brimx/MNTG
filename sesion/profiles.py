from contextlib import contextmanager
import fcntl
import json
import os
from pathlib import Path
import stat
import tempfile


EXTENSIONS = {".json", ".lua", ".conf"}


@contextmanager
def _directory(path, *, dir_fd=None):
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=dir_fd)
    try:
        yield fd
    finally:
        os.close(fd)


def _initialized(base: Path) -> bool:
    try:
        mode = base.lstat().st_mode
    except FileNotFoundError:
        return False
    if not stat.S_ISDIR(mode):
        raise NotADirectoryError(f"La configuración privada no es un directorio: {base}")
    return True


def _reject_constant(value: str):
    raise ValueError(f"Constante no permitida en JSON: {value}")


def _copy_profiles(source: Path, destination: Path) -> None:
    with _directory(source) as source_fd, _directory("profiles", dir_fd=source_fd) as profiles_fd:
        with os.scandir(profiles_fd) as entries:
            for entry in sorted(entries, key=lambda entry: entry.name):
                name = Path(entry.name)
                if (name.suffix not in EXTENSIONS or name.stem.casefold() == "fallback"
                        or not entry.is_file(follow_symlinks=False)):
                    continue
                fd = os.open(entry.name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK,
                             dir_fd=profiles_fd)
                with os.fdopen(fd, "rb") as profile:
                    if not stat.S_ISREG(os.fstat(profile.fileno()).st_mode):
                        raise ValueError(f"El perfil dejó de ser un archivo regular: {source / 'profiles' / name}")
                    data = profile.read()
                if name.suffix == ".json":
                    try:
                        json.loads(data, parse_constant=_reject_constant)
                    except ValueError as error:
                        raise ValueError(f"JSON inválido en {source / 'profiles' / name}: {error}") from error
                (destination / name).write_bytes(data)


def prepare(source: Path, base: Path) -> None:
    """Crea una sola vez el directorio privado con una copia de los profiles."""
    if _initialized(base):
        return
    base.parent.mkdir(parents=True, exist_ok=True)
    with _directory(base.parent) as parent_fd:
        fcntl.flock(parent_fd, fcntl.LOCK_EX)
        if _initialized(base):
            return
        with tempfile.TemporaryDirectory(prefix=f".{base.name}-", dir=base.parent) as temp:
            staging = Path(temp)
            profiles = staging / "profiles"
            profiles.mkdir()
            _copy_profiles(source, profiles)
            staging.rename(base)
