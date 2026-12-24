"""The picture cards of an addon's store page: 1120x560 like the panels of a trailer, some of them moving. Drawn as HTML,
photographed with headless Edge.

Copy this folder to <Repo>/tools/gallery. cards.py holds the addon's own cards and calls render(); this file holds the
look they all share (do not restyle it per addon). See store-page.md in the wow-addon skill.

    python tools/gallery/cards.py            all cards -> media/gallery, and a contact sheet to look at
    python tools/gallery/cards.py 02 05      only those

A still card is a string (card(...)) and becomes NN_name.jpg, 2240x1120. A moving one is a Film: it becomes NN_name.gif,
1120x560, and NN_name.jpg, one of its frames.

Needs Pillow 10.1 or newer, numpy, Microsoft Edge and a connection (the headlines' font comes from Google Fonts; offline
they fall back to a plain serif: look at the sheet).
"""
import io
import os
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image, ImageFilter

import game_art

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SRC = os.path.join(HERE, "src")  # the crops the cards use: kept in the repo, so a card can be made again
OUT = os.path.join(ROOT, "media", "gallery")
SHOTS = r"D:\World of Warcraft\_forever_\Screenshots\WoWScrnShot_%s.jpg"
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
W, H = 1120, 560

# Every icon and every piece of interface in a card is the game's own (the user's rule): the parts all cards share
EDGES = "ui-frame-diamondmetal-%s-c60-2x"
ART = dict(ui_slot="ui-hud-actionbar-iconframe-bags-c60-2x", ui_bar="ui-hud-cooldownmanager-bar-bg-c60-2x",
           ui_frame="heavybronze-frame-basic-c60-2x", ui_red0="128-redbutton-left-c60", ui_red1="_128-redbutton-center-c60",
           ui_red2="128-redbutton-right-c60", ui_red0_down="128-redbutton-left-pressed-c60",
           ui_red1_down="_128-redbutton-center-pressed-c60", ui_red2_down="128-redbutton-right-pressed-c60", ui_mouse="cursor_point_128")
CARD = {"cornertopleft": (0, 0), "_edgetop": (128, 0), "cornertopright": (256, 0), "!edgeleft": (0, 128), "!edgeright": (256, 128),
        "cornerbottomleft": (0, 256), "_edgebottom": (128, 256), "cornerbottomright": (256, 256)}

