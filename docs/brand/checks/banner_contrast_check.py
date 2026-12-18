"""Checks that every white word on the News and home sky banners is readable (WCAG contrast),
at phone and PC widths, with the sky placement and navy veils used in the site.
Run: python3 docs/brand/checks/banner_contrast_check.py   (needs Pillow). Prints FAILS: [] when all pass."""

from banner_contrast_sim import *
phone=Image.open(A+'sky-phone.webp').convert('RGB'); wide=Image.open(A+'sky-wide.webp').convert('RGB')
from PIL import ImageOps
NAVY=(10,60,150)
mp=ImageOps.mirror(phone)
flat=lambda a:(lambda x,y,W,H:(NAVY,a))
def lr(a0,a1,stop): return lambda x,y,W,H:(NAVY, a0+(a1-a0)*min(1,x/(W*stop)))
fails=[]
def m(name,im,boxes):
    for l,w,p5,need in measure(name,im,boxes):
        if p5<need: fails.append((name,l,p5))
print('=== News, phone sky mirrored + top + navy 30%')
for W in [288,328,358,390,480,600]:
    b=[('title',(116,24,W-20,54),3.0),('zh',(116,54,min(250,W-20),84),3.0),('tagline',(116,88,min(250,W-20),106),4.5)]
    m(f'News phone {W}', overlay(bg(mp,W,132,0),flat(.3)), b)
print('=== News, wide sky + top + navy 30%')
for W in [608,736,900,1000]:
    b=[('title',(152,32,470,70),3.0),('zh',(152,70,300,108),3.0),('tagline',(152,112,320,132),4.5)]
    m(f'News PC {W}', overlay(bg(wide,W,152,0),flat(.3)), b)
print('=== Home, as it is (no veil, by the owner\'s choice; shown for reference)')
for W,H in [(288,480),(328,462),(390,462),(600,440)]:
    b=[('CHINESE',(24,28,110,44),4.5),('zh 48',(24,48,190,108),3.0),('pinyin',(24,108,170,136),4.5),('ENGLISH',(24,169,110,185),4.5),('Earth Card',(24,189,200,229),3.0),('tagline',(24,245,min(260,W-24),273),4.5)]
    measure(f'Home phone {W}', bg(phone,W,H,1), b)
for W in [608,736,900,1000]:
    b=[('CHINESE',(40,40,130,56),4.5),('zh 60',(40,60,260,135),3.0),('pinyin',(40,135,200,163),4.5),('ENGLISH',(40,196,130,212),4.5),('Earth Card',(40,216,260,256),3.0),('tagline',(40,272,280,300),4.5)]
    measure(f'Home PC {W}', bg(wide,W,457,1), b)
print('FAILS (News banner):',fails)
