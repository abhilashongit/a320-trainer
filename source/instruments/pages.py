"""Writes one self-contained web page folder per display (used by the app and by the cloud test)."""
import os, re, shutil, base64, sys
R='/tmp/fbw_clone/aircraft/fbw-a32nx/src/base/flybywire-aircraft-a320-neo/html_ui'
here=os.path.dirname(os.path.abspath(__file__)); out=f'{here}/site'
SIZE={'PFD':(768,768),'FCU':(1280,640),'Clock':(256,256),'ISIS':(512,512),'RMP':(432,512),'ATC':(316,128),'RTPI':(338,128),'BAT':(256,128),'EWD':(768,768),'SD':(768,768),'SDv2':(768,768),'SystemsHost':(4,4),'MCDU':(1024,512),'ND':(768,768),'EFB':(1430,1000)}
REACT={'BAT','ISIS','RMP','ATC','SD','EFB'}
# one flight management system, two units side by side
EXTRA={'MCDU':'.mcdu-side{position:absolute;top:0;width:512px;height:512px;overflow:hidden}#MCDU_SIDE_1{left:0}#MCDU_SIDE_2{left:512px}a32nx-mcdu{font-size:27.136px!important}'}
os.makedirs(out,exist_ok=True)
shutil.copy(f'{here}/web/shim.js',out)
for sub in ('Fonts/fbw-a32nx','Images/fbw-a32nx/Common','Images/fbw-a32nx/FCU'):
    os.makedirs(f'{out}/{sub}',exist_ok=True)
    css_all=''.join(open(f'{here}/dist/{n}.css').read() for n in SIZE)
    for f in os.listdir(f'{R}/{sub}'):
        if (sub.startswith('Images') or f in css_all) and not re.match(r'NotoSans(SC|KR|JP|Arabic|Devanagari|Hebrew|Thai)',f): shutil.copy(f'{R}/{sub}/{f}',f'{out}/{sub}/{f}')
for n,(w,h) in SIZE.items():
    css=open(f'{here}/dist/{n}.css').read().replace('url(/','url(').replace('url("/','url("').replace("url('/","url('")
    js=open(f'{here}/dist/{n}.js').read().replace('coui://html_ui/','').replace('"/Images/','"Images/').replace('"/Fonts/','"Fonts/')
    if n in ('PFD','ND','EWD','SD','SDv2'): css=css.replace('Fonts/fbw-a32nx/ECAMFontRegular.ttf','Fonts/trainer/TrainerEIS.ttf')
    open(f'{out}/{n}.css','w').write(css); open(f'{out}/{n}.js','w').write(js)
    tag=f'a32nx-{n.lower()}'
    body=(f'<vcockpit-panel><{tag} url="x.html?Index=1"><div id="MSFS_REACT_MOUNT"></div></{tag}></vcockpit-panel>' if n in REACT else '<vcockpit-panel></vcockpit-panel>')
    open(f'{out}/{n}.html','w').write(f'''<!DOCTYPE html><html class="animationsEnabled"><head><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'self' a320: data: blob: 'unsafe-inline' 'unsafe-eval'">
<link rel="stylesheet" href="{n}.css">
<style>html,body{{margin:0;padding:0;width:{w}px;height:{h}px;overflow:hidden;background:#000}}
vcockpit-panel,vcockpit-panel>*{{display:block;width:{w}px;height:{h}px;position:relative}}
#MSFS_REACT_MOUNT,[id$="_CONTENT"]{{width:100%;height:100%}}{EXTRA.get(n,'')}</style></head><body>{body}
<script>window.simHost=window.simHost||(t=>window.webkit?.messageHandlers?.sim?.postMessage(t));</script>
<script src="shim.js"></script><script>SIM.start("{n}.js")</script></body></html>''')
# the lower ECAM screen: FlyByWire layers two instruments on it (system pages, then status / flight controls)
sd=open(f'{out}/SD.html').read()
sd=sd.replace('<link rel="stylesheet" href="SD.css">','<link rel="stylesheet" href="SD.css"><link rel="stylesheet" href="SDv2.css">')
sd=sd.replace('#MSFS_REACT_MOUNT,','vcockpit-panel>*{position:absolute;left:0;top:0}\nvcockpit-panel{position:relative}\n.hide{display:none!important}\n#MSFS_REACT_MOUNT,')
sd=sd.replace('SIM.start("SD.js")','SIM.start(["SD.js","SDv2.js"])')
open(f'{out}/ECAM_SD.html','w').write(sd)
# the navigation database (tools/navdata.py)
navdata = os.environ.get('NAVDATA', '/tmp/a320/navdata')
shutil.rmtree(f'{out}/navdata', ignore_errors=True)
shutil.copytree(navdata, f'{out}/navdata')
# the lettering of the flight displays and the ND's terrain (tools/displays)
os.makedirs(f'{out}/Fonts/trainer', exist_ok=True)
shutil.copy(os.environ.get('EIS_FONT', f'{here}/../tools/displays/TrainerEIS.ttf'), f'{out}/Fonts/trainer/TrainerEIS.ttf')
shutil.rmtree(f'{out}/terrain', ignore_errors=True)
shutil.copytree(os.environ.get('TERRAIN', '/tmp/a320/disp/terrain'), f'{out}/terrain')
# FlyByWire's aircraft configuration files, read by the EFB
shutil.rmtree(f'{out}/VFS', ignore_errors=True)
shutil.copytree(f'{here}/vfs/VFS', f'{out}/VFS')
os.makedirs(f'{out}/Data', exist_ok=True)
open(f'{out}/Data/a32nx_hashes.json', 'w').write('[]')
# the trainer's own pages
for f in os.listdir(f'{here}/own'):
    shutil.copy(f'{here}/own/{f}', out)
dest = sys.argv[1] if len(sys.argv) > 1 else None
if dest:
    shutil.rmtree(dest, ignore_errors=True); shutil.copytree(out, dest)
    open(f'{dest}/.gdignore', 'w').close()
print('pages written')
