import socket,subprocess,time,sys,json
b=subprocess.Popen(['/tmp/fbw_spike/target/release/a320_bridge','--port','47398']); time.sleep(0.5)
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.connect(('127.0.0.1',47398)); s.settimeout(1)
vals={}
def run(t):
    end=time.time()+t
    while time.time()<end:
        s.send(b'ping')
        try:
            for l in s.recv(65507).decode().split('\n'):
                if '\t' in l and l[0]!='@': v,n=l.split('\t',1); vals[n]=float(v)
        except socket.timeout: pass
for step in json.loads(sys.argv[1]):
    if step[0]=='wait': run(step[1]); print(step[1],{k:v for k,v in vals.items()})
    else: s.send(step[1].encode()); run(0.3)
b.kill()
