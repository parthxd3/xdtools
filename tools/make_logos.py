#!/usr/bin/env python3
"""Draws the XDTools logos: one icon per app and the launcher's own mark and wordmark.

Usage: python -I make_logos.py <xdcraft-root> [--resvg <path-to-resvg>] [--only <app-id> ...] [--sheet <out.svg>]

Every logo is original XDTools artwork, described below as SVG and rendered with resvg
(cargo install resvg). The script rewrites, in place:

  * apps/<app>/assets/app-icon/**: every .png at its own pixel size, every .ico, .icns and .svg
  * the few icons apps keep elsewhere (web favicons, xdbox's assets/xdbox-icon*.png)
  * launcher/assets/app-icon/**, launcher/assets/logo-parts/*.svg, launcher/assets/nightly-icons/*.png
  * launcher/docs/brand/* and the copy in apps/xdslides/docs/brand/
  * launcher/catalog/launcher-app-icons, launcher-nightly-icons and the icon lines of
    launcher-catalog.toml (sign it again afterwards with tools/sign-catalog.mjs)

Files whose path contains "nightly" get the dark developer-build tile.
"""
import colorsys
import hashlib
import math
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile

# ---------------------------------------------------------------------------------------------
# Artwork. Everything is drawn on a 1024 x 1024 canvas. In a glyph, {w} is the glyph colour and
# {d} is the "ink" used for details that sit on top of a {w} shape.
# ---------------------------------------------------------------------------------------------


def star(cx, cy, outer, inner, points=5, turn=-90.0):
    out = []
    for i in range(points * 2):
        r = outer if i % 2 == 0 else inner
        a = math.radians(turn + i * 180.0 / points)
        out.append(f"{cx + r * math.cos(a):.1f},{cy + r * math.sin(a):.1f}")
    return "M" + " L".join(out) + " Z"


SPARK = "M0,-260 C20,-80 80,-20 260,0 C80,20 20,80 0,260 C-20,80 -80,20 -260,0 C-80,-20 -20,-80 0,-260 Z"

