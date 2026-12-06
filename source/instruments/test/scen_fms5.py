import json,subprocess,sys
exec(open('scen_fms4.py').read().split("subprocess.run")[0])
extra=[K(2,"FPLN",2),["shot","f1"],K(2,"UPARROW",1),K(2,"UPARROW",1),K(2,"UPARROW",1),["wait",2],["shot","f2"],K(2,"NEXTPAGE",1),["shot","f3"]]
i=[n for n,s in enumerate(steps) if s==["shot","fp"]][0]
steps=steps[:i+1]+[K(2,"UPARROW",1),K(2,"UPARROW",1),["wait",1],["shot","fp2"],K(2,"FPLN",2)]+steps[i+1:]
subprocess.run(['timeout','210','python3','render.py','MCDU,ND:1',json.dumps(steps)])
