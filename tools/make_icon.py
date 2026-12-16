#!/usr/bin/env python3
"""Draws the Glovebox app icon (the chosen dark "Mile Marker" look) with Pillow.

Run:  python tools/make_icon.py
Writes Glovebox/Assets.xcassets/AppIcon.appiconset/ (icon.png, icon-dark.png, icon-tinted.png,
Contents.json). A single 1024 px icon per appearance is enough on iOS 26.
The picture is the same route the app draws on every drive card: a green line on asphalt,
white dot at the start, lane-yellow dot at the end.
"""
import json
import os
from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
SS = 3  # supersampling for smooth edges
OUT = os.path.join(os.path.dirname(__file__), "..", "Glovebox", "Assets.xcassets", "AppIcon.appiconset")

ASPHALT = (0x17, 0x19, 0x1C)
ASPHALT_DEEP = (0x0E, 0x0F, 0x11)
CARD = (0x24, 0x28, 0x2D)
GREEN = (0x2F, 0xAE, 0x7C)
GREEN_DEEP = (0x0F, 0x6B, 0x47)
YELLOW = (0xF2, 0xC2, 0x30)
PAPER = (0xF3, 0xF5, 0xF1)


def bezier(p0, p1, p2, p3, n=120):
    pts = []
    for i in range(n + 1):
        t = i / n
        u = 1 - t
        x = u**3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t**3 * p3[0]
        y = u**3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t**3 * p3[1]
        pts.append((x, y))
    return pts


# Winding route, lower left to upper right (1024 space).
ROUTE = (bezier((270, 790), (270, 560), (560, 650), (545, 490))
         + bezier((545, 490), (532, 340), (790, 420), (755, 240))[1:])


def line(draw, pts, width, fill, s):
    """Stamps discs along a densely sampled path (clean edges, no joint artifacts)."""
    r = width * s / 2
    dense = []
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        n = max(1, int(((x1 - x0) ** 2 + (y1 - y0) ** 2) ** 0.5 * s / 2))
        for i in range(n):
            t = i / n
            dense.append((x0 + (x1 - x0) * t, y0 + (y1 - y0) * t))
    dense.append(pts[-1])
    for x, y in dense:
        draw.ellipse([x * s - r, y * s - r, x * s + r, y * s + r], fill=fill)


def dot(draw, c, radius, fill, ring, s):
    x, y = c[0] * s, c[1] * s
    for rad, col in ((radius + 14, ring), (radius, fill)):
        r = rad * s
        draw.ellipse([x - r, y - r, x + r, y + r], fill=col)


def render(bg, band, route, start, end, ring, glow=None):
    s = SS
    img = Image.new("RGB", (SIZE * s, SIZE * s), bg)
    d = ImageDraw.Draw(img)
    line(d, ROUTE, 190, band, s)
    if glow:
        g = Image.new("RGB", img.size, bg)
        line(ImageDraw.Draw(g), ROUTE, 96, glow, s)
        g = g.filter(ImageFilter.GaussianBlur(34 * s))
        img = Image.blend(img, g, 0.8)
        d = ImageDraw.Draw(img)
        line(d, ROUTE, 190, band, s)
    line(d, ROUTE, 64, route, s)
    dot(d, ROUTE[0], 52, start, ring, s)
    dot(d, ROUTE[-1], 52, end, ring, s)
    return img.resize((SIZE, SIZE), Image.LANCZOS)


def main():
    os.makedirs(OUT, exist_ok=True)
    render(ASPHALT, CARD, GREEN, PAPER, YELLOW, ASPHALT, glow=GREEN_DEEP).save(os.path.join(OUT, "icon.png"))
    render(ASPHALT_DEEP, (0x1B, 0x1E, 0x22), GREEN, PAPER, YELLOW, ASPHALT_DEEP, glow=GREEN_DEEP).save(os.path.join(OUT, "icon-dark.png"))
    # Tinted: iOS recolors a grayscale picture, so light shapes on black.
    render((0, 0, 0), (0x26, 0x26, 0x26), (0xE6, 0xE6, 0xE6), (0xFF, 0xFF, 0xFF), (0xB0, 0xB0, 0xB0), (0, 0, 0)).convert("L").convert("RGB").save(os.path.join(OUT, "icon-tinted.png"))
    contents = {
        "images": [
            {"filename": "icon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"},
            {"appearances": [{"appearance": "luminosity", "value": "dark"}], "filename": "icon-dark.png",
             "idiom": "universal", "platform": "ios", "size": "1024x1024"},
            {"appearances": [{"appearance": "luminosity", "value": "tinted"}], "filename": "icon-tinted.png",
             "idiom": "universal", "platform": "ios", "size": "1024x1024"},
        ],
        "info": {"author": "xcode", "version": 1},
    }
    with open(os.path.join(OUT, "Contents.json"), "w") as f:
        json.dump(contents, f, indent=2)
    with open(os.path.join(OUT, "..", "Contents.json"), "w") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
    print("wrote", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
