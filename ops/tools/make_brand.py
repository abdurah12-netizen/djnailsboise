"""Make the DJ Nails Salon & Spa logo files and app icons from one set of shapes.

The logo is DJ's own (rose-gold foil mock-up in ops/brand/logo-reference.jpg). This redraws it flat and
straight on: the monogram is hand-measured geometry, and the two lines of type are converted to outlines, so
the SVGs need no web font.

    DJ NAILS       Marcellus Regular   (SIL Open Font License, github.com/google/fonts, ofl/marcellus)
    SALON & SPA    Jost, weight 400    (SIL Open Font License, github.com/google/fonts, ofl/jost)

Usage (Pillow and fontTools needed; a throwaway venv outside the repo is fine):
    python -I ops/tools/make_brand.py --marcellus path/Marcellus-Regular.ttf --jost "path/Jost[wght].ttf"
    python -I ops/tools/make_brand.py --icons-only     (icons only; no fonts needed)

Writes, at the site root:
    logo.svg                  full lock-up: monogram, DJ NAILS, SALON & SPA (rose-copper foil)
    logo-mark.svg             the monogram alone (rose-copper foil, transparent)
    favicon.svg               the monogram on a rounded black tile
    favicon.ico               16, 32 and 48 px of the same
    icons/icon-192.png, icons/icon-512.png   "any" purpose, rounded black tile, thin rose-copper ring
    icons/icon-maskable-512.png              full-bleed black, monogram inside the 80% safe zone
    icons/apple-touch-icon.png               180 px, square and opaque (iOS rounds the corners)
    icons/badge-96.png                       white monogram on transparent, for the Android status bar
"""
import argparse
import math
import os

from PIL import Image, ImageDraw

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))

# Rose-copper foil, the same stops as --foil in index.html and admin.html.
FOIL = [(0.0, '#b07263'), (0.35, '#ecc1b2'), (0.55, '#b87c6c'), (0.75, '#f3d0c3'), (1.0, '#b07263')]
BLACK = '#0b0909'  # --bg

# ---------------------------------------------------------------------------------------------------------
# The monogram, in its own units: 930 wide, 1025 tall, y down.
# Open "D" band (53 thick) whose left side is broken by the "j"; a tall bar; a "j"; an "N".
W_D = 53
D_RIGHT = 930          # outer right edge of the bowl
D_H = 1025
D_X = 340              # where the straight top and bottom meet the bowl
CY = D_H / 2
RX_O, RY_O = D_RIGHT - D_X, CY
RX_I, RY_I = RX_O - W_D, CY - W_D
STUB_X = 238           # the two stubs end here
TOP_STUB = (211, 264)
BOT_STUB = (790, 843)

BAR = (275, 105, 350, 845)  # x0, y0, x1, y1

J_PATH = [('M', 115, 325), ('L', 235, 325), ('L', 235, 660), ('C', 235, 715, 205, 745, 160, 745),
          ('L', 115, 745), ('L', 115, 717), ('L', 140, 717), ('C', 165, 717, 180, 700, 180, 665),
          ('L', 180, 348), ('L', 115, 345), ('Z',)]

N_TOP, N_BOT = 400, 775
N_POLY = [(385, N_BOT), (385, N_TOP), (447, N_TOP), (645, 705.6), (645, N_TOP), (690, N_TOP),
          (690, N_BOT), (628, N_BOT), (437, 480.2), (437, N_BOT)]

MARK_W, MARK_H = D_RIGHT, D_H


def d_svg():
    t0, t1 = TOP_STUB
    b0, b1 = BOT_STUB
    return (f'M{STUB_X} {t1}H{W_D}V{W_D}H{D_X}A{RX_I} {RY_I} 0 0 1 {D_X} {D_H - W_D}H{W_D}V{b1}H{STUB_X}V{b0}'
            f'H0V{D_H}H{D_X}A{RX_O} {RY_O} 0 0 0 {D_X} 0H0V{t0}H{STUB_X}Z')


def fmt(v):
    return ('%.1f' % v).rstrip('0').rstrip('.')


