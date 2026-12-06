import json,subprocess,sys
P=lambda n,h=0.2:["press",n,h]
K=lambda u,k,w=0.8:["key",u,k,w]
T=lambda u,t:["type",u,t]
steps=[["wait",4],P("PUSH_OVHD_ELEC_BAT1"),P("PUSH_OVHD_ELEC_BAT2"),["wait",1],P("PUSH_OVHD_ELEC_EXTPWR"),["wait",9],["shot","a"],
 K(1,"MENU"),["shot","menu"],K(1,"L1",3),["shot","fm"],K(2,"MENU"),K(2,"L1",3),K(1,"DATA"),K(2,"INIT",2),["shot","b"]]
subprocess.run(['timeout','130','python3','render.py','MCDU',json.dumps(steps)])
