import cairocffi as C,math,numpy as np,cv2
W,H=4096,2048;R=512;S=R/6.3   # px per metre
rng=np.random.default_rng(21)
sf=C.ImageSurface(C.FORMAT_ARGB32,W,H);c=C.Context(sf)
def rgb(h,a=1.): c.set_source_rgba(*h,a)
def row(k): c.save();c.rectangle(0,k*R,W,R);c.clip();c.translate(0,(k+1)*R);c.scale(S,-S)     # metres, y up from the floor
def box(x,y,w,h,col,a=1.): rgb(col,a);c.rectangle(x,y,w,h);c.fill()
def grad(x,y,w,h,a,b,horiz=True):
    g=C.LinearGradient(x,0,x+w,0) if horiz else C.LinearGradient(0,y,0,y+h)
    for t,k in((0,a),(.35,b),(1,a)) if horiz else((0,a),(1,b)): g.add_color_stop_rgb(t,*k)
    c.set_source(g);c.rectangle(x,y,w,h);c.fill()
def limb(p,w0,w1,col):
    c.set_line_cap(C.LINE_CAP_ROUND);c.set_line_join(C.LINE_JOIN_ROUND);n=len(p)-1
    for i in range(n):
        rgb(col);c.set_line_width(w0+(w1-w0)*i/max(n-1,1));c.move_to(*p[i]);c.line_to(*p[i+1]);c.stroke()
SK=[(.80,.62,.50),(.72,.53,.41),(.86,.70,.60),(.50,.35,.26)];CL=[(.10,.12,.18),(.55,.10,.10),(.12,.25,.42),(.70,.68,.62),(.20,.32,.22),(.75,.55,.20),(.30,.30,.33),(.85,.85,.86),(.35,.20,.40)];TR=[(.09,.10,.15),(.15,.17,.24),(.28,.25,.21),(.05,.05,.06),(.35,.36,.38)];HA=[(.10,.07,.05),(.30,.19,.10),(.55,.42,.25),(.05,.05,.05),(.60,.60,.60)]
pick=lambda L:L[rng.integers(len(L))]
def person(x,h=None,walk=None,sit=False,bag=None):
    h=h or rng.uniform(1.58,1.88);s=h/1.75;w=rng.uniform(-1,1) if walk is None else walk;d=1 if rng.random()<.5 else -1;top,tr,sk,ha=pick(CL),pick(TR),pick(SK),pick(HA);dk=lambda k,f=.72:tuple(q*f for q in k)
    c.save();c.translate(x,0);c.scale(s*d,s)
    if sit:
        limb([(0,.48),(.40,.47),(.42,.06)],.16,.12,tr);limb([(.42,.05),(.55,.05)],.08,.08,(.06,.06,.06));c.translate(0,-.42)
    else:
        a=.20*w
        limb([(0,.88),(-a*.9,.46),(-a*2.1-(.05 if abs(a)>.1 else 0),.08)],.165,.12,dk(tr));limb([(0,.88),(a*1.1,.47),(a*1.8,.07)],.17,.12,tr)
        limb([(a*1.8,.05),(a*1.8+.13,.045)],.085,.07,(.07,.06,.06));limb([(-a*2.1,.05),(-a*2.1+.11,.06)],.085,.07,(.06,.05,.05))
    limb([(-.02,1.38),(-.10-.16*w,1.12),(-.06-.26*w,.88)],.115,.085,dk(top));
    g=C.LinearGradient(-.2,0,.2,0);[g.add_color_stop_rgb(t,*k) for t,k in((0,dk(top,.6)),(.55,top),(1,dk(top,.8)))];c.set_source(g)
    c.move_to(-.17,.86);c.curve_to(-.20,1.1,-.23,1.25,-.20,1.42);c.curve_to(-.12,1.50,.12,1.50,.19,1.42);c.curve_to(.22,1.25,.17,1.1,.16,.86);c.close_path();c.fill()
    limb([(.03,1.38),(.09+.14*w,1.12),(.13+.24*w,.90)],.115,.08,top);rgb(sk);c.arc(.13+.24*w,.86,.045,0,7);c.fill()
    limb([(0,1.44),(.01,1.55)],.10,.09,sk);c.save();c.translate(.02,1.645);c.scale(.088,.115);rgb(sk);c.arc(0,0,1,0,7);c.fill();c.restore()
    c.save();c.translate(-.005,1.675);c.scale(.10,.105);rgb(ha);c.arc(0,0,1,.15,math.pi*1.25);c.fill();c.restore()
    if rng.random()<.35: rgb(dk(pick(CL),.8));c.rectangle(-.34,1.0,.17,.42);c.fill()
    if bag or (bag is None and rng.random()<.4 and not sit):
        k=pick(CL);rgb(k);c.rectangle(-.62,.07,.34,.56);c.fill();rgb(dk(k));c.rectangle(-.62,.07,.05,.56);c.fill();limb([(-.42,.62),(-.33,.92)],.02,.02,(.3,.3,.3))
    c.restore()
