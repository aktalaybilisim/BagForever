"""The game's own icons and interface art for the picture cards, read (never written) out of the installed game (CASC).

    game_art.save({"fortitude": 10938}, {"ankh": 17030}, {"ui_slot": "ui-hud-actionbar-iconframe-bags-c60-2x"})
        spell IDs, item IDs -> src/fortitude.png, src/ankh.png (54 px); atlas names -> src/ui_slot.png
        and the class icons of the character creation screen -> src/Priest.png ... (128 px)
    python tools/gallery/game_art.py party.*c60    the atlases whose name matches: Forever's own art ends in -c60 (-2x: double)

The icon of a spell or an item comes from the game's own tables (SpellMisc, Item), so it is the one players know. Nothing
is downloaded, the game may be running. The art is Blizzard's: for pictures of the addon, not a part of the addon. The
game's fonts are only lent to a picture while it is drawn (src/_*.ttf, git-ignored): never publish the files.
"""
import glob
import io
import os
import re
import struct
import sys
import zlib

from PIL import Image

SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "src")

DATA = "D:/World of Warcraft/Data"

def build(product):
    lines = open("D:/World of Warcraft/.build.info", encoding="utf-8").read().splitlines()
    head = [h.split("!")[0] for h in lines[0].split("|")]
    for l in lines[1:]:
        row = dict(zip(head, l.split("|")))
        if row["Product"] == product:
            k = row["Build Key"]
            cfg = open("%s/config/%s/%s/%s" % (DATA, k[:2], k[2:4], k), encoding="utf-8").read()
            return dict(x.split(" = ", 1) for x in cfg.splitlines() if " = " in x)
    raise SystemExit("no such product: " + product)

def indices():
    newest = {}
    for p in glob.glob(DATA + "/data/*.idx"):
        n = os.path.basename(p)
        newest[n[:2]] = max(newest.get(n[:2], ""), n)
    out = {}
    for n in newest.values():
        b = open(DATA + "/data/" + n, "rb").read()
        hlen = struct.unpack_from("<I", b, 0)[0]
        at = (8 + hlen + 15) & ~15
        size = struct.unpack_from("<I", b, at)[0]
        at += 8
        for i in range(at, at + size - 17, 18):
            key = b[i:i + 9]
            if key not in out:
                v = int.from_bytes(b[i + 9:i + 14], "big")
                out[key] = (v >> 30, v & 0x3FFFFFFF, struct.unpack_from("<I", b, i + 14)[0])
    return out

IDX = None
def raw(ekey):
    a, off, size = IDX[ekey[:9]]
    with open("%s/data/data.%03d" % (DATA, a), "rb") as f:
        f.seek(off)
        return f.read(size)[30:]

def blte(d):
    assert d[:4] == b"BLTE", d[:8]
    hs = struct.unpack_from(">I", d, 4)[0]
    if not hs:
        parts = [(d[8:], 0)]
    else:
        n, at, parts = int.from_bytes(d[9:12], "big"), hs, []
        for i in range(n):
            c = struct.unpack_from(">I", d, 12 + i * 24)[0]
            parts.append((d[at:at + c], struct.unpack_from('>I', d, 16 + i * 24)[0])); at += c
    out = []
    for p, size in parts:
        m = p[:1]
        if m == b"N": out.append(p[1:])
        elif m == b"Z": out.append(zlib.decompress(p[1:]))
        elif m == b"E": out.append(bytes(size))  # not ours to open: left empty
        else: raise ValueError("block " + repr(m))
    return b"".join(out)

def encoding(b):
    assert b[:2] == b"EN"
    ck, ek, cps, eps, cn, en = b[3], b[4], *struct.unpack_from(">HH", b, 5), *struct.unpack_from(">II", b, 9)
    es = struct.unpack_from(">I", b, 18)[0]
    at = 22 + es + cn * 32
    out = {}
    for p in range(cn):
        i, end = at + p * cps * 1024, at + (p + 1) * cps * 1024
        while i + 6 + ck + ek <= end and b[i]:
            n = b[i]
            out[b[i + 6:i + 6 + ck]] = b[i + 6 + ck:i + 6 + ck + ek]
            i += 6 + ck + n * ek
    return out

