import json,subprocess
P=lambda n,h=0.2:["press",n,h]
E="()=>[SIM.values.get('TRAINER_EFB_TYPING'), document.activeElement.tagName, document.activeElement.value]"
steps=[["wait",5],P("PUSH_OVHD_ELEC_BAT1"),P("PUSH_OVHD_ELEC_BAT2"),["wait",1],P("PUSH_OVHD_ELEC_EXTPWR"),["wait",5],["click","EFB",700,500,6],["eval","EFB",E],
["click","EFB",64,944,2],["click","EFB",700,472,2],["click","EFB",1157,242,1],["eval","EFB",E],["input","EFB",{"type":"key","key":"1"}],["eval","EFB",E],["input","EFB",{"type":"key","key":"Escape"}],["wait",1],["shot","t"],["eval","EFB",E],
["click","EFB",600,600,1],["eval","EFB",E]]
subprocess.run(['timeout','150','python3','render.py','EFB',json.dumps(steps)])
