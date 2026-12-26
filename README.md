<p align="center">
  <img src="assets/brand/logo-sala.svg" width="64" height="64" alt="MNTG Logo">
  &nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/monogram_white.svg">
    <img src="assets/brand/monogram.svg" height="64" alt="MNTG">
  </picture>
</p>

<h1 align="center">MNTG</h1>

<p align="center"><strong>Paper-and-ink desktop shell for Hyprland</strong><br>
QML over Quickshell + Python supervisor and Rust daemon · version 0.3.1</p>

<p align="center"><a href="README.es.md">Español</a></p>

![MNTG preview over the gallery wallpaper](assets/preview.webp)

MNTG is a complete, self-contained shell for Hyprland. It includes a bar,
docked surfaces, panels, launcher, control center, notifications, dynamic
appearance derived from the wallpaper, clipboard, emojis, weather, calendar,
audio, displays, energy, screen locking, and a terminal with its own profile. It
installs its configuration in `~/.config/mntg` and its SDDM entry without
modifying other user sessions, `~/.config/hypr`, or `hyprland.desktop`.

## Features

### Desktop and surfaces

- **Surface Engine:** bar, fixed side panel, bottom picker, and OSD are
  resolved as a single silhouette per monitor. Contact and shoulders up to
  12 px, 3 px hard shadow, 32 px reserve, 2 px top sensor when the bar is
  hidden, and a conservative band-based input mask.
- **Bar:** workspaces 1–5 always available plus active workspaces, centered
  clock that opens Activity, network status, Bluetooth, volume, battery, lock,
  Do Not Disturb, and REC indicator with elapsed time. Unified or island mode and configurable
  auto-hide (`4/6/10/16 px`).
- **Overview:** per-monitor grid with keyboard navigation and drag between
  workspaces, deferred thumbnails, and a Performance tab (CPU, RAM, GPU,
  network, battery, and temperature).
- **Desktop:** per-monitor context menu, terminal and folder launch,
  decoration/blur/rounding/shadow rules, four special workspaces, and wallpaper
  with a derived palette (Ink, Engraving, Fixed, Vivid, and Monochrome).
- **Glass surfaces:** translucent panels with blur in Quickshell and `foot`,
  Seigaiha texture with gradient, dual volume and brightness OSD on the left
  edge, and shell persistence in `~/.config/mntg/shell.json`.
- **General dashboard:** vertical clock and date column, uptime, vinyl with
  cover art, RAM DIMM module, AA-style battery with remaining time and power
  draw in watts.
- **Performance:** shared PNG textures with lazy loading, wallpaper selector
  started on demand, panels created when opened, dynamic ANSI palette in
  `foot`, and event-driven Rust daemon (`bin/mntg-daemon`) for recording,
  gestures, energy, monitor, and audio.
- **Lock and energy:** `hypridle`/`hyprlock` with PAM confirmation, 180 s lock,
  210 s display off, and 300 s suspend; manual keep-awake for 30 min/1 h/until
  disabled and inhibition while audio is active.
- **Recording:** enabled by default in `~/Vídeos/Recordings` (or
  `MNTG_RECORD_DIR`). `Ctrl+Alt+R` records the monitor without audio,
  `Super+Alt+R` includes output audio, and `Super+Shift+Alt+R` selects a region
  with `slurp`. Shows REC with the elapsed time in the bar, the floating
  indicator (when the bar is hidden), Control, and Gamebar; when it ends, a
  notice gives the video path. Recording stops on lock or exit.
- **Screenshots:** `F12` captures the focused monitor; `Super+Shift+S` freezes
  the screen and captures a window with a click or a region by dragging. Neither
  shows an intermediate interface: that is a design decision. The notice shows
  the path, opens the image when clicked, and lets you edit it with `swappy`.

### Panels and applications

- **Control:** Wi-Fi, Bluetooth, battery and charge limit, brightness, volume,
  microphone, projection, Gamebar, Do Not Disturb, keep-awake, recording, and
  session (lock, suspend, log out, restart, and shut down on a single click;
  `Ctrl+Alt+Del` opens the session menu).