CSS = """
@import url('https://fonts.googleapis.com/css2?family=Marcellus&display=swap');
@font-face{font-family:Number;src:url(_number.ttf)}
@font-face{font-family:Name;src:url(_name.ttf)}
*{box-sizing:border-box;margin:0}
body{background:#0b0a0a;width:1120px;overflow:hidden}
.card{position:relative;width:1120px;height:560px;overflow:hidden;background:#0b0a0a;font-family:Number,sans-serif;color:#f3e9d6}
.in{position:absolute;inset:9px;overflow:hidden;background:radial-gradient(ellipse at 50% 40%,#33241a 0%,#1c130d 55%,#0d0907 100%)}
.edge{position:absolute;inset:-2px;border:64px solid #0000;border-image:url(ui_card.png) 128 stretch;pointer-events:none}
.scene{position:absolute;right:0;top:0;bottom:0;width:740px;mask-image:linear-gradient(90deg,#0000 0%,#000 38%)}
.scene>.cover{filter:brightness(var(--light,1))}
.scene.full{width:100%;mask-image:none}
.cover{position:absolute;inset:0;background-size:cover;background-position:center}
.vig{position:absolute;inset:0;box-shadow:inset 0 0 46px 10px #0009}
.text{position:absolute;left:62px;top:0;bottom:0;width:370px;display:flex;flex-direction:column;justify-content:center;z-index:5}
.top .text{left:0;right:0;width:auto;top:44px;bottom:auto;align-items:center;text-align:center}
h1{font:400 60px/1.06 Marcellus,serif;letter-spacing:-.3px;text-wrap:balance;background:linear-gradient(#ffe9b0 8%,#e9b765 52%,#b97a34 96%);-webkit-background-clip:text;color:#0000;filter:drop-shadow(0 3px 3px #000c);padding-bottom:4px}
.top h1{font-size:52px}
.rule{height:2px;width:100%;margin:14px 0 16px;background:linear-gradient(90deg,#c98b45,#c98b4500)}
.top .rule{width:520px;margin:8px 0 12px;background:linear-gradient(90deg,#c98b4500,#c98b45,#c98b4500)}
.line{font-size:29px;line-height:1.24;text-shadow:0 2px 4px #000;text-wrap:pretty}
.small{font-size:23px;line-height:1.28;margin-top:12px;color:#d9b584;text-shadow:0 2px 4px #000;text-wrap:pretty}
.abs{position:absolute}
.row{display:flex;align-items:center}
.lab{font-size:25px;line-height:1.2;text-shadow:0 2px 4px #000}
.gold{color:#f0c479}
.shot{display:block;border:16px solid #0000;border-image:url(ui_frame.png) 40 stretch;filter:drop-shadow(0 8px 14px #000b)}
.plate{position:relative;isolation:isolate}
.plate::after{content:"";position:absolute;inset:0 -8px -10px 0;border:solid #0000;border-width:12px 20px 22px 12px;border-image:url(ui_bar.png) 12 20 22 12 fill stretch;z-index:-1}
.name{font-family:Name,serif}
.note{position:absolute;right:46px;bottom:34px;font-size:17px;color:#d9cbb0;text-shadow:0 1px 3px #000,0 0 6px #000;z-index:6}
.num{position:absolute;white-space:nowrap;line-height:1;color:#fff5c7;-webkit-text-stroke:5px #000;paint-order:stroke fill;text-align:center;text-shadow:0 0 8px #000}
.red{position:relative;display:inline-grid;place-items:center;height:var(--h);padding:0 calc(var(--h)*.5);color:#ffd100;font:calc(var(--h)*.42)/1 Name,serif;text-shadow:1px 2px 0 #000;white-space:nowrap;isolation:isolate}
.red::before{content:"";position:absolute;inset:0;z-index:-1;background:url(ui_red0.png) left/auto 100% no-repeat,url(ui_red2.png) right/auto 100% no-repeat,url(ui_red1.png) center/auto 100% repeat-x;background-clip:border-box}
.red.down::before{background-image:url(ui_red0_down.png),url(ui_red2_down.png),url(ui_red1_down.png)}
.b{position:relative;display:inline-block;width:var(--z);height:var(--z);flex:none;filter:drop-shadow(0 calc(var(--z)*.04) calc(var(--z)*.06) #000b)}
.b::before{content:"";position:absolute;inset:3%;background:var(--i) center/cover;clip-path:polygon(8% 0,92% 0,100% 8%,100% 92%,92% 100%,8% 100%,0 92%,0 8%)}
.b::after{content:"";position:absolute;inset:-3%;background:url(ui_slot.png) center/100% 100%}
.b.bare::before{inset:0;clip-path:none;border:calc(var(--z)*.05) solid #000}
.b.bare::after{display:none}
.b i,.b u,.b s{position:absolute;z-index:1;font:calc(var(--z)*.27)/1 Number,sans-serif;color:#fff;text-decoration:none;text-shadow:0 0 4px #000,2px 2px 0 #000,-1px -1px 0 #000}
.b i{right:9%;top:8%}
.b u{right:9%;bottom:8%}
.b s{inset:0;display:grid;place-items:center;font-size:calc(var(--z)*.36);color:#ffd98a}
.off{filter:saturate(.35) brightness(.6)}
"""

NOTE = "Drawn illustration"  # on every card, still or moving, whose main picture is not a screenshot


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
    return '<span class="b %s" style="--z:%dpx;--i:url(%s.png)">%s</span>' % (cls, z, name, extra)


def card(title, line, small="", art="", scene="", kind="left", note="", light=1.0):
    """One card. kind "left": the words left, the thing right. "top": the words above, the thing below them, full width.
    scene: a picture of src/ (with its ending) that fills the right side, or with "top" the whole card, behind the art.
    light: a dark scene, that much brighter. art: HTML, placed in the card's own pixels (1120x560). note: NOTE when the card is drawn."""
    back = ""
    if scene:
        back = '<div class="scene %s" style="--light:%s"><div class=cover style="background-image:url(%s)"></div></div>' % ("full" if kind == "top" else "", light, scene)
        if kind == "top":
            back += '<div class=cover style="background:linear-gradient(#0d0907f2,#0d0907c8 45%,#0d0907b0)"></div>'
    return ('<div class="card %s"><div class=in>%s<div class=vig></div></div>%s<div class=text><h1>%s</h1><div class=rule></div><div class=line>%s</div>%s</div>'
            '%s<div class=edge></div></div>' % (kind, back, art, title, line, "<div class=small>%s</div>" % small if small else "",
                                                "<div class=note>%s</div>" % note if note else ""))


