#!/usr/bin/python3
"""Publica la versión de VERSION: tag, GitHub Release con PDF y rama `gallery`."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent


def run(argv, check=True, capture=False):
    if capture:
        return subprocess.run(argv, cwd=ROOT, check=check, text=True, capture_output=True)
    return subprocess.run(argv, cwd=ROOT, check=check, text=True)


def fail(message):
    print("release:", message, file=sys.stderr)
    raise SystemExit(1)


def push_gallery(folder, version):
    """Sube la galería como único commit de la rama `gallery`, sin tocar el árbol de trabajo."""
    with tempfile.TemporaryDirectory(prefix="mntg-index-") as tmp:
        env = dict(os.environ, GIT_INDEX_FILE=str(Path(tmp) / "index"))

        def git(*argv, text=None):
            return subprocess.run(["git", *argv], cwd=ROOT, env=env, input=text, check=True,
                                  text=True, stdout=subprocess.PIPE).stdout.strip()

        for path in sorted(folder.rglob("*")):
            if path.is_file() and path.suffix != ".pdf":
                blob = git("hash-object", "-w", "--no-filters", str(path))
                git("update-index", "--add", "--cacheinfo", f"100644,{blob},{path.relative_to(folder)}")
        commit = git("commit-tree", git("write-tree"), text=f"Galería de MNTG {version}\n")
    # Forzado a propósito: la rama nunca acumula historial.
    run(["git", "push", "--force", "origin", f"{commit}:refs/heads/gallery"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--notes", type=Path, help="Archivo de notas (por defecto docs/releases/<VERSION>.md)")
    parser.add_argument("--tag-only", action="store_true", help="Solo crear y subir el tag")
    parser.add_argument("--no-upload", action="store_true", help="No publicar la galería ni adjuntar su PDF")
    args = parser.parse_args()
    version = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+(?:[-.][A-Za-z0-9.]+)?", version):
        fail(f"VERSION inválida: {version!r}")
    tag = f"v{version}"
    if run(["git", "status", "--porcelain"], capture=True).stdout.strip():
        fail("El árbol de trabajo debe estar limpio antes de publicar.")
    gallery = ROOT / "build" / "gallery"
    pdf = gallery / "MNTG-galeria.pdf"
    if not (args.tag_only or args.no_upload) and not (
            pdf.is_file() and (gallery / "README.md").is_file()
            and (gallery / "README.md").read_text(encoding="utf-8").startswith(f"# MNTG {version} ")):
        fail("Falta la galería de esta versión: python3 tools/build_gallery.py --pdf")
    existing = run(["git", "rev-parse", "--verify", f"refs/tags/{tag}"], check=False, capture=True)
    if existing.returncode:
        run(["git", "tag", "-a", tag, "-m", f"MNTG {version}"])
        print("Tag creado:", tag)
    else:
        print("Tag existente:", tag)
    run(["git", "push", "origin", "HEAD:main"])
    run(["git", "push", "origin", tag])
    if args.tag_only:
        return 0
    notes = (args.notes if args.notes else ROOT / "docs" / "releases" / f"{version}.md").resolve()
    if not notes.is_file():
        fail(f"Faltan notas de versión: {notes} (crea docs/releases/{version}.md)")
    if not args.no_upload:
        push_gallery(gallery, version)
    # El workflow crea la release al recibir el tag; aquí se espera para no duplicarla.
    for _ in range(30):
        current = run(["gh", "release", "view", tag], check=False, capture=True)
        if current.returncode == 0:
            break
        time.sleep(3)
    if current.returncode == 0:
        run(["gh", "release", "edit", tag, "--title", f"MNTG {version}", "--notes-file", str(notes)])
        if pdf.is_file() and not args.no_upload:
            run(["gh", "release", "upload", tag, str(pdf), "--clobber"])
    else:
        command = ["gh", "release", "create", tag, "--title", f"MNTG {version}",
                   "--notes-file", str(notes), "--verify-tag"]
        if pdf.is_file() and not args.no_upload:
            command.append(str(pdf))
        run(command)
    url = run(["gh", "release", "view", tag, "--json", "url", "--jq", ".url"], capture=True).stdout.strip()
    print("Release:", url)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
