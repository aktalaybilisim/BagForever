"""Bag Forever's picture cards (CurseForge page and gallery): 1120x560, four of them moving. See gallery.py.

Whole windows are the user's own screenshots with the character's name taken out of the title (window()). What a
screenshot cannot show, or what would name a character, is drawn: the addon's window is put together at any size from the
pieces of a real one (blank()), its slots from the game's own icons and slot art (slot()), in the measures of UI.lua. Such
a card says so. src/ keeps the crops.
"""
import os
import sys

sys.dont_write_bytecode = True
from PIL import Image, ImageChops, ImageDraw

import game_art
from gallery import NOTE, ROOT, SHOTS, SRC, Film, card, crop, mouse, part, path, red, render, scene

# ---- backgrounds -------------------------------------------------------------------------------------------------
scene("121526_125745", (160, 40, 1180, 614), "bg_ship")
scene("121526_171937", (60, 30, 840, 469), "bg_lodge")
scene("121526_145206", (160, 40, 880, 445), "bg_coast")
scene("121326_215312", (640, 40, 1340, 434), "bg_dusk")
scene("121326_112359", (700, 30, 1500, 480), "bg_mesa")

# ---- real windows ------------------------------------------------------------------------------------------------
crop("121526_165815", (160, 539, 731, 640), "enchanting")  # the bank's Enchanting Bag, a part of its own
crop("121126_010201", (750, 273, 1174, 402), "set_bags")
crop("121126_010201", (750, 448, 1174, 598), "set_vendor")


def window(name, src, box, circle, title, words, edge=None, portrait=None):
    """A whole window without its scene and without the character's name. box: its frame. circle: the round portrait
    (x, y, r) that stands out of it. title: the strip of the title bar from the first letter to the last.
    words: what of it stays, (left, right) each, put back in the middle. edge: (x0, x1, y0, y1, dy) a piece of the left
    frame something stood over: the same frame dy px below is put there. portrait: (screenshot, x, y) of the same round
    picture in another shot, for one that is covered."""
    to = os.path.join(SRC, name + ".png")
    if not os.path.exists(src):
        if os.path.exists(to):
            return
        sys.exit("no screenshot for " + name)
    im = Image.open(src).convert("RGB")
    if edge:
        x0, x1, y0, y1, dy = edge
        im.paste(im.crop((x0, y0 + dy, x1, y1 + dy)), (x0, y0))
    cx, cy, r = circle
    if portrait:
        stamp, x, y = portrait
        d = r + 1
        disc = Image.new("L", (8 * d, 8 * d))
        ImageDraw.Draw(disc).ellipse([0, 0, 8 * d - 1, 8 * d - 1], fill=255)
        im.paste(Image.open(SHOTS % stamp).convert("RGB").crop((x - d, y - d, x + d, y + d)), (cx - d, cy - d), disc.resize((2 * d, 2 * d), Image.LANCZOS))
    tx0, ty0, tx1, ty1 = title
    keep = [im.crop((a, ty0, b, ty1)) for a, b in words]
    wood = im.crop((tx0 - 110, ty0, tx0 - 4, ty1))
    x, flip = tx0, True
    while x < tx1:  # the wood left of the text, mirrored again and again so no seam shows
        piece = wood.transpose(Image.FLIP_LEFT_RIGHT) if flip else wood
        im.paste(piece.crop((0, 0, min(piece.width, tx1 - x), piece.height)), (x, ty0))
        x, flip = x + piece.width, not flip
    x = (tx0 + tx1 - sum(k.width for k in keep)) // 2
    for k in keep:
        im.paste(k, (x, ty0))
        x += k.width
    k = 4  # the mask, drawn 4 times as big for a smooth edge
    mask = Image.new("L", (im.width * k, im.height * k))
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle([v * k for v in box], 6 * k, fill=255)
    d.ellipse([(cx - r) * k, (cy - r) * k, (cx + r) * k, (cy + r) * k], fill=255)
    im.putalpha(mask.resize(im.size, Image.LANCZOS))
    os.makedirs(SRC, exist_ok=True)
    im.crop(im.getbbox()).save(to)


NEW = SHOTS % "122426_014623"  # padlocks, BoE, junk and the reagent bag in one window
FRAME = ((1361, 350, 1917, 954), (1388, 378, 33), (1548, 358, 1772, 376))
window("win_bag", NEW, *FRAME, [(1548, 1632)])
window("win_plain", NEW, *FRAME, [])  # (its title empty: blank() writes its own)
window("win_bank", os.path.join(ROOT, "media", "shot_bank_offline.png"), (11, 21, 615, 502), (39, 46, 32),
       (240, 29, 426, 44), [(240, 276), (364, 424)], edge=(0, 32, 48, 200, 160), portrait=("121526_165455", 806, 200))
crop("121926_180451", (731, 365, 1151, 525), "inset")  # the empty ground of a list

PLAIN = Image.open(os.path.join(SRC, "win_plain.png")).convert("RGBA")
PW, PH = PLAIN.size  # 11 columns; every place below is in this picture's pixels


