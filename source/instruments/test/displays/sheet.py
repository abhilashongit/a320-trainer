"""Contact sheets of a folder of state pictures: sheet.py <states module> <folder> <out prefix> [columns] [rows] [size]"""
import importlib, sys
from PIL import Image, ImageDraw, ImageFont
mod, folder, out = sys.argv[1:4]
cols, rows, size = [int(x) for x in (sys.argv[4:7] + ['5', '3', '460'][len(sys.argv) - 4:])]
S = importlib.import_module(mod).S
font = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', 17)
import os
items = [(s[0], f'{folder}/{i:02d}.png') for i, s in enumerate(S) if os.path.exists(f'{folder}/{i:02d}.png')]
for p in range(0, len(items), cols * rows):
    page = items[p:p + cols * rows]
    im = Image.new('RGB', (cols * (size + 10) + 10, ((len(page) - 1) // cols + 1) * (size + 36) + 10), (58, 62, 70)); d = ImageDraw.Draw(im)
    for i, (t, f) in enumerate(page):
        x, y = 10 + i % cols * (size + 10), 10 + i // cols * (size + 36)
        im.paste(Image.open(f).convert('RGB').resize((size, size), Image.LANCZOS), (x, y)); d.text((x + 2, y + size + 3), t, font=font, fill='white')
    im.save(f'{out}{p // (cols * rows)}.png'); print(f'{out}{p // (cols * rows)}.png', im.size)
