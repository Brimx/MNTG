# MNTG Releases

[Español](README.es.md)

Each version uses `VERSION`, a `vX.Y.Z` tag, and a notes file at
`docs/releases/X.Y.Z.md`.

## Publish a release

1. Update `VERSION` (for example `0.1.1`).
2. Create `docs/releases/0.1.1.md` with the release notes.
3. Build the gallery: `python3 tools/build_gallery.py --pdf`.
4. Commit on `main`.
5. Run:

```sh
python3 tools/release.py
```

The script checks that the tree is clean, creates the `vX.Y.Z` tag if it does
not exist, pushes `main` and the tag, replaces the `gallery` branch,
creates or updates the GitHub Release, and attaches the gallery PDF.

Alternatively, the `.github/workflows/release.yml` workflow automatically
publishes or updates the release when a `v*` tag is pushed, using
`docs/releases/<VERSION>.md` if it exists or GitHub's automatic notes
otherwise. It does not attach the PDF, which is not versioned.
