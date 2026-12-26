import numpy as np,math
from kit import *
from terminal import *
FRAME=Look([.34,.355,.365],.42,.55,METAL);SHEET=Look([.47,.485,.495],.42,.5,METAL,CORR);RUB=Look([.030,.030,.032],.8,0,PLAST);CAB=Look([.50,.50,.47],.5,.2,METAL,PANEL);TYRE=Look([.028,.028,.029],.88,0,PLAST)
SILL=3.42
def wheel(o,c,ax,r,w,look=TYRE,hub=None,k=26):
    ax=nz(ax);c=np.asarray(c,float);h=w/2
    o.lathe(c,ax,[(-h*.55,r*.62),(-h*.9,r*.70),(-h,r*.82),(-h*.8,r*.95),(-h*.35,r),(h*.35,r),(h*.8,r*.95),(h,r*.82),(h*.9,r*.70),(h*.55,r*.62)],look,k)
    H=hub or Look([.58,.59,.60],.4,.6,METAL)
    for s in(1,-1): o.lathe(c+ax*h*.55*s,ax*s,[(0,r*.62),(-.05*r,r*.55),(-.12*r,r*.3),(.10*r,r*.24),(.12*r,.001)],H,k)
def tunnel(o,g,a,b,w,h,post,sec,roof=True):
    """glazed steel tunnel from a to b (floor centre line)"""
    a,b=np.asarray(a,float),np.asarray(b,float);L=np.linalg.norm(b-a);R=basis(b-a);x,y,d=R.T
    P=lambda u,v,t:a+x*u+y*v+d*t
    o.box(P(0,-.17,L/2),[w,.34,L],FRAME,R,.7);o.box(P(0,h+.10,L/2),[w+.06,.22,L],SHEET.but(pat=CORR),R,.7)
    for s in(1,-1):
        o.box(P(s*w/2,-.05,L/2),[.12,.30,L],FRAME,R,.7);o.box(P(s*w/2,h-.02,L/2),[.12,.20,L],FRAME,R,.7);o.box(P(s*(w/2-.02),1.02,L/2),[.05,.06,L],FRAME,R,.9)
        n=max(1,round(L/post));p=L/n
        for i in range(n+1):
            wd=.10 if 0<i<n else .16
            o.beam(P(s*w/2,0,i*p),P(s*w/2,h-.1,i*p),wd,.11,FRAME,.6,up=d)
        for i in range(n):                       # diagonals change direction bay by bay
            t0,t1=(i*p,(i+1)*p) if i%2==0 else((i+1)*p,i*p)
            o.beam(P(s*(w/2-.03),.12,t0),P(s*(w/2-.03),h-.16,t1),.055,.055,FRAME,.7,up=x)
            g.quad(P(s*w/2,.10,i*p+.05),P(s*w/2,.10,(i+1)*p-.05),P(s*w/2,h-.12,(i+1)*p-.05),P(s*w/2,h-.12,i*p+.05),GLASS.but(rgb=[(i*41%64)/64,sec,w/4]),.62,
                   U=[(s*0+i*p,.1),((i+1)*p,.1),((i+1)*p,h),(i*p,h)],N=x*s)
    return P,L,R
