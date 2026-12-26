import sys;sys.path.insert(0,'/tmp')
import numpy as np,cv2,math,json
rng=np.random.default_rng(7)
X0,X1,Z0,Z1=-150,178,-110,54;W,H=4096,2048;K=2*W/(X1-X0)     # drawn at twice the size
P=lambda x,z:(int(round((x-X0)*K*8)),int(round((z-Z0)*K*8)))
def canvas(): return np.zeros((H*2,W*2),np.uint8)
def line(c,pts,w,closed=False): cv2.polylines(c,[np.array([P(*p) for p in pts],np.int32)],closed,255,max(1,int(round(w*K))),cv2.LINE_AA,3)
def rect(c,x0,x1,z0,z1,v=255): cv2.rectangle(c,(int((x0-X0)*K),int((z0-Z0)*K)),(int((x1-X0)*K),int((z1-Z0)*K)),int(v),-1)
def dashed(c,a,b,w,on,off):
    a,b=np.array(a,float),np.array(b,float);L=np.linalg.norm(b-a);d=(b-a)/L;t=0
    while t<L: line(c,[a+d*t,a+d*min(t+on,L)],w);t+=on+off
def arc(cx,cz,r,a0,a1,n=24): return [(cx+r*math.cos(a),cz+r*math.sin(a)) for a in np.linspace(math.radians(a0),math.radians(a1),n)]
ye,wh,re=canvas(),canvas(),canvas()
for x in(0,-45,44.8,90.7,-90): line(ye,[(x,-73),(x,12.6)],.15);line(ye,[(x-1.1,8.0),(x+1.1,8.0)],.15);line(ye,[(x-.8,10.6),(x+.8,10.6)],.12)
for x in(135.5,-134): line(ye,[(x,-73),(x,11)],.15)
line(ye,[(-150,-73.6),(178,-72.6)],.18);line(ye,[(-100,-2),(-129,-27)],.15)
for c in(152,-55): line(ye,[(c,-110),(c,-92)]+[(c+17-17*math.cos(a),-92+19*math.sin(a)) for a in np.linspace(0,math.pi/2,14)],.16);line(ye,[(c,-92)]+[(c-17+17*math.cos(a),-92+19*math.sin(a)) for a in np.linspace(0,math.pi/2,14)],.16)
line(wh,[(-150,-38.6),(178,-37.6)],.12);dashed(wh,(-150,-43.2),(178,-41.8),.15,2.8,1.6)
line(wh,[(-28,-54)]+arc(-37.5,-57,9.5,0,90)[::1]+[(-150,-48)],.15);line(wh,[(-37.5,-47.6),(-150,-48)],.15);line(wh,[(-29,-110),(-28.4,-56)],.15)
line(wh,[(-20,-110),(-20,-57)]+arc(-10.5,-57,9.5,180,90)+[(108,-46.6)]+arc(108,-56,9.4,90,0)+[(117,-110)],.15);line(wh,[(126,-110),(126,-57)]+arc(135,-57,9.5,180,90)+[(178,-46.3)],.15)
dashed(wh,(121.5,-110),(121.5,-50),.15,2.5,2);dashed(wh,(-24.5,-110),(-24.5,-52),.15,2.5,2)
# apron road and the hatched boxes where nothing may stand
line(wh,[(-97,24.6),(178,24.9)],.12);dashed(wh,(-97,28.),(178,28.4),.12,3,3)
for a,b in((-15.4,19.4),(28.6,64.),(-60,-24.6),(74,103),(-97,-69)):
    line(wh,[(a,17.6),(b,17.6),(b,24.4),(a,24.4)],.10,True);m=a+1
    while m+2.4<b:
        kind=rng.integers(0,3)
        if kind==0: line(wh,[(m,17.6),(m+2.2,24.4)],.09);line(wh,[(m+2.2,17.6),(m,24.4)],.09);line(wh,[(m,17.6),(m,24.4)],.09);line(wh,[(m+2.2,17.6),(m+2.2,24.4)],.09)
        elif kind==1: [line(wh,[(m+q,17.6),(m+q,24.4)],.08) for q in(0,.8,1.6,2.4)]
        m+=2.4+rng.random()*3.4
for x in(17.5,118.5): 
    for k in range(9): rect(wh,x-1.6,x+1.6,25.0+k*.9,25.45+k*.9)
for l in(72.8,26.7,-17.3,-61.3):
    line(re,[(l+9,11.5),(l-3.,-.2),(l-10,3.0),(l-22,2.6)],.16);line(re,[(l-22,2.6),(l-24,5.4)],.16);line(re,[(l+9,11.5),(l+9,16.5)],.16)
    line(re,[(l-19.5,17.0),(l-19.5,12.2),(l-24.5,12.2)],.14)