def mark_svg_paths():
    j = ''.join(c[0] + ' '.join(fmt(v) for v in c[1:]) for c in J_PATH)
    n = 'M' + 'L'.join(f'{fmt(x)} {fmt(y)}' for x, y in N_POLY) + 'Z'
    x0, y0, x1, y1 = BAR
    bar = f'M{x0} {y0}H{x1}V{y1}H{x0}Z'
    return [d_svg(), bar, j, n]


# Polygons of the same shapes, for the raster icons.
def _arc(cx, cy, rx, ry, a0, a1, n=180):
    return [(cx + rx * math.cos(a0 + (a1 - a0) * i / n), cy + ry * math.sin(a0 + (a1 - a0) * i / n)) for i in range(n + 1)]


def _bez(p0, p1, p2, p3, n=40):
    out = []
    for i in range(1, n + 1):
        t = i / n
        mt = 1 - t
        out.append((mt ** 3 * p0[0] + 3 * mt * mt * t * p1[0] + 3 * mt * t * t * p2[0] + t ** 3 * p3[0],
                    mt ** 3 * p0[1] + 3 * mt * mt * t * p1[1] + 3 * mt * t * t * p2[1] + t ** 3 * p3[1]))
    return out


def mark_polygons():
    t0, t1 = TOP_STUB
    b0, b1 = BOT_STUB
    d = [(STUB_X, t1), (W_D, t1), (W_D, W_D), (D_X, W_D)]
    d += _arc(D_X, CY, RX_I, RY_I, -math.pi / 2, math.pi / 2)
    d += [(W_D, D_H - W_D), (W_D, b1), (STUB_X, b1), (STUB_X, b0), (0, b0), (0, D_H), (D_X, D_H)]
    d += _arc(D_X, CY, RX_O, RY_O, math.pi / 2, -math.pi / 2)
    d += [(0, 0), (0, t0), (STUB_X, t0)]
    x0, y0, x1, y1 = BAR
    bar = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    j, cur = [], None
    for c in J_PATH:
        if c[0] in 'ML':
            cur = (c[1], c[2]); j.append(cur)
        elif c[0] == 'C':
            j += _bez(cur, (c[1], c[2]), (c[3], c[4]), (c[5], c[6])); cur = (c[5], c[6])
    return [d, bar, j, list(N_POLY)]


# ---------------------------------------------------------------------------------------------------------
# Type to outlines.
def text_path(font, text, cap_height, ink_width, x_left, baseline):
    """SVG path data for `text`, scaled to `cap_height` and letter-spaced so the ink spans `ink_width`."""
    from fontTools.pens.svgPathPen import SVGPathPen
    from fontTools.pens.transformPen import TransformPen
    from fontTools.pens.boundsPen import BoundsPen
    gs = font.getGlyphSet()
    cmap = font.getBestCmap()
    cap = font['OS/2'].sCapHeight
    s = cap_height / cap
    names = [cmap[ord(ch)] for ch in text]

    def layout(track):
        x, out = 0.0, []
        for nm in names:
            out.append((nm, x))
            x += gs[nm].width + track
        return out

    def ink(track):
        lo, hi = None, None
        for nm, x in layout(track):
            bp = BoundsPen(gs)
            gs[nm].draw(bp)
            if bp.bounds:
                lo = x + bp.bounds[0] if lo is None else min(lo, x + bp.bounds[0])
                hi = x + bp.bounds[2] if hi is None else max(hi, x + bp.bounds[2])
        return lo, hi

    lo0, hi0 = ink(0)
    track = (ink_width / s - (hi0 - lo0)) / (len(names) - 1)
    lo, _ = ink(track)
    pen = SVGPathPen(gs, ntos=fmt)
    for nm, x in layout(track):
        tp = TransformPen(pen, (s, 0, 0, -s, x_left + (x - lo) * s, baseline))
        gs[nm].draw(tp)
    return pen.getCommands()


def gradient_def(gid, x1, y1, x2, y2):
    stops = ''.join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in FOIL)
    return (f'<linearGradient id="{gid}" gradientUnits="userSpaceOnUse" x1="{fmt(x1)}" y1="{fmt(y1)}" '
            f'x2="{fmt(x2)}" y2="{fmt(y2)}">{stops}</linearGradient>')


