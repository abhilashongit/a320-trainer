#!/usr/bin/env python3
"""Draws the trainer's own display font ("Trainer EIS") and writes TrainerEIS.ttf.

Every glyph is a set of centre lines on a 54 x 90 grid (y down, cap height 90 plus the stroke), drawn for this
project after photographs of real A320 displays; nothing is taken from another font file. The strokes get round
ends, as the displays draw them. Advance width, cap height and left edge match the font FlyByWire's pages were laid
out with, so that a page can change fonts without anything moving.

    python3 make_font.py <out.ttf> [<glyphs.ts>]
"""
import sys
import pathops
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path

EM, ADVANCE, CAP, LEFT = 4096, 2568, 3112, 119
STROKE = 10.4                              # a ninth of the height, measured on the photographs
SCALE = CAP / (90 + STROKE)

BOWL_0 = 'M27 0C43 0 54 11 54 28L54 62C54 79 43 90 27 90C11 90 0 79 0 62L0 28C0 11 11 0 27 0Z'
ROUND_O = 'M20 0L34 0C47 0 54 8 54 22L54 68C54 82 47 90 34 90L20 90C7 90 0 82 0 68L0 22C0 8 7 0 20 0Z'
P = 'M0 90L0 0L30 0C45 0 54 9 54 24C54 39 45 48 30 48L0 48'
G = {
    '0': BOWL_0, 'O': ROUND_O, 'Q': ROUND_O + 'M33 66L55 92',
    '1': 'M7 17L26 0L26 90M5 90L47 90',
    '2': 'M2 21C4 7 14 0 27 0C43 0 53 9 53 23C53 34 46 42 34 49L16 60C5 67 1 75 1 90L54 90',
    '3': 'M2 15C7 5 16 0 27 0C42 0 51 9 51 22C51 35 42 43 28 43L19 43M28 43C44 43 54 52 54 66C54 81 43 90 27 90C14 90 5 85 0 75',
    '4': 'M40 90L40 0L0 63L54 63',
    '5': 'M50 0L7 0L4 39C10 34 18 32 27 32C44 32 54 43 54 60C54 78 43 90 26 90C13 90 5 85 0 76',
    '6': 'M50 10C45 3 38 0 29 0C10 0 0 14 0 40L0 62C0 80 11 90 27 90C43 90 54 79 54 63C54 47 43 37 27 37C13 37 3 45 0 57',
    '7': 'M0 0L54 0L21 90',
    '8': 'M27 42C13 42 4 34 4 21C4 8 13 0 27 0C41 0 50 8 50 21C50 34 41 42 27 42C11 42 0 51 0 66C0 81 11 90 27 90C43 90 54 81 54 66C54 51 43 42 27 42Z',
    '9': 'M4 80C9 87 16 90 25 90C44 90 54 76 54 50L54 28C54 10 43 0 27 0C11 0 0 11 0 27C0 43 11 53 27 53C41 53 51 45 54 33',
    'A': 'M0 90L3 65L27 0L51 65L54 90M4 62L50 62',
    'B': 'M30 42L0 42M0 0L30 0C43 0 50 9 50 21C50 34 43 42 30 42C45 42 54 51 54 66C54 81 45 90 30 90L0 90Z',
    'C': 'M54 19C50 6 41 0 29 0C11 0 0 13 0 33L0 57C0 77 11 90 29 90C41 90 50 84 54 71',
    'D': 'M0 0L26 0C44 0 54 12 54 32L54 58C54 78 44 90 26 90L0 90Z',
    'E': 'M54 0L0 0L0 90L54 90M0 43L40 43', 'F': 'M54 0L0 0L0 90M0 43L40 43',
    'G': 'M53 18C49 6 41 0 29 0C11 0 0 13 0 33L0 57C0 77 11 90 29 90C40 90 49 86 54 79L54 50L31 50',
    'H': 'M0 0L0 90M54 0L54 90M0 43L54 43', 'I': 'M6 0L48 0M27 0L27 90M6 90L48 90',
    'J': 'M54 0L54 62C54 80 44 90 28 90C13 90 3 81 0 66', 'K': 'M0 0L0 90M53 0L0 56M18 37L54 90', 'L': 'M0 0L0 90L54 90',
    'M': 'M0 90L0 0L27 44L54 0L54 90', 'N': 'M0 90L0 0L54 90L54 0', 'P': P, 'R': P + 'M30 48L54 90',
    'S': 'M52 17C47 5 38 0 27 0C12 0 2 8 2 21C2 34 12 39 27 43C43 47 54 53 54 67C54 81 43 90 27 90C14 90 5 84 0 72',
    'T': 'M0 0L54 0M27 0L27 90', 'U': 'M0 0L0 60C0 79 11 90 27 90C43 90 54 79 54 60L54 0', 'V': 'M0 0L27 90L54 0',
    'W': 'M0 0L10 90L27 38L44 90L54 0', 'X': 'M0 0L54 90M54 0L0 90', 'Y': 'M0 0L27 44L54 0M27 44L27 90', 'Z': 'M0 0L54 0L0 90L54 90',
    '+': 'M3 47L51 47M27 23L27 71', '-': 'M4 47L50 47', '\u2212': 'M4 47L50 47', '/': 'M0 90L54 0', '\\': 'M0 0L54 90',
    '=': 'M4 34L50 34M4 58L50 58', '*': 'M27 21L27 69M7 33L47 57M47 33L7 57', '\'': 'M27 0L27 22', '"': 'M18 0L18 22M36 0L36 22',
    '(': 'M38 0C24 12 18 26 18 45C18 64 24 78 38 90', ')': 'M16 0C30 12 36 26 36 45C36 64 30 78 16 90',
    '[': 'M38 0L18 0L18 90L38 90', ']': 'M16 0L36 0L36 90L16 90', '<': 'M50 8L4 45L50 82', '>': 'M4 8L50 45L4 82',
    '%': 'M2 90L52 0M10 1A10 10 0 1 1 9.9 1ZM44 69A10 10 0 1 1 43.9 69Z', '\u00b0': 'M40 -4A11 11 0 1 1 39.9 -4Z',
    '&': 'M54 90L16 32C9 21 14 0 27 0C41 0 45 19 34 30L12 49C-6 65 3 90 23 90C39 90 50 77 52 58',
    '?': 'M2 19C5 6 14 0 27 0C43 0 53 9 53 23C53 41 27 40 27 62', '!': 'M27 0L27 62', '_': 'M0 90L54 90',
    '\u25a1': 'M0 10L58 10L58 88L0 88Z', '\u25af': 'M0 0L54 0L54 90L0 90Z', '\u25c7': 'M29 0L58 45L29 90L0 45Z',
    's': 'M44 33C40 28 32 26 25 26C13 26 6 31 6 40C6 49 14 52 26 55C39 58 46 62 46 72C46 84 37 90 25 90C14 90 6 86 2 79',
}
DOTS = {'.': [(30, 87)], ':': [(27, 28), (27, 72)], '|': [(27, 46), (27, 87)], ',': [(30, 87)], '?': [(27, 87)], '!': [(27, 87)], ';': [(27, 28), (27, 72)]}
G[','] = 'M30 88L22 102'
G[';'] = 'M27 73L19 88'
DOT = 8.2                                  # radius: a dot reads a little heavier than a line


