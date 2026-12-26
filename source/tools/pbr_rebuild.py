#!/usr/bin/env python3
"""Rebuilds the relief and roughness of the cockpit's large surfaces from the model itself.

FlyByWire's normal maps for these sheets are close to flat. Here new ones are made from
  * the model's hard edges and open edges, drawn into each sheet where they truly lie (rounded corners, seams),
  * small dark marks in the albedo (screw heads' slots, joint lines) and dark creases in the ambient occlusion,
all at real size (millimetres per texel is measured on the mesh), and laid over the original map.
Roughness keeps each sheet's average; blotches are calmed, handled corners are a little smoother and creases
duller. Occlusion and metal are kept as they are. Depths and strengths are by eye: provisional.

usage: pbr_rebuild.py <cockpit folder> <output folder> [sheet ...]
"""
import json
import sys
from pathlib import Path

import cv2
import numpy as np

SHEETS = {  # name: side of the new normal map
    "OVERHEAD": 4096, "MAINPANEL": 4096, "PEDESTAL": 4096, "SIDEPANELS": 4096,
    "TOPPANEL": 2048, "SIDETOP": 2048, "FLOOR": 2048, "BACK01": 2048, "BACK02": 2048,
}
ORM_SIDE = 2048
TYPES = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def load(folder):
    g = json.loads((folder / "cockpit.gltf").read_text())
    raw = np.memmap(folder / g["buffers"][0]["uri"], dtype=np.uint8, mode="r")

    def read(index):
        a = g["accessors"][index]
        view = g["bufferViews"][a["bufferView"]]
        kind, width = TYPES[a["componentType"]], WIDTH[a["type"]]
        size = kind().itemsize * width
        stride = view.get("byteStride", size)
        start = view.get("byteOffset", 0) + a.get("byteOffset", 0)
        if stride == size:
            return np.frombuffer(raw, kind, a["count"] * width, start).reshape(a["count"], width)
        rows = np.frombuffer(raw, np.uint8, (a["count"] - 1) * stride + size, start)
        take = np.arange(a["count"])[:, None] * stride + np.arange(size)
        return np.frombuffer(rows[take].tobytes(), kind).reshape(a["count"], width)

    def matrix(node):
        if "matrix" in node:
            return np.array(node["matrix"], float).reshape(4, 4).T
        m = np.eye(4)
        x, y, z, w = node.get("rotation", [0, 0, 0, 1])
        m[:3, :3] = np.array([
            [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
            [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
            [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
        ]) * np.array(node.get("scale", [1, 1, 1]), float)
        m[:3, 3] = node.get("translation", [0, 0, 0])
        return m

    placed = []

    def walk(index, parent):
        node = g["nodes"][index]
        here = parent @ matrix(node)
        if "mesh" in node:
            placed.append((node["mesh"], here))
        for child in node.get("children", []):
            walk(child, here)

    for root in g["scenes"][g.get("scene", 0)]["nodes"]:
        walk(root, np.eye(4))
    return g, read, placed


def triangles(g, read, placed, material):
    """Positions (n,3,3) in metres and texture coordinates (n,3,2) of every triangle of one material."""
    points, coords = [], []
    for mesh, world in placed:
        for prim in g["meshes"][mesh]["primitives"]:
            if prim.get("material") != material or "TEXCOORD_0" not in prim["attributes"]:
                continue
            p = read(prim["attributes"]["POSITION"]).astype(float) @ world[:3, :3].T + world[:3, 3]
            t = read(prim["attributes"]["TEXCOORD_0"]).astype(float)
            i = read(prim["indices"]).astype(int).reshape(-1, 3)
            points.append(p[i])
            coords.append(t[i])
    return np.concatenate(points), np.concatenate(coords)


def scale_map(points, uv, side):
    """Millimetres a texel, for every texel, and where the sheet is used."""
    area = 0.5 * np.linalg.norm(np.cross(points[:, 1] - points[:, 0], points[:, 2] - points[:, 0]), axis=1)
    a, b = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
    flat = 0.5 * np.abs(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0]) * side * side
    good = (flat > 0.5) & (area > 1e-9)
    mm = np.sqrt(area[good] / flat[good]) * 1000.0
    usual = float(np.median(np.repeat(mm, np.clip(flat[good] / 50, 1, 200).astype(int))))
    out = np.zeros((side, side), np.float32)
    shift = np.floor(uv.mean(axis=1))
    px = ((uv - shift[:, None, :]) * side * 16).astype(np.int32)
    for k, value in zip(np.flatnonzero(good), mm):
        cv2.fillConvexPoly(out, px[k], float(value), cv2.LINE_8, 4)
    used = out > 0
    out[~used] = usual
    return np.clip(out, usual * 0.33, usual * 3.0), used, usual


def edges(points, uv, side):
    """Lines in the sheet: convex hard edges, and open edges (where a part ends against another)."""
    _, ids = np.unique(np.round(points.reshape(-1, 3) / 0.0002).astype(np.int64), axis=0, return_inverse=True)
    ids = ids.reshape(-1, 3)
    normal = np.cross(points[:, 1] - points[:, 0], points[:, 2] - points[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1), 1e-12)[:, None]
    seen = {}
    for t in range(len(ids)):
        for c in range(3):
            i, j = ids[t, c], ids[t, (c + 1) % 3]
            if i != j:
                seen.setdefault((min(i, j), max(i, j)), []).append((t, c))
    corner = np.zeros((side, side), np.uint8)
    seam = np.zeros((side, side), np.uint8)

    def draw(where, t, c):
        if np.linalg.norm(points[t, (c + 1) % 3] - points[t, c]) < 0.003:
            return
        shift = np.floor(uv[t].mean(axis=0))
        a, b = [((uv[t, k] - shift) * side).round().astype(int) for k in (c, (c + 1) % 3)]
        cv2.line(where, tuple(int(v) for v in a), tuple(int(v) for v in b), 255, 1)

    for sides in seen.values():
        if len(sides) == 1:
            draw(seam, *sides[0])
        elif len(sides) == 2:
            (t, c), (s, d) = sides
            if np.dot(normal[t], normal[s]) < np.cos(np.radians(35)):
                other = points[s, (d + 2) % 3] - points[t, c]
                if np.dot(other, normal[t]) < 0:          # convex: the corner one can touch
                    draw(corner, t, c)
                    draw(corner, s, d)
    return corner, seam


def near(lines, mm, reach):
    """1 on a line, falling smoothly to 0 "reach" millimetres away."""
    away = cv2.distanceTransform(255 - lines, cv2.DIST_L2, 5) * mm
    x = np.clip(away / reach, 0, 1)
    return (1 - x) ** 2


def dark_marks(picture, mm, reach):
    """What is darker than its surroundings and narrower than "reach" millimetres."""
    k = int(np.clip(round(reach / mm), 3, 61)) | 1
    disc = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (k, k))
    return np.maximum(cv2.morphologyEx(picture, cv2.MORPH_CLOSE, disc) - picture, 0)


def read_picture(path, side, flag=cv2.IMREAD_COLOR):
    image = cv2.imread(str(path), flag)
    if image is None:
        raise SystemExit("cannot read %s" % path)
    interp = cv2.INTER_AREA if image.shape[0] > side else cv2.INTER_CUBIC
    return cv2.resize(image, (side, side), interpolation=interp).astype(np.float32) / 255.0


def main():
    folder, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    g, read, placed = load(folder)
    names = [m.get("name") for m in g["materials"]]
    for sheet, side in SHEETS.items():
        if len(sys.argv) > 3 and sheet not in sys.argv[3:]:
            continue
        stem = folder / "textures" / ("A320NEO_COCKPIT_%s_" % sheet)
        points, uv = triangles(g, read, placed, names.index(sheet))
        mm, used, usual = scale_map(points, uv, side)
        corner, seam = edges(points, uv, side)

        albedo = read_picture(str(stem) + "ALBD.png", side)
        grey = cv2.cvtColor(albedo, cv2.COLOR_BGR2GRAY)
        comp = read_picture(str(stem) + "COMP.jpg", side)          # BGR: metal, roughness, occlusion
        occlusion = cv2.GaussianBlur(comp[:, :, 2], (0, 0), 0.8)

        rounded = near(corner, mm, 1.6)
        parted = near(seam, mm, 0.9)
        slots = np.clip((dark_marks(cv2.GaussianBlur(grey, (0, 0), 0.6), usual, 3.0) - 0.025) / 0.16, 0, 1)
        crease = np.clip((dark_marks(occlusion, usual, 8.0) - 0.02) / 0.25, 0, 1)

        # height in millimetres
        height = (-0.45 * rounded - 0.22 * parted - 0.16 * slots - 0.30 * crease).astype(np.float32)
        height = cv2.GaussianBlur(height, (0, 0), 0.9)
        dx = cv2.Scharr(height, cv2.CV_32F, 1, 0) / 32.0 / mm
        dy = cv2.Scharr(height, cv2.CV_32F, 0, 1) / 32.0 / mm
        steep = np.maximum(np.hypot(dx, dy) / 1.2, 1.0)
        mine = np.dstack([-dx / steep, dy / steep, np.ones_like(dx)])
        mine /= np.linalg.norm(mine, axis=2, keepdims=True)

        was = read_picture(str(stem) + "NORM_n.png", side)[:, :, ::-1] * 2 - 1
        was[:, :, 2] = np.sqrt(np.clip(1 - was[:, :, 0] ** 2 - was[:, :, 1] ** 2, 0.04, 1))
        # reoriented normal mapping: the new detail rides on the original surface
        t = was + np.array([0, 0, 1], np.float32)
        u = mine * np.array([-1, -1, 1], np.float32)
        both = t * (np.sum(t * u, axis=2) / t[:, :, 2])[:, :, None] - u
        both /= np.linalg.norm(both, axis=2, keepdims=True)
        cv2.imwrite(str(out / (sheet + "_n.png")), ((both[:, :, ::-1] * 0.5 + 0.5) * 255).round().astype(np.uint8))

        half = lambda a: cv2.resize(a.astype(np.float32), (ORM_SIDE, ORM_SIDE), interpolation=cv2.INTER_AREA)
        small = read_picture(str(stem) + "COMP.jpg", ORM_SIDE)
        rough = small[:, :, 1]
        here = half(used) > 0.5
        mean = float(rough[here].mean())
        calm = cv2.bilateralFilter(rough, 9, 0.12, 6)
        noise = np.random.default_rng(len(sheet)).random((96, 96)).astype(np.float32)
        noise = cv2.resize(noise, (ORM_SIDE, ORM_SIDE), interpolation=cv2.INTER_CUBIC) - 0.5
        new = calm - 0.10 * half(rounded) + 0.12 * half(crease) + 0.06 * half(slots) + 0.07 * noise
        new = np.clip(new + (mean - float(new[here].mean())), 0.12, 1.0)
        small[:, :, 1] = new
        cv2.imwrite(str(out / (sheet + "_orm.png")), (small * 255).round().astype(np.uint8))

        tilt = np.degrees(np.arccos(np.clip(both[:, :, 2], -1, 1)))[used]
        old = np.degrees(np.arccos(np.clip(was[:, :, 2], -1, 1)))[used]
        print("%-10s %.2f mm/texel  corners %5.1f %%  tilt over 5 deg: was %4.1f %% now %4.1f %%  rough %.2f"
              % (sheet, usual, 100 * (rounded[used] > 0.1).mean(), 100 * (old > 5).mean(), 100 * (tilt > 5).mean(), mean),
              flush=True)


main()
