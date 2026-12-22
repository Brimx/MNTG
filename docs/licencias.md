# Licencias y créditos

## Código de MNTG

MNTG es un proyecto propio del autor. Antes de publicar el repositorio como
software libre hay que añadir un archivo `LICENSE` con la licencia elegida; este
árbol no declara una licencia de código todavía.

Los archivos QML y Lua de MNTG son propios. No se distribuye código de terceros;
los estudios históricos y notas de hardware local están en `local/historial/`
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

Ver el inventario de fuentes en `assets/fonts/README.md`.

## Recursos incluidos

- `assets/brand/logo-*.svg`: borradores de logotipo propios de MNTG. Aún no se
  integran en la shell ni en Fastfetch; su licencia sigue la del proyecto.
- `assets/brand/logo-mntg.png` y `logo-mntg.svg`: logotipo horizontal de MNTG
  (cassette Sala + palabra MNTG) usado en la portada, la galería y como favicon.
- `assets/wallpaper/mntg-wallpaper.jpg`: *La novena ola* de Ivan Aivazovsky
  (1850), obra de dominio público; usado como fondo de la galería y la vista
  previa.
- `sesion/emoji-categorized.json.gz`: datos derivados de Unicode Emoji, CLDR y
  glifos Nerd Font Generator; ver `sesion/emoji-datos-licencias.txt`.
- `assets/screenshots/` y `docs/galeria/`: capturas simuladas generadas desde
  el código actual con datos de demostración; no contienen datos personales.

## Dependencias del sistema

Qt 6, Quickshell, Hyprland, Foot, Fish, Fastfetch, Starship, btop, wl-clipboard,
cliphist, PipeWire, NetworkManager, BlueZ, UPower, Power Profiles Daemon y el
resto de herramientas se usan como dependencias externas, no se redistribuyen
en este repositorio y conservan sus propias licencias.
