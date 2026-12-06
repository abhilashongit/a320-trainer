import json,subprocess,sys
P=lambda n,h=0.2:["press",n,h]
steps=[["wait",5],P("PUSH_OVHD_ELEC_BAT1"),P("PUSH_OVHD_ELEC_BAT2"),["wait",1],P("PUSH_OVHD_ELEC_EXTPWR"),["wait",5],["shot","off"],["click","EFB",700,500,6],["shot","on"]]
steps+=json.loads(sys.argv[1]) if len(sys.argv)>1 else []
subprocess.run(['timeout','150','python3','render.py','EFB',json.dumps(steps)])
