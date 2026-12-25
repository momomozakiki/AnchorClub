"""ADTS AAC: walk whole frames. 1 frame = 1024 samples."""
RATES=[96000,88200,64000,48000,44100,32000,24000,22050,16000,12000,11025,8000]
def whole(b):
    i=n=0; rate=0
    while i+7<=len(b) and b[i]==0xff and (b[i+1]&0xf6)==0xf0:
        L=((b[i+3]&3)<<11)|(b[i+4]<<3)|(b[i+5]>>5)
        if L<7 or i+L>len(b): break
        rate=RATES[(b[i+2]>>2)&15]; i+=L; n+=1
    return b[:i],n,(n*1024/rate if rate else 0)