def foil_line(x0, y0, x1, y1):
    """A 100deg CSS-like gradient line across the box (mostly left to right, slightly downward)."""
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    a = math.radians(100 - 90)
    half = ((x1 - x0) * math.cos(a) + (y1 - y0) * math.sin(a)) / 2
    return cx - half * math.cos(a), cy - half * math.sin(a), cx + half * math.cos(a), cy + half * math.sin(a)


def write(path, text):
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)
    print('wrote', os.path.relpath(path, ROOT))


def make_svgs(marcellus, jost):
    from fontTools.ttLib import TTFont
    from fontTools.varLib import instancer
    fm = TTFont(marcellus)
    fj = TTFont(jost)
    if 'fvar' in fj:
        fj = instancer.instantiateVariableFont(fj, {'wght': 400})

    paths = mark_svg_paths()
    pad = 20

    # logo-mark.svg
    vb = (-pad, -pad, MARK_W + 2 * pad, MARK_H + 2 * pad)
    g = gradient_def('f', *foil_line(0, 0, MARK_W, MARK_H))
    body = ''.join(f'<path d="{p}"/>' for p in paths)
    write(os.path.join(ROOT, 'logo-mark.svg'),
          f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{" ".join(fmt(v) for v in vb)}" '
          f'role="img" aria-label="DJ Nails monogram"><title>DJ Nails</title>'
          f'<defs>{g}</defs><g fill="url(#f)">{body}</g></svg>\n')

    # favicon.svg: monogram on a rounded black tile.
    side = 1300
    s = 0.72 * side / MARK_H
    tx, ty = (side - MARK_W * s) / 2, (side - MARK_H * s) / 2
    g = gradient_def('f', *foil_line(0, 0, MARK_W, MARK_H))
    write(os.path.join(ROOT, 'favicon.svg'),
          f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {side} {side}"><defs>{g}</defs>'
          f'<rect width="{side}" height="{side}" rx="{int(side * 0.22)}" fill="{BLACK}"/>'
          f'<g transform="translate({fmt(tx)} {fmt(ty)}) scale({s:.5f})" fill="url(#f)">{body}</g></svg>\n')

    # logo.svg: the full lock-up. Proportions measured from the straightened reference: the type block is
    # 1.29x the monogram's width, and the monogram sits a little right of the type's centre.
    name_w, name_cap, name_top = 1200, 200, MARK_H + 148
    sub_w, sub_cap, sub_top = 864, 72, MARK_H + 410
    name_x = MARK_W / 2 - 46 - name_w / 2
    sub_x = MARK_W / 2 - 48 - sub_w / 2
    name = text_path(fm, 'DJ NAILS', name_cap, name_w, name_x, name_top + name_cap)
    sub = text_path(fj, 'SALON & SPA', sub_cap, sub_w, sub_x, sub_top + sub_cap)
    x0, x1 = name_x - pad, name_x + name_w + pad
    y0, y1 = -pad, sub_top + sub_cap + pad
    g = gradient_def('f', *foil_line(x0, y0, x1, y1))
    write(os.path.join(ROOT, 'logo.svg'),
          f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{fmt(x0)} {fmt(y0)} {fmt(x1 - x0)} {fmt(y1 - y0)}" '
          f'role="img" aria-label="DJ Nails Salon &amp; Spa"><title>DJ Nails Salon &amp; Spa</title>'
          f'<defs>{g}</defs><g fill="url(#f)">{body}<path d="{name}"/><path d="{sub}"/></g></svg>\n')


# ---------------------------------------------------------------------------------------------------------
# Raster icons.
SS = 4