def jetway(no,docked,pivot,advert=False):
    o=Mesh(f'jet{no}');g=Mesh(f'jet{no}_glass');lx=LINKS[no];FL=4.92
    # ---- the grey tower block with the stand's number, and the glazed link behind it
    bx=lx-2.7;bz=18.6
    o.box([bx,7.35,bz],[8.0,5.3,3.4],PANELL,seg=.6,skip='y-',bevel=.05);o.box([bx,2.35,bz+.1],[7.8,4.7,3.0],PANELG.but(pat=VJOINT,rgb=[.19,.195,.20]),seg=.6,skip='y-')
    o.box([bx,10.06,bz],[8.12,.12,3.52],ALU,seg=.8);o.box([bx,4.70,bz-.02],[8.06,.10,3.46],DARK,seg=.8)
    o.box([bx-1.6,1.1,bz-1.42],[1.0,2.1,.06],DARK,seg=.5);o.box([bx+1.2,3.2,bz-1.42],[.9,1.1,.06],BLACK);o.box([bx+2.6,1.5,bz-1.5],[.7,1.1,.2],Look([.7,.1,.06],.5,.1,PLAST),bevel=.02)
    o.box([bx,.10,bz],[9.0,.20,4.6],HAZARD,seg=.6,skip='y-')
    nb=np.array([bx-1.9,8.85,bz-1.74]);o.box(nb,[1.62,1.62,.07],YEL,seg=.5);text(o,str(no),SANU,1.55,nb+[0,-.52,-.04],[-1,0,0],Y,BLACK,0,None,600)
    nb=np.array([bx+4.04,8.85,bz]);o.box(nb,[.07,1.62,1.62],YEL,seg=.5);text(o,str(no),SANU,1.55,nb+[.04,-.52,0],[0,0,-1],Y,BLACK,0,None,600)
    tunnel(o,g,[lx,FL,bz+1.7],[lx,FL+.08,zf(5)-.1],2.5,2.75,1.45,.1)
    # ---- rotunda on its column, on the block's captain-side corner
    rc=np.array([lx+.15,0,bz-3.3]);piv=np.array([pivot[0],0,pivot[1]]);dh=nz(piv-rc)
    o.box([lx,FL+1.35,bz-1.9],[2.5,3.0,1.2],CAB,seg=.6)
    o.lathe(rc+[0,FL-.35,0],Y,[(0,1.72),(3.45,1.72)],SHEET,40);o.lathe(rc+[0,FL+3.1,0],Y,[(0,1.72),(0.,1.86),(.16,1.86),(.24,1.6),(.32,.02)],FRAME,40);o.lathe(rc+[0,FL-.35,0],-Y,[(0,1.72),(.0,1.80),(.22,1.80),(.32,1.0),(.33,.5)],FRAME,40)
    o.lathe(rc,Y,[(0,.95),(.10,.95),(.12,.80),(.13,.50),(FL-.65,.50)],Look([.62,.63,.63],.45,.4,METAL),28)
    for k in range(10): t=k*math.pi/5;o.cyl(rc+[.85*math.cos(t),.1,.85*math.sin(t)],rc+[.85*math.cos(t),.17,.85*math.sin(t)],.035,STEEL,6)
    o.lathe(rc+[0,FL+3.42,0],Y,[(0,.12),(.12,.12),(.2,.02)],Look([.95,.45,.05],.3,0,PLAST,P0,1.5),10)
    # ---- two telescoping tunnels, sloping down to the cab
    D=np.linalg.norm(piv-rc);cf=SILL+.02;p0=rc+dh*1.35+[0,FL,0];p3=piv-dh*1.75+[0,cf,0];along=p3-p0;Lt=np.linalg.norm(along);e=along/Lt;ov=3.0;la=(Lt+ov)*.47
    Pi,Li,Ri=tunnel(o,g,p0,p0+e*la,2.28,2.42,1.32,.3)
    Po,Lo,Ro=tunnel(o,g,p0+e*(la-ov)-[0,.16,0],p3-[0,.16,0],2.78,2.86,1.45,.6)
    x,y,d=Ro.T
    for t in(.0,): 
        for s in(1,-1): o.box(Po(s*1.27,1.35,t),[.30,2.9,.14],FRAME,Ro,.6)
        o.box(Po(0,2.68,t),[2.8,.36,.14],FRAME,Ro,.6);o.box(Po(0,-.06,t),[2.8,.5,.14],FRAME,Ro,.6)
        o.box(Po(0,2.52,t-.03),[2.34,.08,.12],RUB,Ro);[o.box(Po(s*1.15,1.2,t-.03),[.06,2.6,.12],RUB,Ro) for s in(1,-1)]
    # guide rails, cable tray and the hanging loops of cable underneath
    for s in(1,-1): o.box(Pi(s*.95,-.42,Li/2),[.12,.16,Li],FRAME,Ri,.9)
    o.box(Po(1.55,-.28,Lo/2),[.22,.14,Lo*.94],STEEL,Ro,.9)
    for k in range(7):
        t0=Lo*.08+k*.62;s=np.linspace(0,1,9);o.tube([Po(1.55,-.36-.75*math.sin(math.pi*q),t0+.62*q*.9) for q in s],.022,RUB,6,.5)
    # ---- the wheel bogie with its two lift columns
    tb=Lo*.62;m=Po(0,0,tb);mz=np.array([m[0],0,m[2]])
    for s in(1,-1):
        q=mz+x*s*1.72;o.beam(q+[0,.95,0],q+[0,m[1]+3.75,0],.30,.34,FRAME,.6,up=d);o.box(q+[0,m[1]+3.82,0],[.36,.12,.40],DARK,Ro);o.beam(q+[0,.95,0],q+[0,m[1]+1.0,0],.40,.44,FRAME,.6,up=d)
        o.box(q+[0,m[1]+1.9,0]+x*s*.22,[.14,.5,.3],PANELL,Ro,.5)
    o.beam(mz-x*2.0+[0,m[1]-.50,0],mz+x*2.0+[0,m[1]-.50,0],.32,.30,FRAME,.6);o.beam(mz-x*1.95+[0,1.0,0],mz+x*1.95+[0,1.0,0],.42,.40,FRAME,.6)
    for s in(1,-1): o.beam(mz+x*s*1.5+[0,1.2,0],mz-x*s*1.5+[0,m[1]-.65,0],.09,.09,FRAME,.7)
    o.box(mz+[0,.78,0],[1.1,.34,1.5],DARK,Ro,.5,bevel=.04)
    wd=nz(x*.55+d*.83);wx=nz(np.cross(Y,wd))
    for s in(1,-1): wheel(o,mz+wx*s*.62+[0,.53,0],wx,.53,.36);o.box(mz+wx*s*.98+[0,.55,0],[.10,.5,1.5],HAZARD,np.stack([wx,Y,wd],1),.4)
    o.box(mz+wd*.95+[0,.45,0],[1.7,.22,.10],HAZARD,np.stack([wx,Y,wd],1),.4)
    # ---- cab: round corrugated drum on the pivot, then the square head facing the door
    out=np.array([-1.,0,0]) if docked else nz(dh+np.array([-.5,0,-.35]));sx=np.cross(Y,out);RC=np.stack([sx,Y,out],1);c=piv+[0,cf,0]
    a0=math.atan2(1,0)
    o.lathe(c+[0,-.32,0],Y,[(0,1.95),(3.28,1.95)],SHEET.but(rgb=[.46,.47,.465]),44);o.lathe(c+[0,2.96,0],Y,[(0,1.95),(0,2.06),(.12,2.06),(.2,1.8),(.26,.02)],FRAME,44);o.lathe(c+[0,-.30,0],-Y,[(0,1.95),(0,2.02),(.2,2.02),(.3,.02)],FRAME,44)
    Q=lambda u,v,t:c+sx*u+Y*v+out*t
    HL=2.55;W=3.35
    o.box(Q(0,-.18,1.2+HL/2),[W,.34,HL],FRAME,RC,.5);o.box(Q(0,2.92,1.2+HL/2),[W+.06,.24,HL+.1],CAB,RC,.5,bevel=.03)
    t0,t1=1.0,1.2+HL
    for s in(1,-1):
        # side wall with an operator's window
        w0,w1,v0,v1=t0+1.25,t1-.42,1.02,2.18
        for (ta,tb_,va,vb) in((t0,w0,0,2.8),(w1,t1,0,2.8),(w0,w1,0,v0),(w0,w1,v1,2.8)): o.box(Q(s*(W/2-.05),(va+vb)/2,(ta+tb_)/2),[.10,vb-va,tb_-ta],CAB,RC,.4)
        g.quad(Q(s*(W/2-.03),v0,w0),Q(s*(W/2-.03),v0,w1),Q(s*(W/2-.03),v1,w1),Q(s*(W/2-.03),v1,w0),GLASS.but(rgb=[.3,.9,.5]),.5,U=[(w0,v0),(w1,v0),(w1,v1),(w0,v1)],N=sx*s)
        for va in(v0,v1): o.box(Q(s*(W/2),va,(w0+w1)/2),[.05,.06,w1-w0+.1],RUB,RC)
        for ta in(w0,w1): o.box(Q(s*(W/2),(v0+v1)/2,ta),[.05,v1-v0,.06],RUB,RC)
        o.box(Q(s*(W/2+.05),2.45,t1-.25),[.12,.16,.24],Look([.9,.92,.95],.2,0,PLAST,P0,3.),RC)
        o.box(Q(s*(W/2+.01),.35,(t0+t1)/2),[.03,.20,t1-t0-.2],HAZARD,RC,.4)
        # flank panels between drum and head
        o.quad(Q(s*1.5,-.3,.6),Q(s*W/2,-.3,t0),Q(s*W/2,2.95,t0),Q(s*1.5,2.95,.6),CAB,.5)
    # the inside, seen past the edge of the canopy: floor, lit ceiling, console
    o.quad(Q(-W/2,.005,.2),Q(W/2,.005,.2),Q(W/2,.005,t1+.5),Q(-W/2,.005,t1+.5),Look([.10,.105,.11],.8,0,PLAST,TREAD),.5,N=Y);o.quad(Q(-W/2,2.79,.2),Q(W/2,2.79,.2),Q(W/2,2.79,t1),Q(-W/2,2.79,t1),WHITEL.but(glow=.25),.5,N=-Y)
    o.box(Q(-1.15,.55,t1-.62),[.7,1.1,.42],PANELL,RC,.4,bevel=.03);o.box(Q(-1.15,1.18,t1-.60),[.62,.05,.40],BLACK,RC);o.box(Q(-1.15,1.42,t1-.72),[.42,.30,.05],Look([.10,.35,.55],.2,0,PLAST,P0,1.),RC)
    # floor lip and rubber bumper against the fuselage
    gap=pivot[0]-t1-1.98-(0 if no==5 else -45.) if docked else .75
    o.box(Q(0,-.12,t1+gap/2-.05),[W-.3,.16,max(gap-.1,.2)],FRAME,RC,.5);o.cyl(Q(-W/2+.2,-.10,t1+gap-.10),Q(W/2-.2,-.10,t1+gap-.10),.10,RUB,12)
    # ---- canopy: folded fabric hoops leaning out to the aircraft
    K=11;ringsn=[]
    prof=[(-W/2+.04,-.1),(-W/2+.04,2.2),(-W/2+.22,2.72),(-W/2+.62,3.02),(0,3.06),(W/2-.62,3.02),(W/2-.22,2.72),(W/2-.04,2.2),(W/2-.04,-.1)]
    pr=[];
    for (a,b) in zip(prof[:-1],prof[1:]):
        for q in np.linspace(0,1,7)[:-1]: pr.append((a[0]+(b[0]-a[0])*q,a[1]+(b[1]-a[1])*q))
    pr.append(prof[-1]);pr=np.array(pr);reach=gap+.0
    for i in range(2*K+1):
        f=i/(2*K);sw=1.0 if i%2==0 else .955;t=t1-.06+f*(reach+.02)*1.0
        # the top reaches further than the foot, as the fuselage curves away
        R3=np.array([Q(u*sw,v*(.985 if i%2 else 1.0),t+f*(.16*max(v-1.2,0)**2*.42 if docked else .10*v)) for u,v in pr]);ringsn.append(R3)
    CAN=Look([.150,.156,.158],.82,0,PLAST,P0)
    for q in range(2*K):
        A,B=ringsn[q],ringsn[q+1];k=len(A);U=np.r_[np.stack([np.arange(k)*.2,np.full(k,q*.1)],1),np.stack([np.arange(k)*.2,np.full(k,q*.1+.1)],1)];V=np.r_[A,B]
        i=np.arange(k-1);T=np.r_[np.stack([i,i+1,i+k+1],1),np.stack([i,i+k+1,i+k],1)];cc=c+Y*1.3+out*(t1+reach*q/(2*K));tz=(A-A.mean(0)).copy();n=nz(np.cross(np.gradient(A,axis=0),B-A));n=np.where(((A-cc)*n).sum(1,keepdims=True)<0,-n,n)
        o.add(V,np.r_[n,n],T,CAN.but(rgb=CAN.rgb*(1.12 if q%2 else .88)),U);inn=(V-cc);inn-=out*(inn@out)[:,None];o.add(V-nz(inn)*.012,-np.r_[n,n],T,Look([.12,.12,.125],.9,0,PLAST),U)
    o.tube(ringsn[-1],.065,RUB,8,.5)
    # ---- service stair, down from a landing beside the tunnel, with clear hoops over it
    s=-1 if x@np.array([0,0,1.])>0 else 1   # on the side away from the terminal
    tl=Lo-.9;lp=Po(s*(1.39+.55),-.02,tl);o.box(lp,[1.1,.07,1.5],STEEL.but(pat=TREAD),Ro,.5)
    run=nz(np.array([-d[0],0,-d[2]]));drop=lp[1];ns=int(drop/.19);ln=ns*.25;start=lp+run*.75;px=nz(np.cross(Y,run))
    for i in range(ns): q=start+run*(.25*(i+.5))-Y*(drop*(i+1)/ns);o.box(q,[1.0,.035,.26],STEEL.but(pat=TREAD),np.stack([px,Y,run],1),1)
    end=start+run*ln-Y*drop
    for w in(.52,-.52):
        o.beam(start+px*w,end+px*w,.05,.24,FRAME,.6);o.tube([lp+px*w-run*.7+Y*1.0,start+px*w+Y*1.0,end+px*w+Y*1.0],.022,STEEL,6,.7);o.tube([lp+px*w-run*.7+Y*.55,start+px*w+Y*.55,end+px*w+Y*.55],.016,STEEL,5,.9)
        for i in range(0,ns+1,3): q=start+px*w+(end-start)*i/ns;o.tube([q,q+Y*1.0],.018,STEEL,5,1)
    for i in range(0,8):
        q=start+(end-start)*(i/8.);a=np.linspace(0,math.pi,11);o.tube([q+px*.52*math.cos(t)+Y*(1.0+1.15*math.sin(t)) for t in a],.016,STEEL,5,.6)
    wheel(o,end+run*.05+px*.4+Y*.16,px,.16,.08,k=14);wheel(o,end+run*.05-px*.4+Y*.16,px,.16,.08,k=14)
    # lamps under the tunnel and a pre-conditioned air unit slung below
    ac=Po(0,-1.0,Lo*.30);o.box(ac,[1.7,1.0,2.9],WHITEL.but(rgb=[.74,.75,.75]),Ro,.6,bevel=.05);o.box(ac+x*(.86)*(-s*-1)*-1,[.02,.6,1.9],DARK.but(pat=LOUV),Ro,.6);
    for q in(.95,-.95): o.beam(ac+d*q+Y*.5-x*.6,ac+d*q+Y*1.0-x*.6,.08,.08,FRAME);o.beam(ac+d*q+Y*.5+x*.6,ac+d*q+Y*1.0+x*.6,.08,.08,FRAME)
    for t in(.12,.86): q=Po(0,-.45,Lo*t);o.box(q,[.5,.12,.3],DARK,Ro);o.box(q-Y*.065,[.42,.01,.22],LAMP.but(glow=4.),Ro,skip='y+')
    info=dict(outer=[Po(0,0,0),Lo,Ro],w=2.78,h=2.86)
    return [o,g],info
