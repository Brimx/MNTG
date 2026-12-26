# Galería de vistas

[English](galeria.md)

La galería pública contiene **76 vistas simuladas a 1920×1080, escala 1**:

- [Galería HTML interactiva](https://github.com/Brimx/MNTG/tree/gallery) — filtros, búsqueda y ampliación con teclado.
- [Galería en PDF](https://github.com/Brimx/MNTG/releases/latest/download/MNTG-galeria.pdf) — 76 páginas, una vista por página.
- Capturas WebP individuales en la rama `gallery`.

La galería no se versiona en `main`: la rama `gallery` tiene un solo commit que
se reemplaza en cada versión, y el PDF se adjunta a cada una.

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
python3 tools/build_gallery.py          # escribe build/gallery y assets/preview.webp
python3 tools/build_gallery.py --pdf    # además genera el PDF
```

El script ejecuta las suites `tst_preview`, `tst_gallery`, `tst_settings`,
`tst_launcher`, `tst_displays`, `tst_connectivity`, `tst_notices` y
`tst_tray`, verifica que las 76 imágenes existan y midan 1920×1080, y solo
después reemplaza el resultado anterior. `tools/release.py` lo publica. Las pruebas de humo se ejecutan con
`quickshell/preview.sh`.