def outline(char):
    shape = pathops.Path()
    if char in G:
        line = pathops.Path()
        parse_path(G[char], line.getPen(glyphSet=None))
        line.stroke(STROKE, pathops.LineCap.ROUND_CAP, pathops.LineJoin.ROUND_JOIN, 4)
        line.convertConicsToQuads(0.05)
        line.simplify(fix_winding=True, keep_starting_points=False)
        shape.addPath(line) if hasattr(shape, 'addPath') else line.draw(shape.getPen(glyphSet=None))
    for x, y in DOTS.get(char, []):
        k, r = 0.5523, DOT
        parse_path(f'M{x-r} {y}C{x-r} {y-k*r} {x-k*r} {y-r} {x} {y-r}C{x+k*r} {y-r} {x+r} {y-k*r} {x+r} {y}'
                   f'C{x+r} {y+k*r} {x+k*r} {y+r} {x} {y+r}C{x-k*r} {y+r} {x-r} {y+k*r} {x-r} {y}Z', shape.getPen(glyphSet=None))
    shape.simplify(fix_winding=True)
    pen = TTGlyphPen(None)
    # font units: y up, the lower edge of the strokes on the base line
    move = (SCALE, 0, 0, -SCALE, LEFT + STROKE / 2 * SCALE, (90 + STROKE / 2) * SCALE)
    shape.draw(TransformPen(Cu2QuPen(pen, max_err=2.0, reverse_direction=True), move))
    return pen.glyph()


