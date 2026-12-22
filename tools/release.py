#!/usr/bin/python3
"""Publica la versión de VERSION como tag y GitHub Release de MNTG."""
import argparse
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent


def run(argv, check=True, capture=False):
    return subprocess.run(argv, cwd=ROOT, check=check, text=True,
                          capture_output=capture, stdout=subprocess.PIPE if capture else None,
                          stderr=subprocess.PIPE if capture else None)


def fail(message):
    print("release:", message, file=sys.stderr)
    raise SystemExit(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--notes", type=Path, help="Archivo de notas (por defecto docs/releases/<VERSION>.md)")
    parser.add_argument("--tag-only", action="store_true", help="Solo crear y subir el tag")
    parser.add_argument("--no-upload", action="store_true", help="No adjuntar el PDF de la galería")
    args = parser.parse_args()
    version = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+(?:[-.][A-Za-z0-9.]+)?", version):
        fail(f"VERSION inválida: {version!r}")
    tag = f"v{version}"
    if run(["git", "status", "--porcelain"], capture=True).stdout.strip():
        fail("El árbol de trabajo debe estar limpio antes de publicar.")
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
    pdf = ROOT / "docs" / "galeria" / "MNTG-galeria.pdf"
    current = run(["gh", "release", "view", tag], check=False, capture=True)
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