GLYPHS = {
    # A framed picture: sun and hills.
    "xdphoto": """
<rect x="264" y="304" width="496" height="416" rx="84" fill="none" stroke="{w}" stroke-width="56"/>
<circle cx="408" cy="436" r="46" fill="{w}"/>
<path d="M338,664 L456,532 L544,622 L612,560 L690,664 Z" fill="{w}" stroke="{w}" stroke-width="28" stroke-linejoin="round"/>""",
    # A Bezier curve between two anchor points, with its handles.
    "xdvector": """
<g stroke="{w}" stroke-opacity=".55" stroke-width="22" stroke-linecap="round"><path d="M300,700 V452"/><path d="M724,324 V572"/></g>
<circle cx="300" cy="452" r="34" fill="{w}" fill-opacity=".55"/><circle cx="724" cy="572" r="34" fill="{w}" fill-opacity=".55"/>
<path d="M300,700 C300,380 724,644 724,324" fill="none" stroke="{w}" stroke-width="56" stroke-linecap="round"/>
<rect x="246" y="646" width="108" height="108" rx="24" fill="{w}"/><rect x="670" y="270" width="108" height="108" rx="24" fill="{w}"/>""",
    # A stack of clips with a play button.
    "xdfilm": """
<rect x="312" y="268" width="400" height="120" rx="48" fill="{w}" fill-opacity=".45"/>
<path fill="{w}" fill-rule="evenodd" d="M324,340 H700 a72,72 0 0 1 72,72 V668 a72,72 0 0 1 -72,72 H324 a72,72 0 0 1 -72,-72 V412 a72,72 0 0 1 72,-72 Z M462,452 V628 a14,14 0 0 0 21,12 L636,552 a14,14 0 0 0 0,-24 L483,440 a14,14 0 0 0 -21,12 Z"/>""",
    # An exposure dial: half light, half shadow.
    "xdlight": """
<circle cx="512" cy="512" r="212" fill="none" stroke="{w}" stroke-width="56"/>
<path d="M512,392 A120,120 0 0 1 512,632 Z" fill="{w}"/>
<path d="M512,392 A120,120 0 0 0 512,632 Z" fill="{w}" fill-opacity=".4"/>""",
    # A page with a folded corner.
    "xdpdf": """
<path d="M356,272 H600 L708,380 V752 H356 Z" fill="{w}" stroke="{w}" stroke-width="48" stroke-linejoin="round"/>
<path d="M596,256 V392 H732 Z" fill="{d}" fill-opacity=".28"/>
<g stroke="{d}" stroke-width="40" stroke-linecap="round"><path d="M420,492 H644"/><path d="M420,580 H644"/><path d="M420,668 H556"/></g>""",
    # Sparks.
    "xdeffects": f"""
<path transform="translate(476,548)" d="{SPARK}" fill="{{w}}"/>
<path transform="translate(724,300) scale(.36)" d="{SPARK}" fill="{{w}}" fill-opacity=".6"/>""",
    # A ball and the frames it passed through.
    "xdanimate": """
<circle cx="322" cy="676" r="58" fill="{w}" fill-opacity=".3"/>
<circle cx="430" cy="540" r="84" fill="{w}" fill-opacity=".55"/>
<circle cx="610" cy="420" r="142" fill="{w}"/>""",
    # A page grid: a headline, a column and two frames.
    "xdlayout": """
<rect x="272" y="272" width="480" height="150" rx="40" fill="{w}"/>
<rect x="272" y="462" width="220" height="290" rx="40" fill="{w}"/>
<rect x="532" y="462" width="220" height="125" rx="40" fill="{w}" fill-opacity=".5"/>
<rect x="532" y="627" width="220" height="125" rx="40" fill="{w}" fill-opacity=".5"/>""",
    # A screen with a button and a pointer.
    "xdinterface": """
<rect x="252" y="292" width="520" height="420" rx="84" fill="none" stroke="{w}" stroke-width="52"/>
<rect x="330" y="372" width="230" height="92" rx="46" fill="{w}" fill-opacity=".55"/>
<path d="M548,508 V744 L612,686 L658,786 L716,760 L670,662 L756,654 Z" fill="{w}" stroke="{d}" stroke-width="22" stroke-linejoin="round"/>""",
    # A pencil on its line.
    "xdwriter": """
<path d="M392,764 H744" stroke="{w}" stroke-opacity=".5" stroke-width="52" stroke-linecap="round"/>
<g transform="rotate(45 512 512)">
<rect x="450" y="212" width="124" height="96" rx="30" fill="{w}" fill-opacity=".55"/>
<path d="M450,340 H574 V672 L512,800 L450,672 Z" fill="{w}" stroke="{w}" stroke-width="20" stroke-linejoin="round"/>
</g>""",
    # A waveform.
    "xdaudio": """
<g stroke="{w}" stroke-width="68" stroke-linecap="round">
<path d="M288,462 V562" stroke-opacity=".55"/><path d="M400,372 V652"/><path d="M512,282 V742"/><path d="M624,402 V622"/><path d="M736,462 V562" stroke-opacity=".55"/>
</g>""",
    # A screen on a stand, showing a chart.
    "xdslides": """
<g stroke="{w}" stroke-opacity=".55" stroke-width="48" stroke-linecap="round"><path d="M512,640 V752"/><path d="M400,764 H624"/></g>
<rect x="252" y="272" width="520" height="368" rx="64" fill="{w}"/>
<g fill="{d}"><rect x="352" y="476" width="72" height="92" rx="18"/><rect x="476" y="412" width="72" height="156" rx="18"/><rect x="600" y="348" width="72" height="220" rx="18"/></g>""",
    # A solid, as drafted.
    "xdcad": """
<path d="M512,262 L728,387 L512,512 L296,387 Z" fill="{w}" fill-opacity=".5"/>
<g fill="none" stroke="{w}" stroke-width="50" stroke-linejoin="round" stroke-linecap="round">
<path d="M512,262 L728,387 V637 L512,762 L296,637 V387 Z"/><path d="M296,387 L512,512 L728,387"/><path d="M512,512 V762"/></g>""",
    # A table with a header row.
    "xdsheets": """
<rect x="262" y="292" width="500" height="440" rx="76" fill="none" stroke="{w}" stroke-width="52"/>
<path d="M262,438 V368 a76,76 0 0 1 76,-76 H686 a76,76 0 0 1 76,76 V438 Z" fill="{w}"/>
<g stroke="{w}" stroke-width="40"><path d="M432,438 V732"/><path d="M262,585 H762"/></g>""",
    # A ball wearing a checker texture.
    "xdtexture": """
<circle cx="512" cy="512" r="236" fill="{w}" fill-opacity=".4"/>
<path d="M512,512 V276 A236,236 0 0 0 276,512 Z" fill="{w}"/>
<path d="M512,512 V748 A236,236 0 0 0 748,512 Z" fill="{w}"/>""",
    # Two nodes and the wire between them.
    "xdmaterial": """
<path d="M452,384 C572,384 452,640 572,640" fill="none" stroke="{w}" stroke-opacity=".6" stroke-width="44" stroke-linecap="round"/>
<rect x="244" y="296" width="216" height="176" rx="48" fill="{w}"/>
<rect x="564" y="552" width="216" height="176" rx="48" fill="{w}"/>
<rect x="596" y="296" width="184" height="112" rx="44" fill="{w}" fill-opacity=".45"/>""",
    # A lens over a spark.
    "xdanything": f"""
<circle cx="464" cy="464" r="176" fill="none" stroke="{{w}}" stroke-width="60"/>
<path d="M600,600 L748,748" stroke="{{w}}" stroke-width="76" stroke-linecap="round"/>
<path transform="translate(464,464) scale(.4)" d="{SPARK}" fill="{{w}}" fill-opacity=".7"/>""",
    # A shape and its cut line.
    "xdstencil": f"""
<rect x="266" y="266" width="492" height="492" rx="110" fill="none" stroke="{{w}}" stroke-opacity=".6" stroke-width="40" stroke-linecap="round" stroke-dasharray="64 62"/>
<path d="{star(512, 524, 168, 78)}" fill="{{w}}" stroke="{{w}}" stroke-width="30" stroke-linejoin="round"/>""",
    # Drum pads, a pattern lit.
    "xdbeats": "".join(
        f'\n<rect x="{272 + 168 * c}" y="{272 + 168 * r}" width="144" height="144" rx="40" fill="{{w}}"'
        + ("" if (r, c) in ((0, 0), (1, 1), (0, 2), (2, 1), (2, 2)) else ' fill-opacity=".38"')
        + "/>"
        for r in range(3)
        for c in range(3)
    ),
    # A machine running inside another.
    "xdbox": """
<rect x="252" y="272" width="400" height="340" rx="68" fill="{w}" fill-opacity=".45"/>
<rect x="372" y="412" width="400" height="340" rx="68" fill="{w}"/>
<g fill="{d}"><circle cx="446" cy="482" r="19"/><circle cx="504" cy="482" r="19"/><circle cx="562" cy="482" r="19"/></g>""",
}

