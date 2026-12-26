# Requisitos y dependencias

[English](requisitos.md)

Probado en CachyOS/Arch Linux con Hyprland 0.57, Quickshell 0.3, Qt 6.12 y
Python 3.14. Las versiones exactas del equipo de desarrollo están en
la memoria local del proyecto; aquí quedan los requisitos funcionales.

## Base

| Función | Paquetes/comandos habituales (Arch/CachyOS) |
| --- | --- |
| Sesión | `hyprland` (`start-hyprland`, `hyprctl`), `systemd`, `dbus`, `polkit`, `polkit-gnome` |
| Shell | `quickshell` (`qs`), `qt6-base`, `qt6-declarative`, `qt6-wayland`, `qt6-svg`, `qt6-imageformats` |
| Python | `python`, `python-pillow`, `python-materialyoucolor`, `python-libevdev` y `python-gobject` (solo para el respaldo sin `mntg-daemon`) |
| Terminal | `foot`, `fish`, `fastfetch`, `starship`, `btop`, `imagemagick` (opcional para tintar el saludo) |
| Portapapeles/emojis | `wl-clipboard`, `cliphist`, `noto-fonts-emoji` |
| Captura | `grim`, `slurp`, `hyprpicker`, `tesseract`, `tesseract-data-eng`, `tesseract-data-spa`, `swappy` (edición), `gpu-screen-recorder` (grabación) |
| Letras en línea | `curl` |
| Sonido | `pipewire`, `pipewire-pulse`, `wireplumber`, `libpulse`, `playerctl` |
| Red/energía | `networkmanager`, `bluez`, `bluez-utils`, `upower`, `power-profiles-daemon` |
| Pantallas | `hyprmoncfg` (perfiles opcionales), `brightnessctl` |
| Energía/bloqueo | `hypridle`, `hyprlock` |
| Apps compartidas | `firefox`, `zed`, `thunar`, `pwvucontrol` (opcionales) |

`./install.sh` comprueba los comandos base y muestra los paquetes ausentes;
`./install.sh --install-deps` los instala con `sudo pacman -S --needed` en
Arch/CachyOS. No instala aplicaciones opcionales ni toca otras sesiones.

## Adaptadores opcionales

- **Carga ASUS:** `asusctl` y un Vivobook S5406SA; sin ellos el panel de batería
  sigue funcionando y el límite aparece no disponible.
- **RGB:** `vrgb` instalado o ruta absoluta en `MNTG_RGB`.
- **Gestos:** touchpad físico ASCP1200; si no existe el
  dispositivo el adaptador no se usa.
- **Perfiles de pantalla:** `--profiles` y `hyprmoncfg` son opcionales; por
  defecto Hyprland usa el modo preferido/automático.

Se pueden desactivar con `MNTG_DISABLE_ADAPTERS=charge,rgb,gestures,power`.

## Fuentes

Las fuentes Stack Sans, IBM Plex Mono y Phosphor están incluidas en
`assets/fonts` con sus licencias (SIL OFL 1.1 y MIT). Se recomienda además
`ttf-jetbrains-mono-nerd`, `noto-fonts` y `noto-fonts-emoji` para la terminal
y los emojis.

## SDDM

La entrada SDDM es opcional (`./install.sh --sddm`). Requiere permisos para
escribir `/usr/share/wayland-sessions/mntg.desktop`; el instalador usa `sudo`
solo para ese archivo y nunca modifica `hyprland.desktop`, el tema, autologin ni
la sesión predeterminada.

## Desarrollo y galería

- `qt6-declarative` (`/usr/lib/qt6/bin/qmltestrunner`)
- `python-pillow`
- `chromium` o Google Chrome para `tools/build_gallery.py --pdf`
- `pyflakes` y `lua` para las comprobaciones del backend
