import numpy as np,math
from kit import *
SER='/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf'
SAN='/usr/share/fonts/truetype/google-fonts/ofl/sourcesans3/SourceSans3-Italic[wght].ttf'
SANU='/usr/share/fonts/truetype/google-fonts/ofl/sourcesans3/SourceSans3[wght].ttf'
import glob;SANU=[f for f in glob.glob('/usr/share/fonts/truetype/google-fonts/ofl/sourcesans3/*') if 'Italic' not in f][0];SAN=[f for f in glob.glob('/usr/share/fonts/truetype/google-fonts/ofl/sourcesans3/*') if 'Italic' in f][0]
OFF=12.3                                   # survey z (from the end of the lead-in line) to the trainer's z
LINKS={6:72.8,5:26.7,4:-17.3,3:-61.3}      # where each bridge meets the building
TOP,SKIRT,SOFF=12.0,6.3,4.75
LEAN=math.tan(math.radians(15));ZT=20.4+OFF
zf=lambda y:ZT+(TOP-y)*LEAN                # the leaning glass
FN=nz([0,-math.sin(math.radians(15)),-math.cos(math.radians(15))])
CORTEN=Look([.47,.150,.050],.82,0.,CORT,VJOINT)
ALU=Look([.47,.49,.50],.42,.75,BRUSH);STEEL=Look([.50,.52,.52],.45,.6,METAL);DARK=Look([.045,.052,.056],.45,.35,METAL)
SKIRTP=Look([.060,.070,.076],.38,.55,METAL);PANELG=Look([.27,.285,.295],.45,.5,METAL,PANEL);PANELL=Look([.38,.40,.415],.45,.45,METAL,PANEL)
PLINTH=Look([.22,.215,.205],.8,0,CONC,VJOINT);CONCR=Look([.33,.325,.31],.88,0,CONC);ROOF=Look([.36,.38,.39],.6,.4,METAL,VJOINT)
WHITEL=Look([.76,.77,.77],.4,.1,PLAST);SOFFIT=Look([.24,.245,.25],.6,.2,METAL,PANEL);LAMP=Look([.9,.88,.82],.4,0,PLAST,P0,1.);RED=Look([.62,.045,.04],.4,.1,PLAST);GREEN=Look([.03,.33,.14],.4,.1,PLAST)
BLACK=Look([.025,.026,.028],.55,.2,PLAST);YEL=Look([.82,.46,.008],.5,0,PLAST);HAZARD=Look([.74,.46,.02],.7,0,CONC,HAZ);SHUTTER=Look([.30,.29,.27],.5,.5,METAL,SHUT)
GLASS=Look([1,1,1],.03,0,0,0)
def sections():
    e=sorted(LINKS.values());b=[-80.0]
    for x in e:b+=[x-4.25,x+4.25]
    b.append(106.0);return [(b[i],b[i+1]) for i in range(0,len(b),2)],[(x-4.25,x+4.25) for x in e]
