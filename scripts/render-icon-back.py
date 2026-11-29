#!/usr/bin/env python3
"""Render opaque full-bleed back layers for the tvOS icon stacks.

tvOS owns the icon shape (rounded-rect mask, shadow, sheen), so the
back layer must be opaque edge-to-edge with square corners. A rounded
tile on transparency renders as dark bands plus a visible border.
Front layers (glyph on transparency) are untouched.
"""
from pathlib import Path

from PIL import Image

TOP = (0x20, 0x2F, 0x53)
BOTTOM = (0x10, 0x18, 0x2D)

ROOT = Path(__file__).resolve().parent.parent / "FreeTV/Assets.xcassets" \
    / "App Icon & Top Shelf Image.brandassets"

TARGETS = [
    ("App Icon.imagestack/Back.imagestacklayer/Content.imageset/back.png",
     400, 240),
    ("App Icon.imagestack/Back.imagestacklayer/Content.imageset/back@2x.png",
     800, 480),
    ("App Icon - App Store.imagestack/Back.imagestacklayer/"
     "Content.imageset/back.png", 1280, 768),
]


def render(width, height, path):
    """Diagonal navy gradient matching telly-logo.svg's tile."""
    img = Image.new("RGB", (width, height))
    px = img.load()
    for y in range(height):
        for x in range(width):
            t = (x / max(width - 1, 1) + y / max(height - 1, 1)) / 2
            px[x, y] = tuple(int(a + (b - a) * t)
                             for a, b in zip(TOP, BOTTOM))
    img.save(path)
    print(f"wrote {path} ({width}x{height})")


if __name__ == "__main__":
    for name, width, height in TARGETS:
        render(width, height, ROOT / name)
