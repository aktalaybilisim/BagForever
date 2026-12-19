"""Bag Forever's picture cards (CurseForge page and gallery). See gallery.py.

Every game picture is a crop of a real screenshot; src/ keeps the crops. No character name may be in one: window titles
are cleaned (window()), and lists that name characters (search, tooltip, mail) are drawn.
"""
import os
import sys

sys.dont_write_bytecode = True
from PIL import Image, ImageDraw

from gallery import ALL, DARK, HERO, LEFT, NOTE, ROOT, SHOTS, SRC, crop, page, render, scene

# ---- backgrounds -------------------------------------------------------------------------------------------------
scene("121526_125745", (160, 40, 1180, 614), "bg_ship")
scene("121526_171937", (60, 30, 840, 469), "bg_lodge")
scene("121526_145206", (160, 40, 880, 445), "bg_coast")
scene("121326_215312", (640, 40, 1340, 434), "bg_dusk")
scene("121326_112359", (700, 30, 1500, 480), "bg_mesa")


# ---- crops -------------------------------------------------------------------------------------------------------
def uncount(im, tag=False):
    """Takes the stack count out of a slot's lower right corner: its white and the black around it are filled from the
    pixels beside them. The card writes its own count on the same place. tag: the green BoE in the lower left instead."""
    w, h = im.size
    px = im.load()
    if tag:
        x0, y0, x1, y1 = 3, int(h * .66), int(w * .56), h - 2
        ink = {(x, y) for x in range(x0, x1) for y in range(y0, y1) if px[x, y][1] > 90 and px[x, y][1] > px[x, y][0] + 25}
    else:
        x0, y0, x1, y1 = int(w * .28), int(h * .52), w - 3, h - 2
        ink = {(x, y) for x in range(x0, x1) for y in range(y0, y1) if min(px[x, y]) > 100}
    hole = {(x + i, y + j) for x, y in ink for i in (-2, -1, 0, 1, 2) for j in (-2, -1, 0, 1, 2)}
    hole = {(x, y) for x, y in hole if x0 - 2 <= x < w - 2 and y0 - 2 <= y < h - 2}
    val = {p: (40.0, 40.0, 40.0) for p in hole}
    for _ in range(160):
        for x, y in hole:
            near = [val.get(p) or px[p] for p in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1))]
            val[(x, y)] = tuple(sum(c[i] for c in near) / 4 for i in range(3))
    for p, c in val.items():
        px[p] = tuple(int(v) for v in c)
    return im


def slot(name, stamp, x, y, z=39, count=False, tag=False):
    """One slot of a window -> src/slot_<name>.png, 176 px. count, tag: it has a stack count or a BoE to take out."""
    to = os.path.join(SRC, "slot_%s.png" % name)
    path = SHOTS % stamp
    if not os.path.exists(path):
        if os.path.exists(to):
            return
        sys.exit("no screenshot for %s: %s" % (name, stamp))
    x, y = round(x), round(y)
    im = Image.open(path).convert("RGB").crop((x, y, x + z, y + z))
    if count or tag:
        im = uncount(im, tag)
    os.makedirs(SRC, exist_ok=True)
    im.resize((176, 176), Image.LANCZOS).save(to)


# The grids: a screenshot, its first slot's corner; slots are 47.3 px apart.
GRID = {
    "bag": ("121526_165455", 802.7, 251.8), "bank": ("121526_165815", 166.2, 248.2),
    "full": ("121226_234142", 1255, 237.2), "gray": ("121126_010201", 1280.3, 200.2),
}
for name, (grid, c, r, count) in {
    "hearth": ("bag", 0, 0, 0), "heal": ("bag", 1, 0, 1), "mana": ("bag", 2, 0, 1), "knife": ("bag", 5, 2, 0),
    "cloak": ("bag", 8, 2, 0), "empty": ("bag", 6, 2, 0), "starter": ("bag", 0, 3, 0), "quest1": ("bag", 1, 3, 0),
    "quest2": ("bag", 2, 3, 0), "quest3": ("bag", 8, 3, 0), "feather": ("bag", 7, 3, 0), "rune": ("bag", 3, 5, 0),
    "rod": ("bag", 0, 6, 0), "hat": ("bank", 3, 1, 0), "whistle": ("bank", 1, 1, 0), "book": ("bank", 2, 1, 0),
    "ruby": ("bank", 5, 1, 0), "boots": ("full", 5, 3, 0), "gray1": ("gray", 8, 0, 0), "gray2": ("gray", 9, 0, 0),
    "gray3": ("gray", 10, 0, 0),
}.items():
    slot(name, GRID[grid][0], GRID[grid][1] + c * 47.2, GRID[grid][2] + r * 47.4, count=bool(count))