def front():
    o=Mesh('front');g=Mesh('front_glass');L=Mesh('letters');S,C=sections()
    for x0,x1 in S:
        n=max(1,round((x1-x0)/1.85));w=(x1-x0)/n
        # leaning curtain wall; UV in metres, v from the first floor's floor level
        for i in range(n):
            a,b=x0+i*w,x0+(i+1)*w
            for y0,y1 in((SKIRT+.06,8.93),(9.0,TOP-.12)):
                g.quad([b-.03,y0,zf(y0)],[a+.03,y0,zf(y0)],[a+.03,y1,zf(y1)],[b-.03,y1,zf(y1)],GLASS.but(rgb=[(i*37%64)/64,((i*91+int(y0)*13)%64)/64,0.]),.62,
                   U=[(-b,y0-5),(-a,y0-5),(-a,y1-5),(-b,y1-5)],N=FN)
        for i in range(n+1):
            x=x0+i*w
            o.beam([x,SKIRT,zf(SKIRT)+.05],[x,TOP-.1,zf(TOP)+.05],.06,.16,DARK,.5,up=[0,0,1])
            # the light steel fins standing off the glass, with their brackets
            off=FN*.30
            o.tube([np.array([x,5.02,zf(SKIRT)+.55])+off*[1,1,1],np.array([x,SKIRT,zf(SKIRT)])+off,np.array([x,TOP+.02,zf(TOP)])+off],.026,STEEL,6,.45)
            for y in(6.42,8.05,9.75): o.beam(np.array([x,y,zf(y)]),np.array([x,y,zf(y)])+FN*.31,.022,.022,STEEL,1)
            o.beam(np.array([x,TOP-.02,zf(TOP)])+FN*.02,np.array([x,TOP-.02,zf(TOP)])+FN*.62,.03,.10,STEEL,1)
            o.beam(np.array([x,TOP-.05,zf(TOP)])+FN*.60,np.array([x,10.12,zf(10.12)])+FN*.60,.03,.05,STEEL,.6,up=[1,0,0])
            o.beam(np.array([x,10.15,zf(10.15)]),np.array([x,10.15,zf(10.15)])+FN*.62,.03,.06,STEEL,1)
        for y,h in((SKIRT,.12),(8.965,.07),(TOP-.08,.12)):
            o.beam([x0,y,zf(y)+.02],[x1,y,zf(y)+.02],.16,h,DARK,.6,up=nz([0,1,LEAN]))
        # louvre rails
        for k in range(6):
            y=10.22+k*.315;c=np.array([0,y,zf(y)])+FN*.60;o.tube([[x0+.05,c[1],c[2]],[x1-.05,c[1],c[2]]],.033,ALU,6,.6,caps=True)
        # the dark skirt falling back to the soffit
        zb=zf(SKIRT)+1.0
        for i in range(n):
            a,b=x0+i*w+.018,x0+(i+1)*w-.018;o.quad([b,SOFF,zb],[a,SOFF,zb],[a,SKIRT-.07,zf(SKIRT)+.03],[b,SKIRT-.07,zf(SKIRT)+.03],SKIRTP.but(rgb=SKIRTP.rgb*(1+.10*math.sin(i*12.9))),.5)
        o.quad([x1,SOFF,zb+.02],[x0,SOFF,zb+.02],[x0,SKIRT-.05,zf(SKIRT)+.08],[x1,SKIRT-.05,zf(SKIRT)+.08],BLACK,2.5)
    for x0,x1 in C:
        # weathering-steel portals, proud of the glass
        a=lambda y,d:np.array([0,y,zf(y)])+FN*d
        yb,yt=SOFF-.05,TOP+.22;zb=zf(SKIRT)+1.0
        F=[[x1,yb,zf(yb)-.38],[x0,yb,zf(yb)-.38],[x0,yt,zf(yt)-.38],[x1,yt,zf(yt)-.38]]
        o.quad(*F,CORTEN,.4,N=FN)
        for x,s in((x0,-1),(x1,1)): o.quad([x,yb,zf(yb)-.38],[x,yb,zf(yb)+1.6],[x,yt,zf(yt)+1.2],[x,yt,zf(yt)-.38],CORTEN,.5,N=[s,0,0])
        o.quad([x0,yb,zf(yb)-.38],[x1,yb,zf(yb)-.38],[x1,yb,zf(yb)+1.6],[x0,yb,zf(yb)+1.6],CORTEN,.8,N=[0,-1,0])
        o.quad([x0,yt,zf(yt)-.38],[x1,yt,zf(yt)-.38],[x1,yt,zf(yt)+1.4],[x0,yt,zf(yt)+1.4],CORTEN,1,N=[0,1,0])
        for k in range(1,3):
            for x in(x0+k*(x1-x0)/3,): o.beam([x,yb,zf(yb)-.384],[x,yt,zf(yt)-.384],.012,.01,BLACK,3,up=[0,0,1])
        o.beam([x0,8.4,zf(8.4)-.384],[x1,8.4,zf(8.4)-.384],.01,.012,BLACK,3)
    # roof, fascia and what stands on it
    X0,X1=-80.,106.
    o.box([(X0+X1)/2,TOP+.09,ZT+16.4],[X1-X0,.22,33.4],ROOF,seg=2.5,skip='y-')
    o.beam([X0,TOP+.1,ZT-.12],[X1,TOP+.1,ZT-.12],.18,.24,ALU,.8)
    rng=np.random.default_rng(5)
    for x in(-9.5,-7.9,-6.3,-4.7): o.box([x,TOP+.75,ZT+3.2],[1.2,1.1,.8],WHITEL,seg=.6,bevel=.04);o.cyl([x,TOP+.75,ZT+2.78],[x,TOP+.75,ZT+2.74],.42,BLACK,18)
    o.lathe([-14,TOP+.2,ZT+3.4],[0,1,0],[(0,1.1),(.28,.95),(.5,.6),(.58,.02)],WHITEL,20)
    for x in(-52,-34,13,46,60,92): o.box([x,TOP+.9,ZT+6],[2.4,1.5,1.9],PANELL,seg=.8,bevel=.05);o.cyl([x+.5,TOP+1.65,ZT+6],[x+.5,TOP+1.85,ZT+6],.5,DARK,16)
    for x in(-40,-22,5,33): o.tube([[x,TOP,ZT+5],[x,TOP+1.4,ZT+5]],.12,STEEL,10,caps=True)
    # ends of the building: the sloped pale gable on the right-hand side
    for x,s in((X0,-1),(X1,1)):
        o.quad([x,SOFF-.05,zf(SOFF)+.3],[x,SOFF-.05,ZT+30],[x,TOP+.1,ZT+30],[x,TOP+.1,ZT],PANELL,.8,N=[s,0,0])
        o.quad([x,0,zf(SOFF)+1.9],[x,0,ZT+30],[x,SOFF,ZT+30],[x,SOFF,zf(SOFF)+1.9],PLINTH,.8,N=[s,0,0])
    # ---- ground floor under the overhang
    zs=zf(SKIRT)+1.0;zg=zs+1.0
    nn=62;w=(X1-X0)/nn
    o.quad([X1,SOFF,zs-.2],[X0,SOFF,zs-.2],[X0,SOFF,zg+.1],[X1,SOFF,zg+.1],SOFFIT,.6,N=[0,-1,0])
    kinds={}
    for i in range(nn):
        xc=X0+(i+.5)*w;k='glass'
        if -80<xc<-66 or 86<xc: k='panel'
        for lx in LINKS.values():
            if abs(xc-lx)<4.6: k='shut' if int(i)%2==0 else 'panel'
        if 15<xc<22: k='shut'
        if 5<xc<14.5: k='red'
        if -11.5<xc<-6.5: k='green'
        kinds[i]=k;a,b=X0+i*w,X0+(i+1)*w
        if k in('glass','red','green'):
            o.box([xc,.14,zg+.05],[w,.28,.2],PLINTH,seg=.8,skip='z+')
            for y0,y1 in((.30,3.05),(3.14,4.42)):
                for p,q in((a+.05,xc-.03),(xc+.03,b-.05)):
                    if k!='glass' and y0<1 and p>xc: continue
                    g.quad([q,y0,zg],[p,y0,zg],[p,y1,zg],[q,y1,zg],GLASS.but(rgb=[(i*53%64)/64,(i*29%64)/64,1.]),.7,U=[(-q,y0),(-p,y0),(-p,y1),(-q,y1)],N=[0,0,-1])
            for x in(a,xc): o.box([x,2.3,zg+.0],[.07,4.4,.13],DARK,seg=.6,skip='z+')
            for y in(.30,3.10,4.45): o.box([xc,y,zg],[w,.08,.12],DARK,seg=.8,skip='z+')
            if k!='glass':
                D=RED if k=='red' else GREEN;c=(xc+b)/2
                o.box([c,1.68,zg-.03],[w/2-.10,2.76,.06],D,seg=.5,skip='z+')
                g.quad([c+.34,.75,zg-.065],[c-.34,.75,zg-.065],[c-.34,2.5,zg-.065],[c+.34,2.5,zg-.065],GLASS.but(rgb=[.4,.4,1.]),.6,U=[(-c-.34,.75),(-c+.34,.75),(-c+.34,2.5),(-c-.34,2.5)],N=[0,0,-1])
                o.box([c-.42,1.2,zg-.09],[.03,.5,.05],STEEL)
                o.box([c,2.8,zg-.07],[.8,.26,.03],WHITEL,skip='z+')
        elif k=='shut':
            o.box([xc,2.05,zg+.04],[w-.34,3.7,.10],SHUTTER,seg=.6,skip='z+x+x-');o.box([xc,4.2,zg],[w,.6,.26],PANELG,seg=.8,skip='z+')
            for x in(a+.08,b-.08): o.box([x,2.1,zg-.02],[.17,4.2,.22],DARK,seg=.7,skip='z+');o.box([x,.55,zg-.17],[.16,1.1,.10],HAZARD,seg=.5)
        else:
            o.box([xc,2.36,zg+.03],[w,4.72,.12],PANELG,seg=.7,skip='z+x+x-');o.box([xc,.4,zg-.05],[w,.8,.10],PLINTH,seg=.8,skip='z+x+x-')
            if i%3==0: o.box([xc,1.25,zg-.05],[.95,2.1,.06],DARK,seg=.5,skip='z+');o.box([xc-.36,1.15,zg-.1],[.03,.16,.06],STEEL)
        if i%2==0:
            o.lathe([a,SOFF-.015,zs+.35],[0,-1,0],[(0,.13),(.02,.13),(.021,0.001)],LAMP,12)
        if i%4==0:
            o.cyl([a,0,zs+.12],[a,SOFF,zs+.12],.22,CONCR,18,.5,False);o.cyl([a,0,zs+.12],[a,.45,zs+.12],.235,HAZARD,18,.5,False)
    o.box([(X0+X1)/2,4.72,zg+.02],[X1-X0,.62,.16],DARK,seg=1.,skip='z+')
    # pavement and kerb
    zk=ZT-.9
    o.quad([X1,.13,zk],[X0,.13,zk],[X0,.13,zg],[X1,.13,zg],Look([.27,.265,.25],.9,0,CONC,PANEL),.9,N=[0,1,0])
    o.box([(X0+X1)/2,.065,zk-.08],[X1-X0,.14,.18],Look([.34,.335,.32],.9,0,CONC,VJOINT),seg=1.2,skip='y-z+')
    # flag panel, extinguishers, bins, cones of light: the small things under the canopy
    fx=10.2;o.box([fx,3.7,zg-.5],[1.5,2.0,.06],WHITEL,seg=.5)
    for y,c in((4.35,[.85,.86,.87]),(4.0,[.03,.10,.42]),(3.65,[.70,.05,.05]),(3.0,[.02,.08,.45])): o.box([fx,y-.02,zg-.54],[1.46,.34 if y>3.2 else .9,.02],Look(c,.4,0,PLAST),skip='z+')
    for x in(3.6,-2.2,-24.5,-33,38,55,-48): o.box([x,.62,zg-.45],[.62,1.0,.55],Look([.72,.73,.72],.5,.3,METAL),seg=.5,bevel=.03)
    for x in(1.2,-28.,41.,62.,-40.):
        for p in(-.4,.4): o.tube([[x+p,.13,zk+.5],[x+p,1.1,zk+.5]],.045,Look([.8,.1,.06],.5,.1,PLAST,BAND),8,.25)
        o.tube([[x-.4,1.1,zk+.5],[x+.4,1.1,zk+.5]],.045,Look([.8,.1,.06],.5,.1,PLAST,BAND),8,.25)
    # ---- the name on its rails, and the airport's name on the glass
    up=nz([0,1,-LEAN]);cx=(26.7-4.25-17.3+4.25)/2
    text(L,'Letališče Jožeta Pučnika Ljubljana',SER,2.24,np.array([cx,10.28,zf(10.28)])+FN*.72,[-1,0,0],up,WHITEL.but(glow=.35),.14,WHITEL.but(rgb=[.55,.56,.57]))
    text(L,'Ljubljana Airport',SAN,2.05,np.array([1.2,7.55,zf(7.55)])+FN*.012,[-1,0,0],up,Look([.80,.82,.82],.55,0,PLAST,P0,.9),0,None,560)
    for y in(10.55,11.6): o.tube([[cx-16.2,y,zf(y)-.60],[cx+16.2,y,zf(y)-.60]],.04,DARK,6,2)
    # docking display for stands 5 and 4, 6, 3
    for n,x in((5,0.),(4,-45.),(6,44.8),(3,-90.)):
        if x<-79: continue
        c=np.array([x,6.0,zf(6.3)-.75]);o.box(c,[1.25,1.75,.34],BLACK,seg=.6,bevel=.03);o.box(c+[0,-.12,-.18],[1.05,1.1,.02],Look([.008,.008,.009],.12,0,PLAST),skip='z+')
        o.beam(c+[0,.7,.1],[x,6.9,zf(6.9)],.08,.08,STEEL);o.box(c+[0,.62,-.182],[.5,.32,.02],YEL,skip='z+')
        text(o,str(n),SANU,.34,c+[0,.50,-.196],[-1,0,0],Y,BLACK,0,None,600)
        text(o,'A320',SANU,.36,c+[0,-.02,-.195],[-1,0,0],Y,Look([1.,.55,.10],.5,0,PLAST,P0,3.),0,None,700)
        o.box(c+[0,-.38,-.195],[.07,.42,.01],Look([1.,.55,.10],.5,0,PLAST,P0,3.),skip='z+')
    return [o,g,L]
