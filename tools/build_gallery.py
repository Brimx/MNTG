#!/usr/bin/python3
"""Genera las capturas 1920×1080 y la galería HTML/PDF de MNTG en build/gallery.

La galería no se versiona en main: tools/release.py la publica en la rama
`gallery`, que tiene un solo commit y se reemplaza en cada versión.

Uso:
  python3 tools/build_gallery.py            # capturas + HTML
  python3 tools/build_gallery.py --pdf      # además intenta generar PDF con Chromium

Requiere qmltestrunner de Qt 6 y, para las capturas, las fuentes locales
incluidas en assets/fonts (si faltan, Qt usará las fuentes del sistema).
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import html
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
SHELL = ROOT / "quickshell"
GALLERY = ROOT / "build" / "gallery"
ASSETS = GALLERY / "screenshots"
PREVIEW = ROOT / "assets" / "preview.webp"
# Copias para que la rama de la galería funcione sola.
SHARED = ("fonts/Phosphor.ttf", "fonts/LICENSE-Phosphor.txt", "wallpaper/mntg-wallpaper.jpg",
          "brand/logo-sala.svg", "brand/monogram.svg")
QMLTESTRUNNER = "/usr/lib/qt6/bin/qmltestrunner"

# (archivo, título, grupo) — orden de la galería MNTG
SHOTS = [
    ('desktop', 'Barra y escritorio', 'Escritorio'),
    ('desktop-menu', 'Menú contextual', 'Escritorio'),
    ('desktop-windows', 'Ventanas abiertas', 'Escritorio'),
    ('overview', 'Vista general', 'Escritorio'),
    ('dashboard', 'Dashboard general', 'Escritorio'),
    ('activity-performance', 'Dashboard · Rendimiento', 'Escritorio'),
    ('tray', 'Bandeja del sistema', 'Escritorio'),
    ('osd-volume', 'Indicador de volumen', 'Escritorio'),
    ('osd-brightness', 'Indicador de brillo', 'Escritorio'),
    ('surface', 'Paneles simultáneos', 'Escritorio'),
    ('preview', 'Centro de control', 'Control'),
    ('wifi', 'Wi-Fi · Conexión', 'Control'),
    ('bluetooth', 'Bluetooth · Dispositivo', 'Control'),
    ('battery', 'Batería y límite de carga', 'Control'),
    ('control-screen', 'Pantalla y brillo', 'Control'),
    ('control-project', 'Proyección', 'Control'),
    ('control-sound', 'Selección de salida', 'Control'),
    ('control-session', 'Sesión', 'Control'),
    ('control-confirm', 'Confirmación de sesión', 'Control'),
    ('recording-control', 'Grabación en curso', 'Control'),
    ('launcher', 'Recientes', 'Lanzador'),
    ('launcher-az', 'Aplicaciones de la A a la Z', 'Lanzador'),
    ('launcher-search', 'Búsqueda', 'Lanzador'),
    ('launcher-menu', 'Acciones de una aplicación', 'Lanzador'),
    ('pins', 'Fijados y carpetas', 'Lanzador'),
    ('launcher-settings', 'Preferencias', 'Lanzador'),
    ('launcher-commands', 'Comandos', 'Lanzador'),
    ('launcher-walls', '> wallpaper', 'Lanzador'),
    ('launcher-theme', '> theme', 'Lanzador'),
    ('launcher-power', '> power', 'Lanzador'),
    ('launcher-monitors', '> monitors', 'Lanzador'),
    ('launcher-audio', '> audio', 'Lanzador'),
    ('activity', 'Actividad y reproducción', 'Actividad'),
    ('lyrics', 'Letras sincronizadas', 'Actividad'),
    ('equalizer', 'Ecualizador', 'Actividad'),
    ('mixer', 'Mezclador', 'Actividad'),
    ('calendar', 'Calendario', 'Actividad'),
    ('weather', 'Clima', 'Actividad'),
    ('notices', 'Centro de notificaciones', 'Actividad'),
    ('toast', 'Aviso emergente', 'Actividad'),
    ('notices-critical', 'Aviso crítico en el centro', 'Actividad'),
    ('notices-critical-toast', 'Aviso crítico emergente', 'Actividad'),
    ('gamebar', 'Gamebar y telemetría', 'Herramientas'),
    ('clipboard', 'Portapapeles', 'Herramientas'),
    ('emoji', 'Emojis', 'Herramientas'),
    ('appearance', 'Editor de apariencia', 'Herramientas'),
    ('settings-appearance', 'Apariencia', 'Personal'),
    ('settings-texture', 'Textura e intensidad', 'Personal'),
    ('settings-panels', 'Paneles', 'Personal'),
    ('settings-notifications', 'Notificaciones', 'Personal'),
    ('settings-shortcuts', 'Atajos y gestos', 'Personal'),
    ('settings-shortcut-conflict', 'Conflicto de atajos', 'Personal'),
    ('settings-captures', 'Capturas', 'Personal'),
    ('settings-apps_theme', 'Tema de aplicaciones', 'Personal'),
    ('settings-apps-theme', 'Firefox y Thunar personalizados', 'Personal'),
    ('settings-displays', 'Pantallas', 'Equipo'),
    ('settings-network', 'Red y VPN', 'Equipo'),
    ('settings-connectivity', 'Conexiones guardadas', 'Equipo'),
    ('settings-bluetooth', 'Bluetooth', 'Equipo'),
    ('settings-audio', 'Audio', 'Equipo'),
    ('settings-energy', 'Energía', 'Equipo'),
    ('settings-keyboard', 'Teclado y RGB', 'Equipo'),
    ('settings-apps', 'Aplicaciones e inicio', 'Sistema'),
    ('settings-startup', 'Inicio automático', 'Sistema'),
    ('settings-services', 'Servicios', 'Sistema'),
    ('settings-privacy', 'Privacidad', 'Sistema'),
    ('settings-diagnostics', 'Diagnóstico', 'Sistema'),
    ('settings-performance', 'Rendimiento', 'Sistema'),
    ('settings-storage', 'Almacenamiento', 'Sistema'),
    ('settings-storage-usb', 'Dispositivo USB', 'Sistema'),
    ('clip-settings', 'Historial privado', 'Detalles'),
    ('clip-delete', 'Confirmar eliminación', 'Detalles'),
    ('clip-wipe', 'Confirmar vaciado', 'Detalles'),
    ('emoji-detail', 'Vista previa de emoji', 'Detalles'),
    ('game-profile', 'Perfil de juego', 'Detalles'),
    ('settings-gestures', 'Mapa del touchpad', 'Detalles'),
]

SUITES = (
    "tst_preview.qml",
    "tst_gallery.qml",
    "tst_settings.qml",
    "tst_launcher.qml",
    "tst_displays.qml",
    "tst_connectivity.qml",
    "tst_notices.qml",
    "tst_tray.qml",
)

# Capturas que las pruebas guardan para revisión propia; no forman parte de la galería.
UNLISTED = {"clipboard-marks", "launcher-pins-keyboard", "notices-default", "rec-pill", "recording-gamebar",
            "settings-notifications-selected", "settings-shortcuts-restore"}

STYLE = """@font-face{font-family:Phosphor;src:url("assets/fonts/Phosphor.ttf") format("truetype");font-display:block}
*{box-sizing:border-box}body{margin:0;background:#0b1018;color:#f3efe6;font:15px system-ui;position:relative;min-height:100vh}
body::before{content:"";position:fixed;inset:0;z-index:-2;background:#0b1018 url("assets/wallpaper/mntg-wallpaper.jpg") center/cover no-repeat;opacity:.36}
body::after{content:"";position:fixed;inset:0;z-index:-1;background:linear-gradient(180deg,rgba(9,13,20,.58),rgba(9,13,20,.86))}
header,nav,main{max-width:1680px;margin:auto;padding:0 4vw;position:relative}
header{display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:18px;padding-top:30px}
.brand{display:flex;align-items:center;gap:18px}.mark{display:inline-flex;align-items:center;gap:12px;background:#e9e2d0;border:1px solid #c9c0ad;border-radius:8px;padding:8px 14px;box-shadow:0 3px 0 #080808;text-decoration:none}
.mark img.icon{width:54px;height:54px;display:block}.mark img.wordmark{width:132px;height:auto;display:block}
h1{margin:0;font-size:clamp(24px,3vw,40px);letter-spacing:-.04em}p,small{color:#b8c3d2}button,input{font:inherit;color:inherit;background:none;border:0;padding:0}
input{background:#202938d9;padding:13px 16px;width:min(100%,340px);border-radius:6px;border:1px solid #394254}
button{cursor:pointer}button:hover,b{color:#a9cbff}
.ph{font-family:Phosphor;font-size:18px;line-height:1;font-style:normal;display:inline-block;font-weight:400}.flip{transform:rotate(180deg)}
nav{display:flex;gap:18px;overflow:auto;position:sticky;top:0;background:rgba(11,16,24,.88);backdrop-filter:blur(10px);z-index:2;border-bottom:1px solid #273141}
nav button{padding:14px 0;border-bottom:3px solid transparent}nav button.on{color:#a9cbff;border-color:#91beff}
main{display:grid;grid-template-columns:repeat(auto-fill,minmax(min(100%,390px),1fr));gap:26px 20px;padding-top:22px;padding-bottom:42px}
article button{width:100%;text-align:left}article img{display:block;object-fit:contain;background:#080a0e;width:100%;aspect-ratio:16/9;border:1px solid #2a3444;border-radius:3px}
span{display:flex;gap:12px;align-items:center;padding:12px 0;font-weight:550}b{font:14px monospace}small{margin-left:auto;font-weight:400}
dialog{background:#10141c;color:white;border:1px solid #394254;padding:12px;width:fit-content;max-width:99vw}
dialog::backdrop{background:#030508ee}dialog img{width:auto;max-width:93vw;max-height:78vh;aspect-ratio:auto;margin:auto}
footer{display:flex;align-items:center;justify-content:space-between;gap:10px}footer button{padding:8px 12px;background:#253143;display:inline-flex;align-items:center;gap:7px}footer strong{font-size:14px}
#empty{padding:10px 4vw}
@page{size:1152px 860px;margin:0}
@media print{body{print-color-adjust:exact;-webkit-print-color-adjust:exact;background:#10141c}body::before,body::after,header,nav,dialog,#empty{display:none}main{padding:0;display:block}article{height:859px;break-inside:avoid;break-after:page;padding:24px 44px}article:last-child{break-after:auto}article button{display:flex;flex-direction:column-reverse}article img{height:732px;aspect-ratio:auto}span{width:100%;font-size:22px;padding:16px 0}b{font-size:22px}small:before{content:"MNTG   /   "}}
"""

SCRIPT = """const all=[...document.querySelectorAll('article')],dlg=document.querySelector('dialog'),q=document.querySelector('input'),tabs=[...document.querySelectorAll('nav button')],keys=dlg.querySelectorAll('button')
let list=all,at=0,section=''
const fold=s=>s.toLowerCase().normalize('NFD').replace(/[\\u0300-\\u036f]/g,'')
function filter(){list=all.filter(a=>!(a.hidden=!!((section&&section!==a.dataset.group)||!fold(a.textContent).includes(fold(q.value.trim())))));document.querySelector('#empty').hidden=!!list.length}
tabs.forEach((t,i)=>t.onclick=()=>{section=i?t.textContent:'';tabs.forEach(x=>x.classList.toggle('on',x===t));q.value='';filter();window.scrollTo(0,0)})
q.oninput=filter
function show(i){at=(i+list.length)%list.length;let a=list[at],pic=a.querySelector('img');dlg.querySelector('img').src=pic.src;dlg.querySelector('img').alt=pic.alt;dlg.querySelector('strong').textContent=a.querySelector('b').textContent+'  ·  '+pic.alt;if(!dlg.open)dlg.showModal()}
all.forEach(a=>a.querySelector('button').onclick=()=>show(list.indexOf(a)))
keys[0].onclick=()=>show(at-1);keys[1].onclick=()=>show(at+1);keys[2].onclick=()=>dlg.close()
dlg.onkeydown=e=>{if(e.key==='ArrowRight')show(at+1);if(e.key==='ArrowLeft')show(at-1)}
"""

GROUPS = ["Todas", "Escritorio", "Control", "Lanzador", "Actividad", "Herramientas", "Personal", "Equipo", "Sistema", "Detalles"]


def run_suite(out, suite):
    folder = out / Path(suite).stem
    folder.mkdir()
    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": str(folder),
        "XDG_RUNTIME_DIR": str(folder),
        "XDG_CACHE_HOME": str(folder / ".cache"),
        "LANG": "C.UTF-8",
        "QT_QPA_PLATFORM": "offscreen",
        "QT_SCALE_FACTOR": "1",
        "QT_QUICK_BACKEND": "software",
    }
    result = subprocess.run([QMLTESTRUNNER, "-input", str(SHELL / suite)], cwd=folder, env=env,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=150)
    text = result.stdout.decode(errors="replace")
    if result.returncode or "FAIL!" in text:
        tail = "\n".join(text.splitlines()[-18:])
        raise SystemExit(f"Falló {suite}:\n{tail}")
    return folder


def run_suites(out):
    # Cada suite en su carpeta; se reúnen en orden para que el resultado no dependa de cuál acabe antes.
    with ThreadPoolExecutor(max_workers=4) as pool:
        for folder in list(pool.map(lambda suite: run_suite(out, suite), SUITES)):
            for image in folder.glob("*.png"):
                image.replace(out / image.name)


def render_html():
    articles = []
    for index, (name, title, group) in enumerate(SHOTS, 1):
        articles.append(
            f'<article data-group="{html.escape(group)}" data-name="{name}"><button>'
            f'<img loading="lazy" alt="{html.escape(title)}" src="screenshots/{name}.webp">'
            f'<span><b>{index:02d}</b>{html.escape(title)}<small>{html.escape(group)}</small></span>'
            f'</button></article>'
        )
    nav = "".join('<button class="on">%s</button>' % g if i == 0 else '<button>%s</button>' % g for i, g in enumerate(GROUPS))
    document = (
        '<!doctype html><html lang="es"><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1">'
        '<title>MNTG · Galería</title>'
        '<link rel="icon" type="image/svg+xml" href="assets/brand/logo-sala.svg">'
        f'<style>{STYLE}</style>'
        '<header><div class="brand"><span class="mark"><img class="icon" src="assets/brand/logo-sala.svg" alt=""><img class="wordmark" src="assets/brand/monogram.svg" alt="MNTG"></span>'
        '<div><h1>MNTG · Galería</h1>'
        f'<p>{len(SHOTS)} vistas simuladas · 1920 × 1080 · 100 % · Selecciona una para ampliarla. Usa ← y → para recorrerlas.</p></div></div>'
        '<input type="search" placeholder="Buscar vista o número" aria-label="Buscar vista"></header>'
        f'<nav>{nav}</nav><main>{"".join(articles)}</main>'
        '<p id="empty" hidden>No hay vistas con ese filtro.</p>'
        '<dialog><img alt=""><footer>'
        '<button aria-label="Anterior"><i class="ph" aria-hidden="true">&#xe058;</i></button>'
        '<strong></strong>'
        '<button aria-label="Siguiente"><i class="ph flip" aria-hidden="true">&#xe058;</i></button>'
        '<button aria-label="Cerrar"><i class="ph" aria-hidden="true">&#xe4f6;</i>Cerrar</button>'
        '</footer></dialog>'
        f'<script>{SCRIPT}</script></html>'
    )
    GALLERY.mkdir(parents=True, exist_ok=True)
    (GALLERY / "index.html").write_text(document, encoding="utf-8")
    for relative in SHARED:
        target = GALLERY / "assets" / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / "assets" / relative, target)
    version = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
    lines = [f"# MNTG {version} · Gallery", "",
             f"{len(SHOTS)} simulated 1920×1080 views. This branch holds a single commit that is replaced on every",
             "release; the code lives in [`main`](https://github.com/Brimx/MNTG). Download it and open",
             "`index.html` for the interactive version, or get the",
             "[PDF](https://github.com/Brimx/MNTG/releases/latest/download/MNTG-galeria.pdf).", ""]
    for group in GROUPS[1:]:
        lines += [f"## {group}", ""]
        lines += [f"- [{title}](screenshots/{name}.webp)" for name, title, section in SHOTS if section == group] + [""]
    (GALLERY / "README.md").write_text("\n".join(lines), encoding="utf-8")


def find_chromium():
    candidates = [
        "/usr/bin/chromium", "/usr/bin/chromium-browser", "/usr/bin/google-chrome",
        "/usr/bin/google-chrome-stable",
    ]
    cache = Path.home() / ".cache" / "ms-playwright"
    if cache.is_dir():
        candidates += sorted(str(p) for p in cache.glob("chromium_headless_shell-*/chrome-headless-shell-linux64/chrome-headless-shell"))
        candidates += sorted(str(p) for p in cache.glob("chromium-*/chrome-linux*/chrome"))
    return next((c for c in candidates if Path(c).is_file() and os.access(c, os.X_OK)), None)


def render_pdf():
    browser = find_chromium()
    if not browser:
        print("Chromium no disponible; se omite el PDF.", file=sys.stderr)
        return None
    from PIL import Image
    target = GALLERY / "MNTG-galeria.pdf"
    tag = f".print-{os.getpid()}"
    folder = GALLERY / tag
    print_html = GALLERY / f".print-{os.getpid()}.html"
    document = (GALLERY / "index.html").read_text(encoding="utf-8")
    try:
        folder.mkdir(parents=True, exist_ok=True)
        # Chromium incrusta JPEG tal cual; WebP lo convertiría a un formato sin pérdida.
        for name, _, _ in SHOTS:
            with Image.open(ASSETS / (name + ".webp")) as image:
                image.convert("RGB").save(folder / (name + ".jpg"), quality=90, optimize=True, subsampling=1)
            document = document.replace(f'src="screenshots/{name}.webp"', f'src="{tag}/{name}.jpg"')
        print_html.write_text(document, encoding="utf-8")
        command = [browser, "--headless", "--no-sandbox", "--disable-gpu",
                   "--no-pdf-header-footer", "--virtual-time-budget=5000",
                   f"--print-to-pdf={target}", print_html.as_uri()]
        result = subprocess.run(command, capture_output=True, text=True, timeout=120)
        if result.returncode or not target.is_file():
            print(result.stderr[-800:], file=sys.stderr)
            raise SystemExit("No se pudo generar el PDF")
    finally:
        print_html.unlink(missing_ok=True)
        shutil.rmtree(folder, ignore_errors=True)
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pdf", action="store_true", help="Generar también build/gallery/MNTG-galeria.pdf")
    parser.add_argument("--html-only", action="store_true", help="Solo regenerar el HTML (no las capturas)")
    args = parser.parse_args()
    if args.html_only:
        render_html()
        print(f"Galería HTML: {GALLERY / 'index.html'}")
        if args.pdf:
            target = render_pdf()
            if target:
                print(f"Galería PDF: {target}")
        return 0
    if not Path(QMLTESTRUNNER).is_file():
        raise SystemExit(f"Falta qmltestrunner: {QMLTESTRUNNER}")
    expected = {name for name, _, _ in SHOTS}
    with tempfile.TemporaryDirectory(prefix="mntg-gallery-") as tmp:
        out = Path(tmp)
        print(f"Renderizando {len(SHOTS)} vistas en {tmp}…", flush=True)
        run_suites(out)
        produced = {p.stem for p in out.glob("*.png")}
        missing = sorted(expected - produced)
        extra = sorted(produced - expected - UNLISTED)
        if missing or extra:
            raise SystemExit(f"Capturas incompletas. Faltan: {missing}. Sobran: {extra}")
        from PIL import Image
        for shot in SHOTS:
            path = out / (shot[0] + ".png")
            with Image.open(path) as image:
                if image.size != (1920, 1080):
                    raise SystemExit(f"{path.name}: se esperaba 1920x1080, hay {image.size}")
        ASSETS.mkdir(parents=True, exist_ok=True)
        for old in ASSETS.glob("*.webp"):
            old.unlink()

        def convert(shot):
            with Image.open(out / (shot[0] + ".png")) as image:
                image.convert("RGB").save(ASSETS / (shot[0] + ".webp"), quality=86, method=6)

        with ThreadPoolExecutor() as pool:
            list(pool.map(convert, SHOTS))
        shutil.copyfile(ASSETS / "preview.webp", PREVIEW)
    render_html()
    print(f"Galería HTML: {GALLERY / 'index.html'}")
    if args.pdf:
        target = render_pdf()
        if target:
            print(f"Galería PDF: {target}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