def blank(name, w, inner, head="bag", foot=73):
    """The addon's window w pixels wide with an empty list `inner` pixels high -> src/<name>.png. head: "bag" has the
    search box and the seven buttons, "search" the box alone, "text" neither. foot: what is under the list."""
    top, h = 82, 82 + inner + foot
    out, p = Image.new("RGBA", (w, h)), PLAIN.copy()
    ground = p.crop((205, 549, 345, 599))  # the frame's grey, where nothing stands on it

    def grey(x0, y0, x1, y1):
        for n, x in enumerate(range(x0, x1, ground.width)):
            piece = ground.transpose(Image.FLIP_LEFT_RIGHT) if n % 2 else ground
            p.paste(piece.crop((0, 0, min(ground.width, x1 - x), y1 - y0)), (x, y0))

    p.paste(p.crop((240, 46, 241, 72)).resize((66, 26)), (96, 46))  # "Search..." goes, the box stays
    if head == "search":
        cap = p.crop((336, 40, 366, 76))
        p.paste(p.crop((240, 40, 241, 76)).resize((220, 36)), (330, 40))
        p.paste(cap, (522, 40))
        grey(552, 38, 556, 76)
    elif head == "text":
        grey(74, 38, 556, 76)
    grey(352, 549, 554, 582)  # the two buttons
    grey(18, 578, 110, 599)  # "Free"
    if head != "bag":
        grey(18, 549, 554, 599)
    right = w - 200
    for y0, y1, y in ((0, top, 0), (PH - 73, PH - 73 + min(foot, 65) - (8 if foot < 73 else 0), h - foot), (PH - 8, PH, h - 8)):
        out.paste(p.crop((0, y0, 200, y1)), (0, y))
        out.paste(p.crop((PW - right, y0, PW, y1)), (200, y))
    side = p.crop((0, top, PW, top + 400)).resize((PW, max(inner, 400)))
    out.paste(side.crop((0, 0, 28, inner)), (0, top))
    out.paste(side.crop((PW - 19, 0, PW, inner)), (w - 19, top))
    felt = Image.open(os.path.join(SRC, "inset.png")).convert("RGBA")
    for n, y in enumerate(range(0, inner, felt.height)):
        piece = felt.transpose(Image.FLIP_TOP_BOTTOM) if n % 2 else felt
        for m, x in enumerate(range(28, w - 19, felt.width)):
            q = piece.transpose(Image.FLIP_LEFT_RIGHT) if m % 2 else piece
            out.paste(q.crop((0, 0, min(felt.width, w - 19 - x), min(felt.height, inner - y))), (x, top + y))
    out.save(os.path.join(SRC, name + ".png"))


# ---- slots -------------------------------------------------------------------------------------------------------
GREY, WHITE, GREEN, BLUE = "#9d9d9d", "#fff", "#1eff00", "#0070dd"
ITEMS = dict(hearth=6948, heal=929, greater=1710, mana=3827, silk=4306, mageweave=4338, wool=2592, linen=2589, runecloth=14047,
             dust=11083, essence=10939, wildvine=8153, ore=2772, leather=4234, herb=3356, blade=1935, boots=8197, cloak=3719,
             rod=6256, mace=1296, beak=5087, hoof=5086, raptor=5062, gem=1210, ruby=7910, pearl=7971, spider=3182, shadow=10285,
             gray1=4865, gray2=4775, gray3=7073, gray4=7074)
game_art.save({}, ITEMS, dict(ui_coin="bags-junkcoin"))
FILES = dict(ui_white="Common\\WhiteIconFrame", ui_check="Buttons\\CheckButtonHilight", ui_pass="Buttons\\UI-GroupLoot-Pass-Up",
             ui_empty="PaperDoll\\UI-Backpack-EmptySlot", ui_row="QuestFrame\\UI-QuestTitleHighlight")
if not all(os.path.exists(os.path.join(SRC, n + ".png")) for n in FILES):
    casc = game_art.Casc("wowf")
    for n, f in FILES.items():
        game_art.picture(casc.get("Interface\\%s.blp" % f)).save(os.path.join(SRC, n + ".png"))


def art(name):
    return Image.open(os.path.join(SRC, name + ".png")).convert("RGBA")


def tint(im, rgb, alpha=1.0):
    r, g, b, a = im.split()
    return Image.merge("RGBA", [c.point(lambda v, k=k: int(v * k)) for c, k in zip((r, g, b), rgb)] + [a.point(lambda v: int(v * alpha))])


def add(im, glow, box):
    """The game's ADD blending: glow on im in box"""
    g = glow.resize((box[2] - box[0], box[3] - box[1]), Image.LANCZOS)
    dark = Image.composite(g.convert("RGB"), Image.new("RGB", g.size), g.getchannel("A"))
    under = im.crop(box)
    out = ImageChops.add(under.convert("RGB"), dark).convert("RGBA")
    out.putalpha(under.getchannel("A"))
    im.paste(out, box[:2])


def rgb(color):
    c = color.lstrip("#")
    c = "".join(x * 2 for x in c) if len(c) == 3 else c
    return tuple(int(c[i:i + 2], 16) / 255 for i in (0, 2, 4))


Z = 148  # a slot's picture: its 37 pixels four times


