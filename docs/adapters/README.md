# Optional Adapters

[Español](README.es.md)

General MNTG does not depend on ASUS hardware. Each adapter detects its
capability and returns "unavailable" when the device, driver, or permission is
missing. They can be disabled by name with
`MNTG_DISABLE_ADAPTERS=charge,rgb,gestures,power`.

| Adapter | File | Capability | External dependency |
| --- | --- | --- | --- |
| ASUS charge | `sesion/adapters/charge.py` | Battery charge limit (20–100 %) | ASUS Vivobook S5406SA + `asusctl` |
| Power policy | `sesion/adapters/power_status.py` | Read-only PPD, ASUS profile, EPP, turbo, and LAVD readings | Power Profiles Daemon; `asusctl`/`scxctl` optional |
| RGB | `sesion/adapters/rgb.py` | Color, brightness, rainbow, and restoration | `vrgb` (or path in `MNTG_RGB`) |
| Gestures | `sesion/adapters/gestures.py` | Physical touchpad edges, taps, and four-finger gestures | ASCP1200 touchpad + `python-libevdev` |

Adapters do not create systemd units or change global configuration. Battery
charge and RGB are device state shared between sessions, so their panels show
confirmation and degrade to read-only when permissions are missing. Local
Vivobook validation notes are in `local/historial/Vivobook-S14.md`.
