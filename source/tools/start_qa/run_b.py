import json, subprocess
P=lambda n,h=0.2:["press",n,h]
S=lambda t:["send",t]
up=[S("act step_up LEVER_THROTTLE_BOTH")]+[S("act slide_up LEVER_THROTTLE_BOTH")]*30
down=[S("act step_down LEVER_THROTTLE_BOTH")]+[S("act slide_down LEVER_THROTTLE_BOTH")]*30
steps=[["wait",8],["sdall","P00"],
 P("PUSH_OVHD_ELEC_BAT1"),P("PUSH_OVHD_ELEC_BAT2"),["wait",4],["sdall","P01"],
 P("PUSH_OVHD_ELEC_EXTPWR"),S("act cw KNOB_OVHD_ADIRS_1"),S("act cw KNOB_OVHD_ADIRS_2"),S("act cw KNOB_OVHD_ADIRS_3"),["wait",20],["sdall","P02"],
 P("PUSH_OVHD_APU_MASTERSW"),["wait",15],P("PUSH_OVHD_APU_START",1.0),["until","APU_N_RAW",">=",30,60],["sdall","P03"],
 ["until","APU_N_RAW",">=",99,90],["wait",15],P("PUSH_OVHD_AIRCOND_APUBLEED"),["wait",10],["sdall","P04"],
 P("PUSH_OVHD_FUEL_LTKPUMPS1"),P("PUSH_OVHD_FUEL_LTKPUMPS2"),P("PUSH_OVHD_FUEL_RTKPUMPS1"),P("PUSH_OVHD_FUEL_RTKPUMPS2"),["wait",3],["sdall","P05"],
 S("act cw KNOB_ENGINES_MODE"),["wait",4],["sdall","P06"],
 P("SWITCH_ENGINES_ENG2"),["wait",3],["sdall","S1"],
 ["until","ENGINE_N2:2",">=",16.5,40],["sdall","S2"],
 ["until","ENGINE_N2:2",">=",27,40],["sdall","S3"],
 ["until","ENGINE_N2:2",">=",42,40],["sdall","S4"],
 ["until","ENGINE_N2:2",">=",56,40],["wait",4],["sdall","S5"],
 ["until","ENGINE_N2:2",">=",67.5,60],["wait",10],["sdall","P07"],
 P("SWITCH_ENGINES_ENG1"),["until","ENGINE_N2:1",">=",30,60],["sdall","P08"],
 ["until","ENGINE_N2:1",">=",67.5,60],["wait",5],
 S("act ccw KNOB_ENGINES_MODE"),P("PUSH_OVHD_AIRCOND_APUBLEED"),["wait",15],["sdall","P09"],
 ["wait",60],["sdall","P10a"],["wait",60],["sdall","P10b"],
 *up,["wait",15],["sdall","P11"],*down,["wait",12],
 S("act step_down LEVER_THROTTLE_BOTH"),*[S("act slide_down LEVER_THROTTLE_BOTH")]*30,S("act step_down LEVER_THROTTLE_BOTH"),*[S("act slide_down LEVER_THROTTLE_BOTH")]*30,["wait",12],["sdall","P12"],
 *[S("act step_up LEVER_THROTTLE_BOTH"),*[S("act slide_up LEVER_THROTTLE_BOTH")]*30]*2,["wait",12],["sdall","P13"],
 P("SWITCH_ENGINES_ENG2"),P("SWITCH_ENGINES_ENG1"),["wait",8],["sdall","P14"],
 ["wait",45],["sdall","P15"],
 P("PUSH_OVHD_AIRCOND_APUBLEED"),["wait",10],S("act cw KNOB_ENGINES_MODE"),P("SWITCH_ENGINES_ENG2"),["until","ENGINE_N2:2",">=",16,90],["wait",3],["sdall","P16"],["wait",2]]
names="SystemsHost,EWD,ECAM_SD,"+",".join(f"ECAM_SD@{i}" for i in [0,1,2,3,4,5,6,7,8,9,10,12])
subprocess.run(['python3','/home/claude/qa/render_b.py',names,json.dumps(steps)],cwd='/tmp/a320/instr/test')
