"""Draws four News & Affairs logo ideas for AnchorClub (Love Peace & Joy, Earth Card sky look).
Writes 1-heart-globe.svg .. 4-three-blessings.svg next to this file.
Run: python3 make_logos.py Original drawings, no outside artwork."""
from pathlib import Path
OUT = Path(__file__).parent

# Colours from docs/brand/colours.md (taken from the live home banner and the Earth Card image).
SKY_T = "#0a3c96"; SKY_B = "#50a0eb"; NAVY = "#10294f"; CLOUD = "#cde1f5"
OCEAN_T = "#50a0eb"; OCEAN_B = "#1d5fd6"; LAND = "#3fb873"; LAND_D = "#2a9659"
HEART = "#e5484d"; HEART_D = "#b83238"; SUN = "#ffc83d"; SUN_D = "#f0a81e"; WHITE = "#ffffff"; PALE = "#eef6ff"
FONT = "Inter, 'Arial Black', Arial, Helvetica, sans-serif"

def svg(body, defs=""):
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">'
            f'<defs>{defs}</defs>{body}</svg>\n')

def globe_defs(id_, cx, cy, r):
    return (f'<radialGradient id="{id_}o" cx="{cx - r*0.35}" cy="{cy - r*0.4}" r="{r*1.6}" gradientUnits="userSpaceOnUse">'
            f'<stop offset="0" stop-color="{OCEAN_T}"/><stop offset="1" stop-color="{OCEAN_B}"/></radialGradient>'
            f'<clipPath id="{id_}c"><circle cx="{cx}" cy="{cy}" r="{r}"/></clipPath>')

