"""Genera el catálogo empaquetado a partir de Unicode, CLDR y JetBrainsMono Nerd Font.

Uso: python sesion/build_emoji_index.py /ruta/emoji-test.txt
Lee las anotaciones CLDR de Speech Dispatcher y la fuente instalada en /usr/share.
Unicode Emoji 17.0: https://www.unicode.org/Public/17.0.0/emoji/emoji-test.txt
Nerd Fonts: https://github.com/ryanoasis/nerd-fonts
"""
import argparse
import gzip
import json
from pathlib import Path
import re

from fontTools.ttLib import TTFont


GROUPS = {
    "Smileys & Emotion": (0, "Caras y emociones"),
    "People & Body": (1, "Personas y cuerpo"),
    "Animals & Nature": (2, "Animales y naturaleza"),
    "Food & Drink": (3, "Comida y bebida"),
    "Travel & Places": (4, "Viajes y lugares"),
    "Activities": (5, "Actividades"),
    "Objects": (6, "Objetos"),
    "Symbols": (7, "Símbolos emoji"),
    "Flags": (8, "Banderas"),
    "Component": (9, "Componentes"),
}
LOCALE_ROOT = Path("/usr/share/speech-dispatcher/locale")
NERD_FONT = Path("/usr/share/fonts/TTF/JetBrainsMonoNerdFontMono-Regular.ttf")
FONT_FAMILY = "JetBrainsMono Nerd Font Mono"
NERD_NAMES = {
    "cod": "Codicons", "dev": "Devicons", "fa": "Font Awesome",
    "fae": "Font Awesome Extension", "iec": "IEC", "linux": "Linux",
    "md": "Material Design", "oct": "Octicons", "pl": "Powerline",
    "ple": "Powerline Extra", "pom": "Pomicons", "seti": "Seti UI",
    "weather": "Weather Icons",
}


def annotations(language):
    path = LOCALE_ROOT / language / "emojis.dic"
    result = {}
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        char, separator, fields = line.partition("\t")
        if separator and char and not char.startswith("#"):
            result.setdefault(without_presentation(char), fields.split("\t", 1)[0])
    return result


def without_presentation(char):
    return char.replace("\ufe0f", "")


def emoji_entries(source, spanish, english):
    entries = []
    for line in source.read_text(encoding="utf-8").splitlines():
        if line.startswith("# group: "):
            group = GROUPS[line.removeprefix("# group: ")][0]
        elif line.startswith("# subgroup: "):
            subgroup = line.removeprefix("# subgroup: ").replace("-", " ")
        elif line and not line.startswith("#"):
            points, detail = line.split(";", 1)
            status, description = detail.split("#", 1)
            if status.strip() not in {"fully-qualified", "component"}:
                continue
            char = "".join(chr(int(point, 16)) for point in points.split())
            name = re.sub(r"^\S+\s+(?:E[\d.]+\s+)?", "", description.strip())
            key = without_presentation(char)
            label = spanish.get(key) or english.get(key) or name
            tags = " ".join(dict.fromkeys(word for word in (name, subgroup) if word != label))
            entries.append((char, label, tags, group))
    return entries


def nerd_entries():
    with TTFont(NERD_FONT) as font:
        mapping = font.getBestCmap()
    for point, name in sorted(mapping.items(), key=lambda pair: pair[1]):
        prefix, separator, description = name.partition("-")
        private_use = 0xE000 <= point <= 0xF8FF or 0xF0000 <= point <= 0x10FFFD
        if separator and (private_use or prefix == "iec"):
            label = description.replace("_", " ")
            tags = " ".join(part for part in (prefix, NERD_NAMES.get(prefix, "")) if part)
            yield chr(point), label, tags, 10


def build(source):
    spanish = annotations("es")
    english = annotations("en")
    emoji = emoji_entries(source, spanish, english)
    keys = {without_presentation(char) for char, _, _, _ in emoji}
    glyphs = list(nerd_entries())
    keys.update(char for char, _, _, _ in glyphs)
    symbols = [(char, spanish.get(char) or name, name if char in spanish else "", 11)
               for char, name in english.items() if char not in keys and len(char) == 1]
    groups = [{"id": ident, "name": label, "font": "Noto Color Emoji"}
              for ident, label in sorted(GROUPS.values())]
    groups.extend([{"id": 10, "name": "Iconos Nerd", "font": FONT_FAMILY},
                   {"id": 11, "name": "Símbolos de texto", "font": ""}])
    return {
        "groups": groups,
        "items": [{"c": char, "label": label, "tags": tags, "g": group, "o": order}
                  for order, (char, label, tags, group) in enumerate(emoji + glyphs + symbols)],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("emoji_test", type=Path)
    parser.add_argument("--output", type=Path,
                        default=Path(__file__).with_name("emoji-categorized.json.gz"))
    args = parser.parse_args()
    catalog = json.dumps(build(args.emoji_test), ensure_ascii=False, separators=(",", ":"))
    args.output.write_bytes(gzip.compress(catalog.encode("utf-8"), mtime=0))


if __name__ == "__main__":
    main()
