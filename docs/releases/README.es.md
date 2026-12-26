# Releases de MNTG

[English](README.md)

Cada versión usa `VERSION`, un tag `vX.Y.Z` y un archivo de notas en
`docs/releases/X.Y.Z.md`.

## Publicar una versión

1. Actualiza `VERSION` (por ejemplo `0.1.1`).
2. Crea `docs/releases/0.1.1.md` con las notas de la versión.
3. Genera la galería: `python3 tools/build_gallery.py --pdf`.
4. Haz commit en `main`.
5. Ejecuta:

```sh
python3 tools/release.py
```

El script comprueba que el árbol esté limpio, crea el tag `vX.Y.Z` si no
existe, sube `main` y el tag, reemplaza la rama `gallery`, crea o actualiza la
GitHub Release y adjunta el PDF de la galería.

Como alternativa, el workflow `.github/workflows/release.yml` publica o
actualiza automáticamente la release cuando se empuja un tag `v*`, usando
`docs/releases/<VERSION>.md` si existe o las notas automáticas de GitHub. No adjunta el PDF, que no se versiona.
