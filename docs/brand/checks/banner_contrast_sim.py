"""Simulates the banners as a browser draws them (object-fit: cover + object-position) and
measures white-text contrast in each text box. Boxes are in CSS px inside the banner."""
import sys
from PIL import Image
import os
A=os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../src/assets/')
def lum(c):
    c=[x/255 for x in c]; c=[x/12.92 if x<=0.03928 else ((x+0.055)/1.055)**2.4 for x in c]
    return 0.2126*c[0]+0.7152*c[1]+0.0722*c[2]
def cr(c): return 1.05/(lum(c)+0.05)
def bg(img, W, H, posy):  # posy 0 top, 1 bottom, x centred
    iw,ih=img.size; s=max(W/iw,H/ih); sw,sh=iw*s,ih*s
    ox=(sw-W)/2; oy=(sh-H)*posy
    return img.resize((round(sw),round(sh))).crop((round(ox),round(oy),round(ox)+W,round(oy)+H))
def overlay(im, fn):
    px=im.load(); W,H=im.size
    for y in range(H):
        for x in range(W):
            col,a=fn(x,y,W,H)
            if a: px[x,y]=tuple(round(p*(1-a)+q*a) for p,q in zip(px[x,y],col))
    return im
def measure(name, im, boxes):
    out=[]
    for label,(x0,y0,x1,y1),need in boxes:
        reg=im.crop((x0,y0,x1,y1)).getdata()
        ls=sorted(cr(p) for p in reg)
        worst=ls[0]; p5=ls[len(ls)//20]
        out.append((label,worst,p5,need))
        print(f'{name:34s} {label:18s} worst {worst:4.1f}  5% {p5:4.1f}  need {need}  {"OK" if p5>=need else "FAIL"}')
    return out
