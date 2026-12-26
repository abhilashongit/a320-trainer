"""Mesh building blocks. Metres; x to the captain's side, y up from the ground, z ahead of the nose."""
import numpy as np, math
from fontTools.ttLib import TTFont
from fontTools.pens.recordingPen import DecomposingRecordingPen
import mapbox_earcut as earcut
Y=np.array([0,1.,0])
def nz(v): v=np.asarray(v,float); return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-12)
# texture layers
CONC,ASPH,CORT,METAL,BRUSH,PLAST,GRASS,GRAV=range(8)
# patterns drawn by the shader
P0,PANEL,CORR,VJOINT,HAZ,BAND,LOUV,TREAD,WIN,SCREENP,SHUT,WOOD=range(12)
class Look:
    def __init__(s,rgb,rough=.6,metal=0.,layer=METAL,pat=P0,glow=0.): s.rgb=np.array(rgb,float);s.rough=rough;s.metal=metal;s.layer=layer;s.pat=pat;s.glow=glow
    def but(s,**k):
        o=Look(s.rgb,s.rough,s.metal,s.layer,s.pat,s.glow)
        for a,b in k.items(): setattr(o,a,np.array(b,float) if a=='rgb' else b)
        return o
class Mesh:
    def __init__(s,name): s.name=name;s.P=[];s.N=[];s.U=[];s.L=[];s.T=[];s.n=0
    def add(s,P,N,T,look,U=None):
        P=np.asarray(P,float).reshape(-1,3);N=np.broadcast_to(np.asarray(N,float),P.shape).copy();T=np.asarray(T,int).reshape(-1,3)
        if U is None:
            t=np.cross(Y,N);l=np.linalg.norm(t,axis=1);t[l<.2]=[1,0,0];t=nz(t);b=np.cross(N,t);U=np.stack([(P*t).sum(1),(P*b).sum(1)],1)
        # triangles turned so that they face the way the normals do
        a,b,c=P[T[:,0]],P[T[:,1]],P[T[:,2]];f=(np.cross(b-a,c-a)*(N[T[:,0]]+N[T[:,1]]+N[T[:,2]])).sum(1)<0
        T=T.copy();T[f]=T[f][:,[0,2,1]]
        s.P.append(P);s.N.append(nz(N));s.U.append(np.asarray(U,float));s.T.append(T+s.n);s.n+=len(P)
        s.L.append(np.tile(np.r_[look.rgb,look.rough,look.metal,look.layer,look.pat,look.glow],(len(P),1)))
    def merge(s,o,R=None,t=(0,0,0)):
        for P,N,U,L,T in o.parts():
            if R is not None: P=P@R.T;N=N@R.T
            s.P.append(P+np.asarray(t,float));s.N.append(N);s.U.append(U);s.L.append(L);s.T.append(T+s.n);s.n+=len(P)
    def parts(s):
        P,N,U,L,T=s.arrays();yield P,N,U,L,T
    def arrays(s):
        return (np.concatenate(s.P),np.concatenate(s.N),np.concatenate(s.U),np.concatenate(s.L),np.concatenate(s.T)) if s.P else (np.zeros((0,3)),)*2+(np.zeros((0,2)),np.zeros((0,8)),np.zeros((0,3),int))
    # ---- shapes
    def quad(s,a,b,c,d,look,seg=1.0,U=None,N=None):
        """a b c d round the edge; cut into pieces no longer than seg so that the baked light has somewhere to live."""
        a,b,c,d=[np.asarray(p,float) for p in(a,b,c,d)]
        n=nz(np.cross(b-a,d-a)) if N is None else np.asarray(N,float)
        if np.linalg.norm(np.cross(b-a,d-a))<1e-9: n=nz(np.cross(c-b,d-b)) if N is None else N
        nu=max(1,int(math.ceil(max(np.linalg.norm(b-a),np.linalg.norm(c-d))/seg)));nv=max(1,int(math.ceil(max(np.linalg.norm(d-a),np.linalg.norm(c-b))/seg)))
        u,v=np.meshgrid(np.linspace(0,1,nu+1),np.linspace(0,1,nv+1));u=u.ravel()[:,None];v=v.ravel()[:,None]
        P=(a*(1-u)+b*u)*(1-v)+(d*(1-u)+c*u)*v
        i=np.arange(nu*nv);i=i+i//nu;w=nu+1
        T=np.concatenate([np.stack([i,i+1,i+w+1],1),np.stack([i,i+w+1,i+w],1)])
        if U is not None: Ua,Ub,Uc,Ud=[np.asarray(q,float) for q in U];U=(Ua*(1-u)+Ub*u)*(1-v)+(Ud*(1-u)+Uc*u)*v
        s.add(P,n,T,look,U)
    def box(s,c,size,look,R=None,seg=1.0,skip='',bevel=0.):
        c=np.asarray(c,float);h=np.asarray(size,float)/2;R=np.eye(3) if R is None else np.asarray(R,float)
        ax=[R[:,0],R[:,1],R[:,2]]
        for k,(i,j) in enumerate([(1,2),(2,0),(0,1)]):
            for sg in(1,-1):
                if ('xyz'[k]+('+' if sg>0 else '-')) in skip: continue
                o=c+ax[k]*h[k]*sg;p=ax[i]*(h[i]-bevel);q=ax[j]*(h[j]-bevel)
                s.quad(o-p-q,o+p-q,o+p+q,o-p+q,look,seg,N=ax[k]*sg)
        if bevel>0:
            for k,(i,j) in enumerate([(1,2),(2,0),(0,1)]):
                for a in(1,-1):
                    for b in(1,-1):
                        n=nz(ax[i]*a+ax[j]*b);e=ax[k]*(h[k]-bevel)
                        p=c+ax[i]*a*h[i]+ax[j]*b*(h[j]-bevel);q=c+ax[i]*a*(h[i]-bevel)+ax[j]*b*h[j]
                        s.quad(p-e,p+e,q+e,q-e,look,seg,N=n)
            for a in(1,-1):
                for b in(1,-1):
                    for d in(1,-1):
                        n=nz(ax[0]*a+ax[1]*b+ax[2]*d);g=[a,b,d]
                        V=[c+sum(ax[m]*g[m]*(h[m]-(0 if m==k else bevel)) for m in range(3)) for k in range(3)]
                        s.add(V,n,[[0,1,2]],look)
    def beam(s,a,b,w,h,look,seg=1.0,up=Y,ends=True):
        a,b=np.asarray(a,float),np.asarray(b,float);d=nz(b-a);x=np.cross(up,d)
        if np.linalg.norm(x)<.05: x=np.cross([0,0,1.],d)
        x=nz(x);y=np.cross(d,x);s.box((a+b)/2,(w,h,np.linalg.norm(b-a)),look,np.stack([x,y,d],1),seg,'' if ends else 'z+z-')
    def tube(s,pts,r,look,k=8,seg=1.0,caps=False,r2=None,closed=False):
        pts=np.asarray(pts,float);Q=[pts[0]]
        for a,b in zip(pts[:-1],pts[1:]):
            m=max(1,int(math.ceil(np.linalg.norm(b-a)/seg)));Q+=[a+(b-a)*i/m for i in range(1,m+1)]
        Q=np.array(Q);m=len(Q);D=np.gradient(Q,axis=0);
        if closed: D[0]=D[-1]=Q[1]-Q[-2]
        D=nz(D);x=np.cross(Y,D[0]);x=nz(x) if np.linalg.norm(x)>.05 else np.array([1.,0,0]);A=np.arange(k)/k*2*math.pi
        L=np.r_[0,np.cumsum(np.linalg.norm(np.diff(Q,axis=0),axis=1))]
        R=np.full(m,r) if r2 is None else r+(r2-r)*L/L[-1]
        V=[];Ns=[];Us=[]
        for i in range(m):
            x=nz(x-D[i]*(x@D[i]));y=np.cross(D[i],x);n=np.cos(A)[:,None]*x+np.sin(A)[:,None]*y
            V.append(Q[i]+n*R[i]);Ns.append(n);Us.append(np.stack([A*r,np.full(k,L[i])],1))
        i,j=np.meshgrid(np.arange(m-1),np.arange(k),indexing='ij');i=i.ravel();j=j.ravel();a=i*k+j;b=i*k+(j+1)%k
        T=np.concatenate([np.stack([a,b,b+k],1),np.stack([a,b+k,a+k],1)])
        s.add(np.concatenate(V),np.concatenate(Ns),T,look,np.concatenate(Us))
        if caps:
            for e,sg in((0,-1),(m-1,1)): s.add(np.r_[[Q[e]],V[e]],D[e]*sg,[[0,1+q,1+(q+1)%k] for q in range(k)],look)
    def cyl(s,a,b,r,look,k=20,seg=1.0,caps=True,r2=None): s.tube([a,b],r,look,k,seg,caps,r2)
    def lathe(s,c,axis,prof,look,k=20,a0=0,a1=2*math.pi,ref=None):
        """prof: [(along, radius)...]; smooth"""
        axis=nz(axis);x=np.cross(Y,axis) if ref is None else np.asarray(ref,float);x=nz(x) if np.linalg.norm(x)>.05 else np.array([1.,0,0]);y=np.cross(axis,x)
        prof=np.asarray(prof,float);full=abs(a1-a0-2*math.pi)<1e-6;A=np.linspace(a0,a1,k+1);m=len(prof)
        d=np.gradient(prof,axis=0);V=[];Ns=[];U=[]
        for i,(t,r) in enumerate(prof):
            rad=np.cos(A)[:,None]*x+np.sin(A)[:,None]*y;V.append(np.asarray(c)+axis*t+rad*r);Ns.append(rad*d[i,0]-axis*d[i,1]);U.append(np.stack([A*max(prof[:,1]),np.full(k+1,t)],1))
        i,j=np.meshgrid(np.arange(m-1),np.arange(k),indexing='ij');i=i.ravel();j=j.ravel();a=i*(k+1)+j;w=k+1
        s.add(np.concatenate(V),np.concatenate(Ns),np.concatenate([np.stack([a,a+1,a+w+1],1),np.stack([a,a+w+1,a+w],1)]),look,np.concatenate(U))
    def poly(s,pts2,to3,n,look,seg=None):
        """flat polygon (list of rings) placed by to3(xy)->xyz"""
        rings=[np.asarray(r,float) for r in pts2];V=np.concatenate(rings);T=earcut.triangulate_float64(V,np.cumsum([len(r) for r in rings]).astype(np.uint32)).reshape(-1,3)
        s.add(to3(V),n,T,look)
    def loft(s,rings,look,U=None,close=True,looks=None):
        """rings: m x k x 3, smooth shaded"""
        R=np.asarray(rings,float);m,k=R.shape[:2]
        du=(np.roll(R,-1,1)-np.roll(R,1,1)) if close else np.gradient(R,axis=1);dv=np.gradient(R,axis=0);n=np.cross(du,dv);ln=np.linalg.norm(n,axis=-1,keepdims=True)
        c=R.mean(1,keepdims=True);n=np.where(ln>1e-9,n/np.maximum(ln,1e-9),0);flip=((n*(R-c)).sum(-1).mean()<0);n=-n if flip else n
        bad=np.linalg.norm(n,axis=-1)<.5
        for i in range(m):
            if bad[i].any(): n[i]=nz(R[max(i-1,0)].mean(0)*0+ (c[i,0]-c[(i+1) if i==0 else i-1,0]))
        kk=k if close else k-1;i,j=np.meshgrid(np.arange(m-1),np.arange(kk),indexing='ij');i=i.ravel();j=j.ravel();a=i*k+j;b=i*k+(j+1)%k
        T=np.concatenate([np.stack([a,b,b+k],1),np.stack([a,b+k,a+k],1)])
        if U is None:
            L=np.r_[0,np.cumsum(np.linalg.norm(np.diff(c[:,0],axis=0),axis=1))];U=np.stack(np.meshgrid(L,np.arange(k)/k,indexing='ij'),-1)[...,::1]
        s.add(R.reshape(-1,3),n.reshape(-1,3),T,look,np.asarray(U).reshape(-1,2))
