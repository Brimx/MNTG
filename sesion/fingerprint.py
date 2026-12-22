#!/usr/bin/python3
"""Huella local de ajustes compartidos. No almacena contenido ni credenciales."""
from hashlib import sha256
from pathlib import Path
from subprocess import check_output

HOME = Path.home()


def digest(data):
    return sha256(data).hexdigest()


def snapshot():
    config = HOME / ".config"
    result = {}
    for name in ("hypr", "hyprmoncfg", "caelestia/hypr-vars.lua", "caelestia/hypr-user.lua",
                 "caelestia/shell.json", "caelestia/monitors", "quickshell/overview",
                 "systemd/user", "fish/config.fish",
                 "gtk-3.0/gtk.css", "gtk-4.0/gtk.css", "gtk-3.0/settings.ini",
                 "gtk-4.0/settings.ini", "fontconfig", "qtengine", "qt5ct/qt5ct.conf",
                 "qt6ct/qt6ct.conf", "mimeapps.list", "xdg-desktop-portal",
                 "fish/conf.d", "foot", "/etc/keyd/default.conf",
                 "../.local/bin/audio-inhibit.py", "../.local/bin/monitor-watch.py",
                 "../.local/bin/trackpad-gestures.py", "../.local/bin/taps-center.py",
                 "../.local/bin/trackpad-edges.py",
                 "../.local/share/applications/mimeapps.list", "../.local/share/fonts"):
        root = config / name
        paths = sorted(root.rglob("*")) if root.is_dir() else [root]
        for path in paths:
            if path.is_file():
                result[str(path)] = digest(path.read_bytes())
    for key in ("font-name", "monospace-font-name", "gtk-theme", "icon-theme", "cursor-theme"):
        result[key] = digest(check_output(["gsettings", "get", "org.gnome.desktop.interface", key]))
    for family in ("sans-serif", "serif", "monospace"):
        result[family] = digest(check_output(["fc-match", "-f", "%{file}:%{index}", family]))
    return result


if __name__ == "__main__":
    for name, value in sorted(snapshot().items()):
        print(value, name)
