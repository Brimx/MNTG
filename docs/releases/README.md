# MNTG Releases

[Español](README.es.md)

Each version uses `VERSION`, a `vX.Y.Z` tag, and a notes file at
`docs/releases/X.Y.Z.md`.

## Publish a release

1. Update `VERSION` (for example `0.1.1`).
2. Create `docs/releases/0.1.1.md` with the release notes.
3. Commit on `main`.
4. Run:

```sh
python3 tools/release.py
```

The script checks that the tree is clean, creates the `vX.Y.Z` tag if it does
not exist, pushes `main` and the tag, creates or updates the GitHub Release,
and attaches `docs/galeria/MNTG-galeria.pdf`.

Alternatively, the `.github/workflows/release.yml` workflow automatically
publishes or updates the release when a `v*` tag is pushed, using
`docs/releases/<VERSION>.md` if it exists or GitHub's automatic notes
otherwise.
