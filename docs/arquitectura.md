# MNTG Architecture

[Español](arquitectura.es.md)

MNTG is a shell for Hyprland written with Quickshell/QML and Python helpers.
The session uses the existing user and applications, but keeps all its
configuration in `$XDG_CONFIG_HOME/mntg` and does not modify files or units
from other sessions.

## Three Layers

| Layer | What it includes | Where it lives |
| --- | --- | --- |
| General MNTG | Bar, surfaces, panels, launcher, Settings, appearance, clipboard, emojis, weather, notifications, Hyprland session, energy, and terminal | `quickshell/`, `sesion/` (core), `Terminal/` |
| Shared services | Standard desktop APIs: UPower/sysfs, PipeWire/WirePlumber, NetworkManager, BlueZ, and Power Profiles Daemon | System dependencies; MNTG consumes them without installing or replacing units |
| Optional adapters | ASUS charge limit, PPD/ASUS/EPP/turbo/LAVD diagnostics, RGB lighting (`vrgb`), and ASCP1200 physical touchpad gestures | `sesion/adapters/` |

Adapters are enabled by detected capability (`asusctl` and DMI, `vrgb`,
ASCP1200 touchpad, etc.). On another machine they are simply not offered or
remain unavailable. They can be disabled by name with
`MNTG_DISABLE_ADAPTERS=charge,rgb,gestures,power`.

## Session and SDDM

- Installed entry: `/usr/share/wayland-sessions/mntg.desktop`, generated from
  `packaging/mntg.desktop.in` with the absolute path to the supervisor
  executable.
- `sesion/supervisor.py session --sddm --energy` validates logind and the
  graphics units before starting `start-hyprland`; it does not stop shared
  units.
- The normal session uses the real `HOME`, XDG directories, and D-Bus bus. It
  only writes to `~/.config/mntg`, `~/.cache/mntg`, `~/.local/share/mntg`,
  `~/.local/state/mntg`, and its own runtime sockets (`mntg.sock`,
  `services.sock`, `mntg-energy.sock`, `mntg-pickers.sock`). `bin/mntg-daemon`
  (Rust, source in `daemon/`) is event-driven and runs as two processes: `serve`
  hosts recording, gestures, monitor, and audio; `energy` keeps idle and lock
  separate so a failure elsewhere cannot affect it. If the binary is missing or
  does not start, the equivalent Python modules are used.
- `mntg-daemon lyrics` is a one-shot process: it looks for lyrics in local files,
  the cache (`~/.cache/mntg/lyrics`), LRCLIB, and NetEase, then exits.
- The supervisor holds `mntg-pickers.sock` and starts `pickers.py` only when a
  request arrives; it exits after 60 s without use.
- `--profiles` is optional and copies hyprmoncfg profiles once to
  `~/.config/mntg/hyprmoncfg`; it does not edit `~/.config/hyprmoncfg`.
- Other installed sessions remain available in the SDDM selector. SDDM
  remembers the last selected session.

## Data and State

| Path | Contents |
| --- | --- |
| `~/.config/mntg/hypr/` | Hyprland Lua root and generated preferences |
| `~/.config/mntg/shell.json` | Shell preferences (blur, bar, and surfaces) |
| `~/.config/mntg/generated/` | Lua palette derived from the wallpaper and `foot` ANSI colors |
| `~/.config/mntg/state/` | Appearance manifest and persistent state |
| `~/.config/mntg/energy/` | MNTG's `hypridle.conf` and `hyprlock.conf` |
| `~/.config/mntg/apps/` | Optional private Firefox and Thunar overlays |
| `~/.cache/mntg/` | Wallpaper thumbnails, private cliphist database, and cached tinted logo |
| `~/.local/share/mntg/` | Emoji catalog and versioned MNTG installation |
| `~/Vídeos/Recordings/` | Default MP4 recordings (change with `MNTG_RECORD_DIR` or `--record-dir`) |
| `~/.config/mntg/backups/` | Backups taken before an update |

## Versioned Installation

`bin/mntg` (and `install.sh`, which invokes it) copies a complete version to
`~/.local/share/mntg/versions/<version>` and moves the `current` symlink. The
previous version remains available for `mntg rollback`. Installation and
updates never overwrite the user's existing personal configuration; the
`~/.config/mntg` migration only creates missing private paths and saves a
backup before changing versions.

See also [installation](instalacion.md), [requirements](requisitos.md),
[adapters](adapters/README.md), and [gallery](galeria.md).