def rest():
    """what stands beside and behind: the 2021 wing, the cargo side, the tower, the car park"""
    o=Mesh('wings');g=Mesh('wings_glass');ANT=Look([.040,.045,.050],.42,.5,METAL,PANEL);z0=22.8+OFF
    def bands(x0,x1,z,yb,yt,step=1.9,kind=2.):
        n=max(1,round((x1-x0)/step));w=(x1-x0)/n
        g.quad([x1,yb,z],[x0,yb,z],[x0,yt,z],[x1,yt,z],GLASS.but(rgb=[.3,.6,kind]),2.2,U=[(-x1,yb),(-x0,yb),(-x0,yt),(-x1,yt)],N=[0,0,-1])
        for i in range(n+1): o.box([x0+i*w,(yb+yt)/2,z-.03],[.07,yt-yb,.14],DARK,seg=1.5,skip='z+')
        for y in(yb,(yb+yt)/2,yt): o.box([(x0+x1)/2,y,z-.02],[x1-x0,.09,.12],DARK,seg=3,skip='z+')
    # 2021 terminal: low front, then the tall hall set back, dark metal over glass
    o.box([131.7,8.6,z0+12],[51.4,7.6,24],ANT,seg=2.5,skip='y-z+');bands(107,157,z0+.6,.3,4.7);o.box([131.7,4.85,z0+.3],[51.4,.3,1.6],SOFFIT,seg=2)
    bands(110,155,z0-.02,6.6,9.6,1.9);z1=42.3+OFF
    o.box([196,10.4,z1+25],[78,8.8,50],ANT,seg=3,skip='y-z+');bands(158,234,z1+.6,.3,5.8);bands(160,232,z1-.02,8.4,11.6,2.2)
    # terrace pavilions on the older roof
    for x,wd in((84,11),(97,9)):
        o.box([x,15.9,ZT+7],[wd+2.4,.3,8.5],ALU,seg=2);bands(x-wd/2,x+wd/2,ZT+4.2,12.5,15.6,1.5)
        o.box([x,14.0,ZT+8.4],[wd,3.4,7.6],PANELG,seg=2,skip='z-y-')
    o.box([91,13.0,ZT+1.2],[26,.05,.05],STEEL,seg=2)
    for x in np.arange(78,104.1,1.6): o.box([x,12.6,ZT+1.2],[.05,.9,.05],STEEL,seg=1)
    # dark office block and the cargo side to the right
    OB=Look([.045,.048,.052],.4,.4,METAL,WIN);o.box([-97.,7.0,OFF+53],[13.6,14.0,57],OB,seg=3,skip='y-')
    o.box([-117,4.6,35.4+OFF+23],[26,9.2,46],Look([.66,.67,.66],.6,.2,METAL,CORR),seg=3,skip='y-')
    o.box([-160,5.6,28+OFF+27],[58,11.2,52],Look([.70,.70,.68],.6,.2,METAL,PANEL),seg=3,skip='y-')
    for x in(-112,-121,-143,-152,-161,-170,-179): o.box([x,2.4,(35.4 if x>-130 else 28)+OFF-.05],[5.6,4.6,.14],SHUTTER.but(rgb=[.60,.61,.61]),seg=1.2,skip='z+')
    o.box([-160,10.1,28+OFF-.1],[58,1.1,.12],Look([.06,.13,.33],.5,.1,PLAST),seg=3,skip='z+')
    o.box([-206,8,41+OFF+22],[34,16,46],Look([.74,.74,.72],.6,.2,METAL,CORR),seg=3,skip='y-')
    # car park house behind, its pale roof and yellow-lit decks
    o.box([-21,9.0,200+OFF],[110,1.0,74],ALU,seg=6);
    for y in(2.8,5.6): o.box([-21,y,200+OFF],[108,.9,72],CONCR,seg=6)
    for x in np.arange(-74,33,8): o.box([x,4.5,163.3+OFF],[.5,9,.5],CONCR,seg=3)
    # ---- control tower (29 m): pale shaft, blue glazed stair, balconies, glass cab, antennas
    c=np.array([40.4,0,40.+OFF]);PALE=Look([.77,.78,.78],.55,.1,CONC,PANEL)
    o.box(c+[-1.1,11,1.2],[4.6,22,7.4],PALE,seg=1.3,skip='y-');o.box(c+[2.0,10.5,-1.3],[2.7,21,4.6],DARK,seg=1.5,skip='y-')
    bands2=[c+[3.36,0,0],c+[0,0,-3.62]]
    g.quad(c+[3.37,.3,1.0],c+[3.37,.3,-3.6],c+[3.37,21,-3.6],c+[3.37,21,1.0],GLASS.but(rgb=[.5,.2,3.]),1.6,N=[1,0,0]);g.quad(c+[3.35,.3,-3.62],c+[.65,.3,-3.62],c+[.65,21,-3.62],c+[3.35,21,-3.62],GLASS.but(rgb=[.5,.2,3.]),1.6,N=[0,0,-1])
    for y in np.arange(1.7,21,1.6): o.box(c+[2.0,y,-3.63],[2.75,.07,.08],STEEL,seg=1);o.box(c+[3.38,y,-1.3],[.08,.07,4.6],STEEL,seg=1)
    for x in(.65,2.0,3.35): o.box(c+[x,10.6,-3.63],[.08,21,.08],STEEL,seg=1.2)
    o8=lambda r,y:np.array([[c[0]+r*math.cos(a),y,c[2]+r*math.sin(a)] for a in(np.arange(8)+.5)*math.pi/4])
    def ring8(r0,y0,r1,y1,look,m=o,U=False):
        A,B=o8(r0,y0),o8(r1,y1)
        for k in range(8): m.quad(A[(k+1)%8],A[k],B[k],B[(k+1)%8],look,1.0)
    def deck(r,y,h): 
        ring8(r,y,r,y+h,PALE.but(pat=P0));m=o8(r,y+h);o.add(np.r_[[m.mean(0)],m],[0,1,0],[[0,1+k,1+(k+1)%8] for k in range(8)],CONCR);m=o8(r,y);o.add(np.r_[[m.mean(0)],m],[0,-1,0],[[0,1+k,1+(k+1)%8] for k in range(8)],CONCR)
        R=o8(r-.08,y+h+1.05)
        for k in range(8):
            o.tube([R[k],R[(k+1)%8]],.03,STEEL,6,1);o.tube([R[k]-[0,.5,0],R[(k+1)%8]-[0,.5,0]],.02,STEEL,5,1)
            for t in(0,.33,.66): p=R[k]*(1-t)+R[(k+1)%8]*t;o.tube([p-[0,1.05,0],p],.025,STEEL,5,1)
    ring8(3.6,21.6,4.2,23.4,PALE.but(pat=P0));deck(5.0,20.9,.35);deck(5.2,24.6,.35);ring8(4.2,22.9,4.2,24.7,DARK)
    ring8(3.7,25.0,4.75,28.2,GLASS.but(rgb=[.2,.7,3.]),g)
    A,B=o8(3.72,25.0),o8(4.78,28.2)
    for k in range(8): o.beam(A[k],B[k],.12,.12,DARK,1)
    deck2=o8(5.3,28.2);ring8(5.3,28.2,5.3,28.9,DARK);
    for y,s in((28.9,1),(28.2,-1)): m=o8(5.3,y);o.add(np.r_[[m.mean(0)],m],[0,s,0],[[0,1+k,1+(k+1)%8] for k in range(8)],ROOF.but(pat=P0))
    rng=np.random.default_rng(3)
    for k in range(9):
        a=k*2*math.pi/9;p=c+[3.6*math.cos(a),28.9,3.6*math.sin(a)];h=2.2+1.8*rng.random();o.tube([p,p+[0,h,0]],.035,STEEL,6,2)
        for q in(.55,.8): o.tube([p+[-.45,h*q,0],p+[.45,h*q,0]],.018,STEEL,4,2)
    o.tube([c+[0,28.9,0],c+[0,34.0,0]],.07,Look([.8,.1,.06],.5,.1,PLAST,BAND),8,.5);o.lathe(c+[-3.9,24.0,-3.6],nz([.2,.1,-1]),[(0,.05),(.06,.4),(.18,.62),(.3,.72)],WHITEL,18)
    o.lathe(c+[0,34,0],[0,1,0],[(0,.09),(.12,.13),(.28,.1),(.32,.001)],Look([.9,.1,.05],.4,0,PLAST,P0,4.),10)
    # outside stair of the tower
    for y in np.arange(1.,20,3): o.box(c+[-3.9,y,2],[1.1,.08,3.4],STEEL,seg=1.7);
    for x,z in((-4.4,.4),(-3.4,.4),(-4.4,3.6),(-3.4,3.6)): o.beam(c+[x,0,z],c+[x,20.5,z],.09,.09,STEEL,3,up=[0,0,1])
    return [o,g]