- **Launcher:** fuzzy application search, recents, A–Z, per-app actions, pins
  and folders, preferences, and five internal commands: `> wallpaper`,
  `> theme`, `> power`, `> monitors`, and `> audio`.
- **Settings (18 pages):** Appearance, Panels, Notifications, Shortcuts and
  gestures, Captures, Applications (private Firefox/Thunar profiles), Displays, Network
  and VPN, Bluetooth, Audio, Energy, Keyboard and RGB, Apps and startup,
  Services, Privacy, Diagnostics, Performance, and Storage.
- **Activity and music:** MPRIS player with transport, LRC/TXT or
  online lyrics (LRCLIB and NetEase, can be turned off), 5-band
  equalizer, per-application mixer, peak meter, balance, mono, and sink/source
  selector.
- **Tools:** private clipboard with history and preview, emoji and Nerd symbol
  picker, appearance editor with preview and rollback, Gamebar with MangoHud
  profiles and FPS telemetry, wallpaper favorites, and WallpaperArt.
- **Connectivity and devices:** Wi-Fi/Ethernet/VPN with saved profiles and
  editing, Bluetooth pairing/trust/block/alias, displays with drag, sharp
  scaling, rotation, mirroring, profiles, and 30 s reversible test, storage and
  UDisks ejection.
- **Weather and calendar:** Open-Meteo forecast for a manually chosen location
  (24 h and 7 days, cache and offline mode), local calendar with full
  navigation.
- **Notifications:** notification server, grouping by application, in-memory
  history, Do Not Disturb with per-app exceptions, and collapsible system tray.
  Clicking the body of a notice runs its primary action, with up to three
  buttons below. Critical notices pass through Do Not Disturb and do not close on
  their own.

### Terminal and CLI

- **`Super+T`** opens `Terminal/mntg-foot`: Foot with `Terminal/foot.ini`
  (ink glass `alpha=0.78` with blur, JetBrains Mono Nerd Font 12, thin accent
  cursor, 10,000 lines), Fish with `Terminal/inicio.fish`, Starship, and
  Fastfetch with `Terminal/fastfetch.jsonc`.
- **Starship:** `~/.config/starship.toml` is used if present; otherwise
  `Terminal/starship.toml` (directory, Git branch, Git status, and character).
- **Fastfetch:** MNTG header, three sections (System, Hardware, Session),
  CPU/GPU, internal display, RAM, disk, and battery with bars, plus an ANSI
  palette strip; optional sixel Malorian logo on the left (`position: left`,
  width 16; hidden in terminals narrower than 68 columns), in color from the
  original WebP with transparency or tinted with the current focus color.
- **`mntg_btop`:** btop with `Terminal/btop.conf` and `Terminal/themes/MNTG.theme`.
- **`mntg` CLI:**

| Command | What it does |
| --- | --- |
| `mntg version` | Prints the version (`0.3.1`). |
| `mntg doctor` | Checks dependencies, paths, and validates Lua with Hyprland. |
| `mntg shell [restart]` / `mntg shell -r` | Restarts the running shell by reloading all QML (also `Super+Ctrl+R`). |
| `mntg session` | Starts the MNTG session from a TTY. |
| `mntg install [--sddm] [--install-deps]` | Installs the current version in `~/.local/share/mntg`, creates `~/.local/bin/mntg`, and optionally the SDDM entry. |
| `mntg update --source PATH` | Installs a new version, backs up `~/.config/mntg`, and keeps the previous one. |
| `mntg rollback [--restore-config]` | Reverts to the previous version; optionally restores the latest configuration backup. |
| `mntg uninstall [--purge]` | Removes code, command, and SDDM entry; keeps configuration unless `--purge`. |

### Optional adapters

- **Shared:** UPower/sysfs, PipeWire/WirePlumber, NetworkManager, BlueZ, and
  Power Profiles Daemon.
- **Capability-based optional:** ASUS charge limit (`asusctl`), PPD/ASUS/EPP/
  turbo/LAVD readings, RGB (`vrgb`), and ASCP1200 physical touchpad gestures.
  Disabled with
  `MNTG_DISABLE_ADAPTERS=charge,rgb,power,gestures`.

