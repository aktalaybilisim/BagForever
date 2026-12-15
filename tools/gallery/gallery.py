"""The picture cards of an addon's store page: 1920x1080, drawn as HTML, photographed with headless Edge.

Copy this folder to <Repo>/tools/gallery. cards.py holds the addon's own cards and calls render(); this file holds the
look they all share (do not restyle it per addon). See store-page.md in the wow-addon skill.

    python tools/gallery/cards.py            all cards -> media/gallery/*.jpg, and a contact sheet to look at
    python tools/gallery/cards.py 02 05      only those

Needs Pillow, Microsoft Edge and a connection (the two fonts come from Google Fonts; offline the cards fall back to a
plain serif: look at the sheet).
"""
import io
import os
import subprocess
import sys
import tempfile

from PIL import Image, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SRC = os.path.join(HERE, "src")  # the crops the cards use: kept in the repo, so a card can be made again
OUT = os.path.join(ROOT, "media", "gallery")
SHOTS = r"D:\World of Warcraft\_forever_\Screenshots\WoWScrnShot_%s.jpg"
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"

CSS = """
@import url('https://fonts.googleapis.com/css2?family=Archivo+Narrow:wght@600;700&family=Marcellus&display=swap');
*{box-sizing:border-box;margin:0}
body{width:1920px;height:1080px;overflow:hidden;background:#120d09;font-family:Marcellus,serif;color:#f1e6d0;position:relative}
.bg{position:absolute;inset:0;background-size:cover;background-position:center}
.sh{position:absolute;inset:0}
.in{position:absolute;inset:0;padding:84px 96px}
h1{font-weight:400;font-size:88px;line-height:1.04;color:#ffd24a;text-shadow:0 3px 0 #2a1503,0 6px 26px #000c;letter-spacing:-.5px;text-wrap:balance}
.s{font-size:36px;line-height:1.38;margin-top:24px;color:#f4ead7;text-shadow:0 2px 6px #000;text-wrap:pretty}
.h2{font-size:42px;line-height:1.15;color:#ffd24a;text-shadow:0 2px 5px #000}
.lab{font-size:30px;line-height:1.3;text-shadow:0 2px 5px #000}
.abs{position:absolute}
.row{display:flex;align-items:center}
.dim{color:#cdbd9f}
.bad{color:#ffb3a0}
.shot{display:block;border:3px solid #2a1c0d;outline:2px solid #a07c3a;box-shadow:0 18px 50px #000b}
.plate{background:#140e09e6;border:2px solid #8b6a32;box-shadow:0 14px 40px #000a}
.note{position:absolute;right:40px;bottom:26px;font-size:22px;color:#d9cbb0;text-shadow:0 1px 4px #000}
.logo{mix-blend-mode:screen;mask-image:linear-gradient(90deg,#0000 3%,#000 15%,#000 85%,#0000 97%),linear-gradient(#0000 0%,#000 9%,#000 92%,#0000 99%);mask-composite:intersect}
.b{position:relative;display:inline-block;width:var(--z);height:var(--z);border-radius:calc(var(--z)*.1);background-size:cover;background-position:center;
 box-shadow:0 0 0 calc(var(--z)*.03) #0a0705,0 calc(var(--z)*.05) calc(var(--z)*.16) #000b,inset 0 0 calc(var(--z)*.1) #000c;flex:none}
.b i,.b u,.b s{position:absolute;font:700 calc(var(--z)*.27)/1 'Archivo Narrow',sans-serif;color:#fff;text-decoration:none;text-shadow:0 0 4px #000,2px 2px 0 #000,-1px -1px 0 #000}
.b i{right:7%;top:5%}
.b u{right:7%;bottom:5%}
.b s{inset:0;display:grid;place-items:center;font-size:calc(var(--z)*.36);color:#ffd98a}
.off{filter:saturate(.35) brightness(.6)}
"""

# Shades over the background picture: the text side must be dark enough to read at a third of the size.
LEFT = "linear-gradient(90deg,#0d0805f5 0%,#0d0805e0 34%,#0d080588 56%,#0d080500 80%)"  # text left, picture right
HERO = "linear-gradient(90deg,#0a090df8 0%,#0a090df2 36%,#0a090d90 58%,#0a090d10 82%)"
TOP = "linear-gradient(180deg,#0d0805f0 0%,#0d0805c8 30%,#0d080566 60%,#0d0805a0 100%)"  # title on top, scene below
ALL = "linear-gradient(180deg,#0d0805f2 0%,#0d0805d8 34%,#0d080599 62%,#0d0805b8 100%)"
DARK = "linear-gradient(180deg,#0d0805ee,#0d0805c8)"  # tables and grids

NOTE = "<div class=note>Drawn illustration</div>"  # on every card whose main picture is not a screenshot