# The same row of a bag: a sword and a shield that are soulbound, a chest piece that is not.
for i, name in enumerate(("sword", "chest", "shield")):
    slot(name, "121926_175949", 1194 + i * 47, 428, 40, tag=name == "chest")

# Rows of the search window: the icons have no count on them, and their names are beside them.
for names, stamp, x, y in (
    (("silk", "mageweave", "souldust", None, None, None, "essence", "spices", "smallfish"), "120926_003247", 314, 202),
    ((None, None, "snapper", None, None, "wool", "firefin", None, None, "cod"), "121026_081005", 432.7, 317),
    ((None, "shadowgem", "astral", "scroll", None, None, None, "pearl", "moonstone", "malachite"), "121026_195024", 433.2, 317.4),
    ((None,) * 9 + ("wildvine",), "121026_072051", 493, 195.6),
):
    for i, name in enumerate(names):
        if name:
            slot(name, stamp, x, y + i * 47.1, 32)

crop("121526_165815", (160, 539, 731, 640), "enchanting")  # the bank's Enchanting Bag, a part of its own
crop("121126_010201", (750, 273, 1174, 423), "set_bags")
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


window("win_bag", SHOTS % "121526_165455", (779, 172, 1336, 716), (806, 200, 33), (992, 181, 1162, 196), [(992, 1075)])
window("win_bank", os.path.join(ROOT, "media", "shot_bank_offline.png"), (11, 21, 615, 502), (39, 46, 32),
       (240, 29, 426, 44), [(240, 276), (364, 424)], edge=(0, 32, 48, 200, 160), portrait=("121526_165455", 806, 200))


# ---- pieces ------------------------------------------------------------------------------------------------------
CSS = """<style>
.sl{position:relative;display:inline-block;flex:none;background-size:cover;border-radius:8%;box-shadow:0 8px 22px #000b}
.sl u{position:absolute;right:8%;bottom:5%;font:700 calc(var(--z)*.3)/1 'Archivo Narrow',sans-serif;color:#fff;text-decoration:none;text-shadow:0 0 4px #000,2px 2px 0 #000,-2px -1px 0 #000,2px -1px 0 #000,-1px 2px 0 #000}
.sl em{position:absolute;left:6%;bottom:6%;font:700 calc(var(--z)*.24)/1 'Archivo Narrow',sans-serif;color:#5cff8a;text-shadow:0 0 4px #000,2px 2px 0 #000,-2px -1px 0 #000}
.sl s{position:absolute;left:4%;top:0;font:700 calc(var(--z)*.42)/1 'Archivo Narrow',sans-serif;text-decoration:none;text-shadow:0 0 5px #000,2px 2px 0 #000,-2px -2px 0 #000}
.sl img{position:absolute;right:1%;top:1%;width:48%}
.red:after{content:"";position:absolute;inset:5%;background:#f2382e45;border-radius:6%}
.dimmed{filter:brightness(.35) saturate(.5)}
.q{color:#ffd24a}
.find{display:flex;align-items:center;height:74px;padding:0 26px;border:3px solid #8b6f55;border-radius:16px;background:#120d0af2;font-size:36px;box-shadow:inset 0 2px 10px #000}
.item{display:flex;align-items:center;gap:26px;padding:15px 24px}
.item:nth-child(odd){background:#ffffff0b}
.item b{font-weight:400;font-size:36px;line-height:1.2;display:block}
.item span{font-size:30px;line-height:1.3}
.item .n{margin-left:auto;font-size:38px;color:#ffd24a}
.tag{font:700 44px/1 'Archivo Narrow',sans-serif;color:#ffd24a;background:#120d0af2;border:2px solid #8b6a32;border-radius:10px;padding:12px 18px;display:inline-block}
</style>"""
MAGE, DRUID, ROGUE, PRIEST = "#69ccf0", "#ff8a2a", "#fff569", "#ffffff"
GREEN, WARN, SOON = "#88ddaa", "#ffb833", "#ff5555"


def card(bg, shade, body, pos="center"):
    return page(bg, shade, CSS + body, pos)