def seats(x,n):
    for i in range(n):
        q=x+i*.62;c.save();c.translate(q,0);g=C.LinearGradient(0,.4,0,.95);g.add_color_stop_rgb(0,.05,.07,.13);g.add_color_stop_rgb(1,.11,.15,.26);c.set_source(g);c.rectangle(.03,.44,.55,.52);c.fill();box(.03,.38,.55,.07,(.04,.05,.09));box(-.01,.42,.03,.26,(.5,.5,.5));c.restore()
    box(x,.30,n*.62,.06,(.35,.36,.37));[box(x+t*n*.62,.0,.05,.32,(.35,.36,.37)) for t in(.12,.85)]
def column(x,w=.62,hh=6.3): grad(x-w/2,0,w,hh,(.40,.40,.39),(.74,.73,.71))
# near: seats along the glass, travellers looking out
row(0)
x=.6
while x<49:
    n=int(rng.integers(3,6))
    if x+n*.62<50: 
        for i in range(n):
            if rng.random()<.35: person(x+i*.62+.22,sit=True)
        seats(x,n)
    x+=n*.62+rng.uniform(1.6,5.5)
for q in rng.uniform(.5,49.5,13): person(q,walk=rng.uniform(-.25,.25))
box(0,1.08,50.4,.045,(.45,.46,.46));c.restore()
# middle: columns, people walking, bins, planters, hanging signs and a departures board
row(1)
for q in np.arange(3.6,50,7.2): column(q)
for q in rng.uniform(.5,49.5,30): person(q)
for q in(9.,24.,41.): box(q,0,1.6,.55,(.16,.16,.17));[limb([(q+.2+i*.2,.5),(q+.2+i*.2+rng.uniform(-.35,.35),1.5+rng.uniform(-.3,.5))],.10,.03,(.06,.22+.1*rng.random(),.08)) for i in range(7)]
for q in(12.6,30.,46.):
    box(q,3.55,4.4,.62,(.03,.08,.30));rgb((.95,.78,.12));c.select_font_face('Source Sans 3',C.FONT_SLANT_NORMAL,C.FONT_WEIGHT_BOLD)
    for t,xx in(('A1  A2  A3',.25),('←',3.8)): c.save();c.translate(q+xx,3.72);c.scale(1,-1);c.set_font_size(.44);c.show_text(t);c.restore()
    box(q+.3,4.17,.03,2.2,(.3,.3,.3));box(q+4.,4.17,.03,2.2,(.3,.3,.3))
for q in(20.2,37.):
    box(q,2.5,2.9,1.7,(.02,.025,.035))
    for i in range(9): box(q+.12,4.0-i*.17,.35,.07,(.95,.85,.45));box(q+.6,4.0-i*.17,rng.uniform(.5,1.1),.07,(.85,.88,.92));box(q+2.1,4.0-i*.17,.5,.07,(.35,.85,.45) if rng.random()<.7 else(.95,.45,.25))