def slot(name, item=None, color=None, marks="", wash=None, rim=None):
    """A slot of the window as updateSlotButton draws it -> src/slot_<name>.png. color: the border of green and better
    items. marks: q quest item, d its quest is done, o not in the log, j junk. wash, rim: an empty slot of a special bag."""
    empty = art("ui_empty").resize((Z, Z), Image.LANCZOS)
    im = empty.copy()
    if item:
        im.paste(art(item).resize((Z - 12, Z - 12), Image.LANCZOS), (6, 6))
        ring = Image.new("L", (Z, Z), 255)
        ImageDraw.Draw(ring).rounded_rectangle([7, 7, Z - 8, Z - 8], 9, fill=0)
        im.paste(empty, (0, 0), ImageChops.multiply(ring, empty.getchannel("A")))
        im.putalpha(empty.getchannel("A"))
    if wash:
        im.alpha_composite(Image.new("RGBA", (Z - 26, Z - 26), tuple(int(v * 255) for v in wash)), (13, 13))
        im = Image.merge("RGBA", tint(im, [.45 + .55 * v for v in rim]).split()[:3] + (im.getchannel("A"),))
        im.alpha_composite(tint(art("ui_white").resize((Z, Z), Image.LANCZOS), rim, .8))
    for m in marks:
        if m in "do":
            im.alpha_composite(Image.new("RGBA", (Z - 16, Z - 16), (242, 51, 46, 61) if m == "d" else (242, 143, 36, 46)), (8, 8))
            im.alpha_composite(tint(art("ui_pass"), (1, .25, .25) if m == "d" else (1, .68, .2)).resize((56, 56), Image.LANCZOS), (4, 4))
        elif m == "q":
            im.alpha_composite(Image.new("RGBA", (Z - 16, Z - 16), (255, 219, 56, 36)), (8, 8))
            add(im, tint(art("ui_check"), (1 * .6, .84 * .6, .22 * .6)), (4, 4, Z - 4, Z - 4))
        elif m == "j":
            coin = art("ui_coin")
            im.alpha_composite(coin.resize((coin.width * 3, coin.height * 3), Image.LANCZOS), (4, 6))
    if color:
        im.alpha_composite(tint(art("ui_white").resize((Z, Z), Image.LANCZOS), rgb(color)))
    im.save(os.path.join(SRC, "slot_%s.png" % name))


slot("empty")
for n in ("hearth", "heal", "greater", "mana", "silk", "mageweave", "wool", "linen", "runecloth", "dust", "wildvine", "ore", "leather",
          "herb", "rod", "ruby", "pearl", "spider", "shadow"):
    slot(n, n)
for n, c in (("essence", GREEN), ("gem", GREEN), ("boots", GREEN), ("cloak", GREEN), ("mace", GREEN), ("blade", BLUE)):
    slot(n, n, c)
for n in ("gray1", "gray2", "gray3", "gray4"):
    slot(n, n, marks="j")
for n in ("beak", "hoof", "raptor"):
    slot(n, n, marks="q")
for n in ("beak", "hoof", "raptor"):
    slot(n + "_list", n)
slot("beak_done", "beak", marks="d")
slot("hoof_done", "hoof", marks="d")
slot("raptor_old", "raptor", marks="o")
for n in ("Lock", "Reserve", "ReserveOff"):  # the addon's own padlocks
    Image.open(os.path.join(ROOT, "BagForever", "Media", n + ".tga")).convert("RGBA").resize((128, 128), Image.LANCZOS).save(
        os.path.join(SRC, {"Lock": "lock", "Reserve": "reserve", "ReserveOff": "reserve_off"}[n] + ".png"))

# ---- pieces ------------------------------------------------------------------------------------------------------
CSS = """<style>
.sl{position:absolute;background-size:100% 100%;width:var(--z);height:var(--z)}
.sl.in-row{position:relative;display:inline-block;flex:none;filter:drop-shadow(0 4px 6px #000b)}
.sl u{position:absolute;right:7%;bottom:5%;font:calc(var(--z)*.36)/1 Number,sans-serif;color:#fff;text-decoration:none;-webkit-text-stroke:calc(var(--z)*.07) #000;paint-order:stroke fill}
.sl em{position:absolute;left:6%;bottom:6%;font:calc(var(--z)*.27)/1 Number,sans-serif;color:#5cff8a;-webkit-text-stroke:calc(var(--z)*.06) #000;paint-order:stroke fill}
.sl img{position:absolute;right:0;top:0;width:49%}
.sl b{position:absolute;inset:0}
.w{position:absolute;transform-origin:0 0;font:13px/1.2 Name,serif;color:#fff;text-shadow:1px 1px 0 #000;filter:drop-shadow(0 6px 9px #000b)}
.w>*{position:absolute;white-space:nowrap}
.y{color:#ffd100}
.say{position:absolute;text-align:center;font-size:29px;line-height:1.1;text-shadow:0 2px 4px #000,0 0 8px #000}
.plate.abs{position:absolute;background:#0d0b0aeb;border-radius:8px}
.dimmed{filter:grayscale(1);opacity:.25}
.tag{font-size:30px;line-height:1;color:#ffd100;text-shadow:0 2px 4px #000}
</style>"""
MAGE, DRUID, ROGUE = "#69ccf0", "#ff7d0a", "#fff569"
STEP = 47.3  # from one slot of the window to the next


def sl(name, z, more="", x=None, y=0, cls="", style=""):
    """A slot z px wide. more: <u>count</u>, <em>BoE</em>, LOCK. x, y: its place; without them it stands in a row."""
    at = "left:%.1fpx;top:%.1fpx;" % (x, y) if x is not None else ""
    return '<span class="sl %s %s" style="--z:%.1fpx;%sbackground-image:url(slot_%s.png);%s">%s</span>' % ("" if at else "in-row", cls, z, at, name, style, more)


LOCK = "<img src=lock.png>"


def u(n):
    return "<u>%d</u>" % n if n > 1 else ""


