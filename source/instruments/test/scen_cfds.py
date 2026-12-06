import json,subprocess,sys
P=lambda n,h=0.2:["press",n,h]
K=lambda u,k,w=1.2:["key",u,k,w]
steps=[["wait",4],P("PUSH_OVHD_ELEC_BAT1"),P("PUSH_OVHD_ELEC_BAT2"),["wait",1],P("PUSH_OVHD_ELEC_EXTPWR"),["wait",70],K(1,"MENU"),["shot","c0"],K(1,"L4",3),["shot","c1"],K(1,"L5",3),["shot","c2"],K(1,"R4",3),["shot","c3"],K(1,"L1",3),["shot","c4"],K(1,"L4",6),["shot","c5"]]
subprocess.run(['timeout','160','python3','render.py','SystemsHost,MCDU',json.dumps(steps)])
