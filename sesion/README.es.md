# Sesión MNTG

[English](README.md)

El supervisor de `sesion/` arranca Hyprland, prepara la configuración propia de
MNTG y mantiene vivos los auxiliares de la sesión. La sesión normal (`session`)
comparte el `HOME`, los directorios XDG y el bus D-Bus del usuario; MNTG solo
escribe su configuración bajo `$XDG_CONFIG_HOME/mntg`. `lab` queda únicamente para pruebas automáticas
aisladas con un `HOME` temporal y un bus privado.

## Comprobaciones

Desde este directorio:

```sh
./supervisor.py check
./supervisor.py check --profiles
python3 -B -m unittest discover -p 'test_*.py'
./supervisor.py admit
```

`check` valida Lua con Hyprland en una raíz temporal y la variante con
`--profiles` comprueba el orden de carga con `hyprmoncfg doctor`. `admit` solo
consulta la admisión; dentro de un escritorio activo debe rechazarla. Las
pruebas usan el daemon real en directorio temporal y simulan compositor,
hyprctl y wl-paste.

## Sesión gráfica

- La entrada SDDM se genera desde `packaging/mntg.desktop.in` con
  `session --sddm --energy`; el instalador la coloca con `./install.sh --sddm`.
- `admit(--sddm)` exige una sesión Wayland local activa de logind iniciada por
  SDDM (`Service=sddm`), padre `sddm-helper`, sin `WAYLAND_DISPLAY` ni
  `HYPRLAND_INSTANCE_SIGNATURE` heredados. Rechaza otra sesión gráfica activa
  del mismo UID y unidades gráficas en uso (`graphical-session.target`,
  `hyprland-session.target`, `monitor-watch.service`,
  `trackpad-gestures.service`).
- El supervisor serializa instancias con `$XDG_RUNTIME_DIR/mntg.lock`, pasa la
  raíz Lua absoluta a `start-hyprland` y no detiene ni deshabilita unidades
  compartidas.
- Al salir se limpian los procesos hijos (Quickshell, energía, portapapeles,
  socket de servicios) y se retira el filtro de audio propio si estaba activo.
- `--profiles` copia una sola vez `~/.config/hyprmoncfg` a
  `~/.config/mntg/hyprmoncfg` y arranca un `hyprmoncfgd` propio; por defecto no
  se usa y Hyprland emplea el modo preferido/automático.

## Adaptadores opcionales

Los adaptadores específicos de hardware viven en `sesion/adapters/` y se
activan por capacidad:

| Adaptador | Función | Dependencia |
| --- | --- | --- |
| `charge.py` | Límite de carga de batería | ASUS Vivobook S5406SA + `asusctl` |
| `power_status.py` | Lectura PPD/ASUS/EPP/turbo/LAVD sin escrituras | Power Profiles Daemon; `asusctl`/`scxctl` opcionales |
| `rgb.py` | Color, brillo y arcoíris | `vrgb` o `MNTG_RGB` |
| `gestures.py` | Toques y gestos del touchpad físico | Touchpad ASCP1200; `python-libevdev` solo en el respaldo |

Se pueden desactivar por nombre con `MNTG_DISABLE_ADAPTERS=charge,rgb,gestures,power`.
El resto del backend usa APIs comunes: PipeWire/WirePlumber, NetworkManager,
BlueZ, UPower/sysfs y Power Profiles Daemon.

## Servicios y auxiliares

- `mntg-daemon serve` sustituye a `recording.py serve`, `gestures.py`,
  `monitor_watch.py` y `audio_inhibit.py`, y `mntg-daemon energy` a
  `energy.py daemon`. Los `.py` quedan como clientes y como respaldo si el
  binario no arranca. `hosts.py` los supervisa y activa `pickers.py` bajo demanda.
- Volumen, silencio y brillo ejecutan `wpctl` y `brightnessctl` directamente
  (`hypr/commands.lua`); las teclas multimedia usan `mntg-daemon media`.
- Para recompilar: `RUSTFLAGS="--remap-path-prefix=$HOME=/build" cargo build --release`
  en `daemon/` (así el binario no guarda rutas personales) y copiar
  `target/release/mntg-daemon` a `bin/`.
- En la sesión normal se reutiliza el bus D-Bus del usuario y se actualiza el
  entorno de activación con las variables gráficas de MNTG. En `lab` se crea un
  bus privado.
- `polkit-gnome` y `mpris-proxy` se lanzan si están instalados y no hay ya uno
  vivo. `monitor_watch.py` y `audio_inhibit.py` se omiten si las unidades
  equivalentes de otra sesión siguen activas.
- `energy.py` prepara `hypridle.conf` y `hyprlock.conf` en
  `~/.config/mntg/energy`, expone un socket local y aplica la política de
  inactividad: 180 s bloqueo, 210 s salida y 300 s suspensión. `Super+L` y
  `Super+Shift+L` usan el mismo daemon.
- `recording.py` está activo por defecto cuando la shell arranca; guarda MP4 en
  `~/Vídeos/Recordings` (se puede cambiar con `MNTG_RECORD_DIR` o `--record-dir`).
  Atajos: `Ctrl+Alt+R` monitor sin audio, `Super+Alt+R` con audio de salida,
  `Super+Shift+Alt+R` región. Publica el estado REC en `mntg-recording.json`,
  con el instante de inicio (`started`, segundos desde la época), y detiene al
  bloquear o salir. Al terminar avisa con la ruta; pulsar el aviso abre el MP4.