def win(name, x, y, k, title, inner, alpha=1.0):
    """A window of blank(), k times its size. inner: HTML in the window's own pixels."""
    if alpha <= 0:
        return ""
    w, h = Image.open(os.path.join(SRC, name + ".png")).size
    return ('<div class=w style="left:%dpx;top:%dpx;width:%dpx;height:%dpx;transform:scale(%.3f);opacity:%.2f"><img src=%s.png style="left:0;top:0">'
            '<div class=y style="left:72px;right:32px;top:15px;text-align:center">%s</div>%s</div>' % (x, y, w, h, k, alpha, name, title, inner))


def place(i, cols=8):
    return 30 + STEP * (i % cols), 86 + STEP * (i // cols)


def field(text, typing=False, hint="Search..."):
    """What stands in the search box"""
    if not text and not typing:
        return '<div style="left:98px;top:49px;color:#777">%s</div>' % hint
    return '<div style="left:98px;top:49px">%s%s</div>' % (text, "<span style='border-right:1.5px solid #fff'></span>" if typing else "")


def say(text, x=460, w=600, y=46, color="#f3e9d6"):
    return '<div class=say style="left:%dpx;top:%dpx;width:%dpx;color:%s">%s</div>' % (x, y, w, color, text)


def who(color, name, text):
    return '<span style="color:%s">%s</span>: %s' % (color, name, text)


def small(text, w, down=False):
    """A red button of the window, w pixels wide"""
    return red(text, 21, down, "width:%dpx;padding:0;font-size:11.5px" % w)


BAG = 421  # the width of a bag with 8 columns
blank("w_bag3", BAG, 152)
blank("w_bag4", BAG, 212)
blank("w_search", 500, 178, "search", 30)
blank("w_mail", 500, 194, "search", 30)
blank("w_quest", 460, 152, "text", 34)

# ---- cards -------------------------------------------------------------------------------------------------------
C = {}


def page(title, line, small="", art="", **more):
    return CSS + card(title, line, small, art, **more)


LOGO = '<img src=../../../media/BagForever_logo.png style="display:block;width:270px;height:270px;margin:-34px 0 -6px 34px;mix-blend-mode:screen;mask-image:linear-gradient(90deg,#0000 2%,#000 14%,#000 86%,#0000 98%),linear-gradient(#0000 2%,#000 10%,#000 95%,#0000);mask-composite:intersect">'
C["01_hero"] = page("All bags,<br>one window", "And every item on every character one search away.", scene="bg_ship.jpg",
    art='<img class=abs src=win_bag.png style="left:566px;top:38px;height:484px;filter:drop-shadow(0 8px 14px #000b)">').replace("<h1>", LOGO + '<h1 style="font-size:50px">')

FOUND = dict(silk=("Silk Cloth", WHITE, who(MAGE, "Mage", "20 Bag + 190 Bank") + "&nbsp; <span style='color:#777'>/</span> &nbsp;" + who(DRUID, "Druid", "9 Bank"), 219),
             mageweave=("Mageweave Cloth", WHITE, who(MAGE, "Mage", "1 Bag + 129 Bank"), 130),
             dust=("Soul Dust", WHITE, who(MAGE, "Mage", "40 Bank"), 40),
             wool=("Wool Cloth", WHITE, who(DRUID, "Druid", "31 Bank"), 31),
             spider=("Spider's Silk", WHITE, who(DRUID, "Druid", "14 Bank"), 14),
             shadow=("Shadow Silk", WHITE, who(ROGUE, "Rogue", "3 Bag"), 3))
MINE = [("hearth", 1), ("heal", 5), ("mana", 4), ("greater", 3), ("blade", 1), ("boots", 1), ("silk", 20), ("mageweave", 1), ("leather", 10), ("ore", 10),
        ("herb", 6), ("dust", 12), ("ruby", 1), ("pearl", 2)]


def ground(slots, cols=8):
    return "".join(sl("empty", 39, "", *place(i, cols)) for i in range(slots))


def results(names, over=None):
    x = ""
    for i, n in enumerate(names):
        name, color, owners, total = FOUND[n]
        y = 86 + 42 * i
        x += '<div style="left:26px;top:%dpx;width:448px;height:42px;background:#ffffff%s"></div>' % (y, "0a" if i % 2 else "03")
        if over == n:
            x += '<img src=ui_row.png style="left:26px;top:%dpx;width:448px;height:42px;mix-blend-mode:screen">' % y
        x += sl(n, 32, "", 32, y + 5) + '<div style="left:73px;top:%dpx;color:%s">%s</div><div style="left:73px;top:%dpx;font-size:11px">%s</div><div class=y style="right:34px;top:%dpx">x%d</div>' % (
            y + 6, color, name, y + 23, owners, y + 6, total)
    return x


def search(t):
    typed = "silk"[:int(max(0, min(4, (t - 1.2) / .28 + 1)))] if t > 1.2 else ""
    names = ["silk", "spider", "shadow"] if len(typed) > 1 else ["silk", "dust", "spider", "shadow"] if typed else ["silk", "mageweave", "dust", "wool"]
    bag = part(t, 4.2, 4.45) * (1 - part(t, 7.4, 7.7))
    if t > 7.4:
        typed, names = "", ["silk", "mageweave", "dust", "wool"]
    mx, my = path(t, [(0, 468, 478), (.3, 468, 478), (.95, 700, 166), (2.9, 700, 166), (3.6, 700, 218), (4.6, 700, 218), (5.4, 468, 478)])
    x = win("w_search", 470, 96, 1.18, "Bag Forever - Search All Characters",
            field(typed, .95 < t < 4.2, "Item name, #ID, or tag... (e.g. boe, Silk)") + results(names, "silk" if 3.3 < t < 4.4 else None)
            + '<div class=y style="left:20px;bottom:10px;font-size:11px">%d item type(s)</div><div style="right:20px;bottom:10px;font-size:11px;color:#888">Click: open on char | Shift+Click: link</div>'
            % (len(names) if typed else 131), 1 - bag)
    items = "".join(sl(n, 39, u(c), *place(i), "" if n == "silk" else "dimmed") for i, (n, c) in enumerate(MINE))
    x += win("w_bag3", 505, 96, 1.3, "Bag Forever - <span style='color:%s'>Mage</span>" % MAGE,
             field("Silk Cloth") + '<div style="inset:0;opacity:.3">%s</div>' % ground(24) + items
             + '<div class=y style="left:20px;bottom:13px;font-size:11px">Free: 10 / 24</div>', bag)
    text = "1. Type a few letters" if t < 2.9 or t > 7.55 else "2. Click the row" if t < 4.2 else "There it is, on your mage"
    return page("Find it anywhere", "One search through the bags, bank, mail and gear of all your characters.", "No logging in and out.",
                scene="bg_coast.jpg", art=x + say(text) + mouse(mx, my, 54), note=NOTE)


C["02_search"] = Film(search, 8, 2.6, fps=10, colours=160)

TIP = [(MAGE, "Mage", "12 Bag + 190 Bank"), (DRUID, "Druid", "9 Bank"), (ROGUE, "Rogue", "20 Bag")]
C["03_tooltip"] = page("See who has it", "Point at an item, and the tooltip counts it on all your characters.",
    "In your bags, in quests, trade skills and chat links. Your gold too.", scene="bg_dusk.jpg", note=NOTE,
    art=sl("silk", 124, "<u>12</u>", 510, 84) + mouse(584, 158, 64)
    + '<div class="plate abs name" style="left:640px;top:150px;width:400px;padding:20px 26px 18px;font-size:23px;line-height:1.42;text-shadow:1px 2px 0 #000"><div style="font-size:29px">Silk Cloth</div>'
    '<div style="color:#7fb8ea;margin-bottom:16px">Crafting Reagent</div><div style="color:#69ccf0">Bag Forever</div>'
    + "".join('<div class=row style="justify-content:space-between"><span style="color:%s">%s</span><span>%s</span></div>' % t for t in TIP)
    + '<div class=row style="justify-content:space-between"><span class=y>Total</span><span>231</span></div></div>')

C["04_bank"] = page("Your bank, anywhere", "Look into it from the middle of a zone, as you left it.",
    "Your other characters' bags and banks open the same way.", scene="bg_mesa.jpg",
    art='<img class=abs src=win_bank.png style="left:456px;top:42px;width:596px;filter:drop-shadow(0 8px 14px #000b)">')

MAIL = [("essence", "Greater Magic Essence", GREEN, 10, MAGE, "Mage", "Auction House", "1d", "#ff5555", "<span style='color:#ff7777'>then deleted</span>"),
        ("wool", "Wool Cloth", WHITE, 20, DRUID, "Druid", "Mage", "5d", "#ffb833", "then returned"),
        ("wildvine", "Wildvine", WHITE, 12, DRUID, "Druid", "Rogue", "17d", "#88ddaa", "then returned"),
        ("runecloth", "Runecloth", WHITE, 20, ROGUE, "Rogue", "Mage", "28d", "#88ddaa", "then returned")]
C["05_mail"] = page("Never lose mail", "Every mailbox in one list, the soonest to run out first.", "Three days left? You are told as you log in.",
    scene="bg_ship.jpg", note=NOTE, art=win("w_mail", 462, 88, 1.2, "Mailbox - All Characters", field("", hint="Search item, sender, or character...") + "".join(
        '<div style="left:26px;top:%dpx;width:448px;height:45px;background:#ffffff%s"></div>%s<div style="left:76px;top:%dpx;color:%s">%s <span class=y>x%d</span></div>'
        '<div style="left:76px;top:%dpx;font-size:11px"><span style="color:%s">%s</span> &nbsp;<span style="color:#777">-</span>&nbsp; <span style="color:#ffd100">From:</span> %s</div>'
        '<div style="right:36px;top:%dpx;color:%s">%s</div><div style="right:36px;top:%dpx;font-size:11px">%s</div>'
        % (87 + 47 * i, "0a" if i % 2 else "03", sl(icon, 34, "", 33, 92 + 47 * i), 93 + 47 * i, c, n, k, 111 + 47 * i, wc, w, s, 93 + 47 * i, dc, d, 111 + 47 * i, f)
        for i, (icon, n, c, k, wc, w, s, d, dc, f) in enumerate(MAIL))
        + '<div class=y style="left:20px;bottom:10px;font-size:11px">4 entry(s) (62 item(s))</div><div style="right:20px;bottom:10px;font-size:11px;color:#888">Soonest expiring first</div>'))

# Where each stack lies before the click, and where after it: (item, count, before, after). A stack that joins another
# has the same place as it.
SORT = [("silk", 11, 0, 6), ("gray1", 1, 1, 24), ("ore", 10, 2, 9), ("heal", 3, 3, 1), ("herb", 6, 5, 10), ("blade", 1, 6, 3), ("silk", 9, 8, 6), ("hearth", 1, 9, 0),
        ("wool", 12, 11, 7), ("gray2", 1, 12, 25), ("beak", 7, 13, 5), ("heal", 2, 15, 1), ("leather", 10, 16, 8), ("mana", 4, 18, 2), ("wool", 8, 19, 7),
        ("gray3", 1, 20, 26), ("boots", 1, 22, 4), ("gray4", 1, 25, 27)]


def tidy(t):
    after, back = part(t, 1.7, 2.9), part(t, 6.9, 7.3)
    if t >= 7.1:
        after = 0
    fade = 1 - part(t, 6.8, 7.1) if t < 7.1 else part(t, 7.1, 7.4)

    def spot(i, junk):
        x, y = place(i)
        return x, y + (13 if junk else 0)

    low = 13 * part(t, 1.7, 2.3) if t < 7.1 else 0
    x = "".join(sl("empty", 39, "", place(i)[0], place(i)[1] + (low if i > 23 else 0)) for i in range(28))
    if after:
        x += '<div style="left:30px;top:%.1fpx;width:%dpx;height:1px;background:#80705799;opacity:%.2f"></div>' % (86 + STEP * 3 + 1, 8 * STEP - 8, after * fade)
    seen = {}
    for n, c, a, b in SORT:
        seen[b] = seen.get(b, 0) + c
    for k, (n, c, a, b) in enumerate(SORT):
        go = part(t, 1.7 + .03 * k, 2.35 + .03 * k) if t < 7.1 else 0
        (ax, ay), (bx, by) = spot(a, False), spot(b, b > 23)
        done = go >= 1
        x += sl(n, 39, u(seen[b] if done else c), ax + (bx - ax) * go, ay + (by - ay) * go, style="opacity:%.2f;z-index:%d" % (fade, 2 if 0 < go < 1 else 1))
    free = 28 - (len(SORT) if not after else len(seen))
    x = win("w_bag4", 462, 88, 1.18, "Bag Forever", field("") + x + '<div class=y style="left:20px;bottom:13px;font-size:11px">Free: %d / 28</div>' % free)
    bx, by = 462 + 1.18 * (BAG - 156), 88 + 1.18 * 60  # the broom
    mx, my = path(t, [(0, 416, 452), (.4, 416, 452), (1.35, bx, by), (2.0, bx, by), (3.0, 416, 452)])
    text = "One click on the broom" if t < 1.7 or t > 7.1 else "11 + 9 is one stack of 20" if t < 4.6 else "Gray junk has its own row"
    return page("Tidy in<br>one click", "Everything in order, half stacks filled up, junk at the end.", "In your bags and in your bank.",
                scene="bg_coast.jpg", art=x + say(text) + mouse(mx, my, 54), note=NOTE)


C["06_sort"] = Film(tidy, 7.6, 3.8, fps=12, colours=160)

SAFE = [("blade", 1), ("hearth", 1), ("heal", 5), ("mana", 4), ("greater", 3), ("mace", 1), ("cloak", 1), ("silk", 20), ("mageweave", 14), ("leather", 10),
        ("ore", 10), ("herb", 6), ("dust", 12)]


def lock(t):
    on, hover = 1.75 <= t < 7.5, 1.35 < t < 2.4
    x = ground(24)
    for i, (n, c) in enumerate(SAFE):
        more = u(c)
        if i == 0:
            if on:
                more += LOCK
            if hover:
                more += '<b style="background:%s"></b>' % ("#ff4d334d" if on else "#4dff664d")
        x += sl(n, 39, more, *place(i))
    x = win("w_bag3", 505, 100, 1.3, "Bag Forever", field("") + x + '<div class=y style="left:20px;bottom:13px;font-size:11px">Free: 11 / 24</div>')
    sx, sy = 505 + 1.3 * 52, 100 + 1.3 * 108
    mx, my = path(t, [(0, 468, 478), (.4, 468, 478), (1.35, sx, sy), (2.4, sx, sy), (3.0, sx + 90, sy + 120), (3.4, sx + 90, sy + 120), (4.0, sx, sy), (5.6, sx, sy), (6.6, 468, 478)])
    if t < 2.6 or t >= 7.5:
        x += say("1. Hold Alt and click the slot")
    elif t < 4.3:
        x += say("2. At a vendor, click it")
    else:
        x += '<div class="say name" style="left:440px;top:43px;width:640px;font-size:23px;padding:7px 0;color:#ff5040;background:radial-gradient(closest-side,#000d 30%,#0000)">Reserved slot: Assassin\'s Blade can\'t be sold.</div>'
    return page("Never sell it by mistake", "Alt + click a slot. What is in it can't be sold, disenchanted or banked.", "Selling junk and cleaning up pass it by too.",
                scene="bg_dusk.jpg", art=x + mouse(mx, my, 54), note=NOTE)


C["07_reserved"] = Film(lock, 8, 4.8, fps=10, colours=160)

TAGS = [("boe", "mace", "<em>BoE</em>", "gear not bound yet"), ("quest", "beak", "", "quest items"), ("junk", "gray1", "", "gray items"), ("equip", "boots", "", "weapons, armor"),
        ("reagent", "dust", "<u>20</u>", "materials"), ("blue", "blade", "", "rare items"), ("&gt;50s", "ruby", "", "sells for over 50s"), ("!junk", "pearl", "", "all but junk")]
C["08_filters"] = page("One word filters", "Type it in the search box, and you see only that.", "", kind="top", note=NOTE, scene="bg_mesa.jpg", light=.8,
    art='<div class=abs style="left:76px;top:196px;width:990px;display:grid;grid-template-columns:repeat(4,1fr);gap:34px 14px">'
    + "".join('<div class=row style="gap:14px">%s<div><div class=tag>%s</div><div class=lab style="font-size:20px;margin-top:9px;white-space:nowrap">%s</div></div></div>' % (sl(i, 84, m), t, s) for t, i, m, s in TAGS)
    + '</div><div class=abs style="left:0;top:452px;width:1120px;text-align:center;font-size:25px;text-shadow:0 2px 4px #000">Two together: <span class=y>equip !bound</span> is the gear you can still sell to others</div>')

STALE = [("beak", "Plainstrider Beak", 7, "#ff5555", "Quest completed", "Plainstrider Menace"), ("hoof", "Zhevra Hooves", 4, "#ff5555", "Quest completed", "The Zhevra"),
         ("raptor", "Raptor Head", 12, "#ffa033", "Not in quest log", "Raptor Thieves")]


def quests(t):
    gone = 5.6 <= t < 7.7
    open_ = part(t, 1.6, 1.85) * (1 - part(t, 7.5, 7.75))
    ask = part(t, 3.4, 3.6) * (1 - part(t, 5.55, 5.7))
    x = ""
    if open_ < 1:
        mine = [("hearth", 1), ("heal", 5), ("mana", 4), ("blade", 1), ("boots", 1), ("beak_done", 7), ("hoof_done", 4), ("raptor_old", 12), ("silk", 20), ("wool", 20), ("leather", 10), ("ore", 10)]
        x += win("w_bag3", 505, 100, 1.3, "Bag Forever", field("") + ground(24) + "".join(sl(n, 39, u(c), *place(i)) for i, (n, c) in enumerate(mine))
                 + '<div style="right:14px;top:244px">%s</div>' % small("Quest (3)", 88, 1.4 < t < 1.65) + '<div class=y style="left:20px;bottom:13px;font-size:11px">Free: 12 / 24</div>', 1 - open_)
    rows = ""
    for i, (n, name, c, col, why, quest) in enumerate(STALE[1:] if gone else STALE):
        y = 88 + 47 * i
        rows += ('<div style="left:26px;top:%dpx;width:410px;height:45px;background:#ffffff%s"></div>%s<div style="left:76px;top:%dpx">%s <span class=y>x%d</span></div>'
                 '<div style="left:76px;top:%dpx;font-size:10.5px;color:#ccc"><span style="color:%s">%s</span> &mdash; %s</div><div style="right:88px;top:%dpx">%s</div><div style="right:32px;top:%dpx">%s</div>'
                 % (y, "0a" if i % 2 else "03", sl(n + "_list", 34, "", 33, y + 5), y + 6, name, c, y + 24, col, why, quest, y + 12, small("Keep", 50), y + 12, small("Del", 50, i == 0 and 3.15 < t < 3.4)))
    x += win("w_quest", 482, 100, 1.24, "Bag Forever - Stale Quest Items", '<div style="left:74px;top:44px;width:360px;white-space:normal;font-size:10.5px;color:#bbb">Clicking Delete opens a confirmation dialog.<br>Rewards &amp; permanent tools are protected.</div>'
             + rows + '<div class=y style="left:20px;bottom:12px;font-size:11px">%d completed, 1 to check</div>' % (1 if gone else 2), open_)
    if ask > 0:
        x += ('<div class="plate abs name" style="left:532px;top:212px;width:470px;padding:22px 20px 20px;text-align:center;font-size:19px;line-height:1.35;text-shadow:1px 2px 0 #000;opacity:%.2f">'
              'Are you sure you want to delete<br>this quest item?<br><div style="margin-top:12px">Plainstrider Beak <span class=y>x7</span></div><div style="color:#ccc;font-size:17px"><span style="color:#f55">Quest completed</span> &mdash; Plainstrider Menace</div>'
              '<div style="margin-top:14px;display:flex;justify-content:center;gap:16px">%s%s</div></div>'
              % (ask, red("Delete", 38, 5.35 < t < 5.6, "width:170px;padding:0"), red("Cancel", 38, False, "width:170px;padding:0")))
    qx, qy = 505 + 1.3 * (BAG - 58), 100 + 1.3 * 256
    dx, dy = 482 + 1.24 * (460 - 56), 100 + 1.24 * 113
    mx, my = path(t, [(0, 468, 478), (.3, 468, 478), (1.2, qx, qy), (2.0, qx, qy), (2.95, dx, dy), (3.7, dx, dy), (4.9, 672, 377), (5.8, 672, 377), (6.7, 468, 478)])
    text = "1. Press Quest" if t < 1.7 or t > 7.65 else "2. Del or Keep" if t < 3.45 else "3. It asks you first" if t < 5.6 else "One slot free again"
    return page("Old quest items out", "It finds what your finished quests left behind.", "A red mark: the quest is done. Orange: it is not in your log.",
                scene="bg_lodge.jpg", light=.8, art=x + say(text) + mouse(mx, my, 54), note=NOTE)


C["09_quest"] = Film(quests, 8.2, 2.7, fps=10, colours=160)

TONES = [("Herbs", (.20, .80, .22, .32), (.42, .96, .44)), ("Mining", (.50, .62, .76, .32), (.72, .84, .96)), ("Skinning", (.82, .46, .18, .32), (.96, .66, .34)),
         ("Enchanting", (.24, .56, .98, .32), (.48, .78, 1)), ("Engineering", (.92, .46, .12, .32), (1, .64, .26)), ("Soul shards", (.62, .26, .90, .32), (.82, .50, 1)),
         ("Arrows", (.78, .72, .22, .30), (.94, .88, .38)), ("Bullets", (.78, .58, .22, .30), (.92, .74, .36)), ("Reagents", (.14, .72, .55, .28), (.42, .92, .76)), ("Keys", (.92, .68, .14, .28), (1, .84, .34))]
for i, (_, wash, rim) in enumerate(TONES):
    slot("tone%d" % i, wash=wash, rim=rim)
C["10_bags"] = page("Every bag in its color", "Special bags have their own part of the window and their own free slots.", "", kind="top", scene="bg_lodge.jpg", light=.7, note=NOTE,
    art='<div class=abs style="left:56px;top:190px;width:1008px;display:grid;grid-template-columns:repeat(10,1fr)">'
    + "".join('<div style="text-align:center">%s<div class=lab style="margin-top:8px;font-size:19px;color:rgb(%s)">%s</div></div>' % (sl("tone%d" % i, 74), ",".join("%d" % (v * 255) for v in r), n) for i, (n, _, r) in enumerate(TONES))
    + '</div><img class="shot abs" src=enchanting.png style="left:190px;top:320px;width:740px"><div class="abs lab" style="left:0;top:480px;width:1120px;text-align:center;font-size:22px">An Enchanting Bag in the bank</div>')

JUNK = [("At the vendor", "Gray items are sold and your gear is repaired. Off until you want it.", sl("gray1", 88) + sl("gray2", 88) + sl("gray3", 88)),
        ("Bags full?", "Del Junk deletes your cheapest gray item, one for each click.", sl("gray4", 88) + '<span style="margin-left:10px">%s</span>' % red("Del Junk", 46)),
        ("While you loot", "Cheap gray items stay in the corpse. Off until you want it.", sl("silk", 88, "<u>3</u>") + sl("gray2", 88, cls="dimmed") + sl("gray1", 88, cls="dimmed"))]
C["11_junk"] = page("Junk sorts itself out", "You set the price limit. Only gray items are touched, never a quest item.", "", kind="top", scene="bg_mesa.jpg", light=.8, note=NOTE,
    art='<div class=abs style="left:72px;top:224px;width:976px;display:flex;justify-content:space-between">'
    + "".join('<div style="width:300px;text-align:center"><div class=row style="gap:10px;height:92px;justify-content:center">%s</div><div class="lab gold" style="margin-top:20px;font-size:29px">%s</div><div class=lab style="margin-top:8px;font-size:23px;text-wrap:balance">%s</div></div>' % (i, t, s) for t, s, i in JUNK)
    + '</div>')

C["12_settings"] = page("Make it yours", "Tick what you want, leave the rest.", "6 to 16 columns, English or Turkish, a key for everything. Each character keeps its own.", scene="bg_coast.jpg",
    art='<img class="shot abs" src=set_bags.png style="left:478px;top:46px;width:560px"><img class="shot abs" src=set_vendor.png style="left:478px;top:270px;width:560px">')

# Comes after 07 on the page. It has the next free number because the live page links to the others by their names.
BOE = "<em>BoE</em>"
BIND = [("mace", BOE, "#5cff8a", "Not bound yet", "Sell it or trade it"), ("mace", "", "#ffd100", "Soulbound", "No tag: it is yours")]
ONLY = [("mace", BOE, ""), ("blade", "", "dimmed"), ("boots", "", "dimmed"), ("cloak", BOE, ""), ("ore", "<u>10</u>", "dimmed"), ("silk", "<u>20</u>", "dimmed")]
C["13_boe"] = page("BoE or soulbound?", "Gear you can still sell says BoE in its corner.", "Once it is bound to you, the tag is gone.", scene="bg_coast.jpg", note=NOTE,
    art="".join('<div class="plate abs" style="left:%dpx;top:52px;width:272px;padding:22px 10px 18px;text-align:center">%s<div class=lab style="margin-top:12px;font-size:28px;color:%s">%s</div><div class=lab style="font-size:22px;margin-top:4px">%s</div></div>'
                % (480 + 296 * i, sl(n, 122, m), c, t, s) for i, (n, m, c, t, s) in enumerate(BIND))
    + '<div class="plate abs" style="left:480px;top:324px;width:568px;padding:18px 20px 16px"><div class=lab style="font-size:23px;margin-bottom:14px">Type <span class=y>boe</span> in the search box, and only those stay lit</div><div class=row style="justify-content:space-between">'
    + "".join(sl(n, 76, m, cls=c) for n, m, c in ONLY) + '</div></div>')



def holes(name):
    """Edge now and then leaves a piece along the bottom undrawn. The lower edge of all cards is the same: is it all there,
    in the still and in every frame of the
    film? (Its brightest row is 86 all along, 10 where a piece is missing.)"""
    for end in (".jpg", ".gif"):
        to = os.path.join(ROOT, "media", "gallery", name + end)
        if not os.path.exists(to):
            continue
        with Image.open(to) as im:
            for f in range(getattr(im, "n_frames", 1)):
                im.seek(f)
                rows = im.convert("L").resize((1120, 560), Image.BOX).crop((60, 540, 1060, 560)).resize((40, 20), Image.BOX)
                if min(max(rows.getpixel((x, y)) for y in range(20)) for x in range(40)) < 50:
                    return True
    return False


if __name__ == "__main__":
    render(C)
    want = sys.argv[1:] or list(C)
    for n in [n for n in C if any(n.startswith(w) for w in want)]:
        for _ in range(3):
            if not holes(n):
                break
            print("again: " + n)
            sys.argv[1:] = [n]
            render(C)
        else:
            sys.exit("a hole in " + n)
