import numpy as np,math,time,struct,json,cv2,sys
from embreex import rtcore_scene as rtcs
from embreex.mesh_construction import TriangleMesh
from kit import *
import terminal as TM,stand as ST
t0=time.time();rng=np.random.default_rng(1)
M=TM.front()+TM.rest()+TM.masts()+ST.ground_things()
door=(1.98,8.0);piv=lambda x:(x+6.6,8.0)
for no,dk,p in((5,True,piv(0)),(4,True,piv(-45)),(6,False,(54.8,8.6)),(3,False,(-79.5,8.4))): M+=ST.jetway(no,dk,p)[0]
M.append(ST.a320('next',(-45,13.05)));own=ST.a320('own',(0,13.05),tail=[.55,.56,.57]);M.append(own)
D={m.name:m.arrays() for m in M}
tr=[]
for n,(P,N,U,L,T) in D.items():
    if n in('letters',) or ('glass' in n and n!='front_glass' and n!='wings_glass'): continue
    tr.append(P[T].astype(np.float32))
P0_,_,_,_,T0_=D['masts'];tn=np.concatenate(tr[:0]+[D[n][0][D[n][4]].astype(np.float32) for n in D if n not in('letters','masts') and not('glass' in n and n not in('front_glass','wings_glass'))]);sn=rtcs.EmbreeScene();TriangleMesh(sn,tn);tr=np.concatenate(tr);sc=rtcs.EmbreeScene();TriangleMesh(sc,tr);print('triangles',len(tr),time.time()-t0)
def occ(o,d): return sc.run(np.ascontiguousarray(o,np.float32),np.ascontiguousarray(d,np.float32),query='OCCLUDED')<0   # True: nothing in the way
def occn(o,d): return sn.run(np.ascontiguousarray(o,np.float32),np.ascontiguousarray(d,np.float32),query='OCCLUDED')<0
def sun(x,y): x,y=math.radians(x),math.radians(y);v=np.array([0,-math.sin(x),math.cos(x)]);return np.array([math.sin(y)*v[2],v[1],math.cos(y)*v[2]])
SUNS=[sun(-16,-123),sun(-5,-128),sun(-40,-114)];print(np.round(SUNS,2))
def tb(n): a=np.where(np.abs(n[:,:1])<.7,[[1.,0,0]],[[0,1.,0]]);t=nz(np.cross(a,n));return t,np.cross(n,t)
def visible(P,N,s,k,size):
    """share of the sun's disc seen"""
    t,b=tb(s[None]);r=np.zeros(len(P));f=(N@s)>-.05;i=np.nonzero(f)[0]
    if not len(i): return r
    for q in range(k):
        a=2.39996*q;u=math.sqrt((q+.5)/k)*size;d=nz(s+t[0]*u*math.cos(a)+b[0]*u*math.sin(a));r[i]+=occ(P[i],np.tile(d,(len(i),1)))
    return r/k
def hemi(P,N,k,seed=0):
    t,b=tb(N);r=np.zeros(len(P));j=np.random.default_rng(seed).random(len(P))*6.283
    for q in range(k):
        u=(q+.5)/k;rr=math.sqrt(u);a=2.39996*q+j;d=t*(rr*np.cos(a))[:,None]+b*(rr*np.sin(a))[:,None]+N*math.sqrt(1-u);r+=occ(P,d)
    return r/k
def cone_up(P,k=10):
    r=np.zeros(len(P));w=np.array([-.18,1,-.05])
    for q in range(k): a=2.39996*q;u=math.sqrt((q+.5)/k)*.16;d=nz(w+[u*math.cos(a),0,u*math.sin(a)]);r+=occ(P,np.tile(d,(len(P),1)))
    return r/k
# ---- lamps: (place, direction, half-angle cosines, colour, strength)
OFF=TM.OFF;LMP=[];FL=np.array([1.,.83,.60])
for x,z in((110.4,9.3),(64.8,8.4),(18.8,7.6),(-25.1,6.9),(-69.2,6.5),(-106.3,23.7)):
    for k in(0,2,4,5,6):
        t=k*math.pi/4;d=nz([math.cos(t),-.62,math.sin(t)]) if k!=5 else nz([0,-.7,-1]);LMP.append((np.array([x+1.25*math.cos(t),17.8,z+OFF+1.25*math.sin(t)])+d*.8,d,.90,.12,FL,1500.))
zs=TM.zf(TM.SKIRT)+1.35
for i in range(0,62,2): x=-80+i*3.0;LMP.append((np.array([x,4.66,zs]),np.array([0,-1.,0]),.8,.1,np.array([1,.88,.70]),42.))
for no,(px,pz) in((5,piv(0)),(4,piv(-45)),(6,(54.8,8.6)),(3,(-79.5,8.4))):
    lx=TM.LINKS[no]
    for f in(.35,.85): LMP.append((np.array([lx+(px-lx)*f,3.6,15.+(pz-15.)*f]),np.array([0,-1.,0]),.75,.1,np.array([1,.90,.75]),60.))
