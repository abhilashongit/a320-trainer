"""Prepares the head filters for the headphone mode from MIT's KEMAR measurements (Gardner and Martin, 1994).
Each ear's response is kept as its loudness by frequency (diffuse-field equalised, so the measuring loudspeaker and
the average ear drop out) and its arrival time. Out: ears.bin."""
import numpy as np,struct
R=np.load('raw.npz'); src=R['src'];d=R['d'];fs=44100;N=2048;T=144
el=np.radians(src[:,1]);az=np.radians(src[:,0])
f=np.fft.rfftfreq(N,1/fs)
M=abs(np.fft.rfft(d,N,axis=1))                      # dir, freq, ear
# solid angle of each direction
w=np.zeros(len(src))
for e in np.unique(src[:,1]):
    m=src[:,1]==e; w[m]=max(np.cos(np.radians(e)),0.02)/m.sum()
w/=w.sum()
diff=np.sqrt(np.einsum('i,ifk->f',w,M**2)/2)
def smooth(x,frac=6):
    y=np.empty_like(x)
    for i,ff in enumerate(f):
        lo,hi=np.searchsorted(f,[ff*2**(-.5/frac),ff*2**(.5/frac)]); y[i]=np.sqrt(np.mean(x[lo:max(hi,lo+1)]**2))
    return y
H=M/np.maximum(smooth(diff,3)[None,:,None],diff.max()*1e-3)
# below 250 Hz the small loudspeaker gave little and the head shades nothing: run smoothly to level
k=np.clip(np.log2(np.maximum(f,1)/125)/1.5,0,1); k=k*k*(3-2*k)
H=np.exp(np.log(np.maximum(H,10**(-40/20)))*k[None,:,None])
hi=np.clip((f-17000)/4000,0,1); H=H*(1-hi)[None,:,None]+1e-4
def minphase(m):
    full=np.concatenate([m,m[-2:0:-1]]); c=np.fft.ifft(np.log(full)).real
    win=np.zeros(N);win[0]=1;win[N//2]=1;win[1:N//2]=2
    return np.fft.ifft(np.exp(np.fft.fft(c*win))).real
# arrival: first crossing of 15 % of the peak, on a 16x finer grid
U=16
def onset(h):
    X=np.fft.rfft(h,N); y=np.fft.irfft(X,N*U)*U; p=abs(y).max(); return np.argmax(abs(y)>.15*p)/U
on=np.array([[onset(h[:,0]),onset(h[:,1])] for h in d]); mid=on.mean(1)
itd=(on[:,0]-on[:,1])
print('ITD max ms',(abs(itd).max()/fs*1e3).round(3))
out=np.zeros((len(src),2,T),np.float32); W=np.ones(T);W[-24:]=np.cos(np.linspace(0,np.pi/2,24))**2
base=20.0
for i in range(len(src)):
    for e in range(2):
        h=minphase(H[i,:,e]); dl=base+(itd[i]/2 if e==0 else -itd[i]/2)
        X=np.fft.rfft(h)*np.exp(-2j*np.pi*f/fs*dl); out[i,e]=np.fft.irfft(X)[:T]*W
V=np.stack([-np.sin(az)*np.cos(el),np.sin(el),-np.cos(az)*np.cos(el)],1).astype(np.float32)
pass
g=np.sqrt((out**2).sum(2)); print('energy dB  L/R at 0,90L,180:')
with open('ears.bin','wb') as fo:
    fo.write(b'EARS'+struct.pack('<III',len(src),T,fs)); 
    for i in range(len(src)): fo.write(V[i].tobytes()+out[i].tobytes())
def at(a,e): 
    t=np.array([-np.sin(np.radians(a))*np.cos(np.radians(e)),np.sin(np.radians(e)),-np.cos(np.radians(a))*np.cos(np.radians(e))]); return np.argmax(V@t)
for a in (0,90,180,270):
    i=at(a,0); F=20*np.log10(abs(np.fft.rfft(out[i],N,axis=1))+1e-9); 
    print(a,(20*np.log10(g[i])).round(1),{b:(F[0][np.argmin(abs(f-b))].round(1),F[1][np.argmin(abs(f-b))].round(1)) for b in (100,500,1000,2000,4000,8000,12000)})