# The launcher's XD mark: an X whose rising stroke carries on into the bowl of a D.
MARK_FALL = "M232,272 L552,752"
MARK_RISE = "M232,752 L552,272 A240,240 0 0 1 552,752"
MARK_STROKE = 104
MARK_BOX = "166 166 692 692"  # the mark alone, square, with a little air


def mark(color, fall_opacity=0.55, extra=""):
    return (
        f'<g fill="none" stroke="{color}" stroke-width="{MARK_STROKE}" stroke-linecap="round" stroke-linejoin="round"{extra}>'
        f'<path d="{MARK_FALL}" stroke-opacity="{fall_opacity}"/><path d="{MARK_RISE}"/></g>'
    )


GLYPHS["xdtools-launcher"] = '\n<g transform="translate(512 512) scale(.9) translate(-512 -512)">' + mark("{w}") + "</g>"

# Colours as the launcher catalog has them (the tile is shaded from these).
COLORS = {
    "xdtools-launcher": (78, 123, 251),
    "xdphoto": (47, 123, 245), "xdvector": (232, 87, 63), "xdfilm": (139, 92, 246), "xdlight": (242, 165, 22),
    "xdpdf": (232, 32, 79), "xdeffects": (224, 54, 143), "xdanimate": (218, 198, 4), "xdlayout": (123, 181, 28),
    "xdinterface": (2, 218, 150), "xdwriter": (63, 95, 224), "xdaudio": (31, 165, 201), "xdslides": (240, 122, 30),
    "xdcad": (62, 166, 232), "xdsheets": (31, 157, 85), "xdtexture": (194, 103, 43), "xdmaterial": (23, 138, 156),
    "xdanything": (78, 123, 251), "xdstencil": (112, 35, 135), "xdbeats": (138, 77, 234), "xdbox": (0, 105, 245),
}
# Tiles too light for a white glyph to read on: these carry a dark one.
DARK_GLYPH = {"xdanimate"}
NAMES = {
    "xdtools-launcher": "XDTools Launcher", "xdphoto": "XD Photo", "xdvector": "XD Vector", "xdfilm": "XD Film",
    "xdlight": "XD Light", "xdpdf": "XD PDF", "xdeffects": "XD Effects", "xdanimate": "XD Animate", "xdlayout": "XD Layout",
    "xdinterface": "XD Interface", "xdwriter": "XD Writer", "xdaudio": "XD Audio", "xdslides": "XD Slides", "xdcad": "XD CAD",
    "xdsheets": "XD Sheets", "xdtexture": "XD Texture", "xdmaterial": "XD Material", "xdanything": "XD Anything",
    "xdstencil": "XD Stencil", "xdbeats": "XD Beats", "xdbox": "XD Box",
}
APPS = [a for a in GLYPHS if a != "xdtools-launcher"]


