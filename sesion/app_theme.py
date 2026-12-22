"""Perfiles privados de Firefox y Thunar con la paleta MNTG.

No escribe configuración global de GTK/Qt, GSettings, MIME ni perfiles
compartidos: genera recursos bajo XDG_CONFIG_HOME/mntg/apps y los aplica solo
al proceso lanzado desde MNTG.
"""
import argparse
import json
import os
import shutil
import sys
import tempfile
from pathlib import Path
from xml.sax.saxutils import escape as xml_escape

import appearance

VERSION = 1
APPS = ("firefox", "thunar")
INK = "0b0c0e"
PAPER = "f2ede4"
STOCK = "e9e2d0"
STAMP = "b33625"
LINE = "343840"
ALERT = "ff766b"
HOVER = "1e2026"
THUNAR_FILES = ("accels.scm", "thunar-volman.xml", "uca.xml")


def config_home(env=None):
    env = os.environ if env is None else env
    value = env.get("XDG_CONFIG_HOME")
    if value:
        return Path(value)
    home = env.get("HOME")
    return (Path(home) if home else Path.home()) / ".config"


def apps_root(env=None):
    return config_home(env) / "mntg" / "apps"


def settings_path(env=None):
    return config_home(env) / "mntg" / "app-theme.json"


def _theme(env=None):
    try:
        manifest = appearance.load_manifest(env)
        if manifest is not None:
            return appearance.validate_theme(manifest["theme"])
    except (ValueError, OSError):
        pass
    return appearance.derive_theme()


def palette(env=None):
    theme = _theme(env)
    return {
        "ink": "#" + INK,
        "paper": "#" + PAPER,
        "stock": "#" + STOCK,
        "stamp": "#" + STAMP,
        "line": "#" + LINE,
        "alert": "#" + ALERT,
        "hover": "#" + HOVER,
        "surface": "#" + theme["surfaceContainer"],
        "accent": "#" + theme["primary"],
        "accent_fg": "#" + theme["onPrimary"],
        "text": "#" + PAPER,
        "muted": "#" + theme["onSurfaceVariant"],
        "secondary": "#" + theme["secondary"],
        "outline": "#" + theme["outline"],
    }


def validate_settings(data):
    if not isinstance(data, dict) or data.get("version") != VERSION:
        raise ValueError("Preferencias de aplicaciones inválidas")
    apps = data.get("apps")
    if not isinstance(apps, dict) or set(apps) - set(APPS):
        raise ValueError("Aplicaciones inválidas")
    clean = {}
    for app in APPS:
        value = apps.get(app, False)
        if type(value) is not bool:
            raise ValueError("Estado de aplicación inválido")
        clean[app] = value
    return {"version": VERSION, "apps": clean}


def load_settings(env=None):
    path = settings_path(env)
    try:
        return validate_settings(json.loads(path.read_text(encoding="utf-8")))
    except FileNotFoundError:
        return {"version": VERSION, "apps": {app: False for app in APPS}}
    except (OSError, ValueError) as error:
        raise ValueError(f"Preferencias de aplicaciones inválidas: {error}") from error