def sl(name, z, more="", cls=""):
    """A slot z px wide. more: <u>count</u>, <em>BoE</em>, <s>mark</s> or the padlock."""
    return '<span class="sl %s" style="--z:%dpx;width:%dpx;height:%dpx;background-image:url(slot_%s.png)">%s</span>' % (cls, z, z, z, name, more)


def pic(name, k, x, y, more=""):
    """A cut-out, k times its size."""
    w, h = Image.open(os.path.join(SRC, name + ".png")).size
    return ('<img class=abs src=%s.png style="left:%dpx;top:%dpx;width:%dpx;height:%dpx;'
            'filter:drop-shadow(0 14px 26px #000c);%s">' % (name, x, y, w * k, h * k, more))


def who(color, name, text):
    return '<span style="color:%s">%s</span><span>: %s</span>' % (color, name, text)


def left(title, *texts, w=760):
    return '<div class=in><div style="width:%dpx"><h1>%s</h1>%s</div></div>' % (w, title, "".join("<p class=s>%s</p>" % t for t in texts))


def head(title, text, w=1640):
    return '<div class=in><h1>%s</h1><p class=s style="width:%dpx">%s</p></div>' % (title, w, text)


LOCK = "<img src=lock.png>"  # the addon's own padlock
Image.open(os.path.join(ROOT, "BagForever", "Media", "Lock.tga")).resize((128, 128), Image.LANCZOS).save(os.path.join(SRC, "lock.png"))
for art, name in (("Reserve", "reserve"), ("ReserveOff", "reserve_off")):
    Image.open(os.path.join(ROOT, "BagForever", "Media", art + ".tga")).convert("RGB").resize((128, 128), Image.LANCZOS).save(os.path.join(SRC, name + ".png"))

# ---- cards -------------------------------------------------------------------------------------------------------
C = {}

C["01_hero"] = card("bg_ship", HERO, '''
<img class="abs logo" src=../../../media/BagForever_logo.png style="left:56px;top:24px;width:620px">
<div class=abs style="left:96px;top:676px;width:840px"><h1>All your bags in one window</h1>
<p class=s style="width:780px">And every item on every character one search away.</p></div>
''' + pic("win_bag", 1.62, 930, 92))

rows = [("silk", "Silk Cloth", "#fff", who(MAGE, "Mage", "12 Bag + 190 Bank") + " &nbsp;/&nbsp; " + who(DRUID, "Druid", "9 Bank"), 211),
        ("mageweave", "Mageweave Cloth", "#fff", who(MAGE, "Mage", "1 Bag + 129 Bank"), 130),
        ("wool", "Wool Cloth", "#fff", who(DRUID, "Druid", "2 Bank + 29 Mail"), 31),
        ]
C["02_search"] = card("bg_coast", ALL, head("Find it on any of your characters", "Type a few letters: bags, bank, worn gear and mail of every character in one list. Click a row to open it on that character.", 1560)
    + '''<div class="abs plate" style="left:96px;top:424px;width:1728px;padding:30px 32px 26px">
<div class=find>cloth<span style="display:inline-block;width:3px;height:40px;background:#fff;margin-left:6px"></span></div><div style="margin-top:20px">'''
    + "".join('<div class=item>%s<div><b style="color:%s">%s</b>%s</div><span class=n>x%d</span></div>' % (sl(i, 96), c, n, t, k) for i, n, c, t, k in rows)
    + '</div></div>' + NOTE)

TIP = [(MAGE, "Mage", "12 Bag + 190 Bank"), (DRUID, "Druid", "9 Bank + 80 Mail"), (ROGUE, "Rogue", "20 Bag")]
C["03_tooltip"] = card("bg_dusk", LEFT, left("Point at an item, see who has it",
    "In your bags, in a quest, in a trade skill or in a chat link: the tooltip says how many each character has, and where.",
    "Point at your gold and you see everyone’s, and the total.")
    + '<div class=abs style="left:960px;top:196px">' + sl("silk", 190) + '</div>'
    + '''<div class="abs plate" style="left:1010px;top:416px;width:800px;padding:34px 40px 38px;border-radius:10px">
<div style="font-size:50px">Silk Cloth</div><div style="font-size:34px;color:#7fb8ea;margin:6px 0 34px">Crafting Reagent</div>
<div style="font-size:36px;color:#69ccf0;margin-bottom:8px">Bag Forever</div>'''
    + "".join('<div class=row style="justify-content:space-between;font-size:38px;line-height:1.45"><span style="color:%s">%s</span><span>%s</span></div>' % t for t in TIP)
    + '<div class=row style="justify-content:space-between;font-size:38px;line-height:1.45"><span class=q>Total</span><span>311</span></div></div>' + NOTE)