def hexc(rgb):
    return "#%02x%02x%02x" % tuple(max(0, min(255, round(c))) for c in rgb)


def luminance(rgb):
    def lin(c):
        c /= 255.0
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (lin(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def shade(rgb, hue=0.0, light=1.0, sat=1.0):
    h, l, s = colorsys.rgb_to_hls(*(c / 255.0 for c in rgb))
    r, g, b = colorsys.hls_to_rgb((h + hue / 360.0) % 1.0, max(0.0, min(1.0, l * light)), max(0.0, min(1.0, s * sat)))
    return (r * 255, g * 255, b * 255)


def palette(app, nightly):
    base = COLORS[app]
    # A white glyph has to read on the tile: bring very light colours down first.
    while app not in DARK_GLYPH and luminance(base) > 0.36:
        base = shade(base, light=0.97)
    top, bottom = shade(base, hue=12, light=1.14), shade(base, hue=-12, light=0.8, sat=1.1)
    if nightly:
        ink = shade(base, light=0.2, sat=0.55)
        glyph = shade(COLORS[app], light=1.25) if luminance(COLORS[app]) < 0.25 else COLORS[app]
        return {"top": hexc(shade(base, light=0.34, sat=0.6)), "bottom": hexc(shade(base, light=0.13, sat=0.6)), "w": hexc(glyph),
                "d": hexc(ink), "ring": hexc(glyph)}
    if app in DARK_GLYPH:
        return {"top": hexc(top), "bottom": hexc(bottom), "w": hexc(shade(base, light=0.2, sat=0.7)), "d": hexc(top), "ring": None}
    return {"top": hexc(top), "bottom": hexc(bottom), "w": "#ffffff", "d": hexc(shade(base, hue=-12, light=0.62)), "ring": None}


def icon_svg(app, nightly=False, inset=56, small=False, title=True):
    """The app's tile. `inset` is the transparent margin on the 1024 canvas (100 for Apple's grid)."""
    p = palette(app, nightly)
    side = 1024 - 2 * inset
    rx = side * 0.225
    grow = 1.12 if small else 1.0
    k = side / 912.0 * grow
    body = GLYPHS[app].format(w=p["w"], d=p["d"])
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" role="img" aria-label="{NAMES[app]}">',
        f"<title>{NAMES[app]}</title>" if title else "",
        "<defs>",
        f'<linearGradient id="t" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{p["top"]}"/><stop offset="1" stop-color="{p["bottom"]}"/></linearGradient>',
        '<radialGradient id="g" cx=".22" cy=".1" r=".9"><stop offset="0" stop-color="#fff" stop-opacity=".3"/><stop offset=".6" stop-color="#fff" stop-opacity="0"/></radialGradient>',
        "</defs>",
        f'<rect x="{inset}" y="{inset}" width="{side}" height="{side}" rx="{rx:.1f}" fill="url(#t)"/>',
    ]
    if not small:
        parts.append(f'<rect x="{inset}" y="{inset}" width="{side}" height="{side}" rx="{rx:.1f}" fill="url(#g)"/>')
    if p["ring"]:
        w = 20 if small else 12
        parts.append(
            f'<rect x="{inset + w / 2}" y="{inset + w / 2}" width="{side - w}" height="{side - w}" rx="{rx - w / 2:.1f}" fill="none" stroke="{p["ring"]}" stroke-opacity=".55" stroke-width="{w}"/>'
        )
    parts.append(f'<g transform="translate(512 512) scale({k:.4f}) translate(-512 -512)">{body}\n</g>')
    parts.append("</svg>")
    return "\n".join(x for x in parts if x) + "\n"


def document_svg(app):
    """A file-type icon: a sheet of paper carrying the app's tile."""
    inner = icon_svg(app, inset=56, title=False)
    inner = inner[inner.index(">") + 1: inner.rindex("</svg>")].replace('id="t"', 'id="dt"').replace("url(#t)", "url(#dt)").replace('id="g"', 'id="dg"').replace("url(#g)", "url(#dg)")
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" role="img" aria-label="{NAMES[app]} document"><title>{NAMES[app]} document</title>\n'
        '<path d="M236,64 H632 L836,268 V880 a80,80 0 0 1 -80,80 H236 a80,80 0 0 1 -80,-80 V144 a80,80 0 0 1 80,-80 Z" fill="#f4f5f7" stroke="#c9ced6" stroke-width="12"/>\n'
        '<path d="M632,64 V208 a60,60 0 0 0 60,60 H836 Z" fill="#c9ced6"/>\n'
        f'<g transform="translate(240 392) scale(.5)">{inner}</g>\n</svg>\n'
    )


