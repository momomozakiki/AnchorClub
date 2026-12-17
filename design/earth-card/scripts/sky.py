from PIL import Image, ImageDraw, ImageFont, ImageFilter
import random, math
W,H=1600,1000
I="/usr/share/fonts/opentype/inter/"
ZH="/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc"
def F(p,s): return ImageFont.truetype(p,s)
def grad(top,bot):
    img=Image.new("RGB",(W,H)); d=ImageDraw.Draw(img)
    for y in range(H):
        t=y/H; d.line([(0,y),(W,y)],fill=tuple(int(top[i]+(bot[i]-top[i])*t) for i in range(3)))
    return img.convert("RGBA")
def cloud(img,cx,cy,w,seed,alpha=255,blur=6):
    rnd=random.Random(seed)
    M=Image.new("L",(W,H),0); d=ImageDraw.Draw(M)
    n=9
    for i in range(n):
        x=cx-w/2+w*i/(n-1)+rnd.uniform(-w*.03,w*.03)
        edge=1-abs(i-(n-1)/2)/((n-1)/2)
        r=w*(0.10+0.13*edge)*rnd.uniform(.85,1.15)
        y=cy-r*0.55
        d.ellipse([x-r,y-r,x+r,y+r],fill=255)
    d.rounded_rectangle([cx-w/2,cy-w*0.08,cx+w/2,cy+w*0.06],radius=int(w*0.07),fill=255)
    M=M.filter(ImageFilter.GaussianBlur(blur*0.6))
    top=cy-w*0.35; bot=cy+w*0.06
    G=Image.new("RGBA",(W,H),(255,255,255,255)); gd=ImageDraw.Draw(G)
    for y in range(max(0,int(top)),min(H,int(bot)+1)):
        t=max(0,min(1,(y-top)/(bot-top)))**1.6
        col=tuple(int(255+(c-255)*t) for c in (205,225,245))
        gd.line([(0,y),(W,y)],fill=col+(255,))
    gd.rectangle([0,min(H,int(bot)+1),W,H],fill=(205,225,245,255))
    A=M.point(lambda v:int(v*alpha/255)); G.putalpha(A)
    halo=Image.new("RGBA",(W,H),(255,255,255,0)); halo.putalpha(M.filter(ImageFilter.GaussianBlur(blur*4)).point(lambda v:int(v*0.35*alpha/255)))
    img.alpha_composite(halo); img.alpha_composite(G)
def glow(img,x,y,r,col):
    L=Image.new("RGBA",(W,H),(0,0,0,0)); d=ImageDraw.Draw(L)
    d.ellipse([x-r,y-r,x+r,y+r],fill=col); img.alpha_composite(L.filter(ImageFilter.GaussianBlur(r*0.5)))
def spaced(d,x,y,t,f,fill,sp=6,center=False):
    tw=sum(d.textlength(c,font=f)+sp for c in t)-sp
    if center: x=x-tw/2
    for c in t: d.text((x,y),c,font=f,fill=fill); x+=d.textlength(c,font=f)+sp
def ctext(d,y,t,f,fill,cx=W/2,shadow=None):
    tw=d.textlength(t,font=f)
    if shadow: d.text((cx-tw/2+2,y+3),t,font=f,fill=shadow)
    d.text((cx-tw/2,y),t,font=f,fill=fill)
def shadowtext(img,pos,t,f,fill):
    L=Image.new("RGBA",(W,H),(0,0,0,0)); ImageDraw.Draw(L).text((pos[0],pos[1]+4),t,font=f,fill=(10,50,120,110))
    img.alpha_composite(L.filter(ImageFilter.GaussianBlur(8))); ImageDraw.Draw(img).text(pos,t,font=f,fill=fill)
out="/mnt/project-files/earth-card/"
PY="Dì Qiú Zhèng"
# A: bright day sky, centered navy... white text with soft shadow, clouds along bottom
a=grad((30,110,220),(170,215,250)); glow(a,800,380,420,(255,255,255,70))
for i,(x,y,w) in enumerate([(150,930,520),(560,980,600),(1000,950,560),(1420,960,560),(300,260,240),(1330,200,300)]):
    cloud(a,x,y,w,i,240 if y>500 else 200)
