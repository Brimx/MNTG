"""Letras locales opcionales para la pista activa."""

import errno
import os
from pathlib import Path
import re
import stat
from urllib.parse import unquote, urlsplit


MAX_BYTES = 256 * 1024
MAX_LRC_TEXT = 4 * MAX_BYTES
DIRECTORY_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
LYRICS_FLAGS = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
MISSING = {errno.ENOENT, errno.ENOTDIR, errno.ELOOP, errno.ENAMETOOLONG}
TIMESTAMP = re.compile(r"\[([0-9]{1,6}):([0-5][0-9])(?:\.([0-9]{1,3}))?\]")
OFFSET = re.compile(r"\[offset:\s*([+-]?[0-9]{1,9})\]", re.IGNORECASE)


def _absolute_path(value):
    if not isinstance(value, str) or "\0" in value:
        return None
    path = Path(value)
    if path.anchor == "/" and ".." not in path.parts:
        return path
    return None


def _directory(env, key):
    value = env.get(key, "")
    if isinstance(value, str) and value.startswith("~/"):
        home = env.get("HOME") or os.path.expanduser("~")
        value = os.path.join(home, value[2:].lstrip("/"))
    return _absolute_path(value)


def _track_path(value):
    if not isinstance(value, str) or not value.startswith("file://"):
        return None
    try:
        url = urlsplit(value)
        if url.netloc.lower() not in {"", "localhost"} or url.query or url.fragment:
            return None
        path = unquote(url.path, errors="strict")
        if not path.endswith("/"):
            return _absolute_path(path)
    except ValueError:
        return None


def _filename(value):
    if isinstance(value, str):
        name = value.strip()
        if name not in {"", ".", ".."} and "/" not in name and "\0" not in name:
            return name
    return ""


def _candidates(request, env):
    track = _track_path(request.get("url"))
    music = _directory(env, "MNTG_MUSIC_DIR")
    if track and music and track != music and track.is_relative_to(music):
        for suffix in (".lrc", ".txt"):
            candidate = track.with_suffix(suffix)
            if candidate != track:
                yield candidate

    directory = _directory(env, "MNTG_LYRICS_DIR")
    title = _filename(request.get("title"))
    artist = _filename(request.get("artist"))
    if directory and title:
        stems = (f"{artist} - {title}", title) if artist else (title,)
        for stem in stems:
            for suffix in (".lrc", ".txt"):
                candidate = directory / (stem + suffix)
                if candidate != track:
                    yield candidate


def _read(path):
    # Cada componente se abre desde su directorio padre, sin seguir enlaces.
    directory = os.open(path.anchor, DIRECTORY_FLAGS)
    try:
        for part in path.parts[1:-1]:
            child = os.open(part, DIRECTORY_FLAGS, dir_fd=directory)
            os.close(directory)
            directory = child
        mode = os.stat(path.name, dir_fd=directory, follow_symlinks=False).st_mode
        if not stat.S_ISREG(mode):
            return ""
        fd = os.open(path.name, LYRICS_FLAGS, dir_fd=directory)
        with os.fdopen(fd, "rb") as stream:
            if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
                return ""
            content = stream.read(MAX_BYTES + 1)
    finally:
        os.close(directory)
    if len(content) > MAX_BYTES or b"\0" in content:
        raise ValueError("Archivo de letras inválido")
    return content.decode("utf-8-sig")


def _lrc(content):
    lines = []
    offset = 0
    text_length = 0
    for line in content.splitlines():
        line = line.strip()
        adjustment = OFFSET.fullmatch(line)
        if adjustment:
            offset = int(adjustment[1])
            continue
        times = []
        position = 0
        while match := TIMESTAMP.match(line, position):
            minutes, seconds, fraction = match.groups()
            millis = int((fraction or "").ljust(3, "0"))
            times.append(60000 * int(minutes) + 1000 * int(seconds) + millis)
            position = match.end()
        lyric = line[position:].strip()
        text_length += len(lyric) * len(times)
        if text_length > MAX_LRC_TEXT:
            raise ValueError("Archivo LRC demasiado extenso al expandir los tiempos")
        lines.extend((time, lyric) for time in times)
    if not any(lyric for _, lyric in lines):
        return []
    lines.sort(key=lambda line: line[0])
    return [
        {"time": max(0, time + offset) / 1000, "text": lyric}
        for time, lyric in lines
    ]


def handle(request, env=None):
    if not isinstance(request, dict):
        return {"state": "error", "lines": [], "synced": False}
    env = os.environ if env is None else env
    state = "empty"
    for path in dict.fromkeys(_candidates(request, env)):
        synced = path.suffix == ".lrc"
        try:
            content = _read(path)
            lines = _lrc(content) if synced else [
                {"time": -1, "text": line.strip()}
                for line in content.splitlines() if line.strip()
            ]
        except OSError as error:
            if error.errno not in MISSING:
                state = "error"
            continue
        except ValueError:
            state = "error"
            continue
        if lines:
            return {"state": "ready", "lines": lines, "synced": synced}
    return {"state": state, "lines": [], "synced": False}