def mark_svg(color, box=MARK_BOX):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{box}" role="img" aria-label="XDTools">\n  <title>XDTools</title>\n  {mark(color)}\n</svg>\n'
    )


# The wordmark: the mark, then XDTOOLS in a wide geometric cut, 100 units tall, in the view box
# the launcher's header already lays out (crates/ui-egui/src/icons.rs, XDTOOLS_LOGO_ASPECT).
WORD_BOX = "-4 -4 1038.05 108"
WORD_MARK = f'<g transform="scale({100 / 668:.5f}) translate(-178 -178)">{{mark}}</g>'


def word_letters(color):
    s = f'fill="none" stroke="{color}" stroke-width="24"'
    x, out = 160.0, []

    def put(width, body):
        nonlocal x
        out.append(f'<g transform="translate({x:g} 0)">{body}</g>')
        x += width + 34

    put(104, f'<path fill="{color}" d="M0,0 H30 L104,100 H74 Z M74,0 H104 L30,100 H0 Z"/>')
    put(100, f'<path {s} d="M12,12 H50 A38,38 0 0 1 50,88 H12 Z"/>')
    put(96, f'<path fill="{color}" d="M0,0 H96 V24 H60 V100 H36 V24 H0 Z"/>')
    put(100, f'<circle {s} cx="50" cy="50" r="38"/>')
    put(100, f'<circle {s} cx="50" cy="50" r="38"/>')
    put(80, f'<path fill="{color}" d="M0,0 H24 V76 H80 V100 H0 Z"/>')
    put(86, f'<path {s} d="M80,12 H31 A19,19 0 0 0 31,50 H55 A19,19 0 0 1 55,88 H6"/>')
    return "".join(out)


def word_svg(color, a=True, letters=True):
    body = ""
    if a:
        body += "\n    " + WORD_MARK.format(mark=mark(color))
    if letters:
        body += "\n    " + word_letters(color)
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{WORD_BOX}" role="img" aria-label="XDTools">\n  <title>XDTools</title>\n  <g>{body}\n  </g>\n</svg>\n'


# ---------------------------------------------------------------------------------------------
# Rendering and packing
# ---------------------------------------------------------------------------------------------


