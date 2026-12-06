import json,subprocess
P=lambda n,h=0.2:["press",n,h]
K=lambda u,k,w=0.8:["key",u,k,w]
S=lambda c,w=1:["send",c]
irs=[S(f"act cw KNOB_OVHD_ADIRS_{n}") for n in (1,2,3)]
show="()=>JSON.stringify(Object.fromEntries([...SIM.values].filter(([k])=>/^(NAV|ADF) |EFIS_L_NAVAID|FCU_EFIS_L_NAVAID|PLANE (LAT|LON|ALT|HEAD)/.test(k))))"
radio="()=>JSON.stringify([1,2,3].map(n=>[SimVar.GetSimVarValue('NAV IDENT:'+n,'string'),SimVar.GetSimVarValue('NAV DME:'+n,'nm'),SimVar.GetSimVarValue('NAV HAS NAV:'+n,'bool'),SimVar.GetSimVarValue('NAV RELATIVE BEARING TO STATION:'+n,'degree')]))"
steps=[["wait",4],["send","set 1 AIRCRAFT_PRESET_QUICK_MODE"],P("PUSH_OVHD_ELEC_BAT1"),P("PUSH_OVHD_ELEC_BAT2"),["wait",1],P("PUSH_OVHD_ELEC_EXTPWR"),*irs,["wait",14],
 K(1,"MENU"),K(1,"L1",3),K(1,"RAD",3),["shot","rn0"],
 S("act cw A32NX_SWITCH_AUTOPILOT_ADF1_L"),S("act ccw A32NX_SWITCH_AUTOPILOT_ADF2_L"),["wait",6],["eval","ND:1",show],["shot","needle0"],
 ["type",1,"DOL"],["shot","typed"],K(1,"L1",4),["wait",4],["shot","rn1"],["eval","ND:1",show],["eval","ND:1",radio],
 ["type",1,"LJB"],["shot","typed2"],K(1,"L3",4),["wait",3],["shot","rn2"],
 S("act down A32NX_PUSH_AUTOPILOT_LS_L"),S("act up A32NX_PUSH_AUTOPILOT_LS_L"),
 S("act ccw A32NX_KNOB_AUTOPILOT_ROSE_L"),["wait",1],S("act ccw A32NX_KNOB_AUTOPILOT_ROSE_L"),["wait",6],["shot","vor"],
 S("act ccw A32NX_KNOB_AUTOPILOT_ROSE_L"),["wait",6],["shot","ils"],["eval","ND:1",radio],["eval","ND:1",show]]
subprocess.run(['timeout','200','python3','render.py','MCDU,ND:1,PFD:1',json.dumps(steps)])
