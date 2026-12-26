import numpy as np,cv2,math,struct
F=cv2.imread('out/far.png');S=F.shape[0];R=1200.;fo=F[...,0]>127;rng=np.random.default_rng(4);A=[]
grid=set()
def put(x,z,far):
    g=(round(x/ (3.2 if not far else 7)),round(z/(3.2 if not far else 7)))
    if g in grid: return
    grid.add(g);A.append((x,z,rng.uniform(17,29) if rng.random()<.75 else rng.uniform(11,18),0 if rng.random()<.72 else 1,rng.random()))
for i in range(4200):
    a=i/4200*2*math.pi;s,c=math.sin(a),math.cos(a);d=70.;hit=False
    while d<1150:
        x,z=d*s,11+d*c;u,v=int((x+R)/(2*R)*S),int((z+R)/(2*R)*S)
        if 0<=u<S and 0<=v<S and fo[v,u]:
            hit=True
            for k in range(4): q=d+k*rng.uniform(4,9)+rng.uniform(0,3);put(q*s+rng.normal(0,1.2),11+q*c+rng.normal(0,1.2),d>600)
            break
        d+=1.5
    if not hit and i%2==0:                      # beyond the mapped woods: the far tree line round the plain
        w=1200+260*math.sin(a*3.1)+120*math.sin(a*7.7+1)
        for k in range(3): q=w+k*22+rng.uniform(0,16);put(q*s,11+q*c,True)
A=np.array(A,np.float32);print(len(A));open('out/trees.bin','wb').write(A.tobytes())
