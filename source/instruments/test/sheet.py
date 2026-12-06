import sys
from PIL import Image, ImageDraw
files=sys.argv[2:]; ims=[Image.open(f).convert('RGB') for f in files]
W=max(i.width for i in ims); H=sum(i.height+6 for i in ims)
S=Image.new('RGB',(W,H),(110,40,40)); y=0
for i in ims: S.paste(i,(0,y)); y+=i.height+6
S.save(sys.argv[1])
