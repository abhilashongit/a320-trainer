#!/usr/bin/env python3
"""Terrain for the ND's EGPWS picture, from the AWS Terrain Tiles (terrarium encoding; ETOPO1, SRTM, GMTED and others,
see their attribution page). Writes grey PNG tiles: 0 water, 255 no data, else feet = base + (value - 1) * step.

  world: 1.5 minutes of arc, tiles of 20 x 20 degrees; home: 0.25 minutes around Ljubljana.

    python3 make_terrain.py <folder for the source tiles> <output folder>

Source tiles that are not in the folder yet (z6/x_y.png, z9/x_y.png; 4,145 in all) are downloaded first.
"""
import json, math, os, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor
import cv2
import numpy as np

SRC, OUT = sys.argv[1:3]
os.makedirs(OUT, exist_ok=True)


def fetch(tile):
    zoom, x, y = tile
    path = f'{SRC}/z{zoom}/{x}_{y}.png'
    if not os.path.exists(path):
        url = f'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{zoom}/{x}/{y}.png'
        data = urllib.request.urlopen(url, timeout=60).read()
        with open(path, 'wb') as f:
            f.write(data)


for zoom in (6, 9):
    os.makedirs(f'{SRC}/z{zoom}', exist_ok=True)
with ThreadPoolExecutor(16) as pool:
    list(pool.map(fetch, [(6, x, y) for x in range(64) for y in range(64)] + [(9, x, y) for x in range(273, 280) for y in range(178, 185)]))


def mosaic(zoom, xs, ys):
    whole = np.zeros((len(ys) * 256, len(xs) * 256), np.float32)
    for j, y in enumerate(ys):
        for i, x in enumerate(xs):
            t = cv2.imread(f'{SRC}/z{zoom}/{x}_{y}.png', cv2.IMREAD_COLOR)
            if t is None:
                raise SystemExit(f'missing tile {zoom}/{x}/{y}')
            t = t.astype(np.float32)
            whole[j * 256:(j + 1) * 256, i * 256:(i + 1) * 256] = t[..., 2] * 256 + t[..., 1] + t[..., 0] / 256 - 32768
    return whole


def sample(whole, zoom, x0, y0, lats, lons):
    size = 256 * 2 ** zoom
    mx = ((lons + 180) / 360 * size - x0 * 256 - 0.5).astype(np.float32)
    r = np.radians(np.clip(lats, -85.05, 85.05))
    my = ((1 - np.arcsinh(np.tan(r)) / math.pi) / 2 * size - y0 * 256 - 0.5).astype(np.float32)
    # cv2.remap takes maps of at most 32767 a side, which this never reaches in one tile
    gx, gy = np.meshgrid(mx, my)
    return cv2.remap(whole, gx, gy, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)


def encode(metres, base, step):
    feet = metres * 3.28084
    v = np.clip(np.round((feet - base) / step) + 1, 1, 254)
    v[metres <= 0.5] = 0
    # the source gives the sea floor too, so land below sea level cannot be told from water and reads as water
    return v.astype(np.uint8)


index = {'source': 'AWS Terrain Tiles (terrarium)', 'tiles': []}
whole = mosaic(6, range(64), range(64))
total = 0
for lat in range(-90, 90, 20):
    for lon in range(-180, 180, 20):
        n = 800
        lats = lat + 20 - (np.arange(n) + 0.5) / 40
        lons = lon + (np.arange(n) + 0.5) / 40
        m = np.empty((n, n), np.float32)
        m[:] = sample(whole, 6, 0, 0, lats, lons)
        v = encode(m, -1500, 120)
        v[np.abs(lats) > 85, :] = 255
        if not v.any():
            continue                                    # nothing but sea
        name = f'w{lat:+d}{lon:+d}.png'.replace('+', 'p').replace('-', 'm')
        cv2.imwrite(f'{OUT}/{name}', v, [cv2.IMWRITE_PNG_COMPRESSION, 9])
        total += os.path.getsize(f'{OUT}/{name}')
        index['tiles'].append({'file': name, 'south': lat, 'west': lon, 'height': 20, 'width': 20, 'per': 40, 'base': -1500, 'step': 120})

xs = sorted({int(f.split('_')[0]) for f in os.listdir(f'{SRC}/z9')}); ys = sorted({int(f.split('_')[1][:-4]) for f in os.listdir(f'{SRC}/z9')})
whole = mosaic(9, xs, ys)
lats = 47.7 - (np.arange(720) + 0.5) / 240
lons = 12.5 + (np.arange(960) + 0.5) / 240
m = sample(whole, 9, xs[0], ys[0], lats, lons)
cv2.imwrite(f'{OUT}/home.png', encode(m, 0, 40), [cv2.IMWRITE_PNG_COMPRESSION, 9])
index['tiles'].insert(0, {'file': 'home.png', 'south': 44.7, 'west': 12.5, 'height': 3, 'width': 4, 'per': 240, 'base': 0, 'step': 40})
json.dump(index, open(f'{OUT}/index.json', 'w'), separators=(',', ':'))
at = lambda la, lo: m[int((47.7 - la) * 240), int((lo - 12.5) * 240)] * 3.28084
print('world', total // 1024, 'KB in', len(index['tiles']) - 1, 'tiles; home', os.path.getsize(f'{OUT}/home.png') // 1024, 'KB')
print('LJLJ', round(at(46.2237, 14.4576)), 'ft (published 1273);  Triglav', round(at(46.3783, 13.8367)), 'ft (9396)')