def typescript(out):
    """The same centre lines for the canvas displays, moved so that the foot of the ink is y = 0."""
    import re

    def shift(d):
        parts, result = re.findall(r'[A-Za-z]|-?[0-9.]+', d), []
        index, letter = 0, ''
        for part in parts:
            if part.isalpha():
                letter, index = part, 0
                result.append(part)
                continue
            value = float(part)
            # only whole coordinate pairs in capitals move; arcs carry their point in the last two numbers
            if letter == 'A':
                value -= 95.2 if index % 7 == 6 else 0
            elif letter in 'MLC' and index % 2 == 1:
                value -= 95.2
            index += 1
            result.append(f'{value:.2f}'.rstrip('0').rstrip('.'))
        return re.sub(r' ?([A-Za-z]) ?', r'\1', ' '.join(result))

    lines = ['// SPDX-License-Identifier: GPL-3.0', '// Written by tools/make_font.py: do not edit by hand.',
             '// Centre lines of the display font drawn for this project. One unit is 1/100.4 of the height of a capital.', '',
             f'export const UNIT = {90 + STROKE};', f'export const STROKE = {STROKE};', f'export const ADVANCE = {ADVANCE / SCALE:.3f};',
             f'export const INK_LEFT = {-STROKE / 2};', f'export const INK_RIGHT = {54 + STROKE / 2};', 'export const CENTRE = 27;', '',
             'export const GLYPHS: Record<string, string> = {']
    for char in sorted(set(G) | set(DOTS)):
        r = DOT - STROKE / 2
        dots = ''.join(f'M{x - r} {y}A{r} {r} 0 1 0 {x + r} {y}A{r} {r} 0 1 0 {x - r} {y}' for x, y in DOTS.get(char, []))
        lines.append(f'  {char.replace(chr(92), chr(92) * 2).replace(chr(39), chr(92) + chr(39))!s:>0}'.replace('  ', "  '", 1) + f"': '{shift(G.get(char, '') + dots)}',")
    open(out, 'w').write('\n'.join(lines) + '\n};\n')


def main(out):
    chars = sorted(set(G) | set(DOTS))
    names = {c: f'uni{ord(c):04X}' for c in chars}
    empty = TTGlyphPen(None).glyph()
    # as in the page's earlier font, a character without a drawing is an empty cell, not a box
    blank = [u for u in [*range(0x20, 0x17a)] if chr(u) not in names]
    order = ['.notdef', 'blank', *names.values()]
    fb = FontBuilder(EM, isTTF=True)
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap({**{u: 'blank' for u in blank}, **{ord(c): n for c, n in names.items()}})
    fb.setupGlyf({'.notdef': empty, 'blank': empty, **{names[c]: outline(c) for c in chars}})
    table = fb.font['glyf']
    fb.setupHorizontalMetrics({n: (ADVANCE, getattr(table[n], 'xMin', 0) if table[n].numberOfContours else 0) for n in order})
    fb.setupHorizontalHeader(ascent=3287, descent=-3, lineGap=369)
    fb.setupNameTable({'familyName': 'Trainer EIS', 'styleName': 'Regular', 'uniqueFontIdentifier': 'Trainer EIS 1.0',
                       'fullName': 'Trainer EIS', 'psName': 'TrainerEIS-Regular', 'version': 'Version 1.000',
                       'copyright': 'A320 Trainer project. GPL-3.0.'})
    fb.setupOS2(sTypoAscender=3276, sTypoDescender=-820, usWinAscent=3287, usWinDescent=3, sTypoLineGap=369, sCapHeight=CAP)
    fb.setupPost(isFixedPitch=1)
    fb.save(out)
    print(out, len(chars), 'glyphs')


if __name__ == '__main__':
    main(sys.argv[1])
    if len(sys.argv) > 2:
        typescript(sys.argv[2])
