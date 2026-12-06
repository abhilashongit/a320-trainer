import json,subprocess,sys
P=lambda n,h=0.2:["press",n,h]
K=lambda u,k,w=0.8:["key",u,k,w]
T=lambda u,t:["type",u,t]
irs=[["send",f"act cw KNOB_OVHD_ADIRS_{n}"] for n in (1,2,3)]
steps=[["wait",4],["send","set 1 AIRCRAFT_PRESET_QUICK_MODE"],P("PUSH_OVHD_ELEC_BAT1"),P("PUSH_OVHD_ELEC_BAT2"),["wait",1],P("PUSH_OVHD_ELEC_EXTPWR"),*irs,["wait",8],
 K(1,"MENU"),K(1,"L1",3),K(1,"INIT",2),K(1,"R2",14),["shot","init"],
 K(2,"MENU"),K(2,"L1",3),K(2,"FPLN",3),["shot","fpln"],["wait",4],["shot","fpln2"]]
subprocess.run(['timeout','150','python3','render.py','MCDU,ND:1',json.dumps(steps)])