c.restore()
# back wall: oak panels, shops, doors
row(2)
g=C.LinearGradient(0,0,0,6.3);g.add_color_stop_rgb(0,.44,.33,.21);g.add_color_stop_rgb(1,.60,.47,.31);c.set_source(g);c.rectangle(0,0,50.4,6.3);c.fill()
for i in range(84): box(i*.6,0,.6,6.3,(.35,.24,.13) if rng.random()<.5 else(.75,.62,.43),rng.uniform(.02,.12));box(i*.6,0,.015,6.3,(.15,.10,.06),.8)
def shop(x,w,name,col,goods):
    box(x,0,w,3.1,(.86,.82,.74));grad(x,0,w,3.1,(.70,.66,.58),(.98,.95,.88));box(x,3.1,w,.75,col)
    c.save();c.translate(x+w/2,3.30);c.scale(1,-1);c.select_font_face('Source Sans 3',C.FONT_SLANT_NORMAL,C.FONT_WEIGHT_BOLD);c.set_font_size(.5);e=c.text_extents(name);rgb((1,1,.97));c.move_to(-e[2]/2,0);c.show_text(name);c.restore()
    for r in range(5):
        yy=.35+r*.52
        if goods: 
            box(x+.3,yy-.04,w-.6,.04,(.45,.38,.3));q=x+.35
            while q<x+w-.5: k=rng.uniform(.08,.26);box(q,yy,k,rng.uniform(.18,.40),tuple(np.clip(.45+(rng.uniform(.1,.9,3)-.5)*.55,0,1)));q+=k+.03
    if not goods: box(x+.4,0,w-.8,1.1,(.20,.15,.11));box(x+.4,1.1,w-.8,.06,(.55,.5,.45));[box(x+.6+i*.9,2.3,.06,.8,(.2,.2,.2)) or (rgb((1.,.85,.55)),c.arc(x+.63+i*.9,2.25,.13,0,7),c.fill()) for i in range(int((w-1)/.9))]
    for i in range(int(w)): 
        if rng.random()<.5: person(x+.5+i)
shop(1.,8.6,'DUTY FREE',(.05,.12,.30),True);shop(12.,6.4,'KAVA BAR',(.28,.13,.07),False);shop(24.,7.4,'KNJIGE · DARILA',(.45,.08,.08),True);shop(35.5,6.2,'BISTRO',(.10,.28,.16),False)
for q in(20.6,44.5,47.5): box(q,0,2.,2.5,(.30,.31,.32));box(q+.98,0,.03,2.5,(.12,.12,.12));box(q+.1,2.7,1.8,.36,(.05,.33,.16))
for q in rng.uniform(.5,49.5,16): person(q)
box(0,5.7,50.4,.6,(.34,.33,.31));c.restore()
# ground floor
row(3);c.scale(1,6.3/4.7)
g=C.LinearGradient(0,0,0,4.7);g.add_color_stop_rgb(0,.50,.49,.46);g.add_color_stop_rgb(1,.68,.67,.63);c.set_source(g);c.rectangle(0,0,50.4,4.7);c.fill()
for q in np.arange(1.2,50,4.2): box(q,0,1.1,2.2,(.30,.31,.33));box(q+2,0,1.3,2.9,(.55,.56,.57));box(q+2.1,1.2,1.1,1.4,(.10,.20,.40) if rng.random()<.5 else(.72,.70,.62))
for q in np.arange(2.8,50,7.2): column(q,.5,4.7)
for q in rng.uniform(.5,49.5,22): person(q)
box(0,4.3,50.4,.4,(.42,.42,.41));c.restore()
a=np.frombuffer(sf.get_data(),np.uint8).reshape(H,W,4).copy();al=a[...,3:].astype(np.float32)/255;a[...,:3]=np.clip(a[...,:3]/np.maximum(al,1/255),0,255)
# spread colour into the empty parts so that edges do not darken when made smaller
for k in(0,1):
    q=a[k*R:(k+1)*R];m=(q[...,3]>10).astype(np.float32);b=cv2.GaussianBlur(q[...,:3].astype(np.float32)*m[...,None],(0,0),12)/np.maximum(cv2.GaussianBlur(m,(0,0),12),1e-3)[...,None];q[...,:3]=np.where(m[...,None]>0,q[...,:3],b)
cv2.imwrite('out/inside.png',a);s=a[...,:3]*al+90*(1-al);cv2.imwrite('ins_s.jpg',cv2.resize(s[:, :2600].astype(np.uint8),(1950,1536),interpolation=cv2.INTER_AREA))
