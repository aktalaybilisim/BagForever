"""docs/curseforge.md as it will look on CurseForge, in one HTML file with the pictures inside, to show the user before
anything is pushed: python tools/gallery/preview.py [file.md] -> .release/curseforge-preview.html (git-ignored).

Knows only what these pages use: headings, bullets, numbered lists, tables, bold, code, links, pictures, ---.
"""
import base64
import html
import io
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "docs", "curseforge.md")
OUT = os.path.join(ROOT, ".release", "curseforge-preview.html")
CSS = """body{background:#1b1b1f;color:#dcdce0;font:16px/1.6 Segoe UI,sans-serif;max-width:820px;margin:32px auto;padding:0 20px}
img{width:100%;border-radius:6px}h2{color:#fff;font-size:26px;margin:40px 0 12px}h3{color:#fff;margin:28px 0 8px}b{color:#fff}
a{color:#f48a4a}code{background:#2c2c33;padding:1px 6px;border-radius:4px}table{border-collapse:collapse;width:100%}
td,th{border:1px solid #3a3a42;padding:6px 10px;text-align:left}hr{border:0;border-top:1px solid #3a3a42;margin:48px 0}"""


def picture(m):
    path = os.path.join(ROOT, *m.group(2).split("/main/")[-1].split("/"))  # the file here: it may not be pushed yet
    with open(path, "rb") as f:
        return '<img alt="%s" src="data:image/%s;base64,%s">' % (m.group(1), "gif" if path.endswith(".gif") else "jpeg", base64.b64encode(f.read()).decode())


def inline(t):
    t = html.escape(t, quote=False)
    t = re.sub(r"!\[([^\]]*)\]\(([^)]*)\)", picture, t)
    t = re.sub(r"\[([^\]]*)\]\(([^)]*)\)", r'<a href="\2">\1</a>', t)
    t = re.sub(r"`([^`]*)`", r"<code>\1</code>", t)
    return re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", t, flags=re.S)


def cells(line, tag):
    return "<tr>%s</tr>" % "".join("<%s>%s</%s>" % (tag, inline(c.strip()), tag) for c in line.strip("|").split("|"))


def block(b):
    if b == "---":
        return "<hr>"
    if b.startswith("#"):
        n = len(b.split()[0])
        return "<h%d>%s</h%d>" % (n, inline(b[n + 1:]), n)
    if b.startswith("|"):
        lines = b.split("\n")
        return "<table>%s%s</table>" % (cells(lines[0], "th"), "".join(cells(l, "td") for l in lines[2:]))
    if re.match(r"- |\d+\. ", b):
        tag = "ul" if b[0] == "-" else "ol"
        items = re.split(r"(?:^|\n)(?:- |\d+\. )", b)[1:]
        return "<%s>%s</%s>" % (tag, "".join("<li>%s</li>" % inline(re.sub(r"\n\s+", " ", i)) for i in items), tag)
    return "<p>%s</p>" % inline(b)


with io.open(SRC, encoding="utf-8") as f:
    text = f.read()
text = text[text.index("**"):]  # the title and summary lines above are not part of the description
os.makedirs(os.path.dirname(OUT), exist_ok=True)
with io.open(OUT, "w", encoding="utf-8", newline="\n") as f:
    f.write("<!doctype html><html lang=en><meta charset=utf-8><title>CurseForge page preview</title><style>%s</style>%s" % (
        CSS, "".join(block(b.strip("\n")) for b in re.split(r"\n\s*\n", text) if b.strip())))
print(OUT)
