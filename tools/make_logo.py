"""Bag Forever logo in the Forever family style (matching Portal, Docks and Navigator Forever):
BAG above, glowing blue/gold medallion with an open adventurer's rucksack in the center, and FOREVER below.
Like the other Forever emblems, the rucksack breaks out over the medallion ring: a potion, a scroll and gold
coins rise from its open mouth, and its side pouches and bottom sit on the ring. Drawn purely in code (PIL).

    python tools/make_logo.py

Outputs:
    media/BagForever_logo.png       800x800 full logo
    media/BagForever_logo-400.png   400x400 logo
    BagForever/Media/Logo.tga       128x128 in-game icon (emblem only)
    media/icon_preview.png          256x256 zoomed icon preview
    BagForever/Media/Sort.tga       64x64 sort button icon
    BagForever/Media/Reserve.tga    64x64 reserved slots button: closed padlock, protection on
    BagForever/Media/ReserveOff.tga 64x64 the same button with an open padlock, protection off
    BagForever/Media/Lock.tga       64x64 padlock badge on reserved slots (transparent)
    BagForever/Media/LockOpen.tga   64x64 the badge while protection is off (transparent)
"""
import math
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEDIA = os.path.join(ROOT, "media")
S = 4
W = 400 * S
FONTS = os.path.join(os.environ.get("WINDIR", r"C:\Windows"), "Fonts")
CX, CY, R = 200, 206, 104


def P(v):
    return v * S


def font(name, size):
    path = os.path.join(FONTS, name)
    if not os.path.exists(path):
        path = os.path.join(FONTS, "georgia.ttf")
    return ImageFont.truetype(path, P(size))


def solid(color):
    return Image.new("RGB", (W, W), color)


def vgrad(stops, top, bottom):
    img = Image.new("RGB", (1, W))
    for y in range(W):
        t = 0.0 if y <= top else 1.0 if y >= bottom else (y - top) / (bottom - top)
        for i in range(len(stops) - 1):
            p0, c0 = stops[i]
            p1, c1 = stops[i + 1]
            if p0 <= t <= p1:
                k = (t - p0) / (p1 - p0) if p1 > p0 else 0
                img.putpixel((0, y), tuple(round(a + (b - a) * k) for a, b in zip(c0, c1)))
                break
    return img.resize((W, W), Image.NEAREST)


def radial(center, radius, inner, outer, power=1.0):
    small = 256
    img = Image.new("RGB", (small, small))
    px = img.load()
    cx, cy, rr = center[0] / 400 * small, center[1] / 400 * small, radius / 400 * small
    for y in range(small):
        for x in range(small):
            t = min(1.0, math.hypot(x - cx, y - cy) / rr) ** power
            px[x, y] = tuple(round(a + (b - a) * t) for a, b in zip(inner, outer))
    return img.resize((W, W), Image.BICUBIC)


def blank():
    return Image.new("L", (W, W), 0)


def circle(r, cx=CX, cy=CY):
    m = blank()
    ImageDraw.Draw(m).ellipse((P(cx - r), P(cy - r), P(cx + r), P(cy + r)), fill=255)
    return m


def ell(x0, y0, x1, y1):
    m = blank()
    ImageDraw.Draw(m).ellipse((P(x0), P(y0), P(x1), P(y1)), fill=255)
    return m


def rrect(x0, y0, x1, y1, r):
    m = blank()
    ImageDraw.Draw(m).rounded_rectangle((P(x0), P(y0), P(x1), P(y1)), radius=P(r), fill=255)
    return m


def poly(points):
    m = blank()
    ImageDraw.Draw(m).polygon([(P(x), P(y)) for x, y in points], fill=255)
    return m


def rot_rect(p0, p1, hw):
    (x0, y0), (x1, y1) = p0, p1
    n = math.hypot(x1 - x0, y1 - y0)
    nx, ny = -(y1 - y0) / n * hw, (x1 - x0) / n * hw
    return poly([(x0 + nx, y0 + ny), (x1 + nx, y1 + ny), (x1 - nx, y1 - ny), (x0 - nx, y0 - ny)])


def union(*masks):
    out = masks[0]
    for m in masks[1:]:
        out = ImageChops.lighter(out, m)
    return out


def inter(a, b):
    return ImageChops.multiply(a, b)


def minus(a, b):
    return ImageChops.subtract(a, b)


