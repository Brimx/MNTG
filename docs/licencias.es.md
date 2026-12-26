# Licencias y créditos

[English](licencias.md)

## Código de MNTG

Copyright (C) 2026 Santiago Montenegro (Brimx).

MNTG se distribuye bajo la **GNU General Public License v3.0 (GPL-3.0)**; el
texto completo está en [LICENSE](../LICENSE). Se eligió GPL-3.0 porque el
proyecto toma estructura e inspiración de funciones de otras shells GPL para
Hyprland/Quickshell; los archivos QML, Lua y Python de MNTG son propios.
Los estudios históricos y notas de hardware local están en `local/historial/`
(no versionado).

## Recursos locales excluidos del repo público

La carpeta `local/` está en `.gitignore` y no debe subirse:

- **Malorian**: arte de terceros; no se redistribuye. Se usa solo como saludo
  local de Fastfetch cuando el archivo existe.

## Fuentes incluidas

- **Stack Sans** (Text, Headline, Notch): Copyright 2025 The Stack Sans Project
  Authors; SIL Open Font License 1.1 (`assets/fonts/LICENSE-StackSans-OFL.txt`).
- **IBM Plex Mono**: Copyright 2017 IBM Corp.; SIL Open Font License 1.1
  (`assets/fonts/LICENSE-IBMPlex-OFL.txt`).
- **Phosphor Icons**: Copyright 2020 Phosphor Icons; licencia MIT
  (`assets/fonts/LICENSE-Phosphor.txt`). Se usan para todos los iconos de la
  interfaz y de la galería HTML.

Ver el inventario de fuentes en `assets/fonts/README.es.md`.

## Recursos incluidos

- `assets/brand/logo-*.svg`: borradores de logotipo propios de MNTG. Aún no se
  integran en la shell ni en Fastfetch; su licencia sigue la del proyecto.
- `assets/brand/logo-sala.svg`: icono normal (Sala) de MNTG.
- `assets/brand/monogram.svg` y `monogram_white.svg`: monograma MNTG; se combinan
  por separado en el README y la galería, con variante clara/oscura.
- `assets/wallpaper/mntg-wallpaper.jpg`: *La novena ola* de Ivan Aivazovsky
  (1850), obra de dominio público; usado como fondo de la galería y la vista
  previa.
- `sesion/emoji-categorized.json.gz`: datos derivados de Unicode Emoji, CLDR y
  glifos Nerd Font Generator; ver `sesion/emoji-datos-licencias.txt`.
- `assets/music/harder-better-faster-stronger.jpg`: portada de demostración de
  Daft Punk — *Harder, Better, Faster, Stronger* (*Discovery*, 2001), usada
  únicamente como muestra de la interfaz; no se incluye audio.
- `assets/preview.webp` y la rama `gallery`: capturas simuladas generadas desde
  el código actual con datos de demostración; no contienen datos personales.

## Dependencias del sistema

Qt 6, Quickshell, Hyprland, Foot, Fish, Fastfetch, Starship, btop, wl-clipboard,
cliphist, PipeWire, NetworkManager, BlueZ, UPower, Power Profiles Daemon y el
resto de herramientas se usan como dependencias externas, no se redistribuyen
en este repositorio y conservan sus propias licencias.