class Film:
    """A moving card: draw(t) gives the card's HTML t seconds after the start. It plays in a loop, so the last frame should
    lead into the first. poster: the second whose frame becomes the .jpg. A film in which the whole scene moves gets big: give
    it fewer frames and colours."""

    def __init__(self, draw, seconds, poster=0, fps=12, colours=255):
        self.draw, self.seconds, self.poster, self.fps, self.colours = draw, seconds, poster, fps, colours


def part(t, a, b):
    """How far t is on the way from a to b: 0 before it, 1 after it, softly at both ends"""
    u = max(0.0, min(1.0, (t - a) / float(b - a)))
    return u * u * (3 - 2 * u)


def path(t, points):
    """Where something is at t: points are (second, x, y), with a soft stop at each"""
    for (a, x0, y0), (b, x1, y1) in zip(points, points[1:]):
        if t < b:
            u = part(t, a, b)
            return x0 + (x1 - x0) * u, y0 + (y1 - y0) * u
    return points[-1][1:]


def mouse(x, y, z=60):
    """The game's mouse pointer, its finger tip at x, y"""
    return '<img class=abs src=ui_mouse.png style="left:%.1fpx;top:%.1fpx;width:%dpx;height:%dpx">' % (x - z * .03, y, z, z)


def red(text, h=44, down=False, style=""):
    """The game's red button"""
    return '<span class="red%s" style="--h:%dpx;%s">%s</span>' % (" down" if down else "", h, style, text)


def wait(path, seconds=30):
    """Until the file is there and written: Edge may hand the work to another process and return at once."""
    size = -1
    for _ in range(seconds * 5):
        now = os.path.getsize(path) if os.path.exists(path) else -1
        if now > 0 and now == size:
            return
        size = now
        time.sleep(.2)


def photo(html, width, height, scale, tmp, n=0):
    """HTML -> a picture, through a page beside the crops, so url(x.png) finds them. n: photos taken at the same
    time need numbers of their own"""
    page_file, png = os.path.join(SRC, "_page%d_%d.html" % (os.getpid(), n)), os.path.join(tmp, "page%d.png" % n)
    if os.path.exists(png):
        os.remove(png)
    with io.open(page_file, "w", encoding="utf-8", newline="\n") as f:
        f.write("<!doctype html><meta charset=utf-8><style>%s</style>%s" % (CSS, html))
    try:
        subprocess.run(
            [EDGE, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--user-data-dir=" + os.path.join(tmp, "edge%d" % n),
             "--force-device-scale-factor=%d" % scale, "--window-size=%d,%d" % (width, height), "--virtual-time-budget=8000",
             "--screenshot=" + png, "file:///" + page_file.replace("\\", "/")],
            capture_output=True, timeout=180)
        wait(png)
    finally:
        os.remove(page_file)
    if not os.path.exists(png):
        sys.exit("Edge made no picture")
    im = Image.open(png).convert("RGB")
    if im.size != (width * scale, height * scale):
        sys.exit("the picture is %dx%d, not %dx%d" % (im.size + (width * scale, height * scale)))
    return im


STACK = 8  # frames in one photo: starting Edge takes longer than drawing them


def shoot(film, tmp):
    n = round(film.seconds * film.fps)
    parts = [range(a, min(n, a + STACK)) for a in range(0, n, STACK)]

    def one(k):
        im = photo("".join(film.draw(i / film.fps) for i in parts[k]), W, H * len(parts[k]), 1, tmp, k % 4)
        return [im.crop((0, H * i, W, H * i + H)) for i in range(len(parts[k]))]

    out = []
    with ThreadPoolExecutor(4) as pool:  # four at a time, each with a profile of its own
        for a in range(0, len(parts), 4):
            for some in pool.map(one, range(a, min(len(parts), a + 4))):
                out += some
    return out


