import json,subprocess,sys
P=lambda n,h=0.2:["press",n,h]
K=lambda u,k,w=0.8:["key",u,k,w]
irs=[["send",f"act cw KNOB_OVHD_ADIRS_{n}"] for n in (1,2,3)]
rng=lambda a,n:[["send",f"act {a} A32NX_KNOB_AUTOPILOT_L1"]]*n
mode=lambda a,n:[["send",f"act {a} A32NX_KNOB_AUTOPILOT_ROSE_L"]]*n
steps=[["wait",4],["send","set 1 AIRCRAFT_PRESET_QUICK_MODE"],P("PUSH_OVHD_ELEC_BAT1"),P("PUSH_OVHD_ELEC_BAT2"),["wait",1],P("PUSH_OVHD_ELEC_EXTPWR"),*irs,["wait",8],
 K(1,"MENU"),K(1,"L1",3),K(1,"INIT",2),K(1,"R2",12),
 K(2,"MENU"),K(2,"L1",3),K(2,"FPLN",3),K(2,"L1",2),["shot","latrev"],K(2,"L1",3),["shot","dep"],K(2,"L3",3),["shot","sid"],K(2,"L3",3),["shot","sid2"],K(2,"R6",3),["shot","ins"],
 *rng("cw",3),["wait",6],["shot","arc80"],*mode("cw",1),["wait",5],["shot","plan"]]
subprocess.run(['timeout','170','python3','render.py','MCDU,ND:1',json.dumps(steps)])