d=ImageDraw.Draw(a)
spaced(d,800,190,"CHINESE",F(I+"Inter-SemiBold.otf",28),(235,245,255),8,True)
f=F(ZH,190); t="地球证"; tw=d.textlength(t,font=f); shadowtext(a,(800-tw/2,235),t,f,"white")
d=ImageDraw.Draw(a); ctext(d,450,PY,F(I+"Inter-Medium.otf",50),(235,245,255))
d.line([(700,545),(900,545)],fill="white",width=3)
spaced(d,800,575,"ENGLISH",F(I+"Inter-SemiBold.otf",28),(235,245,255),8,True)
f=F(I+"InterDisplay-Bold.otf",120); t="Earth Card"; tw=d.textlength(t,font=f); shadowtext(a,(800-tw/2,615),t,f,"white")
a.convert("RGB").save(out+"sky-1-bright-day.png")
# B: deep blue sky, sun glow top right, big clouds right, text left
b=grad((10,60,150),(80,160,235)); glow(b,1350,160,260,(255,250,230,140))
for i,(x,y,w) in enumerate([(1250,860,700),(1500,700,450),(950,980,520),(1100,420,330),(200,960,380)]):
    cloud(b,x,y,w,10+i,235)
d=ImageDraw.Draw(b); x0=120
def lab(y,t):
    d.rounded_rectangle([x0,y+5,x0+8,y+30],radius=3,fill=(170,215,255)); spaced(d,x0+26,y,t,F(I+"Inter-SemiBold.otf",28),(205,228,255),7)
lab(150,"CHINESE"); shadowtext(b,(x0-6,195),"地球证",F(ZH,175),"white"); d=ImageDraw.Draw(b)
d.text((x0,395),PY,font=F(I+"Inter-Medium.otf",52),fill=(200,228,255))
d.line([(x0,505),(x0+500,505)],fill=(255,255,255),width=2); d.line([(x0,505),(x0+110,505)],fill=(170,215,255),width=6)
lab(560,"ENGLISH"); shadowtext(b,(x0-4,605),"Earth Card",F(I+"InterDisplay-Bold.otf",120),"white")
b.convert("RGB").save(out+"sky-2-deep-sky.png")
# C: frosted white card floating among clouds
c=grad((60,140,235),(190,225,252))
for i,(x,y,w) in enumerate([(220,820,560),(1380,860,620),(800,1000,800),(260,200,300),(1380,180,340)]):
    cloud(c,x,y,w,20+i,235)
pan=Image.new("RGBA",(W,H),(0,0,0,0)); pd=ImageDraw.Draw(pan)
pd.rounded_rectangle([420,170,1180,800],radius=40,fill=(20,60,130,70)); pan=pan.filter(ImageFilter.GaussianBlur(25)); c.alpha_composite(pan)
pan=Image.new("RGBA",(W,H),(0,0,0,0)); pd=ImageDraw.Draw(pan)
pd.rounded_rectangle([420,160,1180,790],radius=40,fill=(255,255,255,232),outline=(255,255,255,255),width=2); c.alpha_composite(pan)
d=ImageDraw.Draw(c); navy=(14,70,170); mid=(70,130,210)
spaced(d,800,210,"CHINESE",F(I+"Inter-SemiBold.otf",26),mid,8,True)
ctext(d,250,"地球证",F(ZH,160),navy); ctext(d,440,PY,F(I+"Inter-Medium.otf",46),mid)
d.line([(720,530),(880,530)],fill=(120,175,240),width=3)
spaced(d,800,565,"ENGLISH",F(I+"Inter-SemiBold.otf",26),mid,8,True)
ctext(d,605,"Earth Card",F(I+"InterDisplay-Bold.otf",110),navy)
c.convert("RGB").save(out+"sky-3-cloud-card.png")
# D: sky top, white band bottom with text
dimg=grad((25,100,210),(140,200,245)); glow(dimg,800,120,300,(255,255,255,60))
for i,(x,y,w) in enumerate([(150,650,440),(520,680,480),(900,660,460),(1260,670,480),(1560,650,400),(1300,170,240),(250,220,200)]):
    cloud(dimg,x,y,w,30+i,240)
d=ImageDraw.Draw(dimg); d.rectangle([0,600,W,H],fill="white")
d.rectangle([0,600,W,606],fill=(120,180,240))
shadowtext(dimg,(800-d.textlength("地球证",font=F(ZH,190))/2,170),"地球证",F(ZH,190),"white"); d=ImageDraw.Draw(dimg)
spaced(d,800,120,"CHINESE",F(I+"Inter-SemiBold.otf",28),(235,245,255),8,True)
ctext(d,385,PY,F(I+"Inter-Medium.otf",50),(240,248,255))
spaced(d,800,665,"ENGLISH",F(I+"Inter-SemiBold.otf",28),(70,130,210),8,True)
ctext(d,710,"Earth Card",F(I+"InterDisplay-Bold.otf",130),(14,70,170))
dimg.convert("RGB").save(out+"sky-4-sky-and-white.png")
