"""Ensayo sin escrituras. Usar una miniatura local RGB como entrada."""
import sys
from materialyoucolor.quantize import ImageQuantizeCelebi
from materialyoucolor.hct import Hct

def luminance(rgb):
    s = [(rgb >> shift & 255) / 255 for shift in (16, 8, 0)]
    return sum(w * (c/12.92 if c <= .04045 else ((c+.055)/1.055)**2.4)
               for w, c in zip((.2126, .7152, .0722), s))

def contrast(a,b):
    x,y = sorted([luminance(a),luminance(b)])
    return (y+.05)/(x+.05)

def accent(colors):
    # Evitar que un único píxel cromático tiña un fondo neutro.
    total = sum(colors.values())
    eligible = []
    for rgb,n in colors.items():
        h = Hct.from_int(rgb)
        if h.chroma >= 20 and 20 <= h.tone <= 85 and n >= total*.005:
            eligible.append((n*min(60,h.chroma),rgb))
    if not eligible:
        return None,0x4f8bff
    seed = max(eligible)[1]
    h = Hct.from_int(seed)
    h.chroma = min(h.chroma,60)
    h.tone = 68
    return seed & 0xffffff,h.to_int() & 0xffffff

if __name__ == '__main__':
    assert accent({0xff000000:100})[0] is None
    assert accent({0xffffffff:1000,0xff00ff00:1})[0] is None
    for path in sys.argv[1:]:
        colors=ImageQuantizeCelebi(path,1,128)
        seed,c=accent(colors)
        ratios=[contrast(c,b) for b in (0x080808,0x111118,0x06101f)]
        print('muestras',sum(colors.values()),'dominante',max(colors.values())/sum(colors.values()),
              'semilla',hex(seed) if seed is not None else 'Sala','acento',hex(c),'contrastes',ratios)
        assert min(ratios)>=4.5
