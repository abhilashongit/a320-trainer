#!/usr/bin/env python3
"""Download only the cockpit model and its textures from FlyByWire, then convert them.

usage: fetch_assets.py <app_dir>
Uses a temporary cache inside <app_dir>/.cache which it removes when finished.
"""
import json, os, shutil, subprocess, sys, urllib.parse

REPO = 'https://github.com/flybywiresim/aircraft-large-files.git'
COMMIT = '01847d956061b90ec13fe99c6668a7d377708bf5'
BASE = 'fbw-a32nx/src/base/flybywire-aircraft-a320-neo/SimObjects/AirPlanes/FlyByWire_A320_NEO'
MODEL = 'A320_NEO_INTERIOR_LOD00'


def main():
    app = os.path.abspath(sys.argv[1])
    cache = os.path.join(app, '.cache')
    repo, src = os.path.join(cache, 'repo'), os.path.join(cache, 'src')
    os.makedirs(repo, exist_ok=True); os.makedirs(os.path.join(src, 'tex'), exist_ok=True)

    def git(*args, **kw):
        return subprocess.run(['git', '-C', repo, *args], check=True, **kw)

    def show(path, dest):
        with open(dest, 'wb') as f:
            git('show', f'{COMMIT}:{path}', stdout=f)

    def fetch(args, stdin=None):
        git('-c', 'fetch.negotiationAlgorithm=noop', 'fetch', '--no-tags', '--no-write-fetch-head',
            '--filter=blob:none', 'origin', *args, input=stdin)

    if not os.path.isdir(os.path.join(repo, '.git')):
        git('init', '-q')
        git('remote', 'add', 'origin', REPO)
        git('config', 'remote.origin.promisor', 'true')
        git('config', 'remote.origin.partialclonefilter', 'blob:none')
        git('config', 'gc.auto', '0')
    print('1/4 reading the file list', flush=True)
    git('fetch', '-q', '--depth', '1', '--filter=blob:none', 'origin', COMMIT)
    listing = git('ls-tree', '-r', COMMIT, '--', BASE + '/model', BASE + '/TEXTURE', capture_output=True, text=True).stdout
    oid = {line.split('\t', 1)[1]: line.split()[2] for line in listing.splitlines()}

    gltf = f'{BASE}/model/{MODEL}.gltf'
    show(gltf, os.path.join(src, MODEL + '.gltf'))
    model = json.load(open(os.path.join(src, MODEL + '.gltf')))
    textures = {os.path.basename(p).upper(): p for p in oid if p.startswith(BASE + '/TEXTURE/') and p.upper().endswith('.DDS')}
    need = sorted(p for p in oid if p.startswith(f'{BASE}/model/{MODEL}.bin'))
    for image in model.get('images', []):
        name = os.path.basename(urllib.parse.unquote(image.get('uri', ''))).upper()
        path = textures.get(name) or textures.get(name + '.DDS')
        if path:
            need.append(path)
        else:
            print('    not in repository:', name)
    print(f'2/4 downloading {len(need)} files (about 1.4 GB)', flush=True)
    fetch(['--stdin'], ('\n'.join(oid[p] for p in need) + '\n').encode())

    print('3/4 unpacking', flush=True)
    with open(os.path.join(src, MODEL + '.bin'), 'wb') as joined:
        for p in sorted(p for p in need if '.bin' in p):
            git('show', f'{COMMIT}:{p}', stdout=joined)
            joined.flush()
    for p in need:
        if '/TEXTURE/' in p:
            show(p, os.path.join(src, 'tex', os.path.basename(p)))
    shutil.rmtree(repo)  # free the download before converting

    print('4/4 converting for Godot', flush=True)
    here = os.path.dirname(os.path.abspath(__file__))
    subprocess.run([sys.executable, os.path.join(here, 'convert.py'), os.path.join(src, MODEL + '.gltf'),
                    os.path.join(src, 'tex'), os.path.join(app, 'cockpit'), '--max-tex', '2048'], check=True)
    shutil.rmtree(cache)
    print('done')


if __name__ == '__main__':
    main()
