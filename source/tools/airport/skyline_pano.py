import numpy as np,ctypes,math
from PIL import Image
d=np.load('dem.npz');L=ctypes.CDLL('./pano.so');hdg=math.radians(36.1309)
N=np.ascontiguousarray(d['n']);F=np.ascontiguousarray(d['f'])
W,H=8192,512;e0,e1=math.radians(-0.6),math.radians(13.0)
o=np.zeros((H,W,5),np.float32)
D=ctypes.c_double;P=ctypes.c_void_p
eye=388+5.6
L.pano(P(N.ctypes.data),N.shape[0],D(d['nc'][0]),D(d['nc'][1]),D(d['nm']),P(F.ctypes.data),F.shape[0],D(d['fc'][0]),D(d['fc'][1]),D(d['fm']),D(hdg),D(eye),W,H,D(e0),D(e1),P(o.ctypes.data))
np.save('pano.npy',o)
has=o[...,1]>0
top=np.where(has.any(0),has.argmax(0),H); el=np.degrees(e0+(1-top/H)*(e1-e0))
for a in range(-180,180,15): 
    u=int((a/360+.5)*W); print(a,'brg',round((36.13-a)%360),round(float(el[u]),2),'deg', int(o[min(top[u]+2,H-1),u,0]),'m', int(o[min(top[u]+2,H-1),u,1]/1000),'km')
# preview
b=np.radians(140); sun=np.array([math.sin(math.radians(150))*.75,.66,math.cos(math.radians(150))*.75])
lam=np.clip((o[...,2:]*sun).sum(-1),0,1); t=np.exp(-o[...,1]/45000)
col=np.where((o[...,0]>1300)[...,None],np.array([.9,.92,.95]),np.array([.13,.2,.12]))*(.25+lam)[...,None]
sky=np.array([.55,.68,.85]); img=np.where(has[...,None],col*t[...,None]+sky*(1-t[...,None]),sky)
im=Image.fromarray((np.clip(img,0,1)**(1/2.2)*255).astype(np.uint8)); im.crop((2700,0,5500,512)).save('prev.png')
