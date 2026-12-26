# View Gallery

[Español](galeria.es.md)

The public gallery contains **76 simulated 1920×1080 views at scale 1**:

- [Interactive HTML gallery](https://github.com/Brimx/MNTG/tree/gallery) — filters, search, and keyboard zoom; download the branch and open `index.html`.
- [PDF gallery](https://github.com/Brimx/MNTG/releases/latest/download/MNTG-galeria.pdf) — 76 pages, one view per page.
- Individual WebP screenshots in the `gallery` branch.

The gallery is not versioned in `main`: the `gallery` branch holds a single
commit that is replaced on every release, and the PDF is attached to each one.

Screenshots are generated from the current code with `qmltestrunner` in
offscreen mode and fixed, coherent simulated data (no random metrics); they are
not captures of anyone's real session. The music view uses Daft Punk's actual
track "Harder, Better, Faster, Stronger" with its cover and lyrics, without
audio. They use `assets/wallpaper/mntg-wallpaper.jpg` (*The Ninth Wave*, by
Ivan Aivazovsky, public domain) as their background, display the MNTG logo with
its SVG monogram in the header, and the gallery controls use the Phosphor icon
font included in `assets/fonts`. They include the `surface.png` view from
`test_surfaceShowcase` (`quickshell/tst_preview.qml`), which verifies panel and
OSD joining inside the Surface Engine.

## Regenerate

Requirements: Qt 6 with `qmltestrunner` (`qt6-declarative` package), Pillow,
and optionally Chromium/Google Chrome for the PDF.

```sh
python3 tools/build_gallery.py          # writes build/gallery and assets/preview.webp
python3 tools/build_gallery.py --pdf    # also generates the PDF
```

The script runs the `tst_preview`, `tst_gallery`, `tst_settings`,
`tst_launcher`, `tst_displays`, `tst_connectivity`, `tst_notices`, and
`tst_tray` suites, verifies that all 76 images exist and measure 1920×1080, and
only then replaces the previous output. `tools/release.py` publishes the result. Smoke tests are run with
`quickshell/preview.sh`.
