import json,math,numpy as np
d=json.load(open('/tmp/osm.json')); W={e['id']:e for e in d['elements'] if e['type']=='way'}
N=[e for e in d['elements'] if e['type']=='node']
lat0,lon0=46.23004,14.45403
kx=111320*math.cos(math.radians(lat0)); ky=111132
def en(p): return np.array([(p['lon']-lon0)*kx,(p['lat']-lat0)*ky])
s5=[en(p) for p in W[89613791]['geometry']]
# along stand 5 lead in
A,B=s5
term=np.array([en(p) for p in W[1087498975]['geometry']])
c=term.mean(0)
if np.linalg.norm(B-c)>np.linalg.norm(A-c): A,B=B,A
f=(B-A)/np.linalg.norm(B-A)   # forward (nose) direction
hdg=math.degrees(math.atan2(f[0],f[1]))
left=np.array([-f[1],f[0]])   # captain's side = +x
def loc(p,z0=0): q=en(p)-B; return (q@left, q@f)
if __name__=='__main__':
    print('heading',hdg,'len',np.linalg.norm(B-A))
    for i in [1087498975,1297898311,1224899870,1224899871,1224899872,1224899873,622787939,1374619979,1374930317,1374325353,89613793,89613794,89613791,89613894,89613889,1374619980,622787937]:
        print(i,W[i]['tags'].get('name',W[i]['tags'].get('ref','')),[tuple(round(float(v),1) for v in loc(p)) for p in W[i]['geometry']])
    for n in N:
        t=n.get('tags',{})
        if t.get('man_made')=='mast' or t.get('aeroway')=='gate' :
            x,z=loc(n)
            if abs(x)<260 and -150<z<160: print(t.get('ref',t.get('tower:type')),round(x,1),round(z,1))