def _write(path, text, mode=0o600):
    path = Path(path)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    temporary = Path(name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as output:
            os.fchmod(output.fileno(), mode)
            output.write(text)
        temporary.replace(path)
    except BaseException:
        temporary.unlink(missing_ok=True)
        raise


def save_settings(data, env=None):
    clean = validate_settings(data)
    _write(settings_path(env),
           json.dumps(clean, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
    return clean


def gtk_css(colors, version=3):
    font = "Stack Sans Text 10"
    return f"""/* Generado por MNTG · GTK{version}. No editar a mano. */
@define-color theme_bg_color {colors['ink']};
@define-color theme_fg_color {colors['text']};
@define-color theme_base_color {colors['surface']};
@define-color theme_text_color {colors['text']};
@define-color theme_selected_bg_color {colors['accent']};
@define-color theme_selected_fg_color {colors['accent_fg']};
@define-color borders {colors['line']};
@define-color accent_color {colors['accent']};
@define-color accent_bg_color {colors['accent']};
@define-color accent_fg_color {colors['accent_fg']};
@define-color headerbar_bg_color {colors['ink']};
@define-color sidebar_bg_color {colors['ink']};
@define-color card_bg_color {colors['surface']};
@define-color warning_color {colors['stamp']};
@define-color error_color {colors['alert']};

window, .background {{ background-color: {colors['ink']}; color: {colors['text']}; font-family: "{font}"; }}
headerbar, .titlebar {{ background-image: none; background-color: {colors['ink']}; color: {colors['text']}; border-bottom: 1px solid {colors['line']}; box-shadow: none; }}
button {{ background-image: none; background-color: {colors['surface']}; color: {colors['text']}; border: 1px solid {colors['line']}; border-radius: 3px; box-shadow: none; }}
button:hover {{ background-color: {colors['hover']}; border-color: {colors['outline']}; }}
button:checked, button:active, button:focus {{ background-color: {colors['accent']}; color: {colors['accent_fg']}; border-color: {colors['accent']}; }}
entry, textview, treeview, list, .view {{ background-color: {colors['surface']}; color: {colors['text']}; border-color: {colors['line']}; }}
entry:focus {{ border-color: {colors['accent']}; }}
treeview:selected, list row:selected, row:selected {{ background-color: {colors['accent']}; color: {colors['accent_fg']}; }}
.sidebar, placessidebar, stacksidebar {{ background-color: {colors['ink']}; color: {colors['text']}; }}
.sidebar row:selected, placessidebar row:selected {{ background-color: {colors['surface']}; color: {colors['text']}; box-shadow: inset 2px 0 {colors['accent']}; }}
popover, menu, menuitem, tooltip {{ background-color: {colors['surface']}; color: {colors['text']}; border: 1px solid {colors['line']}; }}
scrollbar slider {{ background-color: {colors['line']}; border-radius: 999px; min-width: 4px; min-height: 4px; }}
searchentry, searchbar {{ background-color: {colors['surface']}; color: {colors['text']}; }}
"""


def gtk_settings():
    return """[Settings]
gtk-application-prefer-dark-theme=1
gtk-theme-name=Adwaita
gtk-font-name=Stack Sans Text 10
gtk-decoration-layout=menu:minimize,maximize,close
"""


def firefox_chrome_css(colors):
    return f"""/* Generado por MNTG · userChrome.css privado. No editar a mano. */
:root {{
  --mntg-ink: {colors['ink']};
  --mntg-surface: {colors['surface']};
  --mntg-text: {colors['text']};
  --mntg-muted: {colors['muted']};
  --mntg-accent: {colors['accent']};
  --mntg-line: {colors['line']};
  --mntg-hover: {colors['hover']};
}}
#main-window, #navigator-toolbox, #TabsToolbar, #nav-bar, #PersonalToolbar,
#sidebar-box, #sidebar-header, #browser, panel, menupopup {{
  background-color: var(--mntg-surface) !important;
  color: var(--mntg-text) !important;
}}
#nav-bar {{ border-bottom: 1px solid var(--mntg-line) !important; box-shadow: none !important; }}
.tabbrowser-tab .tab-background {{ background: transparent !important; }}
.tabbrowser-tab[selected] .tab-background {{
  background-color: var(--mntg-ink) !important;
  border-bottom: 2px solid var(--mntg-accent) !important;
}}
.tabbrowser-tab .tab-label {{ color: var(--mntg-muted) !important; }}
.tabbrowser-tab[selected] .tab-label {{ color: var(--mntg-text) !important; }}
#urlbar-background {{
  background-color: var(--mntg-ink) !important;
  border: 1px solid var(--mntg-line) !important;
  border-radius: 3px !important;
  box-shadow: none !important;
}}
#urlbar:focus-within #urlbar-background {{ border-color: var(--mntg-accent) !important; }}
toolbarbutton:hover, .subviewbutton:hover, menuitem:hover {{
  background-color: var(--mntg-hover) !important;
}}
"""


def firefox_content_css(colors):
    return f"""/* Generado por MNTG · userContent.css privado para páginas internas. */
@-moz-document url-prefix("about:"), url("about:blank") {{
  :root {{
    color-scheme: dark !important;
    --mntg-ink: {colors['ink']};
    --mntg-surface: {colors['surface']};
    --mntg-text: {colors['text']};
    --mntg-muted: {colors['muted']};
    --mntg-accent: {colors['accent']};
    --mntg-line: {colors['line']};
  }}
  html, body {{ background-color: var(--mntg-ink) !important; color: var(--mntg-text) !important; }}
  a {{ color: var(--mntg-accent) !important; }}
  hr, border {{ border-color: var(--mntg-line) !important; }}
}}
"""


def firefox_user_js():
    return """// Generado por MNTG: solo preferencias de tema del perfil privado.
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
user_pref("browser.theme.content-theme", 0);
user_pref("browser.theme.toolbar-theme", 0);
user_pref("ui.systemUsesDarkTheme", 1);
"""


def fontconfig_xml(env=None):
    env = os.environ if env is None else env
    fonts = Path(env.get("MNTG_FONTS") or (Path(__file__).resolve().parent.parent / "assets" / "fonts"))
    cache = apps_root(env) / "fonts" / "cache"
    directory = ""
    if fonts.is_dir():
        directory = f"  <dir>{xml_escape(str(fonts.resolve()))}</dir>\n"
    return f"""<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
  <include ignore_missing="yes">/etc/fonts/fonts.conf</include>
{directory}  <cachedir>{xml_escape(str(cache))}</cachedir>
</fontconfig>
"""


def _paths(env, app):
    base = apps_root(env) / app
    if app == "firefox":
        profile = base / "profile"
        return {
            "base": base,
            "profile": profile,
            "files": [
                profile / "user.js",
                profile / "chrome" / "userChrome.css",
                profile / "chrome" / "userContent.css",
            ],
        }
    overlay = base / "config"
    return {
        "base": base,
        "overlay": overlay,
        "files": [
            overlay / "gtk-3.0" / "gtk.css",
            overlay / "gtk-3.0" / "settings.ini",
            overlay / "gtk-4.0" / "gtk.css",
            overlay / "gtk-4.0" / "settings.ini",
        ],
    }


def _seed_thunar(env, overlay):
    shared = config_home(env)
    folder = shared / "Thunar"
    target = overlay / "Thunar"
    if folder.is_dir():
        target.mkdir(mode=0o700, parents=True, exist_ok=True)
        for name in THUNAR_FILES:
            source = folder / name
            destination = target / name
            if source.is_file() and not source.is_symlink() and not destination.exists():
                shutil.copy2(source, destination)
    for relative in ("gtk-3.0/bookmarks", "user-dirs.dirs"):
        source = shared / relative
        destination = overlay / relative
        if source.is_file() and not source.is_symlink() and not destination.exists():
            destination.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            shutil.copy2(source, destination)


def prepare(env=None, app=None):
    env = os.environ if env is None else env
    if app is not None and app not in APPS:
        raise ValueError("Aplicación desconocida")
    targets = APPS if app is None else (app,)
    colors = palette(env)
    for item in targets:
        paths = _paths(env, item)
        paths["base"].mkdir(mode=0o700, parents=True, exist_ok=True)
        if item == "firefox":
            profile = paths["profile"]
            profile.mkdir(mode=0o700, parents=True, exist_ok=True)
            (profile / "chrome").mkdir(mode=0o700, parents=True, exist_ok=True)
            _write(profile / "chrome" / "userChrome.css", firefox_chrome_css(colors))
            _write(profile / "chrome" / "userContent.css", firefox_content_css(colors))
            _write(profile / "user.js", firefox_user_js())
        else:
            overlay = paths["overlay"]
            overlay.mkdir(mode=0o700, parents=True, exist_ok=True)
            for version in (3, 4):
                folder = overlay / f"gtk-{version}.0"
                folder.mkdir(mode=0o700, parents=True, exist_ok=True)
                _write(folder / "gtk.css", gtk_css(colors, version))
                _write(folder / "settings.ini", gtk_settings())
            _seed_thunar(env, overlay)
            fonts = apps_root(env) / "fonts" / "fonts.conf"
            _write(fonts, fontconfig_xml(env))
    return status(env)


def _executable(app, env):
    override = env.get("MNTG_FIREFOX" if app == "firefox" else "MNTG_THUNAR")
    if override:
        return override if Path(override).is_file() else None
    default = "/usr/bin/firefox" if app == "firefox" else "/usr/bin/thunar"
    if Path(default).is_file():
        return default
    return shutil.which(app, path=env.get("PATH"))


def _command(env, app):
    executable = _executable(app, env) or ("/usr/bin/firefox" if app == "firefox" else "/usr/bin/thunar")
    if app == "firefox":
        return [executable, "--new-instance", "--profile", str(_paths(env, "firefox")["profile"])]
    return [executable]


def status(env=None):
    env = os.environ if env is None else env
    settings = load_settings(env)
    colors = palette(env)
    apps = {}
    for app in APPS:
        paths = _paths(env, app)
        prepared = all(path.is_file() for path in paths["files"])
        root = paths.get("profile") or paths.get("overlay")
        apps[app] = {
            "label": "Firefox" if app == "firefox" else "Thunar",
            "available": _executable(app, env) is not None,
            "enabled": settings["apps"][app],
            "prepared": prepared,
            "path": str(root),
            "files": [str(path.relative_to(paths["base"])) for path in paths["files"]],
            "command": _command(env, app),
        }
    return {"version": VERSION, "palette": colors, "apps": apps}


def detect_app(entry):
    if not isinstance(entry, dict):
        return None
    argv = entry.get("exec_argv") or []
    executable = Path(str(argv[0])).name.lower() if argv else ""
    identifier = str(entry.get("id") or "").lower()
    if executable in ("firefox", "firefox-esr") or "firefox" in identifier.split(".") or \
            "firefox" in identifier.split("-"):
        return "firefox"
    if executable == "thunar" or "thunar" in identifier.split(".") or "thunar" in identifier.split("-"):
        return "thunar"
    return None


def launch_override(entry, env=None):
    env = os.environ if env is None else env
    app = detect_app(entry)
    if app is None:
        return None
    settings = load_settings(env)
    if not settings["apps"][app]:
        return None
    prepare(env, app)
    argv = list(entry.get("exec_argv") or [])
    if not argv:
        return None
    if app == "firefox":
        profile = _paths(env, "firefox")["profile"]
        return {"app": app, "argv": [argv[0], "--new-instance", "--profile", str(profile), *argv[1:]], "env": {}}
    overlay = _paths(env, "thunar")["overlay"]
    extra = {"XDG_CONFIG_HOME": str(overlay)}
    fonts = apps_root(env) / "fonts" / "fonts.conf"
    if fonts.is_file():
        extra["FONTCONFIG_FILE"] = str(fonts)
    return {"app": app, "argv": argv, "env": extra}


def handle(request, env=None):
    env = os.environ if env is None else env
    action = request.get("action")
    if action == "status":
        return status(env)
    if action == "prepare":
        app = request.get("app")
        if app is not None and app not in APPS:
            raise ValueError("Aplicación desconocida")
        return prepare(env, app)
    if action == "set":
        app = request.get("app")
        enabled = request.get("enabled")
        if app not in APPS or type(enabled) is not bool:
            raise ValueError("Solicitud de aplicación inválida")
        settings = load_settings(env)
        settings["apps"][app] = enabled
        save_settings(settings, env)
        if enabled:
            prepare(env, app)
        return status(env)
    if action == "reset":
        app = request.get("app")
        if app is not None and app not in APPS:
            raise ValueError("Aplicación desconocida")
        settings = load_settings(env)
        targets = APPS if app is None else (app,)
        for item in targets:
            settings["apps"][item] = False
            base = apps_root(env) / item
            if base.exists():
                shutil.rmtree(base)
        save_settings(settings, env)
        return status(env)
    raise ValueError("Operación de aplicaciones inválida")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("status")
    prepare_cmd = sub.add_parser("prepare")
    prepare_cmd.add_argument("--app", choices=APPS)
    set_cmd = sub.add_parser("set")
    set_cmd.add_argument("app", choices=APPS)
    set_cmd.add_argument("enabled", choices=("on", "off"))
    reset_cmd = sub.add_parser("reset")
    reset_cmd.add_argument("--app", choices=APPS)
    args = parser.parse_args(argv)
    try:
        if args.action == "status":
            result = status()
        elif args.action == "prepare":
            result = prepare(app=args.app)
        elif args.action == "set":
            result = handle({"action": "set", "app": args.app, "enabled": args.enabled == "on"})
        else:
            result = handle({"action": "reset", "app": args.app})
        print(json.dumps(result, ensure_ascii=False))
        return 0
    except (OSError, ValueError) as error:
        print(f"Aplicaciones: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
