#!/usr/bin/env python3
"""Convert FlyByWire's MSFS cockpit glTF (ASOBO_asset_optimized) to plain glTF for Godot.

usage: convert.py <model.gltf> <texture_dir> <out_dir> [--max-tex 2048]
Writes cockpit.gltf, cockpit.bin, textures/, anims.json, parts.json
"""
import argparse, json, os, re, sys
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
DT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}
# Panels the crew looks at closely keep 4096 pixels: FlyByWire's wear (specks, scuffs, uneven sheen)
# and the lettering disappear when halved. (name stem -> texture kinds)
SHARP = {
    'A320NEO_COCKPIT_OVERHEAD': ('color', 'orm', 'normal'), 'A320NEO_COCKPIT_MAINPANEL': ('color', 'orm', 'normal'),
    'A320NEO_COCKPIT_PEDESTAL': ('color', 'orm'), 'A32NX_MAINPANEL_LEFT': ('color',), 'A32NX_MAINPANEL_RIGHT': ('color',),
    'A320NEO_COCKPIT_DECALSTEXT': ('color',), 'A320NEO_COCKPIT_SIDEPANELS': ('color',),
    'A320NEO_COCKPIT_THROTTLE': ('color',), 'A32NX_FCU_PANEL': ('color',),
}


class Src:
    def __init__(self, path):
        self.g = json.load(open(path))
        self.b = np.fromfile(os.path.join(os.path.dirname(path), self.g['buffers'][0]['uri']), np.uint8)

    def read(self, i, count=None, start=0):
        a = self.g['accessors'][i]
        v = self.g['bufferViews'][a['bufferView']]
        dt, n = DT[a['componentType']], NC[a['type']]
        size = n * dt().itemsize
        stride = v.get('byteStride') or size
        c = a['count'] if count is None else count
        o = v.get('byteOffset', 0) + a.get('byteOffset', 0) + start * stride
        assert o + (c - 1) * stride + size <= len(self.b), 'accessor outside buffer'
        raw = np.lib.stride_tricks.as_strided(self.b[o:], (c, size), (stride, 1))
        return np.ascontiguousarray(raw).view(dt).reshape(c, n)


class Out:
    def __init__(self):
        self.blob = bytearray()
        self.views, self.accessors = [], []

    def add(self, arr, ctype, atype, target=None, minmax=False):
        while len(self.blob) % 4:
            self.blob.append(0)
        data = arr.tobytes()
        view = {'buffer': 0, 'byteOffset': len(self.blob), 'byteLength': len(data)}
        if target:
            view['target'] = target
        self.blob += data
        self.views.append(view)
        acc = {'bufferView': len(self.views) - 1, 'componentType': ctype, 'type': atype, 'count': len(arr)}
        if minmax:
            acc['min'] = arr.min(0).tolist()
            acc['max'] = arr.max(0).tolist()
        self.accessors.append(acc)
        return len(self.accessors) - 1


def bake_detail(normal, path, repeat, strength):
    """Lays a tiling detail normal map (the paint grain) over a base one; both OpenGL style, -1..1."""
    d = np.asarray(Image.open(path).convert('RGB'), np.float32) / 255 * 2 - 1
    dx, dy = d[..., 0], -d[..., 1]
    h, w = normal[0].shape
    th, tw = dx.shape
    ys = ((np.arange(h) + .5) / h * repeat % 1) * th - .5
    xs = ((np.arange(w) + .5) / w * repeat % 1) * tw - .5
    y0, x0 = np.floor(ys).astype(int), np.floor(xs).astype(int)
    fy, fx = (ys - y0).astype(np.float32)[:, None], (xs - x0).astype(np.float32)[None, :]
    out = []
    for base, layer in zip(normal, (dx, dy)):
        a = layer[np.ix_(y0 % th, x0 % tw)]
        b = layer[np.ix_(y0 % th, (x0 + 1) % tw)]
        c = layer[np.ix_((y0 + 1) % th, x0 % tw)]
        e = layer[np.ix_((y0 + 1) % th, (x0 + 1) % tw)]
        tiled = (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + e * fx) * fy
        out.append(base + strength * tiled)
    return out


