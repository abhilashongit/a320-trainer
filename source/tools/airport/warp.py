import sys;sys.path.insert(0,'/tmp')
import numpy as np,cv2,math,subprocess
from geo import *
OFF=12.3
b=(14.4515,46.2283,14.4570,46.2320)
subprocess.run(['curl','-s',f'https://services.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/export?bbox={b[0]},{b[1]},{b[2]},{b[3]}&bboxSR=4326&imageSR=3857&size=3000,2917&format=jpg&f=json','-o','e.json'])
import json;j=json.load(open('e.json'));print(j['extent'],j['width'],j['height']);subprocess.run(['curl','-s',j['href'],'-o','esri2.jpg'])
im=cv2.imread('esri2.jpg');E=j['extent'];R=6378137.
def px(x,z):   # sim -> image
    q=B+left*x+f*(z-OFF);lo=lon0+q[0]/kx;la=lat0+q[1]/ky
    mx=R*math.radians(lo);my=R*math.log(math.tan(math.pi/4+math.radians(la)/2));return [(mx-E['xmin'])/(E['xmax']-E['xmin'])*im.shape[1],(E['ymax']-my)/(E['ymax']-E['ymin'])*im.shape[0]]
# picture as seen from above with the terminal at the top: x to the left
X0,X1,Z0,Z1=-150,178,-110,54;s=6
src=np.float32([px(X1,Z1),px(X0,Z1),px(X0,Z0)]);dst=np.float32([[0,0],[(X1-X0)*s,0],[(X1-X0)*s,(Z1-Z0)*s]])
w=cv2.warpAffine(im,cv2.getAffineTransform(src,dst),((X1-X0)*s,(Z1-Z0)*s),flags=cv2.INTER_CUBIC)
for x in range(-140,178,20): cv2.line(w,(int((X1-x)*s),0),(int((X1-x)*s),w.shape[0]),(0,0,255) if x==0 else (255,160,0),1);cv2.putText(w,str(x),(int((X1-x)*s)+2,12),0,.45,(0,0,255),1)
for z in range(-100,54,20): cv2.line(w,(0,int((Z1-z)*s)),(w.shape[1],int((Z1-z)*s)),(255,160,0),1);cv2.putText(w,str(z),(2,int((Z1-z)*s)-2),0,.45,(0,0,255),1)
cv2.imwrite('top.jpg',w);cv2.imwrite('top_a.jpg',w[:,300:1100]);cv2.imwrite('top_b.jpg',w[:,1000:1900])
