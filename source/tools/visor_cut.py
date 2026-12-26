exec(open('/tmp/geo.py').read())
def pieces(i):
    n=j['nodes'][i];p=j['meshes'][n['mesh']]['primitives'][0]
    v=acc(p['attributes']['POSITION']).astype(float); w=v@W[i][:3,:3].T+W[i][:3,3]
    idx=acc(p['indices']).ravel().reshape(-1,3).astype(int)
    u,inv=np.unique(np.round(w,4),axis=0,return_inverse=True); inv=inv.ravel(); par=np.arange(len(u))
    def f(x):
        while par[x]!=x: par[x]=par[par[x]]; x=par[x]
        return x
    for a,b,c in inv[idx]:
        A,B,C=f(a),f(b),f(c); par[B]=A; par[f(C)]=f(A)
    lab=np.array([f(x) for x in inv])[idx[:,0]]
    return w,idx,lab
out={}
w,idx,lab=pieces(58)
for l in np.unique(lab):
    t=w[idx[lab==l]]; S='L' if t[...,0].mean()>0 else 'R'
    out.setdefault(S,{})['COCKPIT_TOPGLASS']=[round(float(x),5) for x in t.mean(1).ravel()]
w,idx,lab=pieces(59)
for S,ls in {'L':[30820,30985,30727],'R':[1526,1385,1672]}.items():
    m=np.isin(lab,ls); t=w[idx[m]]; print(S,m.sum(),t.reshape(-1,3).min(0),t.reshape(-1,3).max(0))
    out[S]['COCKPIT_THROTTLE']=[round(float(x),5) for x in t.mean(1).ravel()]
json.dump(out,open('../data/visor.json','w'),separators=(',',':'))
print({k:{a:len(b)//3 for a,b in v.items()} for k,v in out.items()})