def ring(r_out, r_in, cx=CX, cy=CY):
    return minus(circle(r_out, cx, cy), circle(r_in, cx, cy))


def grow(mask, px):
    return (
        mask.filter(ImageFilter.GaussianBlur(P(px) / 2))
        .point(lambda v: 255 if v > 24 else 0)
        .filter(ImageFilter.GaussianBlur(S / 2))
    )


def blur(mask, px):
    return mask.filter(ImageFilter.GaussianBlur(P(px)))


def put(base, mask, fill, opacity=255):
    if opacity < 255:
        mask = mask.point(lambda v: v * opacity // 255)
    base.paste(fill if isinstance(fill, Image.Image) else solid(fill), (0, 0), mask)


def glow(base, mask, color, strength=1.0):
    layer = Image.new("RGB", (W, W), (0, 0, 0))
    layer.paste(solid(color), (0, 0), mask.point(lambda v: min(255, int(v * strength))))
    return ImageChops.screen(base, layer)


def drop_shadow(base, mask, dy=4, size=5, opacity=190):
    sh = ImageChops.offset(blur(mask, size), 0, round(P(dy)))
    put(base, sh, (0, 0, 0), opacity)


GOLD_EDGE = [(0, (255, 232, 150)), (1, (136, 86, 24))]

# ---------------- background & Forever medallion ----------------
img = radial((200, 190), 300, (40, 36, 48), (6, 6, 9), power=1.2)
img = glow(img, blur(circle(R + 30), 26), (20, 75, 155), 0.55)

drop_shadow(img, circle(R + 2), dy=6, size=8, opacity=200)
img = glow(img, blur(ring(R + 6, R - 8), 7), (80, 185, 255), 1.0)
put(img, circle(R + 1), (10, 18, 34))
put(img, ring(R + 1, R - 2), vgrad([(0, (255, 238, 176)), (1, (140, 92, 26))], P(CY - R), P(CY + R)))
put(img, ring(R - 2, R - 15), vgrad([(0, (200, 236, 255)), (0.4, (92, 160, 236)), (1, (22, 52, 118))], P(CY - R), P(CY + R)))
img = glow(img, blur(ring(R - 4, R - 13), 2), (90, 190, 255), 0.6)

dots = blank()
dd = ImageDraw.Draw(dots)
for i in range(16):
    a = math.radians(i * 22.5)
    x, y = CX + (R - 8.5) * math.cos(a), CY + (R - 8.5) * math.sin(a)
    big = 3.4 if i % 4 == 0 else 2.2
    dd.polygon(
        [
            (P(x + big * math.cos(a)), P(y + big * math.sin(a))),
            (P(x - big * 0.6 * math.sin(a)), P(y + big * 0.6 * math.cos(a))),
            (P(x - big * math.cos(a)), P(y - big * math.sin(a))),
            (P(x + big * 0.6 * math.sin(a)), P(y - big * 0.6 * math.cos(a))),
        ],
        fill=255,
    )
put(img, grow(dots, 1), (40, 24, 6))
put(img, dots, vgrad([(0, (255, 240, 180)), (1, (196, 140, 50))], P(CY - R), P(CY + R)))
put(img, ring(R - 15, R - 19), vgrad([(0, (255, 236, 170)), (1, (150, 100, 30))], P(CY - R), P(CY + R)))
put(img, circle(R - 19), radial((CX, CY - 16), R - 10, (55, 128, 225), (10, 24, 64), power=0.95))
img = glow(img, blur(ring(R - 19, R - 27), 3), (110, 200, 255), 0.7)


# ---------------- open adventurer's rucksack emblem ----------------
BX = CX
MOUTH_Y = 164                       # line through the middle of the bag's open mouth
UPPER = rrect(-10, -10, 410, MOUTH_Y, 0)
LOWER = rrect(-10, MOUTH_Y, 410, 410, 0)

# warm treasure light behind the bag
img = glow(img, blur(circle(80, BX, CY + 10), 16), (240, 175, 60), 0.45)

mouth_out = ell(BX - 62, MOUTH_Y - 15, BX + 62, MOUTH_Y + 15)
mouth_in = ell(BX - 53, MOUTH_Y - 10, BX + 53, MOUTH_Y + 10)

# back rim of the mouth and the dark inside of the bag
drop_shadow(img, mouth_out, dy=3, size=4, opacity=200)
put(img, grow(mouth_out, 2.2), (30, 15, 5))
put(img, inter(minus(mouth_out, mouth_in), UPPER),
    vgrad([(0, (168, 98, 40)), (1, (104, 54, 20))], P(MOUTH_Y - 15), P(MOUTH_Y)))
put(img, mouth_in, radial((BX, MOUTH_Y + 7), 58, (10, 6, 3), (58, 30, 12), power=0.8))

# what rises out of the bag is cut off where it goes into the bag
CLIP = union(UPPER, mouth_in)


def coin(base, x, y, rx, ry, clip=None):
    m = ell(x - rx, y - ry, x + rx, y + ry)
    face = ell(x - rx * 0.68, y - ry * 0.68, x + rx * 0.68, y + ry * 0.68)
    face_rim = minus(face, ell(x - rx * 0.52, y - ry * 0.52, x + rx * 0.52, y + ry * 0.52))
    if clip is not None:
        m, face_rim = inter(m, clip), inter(face_rim, clip)
    drop_shadow(base, m, dy=1.6, size=1.8, opacity=170)
    put(base, grow(m, 1.3), (58, 32, 6))
    put(base, m, radial((x - rx * 0.35, y - ry * 0.45), max(rx, ry) * 1.7, (255, 246, 190), (178, 116, 24), power=0.9))
    put(base, face_rim, (164, 104, 22), 170)
    shine = ell(x - rx * 0.55, y - ry * 0.62, x - rx * 0.05, y - ry * 0.28)
    put(base, shine if clip is None else inter(shine, clip), (255, 255, 236), 150)


# rolled scroll (back right): parchment roll with its rolled-up end and a red ribbon
sp0, sp1 = (BX + 14, 174), (BX + 40, 132)
slen = math.hypot(sp1[0] - sp0[0], sp1[1] - sp0[1])
sdir = ((sp1[0] - sp0[0]) / slen, (sp1[1] - sp0[1]) / slen)
scroll = inter(rot_rect(sp0, sp1, 8), CLIP)
cap = circle(8.6, sp1[0], sp1[1])
drop_shadow(img, union(scroll, cap), dy=2, size=2.5, opacity=170)
put(img, grow(union(scroll, cap), 1.6), (58, 38, 16))
put(img, scroll, vgrad([(0, (255, 248, 222)), (1, (204, 166, 104))], P(122), P(176)))
put(img, inter(rot_rect((sp0[0] + 5, sp0[1]), (sp1[0] + 5, sp1[1]), 1.4), scroll), (255, 255, 240), 120)
put(img, cap, radial((sp1[0] - 2, sp1[1] - 2), 11, (250, 236, 198), (196, 158, 96)))
for rr, col in [(6.2, (150, 108, 52)), (3.6, (150, 108, 52))]:
    put(img, minus(circle(rr, sp1[0], sp1[1]), circle(rr - 1.1, sp1[0], sp1[1])), col, 220)
put(img, circle(1.4, sp1[0], sp1[1]), (130, 90, 40))
mid = ((sp0[0] + sp1[0]) / 2 - sdir[0] * 2, (sp0[1] + sp1[1]) / 2 - sdir[1] * 2)
ribbon = inter(rot_rect((mid[0] - sdir[0] * 3, mid[1] - sdir[1] * 3), (mid[0] + sdir[0] * 3, mid[1] + sdir[1] * 3), 9.8), CLIP)
put(img, grow(ribbon, 0.8), (60, 8, 8))
put(img, ribbon, vgrad([(0, (232, 70, 60)), (1, (128, 18, 22))], P(140), P(166)))

# red potion (back left)
PX = BX - 28
flask = inter(union(circle(12.5, PX, 158), rrect(PX - 4.2, 134, PX + 4.2, 148, 2)), CLIP)
lip = rrect(PX - 7, 130.5, PX + 7, 136, 2.2)
cork = rrect(PX - 3.8, 123, PX + 3.8, 132, 1.8)
whole = union(flask, lip, cork)
drop_shadow(img, whole, dy=2, size=2.5, opacity=170)
put(img, grow(whole, 1.7), (30, 12, 10))
put(img, flask, vgrad([(0, (210, 236, 246)), (1, (120, 160, 180))], P(134), P(171)))
liquid = inter(circle(10.3, PX, 159), CLIP)
put(img, liquid, radial((PX - 3.5, 154), 15, (255, 150, 128), (122, 6, 22), power=0.9))
img = glow(img, blur(liquid, 3.2), (255, 70, 60), 0.32)
put(img, cork, vgrad([(0, (200, 146, 92)), (1, (112, 68, 32))], P(123), P(132)))
put(img, lip, vgrad(GOLD_EDGE, P(130.5), P(136)))
put(img, inter(ell(PX - 8.5, 150, PX - 3.5, 158), CLIP), (255, 255, 255), 160)

# gold coins in the mouth (between the potion and the scroll)
for (x, y, rx, ry) in [(BX + 3, 146, 9.5, 9), (BX - 10, 151, 10.5, 10.5), (BX + 14, 156, 9, 9), (BX - 1, 160, 10.5, 10)]:
    coin(img, x, y, rx, ry, CLIP)

# side pouches
pouches = union(rrect(BX - 94, 218, BX - 66, 286, 11), rrect(BX + 66, 218, BX + 94, 286, 11))
pouch_flaps = union(rrect(BX - 97, 211, BX - 63, 238, 11), rrect(BX + 63, 211, BX + 97, 238, 11))
drop_shadow(img, union(pouches, pouch_flaps), dy=4, size=5, opacity=220)
put(img, grow(pouches, 2.8), (30, 15, 5))
put(img, grow(pouches, 1.5), vgrad(GOLD_EDGE, P(218), P(286)))
put(img, pouches, vgrad([(0, (150, 84, 32)), (1, (66, 30, 10))], P(218), P(286)))

# main body: the front half of the mouth rim flowing into a plump sack
body = union(
    rrect(BX - 70, 180, BX + 70, 292, 26),
    ell(BX - 76, 200, BX + 76, 297),
    inter(mouth_out, LOWER),
    poly([(BX - 62, MOUTH_Y), (BX + 62, MOUTH_Y), (BX + 72, 214), (BX - 72, 214)]),
)
body = minus(body, inter(mouth_in, LOWER))
drop_shadow(img, body, dy=6, size=7, opacity=235)
put(img, grow(body, 3.2), (30, 15, 5))
put(img, grow(body, 1.8), vgrad(GOLD_EDGE, P(MOUTH_Y), P(298)))
put(img, body, vgrad([(0, (186, 110, 46)), (0.45, (132, 68, 24)), (1, (66, 30, 10))], P(MOUTH_Y), P(298)))
put(img, body, radial((BX - 24, 198), 88, (226, 152, 76), (66, 30, 10), power=1.15), 120)

# front lip of the mouth, lighter, with gold stitching
lip_front = inter(minus(mouth_out, mouth_in), LOWER)
put(img, lip_front, vgrad([(0, (222, 150, 74)), (1, (150, 84, 32))], P(MOUTH_Y), P(MOUTH_Y + 15)))
stitch = blank()
st = ImageDraw.Draw(stitch)
for i in range(1, 15):
    a = math.pi * i / 15
    x, y = BX + 57.5 * math.cos(a), MOUTH_Y + 12.5 * math.sin(a)
    st.ellipse((P(x - 1.2), P(y - 0.95), P(x + 1.2), P(y + 0.95)), fill=255)
put(img, stitch, (255, 226, 140), 200)

# two straps down the front with gold buckles
straps = blank()
sd = ImageDraw.Draw(straps)
for sx in (BX - 36, BX + 36):
    sd.rounded_rectangle((P(sx - 6), P(182), P(sx + 6), P(298)), radius=P(3), fill=255)
straps = inter(straps, body)
put(img, grow(straps, 1.4), (34, 15, 5), 220)
put(img, straps, vgrad([(0, (118, 62, 22)), (1, (52, 22, 8))], P(182), P(298)))
for sx in (BX - 36, BX + 36):
    bk = minus(rrect(sx - 8.5, 262, sx + 8.5, 275, 3), rrect(sx - 4.2, 265.6, sx + 4.2, 271.4, 1))
    drop_shadow(img, bk, dy=1.6, size=1.6, opacity=180)
    put(img, grow(bk, 1.2), (36, 18, 6))
    put(img, bk, vgrad(GOLD_EDGE, P(262), P(275)))

# front pocket flap
flap = rrect(BX - 50, 196, BX + 50, 244, 17)
drop_shadow(img, flap, dy=4, size=4, opacity=210)
put(img, grow(flap, 2.4), (34, 17, 6))
put(img, grow(flap, 1.4), vgrad(GOLD_EDGE, P(194), P(246)))
put(img, flap, vgrad([(0, (214, 134, 58)), (0.55, (154, 82, 30)), (1, (96, 46, 16))], P(194), P(246)))
fstitch = blank()
fs = ImageDraw.Draw(fstitch)
for x in range(BX - 40, BX + 41, 8):
    fs.rounded_rectangle((P(x - 1.8), P(236.4), P(x + 1.8), P(238.6)), radius=P(1), fill=255)
for x in range(BX - 36, BX + 37, 8):
    fs.rounded_rectangle((P(x - 1.8), P(201), P(x + 1.8), P(203.2)), radius=P(1), fill=255)
put(img, fstitch, (255, 224, 130), 170)

# pouch flaps with gold studs (drawn over the body edge)
put(img, grow(pouch_flaps, 2.4), (30, 15, 5))
put(img, grow(pouch_flaps, 1.3), vgrad(GOLD_EDGE, P(211), P(238)))
put(img, pouch_flaps, vgrad([(0, (204, 128, 56)), (1, (110, 56, 20))], P(211), P(238)))
for sx in (BX - 80, BX + 80):
    stud = circle(3.2, sx, 229)
    put(img, grow(stud, 1.0), (40, 20, 6))
    put(img, stud, radial((sx - 1, 228), 5, (255, 244, 190), (170, 110, 26)))

# gold clasp with the Forever sapphire
clasp = rrect(BX - 14, 230, BX + 14, 260, 6)
drop_shadow(img, clasp, dy=3, size=3, opacity=220)
put(img, grow(clasp, 1.9), (38, 20, 6))
put(img, clasp, vgrad([(0, (255, 246, 194)), (0.5, (242, 192, 74)), (1, (146, 92, 22))], P(230), P(260)))
gem = poly([(BX, 236.5), (BX + 8.5, 245), (BX, 253.5), (BX - 8.5, 245)])
put(img, grow(gem, 1.3), (20, 40, 82))
put(img, gem, radial((BX - 2, 242), 10, (226, 252, 255), (36, 122, 245), power=0.9))
img = glow(img, blur(gem, 3.4), (110, 225, 255), 1.1)

# coins spilling over the front lip
coin(img, BX + 42, 176, 9.5, 5.6)
coin(img, BX + 56, 187, 6.5, 8.6)

# sparkles
spark = blank()
sp = ImageDraw.Draw(spark)
for (x, y, r) in [(BX - 56, 128, 1.7), (BX + 62, 124, 1.5), (BX + 25, 137, 1.2), (BX - 86, 196, 1.3),
                  (BX + 88, 202, 1.4), (BX - 2, 134, 1.1), (BX + 5, 244, 0.9)]:
    sp.ellipse((P(x - r), P(y - r), P(x + r), P(y + r)), fill=255)
img = glow(img, blur(spark, 1.6), (200, 236, 255), 1.5)
img = glow(img, spark, (255, 255, 255), 1.0)

emblem = img.copy()


# ---------------- Forever typography ----------------
TITLE_FONT = "FELIXTI.TTF"
WEIGHT = 1.2
SPACING = 3


def title(base, word, baseline, big, small, max_width=372):
    stroke = round(P(WEIGHT))
    while True:
        fb, fs = font(TITLE_FONT, big), font(TITLE_FONT, small)
        width = fb.getlength(word[0]) + fs.getlength(word[1:]) + P(SPACING) * (len(word) - 1) + 2 * stroke
        if width <= P(max_width):
            break
        big, small = big * 0.97, small * 0.97
    m = blank()
    d = ImageDraw.Draw(m)
    x = (W - width) / 2 + stroke
    for i, ch in enumerate(word):
        f = fb if i == 0 else fs
        d.text((x, P(baseline)), ch, font=f, fill=255, anchor="ls", stroke_width=stroke, stroke_fill=255)
        x += f.getlength(ch) + P(SPACING)
    cap_top = P(baseline) + fb.getbbox(word[0], anchor="ls")[1]
    outer = grow(m, 5)
    drop_shadow(base, outer, dy=4, size=4, opacity=230)
    put(base, outer, (26, 14, 4))
    put(base, grow(m, 2.2), vgrad([(0, (255, 226, 140)), (1, (120, 74, 18))], cap_top, P(baseline)))
    fill = vgrad(
        [(0, (255, 252, 226)), (0.42, (250, 214, 110)), (0.55, (214, 156, 52)), (1, (150, 90, 22))],
        cap_top,
        P(baseline),
    )
    put(base, m, fill)
    shine = ImageChops.subtract(m, ImageChops.offset(m, 0, round(P(1.6))))
    put(base, shine, (255, 255, 240), 150)


title(img, "BAG", 112, 64, 56)
title(img, "FOREVER", 362, 62, 54)

os.makedirs(MEDIA, exist_ok=True)
img.resize((800, 800), Image.LANCZOS).save(os.path.join(MEDIA, "BagForever_logo.png"), optimize=True)
img.resize((400, 400), Image.LANCZOS).save(os.path.join(MEDIA, "BagForever_logo-400.png"), optimize=True)


def write_tga(path, image):
    rgba = image.convert("RGBA")
    w, h = rgba.size
    header = bytearray(18)
    header[2] = 2
    header[12:14] = w.to_bytes(2, "little")
    header[14:16] = h.to_bytes(2, "little")
    header[16] = 32
    header[17] = 0x28
    r, g, b, a = rgba.split()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(bytes(header) + Image.merge("RGBA", (b, g, r, a)).tobytes())


half = R + 16
box = tuple(round(P(v)) for v in (CX - half, CY - half - 4, CX + half, CY + half - 4))
icon = emblem.crop(box).resize((128, 128), Image.LANCZOS)
write_tga(os.path.join(ROOT, "BagForever", "Media", "Logo.tga"), icon)
icon.resize((256, 256), Image.NEAREST).save(os.path.join(MEDIA, "icon_preview.png"))


# ---------------- 64x64 Sort (Broom) button icon ----------------
def make_sort_icon():
    size = 256
    im = Image.new("RGBA", (size, size), (22, 18, 14, 255))
    # Subtle warm dark radial backdrop matching WoW ability icons
    bg_px = im.load()
    for y in range(size):
        for x in range(size):
            d = min(1.0, math.hypot(x - 128, y - 118) / 145.0)
            r = round(58 * (1 - d) + 16 * d)
            g = round(44 * (1 - d) + 13 * d)
            b = round(28 * (1 - d) + 10 * d)
            bg_px[x, y] = (r, g, b, 255)

    draw = ImageDraw.Draw(im)
    # Wooden broom handle (diagonal top-right to center)
    draw.line([(212, 42), (108, 146)], fill=(45, 24, 10, 255), width=26)
    draw.line([(212, 42), (108, 146)], fill=(168, 112, 54, 255), width=18)
    draw.line([(210, 40), (112, 138)], fill=(230, 178, 106, 255), width=6)

    # Sweeping golden straw bristles (bottom-left fan)
    bristles = [(126, 126), (148, 148), (114, 212), (74, 224), (36, 206), (48, 166)]
    draw.polygon(bristles, fill=(198, 144, 42, 255), outline=(48, 28, 10, 255))
    inner = [(122, 134), (138, 150), (108, 202), (76, 212), (48, 196), (60, 168)]
    draw.polygon(inner, fill=(246, 200, 82, 255))
    # Straw detail lines
    for (x1, y1, x2, y2) in [(116, 144, 62, 198), (124, 152, 84, 214), (108, 140, 50, 180), (132, 158, 104, 208)]:
        draw.line([(x1, y1), (x2, y2)], fill=(138, 88, 22, 255), width=4)

    # Crimson & gold binding collar
    collar = [(104, 122), (146, 164), (130, 180), (88, 138)]
    draw.polygon(collar, fill=(158, 28, 28, 255), outline=(250, 214, 102, 255))

    # Arcane sparkle stars (signals clean/instant sort!)
    for (sx, sy, sr) in [(66, 78, 14), (186, 172, 11), (106, 56, 8)]:
        draw.polygon([(sx, sy - sr), (sx + sr // 4, sy), (sx, sy + sr), (sx - sr // 4, sy)], fill=(255, 245, 190, 255))
        draw.polygon([(sx - sr, sy), (sx, sy - sr // 4), (sx + sr, sy), (sx, sy + sr // 4)], fill=(255, 245, 190, 255))

    return im.resize((64, 64), Image.LANCZOS)


# ---------------- 64x64 Reserved slots (padlock) icons ----------------
def draw_padlock(im, cx, top, scale, outline, opened=False):
    """Golden padlock. `top` is the top of the shackle, `outline` the dark rim in pixels. Opened: the shackle is
    swung out to the left, with only its right leg still in the body."""
    draw = ImageDraw.Draw(im)
    dark = (30, 16, 4, 255)
    w, h = 132 * scale, 104 * scale          # body
    sw, sh, st = 88 * scale, 84 * scale, 22 * scale  # shackle width, height, thickness
    sx = cx  # middle of the shackle
    if opened:
        cx += 34 * scale
        sx = cx - 78 * scale
    bx0, bx1 = cx - w / 2, cx + w / 2
    by0 = top + sh - 6 * scale
    by1 = by0 + h

    def shackle(grow_by, fill, thick):
        x0, x1 = sx - sw / 2 - grow_by, sx + sw / 2 + grow_by
        y0 = top - grow_by
        r = (x1 - x0) / 2
        draw.arc([x0, y0, x1, y0 + 2 * r], 180, 360, fill=fill, width=round(thick))
        for x in (x0, x1 - thick):
            free = opened and x == x0  # this leg hangs in the air
            end = by0 - 14 * scale + grow_by if free else by0 + 8 * scale
            draw.rectangle([x, y0 + r - 1, x + thick, end], fill=fill)

    shackle(outline, dark, st + 2 * outline)
    shackle(0, (206, 204, 198, 255), st)
    shackle(-st * 0.18, (246, 244, 238, 255), st * 0.34)

    radius = 18 * scale
    draw.rounded_rectangle([bx0 - outline, by0 - outline, bx1 + outline, by1 + outline], radius + outline, fill=dark)
    draw.rounded_rectangle([bx0, by0, bx1, by1], radius, fill=(176, 116, 24, 255))
    draw.rounded_rectangle([bx0 + 7 * scale, by0 + 6 * scale, bx1 - 7 * scale, by1 - 16 * scale], radius * 0.8,
                           fill=(240, 186, 62, 255))
    draw.rounded_rectangle([bx0 + 14 * scale, by0 + 11 * scale, bx1 - 14 * scale, by0 + 26 * scale], 7 * scale,
                           fill=(255, 228, 140, 255))
    # Keyhole
    ky = by0 + h * 0.46
    kr = 14 * scale
    draw.ellipse([cx - kr, ky - kr, cx + kr, ky + kr], fill=dark)
    draw.polygon([(cx - 7 * scale, ky), (cx + 7 * scale, ky), (cx + 11 * scale, ky + 34 * scale),
                  (cx - 11 * scale, ky + 34 * scale)], fill=dark)


def make_reserve_icon(opened=False):
    """Closed padlock on green: protection on. Open padlock on red: off."""
    size = 256
    a, b = ((34, 72, 36), (10, 18, 12)) if not opened else ((104, 30, 24), (30, 10, 8))
    im = Image.new("RGBA", (size, size))
    px = im.load()
    for y in range(size):
        for x in range(size):
            d = min(1.0, math.hypot(x - 128, y - 118) / 150.0)
            px[x, y] = tuple(round(i * (1 - d) + j * d) for i, j in zip(a, b)) + (255,)
    draw_padlock(im, 128, 38, 1.04, 8, opened)
    return im.resize((64, 64), Image.LANCZOS)


def make_lock_badge(opened=False):
    im = Image.new("RGBA", (256, 256), (30, 16, 4, 0))
    draw_padlock(im, 128, 26, 1.12, 16, opened)
    return im.resize((64, 64), Image.LANCZOS)


write_tga(os.path.join(ROOT, "BagForever", "Media", "Sort.tga"), make_sort_icon())
write_tga(os.path.join(ROOT, "BagForever", "Media", "Reserve.tga"), make_reserve_icon())
write_tga(os.path.join(ROOT, "BagForever", "Media", "ReserveOff.tga"), make_reserve_icon(True))
write_tga(os.path.join(ROOT, "BagForever", "Media", "Lock.tga"), make_lock_badge())
write_tga(os.path.join(ROOT, "BagForever", "Media", "LockOpen.tga"), make_lock_badge(True))
print("Generated BagForever logos, Logo.tga, Sort.tga, and the padlocks Reserve, ReserveOff, Lock, LockOpen")
