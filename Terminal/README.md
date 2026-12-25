# MNTG Terminal

[Español](README.es.md)

Optional terminal profile for the MNTG session. It is launched with `Super+T`
or from the desktop menu; it does not modify `~/.config/foot`,
`~/.config/fish`, or the user's global theme.

| Piece | Purpose |
| --- | --- |
| [`mntg-foot`](mntg-foot) | Starts Foot with its own `--config` and runs Fish with `inicio.fish` |
| [`foot.ini`](foot.ini) | Translucent ink glass (`alpha=0.78`, blur), JetBrains Mono Nerd Font 12, thin accent cursor, wide padding, and 10,000 lines |
| [`inicio.fish`](inicio.fish) | Resets PTY colors, loads Starship, and shows Fastfetch; defines `mntg_btop` |
| [`fastfetch.jsonc`](fastfetch.jsonc) | MNTG header, three sections (System, Hardware, Session), ANSI palette, and optional sixel logo on the left (`position: left`, width 16, hidden below 68 columns) |
| [`malorian-tint.py`](malorian-tint.py) | Tints the logo with `tokens.focus` from the current appearance (or `MNTG_FOCUS_COLOR`; fallback `#6ba3ff`) and caches it in `$XDG_CACHE_HOME/mntg/` |
| [`btop.conf`](btop.conf) and [`themes/MNTG.theme`](themes/MNTG.theme) | System monitor with the MNTG theme |
| [`starship.toml`](starship.toml) | Minimal fallback configuration when `~/.config/starship.toml` does not exist |

## Optional logo and fonts

Malorian artwork is third-party and not versioned. If
`local/malorian/malorian-mask.png` exists (or `MNTG_MALORIAN_DIR` is set),
`inicio.fish` tints the logo and Fastfetch displays it as sixel to the left of
the information; on terminals without sixel or without the resource it falls
back to `--logo-type none`. The `malorian-papel.png` and `malorian-color.png`
variants are kept locally; the color and mask versions are regenerated from
`Malorian_Arms_3516.webp` (rotated 90°) to preserve the complete gun and its
original transparency.

The visual profile loads the fonts included in `assets/fonts`: Stack Sans,
IBM Plex Mono, and Phosphor (icons). Their OFL/MIT licenses sit next to the
TTFs; if missing, `Ink.qml` and Foot use system-installed families
(`JetBrains Mono Nerd Font`, Noto Sans, etc.).

## Checks

```sh
foot --check-config -c Terminal/foot.ini
fish -n Terminal/inicio.fish
MNTG_MALORIAN_DIR="$PWD/local/malorian" python3 -B Terminal/malorian-tint.py
```

`mntg_btop` uses `--config` and `--themes-dir` locally so it does not depend on
the system btop configuration. Gallery screenshots are in
[`docs/galeria.md`](../docs/galeria.md).