## Views and gallery

The gallery contains **76 simulated 1920×1080 views at scale 1** generated
from the current code, over *The Ninth Wave* by Ivan Aivazovsky (public
domain) and with Phosphor iconography:

- [Interactive HTML gallery](https://github.com/Brimx/MNTG/tree/gallery) — group filters, search,
  keyboard zoom, and Phosphor icon controls.
- [PDF gallery](https://github.com/Brimx/MNTG/releases/latest/download/MNTG-galeria.pdf) — 76 pages.
- Individual WebP captures in the `gallery` branch, replaced on every release.

| Group | Views |
| --- | --- |
| Desktop | Bar and desktop, context menu, windows, overview, general dashboard, performance dashboard, tray, volume/brightness OSD, and simultaneous panels |
| Control | Control center, Wi-Fi, Bluetooth, battery, display/brightness, projection, output selector, session, and recording in progress |
| Launcher | Recents, A–Z, search, app actions, pins and folders, preferences, and the five `>` commands |
| Activity | Activity and playback, lyrics, equalizer, mixer, calendar, weather, notices, toast, and critical notices |
| Tools | Gamebar/telemetry, clipboard, emojis, appearance editor, clipboard dialogs, and game profile |
| Settings · Personal | Appearance, texture, panels, notifications, shortcuts, conflicts, captures, app theme, and Firefox/Thunar profiles |
| Settings · Hardware | Displays, network/VPN, connections, Bluetooth, audio, energy, and keyboard/RGB |
| Settings · System | Apps and startup, autostart, services, privacy, diagnostics, performance, storage, and USB |

## Installation

Requirements and packages: [docs/requisitos.md](docs/requisitos.md).
Latest version and notes: [GitHub Releases](https://github.com/Brimx/MNTG/releases).

```sh
./install.sh                 # versioned installation and mntg command
./install.sh --sddm          # adds the "MNTG" SDDM entry
./install.sh --install-deps  # installs missing base dependencies with pacman
```

Choose **MNTG** in the SDDM session selector. Installation is non-destructive:
it only writes to `~/.local/share/mntg`, `~/.local/bin/mntg`, `~/.config/mntg`,
and, with `--sddm`, `/usr/share/wayland-sessions/mntg.desktop`. It does not
modify other sessions, the SDDM theme, `hyprland.desktop`, or shared units.
Update and rollback: [docs/instalacion.md](docs/instalacion.md).

## Structure

```text
quickshell/       QML, Preview, surfaces, panels, and UI tests
daemon/           Event-driven Rust daemon (source; binary in bin/mntg-daemon)
sesion/           Python supervisor, Hyprland Lua, backend, and state
sesion/adapters/  Optional adapters (ASUS, EPP/LAVD, RGB, gestures)
Terminal/         Foot/Fish/Starship/Fastfetch/btop profile
packaging/        SDDM entry template
assets/           Logo (brand/), fonts with licenses (fonts/), gallery
                  wallpaper (wallpaper/), and demo cover (music/)
docs/             Installation, requirements, architecture, gallery, and licenses
tools/            Gallery generator and reference experiments
local/            Malorian artwork and local notes (ignored by git)
```

## Documentation

- [Installation, update, and rollback](docs/instalacion.md)
- [Requirements](docs/requisitos.md)
- [Architecture and three layers](docs/arquitectura.md)
- [Optional adapters](docs/adapters/README.md)
- [Gallery and regeneration](docs/galeria.md)
- [Licenses and credits](docs/licencias.md)
- [Session and supervisor](sesion/README.md) · [QML shell](quickshell/README.md) · [Terminal](Terminal/README.md)

## License

Code under the **GNU General Public License v3.0** (GPL-3.0). Copyright (C)
2026 Santiago Montenegro (Brimx). See [LICENSE](LICENSE); fonts, icons, gallery
wallpapers, and demo data have their notices in
[docs/licencias.md](docs/licencias.md).

Version **0.3.1** under active development.
