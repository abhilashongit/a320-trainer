import json, subprocess
P=lambda n,h=0.2:["press",n,h]
S=lambda t:["send",t]
def samp(label,secs): return [x for i in range(secs) for x in (["sd",f"{label} {i}"],["wait",1])]
steps=[["wait",6],P("PUSH_OVHD_ELEC_BAT1"),P("PUSH_OVHD_ELEC_BAT2"),["wait",2],P("PUSH_OVHD_ELEC_EXTPWR"),["wait",15],
 *samp("idle-ground",3),
 P("PUSH_OVHD_APU_MASTERSW"),*samp("apu-master",15),P("PUSH_OVHD_APU_START",1.0),*samp("apu-start",80),
 P("PUSH_OVHD_AIRCOND_APUBLEED"),["wait",5],
 S("act ccw KNOB_ENGINES_MODE"),*samp("mode-crank",6),S("act cw KNOB_ENGINES_MODE"),*samp("mode-norm-from-crank",14),
 S("act cw KNOB_ENGINES_MODE"),*samp("mode-ign",4),
 P("PUSH_ECAM_BLEED"),*samp("manual-bleed-before-start",3),P("PUSH_ECAM_BLEED"),*samp("bleed-deselected",3),
 P("SWITCH_ENGINES_ENG2"),*samp("eng2-start",75),
 S("act ccw KNOB_ENGINES_MODE"),*samp("mode-norm-after-start",20)]
subprocess.run(['python3','/home/claude/qa/render_b.py',"SystemsHost,ECAM_SD",json.dumps(steps)],cwd='/tmp/a320/instr/test')
