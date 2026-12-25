# Galería de vistas

[English](galeria.md)

La galería pública contiene **72 vistas simuladas a 1920×1080, escala 1**:

- [Galería HTML interactiva](galeria/index.html) — filtros, búsqueda y ampliación con teclado.
- [Galería en PDF](galeria/MNTG-galeria.pdf) — 72 páginas, una vista por página.
- Capturas PNG individuales en `assets/screenshots/`.

Las capturas se generan desde el código actual con `qmltestrunner` en modo
offscreen y datos simulados fijos y coherentes (sin métricas aleatorias); no son
capturas de la sesión real de nadie. La vista de música usa la pista real
«Harder, Better, Faster, Stronger» de Daft Punk con su portada y letra, sin audio.
Usan
como fondo `assets/wallpaper/mntg-wallpaper.jpg` (*La novena ola*, de Ivan
Aivazovsky, dominio público), muestran el logotipo MNTG con monograma SVG en la
cabecera y los controles de la galería usan la fuente de iconos Phosphor incluida en
`assets/fonts`. Incluyen la vista `surface.png` de `test_surfaceShowcase`
(`quickshell/tst_preview.qml`), que comprueba la unión de paneles y OSD dentro
del Surface Engine.

## Regenerar

Requisitos: Qt 6 con `qmltestrunner` (paquete `qt6-declarative`), Pillow y,
opcionalmente, Chromium/Google Chrome para el PDF.

```sh
python3 tools/build_gallery.py          # actualiza assets/screenshots y docs/galeria/index.html
python3 tools/build_gallery.py --pdf    # además genera docs/galeria/MNTG-galeria.pdf
```

El script ejecuta las suites `tst_preview`, `tst_gallery`, `tst_settings`,
`tst_launcher`, `tst_displays`, `tst_connectivity`, `tst_notices` y
`tst_tray`, verifica que las 72 imágenes existan y midan 1920×1080, y solo
después reemplaza los assets. Las pruebas de humo se ejecutan con
`quickshell/preview.sh`.
