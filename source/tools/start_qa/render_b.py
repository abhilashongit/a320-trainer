"""Cloud test: runs the systems process, shows displays in headless Chrome, takes pictures."""
import sys; sys.path.insert(0,'/tmp/a320/instr'); sys.path.insert(0,'/tmp/a320/instr/test')
from ewd_codes import decode
import asyncio, os, socket, subprocess, sys, time, json, threading, http.server, functools
from playwright.async_api import async_playwright
here='/tmp/a320/instr'; names=sys.argv[1].split(','); steps=json.loads(sys.argv[2]) if len(sys.argv)>2 else [["wait",8],["shot","a"]]
class Q(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
srv=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(Q,directory=here+'/site')); threading.Thread(target=srv.serve_forever,daemon=True).start()
async def main():
    bridge=subprocess.Popen(['/tmp/fbw_clone/aircraft/target/release/a320_bridge','--port','47399']); await asyncio.sleep(0.5)
    async with async_playwright() as p:
        b=await p.chromium.launch(executable_path='/usr/bin/google-chrome')
        pages={}; socks={}
        driver=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); driver.connect(('127.0.0.1',47399))
        async def pump(page,s):
            while True:
                chunks=[]
                try:
                    while True: chunks.append(s.recv(65507).decode())
                except BlockingIOError: pass
                if chunks: await page.evaluate('t=>window.SIM&&SIM.apply(t)',''.join(chunks))
                s.send(b'ping'); await asyncio.sleep(0.05)
        logs=[]
        mailbox={}; listening={}; store={'A32NX_CONFIG_OVERRIDE_SIMBRIEF_USERID':'579294'}
        SIZES={'MCDU':(1024,512),'ND':(768,768),'EFB':(1430,1000),'PFD':(768,768),'EWD':(768,768),'ECAM_SD':(768,768)}
        async def relay(text,sender):
            m=json.loads(text); k=m['k']
            if k=='listen': listening[sender].add(m['key']); return
            if k=='net':
                body=open(os.environ.get('OFP','/tmp/a320/ofp.json')).read()
                await pages[sender].evaluate('m=>SIM.bus(m)',json.dumps([{'k':'net','id':m['id'],'status':200,'body':body}])); return
            if k=='store': store[m['key']]=m['value']
            for o in pages:
                if o!=sender and (k!='data' or m['key'] in listening[o]): mailbox[o].append(text)
        async def mail(n):
            while True:
                if mailbox[n]:
                    batch='['+','.join(mailbox[n])+']'; mailbox[n].clear()
                    await pages[n].evaluate('m=>window.SIM&&SIM.bus(m)',batch)
                await asyncio.sleep(0.03)
        for n in names:
            s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.connect(('127.0.0.1',47399)); s.setblocking(False)
            base,_,force=n.partition('@')
            name,_,index=base.partition(':')
            w,h=SIZES.get(name,(1300,800))
            page=await b.new_page(viewport={'width':w,'height':h})
            mailbox[n]=[]; listening[n]=set()
            await page.add_init_script(f'window.INSTRUMENT_INDEX={index or 1};window.TRAINER_STORE={json.dumps(store)};')
            if force:
                await page.add_init_script('const __iv=setInterval(()=>{if(window.SIM&&SIM.values){const m=SIM.values;const o=m.set.bind(m);m.set=(k,v)=>o(k,k==="ECAM_SD_PAGE_TO_DISPLAY"?%s:v);o("ECAM_SD_PAGE_TO_DISPLAY",%s);clearInterval(__iv)}},2)'%(force,force))
            await page.expose_function('busHost',lambda t,n=n: relay(t,n))
            await page.expose_function('simHost',lambda t,s=s: s.send(t.encode()))
            page.on('console',lambda m,n=n: logs.append(f'{n} {m.type}: {m.text}'[:300]) if m.type=='error' else None)
            page.on('pageerror',lambda e,n=n: logs.append(f'{n} pageerror: {e}'[:400]))
            pages[n]=page
            await page.goto(f'http://127.0.0.1:{srv.server_port}/{name}.html?Index={index or 1}')
            asyncio.create_task(pump(page,s)); asyncio.create_task(mail(n))
        for step in steps:
            k=step[0]
            if k=='wait':
                end=time.time()+step[1]
                while time.time()<end: driver.send(b'ping'); await asyncio.sleep(0.2)
            elif k=='send': driver.send(step[1].encode())
            elif k=='press':
                driver.send(f'act down {step[1]}'.encode()); await asyncio.sleep(step[2] if len(step)>2 else 0.2); driver.send(f'act up {step[1]}'.encode()); await asyncio.sleep(0.4)
            elif k=='key':   # one MCDU key: unit, name
                driver.send(f'h A320_Neo_CDU_{step[1]}_BTN_{step[2]}'.encode()); await asyncio.sleep(step[3] if len(step)>3 else 0.8)
            elif k=='type':  # unit, text
                for ch in step[2]:
                    name={'/':'DIV',' ':'SP','.':'DOT','-':'PLUSMINUS'}.get(ch,ch)
                    driver.send(f'h A320_Neo_CDU_{step[1]}_BTN_{name}'.encode()); await asyncio.sleep(0.45)
                await asyncio.sleep(0.5)
            elif k=='eval': print(step[1],await pages[step[1]].evaluate(step[2]))
            elif k=='input': await pages[step[1]].evaluate('m=>SIM.input(m)',step[2]); await asyncio.sleep(step[3] if len(step)>3 else 0.3)
            elif k=='click':
                for t in ('down','up'): await pages[step[1]].evaluate('m=>SIM.input(m)',{'type':t,'x':step[2],'y':step[3]}); await asyncio.sleep(0.1)
                await asyncio.sleep(step[4] if len(step)>4 else 1)
            elif k=='ewd':
                page=pages.get('SystemsHost') or list(pages.values())[0]
                v=await page.evaluate('()=>Object.fromEntries(SIM.values)')
                print(f'--- {step[1]}: avail={v.get("TRAINER_FWS_AVAILABLE",0):.0f} MW={v.get("MASTER_WARNING",0):.0f} MC={v.get("MASTER_CAUTION",0):.0f} CRC={v.get("FWC_CRC",0):.0f} SDpage={v.get("ECAM_SD_CURRENT_PAGE_INDEX",-9):.0f} SFAIL={v.get("ECAM_SFAIL",-9):.0f} phase={v.get("FWC_FLIGHT_PHASE",0):.0f}')
                for side in ('LEFT','RIGHT'):
                    for i in range(1,8):
                        c=v.get(f'EWD_LOWER_{side}_LINE_{i}',0)
                        if c: print(f'  {side[0]}{i} {decode(c)}')
            elif k=='sd':
                page=pages['SystemsHost']
                v=await page.evaluate('()=>Object.fromEntries(SIM.values)')
                lit=[key[10:] for key,val in v.items() if key.startswith('ECP_LIGHT_') and val]
                print(step[1],'current',v.get('ECAM_SD_CURRENT_PAGE_INDEX'),'show',v.get('ECAM_SD_PAGE_TO_DISPLAY'),'lit',lit)
            elif k=='until':
                end=time.time()+step[4]
                while time.time()<end:
                    got=None
                    for pg in pages.values():
                        x=await pg.evaluate('k=>SIM.values.has(k)?SIM.values.get(k):null',step[1])
                        if x is not None: got=x; break
                    if got is not None and ((step[2]=='>=' and got>=step[3]) or (step[2]=='<=' and got<=step[3])): break
                    driver.send(b'ping'); await asyncio.sleep(0.1)
                print('until',step[1],step[2],step[3],'->',got,flush=True)
            elif k=='sdall':
                host=pages['SystemsHost']
                v=await host.evaluate('()=>Object.fromEntries(SIM.values)')
                for pn,pg in pages.items():
                    if not pn.startswith('ECAM_SD'): continue
                    await __import__('asyncio').sleep(0)
                    step2=[None,step[1],pn]
                    sd=pg
                    txt=await sd.evaluate('''()=>[...document.querySelectorAll('text,tspan')].filter(e=>{const r=e.getBoundingClientRect();if(!r.width)return false;let x=e;while(x&&x.nodeType==1){const cs=getComputedStyle(x);if(cs.display=='none'||cs.visibility=='hidden'||(x.classList&&x.classList.contains('Hidden')))return false;x=x.parentElement}return true}).filter(e=>!e.querySelector('tspan')).map(e=>[Math.round(e.getBoundingClientRect().x),Math.round(e.getBoundingClientRect().y),e.textContent.trim(),(e.getAttribute('class')||'')+' '+(e.parentElement.getAttribute('class')||'')]).filter(t=>t[2])''')
                    ev=await pages['EWD'].evaluate('()=>Object.fromEntries(SIM.values)') if 'EWD' in pages else {}
                    rec={'phase':step[1],'page':pn,'t':time.time(),'index':v.get('ECAM_SD_CURRENT_PAGE_INDEX'),'show':v.get('ECAM_SD_PAGE_TO_DISPLAY'),'text':txt,
                         'vals':{kk:ev.get(kk, v.get(kk)) for kk in ['FUEL_USED:1','FUEL_USED:2','ENG OIL QUANTITY:1','ENG OIL QUANTITY:2','GENERAL ENG OIL TEMPERATURE:1','GENERAL ENG OIL TEMPERATURE:2','TURB ENG VIBRATION:1','TURB ENG VIBRATION:2','ENGINE_N2:1','ENGINE_N2:2','XMLVAR_ENG_MODE_SEL','FWC_FLIGHT_PHASE','FADEC_POWERED_ENG1','FADEC_POWERED_ENG2']}}
                    open('/home/claude/qa/b/records.jsonl','a').write(json.dumps(rec)+'\n')
                    await sd.screenshot(path=f'/home/claude/qa/b/{step[1]}_{pn.replace("@","_")}.png')
                print('captured',step[1],flush=True)
            elif k=='sdtext':
                host=pages['SystemsHost']; sd=pages['ECAM_SD']
                v=await host.evaluate('()=>Object.fromEntries(SIM.values)')
                txt=await sd.evaluate('''()=>[...document.querySelectorAll('text,tspan')].filter(e=>{const r=e.getBoundingClientRect();if(!r.width)return false;let x=e;while(x&&x.nodeType==1){const cs=getComputedStyle(x);if(cs.display=='none'||cs.visibility=='hidden'||(x.classList&&x.classList.contains('Hidden')))return false;x=x.parentElement}return true}).filter(e=>!e.querySelector('tspan')).map(e=>[Math.round(e.getBoundingClientRect().x),Math.round(e.getBoundingClientRect().y),e.textContent.trim(),(e.getAttribute('class')||'')+' '+(e.parentElement.getAttribute('class')||'')]).filter(t=>t[2])''')
                rec={'phase':step[1],'page':step[2],'t':time.time(),'index':v.get('ECAM_SD_CURRENT_PAGE_INDEX'),'show':v.get('ECAM_SD_PAGE_TO_DISPLAY'),'text':txt,
                     'vals':{kk:v.get(kk) for kk in ['L:A32NX_FUEL_USED:1','L:A32NX_FUEL_USED:2','ENG OIL QUANTITY:1','ENG OIL QUANTITY:2','GENERAL ENG OIL TEMPERATURE:1','GENERAL ENG OIL TEMPERATURE:2','TURB ENG VIBRATION:1','TURB ENG VIBRATION:2','L:A32NX_ENGINE_N2:1','L:A32NX_ENGINE_N2:2','L:XMLVAR_ENG_MODE_SEL']}}
                open('/home/claude/qa/b/records.jsonl','a').write(json.dumps(rec)+'\n')
                await sd.screenshot(path=f'/home/claude/qa/b/{step[1]}_{step[2].replace("/","")}.png')
            elif k=='shot':
                for n,page in pages.items():
                    await page.screenshot(path=f'/tmp/a320/instr/shot_{n.replace(":","")}_{step[1]}.png')
        for n,page in pages.items():
            errs=await page.evaluate('()=>[...SIM.errors].slice(0,8)'); subs=await page.evaluate('()=>SIM.subscribed.size')
            print(n,'subscribed',subs,'errors',errs)
        for n,page in pages.items():
            info=await page.evaluate('()=>[...SIM.subscribed].filter(k=>!SIM.values.get(k)).sort()')
            open(f'/tmp/a320/instr/zero_{n.replace(":","")}.txt','w').write('\n'.join(info))
            if 'dump' in [x[0] for x in steps]:
                d=await page.evaluate('()=>Object.fromEntries([...SIM.values].filter(([k])=>/ADR_1|IR_1|GROUND|TCAS|COLD/.test(k)))'); print(d)
        print('\n'.join(list(dict.fromkeys(logs))[:20]))
        bridge.kill(); sys.stdout.flush(); os._exit(0)
asyncio.run(main())
