"""Test copies of the pages: the app's own page files, with the freshly built scripts and the new font."""
import pathlib, re, shutil, sys
OUT, DIST, APP, FONT = map(pathlib.Path, ('/tmp/a320/disp/site', '/tmp/a320/instr/dist', '/tmp/a320/mac/app/displays', '/tmp/a320/disp/font/TrainerEIS.ttf'))
shutil.rmtree(OUT, ignore_errors=True)
(OUT / 'Fonts/trainer').mkdir(parents=True)
shutil.copytree(APP / 'Fonts', OUT / 'Fonts', dirs_exist_ok=True)
shutil.copy(FONT, OUT / 'Fonts/trainer/TrainerEIS.ttf')
shutil.copy('/tmp/a320/instr/web/shim.js', OUT)
for n in sys.argv[1:] or ['PFD', 'ND']:
    css = (DIST / f'{n}.css').read_text()
    css = re.sub(r'url\((["\']?)/', r'url(\1', css).replace('Fonts/fbw-a32nx/ECAMFontRegular.ttf', 'Fonts/trainer/TrainerEIS.ttf')
    (OUT / f'{n}.css').write_text(css)
    js = (DIST / f'{n}.js').read_text().replace('coui://html_ui/', '').replace('"/Images/', '"Images/').replace('"/Fonts/', '"Fonts/')
    (OUT / f'{n}.js').write_text(js)
    (OUT / f'{n}.html').write_text(f'''<!DOCTYPE html><html class="animationsEnabled"><head><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'self' a320: data: blob: 'unsafe-inline' 'unsafe-eval'">
<link rel="stylesheet" href="{n}.css"><style>html,body{{margin:0;padding:0;width:768px;height:768px;overflow:hidden;background:#000}}
vcockpit-panel,vcockpit-panel>*{{display:block;width:768px;height:768px;position:relative}}
#MSFS_REACT_MOUNT,[id$="_CONTENT"]{{width:100%;height:100%}}</style></head><body><vcockpit-panel></vcockpit-panel>
<script>window.simHost=window.simHost||(t=>window.webkit?.messageHandlers?.sim?.postMessage(t));</script>
<script src="shim.js"></script><script>SIM.start("{n}.js")</script></body></html>''')
shutil.copytree('/tmp/a320/disp/terrain', OUT / 'terrain'); shutil.copytree('/tmp/a320/navdata', OUT / 'navdata')
print('site written')
