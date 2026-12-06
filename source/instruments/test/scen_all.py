import json,subprocess,sys
P=lambda n,h=0.2:["press",n,h]
K=lambda u,k,w=0.8:["key",u,k,w]
irs=[["send",f"act cw KNOB_OVHD_ADIRS_{n}"] for n in (1,2,3)]
steps=[["wait",4],["send","set 1 AIRCRAFT_PRESET_QUICK_MODE"],P("PUSH_OVHD_ELEC_BAT1"),P("PUSH_OVHD_ELEC_BAT2"),["wait",1],P("PUSH_OVHD_ELEC_EXTPWR"),*irs,["wait",12],
 K(1,"MENU"),K(1,"L1",3),K(1,"INIT",2),K(1,"R2",14),["wait",30],["ewd","after"],["shot","x"]]
subprocess.run(['timeout','170','python3','render.py','SystemsHost,ECAM_SD,PFD,EWD,MCDU,ND:1',json.dumps(steps)])
