# Requirements and Dependencies

[Español](requisitos.es.md)

Tested on CachyOS/Arch Linux with Hyprland 0.57, Quickshell 0.3, Qt 6.12, and
Python 3.14. Exact versions from the development machine are kept in the
project's local memory; the functional requirements are listed here.

## Base

| Feature | Usual packages/commands (Arch/CachyOS) |
| --- | --- |
| Session | `hyprland` (`start-hyprland`, `hyprctl`), `systemd`, `dbus`, `polkit`, `polkit-gnome` |
| Shell | `quickshell` (`qs`), `qt6-base`, `qt6-declarative`, `qt6-wayland`, `qt6-svg`, `qt6-imageformats` |
| Python | `python`, `python-pillow`, `python-materialyoucolor`, `python-libevdev` and `python-gobject` (only for the fallback without `mntg-daemon`) |
| Terminal | `foot`, `fish`, `fastfetch`, `starship`, `btop`, `imagemagick` (optional for tinting the greeting) |
| Clipboard/emojis | `wl-clipboard`, `cliphist`, `noto-fonts-emoji` |
| Capture | `grim`, `slurp`, `hyprpicker`, `tesseract`, `tesseract-data-eng`, `tesseract-data-spa`, `swappy` (editing), `gpu-screen-recorder` (recording) |
| Online lyrics | `curl` |
| Audio | `pipewire`, `pipewire-pulse`, `wireplumber`, `libpulse`, `playerctl` |
| Network/energy | `networkmanager`, `bluez`, `bluez-utils`, `upower`, `power-profiles-daemon` |
| Displays | `hyprmoncfg` (optional profiles), `brightnessctl` |
| Energy/lock | `hypridle`, `hyprlock` |
| Shared apps | `firefox`, `zed`, `thunar`, `pwvucontrol` (optional) |

`./install.sh` checks the base commands and lists missing packages;
`./install.sh --install-deps` installs them with `sudo pacman -S --needed` on
Arch/CachyOS. It does not install optional applications or touch other
sessions.

## Optional Adapters

- **ASUS charge:** `asusctl` and a Vivobook S5406SA; without them the battery
  panel still works and the limit appears unavailable.
- **RGB:** installed `vrgb` or an absolute path in `MNTG_RGB`.
- **Gestures:** ASCP1200 physical touchpad; if the device
  is missing the adapter is not used.
- **Display profiles:** `--profiles` and `hyprmoncfg` are optional; by default
  Hyprland uses preferred/automatic mode.

They can be disabled with `MNTG_DISABLE_ADAPTERS=charge,rgb,gestures,power`.

## Fonts

Stack Sans, IBM Plex Mono, and Phosphor fonts are included in `assets/fonts`
with their licenses (SIL OFL 1.1 and MIT). `ttf-jetbrains-mono-nerd`,
`noto-fonts`, and `noto-fonts-emoji` are also recommended for the terminal and
emojis.

## SDDM

The SDDM entry is optional (`./install.sh --sddm`). It requires permission to
write `/usr/share/wayland-sessions/mntg.desktop`; the installer uses `sudo`
only for that file and never modifies `hyprland.desktop`, the theme, autologin,
or the default session.

## Development and Gallery

- `qt6-declarative` (`/usr/lib/qt6/bin/qmltestrunner`)
- `python-pillow`
- `chromium` or Google Chrome for `tools/build_gallery.py --pdf`
- `pyflakes` and `lua` for backend checks