for x in(0,-45,44.8,90.7,-90):
    for s in(1,-1):
        for k in range(5): line(re,[(x+s*(19.0),-20+k*5.),(x+s*(19.0),-17.6+k*5.)],.14)
def sdf(c,r=.40):
    b=(c>127).astype(np.uint8);d=cv2.distanceTransform(b,cv2.DIST_L2,5)-cv2.distanceTransform(1-b,cv2.DIST_L2,5);d=d/K
    return cv2.resize(np.clip(d/r*.5+.5,0,1).astype(np.float32),(W,H),interpolation=cv2.INTER_AREA)
PA=[sdf(ye),sdf(wh),sdf(re)]
# ---- what the ground is made of
con=canvas();rect(con,-98,113,-20,29);tone=np.full((H*2,W*2),105,np.uint8)
cols=((83,98),(38,53.2),(-7,8),(-52,-37),(-98,-82))
rect(tone,-150,178,-110,-64,96);rect(tone,-31,102,-110,-79.5,120);rect(tone,-98,120,-64,-20,128);rect(tone,113,178,-62,24,78);rect(tone,-150,-98,-52,23,58);rect(tone,-150,-84,-110,-80,55);rect(tone,-150,178,22.5,54,92);rect(tone,-66,-52,-42,-20,104)
for a,b in cols: rect(con,a,b,-42.4,-20);rect(tone,a,b,-65,-42.4,84)
rect(tone,-98,113,-20,22.5,150);rect(con,-98,113,22.6,54,0)
for a,b in cols: rect(tone,a,b,-42.4,-20,176)
rect(tone,76,113,-20,14,172);rect(tone,-98,-37,-20,3,165);rect(tone,-10,16,-20,18,158)
for _ in range(60):   # patches cut out and relaid
    x,z=rng.uniform(-145,170),rng.uniform(-105,28);w,h=rng.uniform(1,7),rng.uniform(1,5)
    if not(-98<x<113 and z>-20): rect(tone,x,x+w,z,z+h,np.clip(tone[int((z-Z0)*K),int((x-X0)*K)]+rng.integers(-26,22),30,200))
con=cv2.resize(con,(W,H),interpolation=cv2.INTER_AREA);tone=cv2.resize(tone,(W,H),interpolation=cv2.INTER_AREA).astype(np.float32)/255
def noise(f,s):
    r=np.random.default_rng(s);o=np.zeros((H,W),np.float32);a=.5
    for k in range(5):
        n=(max(3,int((Z1-Z0)*f)),max(3,int((X1-X0)*f)));o+=a*cv2.resize(r.random(n).astype(np.float32),(W,H),interpolation=cv2.INTER_CUBIC);f*=2.1;a*=.5
    return o/.97
xx,zz=np.meshgrid(np.linspace(X0,X1,W,False)+.04,np.linspace(Z0,Z1,H,False)+.04)
slab=5.0;ix=np.floor((xx-1)/slab).astype(int);iz=np.floor(zz/slab).astype(int);hsh=np.modf(np.sin(ix*127.1+iz*311.7)*43758.5453)[0]%1
isc=con>127;tone+=np.where(isc,(hsh-.5)*.045,0)+(noise(.05,1)-.5)*.10+(noise(.5,2)-.5)*.06
tone+=np.where(isc,0,(np.modf(np.sin(np.floor(xx/4.1)*91.7)*4375.85)[0]%1-.5)*.045)
# wear: oil under engines and gear, tyre tracks along the lead-in lines and turning off them, streaks from draining water
st=np.zeros((H,W),np.float32);G=lambda x,z,sx,sz,v:np.maximum(0,v*np.exp(-((xx-x)/sx)**2-((zz-z)/sz)**2))
n1,n2=noise(1.2,3),noise(.35,4)
for x in(0,-45,44.8,90.7,-90,135.5,-134):
    for q in(5.75,-5.75): st+=G(x+q,1.5,1.3,2.2,.55)*(n1*1.5)
    for q in(3.8,-3.8): st+=G(x+q,-4.7,.8,1.5,.6)*(n1*1.6);st+=.17*np.exp(-((np.abs(xx-x-q)-.46)/.20)**2)*(zz<-4)*(.5+n2)
    st+=G(x,8,.9,1.6,.7)*(n1*1.5);st+=.22*np.exp(-((np.abs(xx-x)-.25)/.13)**2)*(zz<8)*(.4+1.1*n2)
    st+=G(x-3,6,3,5,.16)*n1
