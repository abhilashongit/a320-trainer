"""Draws the registration plate: VT-IFZ and IM-IN in the lettering of the model's own decal."""
from PIL import Image, ImageDraw
import sys
SOURCE, OUT = sys.argv[1], sys.argv[2]
K = 8                                   # drawn larger, then reduced, for smooth edges
# all measures below are for a decal picture 1024 pixels wide; a larger picture scales them
S = Image.open(SOURCE).width / 1024
def px(v):
    return round(v * S)
STROKE, TOP, BOTTOM, DASH = 11.0, 66.5, 131.5, 109.5
# glyph: width between stroke centres, and its strokes in (px across, share of the height down)
GLYPHS = {
    "V": (39, [[(0, 0), (19.5, 1), (39, 0)]]),
    "T": (32, [[(0, 0), (32, 0)], [(16, 0), (16, 1)]]),
    "I": (0, [[(0, 0), (0, 1)]]),
    "F": (28, [[(28, 0), (0, 0), (0, 1)], [(0, 0.49), (24, 0.49)]]),
    "Z": (31, [[(1, 0), (31, 0), (0, 1), (31, 1)]]),
    "M": (37, [[(0, 1), (0, 0), (18.5, 0.62), (37, 0), (37, 1)]]),
    "N": (31, [[(0, 1), (0, 0), (31, 1), (31, 0)]]),
    "-": (13, None),
}
crop = Image.open(SOURCE).convert("RGBA").crop((0, px(868), px(737), px(1024)))
alpha = crop.getchannel("A")
# the old registration and code go; the small labels above them and the bar between them stay
for box in ((30, 48, 414, 156), (436, 48, 720, 156)):
    alpha.paste(0, tuple(px(v) for v in box))
big = Image.new("L", (crop.width * K, crop.height * K), 0)
Z = K * S
pen = ImageDraw.Draw(big)

def stroke(points, width=STROKE):
    r = width / 2 * Z
    pts = [(x * Z, y * Z) for x, y in points]
    for a, b in zip(pts, pts[1:]):
        pen.line([a, b], fill=255, width=round(width * Z))
    for x, y in pts:
        pen.ellipse([x - r, y - r, x + r, y + r], fill=255)

def write(text, centre, gaps):
    widths = [GLYPHS[c][0] + STROKE for c in text]
    x = centre - (sum(widths) + sum(gaps)) / 2
    for i, c in enumerate(text):
        w, strokes = GLYPHS[c]
        left = x + STROKE / 2
        if strokes is None:
            stroke([(left, DASH), (left + w, DASH)], 12.0)
        else:
            for s in strokes:
                stroke([(left + px, TOP + py * (BOTTOM - TOP)) for px, py in s])
        x += widths[i] + (gaps[i] if i < len(gaps) else 0)

write("VT-IFZ", 224, [9, 12, 12, 15, 14])
write("IM-IN", 564, [13, 11, 11, 13])
small = big.resize(crop.size, Image.LANCZOS)
from PIL import ImageChops
alpha = ImageChops.lighter(alpha, small)
plate = Image.new("RGBA", crop.size, (255, 255, 255, 0))
plate.putalpha(alpha)
plate.save(OUT, optimize=True)
