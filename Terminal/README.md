# Terminal MNTG

Perfil opcional de terminal para la sesión MNTG. Se lanza con `Super+T` o desde
el menú del escritorio; no modifica `~/.config/foot`, `~/.config/fish` ni el
tema global del usuario.

| Pieza | Función |
| --- | --- |
| [`mntg-foot`](mntg-foot) | Inicia Foot con `--config` propio y ejecuta Fish con `inicio.fish` |
| [`foot.ini`](foot.ini) | Fondo tinta opaco, sin blur, JetBrains Mono Nerd Font 12, cursor fino y 10 000 líneas |
| [`inicio.fish`](inicio.fish) | Restablece colores del PTY, carga Starship y muestra Fastfetch; define `mntg_btop` |
| [`fastfetch.jsonc`](fastfetch.jsonc) | Tres secciones (Sistema, Equipo, Sesión) con barras de bloques y logo sixel opcional a la izquierda (`position: left`, ancho 12) |
| [`malorian-tint.py`](malorian-tint.py) | Tiñe el logo con `tokens.focus` de la apariencia actual (o `MNTG_FOCUS_COLOR`; respaldo `#6ba3ff`) y lo cachea en `$XDG_CACHE_HOME/mntg/` |
| [`btop.conf`](btop.conf) y [`themes/MNTG.theme`](themes/MNTG.theme) | Monitor del sistema con el tema MNTG |
| [`starship.toml`](starship.toml) | Configuración mínima de respaldo si no existe `~/.config/starship.toml` |

## Logo y fuentes opcionales

El arte de Malorian es de terceros y no se versiona. Si existe
`local/malorian/malorian-mask.png` (o `MNTG_MALORIAN_DIR`), `inicio.fish` tiñe
el logo y Fastfetch lo muestra en sixel a la izquierda de la información; en
terminales sin sixel o sin recurso cae a `--logo-type none`. Las variantes
`malorian-papel.png` y `malorian-color.png` quedan como referencia local.

El perfil visual carga las fuentes incluidas en `assets/fonts`: Stack Sans,
IBM Plex Mono y Phosphor (iconos). Sus licencias OFL/MIT están junto a los
ttf; si faltan, `Ink.qml` y Foot usan las familias instaladas en el sistema
(`JetBrains Mono Nerd Font`, Noto Sans, etc.).

## Comprobaciones

```sh
foot --check-config -c Terminal/foot.ini
fish -n Terminal/inicio.fish
MNTG_MALORIAN_DIR="$PWD/local/malorian" python3 -B Terminal/malorian-tint.py
```

`mntg_btop` usa `--config` y `--themes-dir` locales para no depender de la
configuración de btop del sistema. Las capturas de la galería están en
[`docs/galeria.md`](../docs/galeria.md).
