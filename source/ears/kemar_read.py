import zipfile,bz2,pickle,io,numpy as np
from scipy.signal import minimum_phase
class Stub:
    def __init__(s,*a,**k): pass
    def __setstate__(s,d): s.__dict__.update(d if isinstance(d,dict) else {'st':d})
class U(pickle.Unpickler):
    def find_class(s,m,n):
        if m.startswith('slab'): return type(n,(Stub,),{})
        if m.startswith('numpy'): return super().find_class(m,n)
        raise Exception((m,n))
z=zipfile.ZipFile('/tmp/slab/slab-1.8.2-py3-none-any.whl')
o=U(io.BytesIO(bz2.decompress(z.read('slab/data/mit_kemar_normal_pinna.bz2')))).load()
print({k:type(v) for k,v in o.__dict__.items()}); print(o.samplerate,len(o.data),o.data[0].__dict__.keys()); 
src=np.array(o.sources if not isinstance(o.sources,tuple) else o.sources[0]); print(src.shape,src[:5],src[-3:])
d=np.array([np.asarray(f.data) for f in o.data]); print(d.shape,abs(d).max())
np.savez('raw.npz',src=src,d=d)
# sanity: source at az 90 / 270 el 0
el=src[:,1];az=src[:,0]
for a in (0,90,180,270):
    i=np.argmin(abs(el)*10+abs(((az-a)+180)%360-180)); h=d[i]; print(a,src[i],'E L/R dB',(10*np.log10((h**2).sum(0))).round(1),'peak idx',abs(h).argmax(0))
