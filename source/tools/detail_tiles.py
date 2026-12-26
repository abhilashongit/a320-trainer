"""Fine surface structure for the cockpit's materials, worked out from the physics of each finish and drawn as small
repeating tiles. 1024 px over 102.4 mm: ten pixels a millimetre, 5 to 16 times finer than the model's own textures.
R, G: slope of the surface along x and y (0.5 is flat). B: hollow (dark) to crest (light). A: how rough or polished.
Usage: python3 bake.py <out folder>. Needs numpy, scipy, Pillow. Sizes are fitted to the reference photos by eye."""
import sys, numpy as np
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree
from PIL import Image
N=1024; MM=0.1; rng=np.random.default_rng(320)
fx=np.fft.fftfreq(N,MM); FX,FY=np.meshgrid(fx,fx); FR=np.hypot(FX,FY)
def band(lo,hi,seed):
    """Noise whose features are between lo and hi millimetres long."""
    r=np.random.default_rng(seed); z=np.fft.fft2(r.standard_normal((N,N)))
    f0,f1=1/hi,1/lo; m=np.exp(-((np.log(np.maximum(FR,1e-6))-np.log(np.sqrt(f0*f1)))/(0.5*np.log(f1/f0)+1e-6))**2)
    h=np.real(np.fft.ifft2(z*m)); return h/h.std()
def slopes(h):
    return (np.roll(h,-1,1)-np.roll(h,1,1))/(2*MM),(np.roll(h,-1,0)-np.roll(h,1,0))/(2*MM)
def cells(pitch,seed,jitter=0.42,stretch=1.0):
    r=np.random.default_rng(seed); n=int(round(N*MM/pitch)); g=(np.stack(np.meshgrid(np.arange(n),np.arange(n)),-1).reshape(-1,2)+0.5+r.uniform(-jitter,jitter,(n*n,2)))/n*N
    t=cKDTree(g%N,boxsize=N); y,x=np.mgrid[0:N,0:N]; warp=band(2,8,seed+9)*1.6
    q=np.stack([(x+warp)%N,(y+np.roll(warp,300,0))%N],-1).reshape(-1,2)
    d,i=t.query(q,k=2); d=d*MM; return d[:,0].reshape(N,N),d[:,1].reshape(N,N),i[:,0].reshape(N,N),n*n
def save(name,h,rough,cav,span):
    sx,sy=slopes(h); im=np.stack([0.5+sx/(2*span),0.5+sy/(2*span),cav,rough],-1)
    clip=float(np.mean(np.abs(np.stack([sx,sy]))>span)); print(f'{name:8s} slope rms {np.sqrt((sx**2+sy**2).mean()):.3f} span {span} clipped {clip:.4f} rough {rough.mean():.2f}±{rough.std():.2f}')
    Image.fromarray((np.clip(im,0,1)*255+0.5).astype(np.uint8),'RGBA').save(f'{sys.argv[1]}/{name}.png')
n01=lambda a,s=1.0: np.clip(0.5+a*s*0.18,0,1)
# 0 satin panel lacquer: a soft orange peel with the fine grain of a structured topcoat
peel=0.0050*band(1.0,2.6,1)+0.0026*band(0.32,0.7,2); save('0_paint',peel,n01(band(0.4,1.2,3)*0.5+band(6,25,4)*0.8),n01(band(0.32,0.8,2)),0.25)
# 1 moulded plastic: a spark-eroded mould leaves close, shallow pits
d1,d2,i,_=cells(0.75,11); pit=np.minimum(d2-d1,0.30)/0.30; h=0.020*pit**0.7+0.004*band(0.3,0.6,12); h=gaussian_filter(h,0.7,mode='wrap'); save('1_plastic',h,n01(-(pit-pit.mean())*3+band(8,30,13)*0.7),np.clip(0.32+0.32*pit,0,1),0.40)
# 2 leather and vinyl: rounded pebbles parted by creases, no two alike
d1,d2,i,m=cells(1.7,21,0.46); e=np.clip((d2-d1)/0.55,0,1); lift=np.random.default_rng(5).uniform(0.7,1.25,m)[i]
h=0.062*np.sqrt(e)*lift+0.008*band(0.4,0.9,22)-0.018*np.clip(band(5,14,23)-0.9,0,2); h=gaussian_filter(h,1.1,mode='wrap'); save('2_leather',h,n01(-(e-e.mean())*2.5+band(6,22,24)*0.6),np.clip(0.25+0.36*e,0,1),0.55)
# 3 woven cloth: a 2/2 twill, thread by thread
p=8; y,x=np.mgrid[0:N,0:N]; wob=band(3,12,31)*0.6; xi=(x+wob)/p; yi=(y+np.roll(wob,200,1))/p; cx=np.floor(xi).astype(int); cy=np.floor(yi).astype(int)
warp=((cx+cy)%4)<2; u=xi-np.floor(xi)-0.5; v=yi-np.floor(yi)-0.5
hw=np.where(warp,np.cos(np.pi*u)*(0.75+0.25*np.cos(np.pi*v)),np.cos(np.pi*v)*(0.75+0.25*np.cos(np.pi*u)))
fib=np.where(warp,np.sin((u*3+v*1.2)*2*np.pi*1.5),np.sin((v*3+u*1.2)*2*np.pi*1.5)); tone=np.random.default_rng(6).uniform(-1,1,(256,256))
t=np.where(warp,tone[cx%128,7],tone[9,cy%128]); h=0.13*hw+0.012*fib+0.010*band(0.3,0.7,32); h=gaussian_filter(h,0.6,mode='wrap'); save('3_cloth',h,n01(t*0.8+band(8,30,33)*0.4),np.clip(0.28+0.30*hw+0.10*t+0.03*fib,0,1),1.0)
# 4 carpet: cut and looped pile, tufts leaning every way (drawn at twice the size: the shader lays it out over 205 mm)
d1,d2,i,m=cells(1.5,41,0.48); a=np.random.default_rng(8).uniform(0,2*np.pi,m)[i]; l=np.random.default_rng(9).uniform(0.45,1.0,m)[i]
dome=np.clip(1-(d1/0.95)**2,0,1); strand=np.sin((x*np.cos(a)+y*np.sin(a))*0.9)*0.10; h=0.42*dome*l+0.05*strand+0.03*band(0.4,1.0,42); h=gaussian_filter(h,0.9,mode='wrap'); save('4_carpet',h,np.full((N,N),0.62)+0.05*band(4,15,43)*0.3,np.clip(0.14+0.55*dome*l+0.06*strand,0,1),1.3)
# 5 polished black lacquer and grips: hairlines, and the film that hands leave
im=np.zeros((N,N)); r=np.random.default_rng(51)
for k in range(230):
    x0,y0=r.uniform(0,N,2); an=r.normal(0.4,0.8); L=r.uniform(30,330); c=r.normal(0,0.0015); s=np.arange(0,L,0.5); th=an+c*s; px=(x0+np.cumsum(np.cos(th))*0.5)%N; py=(y0+np.cumsum(np.sin(th))*0.5)%N
    np.maximum.at(im,(py.astype(int),px.astype(int)),r.uniform(0.2,1.0)*np.sin(np.pi*s/L)**0.5)
hair=gaussian_filter(im,0.55,mode='wrap'); smear=np.clip(band(4,16,52)*0.5+band(14,50,53)*0.8,0,3)/3; h=-0.0030*hair/ max(hair.max(),1e-6)+0.0008*band(1.5,5,54); save('5_gloss',h,np.clip(0.18+0.75*smear+0.5*hair,0,1),np.clip(0.5+0.35*hair,0,1),0.10)