class Renderer:
    def __init__(self, resvg):
        self.resvg = resvg
        self.tmp = tempfile.mkdtemp(prefix="xdlogos-")
        self.cache = {}

    def png(self, svg, width, height=None):
        height = height or width
        key = (hashlib.sha256(svg.encode()).hexdigest(), width, height)
        if key not in self.cache:
            src = os.path.join(self.tmp, key[0][:24] + ".svg")
            if not os.path.exists(src):
                with open(src, "w", encoding="utf-8", newline="\n") as f:
                    f.write(svg)
            dst = os.path.join(self.tmp, f"{key[0][:24]}-{width}x{height}.png")
            subprocess.run([self.resvg, "-w", str(width), "-h", str(height), src, dst], check=True, stdin=subprocess.DEVNULL)
            with open(dst, "rb") as f:
                self.cache[key] = f.read()
        return self.cache[key]

    def close(self):
        shutil.rmtree(self.tmp, ignore_errors=True)


def png_size(path):
    with open(path, "rb") as f:
        head = f.read(24)
    return struct.unpack(">II", head[16:24])


def write(path, data):
    mode, kw = ("wb", {}) if isinstance(data, bytes) else ("w", {"encoding": "utf-8", "newline": "\n"})
    with open(path, mode, **kw) as f:
        f.write(data)


def ico(images):
    """A Windows .ico of PNG pictures: `images` is [(size, png bytes)]."""
    head = struct.pack("<HHH", 0, 1, len(images))
    offset = 6 + 16 * len(images)
    entries, blobs = b"", b""
    for size, data in images:
        dim = 0 if size >= 256 else size
        entries += struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(data), offset)
        offset += len(data)
        blobs += data
    return head + entries + blobs


def icns(images):
    """A macOS .icns of PNG pictures: `images` is {size: png bytes} for 16..1024."""
    kinds = [(b"icp4", 16), (b"icp5", 32), (b"icp6", 64), (b"ic07", 128), (b"ic08", 256), (b"ic09", 512), (b"ic10", 1024),
             (b"ic11", 32), (b"ic12", 64), (b"ic13", 256), (b"ic14", 512)]
    body = b"".join(kind + struct.pack(">I", len(images[size]) + 8) + images[size] for kind, size in kinds)
    return b"icns" + struct.pack(">I", len(body) + 8) + body


class Painter:
    def __init__(self, renderer):
        self.r = renderer
        self.count = 0

    def variant(self, app, rel, size=1024):
        """Which drawing the file at `rel` gets, from its name and pixel size."""
        low = rel.lower().replace("\\", "/")
        nightly = "nightly" in low
        apple = any(t in low for t in ("macos", "1024", "padded")) or low.endswith(".icns")
        small = "small" in low or size <= 32
        return icon_svg(app, nightly=nightly, inset=100 if apple else (40 if small else 56), small=small)

    def file(self, app, path, rel):
        ext = os.path.splitext(path)[1].lower()
        if ext == ".png":
            w, h = png_size(path)
            write(path, self.r.png(self.variant(app, rel, min(w, h)), w, h))
        elif ext == ".ico":
            sizes = (16, 20, 24, 32, 40, 48, 64, 128, 256)
            if "document" in rel.lower():
                write(path, ico([(n, self.r.png(document_svg(app), n)) for n in sizes]))
            else:
                write(path, ico([(n, self.r.png(self.variant(app, rel, n), n)) for n in sizes]))
        elif ext == ".icns":
            write(path, icns({n: self.r.png(self.variant(app, rel, n), n) for n in (16, 32, 64, 128, 256, 512, 1024)}))
        elif ext == ".svg":
            write(path, document_svg(app) if "document" in rel.lower() else self.variant(app, rel))
        else:
            return
        self.count += 1

    def tree(self, app, root):
        for folder, _, names in os.walk(root):
            for name in names:
                path = os.path.join(folder, name)
                self.file(app, path, os.path.relpath(path, root))


# Icons that apps keep outside assets/app-icon.
EXTRA = {
    "xdbeats": ["apps/xdbeats-web/favicon.svg"],
    "xdeffects": ["apps/xdeffects-web/web/favicon.svg"],
    "xdfilm": ["apps/xdfilm-web/web/favicon.png"],
    "xdbox": ["assets/xdbox-icon.png", "assets/xdbox-icon-macos.png", "assets/xdbox-icon-nightly.png", "assets/xdbox-icon-nightly-macos.png"],
}


def sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def brand(r, folder):
    """The mark and wordmark files of a docs/brand folder."""
    blue, black, white = hexc(COLORS["xdtools-launcher"]), "#0b0b0c", "#f2f1ee"
    files = {
        "xdtools-mark.svg": mark_svg(blue), "xdtools-mark-black.svg": mark_svg(black),
        "xdtools-logo.svg": word_svg(black), "xdtools-logo-white.svg": word_svg(white),
    }
    n = 0
    for name, svg in files.items():
        if os.path.exists(os.path.join(folder, name)):
            write(os.path.join(folder, name), svg)
            n += 1
    for name, svg in (("xdtools-mark.png", files["xdtools-mark.svg"]), ("xdtools-mark-64.png", files["xdtools-mark.svg"]),
                      ("xdtools-mark-black.png", files["xdtools-mark-black.svg"]), ("xdtools-mark-black-44.png", files["xdtools-mark-black.svg"]),
                      ("xdtools-logo.png", files["xdtools-logo.svg"]), ("xdtools-logo-white.png", files["xdtools-logo-white.svg"])):
        path = os.path.join(folder, name)
        if os.path.exists(path):
            write(path, r.png(svg, *png_size(path)))
            n += 1
    return n


def catalog(root, apps):
    """Copies each app's 128 px and developer-build icons into the catalog and points the catalog at them."""
    out = os.path.join(root, "launcher", "catalog")
    toml_path = os.path.join(out, "launcher-catalog.toml")
    with open(toml_path, encoding="utf-8", newline="") as f:
        text = f.read()
    for app in apps:
        icon_dir = os.path.join(root, "apps", app, "assets", "app-icon")
        for sub, src, key in (("launcher-app-icons", os.path.join(icon_dir, "hicolor", "128x128", "apps", f"io.xdtools.{app}.png"), "icon"),
                              ("launcher-nightly-icons", os.path.join(icon_dir, f"{app}-nightly.png"), "nightly_icon")):
            if not os.path.isfile(src) or f'{key}_url = "https://xdtools.invalid/{sub}/{app}-' not in text:
                continue
            for old in os.listdir(os.path.join(out, sub)):
                if re.fullmatch(re.escape(app) + r"-[0-9a-f]{64}\.png", old):
                    os.remove(os.path.join(out, sub, old))
            digest = sha(src)
            shutil.copyfile(src, os.path.join(out, sub, f"{app}-{digest}.png"))
            url = re.compile(rf'({key}_url = "https://xdtools\.invalid/{sub}/{re.escape(app)}-)[0-9a-f]{{64}}(\.png"\r?\n{key}_sha256 = ")[0-9a-f]{{64}}(")')
            text, hits = url.subn(lambda m: m.group(1) + digest + m.group(2) + digest + m.group(3), text)
            if hits != 1:
                raise SystemExit(f"{app}: expected one {key} entry in the catalog, found {hits}")
    with open(toml_path, "w", encoding="utf-8", newline="") as f:
        f.write(text)


