#!/usr/bin/python3
"""Genera el logotipo horizontal de MNTG: logo Sala + palabra MNTG."""
from pathlib import Path
import subprocess
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parent.parent
BRAND = ROOT / "assets" / "brand"
FONT = ROOT / "assets" / "fonts" / "StackSansHeadline-Bold.ttf"


def wordmark(text="MNTG"):
    font = TTFont(FONT)
    glyphs = font.getGlyphSet()
    cmap = font.getBestCmap()
    hmtx = font["hmtx"]
    x = 0.0
    commands = []
    for char in text:
        name = cmap[ord(char)]
        pen = SVGPathPen(glyphs)
        glyphs[name].draw(pen)
        if pen.getCommands():
            commands.append(f'<path transform="translate({x:.2f} 0) scale(1 -1)" d="{pen.getCommands()}"/>')
        x += hmtx[name][0]
    return "".join(commands), x


def main():
    icon = (BRAND / "logo-sala.svg").read_text(encoding="utf-8")
    start = icon.index('<g id="fondo"')
    end = icon.index('<metadata>')
    icon_groups = icon[start:end]
    paths, width_units = wordmark()
    # El icono ocupa 512x512; la palabra se centra ópticamente a su derecha.
    height = 512
    scale = 0.34
    text_height = 1024 * scale
    baseline = (height + text_height) / 2 - 24
    gap = 58
    text_x = 512 + gap
    total_width = int(text_x + width_units * scale + 16)
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape" width="{total_width}" height="{height}" viewBox="0 0 {total_width} {height}">
<title>MNTG</title>
<rect id="fondo-logotipo" width="{total_width}" height="{height}" fill="#ffffff"/>
<g id="icono-sala">{icon_groups}</g>
<g id="palabra" fill="#111118" transform="translate({text_x:.2f} {baseline:.2f}) scale({scale})">{paths}</g>
</svg>
'''
    target = BRAND / "logo-mntg.svg"
    target.write_text(svg, encoding="utf-8")
    subprocess.run(["rsvg-convert", "-w", "1024", "-o", str(BRAND / "logo-mntg.png"), str(target)], check=True)
    print(target, BRAND / "logo-mntg.png")


if __name__ == "__main__":
    main()
