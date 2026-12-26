"""How big is a voice message, and what is left of it when the app dies while recording? Needs ffmpeg on the PATH.
Makes a 2 minute speech-like sound (not a real voice), then cuts it at 200 random places as .aac and as .m4a."""
import os, random, subprocess, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import adts
def ff(*a): return subprocess.run(['ffmpeg', '-v', 'error', '-y', *a], capture_output=True, text=True).stderr
with tempfile.TemporaryDirectory() as d:
    p = lambda n: os.path.join(d, n)
    ff('-f', 'lavfi', '-i', 'anoisesrc=d=120:c=pink:r=44100:a=0.4:seed=1,bandpass=f=900:w=1400,tremolo=f=4:d=0.9', '-ac', '1', p('s.wav'))
    print('kbps | 2 minutes as .aac | as .m4a')
    for k in (24, 32, 48, 64):
        for x in ('aac', 'm4a'): ff('-i', p('s.wav'), '-ac', '1', '-ar', '24000', '-c:a', 'aac', '-b:a', f'{k}k', p(f'{k}.{x}'))
        print(f"{k} | {os.path.getsize(p(f'{k}.aac'))/1e6:.2f} MB | {os.path.getsize(p(f'{k}.m4a'))/1e6:.2f} MB")
    def plays(data, x):
        with open(p('t.' + x), 'wb') as h: h.write(data)
        return not ff('-i', p('t.' + x), '-f', 'null', '-')
    aac, m4a = (open(p('32.' + x), 'rb').read() for x in ('aac', 'm4a')); r = random.Random(1)
    n, sec = adts.whole(aac)[1:]; print(f'32 kbps: {n} frames, {sec:.2f} seconds')
    cuts = [r.randrange(2000, len(m4a) - 50) for _ in range(200)]
    print('cut .aac, trimmed to whole frames, plays with no error:', sum(plays(adts.whole(aac[:c])[0], 'aac') for c in cuts), 'of 200')
    print('cut .aac, not trimmed, plays with no error:', sum(plays(aac[:c], 'aac') for c in cuts), 'of 200')
    print('cut .m4a, plays:', sum(plays(m4a[:c], 'm4a') for c in cuts), 'of 200')