def hex_rgb(h):
    h = h.lstrip('#')
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def foil_image(size):
    w, h = size
    strip = Image.new('RGBA', (256, 1))
    stops = [(o, hex_rgb(c)) for o, c in FOIL]
    for x in range(256):
        t = x / 255
        for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
            if t0 <= t <= t1:
                k = (t - t0) / (t1 - t0)
                strip.putpixel((x, 0), tuple(round(a + (b - a) * k) for a, b in zip(c0, c1)) + (255,))
                break
    big = strip.resize((int(w * 1.3), int(h * 1.3)), Image.BILINEAR).rotate(-10, resample=Image.BICUBIC)
    return big.crop(((big.width - w) // 2, (big.height - h) // 2, (big.width - w) // 2 + w, (big.height - h) // 2 + h))


def mark_mask(px, scale):
    """L-mode px*px mask with the monogram, its height `scale` of the tile, centred."""
    S = px * SS
    m = Image.new('L', (S, S), 0)
    d = ImageDraw.Draw(m)
    k = scale * S / MARK_H
    ox, oy = (S - MARK_W * k) / 2, (S - MARK_H * k) / 2
    for poly in mark_polygons():
        d.polygon([(ox + x * k, oy + y * k) for x, y in poly], fill=255)
    return m


def foil_layer(px, mask):
    S = px * SS
    layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    layer.paste(foil_image((S, S)), (0, 0), mask)
    return layer.resize((px, px), Image.LANCZOS)


def rounded_tile(px, radius_ratio):
    S = px * SS
    tile = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(tile).rounded_rectangle((0, 0, S - 1, S - 1), radius=int(S * radius_ratio), fill=hex_rgb(BLACK) + (255,))
    return tile.resize((px, px), Image.LANCZOS)


def ring(px, inset_ratio, width_ratio, radius_ratio):
    S = px * SS
    m = Image.new('L', (S, S), 0)
    i = S * inset_ratio
    ImageDraw.Draw(m).rounded_rectangle((i, i, S - i, S - i), radius=int(S * radius_ratio),
                                        outline=255, width=max(1, int(S * width_ratio)))
    return foil_layer(px, m)


def any_icon(px):
    img = rounded_tile(px, 0.22)
    img.alpha_composite(ring(px, 0.045, 0.010, 0.18))
    img.alpha_composite(foil_layer(px, mark_mask(px, 0.62)))
    return img


def maskable_icon(px):
    img = Image.new('RGBA', (px, px), hex_rgb(BLACK) + (255,))
    img.alpha_composite(foil_layer(px, mark_mask(px, 0.52)))  # inside the 80% circle
    return img


def apple_icon(px):
    img = Image.new('RGBA', (px, px), hex_rgb(BLACK) + (255,))
    img.alpha_composite(foil_layer(px, mark_mask(px, 0.64)))
    return img.convert('RGB')


def badge_icon(px):
    m = mark_mask(px, 0.86)
    img = Image.new('RGBA', (px * SS, px * SS), (255, 255, 255, 0))
    img.putalpha(m)
    return img.resize((px, px), Image.LANCZOS)


def favicon_tile(px):
    img = rounded_tile(px, 0.22)
    img.alpha_composite(foil_layer(px, mark_mask(px, 0.76 if px <= 32 else 0.72)))
    return img


def make_icons():
    out_dir = os.path.join(ROOT, 'icons')
    os.makedirs(out_dir, exist_ok=True)
    out = {
        'icon-192.png': any_icon(192),
        'icon-512.png': any_icon(512),
        'icon-maskable-512.png': maskable_icon(512),
        'apple-touch-icon.png': apple_icon(180),
        'badge-96.png': badge_icon(96),
    }
    for name, im in out.items():
        im.save(os.path.join(out_dir, name), optimize=True)
        print('wrote icons/' + name, im.size)
    fav = favicon_tile(48)
    fav.save(os.path.join(ROOT, 'favicon.ico'), sizes=[(16, 16), (32, 32), (48, 48)],
             append_images=[favicon_tile(16), favicon_tile(32)])
    print('wrote favicon.ico')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--marcellus')
    ap.add_argument('--jost')
    ap.add_argument('--icons-only', action='store_true')
    a = ap.parse_args()
    if not a.icons_only:
        if not (a.marcellus and a.jost):
            ap.error('--marcellus and --jost are needed for the SVGs (or use --icons-only)')
        make_svgs(a.marcellus, a.jost)
    make_icons()


if __name__ == '__main__':
    main()