def palette(frames, colours):
    """The colours of a film. By area alone the scene would take them all, and a small violet bar would come out grey: so a
    colour counts by the fourth root of its area."""
    rgb = np.concatenate([np.asarray(f).reshape(-1, 3) for f in frames]) >> 2
    keys, counts = np.unique(rgb[:, 0].astype(np.int32) << 12 | rgb[:, 1].astype(np.int32) << 6 | rgb[:, 2], return_counts=True)
    keys = np.repeat(keys, np.ceil(counts ** .25).astype(int))
    keys = np.resize(keys, (len(keys) // 512 + 1, 512))
    few = np.stack([keys >> 12 & 63, keys >> 6 & 63, keys & 63], axis=2) * 255 // 63
    return Image.fromarray(few.astype(np.uint8), "RGB").quantize(colours, method=Image.Quantize.MEDIANCUT, kmeans=2, dither=Image.Dither.NONE)


def save_gif(frames, fps, to, colours):
    """One palette for all frames, and only what really changed is written again: a GIF a fifth of the plain size. A pixel
    keeps its old colour until it differs by more than the eye sees, so nothing flickers."""
    pal = palette(frames[::max(1, len(frames) // 12)], colours)
    clear, seen, out = colours, None, []
    for f in frames:
        rgb = np.asarray(f).astype(np.int16)
        same = None if seen is None else np.abs(rgb - seen).max(axis=2) < 7
        still = same is None or same.mean() > .7  # (while the whole scene moves nobody sees the steps, and they pack well)
        q = np.asarray(f.quantize(palette=pal, dither=Image.Dither.FLOYDSTEINBERG if still else Image.Dither.NONE)).copy()
        if seen is None:
            seen = rgb.copy()
        else:
            q[same] = clear
            seen = np.where(same[..., None], seen, rgb)
        im = Image.fromarray(q.astype(np.uint8), "P")
        im.putpalette(pal.getpalette()[:colours * 3] + [0, 0, 0])
        out.append(im)
    # GIF counts in hundredths of a second
    out[0].save(to, save_all=True, append_images=out[1:], duration=round(100 / fps) * 10, loop=0, transparency=clear, disposal=1,
                optimize=False)


def shared():
    """The parts all cards use, out of the installed game -> src/"""
    game_art.save({}, {}, ART)
    to = os.path.join(SRC, "ui_card.png")
    if os.path.exists(to):
        return
    game = game_art.Casc("wowf")
    of, out = game_art.atlases(game), Image.new("RGBA", (384, 384))
    for name, at in CARD.items():
        mark = name[0] if name[0] in "_!" else ""
        f, *box = of[mark + EDGES % name.lstrip("_!")]
        out.paste(game_art.picture(game.get(f)).crop(box), at)
    out.save(to)


def render(cards):
    """cards: {"01_hero": card(...) or Film}. Writes media/gallery/<name>.jpg (and .gif), and a contact sheet, whose path it
    prints; for each film also a strip of its frames."""
    want = sys.argv[1:] or list(cards)
    names = [n for n in cards if any(n.startswith(w) for w in want)]
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(SRC, exist_ok=True)
    shared()
    tmp = tempfile.mkdtemp(prefix="gallery-")
    sheet = Image.new("RGB", (W * 2 + 10, (len(names) + 1) // 2 * (H + 10)), "#333")
    for i, n in enumerate(names):
        c, jpg, gif = cards[n], os.path.join(OUT, n + ".jpg"), os.path.join(OUT, n + ".gif")
        film = isinstance(c, Film)
        im = photo(c.draw(c.poster) if film else c, W, H, 2, tmp)
        im.save(jpg, quality=88, optimize=True, progressive=True)
        sheet.paste(im.resize((W, H), Image.LANCZOS), ((i % 2) * (W + 10), (i // 2) * (H + 10)))
        size = "%d KB" % (os.path.getsize(jpg) // 1024)
        if film:
            frames = shoot(c, tmp)
            save_gif(frames, c.fps, gif, c.colours)
            strip = Image.new("RGB", (4 * 480, 3 * 240))
            for k in range(12):
                strip.paste(frames[k * len(frames) // 12].resize((480, 240), Image.LANCZOS), (k % 4 * 480, k // 4 * 240))
            strip.save(os.path.join(tmp, n + ".jpg"), quality=88)
            size += ", gif %.1f MB, %d frames: %s" % (os.path.getsize(gif) / 1048576, len(frames), os.path.join(tmp, n + ".jpg"))
        print("%-16s %s" % (n, size), flush=True)
    path = os.path.join(tmp, "sheet.jpg")
    sheet.save(path, quality=88)
    print("sheet: " + path)