# ---------------------------------------------------------------- A320
WHT=Look([.86,.87,.88],.28,.0,PLAST,WIN)
def a320(name,nose,tail=[.045,.13,.34],detail=1.):
    """nose tip at (x, z=nose[1]); real dimensions: 37.57 m long, 3.95 by 4.14 m body, 35.8 m span, 11.76 m tall"""
    o=Mesh(name);X,Z=nose;CY=4.02;W=WHT
    pr=[(0,.0,-.62),(.06,.20,-.61),(.2,.42,-.58),(.45,.68,-.52),(.8,.93,-.45),(1.2,1.15,-.37),(1.7,1.36,-.27),(2.1,1.49,-.19),(2.6,1.62,-.11),(3.2,1.74,-.05),(4,1.85,-.015),(5,1.93,0),(6.2,1.975,0)]
    st=[(a,b,b*1.045,c) for a,b,c in pr]+[(s,1.975,2.07,0) for s in np.linspace(7.2,24.5,15)]
    for t in np.linspace(.07,1,15): s=24.5+t*13.07;k=1-t**1.75;st.append((s,1.975*max(k*.97+.03,.13),2.07*max(k*.90+.10*(1-t**3)+.0,.15),.95*t**1.55))
    K=40;A=np.arange(K)/K*2*math.pi;Rg=[];U=[]
    for s,rx,ry,dy in st:
        # the nose is flatter above, where the windscreen lies
        ty=np.sin(A);r=np.stack([X+rx*np.cos(A),CY+dy+ry*ty,np.full(K,Z-s)],1)
        if s<4.: f=max(0,1-abs(s-1.6)/2.4);r[:,1]-=np.maximum(ty,0)*ry*.10*f
        Rg.append(r);U.append(np.stack([np.full(K,s),r[:,1]-CY],1))
    W2=W.but(rgb=[.86,.87,.88]);o.loft(Rg,W2,U=U)
    def wing(root,tip,cr,ct,tr,tt,look,n=9,m=22,vertical=False,U=None):
        """root,tip: leading-edge points; chord runs aft (-z)"""
        t=(1-np.cos(np.linspace(0,math.pi,m//2+1)))/2;th=lambda q:5*(.2969*np.sqrt(q)-.126*q-.3516*q*q+.2843*q**3-.1036*q**4);R=[]
        for f in np.linspace(0,1,n):
            le=np.array(root)*(1-f)+np.array(tip)*f;ch=cr*(1-f)+ct*f;tk=tr*(1-f)+tt*f
            up=np.r_[t,t[-2:0:-1]];sg=np.r_[np.ones(len(t)),-np.ones(len(t)-2)];off=sg*th(up)*ch*tk
            p=np.zeros((len(up),3));p[:]=le;p[:,2]-=up*ch;p[:,0 if vertical else 1]+=off;R.append(p)
        o.loft(R,look);e=np.array(R[-1]);c=e.mean(0);k=len(e);o.add(np.r_[[c],e],nz(np.array(tip)-np.array(root)),[[0,1+i,1+(i+1)%k] for i in range(k)],look)
    GR=Look([.42,.435,.445],.35,.2,METAL)
    for s in(1,-1):
        wy=2.95;le=lambda y:Z-11.9-(abs(y)-1.9)*.515
        wing([X+s*1.2,wy-.1,Z-11.5],[X+s*6.4,wy+.38,le(6.4)],6.9,3.85,.145,.118,GR,6);wing([X+s*6.4,wy+.38,le(6.4)],[X+s*16.9,wy+1.25,le(16.9)],3.85,1.55,.118,.105,GR,10)
        wing([X+s*16.9,wy+1.25,le(16.9)],[X+s*17.35,wy+1.62,le(17.4)-.1],1.55,1.25,.10,.09,W.but(pat=P0),4);wing([X+s*17.35,wy+1.62,le(17.4)-.1],[X+s*17.9,wy+3.75,le(17.4)-1.55],1.25,.50,.08,.08,W.but(pat=P0,rgb=tail),6,14,True)
        wing([X+s*.4,5.35,Z-31.6],[X+s*6.22,5.95,Z-35.0],3.6,1.25,.10,.09,W.but(pat=P0),7)
        for f in(4.2,8.4,11.9): p=np.array([X+s*f,wy+.10+(f-1.9)*.083-.22,le(f)-3.3]);o.lathe(p,[0,.05,-1],[(-1.5,.01),(-.9,.16),(0,.24),(1.1,.17),(1.9,.01)],GR,10)
        # LEAP-size nacelle
        c=np.array([X+s*5.75,1.93,Z-9.6]);NAC=W.but(pat=P0,rgb=[.80,.81,.82])
        o.lathe(c,[0,0,-1],[(.35,.88),(.10,.94),(0,1.02),(.06,1.11),(.35,1.20),(1.0,1.27),(1.9,1.25),(2.8,1.10),(3.35,.96)],NAC,36);o.lathe(c,[0,0,-1],[(.0,1.02),(.06,1.115),(.30,1.19)],Look([.72,.73,.74],.18,.9,BRUSH),36)
        o.lathe(c,[0,0,-1],[(.34,.885),(1.05,.90)],DARK,36);o.lathe(c,[0,0,1],[(-1.0,.90),(-1.0,.30)],Look([.035,.036,.04],.35,.6,BRUSH),36);o.lathe(c,[0,0,1],[(-1.05,.30),(-.85,.26),(-.6,.12),(-.48,.001)],Look([.05,.05,.055],.4,.2,PLAST),18)
        for k in range(18):
            a=k*math.pi/9;u=np.array([math.cos(a),math.sin(a),0]);v=np.array([-math.sin(a),math.cos(a),0]);o.quad(c+u*.27+v*.02+[0,0,-.93],c+u*.27+v*.16+[0,0,-1.0],c+u*.90+v*.27+[0,0,-.99],c+u*.90+v*.02+[0,0,-.86],Look([.09,.09,.10],.3,.6,BRUSH),1)
        o.lathe(c,[0,0,-1],[(3.0,.72),(3.6,.70),(4.5,.46)],Look([.32,.31,.30],.4,.8,BRUSH),28);o.lathe(c,[0,0,-1],[(4.2,.34),(5.0,.02)],Look([.30,.29,.28],.4,.8,BRUSH),18);o.lathe(c,[0,0,1],[(-3.35,.96),(-3.3,.70)],DARK,28)
        pyl=np.array([X+s*5.75,3.0,Z-10.9]);o.beam(pyl,pyl+[0,.35,-4.6],.36,.95,NAC.but(rgb=[.7,.71,.72]),1.2)
        # main gear
        m=np.array([X+s*3.8,0,Z-17.71]);o.cyl(m+[0,.55,0],m+[-s*.25,3.0,0],.12,STEEL,12,.6);o.beam(m+[0,1.5,0],m+[-s*1.5,2.7,.1],.09,.09,STEEL);o.box(m+[s*.24,1.9,0],[.04,1.7,1.1],GR,seg=.6)
        for q in(.46,-.46): wheel(o,m+[q,.585,0],[1,0,0],.585,.40)
    wing([X,6.0,Z-29.2],[X,11.70,Z-34.7],5.9,1.95,.105,.10,W.but(pat=P0,rgb=tail),10,20,True);o.loft([[ [X+w*math.cos(a),5.6+h*math.sin(a),Z-zz] for a in A[::4]] for zz,w,h in((26.3,.02,.25),(28,.16,.5),(30,.22,.9))],W.but(pat=P0,rgb=tail))
    # belly fairing, nose gear, doors, cockpit panes
    o.loft([[[X+w*math.cos(a),2.55+h*math.sin(a),Z-zz] for a in A[::2]] for zz,w,h in((10.2,.3,.2),(11.4,1.55,.62),(13,1.95,.86),(18.5,1.98,.88),(20.3,1.5,.62),(21.7,.3,.2))],GR.but(rgb=[.45,.46,.47]))
    n=np.array([X,0,Z-5.07]);o.cyl(n+[0,.4,0],n+[0,2.4,.1],.085,STEEL,12,.6);o.box(n+[0,1.35,.12],[.42,.12,.12],Look([.95,.95,.9],.2,0,PLAST));o.beam(n+[0,1.2,0],n+[0,2.3,1.3],.06,.06,STEEL)
    for q in(.25,-.25): wheel(o,n+[q,.38,0],[1,0,0],.38,.22,k=20)
    for s in(1,-1): o.box(n+[s*.36,1.95,.2],[.03,.62,1.7],W.but(pat=P0),seg=.6)
    DG=Look([.012,.015,.018],.06,0,PLAST)
    def skin(s,ang):   # a point on the nose at station s, angle from the side
        i=np.searchsorted([q[0] for q in st],s);a,b=st[i-1],st[i];f=(s-a[0])/(b[0]-a[0]);rx,ry,dy=[a[k]*(1-f)+b[k]*f for k in(1,2,3)];ff=max(0,1-abs(s-1.6)/2.4) if s<4 else 0;yy=math.sin(ang)
        return np.array([X+rx*math.cos(ang)*1.006,CY+dy+ry*yy*1.006-(max(yy,0)*ry*.10*ff),Z-s+.006])
    for s in(1,-1):
        mir=lambda a:a if s>0 else math.pi-a
        for (sa,aa),(sb,ab),(sc,ac),(sd,ad) in(((1.62,1.50),(1.80,.93),(2.62,1.02),(2.42,1.50)),((1.86,.86),(2.35,.52),(3.05,.70),(2.66,.98)),((2.45,.47),(3.10,.36),(3.42,.62),(3.12,.70))):
            C=[(sa,aa),(sb,ab),(sc,ac),(sd,ad)];q=np.linspace(0,1,5);V=[];
            for v in q:
                for u in q: sx=(C[0][0]*(1-u)+C[1][0]*u)*(1-v)+(C[3][0]*(1-u)+C[2][0]*u)*v;an=(C[0][1]*(1-u)+C[1][1]*u)*(1-v)+(C[3][1]*(1-u)+C[2][1]*u)*v;V.append(skin(sx,mir(an)))
            V=np.array(V);i=np.array([r*5+k for r in range(4) for k in range(4)]);N3=nz(V-np.array([X,CY-.2,Z-4.2]));o.add(V,N3,np.r_[np.stack([i,i+1,i+6],1),np.stack([i,i+6,i+5],1)],DG)
    o.lathe([X,6.12,Z-13.5],Y,[(0,.10),(.1,.09),(.16,.02)],Look([.9,.04,.03],.3,0,PLAST),12);o.box([X,6.35,Z-11.],[.04,.45,.5],W.but(pat=P0));o.box([X,6.32,Z-20.],[.04,.4,.45],W.but(pat=P0))
    return o
# ---------------------------------------------------------------- vehicles and ground equipment
def van(o,x,z,head,L=5.6,H=2.5,W=2.0,col=[.76,.77,.78],stripe=None,car=False):
    """a side outline with wheel arches, drawn across the width and rounded off at the edges"""
    from shapely.geometry import Polygon,Point
    ca,sa=math.cos(head),math.sin(head);R=np.array([[ca,0,sa],[0,1,0],[-sa,0,ca]]);B=Look(col,.24,.05,PLAST);G=Look([.012,.016,.018],.05,0,PLAST);TR=Look([.03,.031,.033],.7,0,PLAST);m=Mesh('v')
    if car: L,H=4.25,1.50;f=L/2;pr=[(-f,.36),(-f-.02,.62),(-f+.03,.98),(-f+.42,1.40),(-f+.85,1.49),(-.35,1.50),(.18,1.44),(f-1.22,1.0),(f-.35,.84),(f-.04,.66),(f,.40),(f-.05,.30),(-f+.05,.30)];wh=(f-.80,-f+.78);r=.31
    else: f=L/2;c=min(1.75,L*.32);pr=[(-f,.42),(-f-.01,.8),(-f+.03,H-.35),(-f+.12,H-.10),(-f+.32,H),(f-c-.15,H),(f-c+.12,H-.08),(f-.98,1.30),(f-.80,1.20),(f-.18,1.04),(f-.02,.88),(f,.44),(f-.06,.33),(-f+.05,.33)];wh=(f-.88,-f+1.05);r=.34
    P=Polygon(pr).buffer(.07,8).buffer(-.07,8).buffer(-.05,8).buffer(.05,8)
    for w in wh: P=P.difference(Point(w,r).buffer(r+.075,20))
    def ring(q,n=.11):
        e=np.array(q.exterior.coords)[:-1];l=np.r_[0,np.cumsum(np.linalg.norm(np.diff(np.r_[e,e[:1]],axis=0),axis=1))];k=int(l[-1]/n);t=np.linspace(0,l[-1],k,False);e=np.r_[e,e[:1]];return np.stack([np.interp(t,l,e[:,0]),np.interp(t,l,e[:,1])],1)
    out=ring(P);nn=np.roll(out,-1,0)-np.roll(out,1,0);nn=nz(np.stack([nn[:,1],-nn[:,0]],1));area=(out[:,0]*np.roll(out[:,1],-1)-np.roll(out[:,0],-1)*out[:,1]).sum();nn=nn if area>0 else -nn
    tum=lambda y:np.where(y>1.05,(y-1.05)*(.20 if car else .075),np.where(y<.6,(.6-y)*.10,0))         # the sides lean in towards the roof
    k=len(out);cols=[]
    for u,ins,a in((-1,.0,0),(-1,.045,1),(-.5,.05,2),(0,.05,2),(.5,.05,2),(1,.045,1),(1,.0,0)):      # a = 0 on the side, 1 at the rounding, 2 across
        q=out-nn*(.05-ins);hw=W/2-tum(q[:,1])-(.0 if a==0 else (.045 if a==1 else 0));xx=(np.sign(u) if a<2 else 1)*(hw if a<2 else 0)+(u*(W/2-.15) if a==2 else 0)
        cols.append(np.stack([xx*np.ones(k) if np.ndim(xx) else np.full(k,xx),q[:,1],q[:,0]],1))
    n3=np.stack([np.zeros(k),nn[:,1],nn[:,0]],1)
    for a in range(6):
        A,Bq=cols[a],cols[a+1];sx=-1 if a==0 else(1 if a==5 else 0);Na=n3 if a not in(0,) else nz(n3*.35+[-1,0,0]);Nb=n3 if a!=5 else nz(n3*.35+[1,0,0]);i=np.arange(k);b=(i+1)%k
        m.add(np.r_[A,Bq],np.r_[Na,Nb],np.r_[np.stack([i,b,b+k],1),np.stack([i,b+k,i+k],1)],B)
    from shapely.geometry import box as sb
    inner=Polygon(out-nn*.05)
    for s in(1,-1):
        for zz in np.arange(-L/2-.1,L/2+.1,.45):                                       # the side in strips, so that light and shade can lie on it
            for y0,y1 in((.2,.6),(.6,1.05),(1.05,1.6),(1.6,2.1),(2.1,2.8)):
                q=inner.intersection(sb(zz,y0,zz+.45,y1))
                for g_ in(getattr(q,'geoms',[q])):
                    if g_.is_empty or g_.geom_type!='Polygon' or g_.area<1e-4: continue
                    e=np.array(g_.exterior.coords)[:-1];m.poly([e],lambda V:np.stack([s*(W/2-tum(V[:,1])),V[:,1],V[:,0]],1),nz([s,.07 if y0<1.05 else (.2 if car else .085),0]),B)
        X=lambda y,d=.008:s*(W/2-float(tum(np.array(y)))+d)
        def pane(pts,lk=G): e=np.array(pts,float);m.poly([e],lambda V:np.stack([s*(W/2-tum(V[:,1])+.007),V[:,1],V[:,0]],1),nz([s,.2 if car else .085,0]),lk)
        f=L/2
        if car: pane([(f-1.42,.98),(.05,.98),(.05,1.40),(.12,1.39)]);pane([(-.02,.98),(-1.05,.98),(-1.05,1.41),(-.02,1.42)]);pane([(-1.12,.98),(-1.62,1.02),(-1.35,1.36),(-1.12,1.40)])
        else:
            pane([(f-1.18,1.28),(f-c-.72,1.28),(f-c-.72,H-.42),(f-c-.02,H-.42)])
            if stripe is None: pane([(f-c-.95,1.30),(f-c-2.05,1.30),(f-c-2.05,H-.42),(f-c-.95,H-.42)])
            for zz in(f-c-.84,f-c-2.15,-f+.55): m.box([X(1.1,.001),1.05,zz],[.004,1.15,.012],TR)
        if stripe is not None:
            pane([(f-.5,.90),(-f+.12,.90),(-f+.12,1.10),(f-.62,1.10)],Look(stripe,.25,0,PLAST))
        for w in wh:
            wheel(m,[s*(W/2-.14),r,w],[1,0,0],r,.21,k=22);m.lathe([s*(W/2-.27),r,w],[s,0,0],[(0,r+.075),(.22,r+.078)],BLACK,16,0,2*math.pi)
        m.box([X(1.2,.10),1.36 if not car else 1.02,f-1.30 if not car else f-1.42],[.18,.26 if not car else .15,.09],BLACK,bevel=.03)
        m.box([s*W*.36,.86 if not car else .72,f-.115 if not car else f-.10],[.34,.17,.10],Look([.80,.83,.86],.08,.2,PLAST),bevel=.03)
        m.box([s*(W/2-.12),1.28 if not car else .92,-f+.012],[.13,.42 if not car else .22,.05],Look([.50,.015,.012],.15,0,PLAST),bevel=.015)
        m.box([X(1.0,.012),1.02 if not car else .86,f-c-.62 if not car else -.35],[.02,.03,.16],BLACK)
    # windscreen, back windows, bumpers, number plates
    if car: a,b=(f-1.24,1.02),(.24,1.42)
    else: a,b=(f-1.02,1.34),(f-c+.09,H-.12)
    d=np.array([b[0]-a[0],b[1]-a[1]]);nw=nz(np.array([d[1],-d[0]]));nw=nw if nw[1]>0 else -nw;o3=lambda u,p:np.array([u,p[1]+nw[1]*.008,p[0]+nw[0]*.008])
    ha=W/2-float(tum(np.array(a[1])))-.10;hb=W/2-float(tum(np.array(b[1])))-.11;m.quad(o3(ha,a),o3(-ha,a),o3(-hb,b),o3(hb,b),G,.6,N=[0,nw[1],nw[0]])
    if car: m.quad([-.60,.98,-f+.055],[.60,.98,-f+.055],[.52,1.36,-f+.40],[-.52,1.36,-f+.40],G,1,N=nz([0,.65,-.75]))
    else:
        for s in(1,-1): m.quad([s*.10,1.32,-f+.0],[s*.80,1.32,-f+.0],[s*.78,H-.45,-f+.018],[s*.10,H-.45,-f+.018],G,1,N=[0,0,-1])
        m.box([0,1.3,-f+.02],[.014,1.7,.03],TR)
    for zz,q in((f-.02,1),(-f+.02,-1)): m.box([0,.50 if not car else .44,zz],[W*.93,.24 if not car else .20,.13],TR,bevel=.05,seg=.6);m.box([0,.66 if q<0 else .52,zz+q*.07],[.50,.11,.012],WHITEL)
    m.box([0,.80 if not car else .62,f-.035 if not car else f-.03],[W*.42,.13,.05],BLACK,bevel=.02);m.box([0,.34,0],[W*.8,.12,L*.8],BLACK,seg=1)
    o.merge(m,R,(x,0,z))
def cart(o,x,z,head,col=[.80,.46,.012]):
    ca,sa=math.cos(head),math.sin(head);R=np.array([[ca,0,sa],[0,1,0],[-sa,0,ca]]);m=Mesh('c');C=Look(col,.5,.1,PLAST)
    m.box([0,.52,0],[1.5,.14,2.9],DARK,seg=.8);m.box([0,1.32,-1.4],[1.5,1.5,.06],C,seg=.7);m.box([0,1.32,1.4],[1.5,1.5,.06],C,seg=.7);m.box([0,2.10,0],[1.56,.07,2.94],C,seg=.7,bevel=.02);m.box([.72,1.0,0],[.05,.85,2.8],C,seg=.7);m.box([-.72,1.35,0],[.03,1.45,2.75],Look(np.array(col)*.75,.8,0,PLAST,VJOINT),seg=.7)
    for s in(1,-1):
        for zz in(1.05,-1.05): wheel(m,[s*.58,.24,zz],[1,0,0],.24,.14,k=14)
    m.beam([0,.42,1.45],[0,.36,2.35],.07,.07,STEEL);o.merge(m,R,(x,0,z))
def tug(o,x,z,head):
    ca,sa=math.cos(head),math.sin(head);R=np.array([[ca,0,sa],[0,1,0],[-sa,0,ca]]);m=Mesh('t');C=Look([.80,.81,.81],.35,.05,PLAST)
    m.box([0,.68,0],[1.45,.66,3.1],C,seg=.7,bevel=.08);m.box([0,1.08,.95],[1.3,.22,1.0],C,seg=.6,bevel=.06);m.box([0,2.02,-.35],[1.4,.07,1.6],C,seg=.7,bevel=.02)
    for s in(1,-1):
        for zz in(.42,-1.12): m.beam([s*.64,1.0,zz],[s*.64,2.0,zz-.04],.06,.06,BLACK)
        for zz in(1.0,-1.0): wheel(m,[s*.62,.34,zz],[1,0,0],.34,.24,k=18)
        m.box([s*.5,.78,1.57],[.2,.14,.05],Look([.9,.9,.88],.1,0,PLAST))
    m.quad([.62,1.05,.42],[-.62,1.05,.42],[-.62,1.98,.38],[.62,1.98,.38],Look([.03,.04,.045],.05,0,PLAST),1.5);m.box([0,1.05,-.5],[1.1,.35,.5],BLACK,bevel=.05);m.box([0,.4,1.6],[1.45,.18,.1],HAZARD,seg=.5);m.lathe([0,2.06,-.3],Y,[(0,.07),(.12,.06),(.16,.01)],Look([.95,.45,.05],.3,0,PLAST,P0,2.),10);o.merge(m,R,(x,0,z))
def cone(o,x,z): o.lathe([x,.03,z],Y,[(0,.17),(.62,.035),(.64,.001)],Look([.85,.17,.03],.55,0,PLAST),14);o.box([x,.02,z],[.4,.04,.4],BLACK,skip='y-');o.lathe([x,.30,z],Y,[(0,.121),(.14,.092)],WHITEL,14)
def gpu(o,x,z,head):
    ca,sa=math.cos(head),math.sin(head);R=np.array([[ca,0,sa],[0,1,0],[-sa,0,ca]]);m=Mesh('g');C=Look([.80,.81,.80],.35,.05,PLAST)
    m.box([0,1.05,0],[1.5,1.25,2.6],C,seg=.6,bevel=.08);m.box([0,.42,0],[1.6,.16,2.8],DARK,seg=.8);
    for s in(1,-1):
        m.box([s*.755,1.15,.35],[.02,.7,1.1],DARK.but(pat=LOUV),seg=.6)
        for zz in(.8,-.8): wheel(m,[s*.62,.28,zz],[1,0,0],.28,.18,k=16)
    m.box([0,1.35,-1.31],[.8,.4,.02],BLACK);m.beam([0,.4,1.4],[0,.3,2.5],.07,.07,STEEL);m.lathe([.4,1.68,.6],Y,[(0,.07),(.12,.06),(.16,.01)],Look([.95,.45,.05],.3,0,PLAST,P0,2.),10);o.merge(m,R,(x,0,z))
def beltloader(o,x,z,head,top=2.4):
    ca,sa=math.cos(head),math.sin(head);R=np.array([[ca,0,sa],[0,1,0],[-sa,0,ca]]);m=Mesh('b');C=Look([.80,.81,.81],.35,.05,PLAST)
    m.box([0,.62,0],[1.7,.5,4.6],C,seg=.8,bevel=.06);m.box([.55,1.15,-.9],[.7,.7,.9],C,seg=.6,bevel=.05);m.beam([-.35,.95,-3.4],[-.35,top,4.2],.85,.16,DARK,.8);m.beam([-.35,1.045,-3.4],[-.35,top+.095,4.2],.62,.02,Look([.06,.06,.062],.85,0,PLAST),.8)
    for s in(1,-1):
        m.beam([-.35+s*.45,1.0,-3.4],[-.35+s*.45,top+.05,4.2],.05,.22,C,.8);m.tube([[-.35+s*.45,1.5,-1.],[-.35+s*.45,top+.6,3.8]],.02,STEEL,5,2)
        for zz in(1.5,-1.5): wheel(m,[s*.72,.36,zz],[1,0,0],.36,.24,k=18)
    m.beam([-.35,.85,1.2],[-.35,1.9,1.9],.12,.12,STEEL);o.merge(m,R,(x,0,z))
def ground_things():
    o=Mesh('cars');zc=30.0;S=[.05,.13,.40]
    van(o,13.6,zc,math.pi/2,stripe=S);van(o,19.2,zc+.3,math.pi/2,car=True,W=1.75,col=[.42,.50,.56]);van(o,-6.8,zc,-math.pi/2,L=5.0,H=2.0,W=1.9);van(o,-26.5,zc-.1,math.pi/2,L=6.1,H=2.6);van(o,-33.2,zc,math.pi/2,car=True,W=1.75);van(o,-39.,zc,math.pi/2,L=4.9,H=1.95,W=1.85)
    van(o,36,zc,-math.pi/2,L=5.,H=2.);van(o,42.4,zc,-math.pi/2,car=True,W=1.75,col=[.60,.06,.05]);van(o,49,zc,math.pi/2);van(o,-54,zc,-math.pi/2,car=True,W=1.75,col=[.10,.12,.15])
    tug(o,23.0,29.4,1.9)
    # by our own nose: ground power, chocks, cones; carts and loader on the first officer's side
    gpu(o,-5.4,16.8,.35);cone(o,-2.6,15.3);cone(o,2.7,15.2);cone(o,-19.2,-3.);cone(o,19.2,-3.)
    tug(o,-13.4,17.2,-.39)
    for k in range(3): d=3.75+3.55*k;cart(o,-13.4+.38*d+.10*k*k,17.2-.925*d,-.39-.05*k)
    # (each cart's draw bar points at the one ahead)
    cart(o,-21,24,1.3);cart(o,-24.3,24.4,1.5);cart(o,-27.6,24.3,1.6)
    for s in(-1,1):
        for q in(.42,-.42): o.box([.32*s,.10,13.05-5.07+q],[.42,.18,.16],YEL,bevel=.03)
    # next stand's turnaround
    beltloader(o,-49.7,1.4,-math.pi/2+math.pi);cart(o,-54.5,5.,.2);cart(o,-54.9,1.8,.15);gpu(o,-49.6,13.2,.4);cone(o,-47.6,15.4);cone(o,-42.4,15.4);cone(o,-64,-3)
    # chain of power cable from the bridge head to the nose gear is laid on the ground beside us
    t=np.linspace(0,1,30);o.tube(np.stack([-4.9+4.8*t,.05+0*t+.9*np.maximum(t-.88,0)*8.,15.4-7.2*t+1.0*np.sin(t*5)],1),.04,RUB,6,.5)
    return [o]
if __name__=='__main__':
    tot=0
    L=[a320('a',( -45,13.05))]+ground_things();j,_=jetway(5,True,(5.95,8.0));L+=j
    for m in L: P,N,U,Lk,T=m.arrays();tot+=len(P);print(m.name,len(P),len(T),P.min(0).round(1),P.max(0).round(1),np.isnan(P).sum(),np.isnan(N).sum())
