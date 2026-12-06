import json,subprocess,sys
P=lambda n,h=0.2:["press",n,h]
K=lambda u,k,w=0.8:["key",u,k,w]
irs=[["send",f"act cw KNOB_OVHD_ADIRS_{n}"] for n in (1,2,3)]
rng=[["send","act cw A32NX_KNOB_AUTOPILOT_L1"],["wait",0.5]]
steps=[["wait",4],["send","set 1 AIRCRAFT_PRESET_QUICK_MODE"],P("PUSH_OVHD_ELEC_BAT1"),P("PUSH_OVHD_ELEC_BAT2"),["wait",1],P("PUSH_OVHD_ELEC_EXTPWR"),*irs,["wait",14],
 K(1,"MENU"),K(1,"L1",3),K(1,"INIT",2),K(1,"R2",14),["wait",20],K(1,"FPLN",2),K(2,"MENU"),K(2,"L1",3),K(2,"PERF",2),*rng,*rng,["wait",30],
 ["click","EFB",700,500,8],["click","EFB",440,565,8],["wait",10],["shot","scene"]]
subprocess.run(['timeout','420','python3','render.py','SystemsHost,ECAM_SD,PFD:1,PFD:2,EWD,MCDU,ND:1,ND:2,EFB',json.dumps(steps)])
