# Arquitectura de MNTG

[English](arquitectura.md)

MNTG es una shell para Hyprland escrita con Quickshell/QML y auxiliares Python.
La sesión usa el usuario y las aplicaciones existentes, pero guarda toda su
configuración en `$XDG_CONFIG_HOME/mntg` y no modifica archivos ni unidades de
otras sesiones.

## Tres niveles

| Nivel | Qué incluye | Dónde vive |
| --- | --- | --- |
| MNTG general | Barra, superficies, paneles, lanzador, Ajustes, apariencia, portapapeles, emojis, clima, notificaciones, sesión Hyprland, energía y terminal | `quickshell/`, `sesion/` (núcleo), `Terminal/` |
| Servicios comunes | APIs estándar del escritorio: UPower/sysfs, PipeWire/WirePlumber, NetworkManager, BlueZ y Power Profiles Daemon | Dependencias del sistema; MNTG las consume sin instalar ni reemplazar unidades |
| Adaptadores opcionales | Límite de carga ASUS, diagnóstico PPD/ASUS/EPP/turbo/LAVD, iluminación RGB (`vrgb`) y gestos del touchpad físico ASCP1200 | `sesion/adapters/` |

Los adaptadores se activan por capacidad detectada (`asusctl` y DMI, `vrgb`,
touchpad ASCP1200, etc.). En otro equipo simplemente no se ofrecen o quedan
como no disponibles. Se pueden desactivar por nombre con
`MNTG_DISABLE_ADAPTERS=charge,rgb,gestures,power`.

## Sesión y SDDM

- Entrada instalada: `/usr/share/wayland-sessions/mntg.desktop`, generada desde
  `packaging/mntg.desktop.in` con el ejecutable absoluto del supervisor.
- `sesion/supervisor.py session --sddm --energy` valida logind y las unidades
  gráficas antes de arrancar `start-hyprland`; no detiene unidades compartidas.
- La sesión normal usa el `HOME`, XDG y bus D-Bus reales. Solo escribe en
  `~/.config/mntg`, `~/.cache/mntg`, `~/.local/share/mntg`,
  `~/.local/state/mntg` y sockets propios del runtime (`mntg.sock`,
  `services.sock`, `mntg-energy.sock`, `mntg-pickers.sock`). `bin/mntg-daemon`
  (Rust, fuente en `daemon/`) trabaja por eventos en dos procesos: `serve` reúne
  grabación, gestos, monitor y audio; `energy` lleva inactividad y bloqueo
  aparte, para que un fallo de los demás no lo afecte. Si el binario falta o no
  arranca, se usan los módulos Python equivalentes.
- `mntg-daemon lyrics` es un proceso puntual: busca la letra en archivos locales,
  caché (`~/.cache/mntg/lyrics`), LRCLIB y NetEase, y termina.
- El supervisor conserva `mntg-pickers.sock` y lanza `pickers.py` solo cuando
  llega una consulta; sale tras 60 s sin uso.
- `--profiles` es opcional y copia una sola vez los perfiles de hyprmoncfg a
  `~/.config/mntg/hyprmoncfg`; no edita `~/.config/hyprmoncfg`.
- Otras sesiones instaladas siguen disponibles en el selector de SDDM. SDDM
  recuerda la última sesión elegida.

## Datos y estado

| Ruta | Contenido |
| --- | --- |
| `~/.config/mntg/hypr/` | Raíz Lua de Hyprland y preferencias generadas |
| `~/.config/mntg/shell.json` | Preferencias del shell (blur, barra y superficies) |
| `~/.config/mntg/generated/` | Paleta Lua derivada del fondo y colores ANSI de `foot` |
| `~/.config/mntg/state/` | Manifiesto de apariencia y estado persistente |
| `~/.config/mntg/energy/` | `hypridle.conf` y `hyprlock.conf` de MNTG |
| `~/.config/mntg/apps/` | Overlays privados opcionales de Firefox y Thunar |
| `~/.cache/mntg/` | Miniaturas de fondos, cliphist propio y logo tintado en caché |
| `~/.local/share/mntg/` | Catálogo de emojis y la instalación versionada de MNTG |
| `~/Vídeos/Recordings/` | Grabaciones MP4 por defecto (cambiable con `MNTG_RECORD_DIR` o `--record-dir`) |
| `~/.config/mntg/backups/` | Respaldos previos a una actualización |

## Instalación versionada

`bin/mntg` (y `install.sh`, que lo invoca) copia una versión completa a
`~/.local/share/mntg/versions/<versión>` y mueve el enlace `current`. La versión
anterior queda para `mntg rollback`. La instalación y actualización nunca
sobrescriben la configuración personal existente del usuario; la migración de
`~/.config/mntg` solo crea rutas propias ausentes y guarda un respaldo antes de
cambiar de versión.

Ver también [instalación](instalacion.es.md), [requisitos](requisitos.es.md),
[adaptadores](adapters/README.es.md) y [galería](galeria.es.md).