def lookup(name):
    s = name.upper().replace("/", "\\").encode()
    M = 0xFFFFFFFF
    rot = lambda x, k: ((x << k) | (x >> (32 - k))) & M
    a = b = c = (0xDEADBEEF + len(s)) & M
    s += b"\0" * (-len(s) % 12)
    w = struct.unpack("<%dI" % (len(s) // 4), s)
    for i in range(0, len(w) - 3, 3):
        a, b, c = (a + w[i]) & M, (b + w[i + 1]) & M, (c + w[i + 2]) & M
        a = (a - c) & M; a ^= rot(c, 4); c = (c + b) & M
        b = (b - a) & M; b ^= rot(a, 6); a = (a + c) & M
        c = (c - b) & M; c ^= rot(b, 8); b = (b + a) & M
        a = (a - c) & M; a ^= rot(c, 16); c = (c + b) & M
        b = (b - a) & M; b ^= rot(a, 19); a = (a + c) & M
        c = (c - b) & M; c ^= rot(b, 4); b = (b + a) & M
    a, b, c = (a + w[-3]) & M, (b + w[-2]) & M, (c + w[-1]) & M
    c ^= b; c = (c - rot(b, 14)) & M
    a ^= c; a = (a - rot(c, 11)) & M
    b ^= a; b = (b - rot(a, 25)) & M
    c ^= b; c = (c - rot(b, 16)) & M
    a ^= c; a = (a - rot(c, 4)) & M
    b ^= a; b = (b - rot(a, 14)) & M
    c ^= b; c = (c - rot(b, 24)) & M
    return struct.pack("<II", b, c), struct.pack("<II", c, b)

def root(b):
    assert b[:4] == b"TSFM", b[:4]
    hs, ver = struct.unpack_from("<II", b, 4)
    if hs == 0x18 or hs < 100: at = hs
    else: hs, ver, at = 12, 0, 12
    ids, names = {}, {}
    while at < len(b):
        if ver >= 2:
            n, loc, f1, f2 = struct.unpack_from("<IIII", b, at); f3 = b[at + 16]; at += 17
            flags = f1 | f2 | (f3 << 17)
        else:
            n, flags, loc = struct.unpack_from("<III", b, at); at += 12
        d = struct.unpack_from("<%di" % n, b, at); at += 4 * n
        ck = at; at += 16 * n
        nh = None
        if not flags & 0x10000000: nh = at; at += 8 * n
        fid = -1
        for i in range(n):
            fid += d[i] + 1
            if not loc & 0x2 and loc != 0xFFFFFFFF: continue      # enUS
            ids.setdefault(fid, b[ck + 16 * i:ck + 16 * i + 16])
            if nh: names[b[nh + 8 * i:nh + 8 * i + 8]] = fid
    return ids, names

class Casc:
    def __init__(self, product):
        global IDX
        IDX = IDX or indices()
        cfg = build(product)
        self.enc = encoding(blte(raw(bytes.fromhex(cfg["encoding"].split()[1]))))
        self.ids, self.names = root(blte(raw(self.enc[bytes.fromhex(cfg["root"])])))
    def find(self, name):
        for h in lookup(name):
            if h in self.names: return self.names[h]
    def get(self, what):
        fid = what if isinstance(what, int) else self.find(what)
        return blte(raw(self.enc[self.ids[fid]]))


def table(b):
    """WDC5 -> rows {id: [values of each field]}, relation as the last value"""
    assert b[:4] == b"WDC5"
    o = 4 + 4 + 128
    rc, fc, rs, sts, th, lh, mn, mx, loc = struct.unpack_from("<9I", b, o); o += 36
    flags, idx = struct.unpack_from("<HH", b, o); o += 4
    tfc, bdo, lcc, fsi, cds, pds, sc = struct.unpack_from("<7I", b, o); o += 28
    secs = [struct.unpack_from("<Q8I", b, o + 40 * i) for i in range(sc)]; o += 40 * sc
    o += 4 * fc
    info = [struct.unpack_from("<HHIIIII", b, o + 24 * i) for i in range(tfc)]; o += fsi
    pal, o = b[o:o + pds], o + pds
    com = b[o:o + cds]
    pat = cat = 0; off = []
    for f in info:
        off.append((pat, cat))
        if f[3] in (3, 4): pat += f[2]
        if f[3] == 2: cat += f[2]
    commons = [dict(struct.iter_unpack("<II", com[off[i][1]:off[i][1] + f[2]])) if f[3] == 2 else None for i, f in enumerate(info)]
    rows = {}
    for tact, fo, n, st, ore, ils, rds, omc, ctc in secs:
        if tact: continue
        if flags & 1: raise ValueError("sparse")
        at = fo + n * rs + st
        ids = struct.unpack_from("<%dI" % (ils // 4), b, at); at += ils
        copies = list(struct.iter_unpack("<II", b[at:at + 8 * ctc])); at += 8 * ctc + 6 * omc
        rel = {}
        if rds:
            k = struct.unpack_from("<I", b, at)[0]
            for i in range(k):
                fid, ri = struct.unpack_from("<II", b, at + 12 + 8 * i); rel[ri] = fid
        for r in range(n):
            big = int.from_bytes(b[fo + r * rs:fo + (r + 1) * rs], "little")
            v = []
            for i, (bo, bs, ads, typ, a, c, d) in enumerate(info):
                x = big >> bo & ((1 << bs) - 1)
                if typ == 3: x = struct.unpack_from("<I", pal, off[i][0] + 4 * x)[0]
                elif typ == 4: x = struct.unpack_from("<I", pal, off[i][0] + 4 * x * d)[0]
                v.append((x, typ, a, i))
            key = ids[r] if ids else v[idx][0]
            rows[key] = [commons[i].get(key, a) if typ == 2 else x for x, typ, a, i in v] + [rel.get(r)]
        for new, old in copies:
            if old in rows: rows[new] = rows[old]
    return rows

CLASS = ("Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid")
FONTS = dict(_number="Fonts\\ARIALN.TTF", _name="Fonts\\FRIZQT__.TTF")  # the game's numbers and key names; its names


def atlases(c):
    """{atlas name in lower case: (file, left, top, right, bottom)}"""
    sheet = {k: r[1] for k, r in table(c.get(897470)).items()}  # UiTextureAtlas
    b = c.get(897532)  # UiTextureAtlasMember: its names stand behind the records, counted from the record's start
    n, _, size = struct.unpack_from("<3I", b, 136)
    at = struct.unpack_from("<QI", b, 204)[1]
    out = {}
    for p in range(at, at + n * size, size):
        name, _, s, _, _, left, right, top, bottom = struct.unpack_from("<IIHHHHHHH", b, p)
        text = b[p + name:b.index(b"\0", p + name)].decode("latin1").lower()
        out.setdefault(text, (sheet.get(s), left, top, right, bottom))
    return out


def picture(b):
    if b[:4] == b"BLP2" and b[8] == 3:  # not compressed: Pillow does not know it
        w, h = struct.unpack_from("<II", b, 12)
        at = struct.unpack_from("<I", b, 20)[0]
        return Image.frombytes("RGBA", (w, h), b[at:at + w * h * 4], "raw", "BGRA")
    return Image.open(io.BytesIO(b)).convert("RGBA")


def save(spells, items, art, product="wowf"):
    """Writes what src/ does not have yet."""
    path = lambda n, end=".png": os.path.join(SRC, n + end)
    new = lambda names: [n for n in names if not os.path.exists(path(n))]
    spell, item, fonts = new(spells), new(items), [n for n in FONTS if not os.path.exists(path(n, ".ttf"))]
    art = dict(art, **{n: "classicon-" + n.lower() for n in CLASS})
    parts = new(art)
    if not (spell or item or parts or fonts):
        return
    os.makedirs(SRC, exist_ok=True)
    c = Casc(product)
    files = {}
    if spell:
        of = {}
        for r in table(c.get(1003144)).values():  # SpellMisc: the icon is field 10, the spell the relation
            of.setdefault(r[-1], r[10])
        files.update((n, of[spells[n]]) for n in spell)
    if item:
        of = table(c.get(841626))  # Item: the icon is field 7
        files.update((n, of[items[n]][7]) for n in item)
    for n, f in files.items():
        picture(c.get(f)).convert("RGB").crop((5, 5, 59, 59)).save(path(n))  # without the old frame around it
    if parts:
        of = atlases(c)
        for n in parts:
            f, *box = of[art[n]]
            picture(c.get(f)).crop(box).save(path(n))
    for n in fonts:
        with open(path(n, ".ttf"), "wb") as f:
            f.write(c.get(FONTS[n]))


if __name__ == "__main__":
    for k, v in sorted(atlases(Casc("wowf")).items()):
        if all(re.search(p, k) for p in sys.argv[1:]):
            print("%-70s %d x %d" % (k, v[3] - v[1], v[4] - v[2]))
