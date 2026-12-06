#!/usr/bin/env python3
"""Draws the two pictures of water that the rain shaders lay on the window panes.

    python3 raintex.py <folder>

rain_beads.png  a square of glass 0.20 m across: drops sitting on it, from a third of a millimetre to 4 mm in radius
rain_flow.png   0.25 m across by 0.50 m down: water on the move in heavy rain, drawn-out drops and running threads

Both repeat without a seam. In each, red and green say where in its drop a point is (0.5 is the middle), blue how
deep the water is there (0 at the rim and outside it, 1 in the middle) and alpha is the drop's own random number.
"""
import sys

import numpy as np
from PIL import Image


class Sheet:
    def __init__(self, width, height):
        self.w, self.h = width, height
        self.r = np.full((height, width), 0.5, np.float32)
        self.g = np.full((height, width), 0.5, np.float32)
        self.b = np.zeros((height, width), np.float32)
        self.a = np.zeros((height, width), np.float32)

    def stamp(self, cx, cy, half_w, half_h, shape, phase):
        """shape(dx, dy) returns (qx, qy, distance), distance 1 on the rim; the patch wraps round the edges."""
        halo = 3
        x = np.arange(int(np.floor(cx - half_w - halo)), int(np.ceil(cx + half_w + halo)) + 1)
        y = np.arange(int(np.floor(cy - half_h - halo)), int(np.ceil(cy + half_h + halo)) + 1)
        gx, gy = np.meshgrid(x, y)
        qx, qy, d = shape((gx - cx).astype(np.float32), (gy - cy).astype(np.float32))
        depth = np.clip(1.0 - d, 0.0, 1.0)
        ix = np.mod(gx, self.w)
        iy = np.mod(gy, self.h)
        deeper = depth > self.b[iy, ix]
        # the drop's own number spreads a little past its rim, so that smaller copies of the picture keep it
        near = (d < 1.7) & (self.b[iy, ix] <= 0.0)
        mark = deeper | near
        self.a[iy[mark], ix[mark]] = phase
        self.r[iy[deeper], ix[deeper]] = np.clip(qx[deeper] * 0.5 + 0.5, 0, 1)
        self.g[iy[deeper], ix[deeper]] = np.clip(qy[deeper] * 0.5 + 0.5, 0, 1)
        self.b[iy[deeper], ix[deeper]] = depth[deeper]

    def save(self, path):
        rgba = np.stack([self.r, self.g, self.b, self.a], axis=-1)
        Image.fromarray(np.round(rgba * 255).astype(np.uint8), "RGBA").save(path, optimize=True)


def drop(rng, radius, stretch=1.0):
    """A bead: not quite round, the larger ones sagging a little under their own weight."""
    k = rng.integers(2, 5)
    turn = rng.uniform(0, 2 * np.pi)
    wobble = rng.uniform(0.03, 0.13)
    sag = min(radius / 60.0, 0.22)
    tall = stretch * rng.uniform(0.9, 1.18)

    def shape(dx, dy):
        qx = dx / radius
        qy = dy / (radius * tall)
        angle = np.arctan2(qy, qx)
        edge = 1.0 + wobble * np.sin(angle * k + turn) + sag * np.sin(angle)
        d = np.sqrt(qx * qx + qy * qy) / edge
        return qx / edge, qy / edge, d

    return shape, radius * 1.4, radius * tall * 1.5


def beads(path):
    size, metres = 1024, 0.20
    mm = size / (metres * 1000.0)
    rng = np.random.default_rng(320)
    sheet = Sheet(size, size)
    taken = []
    # largest first, so that the small ones fill the gaps between them
    for count, low, high in ((70, 2.4, 4.2), (520, 1.2, 2.4), (2100, 0.6, 1.2), (3600, 0.32, 0.6)):
        placed = tries = 0
        while placed < count and tries < count * 30:
            tries += 1
            radius = (low + (high - low) * rng.random() ** 1.6) * mm
            cx, cy = rng.uniform(0, size), rng.uniform(0, size)
            clash = False
            for ox, oy, other in taken:
                dx = (cx - ox + size / 2) % size - size / 2
                dy = (cy - oy + size / 2) % size - size / 2
                if dx * dx + dy * dy < (radius + other + 1.0) ** 2:
                    clash = True
                    break
            if clash:
                continue
            if radius > 0.55 * mm:
                taken.append((cx, cy, radius))
            shape, hw, hh = drop(rng, radius)
            sheet.stamp(cx, cy, hw, hh, shape, rng.random())
            placed += 1
    sheet.save(path)


