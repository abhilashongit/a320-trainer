import ctypes,numpy as np,cv2
L=ctypes.CDLL('/tmp/ap/trees.so');W,H=512,1024;A=np.zeros((H,W*4,4),np.float32)
for i in range(4):
    im=np.zeros((H,W,4),np.float32);(L.conifer if i<3 else L.broad)(im.ctypes.data_as(ctypes.c_void_p),W,H,i+3);A[:,i*W:(i+1)*W]=im
rgb,a=A[...,:3],A[...,3];b=cv2.GaussianBlur(rgb*a[...,None],(0,0),9)/np.maximum(cv2.GaussianBlur(a,(0,0),9),1e-3)[...,None];rgb=np.where(a[...,None]>0,rgb,b)
srgb=np.clip(rgb,0,1)**(1/2.2);o=(np.dstack([srgb[...,::-1],a])*255).astype(np.uint8);o=cv2.resize(o,(1024,512),interpolation=cv2.INTER_AREA);cv2.imwrite('/tmp/ap/out/trees.png',o)
f=o[...,:3]*(o[...,3:]/255.)+np.array([230,200,170])*(1-o[...,3:]/255.);cv2.imwrite('/tmp/ap/tr_s.jpg',f.astype(np.uint8))