- Las capturas se copian al portapapeles y se guardan en `Capturas` dentro del
  directorio XDG de imágenes (se puede cambiar con `MNTG_SCREENSHOT_DIR`). El OCR
  no guarda imagen. El aviso muestra la ruta; pulsarlo abre la imagen y sus
  botones permiten editarla o abrir la carpeta. En el historial del portapapeles,
  **Editar** o `Ctrl+E` abren la imagen seleccionada en `swappy`.
- `F12` captura el monitor enfocado. `Super+Shift+S` (si hay `hyprpicker`)
  congela la pantalla: un clic captura la ventana y arrastrar captura una región;
  `Super+Shift+Alt+S` hace lo mismo sin congelar. Ni `F12` ni `Super+Shift+S`
  muestran una interfaz intermedia antes de capturar: es una decisión de diseño.
- Ajustes → Capturas escribe `~/.config/mntg/capture.json`: carpetas de capturas
  y grabaciones, guardar o solo copiar, aviso al terminar y edición con swappy.
  `MNTG_SCREENSHOT_DIR`, `MNTG_RECORD_DIR` y `--record-dir` mandan; el supervisor
  marca su carpeta de grabaciones predeterminada con `MNTG_RECORD_DIR_DEFAULT`
  para que la guardada pueda sustituirla.
- Dos vigilantes de `wl-paste` alimentan el historial privado de `cliphist`
  (`$XDG_CACHE_HOME/mntg/cliphist/db`).
- La apariencia, ventanas, atajos, textura, clima y preferencias de servicios
  se guardan en `~/.config/mntg/*.json` / `*.conf` / `*.tsv`; la paleta
  generada vive en `~/.config/mntg/generated/appearance.lua`.

## Entrada y acciones

`Super+T` abre Foot con el perfil MNTG (Fish, Starship y Fastfetch); la
terminal de rescate sigue disponible desde el menú del escritorio.
`Super+Ctrl+R` (o `mntg shell restart` desde la terminal) reinicia la shell
recargando el QML sin cerrar la sesión. `Ctrl+Alt+Supr` abre el panel Sesión
de Control; sus acciones actúan al primer clic.
`Super+Space` cambia el teclado; los espacios numerados usan bloques de diez;
`Super+Alt+G` alterna el 10; `Super+Shift+P` fija ventana; `Super+P` proyecta;
`Ctrl+Shift+Escape` abre btop. Ajustes → Atajos y gestos permite cambiar, entre
otros, `F12`, `Super+Shift+S`, `Super+Shift+Alt+S`, `Super+Alt+O`,
`Super+Shift+C` y `Super+Tab`, y restaurarlos todos; una tecla F sola solo puede
sustituir a otra tecla F. `Super+W`, `Super+C` y `Super+E` abren
navegador, editor y gestor de archivos del usuario. El lector de gestos y las
teclas F12/capturas/OCR/selector de color están en `actions.py` y
`adapters/gestures.py`; el teclado físico sigue usando `/etc/keyd/default.conf`.

## Historial, catálogo y aplicaciones externas

| Recurso | Ubicación |
| --- | --- |
| Base de hasta 750 entradas | `$XDG_CACHE_HOME/mntg/cliphist/db` |
| Preferencias de portapapeles | `$XDG_CONFIG_HOME/mntg/clipboard.json` |
| Catálogo de emojis | `$XDG_DATA_HOME/mntg/emoji-categorized.json` |
| Recientes de emojis | `$XDG_CONFIG_HOME/mntg/emoji/recientes.txt` |
| Overlays Firefox/Thunar | `$XDG_CONFIG_HOME/mntg/apps/` y `app-theme.json` |

En sesión normal estas rutas son persistentes y propias de MNTG; en `lab` se
crean bajo la raíz temporal. `app_theme.py` nunca escribe GTK/Qt global,
GSettings, MIME ni perfiles compartidos: lanza Firefox/Thunar con un XDG y
Fontconfig privados solo si el usuario activa ese perfil.

## Audio, letras y juegos

`audio.py` y `audio_effects.py` controlan salidas, volumen, balance, mono y
ecualizador por PipeWire; el filtro se retira al cerrar. `check_audio_filter.py`
levanta un PipeWire temporal sin dispositivos para validar los nodos.

`lyrics.py` busca archivos LRC/TXT en `MNTG_MUSIC_DIR` y `MNTG_LYRICS_DIR`
(por defecto Música/Music y su carpeta de letras). `gamebar.py` mantiene
perfiles MangoHud por juego, límite de FPS y telemetría; se lanza con
`python3 -B sesion/gamebar.py run GAME_ID -- PROGRAMA [ARGS...]`.

## Más documentación

- [Arquitectura y tres niveles](../docs/arquitectura.es.md)
- [Adaptadores opcionales](../docs/adapters/README.es.md)
- [Instalación y reversión](../docs/instalacion.es.md)
- [Shell QML](../quickshell/README.es.md) · [Terminal](../Terminal/README.es.md)