C["04_bank"] = card("bg_mesa", LEFT, left("Your bank, wherever you are",
    "Away from the banker you see what is in it, as you left it.",
    "Your other characters’ bags and bank open the same way.", "At the banker it is live: deposit, take out, sort, buy a new bag slot.", w=640)
    + pic("win_bank", 1.72, 790, 120))

MAIL = [("essence", "Greater Magic Essence", "#1eff00", "x10", "Mage", MAGE, "1d", SOON, "then returned"),
        ("wool", "Wool Cloth", "#fff", "x20", "Druid", DRUID, "5d", WARN, "<span style='color:#ff7777'>then deleted</span>"),
        ("wildvine", "Wildvine", "#fff", "x12", "Druid", DRUID, "28d", GREEN, "then returned")]
C["05_mail"] = card("bg_ship", ALL, head("Mail that tells you its last day",
    "Every character’s mailbox, from anywhere, the soonest to run out first. With three days left you are told as you log in.")
    + '<div class="abs plate" style="left:96px;top:424px;width:1728px;padding:24px 32px">'
    + "".join('<div class=item>%s<div><b style="color:%s">%s <span class=q style="font-size:36px">%s</span></b><span class=dim>To: </span><span style="color:%s">%s</span></div>'
              '<div style="margin-left:auto;text-align:right"><b style="color:%s;font-size:44px">%s</b><span>%s</span></div></div>' % (sl(i, 112), c, n, k, wc, w, dc, d, f)
              for i, n, c, k, w, wc, d, dc, f in MAIL) + '</div>' + NOTE)

BEFORE = [("silk", "<u>11</u>"), ("gray1", ""), ("cod", "<u>12</u>"), ("heal", "<u>3</u>"), ("souldust", "<u>10</u>"), ("knife", ""),
          ("silk", "<u>9</u>"), ("hearth", ""), ("cod", "<u>8</u>"), ("gray2", ""), ("heal", "<u>2</u>"), ("souldust", "<u>10</u>")]
AFTER = [("hearth", ""), ("heal", "<u>5</u>"), ("knife", ""), ("silk", "<u>20</u>"), ("cod", "<u>20</u>"), ("souldust", "<u>20</u>"),
         ("empty", ""), ("empty", ""), ("empty", ""), ("empty", ""), ("gray1", ""), ("gray2", "")]


def bag(items, title):
    return ('<div><div class=h2 style="margin-bottom:22px">%s</div><div class=plate style="display:grid;grid-template-columns:repeat(6,116px);gap:10px;padding:20px">%s</div></div>'
            % (title, "".join(sl(n, 116, m) for n, m in items)))


C["06_sort"] = card("bg_coast", ALL, head("One click: in order, stacks filled up",
    "Potions, gear, quest items and materials each together, gray junk last. 11 + 9 becomes one stack of 20, and you get the space back.", 1600)
    + '<div class="abs row" style="left:96px;top:494px;width:1728px;justify-content:space-between">' + bag(BEFORE, "Before")
    + '<span style="font-size:96px;color:#ffd24a;text-shadow:0 2px 6px #000;padding-top:40px">&rarr;</span>' + bag(AFTER, "After") + '</div>' + NOTE)

C["07_reserved"] = card("bg_dusk", LEFT, left("No more selling the wrong item",
    "Alt + click a slot and it gets a padlock. What is in it can’t be sold, disenchanted or put in the bank.",
    "Selling junk and cleaning up pass it by too, and it stays at the front when you sort.",
    "Nothing is reserved until you mark a slot.")
    + '<div class="abs plate" style="left:1010px;top:130px;width:804px;padding:22px 0 26px;text-align:center;font-size:42px;line-height:1.2;color:#ff4b40">Reserved slot: this item can’t be sold.</div>'
    + '<div class="abs plate" style="left:1010px;top:256px;display:grid;grid-template-columns:repeat(4,176px);gap:16px;padding:24px">'
    + "".join(sl(n, 176, m) for n, m in [("hat", LOCK), ("cloak", LOCK), ("book", LOCK), ("whistle", LOCK), ("knife", ""), ("heal", "<u>5</u>"), ("silk", "<u>20</u>"), ("empty", "")])
    + '</div><div class="abs row" style="left:1010px;top:738px;width:804px;gap:26px;justify-content:space-between">'
    + "".join('<div class=row style="gap:22px;width:380px"><img src=%s.png style="width:120px;border-radius:8px;box-shadow:0 8px 22px #000b">'
              '<div><div class=h2>%s</div><div class=lab>%s</div></div></div>' % x for x in (("reserve", "Locked", "they are safe"), ("reserve_off", "Open", "click as you like")))
    + '</div><div class="abs lab dim" style="left:1010px;top:884px;width:804px">One click on the padlock button of the bag window</div>' + NOTE)

