# Licenses and Credits

[Español](licencias.es.md)

## MNTG Code

Copyright (C) 2026 Santiago Montenegro (Brimx).

MNTG is distributed under the **GNU General Public License v3.0 (GPL-3.0)**;
the full text is in [LICENSE](../LICENSE). GPL-3.0 was chosen because the
project takes structure and feature inspiration from other GPL shells for
Hyprland/Quickshell; MNTG's QML, Lua, and Python files are its own.
Historical studies and local hardware notes are in `local/historial/`
(not versioned).

## Local resources excluded from the public repository

The `local/` folder is in `.gitignore` and must not be committed:

- **Malorian**: third-party artwork; not redistributed. It is used only as a
  local Fastfetch greeting when the file exists.

## Included fonts

- **Stack Sans** (Text, Headline, Notch): Copyright 2025 The Stack Sans Project
  Authors; SIL Open Font License 1.1 (`assets/fonts/LICENSE-StackSans-OFL.txt`).
- **IBM Plex Mono**: Copyright 2017 IBM Corp.; SIL Open Font License 1.1
  (`assets/fonts/LICENSE-IBMPlex-OFL.txt`).
- **Phosphor Icons**: Copyright 2020 Phosphor Icons; MIT license
  (`assets/fonts/LICENSE-Phosphor.txt`). Used for all interface and HTML
  gallery icons.

See the font inventory in `assets/fonts/README.md`.

## Included assets

- `assets/brand/logo-*.svg`: MNTG's own logo drafts. Not yet integrated into
  the shell or Fastfetch; their license follows the project's.
- `assets/brand/logo-sala.svg`: MNTG's normal icon (Sala).
- `assets/brand/monogram.svg` and `monogram_white.svg`: MNTG monogram; combined
  separately in the README and gallery, with light/dark variants.
- `assets/wallpaper/mntg-wallpaper.jpg`: *The Ninth Wave* by Ivan Aivazovsky
  (1850), a public-domain work; used as the gallery and preview background.
- `sesion/emoji-categorized.json.gz`: data derived from Unicode Emoji, CLDR,
  and Nerd Font Generator glyphs; see `sesion/emoji-datos-licencias.txt`.
- `assets/music/harder-better-faster-stronger.jpg`: demo cover of Daft Punk —
  *Harder, Better, Faster, Stronger* (*Discovery*, 2001), used only as a UI
  sample; no audio is included.
- `assets/preview.webp` and the `gallery` branch: simulated captures generated from
  the current code with demo data; they contain no personal data.

## System dependencies

Qt 6, Quickshell, Hyprland, Foot, Fish, Fastfetch, Starship, btop, wl-clipboard,
cliphist, PipeWire, NetworkManager, BlueZ, UPower, Power Profiles Daemon, and
the other tools are used as external dependencies, are not redistributed in
this repository, and keep their own licenses.
