<p align="center">
  <img src="assets/brand/logo-sala.svg" width="64" height="64" alt="Logo MNTG">
  &nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/monogram_white.svg">
    <img src="assets/brand/monogram.svg" height="64" alt="MNTG">
  </picture>
</p>

<h1 align="center">MNTG</h1>

<p align="center"><strong>Shell de escritorio en papel y tinta para Hyprland</strong><br>
QML sobre Quickshell + supervisor en Python y daemon en Rust · versión 0.3.1</p>

<p align="center"><a href="README.md">English</a></p>

![Vista previa de MNTG sobre el fondo de la galería](assets/preview.webp)

MNTG es una shell completa y autocontenida para Hyprland. Incluye barra,
superficies acopladas, paneles, lanzador, centro de control, notificaciones,
apariencia dinámica desde el fondo, portapapeles, emojis, clima, calendario,
audio, pantallas, energía, bloqueo y una terminal con perfil propio. Instala su
configuración en `~/.config/mntg` y su entrada SDDM sin modificar otras sesiones
del usuario, `~/.config/hypr` ni `hyprland.desktop`.

## Funciones

### Escritorio y superficies

- **Surface Engine:** barra, panel fijo lateral, selector inferior y OSD se
  resuelven como una sola silueta por monitor. Contacto y hombros de hasta 12 px,
  sombra dura de 3 px, reserva de 32 px, sensor superior de 2 px con barra
  oculta y máscara de entrada conservadora por bandas.
- **Barra:** espacios 1–5 siempre disponibles más espacios activos, reloj
  central que abre Actividad, estado de red, Bluetooth, volumen, batería,
  bloqueo, No molestar y grabación REC con el tiempo transcurrido. Modo unificado o en islas y
  auto-ocultado configurable (`4/6/10/16 px`).
- **Vista general:** cuadrícula por monitor con navegación por teclado y
  arrastre entre espacios, miniaturas diferidas y pestaña de Rendimiento
  (CPU, RAM, GPU, red, batería y temperatura).
- **Escritorio:** menú contextual por monitor, lanzamiento de terminal y
  carpeta, reglas de decoración/blur/esquinas/sombra, cuatro espacios especiales
  y fondo con paleta derivada (Tinta, Grabado, Fijo, Vívido y Monocromo).
- **Superficies de cristal:** paneles translúcidos con blur en Quickshell y
  `foot`, textura Seigaiha con degradado, OSD dual de volumen y brillo en el
  borde izquierdo y persistencia del shell en `~/.config/mntg/shell.json`.
- **Dashboard general:** reloj y fecha en columna, tiempo activo, vinilo con
  portada, módulo DIMM de RAM, batería tipo AA con tiempo restante y consumo
  en watts.
- **Rendimiento:** texturas PNG compartidas con carga diferida, selector de
  fondos bajo demanda, paneles que se crean al abrirse, paleta ANSI dinámica en
  `foot` y daemon Rust (`bin/mntg-daemon`) por eventos para grabación, gestos,
  energía, monitor y audio.
- **Bloqueo y energía:** `hypridle`/`hyprlock` con confirmación PAM,
  180 s de bloqueo, 210 s de salida y 300 s de suspensión; vigilia manual de
  30 min/1 h/hasta desactivar e inhibición con audio activo.
- **Grabación:** activa por defecto en `~/Vídeos/Recordings` (o `MNTG_RECORD_DIR`).
  `Ctrl+Alt+R` graba el monitor sin audio, `Super+Alt+R` incluye audio de salida y
  `Super+Shift+Alt+R` selecciona una región con `slurp`. Muestra REC y el tiempo
  transcurrido en la barra, el indicador flotante (con la barra oculta), Control
  y Gamebar; al terminar avisa con la ruta del vídeo y detiene la captura al
  bloquear o salir.
- **Capturas:** `F12` captura el monitor enfocado; `Super+Shift+S` congela la
  pantalla y captura una ventana con un clic o una región arrastrando. Ninguno
  de los dos muestra una interfaz intermedia: es una decisión de diseño. El
  aviso muestra la ruta, al pulsarlo abre la imagen y permite editarla con
  `swappy`.

### Paneles y aplicaciones

- **Control:** Wi-Fi, Bluetooth, batería y límite de carga, brillo, volumen,
  micrófono, proyección, Gamebar, No molestar, vigilia, grabación y sesión
  (bloquear, suspender, cerrar sesión, reiniciar y apagar con un solo clic; `Ctrl+Alt+Supr` abre el menú de sesión).
