#!/usr/bin/env python3
"""Builds the AMS Battery Manager app icon: a flat calm leaf-green tile with the white hand-drawn battery and bolt.

Writes, all from the same numbers (the same way AMS Mic Check does it):
  App/Resources/AppIcon.icon   layered icon (Icon Composer format): blue background, ONE layer (the fan),
                               every glass effect off, same by day and night.
  App/Resources/AppIcon.icns   loose picture on Apple's tile shape (824 px tile on a 1024 canvas, radius 185.4).
  Docs/icon-1024.png           the same picture as a PNG.

Run:  python3 Tools/make-icon.py        (needs Pillow and the Mac's own iconutil)
"""
import json, math, os, shutil, subprocess, tempfile
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

BLUE = (0x3E/255, 0x8E/255, 0x5A/255)   # leaf green #3E8E5A
WHITE = (1.0, 1.0, 1.0)
GLYPH = 0.70            # the fan's 24-unit grid takes this share of the tile's width
STROKE = 1.9
STROKE_SMALL = 2.5      # heavier line for the 64 px and smaller pictures in the .icns
CANVAS, TILE, RADIUS = 1024, 824, 185.4

import math as _m
def _rrect(x, y, w, h, r, n=24):
    pts = []
    for cx, cy, a0 in ((x + w - r, y + r, -90), (x + w - r, y + h - r, 0), (x + r, y + h - r, 90), (x + r, y + r, 180)):
        for i in range(n + 1):
            a = _m.radians(a0 + 90 * i / n)
            pts.append((cx + r * _m.cos(a), cy + r * _m.sin(a)))
    return pts + [pts[0]]

# Battery on its side (24 grid): body, terminal nub (open line), bolt (open zigzag). Same numbers as battery-outline.swift.
SHAPES = [_rrect(2.25, 6, 17, 12, 2.6), [(21.75, 10.2), (21.75, 13.8)],
          [(11.7, 8.9), (8.3, 12.5), (12.7, 11.7), (9.3, 15.3)]]


def rgb8(c):
    return tuple(round(v * 255) for v in c) + (255,)


def colour(c):
    return "srgb:" + ",".join(f"{v:.5f}" for v in c) + ",1.00000"


def write_layered_icon(folder):
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(os.path.join(folder, "Assets"))
    # The layered icon fills whatever it is given, so the line drawing is turned into one filled outline first.
    d = subprocess.run(["swift", os.path.join(ROOT, "Tools", "battery-outline.swift"), str(CANVAS), str(GLYPH), str(STROKE)],
                       check=True, capture_output=True, text=True).stdout.strip()
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{CANVAS}" height="{CANVAS}" viewBox="0 0 {CANVAS} {CANVAS}">'
           f'<path fill="#FFFFFF" fill-rule="nonzero" d="{d}"/></svg>\n')
    with open(os.path.join(folder, "Assets", "battery.svg"), "w") as f:
        f.write(svg)

    def same(c):
        return [{"value": {"solid": colour(c)}}, {"appearance": "dark", "value": {"solid": colour(c)}}]

    doc = {
        "fill-specializations": same(BLUE),
        "groups": [{"layers": [{"fill-specializations": same(WHITE), "glass": False,
                                "image-name": "battery.svg", "name": "Battery"}], "name": "Battery",
                    "blur-material": None, "lighting": "individual",
                    "shadow": {"kind": "none", "opacity": 0}, "specular": False,
                    "translucency": {"enabled": False, "value": 0}}],
        "supported-platforms": {"squares": ["macOS"]},
    }
    with open(os.path.join(folder, "icon.json"), "w") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")


def apple_tile(size, tile, radius, steps=48):
    x0 = y0 = (size - tile) / 2
    x1 = y1 = x0 + tile
    r = radius

    def bez(p0, p1, p2, p3):
        out = []
        for i in range(1, steps + 1):
            t = i / steps
            a, b, c, d = (1 - t) ** 3, 3 * (1 - t) ** 2 * t, 3 * (1 - t) * t * t, t ** 3
            out.append((a * p0[0] + b * p1[0] + c * p2[0] + d * p3[0], a * p0[1] + b * p1[1] + c * p2[1] + d * p3[1]))
        return out

    corner = [(1.528665, 0), (1.088493, 0), (0.868407, 0), (0.631494, 0.074911),
              (0.372824, 0.169060), (0.169060, 0.372824), (0.074911, 0.631494),
              (0, 0.868407), (0, 1.088493), (0, 1.528665)]
    pts = []
    for (cx, cy), (ax, ay), (bx, by) in (((x1, y0), (-1, 0), (0, 1)), ((x1, y1), (0, -1), (-1, 0)),
                                         ((x0, y1), (1, 0), (0, -1)), ((x0, y0), (0, 1), (1, 0))):
        p = [(cx + ax * u * r + bx * v * r, cy + ay * u * r + by * v * r) for u, v in corner]
        pts.append(p[0])
        pts += bez(p[0], p[1], p[2], p[3]) + bez(p[3], p[4], p[5], p[6]) + bez(p[6], p[7], p[8], p[9])
    return pts


def render_flat(stroke, ss=4):
    s = CANVAS * ss
    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).polygon([(x * ss, y * ss) for x, y in apple_tile(CANVAS, TILE, RADIUS)], fill=255)
    tile = Image.new("RGBA", (s, s), rgb8(BLUE))
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    img.paste(tile, (0, 0), mask)

    d = ImageDraw.Draw(img)
    scale = TILE * GLYPH * ss / 24
    ox = oy = s / 2 - 12 * scale
    P = lambda p: (ox + p[0] * scale, oy + p[1] * scale)
    r = stroke * scale / 2
    step = 1.5 * ss
    white = rgb8(WHITE)

    def dab(pt):
        d.ellipse([pt[0] - r, pt[1] - r, pt[0] + r, pt[1] + r], fill=white)

    for poly in SHAPES:
        for (p0, p1) in zip(poly, poly[1:]):
            q0, q1 = P(p0), P(p1)
            n = max(2, int(math.dist(q0, q1) / (step / 2)))
            for i in range(n + 1):
                t = i / n
                dab((q0[0] + (q1[0] - q0[0]) * t, q0[1] + (q1[1] - q0[1]) * t))
    return img.convert("RGBa")


def shrink(master, px):
    return master.reduce(master.width // px).convert("RGBA")


def write_icns(path, img, heavy):
    tmp = tempfile.mkdtemp()
    iconset = os.path.join(tmp, "AppIcon.iconset")
    os.makedirs(iconset)
    for base in (16, 32, 128, 256, 512):
        for mult, suffix in ((1, ""), (2, "@2x")):
            px = base * mult
            shrink(heavy if px <= 64 else img, px).save(os.path.join(iconset, f"icon_{base}x{base}{suffix}.png"))
    subprocess.run(["iconutil", "-c", "icns", iconset, "-o", path], check=True)
    shutil.rmtree(tmp)


if __name__ == "__main__":
    os.makedirs(os.path.join(ROOT, "Docs"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "App", "Resources"), exist_ok=True)
    write_layered_icon(os.path.join(ROOT, "App", "Resources", "AppIcon.icon"))
    img = render_flat(STROKE)
    shrink(img, CANVAS).save(os.path.join(ROOT, "Docs", "icon-1024.png"))
    write_icns(os.path.join(ROOT, "App", "Resources", "AppIcon.icns"), img, render_flat(STROKE_SMALL))
    print("ok")
