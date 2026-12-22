#!/usr/bin/python3
"""Genera el logo de Malorian tintado con el color de enfoque actual de MNTG."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

BASE = Path(__file__).resolve().parent
FALLBACK = "6ba3ff"


def focus_color(env=None):
    env = os.environ if env is None else env
    override = (env.get("MNTG_FOCUS_COLOR") or "").strip().lstrip("#").lower()
    if len(override) == 6 and all(c in "0123456789abcdef" for c in override):
        return override
    config = Path(env.get("XDG_CONFIG_HOME") or Path(env.get("HOME", "~")).expanduser() / ".config")
    try:
        state = json.loads((config / "mntg" / "state" / "appearance.json").read_text(encoding="utf-8"))
        color = str(state["tokens"]["focus"]).strip().lstrip("#").lower()
        if len(color) == 6 and all(c in "0123456789abcdef" for c in color):
            return color
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return FALLBACK


def main():
    color = focus_color()
    cache = Path(os.environ.get("XDG_CACHE_HOME") or Path(os.environ.get("HOME", "~")).expanduser() / ".cache")
    folder = cache / "mntg"
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    target = folder / f"malorian-{color}.png"
    logo_dir = Path(os.environ.get("MNTG_MALORIAN_DIR") or (BASE.parent / "local" / "malorian"))
    mask = logo_dir / "malorian-mask.png"
    if not target.is_file() and mask.is_file():
        magick = shutil.which("magick") or "/usr/bin/magick"
        subprocess.run([magick, str(mask), "-fill", "#" + color,
                        "-colorize", "100%", str(target)], check=True, timeout=5)
    if target.is_file():
        print(target)
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