def globe(id_, cx, cy, r, outline=None):
    # Continents are drawn on a 100x100 box and scaled to the globe; simple friendly shapes, not a map.
    s = r / 50
    land = (
        "M18 22 C26 14 40 14 46 22 C50 28 44 34 40 38 C36 42 40 48 36 54 C33 59 28 58 26 52 C24 46 16 44 14 36 C12 30 13 26 18 22 Z"
        "M34 62 C40 60 46 64 46 72 C46 80 40 90 34 92 C30 86 30 76 31 70 C31 66 31 63 34 62 Z"
        "M56 18 C64 12 80 14 88 22 C94 28 92 34 84 36 C78 37 76 42 80 48 C84 54 80 60 72 58 C66 57 62 52 60 46 C58 40 52 38 52 32 C52 26 52 21 56 18 Z"
        "M64 62 C70 60 78 64 80 70 C82 78 76 86 70 86 C64 86 62 78 62 72 C62 67 62 64 64 62 Z"
    )
    o = f' stroke="{outline}" stroke-width="5"' if outline else ''
    return (f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="url(#{id_}o)"/>'
            f'<g clip-path="url(#{id_}c)"><path transform="translate({cx - r} {cy - r}) scale({s})" d="{land}" fill="{LAND}"/>'
            f'<ellipse cx="{cx - r*0.35}" cy="{cy - r*0.45}" rx="{r*0.45}" ry="{r*0.25}" fill="{WHITE}" opacity="0.22"/></g>'
            f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none"{o}/>')

def heart(cx, cy, w, fill=HEART, stroke=None):
    s = w / 100
    d = "M50 88 C20 66 4 50 4 30 C4 14 16 4 30 4 C40 4 47 10 50 18 C53 10 60 4 70 4 C84 4 96 14 96 30 C96 50 80 66 50 88 Z"
    st = f' stroke="{stroke}" stroke-width="{6/s:.1f}"' if stroke else ''
    return f'<path transform="translate({cx - w/2} {cy - w*0.46}) scale({s})" d="{d}" fill="{fill}"{st}/>'

def cloud(x, y, s, op=1):
    return (f'<g transform="translate({x} {y}) scale({s})" fill="{WHITE}" opacity="{op}">'
            '<circle cx="20" cy="20" r="14"/><circle cx="38" cy="14" r="18"/><circle cx="56" cy="22" r="12"/>'
            '<rect x="8" y="20" width="58" height="14" rx="7"/></g>')

def dove(x, y, s, body=WHITE, line=NAVY, solid=False):
    # A dove flying right with one wing raised. Drawn on a 120x80 box.
    sw = 0 if solid else 4 / s
    fill = line if solid else body
    wingline = '' if solid else (f'<path d="M40 40 C48 36 56 36 64 40 M34 30 C42 26 50 26 58 30 M28 20 C36 16 42 16 48 19" fill="none" stroke="#9cc4ee" stroke-width="{3/s:.1f}"/>')
    return (f'<g transform="translate({x} {y}) scale({s})" stroke="{line}" stroke-width="{sw:.1f}" stroke-linejoin="round" stroke-linecap="round">'
            f'<path d="M4 46 L32 54 C44 50 60 48 76 48 C80 38 92 32 102 38 L116 43 L103 47 C102 60 88 70 70 72 C54 74 40 70 32 66 L4 74 L18 61 Z" fill="{fill}"/>'
            f'<path d="M44 56 C38 38 26 20 8 6 C36 6 66 20 82 50 C70 56 56 58 44 56 Z" fill="{fill}"/>'
            + wingline +
            ('' if solid else f'<circle cx="99" cy="42" r="2.6" fill="{line}" stroke="none"/>') + '</g>')

def sun(cx, cy, r, rays=12, joy_face=True):
    out = [f'<g stroke="{SUN_D}" stroke-width="{r*0.16:.1f}" stroke-linecap="round">']
    import math
    for i in range(rays):
        a = 2 * math.pi * i / rays
        x1, y1 = cx + math.cos(a) * r * 1.3, cy + math.sin(a) * r * 1.3
        x2, y2 = cx + math.cos(a) * r * 1.65, cy + math.sin(a) * r * 1.65
        out.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}"/>')
    out.append('</g>')
    out.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{SUN}" stroke="{SUN_D}" stroke-width="{r*0.1:.1f}"/>')
    if joy_face:
        e = r * 0.32
        out.append(f'<g fill="{NAVY}"><circle cx="{cx - e}" cy="{cy - r*0.15}" r="{r*0.1:.1f}"/><circle cx="{cx + e}" cy="{cy - r*0.15}" r="{r*0.1:.1f}"/></g>')
        out.append(f'<path d="M{cx - r*0.42:.1f} {cy + r*0.15:.1f} Q{cx} {cy + r*0.62:.1f} {cx + r*0.42:.1f} {cy + r*0.15:.1f}" fill="none" stroke="{NAVY}" stroke-width="{r*0.11:.1f}" stroke-linecap="round"/>')
    return ''.join(out)

sky_bg = (f'<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{SKY_T}"/>'
          f'<stop offset="1" stop-color="{SKY_B}"/></linearGradient>')

# A. Heart Globe: the Earth with a heart on top and a NEWS ribbon, on the Earth Card sky.
A = svg(
    f'<rect x="8" y="8" width="240" height="240" rx="52" fill="url(#sky)"/>'
    + cloud(22, 168, 0.9, 0.55) + cloud(168, 182, 0.75, 0.45)
    + globe("a", 128, 116, 70, outline=WHITE)
    + heart(128, 40, 42, stroke=WHITE)
    # ribbon with folded tails
    + f'<path d="M30 168 L52 160 L52 204 L30 196 L40 182 Z" fill="{CLOUD}"/>'
    + f'<path d="M226 168 L204 160 L204 204 L226 196 L216 182 Z" fill="{CLOUD}"/>'
    + f'<rect x="48" y="156" width="160" height="44" rx="8" fill="{WHITE}"/>'
    + f'<text x="128" y="190" text-anchor="middle" font-family="{FONT}" font-weight="800" font-size="34" letter-spacing="4" fill="{NAVY}">NEWS</text>',
    sky_bg + globe_defs("a", 128, 116, 70))