def streak(rng, length, width):
    """A drop drawn out by the airflow and its own weight: a round head below, a tail thinning upwards."""
    lean = rng.uniform(-0.05, 0.05)
    bend = rng.uniform(0.0, 0.5) * width
    turn = rng.uniform(0, 2 * np.pi)
    half = length / 2.0

    def shape(dx, dy):
        t = np.clip(dy / half, -1.2, 1.2)                 # -1 the tail's end, +1 the head
        centre = lean * dy + bend * np.sin(t * 2.4 + turn)
        across = dx - centre
        wide = width * (0.30 + 0.70 * np.clip((t + 1.0) / 2.0, 0.0, 1.0) ** 1.5)
        qx = across / wide
        over = np.maximum(np.abs(dy) - (half - wide), 0.0) / wide
        d = np.sqrt(qx * qx + over * over)
        qy = np.where(t > 0.55, (t - 0.55) / 0.45, -0.15 * (1.0 - t))
        return qx, qy.astype(np.float32), d

    return shape, width * 2.0 + bend + abs(lean) * half, half + width


def thread(rng, width, height, period):
    """Water running the whole way down: it wanders, swells and thins, and joins up with itself."""
    waves = [(rng.integers(1, 4), rng.uniform(0, 2 * np.pi), rng.uniform(4, 14)),
             (rng.integers(5, 11), rng.uniform(0, 2 * np.pi), rng.uniform(1.5, 5)),
             (rng.integers(14, 28), rng.uniform(0, 2 * np.pi), rng.uniform(0.5, 1.8))]
    swell = [(rng.integers(3, 9), rng.uniform(0, 2 * np.pi)), (rng.integers(11, 23), rng.uniform(0, 2 * np.pi))]

    def shape(dx, dy):
        y = (dy + height / 2.0) / period * 2.0 * np.pi
        centre = sum(a * np.sin(n * y + p) for n, p, a in waves)
        wide = width * (0.75 + 0.35 * np.sin(swell[0][0] * y + swell[0][1]) + 0.22 * np.sin(swell[1][0] * y + swell[1][1]))
        qx = (dx - centre) / np.maximum(wide, 0.4)
        qy = 0.35 * np.cos(swell[1][0] * y + swell[1][1])
        return qx, qy.astype(np.float32), np.abs(qx)

    return shape


def flow(path):
    w, h = 512, 1024
    mm = w / 250.0
    rng = np.random.default_rng(321)
    sheet = Sheet(w, h)
    for _ in range(13):
        width = rng.uniform(0.7, 2.0) * mm
        sheet.stamp(rng.uniform(0, w), h / 2.0 - 0.5, 24 * mm + width, h / 2.0 - 3.5, thread(rng, width, h, h), rng.random())
    for count, long_low, long_high, wide_low, wide_high in ((90, 28, 75, 1.2, 2.3), (520, 10, 30, 0.8, 1.6),
                                                            (2300, 2.5, 9, 0.45, 1.0)):
        for _ in range(count):
            shape, hw, hh = streak(rng, rng.uniform(long_low, long_high) * mm, rng.uniform(wide_low, wide_high) * mm)
            sheet.stamp(rng.uniform(0, w), rng.uniform(0, h), hw, hh, shape, rng.random())
    sheet.save(path)


if __name__ == "__main__":
    folder = sys.argv[1] if len(sys.argv) > 1 else "."
    beads(f"{folder}/rain_beads.png")
    flow(f"{folder}/rain_flow.png")
