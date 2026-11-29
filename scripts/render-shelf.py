#!/usr/bin/env python3
"""Render the static top shelf from the Telly glyph (no tile edge).

The TV mark is redrawn from the telly-logo.svg geometry so shelves
stay crisp at every size; the wordmark uses Helvetica Light.
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

TOP = (0x20, 0x2F, 0x53)
BOTTOM = (0x10, 0x18, 0x2D)
WHITE = (0xF6, 0xF7, 0xFC)
CORAL_TOP = (0xFF, 0x96, 0x73)
CORAL_BOTTOM = (0xFF, 0x59, 0x69)

ROOT = Path(__file__).resolve().parent.parent / "FreeTV/Assets.xcassets" \
    / "App Icon & Top Shelf Image.brandassets"

TARGETS = [
    ("Top Shelf Image.imageset/shelf.png", 1920, 720),
    ("Top Shelf Image.imageset/shelf@2x.png", 3840, 1440),
    ("Top Shelf Image Wide.imageset/shelf.png", 2320, 720),
    ("Top Shelf Image Wide.imageset/shelf@2x.png", 4640, 1440),
]


def gradient(draw, width, height):
    for y in range(height):
        for x in range(width):
            t = (x / max(width - 1, 1) + y / max(height - 1, 1)) / 2
            draw.point((x, y),
                       tuple(int(a + (b - a) * t)
                             for a, b in zip(TOP, BOTTOM)))


def glyph(img, draw, box, scale):
    """TV mark from the SVG geometry, translated into box at scale."""
    ox, oy = box

    def pt(x, y):
        return (ox + x * scale, oy + y * scale)

    # Antennae with tip dots.
    draw.line([pt(176, 103), pt(131, 54)], fill=WHITE,
              width=max(1, int(15 * scale)), joint="curve")
    draw.line([pt(224, 103), pt(269, 54)], fill=WHITE,
              width=max(1, int(15 * scale)), joint="curve")
    for cx, cy in ((131, 54), (269, 54)):
        x, y = pt(cx, cy)
        r = 8 * scale
        draw.ellipse([x - r, y - r, x + r, y + r], fill=WHITE)
    # Body.
    x0, y0 = pt(68, 104)
    x1, y1 = pt(68 + 264, 104 + 204)
    draw.rounded_rectangle([x0, y0, x1, y1], radius=int(47 * scale),
                           fill=WHITE)
    # Coral screen.
    sx0, sy0 = pt(91, 127)
    sx1, sy1 = pt(91 + 218, 127 + 158)
    screen = Image.new("RGB", (int(sx1 - sx0), int(sy1 - sy0)))
    spx = screen.load()
    for y in range(screen.size[1]):
        for x in range(screen.size[0]):
            t = (x / screen.size[0] + y / screen.size[1]) / 2
            spx[x, y] = tuple(int(a + (b - a) * t) for a, b in
                              zip(CORAL_TOP, CORAL_BOTTOM))
    mask = Image.new("L", screen.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, screen.size[0], screen.size[1]],
        radius=int(29 * scale), fill=255)
    img.paste(screen, (int(sx0), int(sy0)), mask)
    # Play triangle.
    draw.polygon([pt(182, 184), pt(218, 206), pt(182, 228)],
                 fill=(255, 255, 255))
    # Stand.
    draw.line([pt(150, 321), pt(250, 321)], fill=WHITE,
              width=max(1, int(14 * scale)))


def render(width, height, path):
    img = Image.new("RGB", (width, height))
    draw = ImageDraw.Draw(img)
    gradient(draw, width, height)
    scale = (height * 0.78) / 400
    glyph(img, draw,
          (int(width * 0.09), int((height - 400 * scale) / 2)),
          scale)
    font = ImageFont.truetype(
        "/System/Library/Fonts/Helvetica.ttc", int(height * 0.42),
        index=4)
    text = "Telly"
    bbox = draw.textbbox((0, 0), text, font=font)
    tx = int(width * 0.09 + 400 * scale + width * 0.02)
    ty = int((height - (bbox[3] - bbox[1])) / 2 - bbox[1])
    draw.text((tx, ty), text, font=font, fill=WHITE)
    img.save(path)
    print(f"wrote {path} ({width}x{height})")


if __name__ == "__main__":
    for name, width, height in TARGETS:
        render(width, height, ROOT / name)
