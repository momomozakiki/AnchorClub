from PIL import Image, ImageDraw, ImageFont, ImageFilter
import math
S=2; W,H=1600*S,1000*S
img=Image.new("RGB",(W,H))
d=ImageDraw.Draw(img)
top=(8,36,92); bot=(30,110,230)
for y in range(H):
    t=y/H
    for_c=tuple(int(top[i]+(bot[i]-top[i])*t) for i in range(3))
    d.line([(0,y),(W,y)],fill=for_c)
# diagonal light
ov=Image.new("RGBA",(W,H),(0,0,0,0)); od=ImageDraw.Draw(ov)
cx,cy,r=int(1210*S),int(520*S),int(380*S)
od.ellipse([cx-r-60*S,cy-r-60*S,cx+r+60*S,cy+r+60*S],fill=(120,190,255,40))
ov=ov.filter(ImageFilter.GaussianBlur(60*S)); img.paste(ov,(0,0),ov)
# globe
g=Image.new("RGBA",(W,H),(0,0,0,0)); gd=ImageDraw.Draw(g)
gd.ellipse([cx-r,cy-r,cx+r,cy+r],fill=(255,255,255,28),outline=(255,255,255,210),width=4*S)
for k in range(1,6):
    w=int(r*math.cos(k*math.pi/12))
    gd.ellipse([cx-w,cy-r,cx+w,cy+r],outline=(255,255,255,90),width=2*S)
gd.line([(cx,cy-r),(cx,cy+r)],fill=(255,255,255,90),width=2*S)
for k in range(-4,5):
    yy=cy+int(r*math.sin(k*math.pi/10)); hw=int(math.sqrt(max(r*r-(yy-cy)**2,0)))
    gd.line([(cx-hw,yy),(cx+hw,yy)],fill=(255,255,255,90),width=2*S)
# orbit ring
ring=Image.new("RGBA",(W,H),(0,0,0,0)); rd=ImageDraw.Draw(ring)
rd.ellipse([cx-r-150*S,cy-110*S,cx+r+150*S,cy+110*S],outline=(255,255,255,170),width=3*S)
ring=ring.rotate(-18,center=(cx,cy)); g=Image.alpha_composite(g,ring)
gd=ImageDraw.Draw(g)
a=r+150*S;b=110*S;t=math.radians(200);th=math.radians(18)
x=a*math.cos(t);y=b*math.sin(t)
px=cx+int(x*math.cos(th)-y*math.sin(th));py=cy+int(x*math.sin(th)+y*math.cos(th))
gd.ellipse([px-14*S,py-14*S,px+14*S,py+14*S],fill=(255,255,255,255))
img.paste(g,(0,0),g)
d=ImageDraw.Draw(img)
I="/usr/share/fonts/opentype/inter/"
lab=ImageFont.truetype(I+"Inter-SemiBold.otf",30*S)
zh=ImageFont.truetype("/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",170*S)
py_f=ImageFont.truetype(I+"Inter-Medium.otf",54*S)
en=ImageFont.truetype(I+"InterDisplay-Bold.otf",120*S) if True else None
def spaced(x,y,t,f,fill,sp):
    for ch in t:
        d.text((x,y),ch,font=f,fill=fill); x+=d.textlength(ch,font=f)+sp
x0=130*S
def label(y,t):
    d.rounded_rectangle([x0,y+6*S,x0+8*S,y+30*S],radius=3*S,fill=(140,200,255))
    spaced(x0+28*S,y,t,lab,(200,225,255),6*S)
label(150*S,"CHINESE")
d.text((x0-8*S,200*S),"地球证",font=zh,fill="white")
d.text((x0,400*S),"Dì Qiú Zhèng",font=py_f,fill=(190,220,255))
d.line([(x0,520*S),(x0+520*S,520*S)],fill=(255,255,255,),width=2*S)
d.line([(x0,520*S),(x0+120*S,520*S)],fill=(140,200,255),width=6*S)
label(580*S,"ENGLISH")
d.text((x0-4*S,630*S),"Earth Card",font=en,fill="white")
img=img.resize((1600,1000),Image.LANCZOS)
img.save("/mnt/project-files/earth-card/earth-card.png")
