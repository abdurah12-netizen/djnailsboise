"""Make the DJ Nails dashboard app icons: gold script "DJ" on black with a small pink heart.

Usage (Pillow needed; a throwaway venv is fine):
    python -I ops/tools/make_icons.py --font path/to/Allura-Regular.ttf

Allura is the site's script font (SIL Open Font License, from github.com/google/fonts, ofl/allura).
Without --font it falls back to Windows' Segoe Script.

Writes to icons/ at the site root:
    icon-192.png, icon-512.png    "any" purpose, rounded black tile
    icon-maskable-512.png         full-bleed black, artwork inside the 80% safe zone
    apple-touch-icon.png          180 px, square and opaque (iOS rounds the corners itself)
    badge-96.png                  white heart on transparent, for the Android status bar
"""
import argparse
import math
import os

from PIL import Image, ImageDraw, ImageFont

BLACK = (11, 9, 9, 255)       # --bg
PINK = (233, 163, 182, 255)   # --pink
GOLD_STOPS = [(0.0, (184, 135, 92)), (0.35, (243, 211, 168)), (0.55, (201, 149, 103)),
              (0.75, (246, 220, 182)), (1.0, (169, 116, 76))]  # --gold
SS = 4  # supersampling factor for smooth edges

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
OUT = os.path.join(ROOT, 'icons')


def gold_gradient(size):
    """Diagonal gold gradient like the site's 100deg linear-gradient."""
    w, h = size
    strip = Image.new('RGBA', (256, 1))
    for x in range(256):
        t = x / 255
        for (t0, c0), (t1, c1) in zip(GOLD_STOPS, GOLD_STOPS[1:]):
            if t0 <= t <= t1:
                k = (t - t0) / (t1 - t0)
                strip.putpixel((x, 0), tuple(round(a + (b - a) * k) for a, b in zip(c0, c1)) + (255,))
                break
    return strip.resize((w, h), Image.BILINEAR).rotate(-10, resample=Image.BICUBIC, expand=False)


def heart_points(cx, cy, r):
    pts = []
    for i in range(240):
        t = 2 * math.pi * i / 240
        x = 16 * math.sin(t) ** 3
        y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        pts.append((cx + x * r / 17, cy - y * r / 17))
    return pts


def artwork(px, font_path, scale):
    """Transparent px*px layer with "DJ" and the heart, sized to `scale` of the tile."""
    S = px * SS
    layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    box = S * scale
    font = ImageFont.truetype(font_path, int(box * 0.78))
    mask = Image.new('L', (S, S), 0)
    d = ImageDraw.Draw(mask)
    l, t, r, b = d.textbbox((0, 0), 'DJ', font=font)
    tw, th = r - l, b - t
    x = (S - tw) / 2 - l - box * 0.04
    y = (S - th) / 2 - t - box * 0.03
    d.text((x, y), 'DJ', font=font, fill=255)
    layer.paste(gold_gradient((S, S)), (0, 0), mask)
    # Pink heart at the lower right of the letters.
    hr = box * 0.11
    hd = ImageDraw.Draw(layer)
    hd.polygon(heart_points(S / 2 + box * 0.36, S / 2 + box * 0.30, hr), fill=PINK)
    return layer.resize((px, px), Image.LANCZOS)


def rounded_tile(px, radius_ratio):
    S = px * SS
    tile = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(tile).rounded_rectangle((0, 0, S - 1, S - 1), radius=int(S * radius_ratio), fill=BLACK)
    return tile.resize((px, px), Image.LANCZOS)


def thin_gold_ring(px, inset_ratio, width_ratio, radius_ratio):
    S = px * SS
    m = Image.new('L', (S, S), 0)
    i = S * inset_ratio
    ImageDraw.Draw(m).rounded_rectangle((i, i, S - i, S - i), radius=int(S * radius_ratio),
                                        outline=255, width=max(1, int(S * width_ratio)))
    ring = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ring.paste(gold_gradient((S, S)), (0, 0), m)
    return ring.resize((px, px), Image.LANCZOS)


def any_icon(px, font):
    img = rounded_tile(px, 0.22)
    img.alpha_composite(thin_gold_ring(px, 0.045, 0.012, 0.18))
    img.alpha_composite(artwork(px, font, 0.72))
    return img


def maskable_icon(px, font):
    img = Image.new('RGBA', (px, px), BLACK)
    img.alpha_composite(artwork(px, font, 0.60))  # stays inside the 80% circle
    return img


def apple_icon(px, font):
    img = Image.new('RGBA', (px, px), BLACK)
    img.alpha_composite(artwork(px, font, 0.74))
    return img.convert('RGB')


def badge_icon(px):
    S = px * SS
    a = Image.new('L', (S, S), 0)
    ImageDraw.Draw(a).polygon(heart_points(S / 2, S / 2 + S * 0.02, S * 0.42), fill=255)
    img = Image.new('RGBA', (S, S), (255, 255, 255, 0))
    img.putalpha(a)
    return img.resize((px, px), Image.LANCZOS)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--font', default=r'C:\Windows\Fonts\segoesc.ttf')
    args = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    out = {
        'icon-192.png': any_icon(192, args.font),
        'icon-512.png': any_icon(512, args.font),
        'icon-maskable-512.png': maskable_icon(512, args.font),
        'apple-touch-icon.png': apple_icon(180, args.font),
        'badge-96.png': badge_icon(96),
    }
    for name, im in out.items():
        im.save(os.path.join(OUT, name), optimize=True)
        print('wrote icons/' + name, im.size)


if __name__ == '__main__':
    main()