# Comes after 07 on the page. It has the next free number because the live page links to the others by their names.
BOE = "<em>BoE</em>"
BIND = [("chest", BOE, "#5cff8a", "Not bound yet", "Sell it, mail it or trade it"), ("sword", "", "#ffd24a", "Soulbound", "No tag: it stays with you")]
C["13_boe"] = card("bg_coast", LEFT, left("BoE or soulbound? One look tells you",
    "Green and better gear you can still sell to other players says <span style='color:#5cff8a'>BoE</span> in its corner.",
    "Once it is bound to you, the tag is gone. No more pointing at every item before you go to the auction house.")
    + '<div class="abs row" style="left:1010px;top:118px;width:804px;justify-content:space-between;align-items:stretch">'
    + "".join('<div class=plate style="width:392px;padding:32px 16px 30px;text-align:center">%s<div class=h2 style="margin-top:26px;color:%s">%s</div><div class=lab style="margin-top:8px">%s</div></div>'
              % (sl(n, 232, m), c, t, s) for n, m, c, t, s in BIND)
    + '</div><div class="abs plate" style="left:1010px;top:566px;width:804px;padding:24px">'
    + '<div class=find>boe<span style="display:inline-block;width:3px;height:40px;background:#fff;margin-left:6px"></span></div>'
    + '<div class=row style="margin-top:22px;justify-content:space-between">'
    + "".join(sl(n, 116, m, c) for n, m, c in [("chest", BOE, ""), ("sword", "", "dimmed"), ("shield", "", "dimmed"), ("knife", BOE, ""), ("boots", "", "dimmed"), ("silk", "<u>20</u>", "dimmed")])
    + '</div></div><div class="abs lab" style="left:1010px;top:860px;width:804px;text-align:center">Type <span class=q>boe</span> in the search box and only those stay lit</div>' + NOTE)

TAGS = [("boe", "knife", "<em>BoE</em>", "gear not bound to you yet"), ("quest", "quest2", "", "quest items"), ("junk", "gray1", "", "gray items"),
        ("equip", "boots", "", "weapons and armor"), ("reagent", "souldust", "<u>20</u>", "materials"), ("blue", "cloak", "", "rare items"),
        ("&gt;50s", "ruby", "", "sells for over 50 silver"), ("!junk", "pearl", "", "everything but junk")]
C["08_filters"] = card("bg_mesa", DARK, head("One word, and you see only that",
    "The search box knows item names and these words, on all your characters too. Put two together: <span class=q>equip !bound</span>", 1560)
    + '<div class=abs style="left:96px;top:420px;width:1728px;display:grid;grid-template-columns:repeat(4,432px);gap:70px 0">'
    + "".join('<div style="width:400px"><div class=row style="gap:22px">%s<span class=tag>%s</span></div><div class=lab style="margin-top:18px">%s</div></div>' % (sl(i, 160, m), t, s)
              for t, i, m, s in TAGS) + '</div>' + NOTE)

X = '<s style="color:%s">&#10005;</s>'
QUEST = [("quest3", "", "", "You still need it", "A soft yellow light. It never comes onto the list."),
         ("feather", X % "#ff4040", "red", "The quest is done", "A red cross. The tooltip names the quest when it is known."),
         ("rune", X % "#ffad33", "red", "Not in your quest log", "An orange cross: have a look before you delete it.")]