def crop(stamp, box, name, size=None, sharpen=False):
    """Part of a game screenshot (its stamp, "121526_121835") -> src/<name>.png. Kept when the screenshot is gone."""
    to = os.path.join(SRC, name + ".png")
    path = stamp if os.path.isabs(stamp) else SHOTS % stamp
    if not os.path.exists(path):
        if os.path.exists(to):
            return
        sys.exit("no screenshot for %s: %s" % (name, path))
    im = Image.open(path).convert("RGB")
    if box:
        im = im.crop(box)
    if size:
        im = im.resize(size, Image.LANCZOS)
    if sharpen:
        im = im.filter(ImageFilter.UnsharpMask(2, 60, 2))
    os.makedirs(SRC, exist_ok=True)
    im.save(to)


def scene(stamp, box, name):
    """A background: a clean piece of the world (no window, no name in it), 16:9 -> src/<name>.jpg."""
    to = os.path.join(SRC, name + ".jpg")
    if not os.path.exists(SHOTS % stamp):
        if os.path.exists(to):
            return
        sys.exit("no screenshot for %s: %s" % (name, stamp))
    os.makedirs(SRC, exist_ok=True)
    Image.open(SHOTS % stamp).convert("RGB").crop(box).save(to, quality=90, optimize=True)


def cut(stamp, box, name, keep):
    """Like crop, but only the boxes in keep (in the screenshot's own pixels) stay: the rest is see-through. For a bar
    with its open menu, whose scene has quest texts or names around it."""
    to = os.path.join(SRC, name + ".png")
    if not os.path.exists(SHOTS % stamp):
        return crop(stamp, box, name)  # (the saved one, or the error)
    im = Image.open(SHOTS % stamp).convert("RGB").crop(box).convert("RGBA")
    out = Image.new("RGBA", im.size, (0, 0, 0, 0))
    for x0, y0, x1, y1 in keep:
        b = (x0 - box[0], y0 - box[1], x1 - box[0], y1 - box[1])
        out.paste(im.crop(b), b[:2])
    os.makedirs(SRC, exist_ok=True)
    out.save(to)


def icon(name, z, extra="", cls=""):
    """A game button z pixels wide. extra: <i>key</i> top right, <u>count</u> bottom right, <s>time</s> in the middle."""
    return '<span class="b %s" style="--z:%dpx;background-image:url(%s.png)">%s</span>' % (cls, z, name, extra)


def page(bg, shade, body, pos="center"):
    """One card: a scene, a shade over it, then the body (<div class=in><h1>..</h1><p class=s>..</p></div> and more)."""
    return (
        "<!doctype html><meta charset=utf-8><style>%s</style>"
        '<div class=bg style="background-image:url(%s.jpg);background-position:%s"></div>'
        '<div class=sh style="background:%s"></div>%s' % (CSS, bg, pos, shade, body)
    )


def render(cards):
    """cards: {"01_hero": html}. Writes media/gallery/<name>.jpg and a contact sheet, whose path it prints."""
    want = sys.argv[1:] or list(cards)
    names = [n for n in cards if any(n.startswith(w) for w in want)]
    os.makedirs(OUT, exist_ok=True)
    tmp = tempfile.mkdtemp(prefix="gallery-")
    sheet = Image.new("RGB", (1930, (len(names) + 1) // 2 * 550), "#333")
    for i, n in enumerate(names):
        page_file = os.path.join(SRC, "_%s.html" % n)  # beside the crops, so url(x.png) finds them
        png = os.path.join(tmp, n + ".png")
        with io.open(page_file, "w", encoding="utf-8", newline="\n") as f:
            f.write(cards[n])
        try:
            subprocess.run(
                [EDGE, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--user-data-dir=" + os.path.join(tmp, "edge"),
                 "--window-size=1920,1080", "--virtual-time-budget=6000", "--screenshot=" + png,
                 "file:///" + page_file.replace("\\", "/")],
                capture_output=True, timeout=90)
        finally:
            os.remove(page_file)
        if not os.path.exists(png):
            sys.exit("Edge made no picture of " + n)
        im = Image.open(png).convert("RGB")
        if im.size != (1920, 1080):
            sys.exit("%s is %dx%d, not 1920x1080" % ((n,) + im.size))
        jpg = os.path.join(OUT, n + ".jpg")
        im.save(jpg, quality=90, optimize=True, progressive=True)
        sheet.paste(im.resize((960, 540), Image.LANCZOS), ((i % 2) * 970, (i // 2) * 550))
        print("%-20s %d KB" % (n, os.path.getsize(jpg) // 1024))
    path = os.path.join(tmp, "sheet.jpg")
    sheet.save(path, quality=88)
    print("sheet: " + path)