def sheet(r, path):
    """One picture of the whole set, for looking at."""
    ids = ["xdtools-launcher"] + APPS
    cols, cell = 7, 300
    rows = math.ceil(len(ids) / cols)
    w, h = cols * cell + 60, rows * 2 * cell + 60 + 330
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 {w} {h}" width="{w}" height="{h}">',
           f'<rect width="{w}" height="{h / 2}" fill="#f3f4f6"/><rect y="{h / 2}" width="{w}" height="{h / 2}" fill="#15161a"/>']
    import base64
    def img(svg, x, y, s):
        data = base64.b64encode(r.png(svg, s)).decode()
        return f'<image x="{x}" y="{y}" width="{s}" height="{s}" xlink:href="data:image/png;base64,{data}"/>'
    for half, nightly in ((0, False), (1, True)):
        for i, app in enumerate(ids):
            x, y = 30 + (i % cols) * cell, 30 + (i // cols) * cell + half * (h / 2)
            out.append(img(icon_svg(app, nightly=nightly), x + 30, y + 10, 240))
            out.append(img(icon_svg(app, nightly=nightly, inset=40, small=True), x + 30, y + 256, 32))
            out.append(img(icon_svg(app, nightly=nightly, inset=40, small=True), x + 72, y + 264, 16))
            out.append(f'<text x="{x + 104}" y="{y + 280}" font-family="Segoe UI, Arial, sans-serif" font-size="20" fill="{"#9aa0aa" if nightly else "#444"}">{NAMES[app]}</text>')
        wy = half * (h / 2) + rows * cell + 60
        logo = word_svg("#f2f1ee" if nightly else "#0b0b0c")
        data = base64.b64encode(r.png(logo, 1038 * 2, 108 * 2)).decode()
        out.append(f'<image x="60" y="{wy}" width="1038" height="108" xlink:href="data:image/png;base64,{data}"/>')
        out.append(img(mark_svg(hexc(COLORS["xdtools-launcher"])), 1200, wy - 20, 150))
        out.append(img(mark_svg("#f2f1ee" if nightly else "#0b0b0c"), 1400, wy - 20, 150))
    out.append("</svg>")
    svg = "\n".join(out)
    write(path, svg)
    write(os.path.splitext(path)[0] + ".png", r.png(svg, w, int(h)))


def main():
    args = sys.argv[1:]
    if not args or args[0].startswith("-"):
        sys.exit(__doc__)
    root = os.path.abspath(args[0])
    resvg, only, sheet_path = shutil.which("resvg") or os.path.join(os.path.expanduser("~"), ".xdtools", "tools", "bin", "resvg.exe"), [], None
    i = 1
    while i < len(args):
        if args[i] == "--resvg":
            resvg = args[i + 1]; i += 2
        elif args[i] == "--sheet":
            sheet_path = args[i + 1]; i += 2
        elif args[i] == "--only":
            i += 1
            while i < len(args) and not args[i].startswith("--"):
                only.append(args[i]); i += 1
        else:
            sys.exit(__doc__)
    if not os.path.isfile(resvg):
        sys.exit("resvg was not found. Install it with:  cargo install resvg")
    r = Renderer(resvg)
    try:
        if sheet_path:
            sheet(r, sheet_path)
            print(f"sheet written to {sheet_path}")
            return
        p = Painter(r)
        apps = [a for a in APPS if not only or a in only]
        for app in apps:
            app_dir = os.path.join(root, "apps", app)
            if not os.path.isdir(app_dir):
                print(f"skip {app}: no source tree")
                continue
            before = p.count
            p.tree(app, os.path.join(app_dir, "assets", "app-icon"))
            for rel in EXTRA.get(app, []):
                path = os.path.join(app_dir, *rel.split("/"))
                if os.path.isfile(path):
                    p.file(app, path, rel)
            bundled = os.path.join(root, "launcher", "assets", "nightly-icons", f"{app}.png")
            if os.path.isfile(bundled):
                p.file(app, bundled, "nightly/" + app + ".png")
            print(f"{app}: {p.count - before} files")
        catalog(root, [a for a in apps if os.path.isdir(os.path.join(root, "apps", a))])

        if not only or "xdtools-launcher" in only:
            me, launcher = "xdtools-launcher", os.path.join(root, "launcher")
            before = p.count
            p.tree(me, os.path.join(launcher, "assets", "app-icon"))
            p.file(me, os.path.join(launcher, "assets", "nightly-icons", me + ".png"), "nightly/" + me + ".png")
            parts = os.path.join(launcher, "assets", "logo-parts")
            write(os.path.join(parts, "a.svg"), mark_svg("#ffffff"))
            write(os.path.join(parts, "wordmark-a.svg"), word_svg("#ffffff", letters=False))
            write(os.path.join(parts, "wordmark-letters.svg"), word_svg("#ffffff", a=False))
            n = brand(r, os.path.join(launcher, "docs", "brand")) + brand(r, os.path.join(root, "apps", "xdslides", "docs", "brand"))
            print(f"{me}: {p.count - before + 3 + n} files")
        print("done. Sign the catalog again:  node tools/sign-catalog.mjs <xdcraft-root>")
    finally:
        r.close()


if __name__ == "__main__":
    main()