GL=[]
for x in np.arange(-78,105,4.): 
    for y in(7.2,9.6): GL.append((np.array([x,y,TM.zf(y)-.5]),TM.FN,10.))
    GL.append((np.array([x,2.3,zs+.4]),np.array([0,0,-1.]),12.))
def night(P,N,own_glow=1.):
    E=np.zeros((len(P),3))
    for p,d,c0,c1,col,I in LMP:
        v=p-P;r2=(v*v).sum(1);r=np.sqrt(r2);v=v/r[:,None];cs=(N*v).sum(1);ca=-(v@d);sp=np.clip((ca-c1)/(c0-c1),0,1);sp=sp*sp*(3-2*sp);e=I*np.maximum(cs,0)*sp/(r2+(130. if I>500 else .4));i=np.nonzero(e>.012)[0]
        if len(i): e2=e[i]*occn(P[i],v[i]);E[i]+=e2[:,None]*col
    for p,n,A in GL:
        v=p-P;r2=(v*v).sum(1);v=v/np.sqrt(r2)[:,None];e=2.2*A*np.maximum((N*v).sum(1),0)*np.maximum(-(v@n),0)/np.maximum(r2,1.5);i=np.nonzero(e>.012)[0]
        if len(i): e2=e[i]*occn(P[i],v[i]);E[i]+=e2[:,None]*np.array([1,.86,.66])
    return E
EM=8.;enc=lambda E:np.sqrt(np.clip(E/EM,0,1));u8=lambda a:(np.clip(a,0,1)*255+.5).astype(np.uint8)
hdr=[];blob=b'';vt=0
def put(a):
    global blob;o=len(blob);blob+=a.tobytes();return o
own_tr=None
for n,(P,N,U,L,T) in D.items():
    P=P.copy();o=P+N*.02;gl='glass' in n
    if n=='letters': o=P+N*.05
    vis=np.stack([visible(o,N,s,6 if not gl else 1,.012) for s in SUNS],1) if not gl else np.stack([visible(o,N,s,1,0.) for s in SUNS],1)
    ao=hemi(o,N,56);E=night(o,N);rn=cone_up(o+N*.03) if not gl else cone_up(o+N*.10)
    col=u8(np.c_[vis,ao]);c0=u8(np.c_[enc(E),rn]);c1=u8(np.c_[np.sqrt(np.clip(L[:,:3],0,1)) if not gl else L[:,:3]*(np.array([1,1,.25]) if 'jet' not in n else 1.),L[:,3]]) 
    uv2=np.stack([L[:,5]+8*L[:,6],np.floor(L[:,7]*20)+L[:,4]*.9],1).astype(np.float32);T=T[:,[0,2,1]].astype(np.int32);vt+=len(P)
    hdr.append(dict(name=n,nv=len(P),ni=T.size,p=put(P.astype(np.float32)),n=put(N.astype(np.float32)),u=put(U.astype(np.float32)),v=put(uv2),c=put(col),c0=put(c0),c1=put(c1),i=put(T)))
    print(n,len(P),'vis',vis.mean(0).round(2),'ao',ao.mean().round(2),'E',E.max().round(1),round(time.time()-t0,1),flush=True)
# ---- the ground itself
X0,X1,Z0,Z1=-150,178,-110,54;W,H=2048,1024
x,z=np.meshgrid(X0+(np.arange(W)+.5)*(X1-X0)/W,Z0+(np.arange(H)+.5)*(Z1-Z0)/H);P=np.stack([x.ravel(),np.full(x.size,.02),z.ravel()],1);N=np.tile([0,1.,0],(len(P),1))
vis=np.stack([visible(P,N,s,16,.010) for s in SUNS],1);x2,z2=x[::2,::2],z[::2,::2];P2=np.stack([x2.ravel(),np.full(x2.size,.02),z2.ravel()],1);N2=N[:len(P2)]
up=lambda a:cv2.resize(a.reshape((H//2,W//2)+a.shape[1:]).astype(np.float32),(W,H),interpolation=cv2.INTER_CUBIC)
ao=up(hemi(P2,N2,96));ao=cv2.GaussianBlur(ao,(0,0),1.5);E=cv2.GaussianBlur(up(night(P2,N2)),(0,0),1.2);rn=up(cone_up(P2,24));V=vis.reshape(H,W,3)
cv2.imwrite('out/ground_a.png',cv2.merge([u8(V[...,2]),u8(V[...,1]),u8(V[...,0]),u8(ao)]));e=enc(E);cv2.imwrite('out/ground_b.png',cv2.merge([u8(e[...,2]),u8(e[...,1]),u8(e[...,0]),u8(rn)]))
print('ground E',E.max(),np.percentile(E,[50,90,99]),time.time()-t0)
h=json.dumps(hdr).encode();open('out/airport.bin','wb').write(struct.pack('<4sI',b'LJLJ',len(h))+h+blob);print('verts',vt,'MB',len(blob)/1e6)
cv2.imwrite('g_s.jpg',np.vstack([cv2.imread('out/ground_a.png')[::-1,::-1],cv2.imread('out/ground_b.png')[::-1,::-1]])[::2,::2])
