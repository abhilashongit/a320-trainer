import math,numpy as np,urllib.request,os,io
from PIL import Image
from concurrent.futures import ThreadPoolExecutor
lat,lon=46.23004,14.45403
def tile(z,la,lo):
    n=2**z; return ((lo+180)/360*n,(1-math.asinh(math.tan(math.radians(la)))/math.pi)/2*n)
def get(a):
    z,x,y=a;f=f'{z}_{x}_{y}.png'
    if not os.path.exists(f):
        for k in range(4):
            try: open(f,'wb').write(urllib.request.urlopen(f'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png',timeout=30).read());break
            except Exception as e: err=e
    im=np.asarray(Image.open(f).convert('RGB')).astype(np.float32); return im[...,0]*256+im[...,1]+im[...,2]/256-32768
def mosaic(z,r):
    cx,cy=tile(z,lat,lon);x0,y0=int(cx)-r,int(cy)-r
    L=[(z,x0+i,y0+j) for j in range(2*r+1) for i in range(2*r+1)]
    with ThreadPoolExecutor(12) as ex: T=list(ex.map(get,L))
    k=2*r+1; M=np.block([[T[j*k+i] for i in range(k)] for j in range(k)])
    return M,((cx-x0)*256,(cy-y0)*256),156543.03392*math.cos(math.radians(lat))/2**z
near=mosaic(12,4); far=mosaic(10,4)
print(near[0].shape,near[2],near[0].shape[0]*near[2]/2, far[0].shape[0]*far[2]/2, near[0].min(),near[0].max())
np.savez('dem.npz',n=near[0],nc=near[1],nm=near[2],f=far[0],fc=far[1],fm=far[2])