# B. Peace Dove: a dove carries the news (a folded paper) over a rising Earth.
B = svg(
    f'<rect x="8" y="8" width="240" height="240" rx="52" fill="{PALE}"/>'
    + f'<g clip-path="url(#bclip)">' + globe("b", 128, 262, 130) + '</g>'
    + cloud(30, 30, 0.8, 1) + cloud(176, 58, 0.6, 1)
    + dove(30, 50, 1.45)
    # folded paper held at the beak
    + f'<g transform="translate(188 104) rotate(14)"><rect x="-4" y="0" width="38" height="30" rx="3" fill="{WHITE}" stroke="{NAVY}" stroke-width="4"/>'
    f'<path d="M3 9 H27 M3 16 H27 M3 23 H19" stroke="{HEART}" stroke-width="3.5" stroke-linecap="round"/></g>',
    globe_defs("b", 128, 262, 130) + '<clipPath id="bclip"><rect x="8" y="8" width="240" height="240" rx="52"/></clipPath>')

# C. Joy Bubble: a white speech bubble (an announcement) with a smiling sun and the Earth inside.
C = svg(
    f'<rect x="8" y="8" width="240" height="240" rx="52" fill="url(#sky)"/>'
    + f'<path d="M48 44 H208 C222 44 230 52 230 66 V170 C230 184 222 192 208 192 H112 L70 228 L78 192 H48 C34 192 26 184 26 170 V66 C26 52 34 44 48 44 Z" fill="{WHITE}"/>'
    + sun(176, 84, 24)
    + globe("c", 104, 108, 46)
    + f'<text x="128" y="180" text-anchor="middle" font-family="{FONT}" font-weight="800" font-size="30" letter-spacing="5" fill="{NAVY}">NEWS</text>',
    sky_bg + globe_defs("c", 104, 108, 46))

# D. Three Blessings: the Earth with an orbit carrying Love (heart), Peace (dove) and Joy (sun).
import math
def orbit_pt(t_deg, cx=128, cy=134, rx=100, ry=38, rot=-18):
    t = math.radians(t_deg); r = math.radians(rot)
    x, y = rx * math.cos(t), ry * math.sin(t)
    return cx + x * math.cos(r) - y * math.sin(r), cy + x * math.sin(r) + y * math.cos(r)
hx, hy = orbit_pt(150); sx, sy = orbit_pt(-25); dx, dy = orbit_pt(70)
D = svg(
    f'<circle cx="128" cy="128" r="120" fill="url(#sky)"/>'
    + f'<circle cx="128" cy="128" r="109" fill="none" stroke="{WHITE}" stroke-width="3" opacity="0.5"/>'
    + f'<ellipse cx="128" cy="134" rx="100" ry="38" fill="none" stroke="{WHITE}" stroke-width="6" opacity="0.85" transform="rotate(-18 128 134)"/>'
    + globe("d", 128, 128, 60, outline=WHITE)
    + f'<path d="M28 134 A100 38 0 0 0 228 134" fill="none" stroke="{WHITE}" stroke-width="6" transform="rotate(-18 128 134)"/>'
    + f'<circle cx="{hx:.1f}" cy="{hy:.1f}" r="24" fill="{WHITE}"/>' + heart(hx, hy, 30)
    + f'<circle cx="{sx:.1f}" cy="{sy:.1f}" r="24" fill="{WHITE}"/>' + sun(sx, sy, 10, joy_face=False)
    + f'<circle cx="{dx:.1f}" cy="{dy:.1f}" r="24" fill="{WHITE}"/>' + dove(dx - 19, dy - 13, 0.32, solid=True)
    ,
    sky_bg + globe_defs("d", 128, 128, 60))

for name, s in {"1-heart-globe": A, "2-peace-dove": B, "3-sky-bubble": C, "4-three-blessings": D}.items():
    (OUT / f"{name}.svg").write_text(s)
print("wrote 4 logos")