- **Lanzador:** búsqueda difusa de aplicaciones, recientes, A–Z, acciones por
  aplicación, fijados y carpetas, preferencias y cinco comandos internos:
  `> wallpaper`, `> theme`, `> power`, `> monitors` y `> audio`.
- **Ajustes (18 páginas):** Apariencia, Paneles, Notificaciones, Atajos y
  gestos, Capturas, Aplicaciones (perfiles privados de Firefox/Thunar), Pantallas, Red y
  VPN, Bluetooth, Audio, Energía, Teclado y RGB, Apps e inicio, Servicios,
  Privacidad, Diagnóstico, Rendimiento y Almacenamiento.
- **Actividad y música:** reproductor MPRIS con transporte, letras LRC/TXT
  o en línea (LRCLIB y NetEase, se puede desactivar),
  ecualizador de 5 bandas, mezclador por aplicación, medidor de picos, balance,
  mono y selector de salidas/entradas.
- **Herramientas:** portapapeles privado con historial y vista previa, selector
  de emojis y símbolos Nerd, editor de apariencia con previsualización y
  reversión, Gamebar con perfiles MangoHud y telemetría FPS, favoritos de
  fondos y WallpaperArt.
- **Conectividad y dispositivos:** red Wi-Fi/Ethernet/VPN con perfiles
  guardados y edición, Bluetooth con emparejamiento/confianza/bloqueo/alias,
  pantallas con arrastre, escala nítida, giro, duplicado, perfiles y prueba
  reversible de 30 s, almacenamiento y expulsión UDisks.
- **Clima y calendario:** pronóstico Open-Meteo por localidad manual (24 h y
  7 días, caché y modo sin conexión), calendario local con navegación completa.
- **Notificaciones:** servidor de notificaciones, agrupación por aplicación,
  historial en memoria, No molestar con excepciones por app y bandeja del sistema
  plegable. Pulsar el cuerpo de un aviso ejecuta su acción principal y debajo
  caben hasta tres botones. Los críticos atraviesan No molestar y no se cierran
  solos.

### Terminal y CLI

- **`Super+T`** abre `Terminal/mntg-foot`: Foot con `Terminal/foot.ini`
  (cristal tinta `alpha=0.78` con blur, JetBrains Mono Nerd Font 12, cursor
  acento fino, 10 000 líneas), Fish con `Terminal/inicio.fish`, Starship y
  Fastfetch con `Terminal/fastfetch.jsonc`.
- **Starship:** se usa `~/.config/starship.toml` si existe; si no,
  `Terminal/starship.toml` (directorio, rama Git, estado Git y carácter).
- **Fastfetch:** cabecera MNTG, tres secciones (Sistema, Equipo, Sesión), CPU/GPU,
  pantalla interna, RAM, disco y batería con barras, y tira de paleta ANSI; logo
  sixel opcional de Malorian a la izquierda (`position: left`, ancho 16; se
  oculta en terminales de menos de 68 columnas), a color desde el webp original
  con transparencia o tintado con el color de foco actual.
- **`mntg_btop`:** btop con `Terminal/btop.conf` y `Terminal/themes/MNTG.theme`.
- **CLI `mntg`:**

| Comando | Qué hace |
| --- | --- |
| `mntg version` | Muestra la versión (`0.3.1`). |
| `mntg doctor` | Comprueba dependencias, rutas y valida Lua con Hyprland. |
| `mntg shell [restart]` / `mntg shell -r` | Reinicia la shell en ejecución recargando todo el QML (también `Super+Ctrl+R`). |
| `mntg session` | Arranca la sesión MNTG desde una TTY. |
| `mntg install [--sddm] [--install-deps]` | Instala la versión actual en `~/.local/share/mntg`, crea `~/.local/bin/mntg` y opcionalmente la entrada SDDM. |
| `mntg update --source RUTA` | Instala una versión nueva, respalda `~/.config/mntg` y conserva la anterior. |
| `mntg rollback [--restore-config]` | Vuelve a la versión anterior; opcionalmente restaura el último respaldo de configuración. |
| `mntg uninstall [--purge]` | Retira código, comando y entrada SDDM; conserva la configuración salvo `--purge`. |

### Adaptadores opcionales

- **Comunes:** UPower/sysfs, PipeWire/WirePlumber, NetworkManager, BlueZ y Power
  Profiles Daemon.
- **Opcionales por capacidad:** límite de carga ASUS (`asusctl`), lectura
  PPD/ASUS/EPP/turbo/LAVD, RGB (`vrgb`) y gestos del touchpad físico ASCP1200. Se desactivan con
  `MNTG_DISABLE_ADAPTERS=charge,rgb,power,gestures`.

