"""Find the mage-class-coloured name (#69CCF0) in Bag Forever screenshots, preview the boxes, then blur them.

usage: python hide_name.py detect <in> <preview_out>
           draws numbered red boxes around every mage-coloured word and prints them
       python hide_name.py blur <in> <out> "<keep indexes, e.g. 0,2>" ["x0,y0,x1,y1;x0,y0,x1,y1"]
           blurs the detected boxes whose index is kept, plus any extra boxes given by hand
Open the preview first: not every mage-coloured word is the name, and a name drawn in another colour needs an extra box.
"""
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

TARGET = np.array([105, 204, 240], dtype=np.float32)


def name_boxes(img):
    a = np.asarray(img.convert("RGB")).astype(np.float32)
    norm = np.linalg.norm(a, axis=2) + 1e-6
    cos = (a @ TARGET) / (norm * np.linalg.norm(TARGET))
    bright = a.max(axis=2)
    mask = (cos > 0.985) & (bright > 110)
    # merge letters of one word: dilate horizontally a lot, vertically a little
    m = Image.fromarray((mask * 255).astype(np.uint8))
    m = m.filter(ImageFilter.MaxFilter(3))
    arr = np.asarray(m) > 0
    h, w = arr.shape
    # horizontal closing by run joining (gap <= 7 px)
    joined = arr.copy()
    for y in range(h):
        xs = np.flatnonzero(arr[y])
        if len(xs) < 2:
            continue
        gaps = np.diff(xs)
        for i, g in enumerate(gaps):
            if 1 < g <= 8:
                joined[y, xs[i]:xs[i + 1]] = True
    # connected components (4-neighbour) with a simple flood fill
    seen = np.zeros_like(joined)
    boxes = []
    for y in range(h):
        for x in np.flatnonzero(joined[y] & ~seen[y]):
            if seen[y, x]:
                continue
            stack = [(y, x)]
            seen[y, x] = True
            x0 = x1 = x
            y0 = y1 = y
            n = 0
            while stack:
                cy, cx = stack.pop()
                n += 1
                x0, x1, y0, y1 = min(x0, cx), max(x1, cx), min(y0, cy), max(y1, cy)
                for ny, nx in ((cy + 1, cx), (cy - 1, cx), (cy, cx + 1), (cy, cx - 1)):
                    if 0 <= ny < h and 0 <= nx < w and joined[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        stack.append((ny, nx))
            bw, bh = x1 - x0 + 1, y1 - y0 + 1
            raw = int(mask[y0:y1 + 1, x0:x1 + 1].sum())
            # text: wide-ish, short, thin strokes
            if 6 <= bh <= 24 and bw >= 18 and bw / bh >= 1.8 and raw / (bw * bh) < 0.55:
                boxes.append((x0, y0, x1, y1))
    boxes.sort(key=lambda b: (b[1], b[0]))
    return boxes


def pad(b, img, p=3):
    x0, y0, x1, y1 = b
    return (max(0, x0 - p), max(0, y0 - p), min(img.width, x1 + p + 1), min(img.height, y1 + p + 1))


def detect(src, out):
    img = Image.open(src).convert("RGB")
    boxes = name_boxes(img)
    prev = img.copy()
    d = ImageDraw.Draw(prev)
    for i, b in enumerate(boxes):
        bb = pad(b, img)
        d.rectangle(bb, outline=(255, 0, 0), width=2)
        d.text((bb[2] + 3, bb[1]), str(i), fill=(255, 60, 60))
    prev.save(out)
    print(src, img.size, "boxes:", [(i, b) for i, b in enumerate(boxes)])


def blur(src, out, keep=(), extra=()):
    img = Image.open(src).convert("RGB")
    boxes = [pad(b, img, 4) for i, b in enumerate(name_boxes(img)) if i in keep]
    boxes += [tuple(e) for e in extra]
    for bb in boxes:
        region = img.crop(bb)
        w, h = region.size
        small = region.resize((max(1, w // 6), max(1, h // 6)), Image.BILINEAR)
        region = small.resize((w, h), Image.BILINEAR).filter(ImageFilter.GaussianBlur(3))
        img.paste(region, bb[:2])
    img.save(out)
    print(out, "blurred", len(boxes))


if __name__ == "__main__":
    if sys.argv[1] == "detect":
        detect(sys.argv[2], sys.argv[3])
    else:
        keep = set(int(s) for s in sys.argv[4].split(",") if s.strip()) if len(sys.argv) > 4 else set()
        extra = [tuple(int(v) for v in e.split(",")) for e in sys.argv[5].split(";") if e.strip()] if len(sys.argv) > 5 else []
        blur(sys.argv[2], sys.argv[3], keep, extra)