def basis(d,up=Y):
    d=nz(d);x=nz(np.cross(up,d));return np.stack([x,np.cross(d,x),d],1)
_f={}
def glyphs(text,path,size,wght=None):
    """outlines of a line of text: list of polygons (rings), width"""
    key=(path,wght)
    if key not in _f:
        f=TTFont(path)
        if wght and 'fvar' in f:
            from fontTools.varLib.instancer import instantiateVariableFont;f=instantiateVariableFont(f,dict(wght=wght,**({'wdth':100} if any(a.axisTag=='wdth' for a in f['fvar'].axes) else {})))
        _f[key]=f
    f=_f[key];gs=f.getGlyphSet();cm=f.getBestCmap();k=size/f['head'].unitsPerEm;x=0;out=[]
    from shapely.geometry import Polygon
    for ch in text:
        g=cm.get(ord(ch),'.notdef');pen=DecomposingRecordingPen(gs);gs[g].draw(pen);R=[];cur=[]
        for op,a in pen.value:
            if op=='moveTo':cur=[a[0]]
            elif op=='lineTo':cur.append(a[0])
            elif op=='qCurveTo':
                pts=[cur[-1]]+list(a)
                if a[-1] is None: a=list(a[:-1]);pts=[((a[0][0]+a[-1][0])/2,(a[0][1]+a[-1][1])/2)]+a+[((a[0][0]+a[-1][0])/2,(a[0][1]+a[-1][1])/2)];cur=[pts[0]]
                p0=pts[0];off=pts[1:-1];end=pts[-1]
                for i,c in enumerate(off):
                    e=end if i==len(off)-1 else((c[0]+off[i+1][0])/2,(c[1]+off[i+1][1])/2)
                    for t in(.33,.67,1.):cur.append(((1-t)**2*p0[0]+2*t*(1-t)*c[0]+t*t*e[0],(1-t)**2*p0[1]+2*t*(1-t)*c[1]+t*t*e[1]))
                    p0=e
            elif op=='curveTo':
                p0,(c1,c2,e)=cur[-1],a
                for t in(.25,.5,.75,1.):cur.append(tuple((1-t)**3*p0[q]+3*t*(1-t)**2*c1[q]+3*t*t*(1-t)*c2[q]+t**3*e[q] for q in(0,1)))
            elif op in('closePath','endPath'):
                if len(cur)>2:
                    r=np.array(cur);r=r[np.r_[True,np.linalg.norm(np.diff(r,axis=0),axis=1)>1e-6]]
                    if np.linalg.norm(r[0]-r[-1])<1e-6:r=r[:-1]
                    if len(r)>2:R.append(r*k+[x,0])
                cur=[]
        # outer rings and their holes
        P=[(Polygon(r).buffer(0),r) for r in R];P.sort(key=lambda a:-a[0].area);used=[]
        for q,r in P:
            for o in used:
                if o[0].contains(q.representative_point()) and not any(Polygon(h).contains(q.representative_point()) for h in o[1][1:]): o[1].append(r);break
            else: used.append((q,[r]))
        out+=[u[1] for u in used];x+=gs[g].width*k
    return out,x
