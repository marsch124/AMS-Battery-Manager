#!/usr/bin/env python3
"""Makes the pictures of "How it works" from the app's own screen pictures (invented values).

    "<app>" --snapshots /some/folder
    python3 Tools/make-guide-pictures.py /some/folder

Writes App/Resources/Guide/guide-<name>-day.png and -night.png. Needs Pillow.
The panel and Settings are cut into their blocks along the empty bands between them, so a block is
found by its place in the order, not by fixed pixels.
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

shots = Path(sys.argv[1])
out = Path(__file__).resolve().parent.parent / "App" / "Resources" / "Guide"
out.mkdir(parents=True, exist_ok=True)
BLUE = (84, 102, 128)   # slate, the colour of the pages of the app


def blocks(image, least=6):
    """The (top, bottom) of every block: runs of rows that are not plain background."""
    rgb = image.convert("RGB")
    back = rgb.getpixel((2, 2))
    width, height = rgb.size
    pixels = rgb.load()
    found, start = [], None
    for y in range(height):
        plain = all(pixels[x, y] == back for x in range(0, width, 3))
        if not plain and start is None:
            start = y
        if plain and start is not None:
            if y - start >= least:
                found.append((start, y))
            start = None
    if start is not None:
        found.append((start, height))
    return found


def cut(image, pieces, pad=12):
    """The named blocks under each other, on the picture's own background."""
    back = image.convert("RGB").getpixel((2, 2))
    parts = [image.crop((0, top, image.width, bottom)) for top, bottom in pieces]
    height = sum(p.height for p in parts) + pad * (len(parts) + 1)
    sheet = Image.new("RGB", (image.width, height), back)
    y = pad
    for part in parts:
        sheet.paste(part, (0, y))
        y += part.height + pad
    return sheet


def font(size):
    for name in ("/System/Library/Fonts/SFNSRounded.ttf", "/System/Library/Fonts/SFNS.ttf", "/System/Library/Fonts/Helvetica.ttc"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            pass
    return ImageFont.load_default()


def numbered(image, centres, margin=64, radius=22):
    """The picture with a band at the left carrying numbered circles at these heights."""
    back = image.convert("RGB").getpixel((2, 2))
    sheet = Image.new("RGB", (image.width + margin, image.height), back)
    sheet.paste(image, (margin, 0))
    draw = ImageDraw.Draw(sheet)
    face = font(28)
    for number, y in enumerate(centres, start=1):
        x = margin // 2 + 6
        draw.ellipse((x - radius, y - radius, x + radius, y + radius), fill=BLUE)
        draw.text((x, y), str(number), fill="white", font=face, anchor="mm")
    return sheet


def middle(piece):
    return (piece[0] + piece[1]) // 2


for tag in ("day", "night"):
    def shot(name):
        return Image.open(shots / f"{name}-{tag}.png").convert("RGB")

    def save(image, name):
        image.save(out / f"guide-{name}-{tag}.png", optimize=True)

    # The panel while holding: header, coach, river, level, your level, tiles, tiles, rows…, small graph, buttons.
    panel = shot("panel-holding")
    b = blocks(panel)
    assert len(b) >= 11, f"panel blocks: {len(b)}"
    header, coach, river, level, hold, tiles1, tiles2 = b[:7]
    rows, graph, footer = b[7:-2], b[-2], b[-1]
    save(numbered(panel, [middle(coach), middle(river), middle(level), middle(hold), (tiles1[0] + tiles2[1]) // 2,
                          (rows[0][0] + footer[1]) // 2]), "panel")
    save(cut(panel, [tiles1, tiles2]), "health")
    save(cut(panel, [tiles2, rows[0]]), "charger")
    save(cut(panel, rows[1:]), "others")

    planned = shot("panel-fullBy")
    b = blocks(planned)
    save(cut(planned, [b[1], b[3], b[4]]), "level")
    hot = shot("panel-hot")
    b = blocks(hot)
    save(cut(hot, [b[1], b[5]]), "heat")

    # The marks of the menu bar side by side, twice the size.
    marks = [shot(f"menubar-{kind}") for kind in ("holding", "charging", "onBattery", "low")]
    back = marks[0].getpixel((2, 2))
    gap = 16
    strip = Image.new("RGB", (sum(m.width for m in marks) + gap * (len(marks) + 1), marks[0].height + 2 * gap), back)
    x = gap
    for mark in marks:
        strip.paste(mark, (x, gap))
        x += mark.width + gap
    save(strip.resize((strip.width * 2, strip.height * 2), Image.LANCZOS), "mark")

    save(shot("graph-point"), "graphs")
    save(shot("splash-charging"), "splash")

    # Settings: tabs, General, Your level, Full by, Truth run, Notices, Low Power Mode, Small graph, Health history, foot.
    settings = shot("settings-settings")
    b = blocks(settings)
    assert len(b) >= 8, f"settings blocks: {len(b)}"
    save(cut(settings, b[:3]), "settings")
    save(cut(settings, [b[5]]), "notices")
    save(cut(settings, [b[6]]), "lowpower")

    # A tile opened: what it means and what to do (the tiles and the box under them).
    opened = shot("panel-explain-heat")
    b = blocks(opened)
    save(cut(opened, [b[5], b[6], b[7]]), "explain")

    # The truth run: the coach line and the hold card with its four steps.
    truth = shot("panel-truthRun")
    b = blocks(truth)
    save(cut(truth, [b[1], b[4]]), "truthRun")

print("guide pictures in", out)
