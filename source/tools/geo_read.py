import json,struct,numpy as np,sys
j=json.load(open('cockpit.gltf'))
bufs=[np.memmap(b['uri'],dtype=np.uint8,mode='r') for b in j['buffers']]
T={5120:np.int8,5121:np.uint8,5122:np.int16,5123:np.uint16,5125:np.uint32,5126:np.float32}
N={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4}
def acc(i):
    a=j['accessors'][i]; bv=j['bufferViews'][a['bufferView']]; t=np.dtype(T[a['componentType']]); n=N[a['type']]
    o=bv.get('byteOffset',0)+a.get('byteOffset',0); s=bv.get('byteStride') or t.itemsize*n
    b=bufs[bv['buffer']]
    raw=np.lib.stride_tricks.as_strided(b[o:o+s*(a['count']-1)+t.itemsize*n],shape=(a['count'],t.itemsize*n),strides=(s,1))
    r=np.frombuffer(raw.tobytes(),t).reshape(a['count'],n)
    if a.get('normalized'): r=r/np.iinfo(t).max
    return r
def mat(n):
    if 'matrix' in n: return np.array(n['matrix']).reshape(4,4).T
    t=n.get('translation',[0,0,0]);x,y,z,w=n.get('rotation',[0,0,0,1]);s=n.get('scale',[1,1,1])
    R=np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],[2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],[2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]])
    m=np.eye(4);m[:3,:3]=R*np.array(s);m[:3,3]=t;return m
W={}
def walk(i,p):
    W[i]=p@mat(j['nodes'][i])
    for c in j['nodes'][i].get('children',[]): walk(c,W[i])
kids={c for n in j['nodes'] for c in n.get('children',[])}
for i in range(len(j['nodes'])):
    if i not in kids: walk(i,np.eye(4))