## Vistas y galería

La galería reúne **76 vistas simuladas a 1920×1080 y escala 1** generadas
desde el código actual, sobre el fondo de *La novena ola* de Ivan Aivazovsky
(dominio público) y con iconografía Phosphor:

- [Galería HTML interactiva](https://github.com/Brimx/MNTG/tree/gallery) — filtros por grupo,
  búsqueda, ampliación con teclado y controles con iconos Phosphor.
- [Galería PDF](https://github.com/Brimx/MNTG/releases/latest/download/MNTG-galeria.pdf) — 76 páginas.
- Capturas WebP individuales en la rama `gallery`, que se reemplaza en cada versión.

| Grupo | Vistas |
| --- | --- |
| Escritorio | Barra y escritorio, menú contextual, ventanas, vista general, dashboard general, dashboard de rendimiento, bandeja, OSD de volumen/brillo y paneles simultáneos |
| Control | Centro de control, Wi-Fi, Bluetooth, batería, pantalla/brillo, proyección, selector de salida, sesión y grabación en curso |
| Lanzador | Recientes, A–Z, búsqueda, acciones de app, fijados y carpetas, preferencias y los cinco comandos `>` |
| Actividad | Actividad y reproducción, letras, ecualizador, mezclador, calendario, clima, avisos, toast y avisos críticos |
| Herramientas | Gamebar/telemetría, portapapeles, emojis, editor de apariencia, diálogos de historial y perfil de juego |
| Ajustes · Personal | Apariencia, textura, paneles, notificaciones, atajos, conflictos, capturas, tema de aplicaciones y perfiles Firefox/Thunar |
| Ajustes · Equipo | Pantallas, red/VPN, conexiones, Bluetooth, audio, energía y teclado/RGB |
| Ajustes · Sistema | Apps e inicio, autoinicio, servicios, privacidad, diagnóstico, rendimiento, almacenamiento y USB |

## Instalación

Requisitos y paquetes: [docs/requisitos.es.md](docs/requisitos.es.md).
Última versión y notas: [GitHub Releases](https://github.com/Brimx/MNTG/releases).

```sh
./install.sh                 # instalación versionada y comando mntg
./install.sh --sddm          # añade la entrada SDDM «MNTG»
./install.sh --install-deps  # instala dependencias base ausentes con pacman
```

Elige **MNTG** en el selector de sesión de SDDM. La instalación es no
destructiva: solo escribe en `~/.local/share/mntg`, `~/.local/bin/mntg`,
`~/.config/mntg` y, con `--sddm`, en `/usr/share/wayland-sessions/mntg.desktop`.
No modifica otras sesiones, el tema de SDDM, `hyprland.desktop` ni unidades
compartidas. Actualización y reversión: [docs/instalacion.es.md](docs/instalacion.es.md).

## Estructura

```text
quickshell/       QML, Preview, superficies, paneles, pruebas de interfaz
daemon/           Daemon Rust por eventos (fuente; binario en bin/mntg-daemon)
sesion/           Supervisor Python, Hyprland Lua, backend y estado
sesion/adapters/  Adaptadores opcionales (ASUS, EPP/LAVD, RGB, gestos)
Terminal/         Perfil Foot/Fish/Starship/Fastfetch/btop
packaging/        Plantilla de la entrada SDDM
assets/           Logo (brand/), fuentes con licencias (fonts/), fondo de la
                  galería (wallpaper/), portada de demo (music/)
docs/             Instalación, requisitos, arquitectura, galería y licencias
tools/            Generador de la galería y experimentos de referencia
local/            Arte Malorian y notas locales (ignorado por git)
```

## Documentación

- [Instalación, actualización y reversión](docs/instalacion.es.md)
- [Requisitos](docs/requisitos.es.md)
- [Arquitectura y tres niveles](docs/arquitectura.es.md)
- [Adaptadores opcionales](docs/adapters/README.es.md)
- [Galería y regeneración](docs/galeria.es.md)
- [Licencias y créditos](docs/licencias.es.md)
- [Sesión y supervisor](sesion/README.es.md) · [Shell QML](quickshell/README.es.md) · [Terminal](Terminal/README.es.md)

## Licencia

Código bajo **GNU General Public License v3.0** (GPL-3.0). Copyright (C) 2026
Santiago Montenegro (Brimx). Consulta [LICENSE](LICENSE); las fuentes, iconos,
fondo de la galería y datos de demostración tienen sus notas en
[docs/licencias.es.md](docs/licencias.es.md).

Versión **0.3.1** en desarrollo activo.