def masts():
    o=Mesh('masts');H=18.
    for x,z in((110.4,9.3),(64.8,8.4),(18.8,7.6),(-25.1,6.9),(-69.2,6.5),(-106.3,23.7)):
        b=np.array([x,0,z+OFF]);o.tube([b,b+[0,H,0]],.30,Look([.66,.05,.04],.45,.1,PLAST,BAND),14,.75,r2=.15)
        o.box(b+[0,.2,0],[1.3,.4,1.3],CONCR,seg=.7,bevel=.05);o.box(b+[.0,1.3,-.34],[.4,.7,.2],PANELL,seg=.5)
        R=1.05;a=np.linspace(0,2*math.pi,25);y=H-.35;REDM=Look([.62,.05,.04],.45,.2,PLAST)
        for yy in(y,y+.55): o.tube(np.stack([b[0]+R*np.cos(a),0*a+yy,b[2]+R*np.sin(a)],1),.035,REDM,6,1,closed=True)
        for k in range(8):
            t=k*math.pi/4;p=b+[R*math.cos(t),y,R*math.sin(t)];o.tube([p,p+[0,.55,0]],.025,REDM,5,1);o.beam(b+[0,y,0],p,.05,.05,REDM)
            if k%2==0 or k==5:
                d=nz([math.cos(t),-.62,math.sin(t)]) if k!=5 else nz([0,-.7,-1]);q=b+[1.25*math.cos(t),y+.2,1.25*math.sin(t)];RR=basis(d)
                o.box(q,[.52,.40,.22],DARK,RR,.5);o.box(q+d*.115,[.44,.32,.01],Look([.85,.87,.88],.15,.1,PLAST,P0,6.),RR,.5,skip='z-')
    return [o]
if __name__=='__main__':
    for f in(front,rest,masts):
        for m in f(): P,N,U,L,T=m.arrays();print(m.name,len(P),len(T),P.min(0).round(1),P.max(0).round(1))