C["09_quest"] = card("bg_lodge", ALL, head("Old quest items, found for you",
    "They stay in your bags long after the quest. Bag Forever marks them and lists them in one window: Keep or Delete, and each delete asks you first.")
    + '<div class="abs row" style="left:96px;top:450px;width:1728px;justify-content:space-between;align-items:flex-start">'
    + "".join('<div style="width:500px">%s<div class=h2 style="margin-top:30px">%s</div><div class=lab style="margin-top:10px;font-size:32px">%s</div></div>' % (sl(n, 240, m, c), t, s) for n, m, c, t, s in QUEST)
    + '</div>' + NOTE)

TONES = [("Herbs", "51,204,56", "107,245,112"), ("Mining", "128,158,194", "184,214,245"), ("Skinning", "209,117,46", "245,168,87"),
         ("Enchanting", "61,143,250", "122,199,255"), ("Engineering", "235,117,31", "255,163,66"), ("Soul shards", "158,66,230", "209,128,255"),
         ("Arrows", "199,184,56", "240,224,97"), ("Bullets", "199,148,56", "235,189,92"), ("Reagents", "36,184,140", "107,234,194"), ("Keys", "235,173,36", "255,214,87")]
C["10_bags"] = card("bg_lodge", DARK, head("Every kind of bag in its own color",
    "Profession bags have their own part of the window and their own count of free slots, so you always know the space you really have.", 1600)
    + '<div class=abs style="left:96px;top:410px;width:1728px;display:grid;grid-template-columns:repeat(10,1fr)">'
    + "".join('<div style="text-align:center"><span class=sl style="width:124px;height:124px;background-image:url(slot_empty.png);box-shadow:inset 0 0 0 200px rgba(%s,.36),0 0 0 3px rgb(%s),0 8px 22px #000b"></span>'
              '<div class=lab style="margin-top:16px;color:rgb(%s)">%s</div></div>' % (w, r, r, n) for n, w, r in TONES)
    + '</div><div class=abs style="left:96px;top:664px;width:1728px"><img class=shot src=enchanting.png style="width:1500px;margin:0 auto"><div class=lab style="width:1500px;margin:22px auto 0">An Enchanting Bag, apart from the rest of the bank</div></div>' + NOTE)

JUNK = [("At the vendor", "Gray items are sold and your gear is repaired as the window opens. Both off until you want them.",
         sl("gray1", 156) + sl("gray2", 156) + sl("gray3", 156)),
        ("Bags full?", "<b class=q style='font-weight:400'>Del Junk</b> deletes your cheapest gray item, one for each click, never above your price limit.",
         sl("gray3", 156, X % "#ff4040", "red")),
        ("While you loot", "Smart Loot leaves cheap gray items in the corpse. Shift takes everything. Off until you want it.",
         sl("silk", 156, "<u>3</u>") + sl("gray2", 156, "", "dimmed") + sl("gray1", 156, "", "dimmed"))]
C["11_junk"] = card("bg_mesa", ALL, head("Junk takes care of itself", "You set the price limit, from 0 copper to 10 silver or any amount. Only gray items are touched, never a quest item.")
    + '<div class="abs row" style="left:96px;top:460px;width:1728px;justify-content:space-between;align-items:flex-start">'
    + "".join('<div style="width:510px"><div class=row style="gap:16px">%s</div><div class=h2 style="margin-top:34px">%s</div><div class=lab style="margin-top:12px;font-size:32px">%s</div></div>' % (i, t, s) for t, s, i in JUNK)
    + '</div>' + NOTE)

C["12_settings"] = card("bg_coast", ALL, head("Yours in a minute", "Tick what you want. 6 to 16 columns, English or Turkish, and a key for the bags, the bank, the mail, the search and the sort.", 1600)
    + '''<div class=abs style="left:96px;top:460px;width:840px"><img class=shot src=set_bags.png style="width:840px"><div class=lab style="margin-top:28px;font-size:34px">What the bags and the tooltips show</div></div>
<div class=abs style="left:984px;top:460px;width:840px"><img class=shot src=set_vendor.png style="width:840px"><div class=lab style="margin-top:28px;font-size:34px">Sorting, the vendor and loot</div></div>''')

render(C)

# Edge now and then leaves a strip of the background undrawn along the bottom: such a card is made again.
for n in C:
    for _ in range(4):
        with Image.open(os.path.join(ROOT, "media", "gallery", n + ".jpg")) as im:
            strip = im.convert("L").crop((40, 1030, 1400, 1070)).getextrema()
        if strip[1] - strip[0] > 6:
            break
        print("again: " + n)
        sys.argv[1:] = [n]
        render(C)