def convert_texture(job):
    src, dst, kind, max_tex, detail = job
    im = Image.open(src)
    im.load()
    if max(im.size) > max_tex:
        s = max_tex / max(im.size)
        im = im.resize((max(1, round(im.width * s)), max(1, round(im.height * s))), Image.LANCZOS)
    if kind == 'normal':
        # BC5 stores X,Y only, DirectX convention: flip Y and rebuild Z for glTF
        a = np.asarray(im.convert('RGB'), np.float32) / 255 * 2 - 1
        x, y = a[..., 0], -a[..., 1]
        if detail:
            x, y = bake_detail((x, y), *detail)
        z = np.sqrt(np.clip(1 - x * x - y * y, 0, 1))
        im = Image.fromarray(((np.stack([x, y, z], -1) * .5 + .5) * 255 + .5).astype(np.uint8))
        im.save(dst, compress_level=4)
    else:
        if im.mode == 'RGBA' and np.asarray(im.getchannel('A')).min() == 255:
            im = im.convert('RGB')
        if dst.endswith('.jpg'):
            im.convert('RGB').save(dst, quality=93, subsampling=0)
        else:
            im.save(dst, compress_level=4)
    return dst


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('gltf'); ap.add_argument('texdir'); ap.add_argument('out')
    ap.add_argument('--max-tex', type=int, default=2048)
    args = ap.parse_args()
    src, out = Src(args.gltf), Out()
    g = src.g
    os.makedirs(os.path.join(args.out, 'textures'), exist_ok=True)

    # ---- materials ----
    tex_files = {f.upper(): f for f in os.listdir(args.texdir)}
    jobs, images, textures, tex_map = {}, [], [], {}

    def real_file(idx):
        t = g['textures'][idx]
        s = t.get('extensions', {}).get('MSFT_texture_dds', {}).get('source', t.get('source'))
        uri = os.path.basename(g['images'][s]['uri']).upper()
        return tex_files.get(uri) or tex_files.get(uri + '.DDS')

    # surface grain: normal textures of materials that carry a detail layer
    grain = {}
    for m in g['materials']:
        layer = m.get('extensions', {}).get('ASOBO_material_detail_map', {})
        if 'detailNormalTexture' in layer and 'normalTexture' in m and 'kitty_glass' not in str(m.get('extensions')):
            base, over = real_file(m['normalTexture']['index']), real_file(layer['detailNormalTexture']['index'])
            if base and over:
                grain[base] = (os.path.join(args.texdir, over), float(layer.get('UVScale', 1.0)),
                               float(layer['detailNormalTexture'].get('scale', 1.0)))

    def texture(idx, kind):
        t = g['textures'][idx]
        s = t.get('extensions', {}).get('MSFT_texture_dds', {}).get('source', t.get('source'))
        uri = os.path.basename(g['images'][s]['uri']).upper()
        real = tex_files.get(uri) or tex_files.get(uri + '.DDS')
        if not real:
            return None
        key = (real, kind)
        if key not in tex_map:
            stem = re.sub(r'(\.PNG)?\.DDS$', '', real, flags=re.I)
            ext = '.jpg' if kind in ('orm', 'emissive') else '.png'
            name = f'{stem}{"_n" if kind == "normal" else ""}{ext}'
            short = re.sub(r'_(ALBD|ALBEDO|COMP|NORM|METAL)$', '', stem.upper())
            size = args.max_tex * 2 if kind in SHARP.get(short, ()) else args.max_tex
            jobs[name] = (os.path.join(args.texdir, real), os.path.join(args.out, 'textures', name), kind, size,
                          grain.get(real) if kind == 'normal' else None)
            images.append({'uri': 'textures/' + name, 'name': stem})
            textures.append({'source': len(images) - 1, 'sampler': 0})
            tex_map[key] = len(textures) - 1
        return tex_map[key]

    materials, hidden, decals, screens = [], set(), set(), []
    for mi, m in enumerate(g['materials']):
        ext = m.get('extensions', {})
        n = {'name': m['name']}
        pbr_in = m.get('pbrMetallicRoughness', {})
        pbr = {k: v for k, v in pbr_in.items() if k.endswith('Factor')}
        for key, kind in (('baseColorTexture', 'color'), ('metallicRoughnessTexture', 'orm')):
            if key in pbr_in:
                t = texture(pbr_in[key]['index'], kind)
                if t is not None:
                    pbr[key] = {'index': t}
        n['pbrMetallicRoughness'] = pbr
        for key, kind in (('normalTexture', 'normal'), ('occlusionTexture', 'orm'), ('emissiveTexture', 'emissive')):
            if key in m:
                t = texture(m[key]['index'], kind)
                if t is not None:
                    n[key] = {'index': t}
        if 'emissiveFactor' in m:
            n['emissiveFactor'] = m['emissiveFactor']
        for key in ('alphaMode', 'alphaCutoff', 'doubleSided'):
            if key in m:
                n[key] = m[key]
        click_only = m['name'] in ('MouseCollision', 'Collision')
        if ('ASOBO_material_invisible' in ext or 'ASOBO_material_environment_occluder' in ext) and not click_only:
            hidden.add(mi)
        if 'ASOBO_material_blend_gbuffer' in ext:
            decals.add(mi)
            # decal without any colour map only perturbs normals/roughness in MSFS: hide it
            if 'baseColorTexture' not in pbr and 'baseColorFactor' not in pbr:
                hidden.add(mi)
        if 'ASOBO_material_kitty_glass' in ext or m['name'].lower() == 'windshield':
            f = pbr.get('baseColorFactor', [1, 1, 1, 1])
            alpha = 0.05 if 'baseColorTexture' not in pbr else 0.12
            tint = [0.35, 0.22, 0.12] if 'BROWN' in m['name'] else f[:3] if 'baseColorTexture' in pbr else [0.02, 0.025, 0.03]
            n['pbrMetallicRoughness'] = {'baseColorFactor': tint + [alpha], 'metallicFactor': 0.0, 'roughnessFactor': 0.06}
            for k in ('normalTexture', 'occlusionTexture', 'emissiveTexture'):
                n.pop(k, None)
            n['alphaMode'] = 'BLEND'
        if ('ASOBO_tags' in ext and not pbr_in and not click_only) or m['name'] == 'FCU':
            screens.append(m['name'])
            n['pbrMetallicRoughness'] = {'baseColorFactor': [0.006, 0.007, 0.008, 1], 'metallicFactor': 0.0, 'roughnessFactor': 0.25}
        materials.append(n)

    # ---- meshes ----
    meshes, mesh_map, tris, click = [], {}, 0, {}
    for si, m in enumerate(g['meshes']):
        prims = []
        for p in m['primitives']:
            mat = p.get('material', 0)
            if mat in hidden:
                continue
            e = p.get('extras', {}).get('ASOBO_primitive', {})
            ia = g['accessors'][p['indices']]
            count = e['PrimitiveCount'] * 3 if 'PrimitiveCount' in e else ia['count']
            idx = src.read(p['indices'], count, e.get('StartIndex', 0)).ravel().astype(np.int64) + e.get('BaseVertexIndex', 0)
            used, inv = np.unique(idx, return_inverse=True)
            tri = inv.reshape(-1, 3)[:, [0, 2, 1]]  # MSFS winding is reversed
            at = p['attributes']
            pos = src.read(at['POSITION'])[used].astype(np.float32)
            nrm = src.read(at['NORMAL'])[used, :3].astype(np.float32) / 127
            ln = np.linalg.norm(nrm, axis=1, keepdims=True)
            nrm = np.where(ln > 1e-4, nrm / np.maximum(ln, 1e-4), [0, 1, 0]).astype(np.float32)
            if mat in decals:
                order = g['materials'][mat].get('extensions', {}).get('ASOBO_material_draw_order', {}).get('drawOrderOffset', 0)
                pos = pos + nrm * np.float32(0.00012 + 0.00002 * max(0, min(order, 10)))
            attrs = {'POSITION': out.add(pos, 5126, 'VEC3', 34962, True), 'NORMAL': out.add(nrm, 5126, 'VEC3', 34962)}
            if 'TANGENT' in at:
                t = src.read(at['TANGENT'])[used].astype(np.float32) / 127
                xyz = t[:, :3]
                l = np.linalg.norm(xyz, axis=1, keepdims=True)
                xyz = np.where(l > 1e-4, xyz / np.maximum(l, 1e-4), [1, 0, 0])
                w = np.where(t[:, 3:4] < 0, -1.0, 1.0)
                attrs['TANGENT'] = out.add(np.hstack([xyz, w]).astype(np.float32), 5126, 'VEC4', 34962)
            for k in ('TEXCOORD_0', 'TEXCOORD_1'):
                if k in at:  # declared SHORT but stored as half floats
                    uv = src.read(at[k])[used].view(np.float16).astype(np.float32)
                    attrs[k] = out.add(np.nan_to_num(uv), 5126, 'VEC2', 34962)
            if len(used) < 65536:
                ind = out.add(tri.astype(np.uint16).reshape(-1, 1), 5123, 'SCALAR', 34963)
            else:
                ind = out.add(tri.astype(np.uint32).reshape(-1, 1), 5125, 'SCALAR', 34963)
            prims.append({'attributes': attrs, 'indices': ind, 'material': mat, 'mode': 4})
            tris += len(tri)
        if prims:
            meshes.append({'name': m.get('name', f'mesh{si}'), 'primitives': prims})
            mesh_map[si] = len(meshes) - 1

    # ---- nodes (skinned meshes are drawn in rest pose) ----
    nodes = []
    for i, n in enumerate(g['nodes']):
        o = {k: n[k] for k in ('name', 'children', 'translation', 'rotation', 'scale', 'matrix') if k in n}
        o.setdefault('name', f'node{i}')
        if n.get('mesh') in mesh_map:
            o['mesh'] = mesh_map[n['mesh']]
        nodes.append(o)

    # ---- animations -> compact JSON used to pose switches at run time ----
    anims = {}
    for a in g.get('animations', []):
        tracks = []
        for c in a['channels']:
            if 'node' not in c['target']:
                continue
            s = a['samplers'][c['sampler']]
            t = src.read(s['input']).ravel().astype(float)
            v = src.read(s['output']).astype(float)
            if len(v) and np.ptp(v, axis=0).max() < 1e-6:
                continue
            tracks.append({'node': nodes[c['target']['node']]['name'], 'path': c['target']['path'],
                           't': [round(x, 5) for x in t], 'v': [[round(y, 6) for y in r] for r in v]})
        if tracks:
            anims[a['name']] = tracks

    gl = {'asset': {'version': '2.0', 'generator': 'a320-trainer converter', 'copyright': 'Model (c) FlyByWire Simulations and contributors; CC BY-NC 4.0 where applicable'},
          'scene': 0, 'scenes': g['scenes'], 'nodes': nodes, 'meshes': meshes, 'materials': materials,
          'textures': textures, 'images': images, 'samplers': [{'magFilter': 9729, 'minFilter': 9987, 'wrapS': 10497, 'wrapT': 10497}],
          'accessors': out.accessors, 'bufferViews': out.views, 'buffers': [{'uri': 'cockpit.bin', 'byteLength': len(out.blob)}]}
    open(os.path.join(args.out, 'cockpit.bin'), 'wb').write(out.blob)
    json.dump(gl, open(os.path.join(args.out, 'cockpit.gltf'), 'w'), separators=(',', ':'))
    json.dump(anims, open(os.path.join(args.out, 'anims.json'), 'w'), separators=(',', ':'))
    with ProcessPoolExecutor(3) as ex:
        list(ex.map(convert_texture, jobs.values()))
    json.dump({'decals': sorted(g['materials'][i]['name'] for i in decals), 'screens': screens},
              open(os.path.join(args.out, 'parts.json'), 'w'))
    names = [n['name'] for n in nodes]
    dupes = len(names) - len(set(names))
    print(f'meshes {len(meshes)}  triangles {tris:,}  materials {len(materials)}  hidden {len(hidden)}  textures {len(jobs)}  anims {len(anims)}  duplicate node names {dupes}')
    print('screens:', screens)


if __name__ == '__main__':
    main()