def text(m,s,path,size,origin,right,up,look,depth=0.,side=None,wght=None,centre=True):
    G,w=glyphs(s,path,size,wght);o=np.asarray(origin,float);r=nz(right);u=nz(up);n=np.cross(r,u);o=o-(r*w/2 if centre else 0)
    for rings in G:
        m.poly(rings,lambda V:o+V[:,:1]*r+V[:,1:]*u+n*depth,n,look)
        if depth>0:
            for ring in rings:
                a=ring;b=np.roll(ring,-1,0);k=len(a);e=b-a;nn=nz(np.stack([e[:,1],-e[:,0]],1));
                ar=(a[:,0]*b[:,1]-b[:,0]*a[:,1]).sum();nn=nn if ar*(1 if ring is rings[0] else -1)>0 else -nn
                Pa=o+a[:,:1]*r+a[:,1:]*u;Pb=o+b[:,:1]*r+b[:,1:]*u;V=np.concatenate([Pa,Pb,Pb+n*depth,Pa+n*depth]);N3=np.tile(nn[:,:1]*r+nn[:,1:]*u,(4,1));i=np.arange(k)
                m.add(V,N3,np.concatenate([np.stack([i,i+k,i+2*k],1),np.stack([i,i+2*k,i+3*k],1)]),side or look)
    return w