for l in(72.8,26.7,-17.3,-61.3):
    for a in np.linspace(-.9,.5,9): st+=.10*np.exp(-((np.hypot(xx-l,zz-15.1)-(16.6+a*1.3))/.16)**2)*(zz<14)*(xx<l)*n2*1.6
st+=.18*np.clip(n1-.62,0,1)*4*np.clip(n2-.45,0,1)*4;st+=.12*np.exp(-((zz-26.5)/3.6)**2)*(.3+n2)
# cracks filled with bitumen, in the asphalt
cr=np.zeros((H,W),np.uint8)
for _ in range(120):
    p=np.array([rng.uniform(-150,178),rng.uniform(-110,28)]);a=rng.uniform(0,6.3);Q=[]
    for k in range(rng.integers(8,30)): Q.append(((p[0]-X0)*W/(X1-X0)*8,(p[1]-Z0)*H/(Z1-Z0)*8));a+=rng.normal(0,.35);p=p+.7*np.array([math.cos(a),math.sin(a)])
    cv2.polylines(cr,[np.array(Q,np.int32)],False,255,1,cv2.LINE_AA,3)
cr=np.where(isc,0,cr)
pud=noise(.10,11)*.62+noise(.45,12)*.38;pud=(pud-pud.min())/(pud.max()-pud.min());pud=np.clip((pud-.28)/.44,0,1)
e=np.minimum(np.abs(((xx-1)/slab)%1-.5),np.abs((zz/slab)%1-.5));jo=np.maximum(np.abs(((xx-1)/slab)%1-.5),np.abs((zz/slab)%1-.5))
pud=np.where(isc,pud*.8+.12*np.clip((jo-.47)*30,0,1),pud)
u8=lambda a:(np.clip(a,0,1)*255+.5).astype(np.uint8)
cv2.imwrite('out/apron_a.png',cv2.merge([u8(PA[2]),u8(PA[1]),u8(PA[0]),con]))         # rgba = yellow, white, red, concrete
cv2.imwrite('out/apron_b.png',cv2.merge([u8(pud),u8(st),u8(tone),u8(cr/255.)]))        # rgba = tone, stain, puddle, tar
# ---- the wider ground: paved or grass, 2400 m across
from geo import *
OFF=12.3;S=2048;R=1200.;M=np.zeros((S,S),np.uint8);T=np.full((S,S),110,np.uint8);Fo=np.zeros((S,S),np.uint8)
pt=lambda p:(lambda q:(int((q[0]+R)/(2*R)*S*8),int((q[1]+OFF+R)/(2*R)*S*8)))(loc(p))
d2=json.load(open('/tmp/osm.json'))
for e in d2['elements']:
    if e['type']!='way':continue
    t=e.get('tags',{});g=np.array([pt(p) for p in e['geometry']],np.int32);aw=t.get('aeroway')
    if t.get('landuse')=='forest' or t.get('natural')=='wood': cv2.fillPoly(Fo,[g],255,cv2.LINE_AA,3)
for e in d2['elements']:
    if e['type']!='way':continue
    t=e.get('tags',{});g=np.array([pt(p) for p in e['geometry']],np.int32);aw=t.get('aeroway')
    if aw=='apron': cv2.fillPoly(M,[g],255,cv2.LINE_AA,3);cv2.fillPoly(T,[g],118,cv2.LINE_AA,3)
    elif aw in('taxiway','runway','taxilane'): w=45 if aw=='runway' else 21;cv2.polylines(M,[g],False,255,int(w/(2*R)*S),cv2.LINE_AA,3);cv2.polylines(T,[g],False,88 if aw=='runway' else 104,int(w/(2*R)*S),cv2.LINE_AA,3)
    elif t.get('highway') in('primary','secondary','tertiary','unclassified','service','residential'): cv2.polylines(M,[g],False,255,max(1,int(7/(2*R)*S)),cv2.LINE_AA,3)
    elif t.get('amenity')=='parking' or 'building' in t: cv2.fillPoly(M,[g],255,cv2.LINE_AA,3)
cv2.imwrite('out/far.png',cv2.merge([Fo,T,M]));print('forest px',(Fo>0).mean(),'paved',(M>0).mean())
prev=np.zeros(tone.shape+(3,),np.float32);t3=np.dstack([tone*.98,tone,tone]);prev[:]=t3*(1-.5*np.clip(st,0,1))[...,None]
for a,c in((PA[0],(.1,.6,.8)),(PA[1],(.8,.8,.8)),(PA[2],(.15,.15,.6))): k=np.clip((a-.5)*8+.5,0,1)[...,None]*.8;prev=prev*(1-k)+np.array(c)*k
cv2.imwrite('prev.jpg',(np.clip(prev,0,1)[::-1,::-1]*255)[::1,::1].astype(np.uint8)[:, :])
