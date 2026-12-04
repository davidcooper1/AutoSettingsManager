"""Auto Settings Manager icon: silver cogwheel on a dark beveled tile, with a
green terminal prompt (>_) badge in the bottom-right corner.

Drawn at 4x and downsampled for smooth edges.
Outputs: icon-512.png (CurseForge), Icon.tga (64x64, in-game).
"""
import math
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops

OUT = sys.argv[1] if len(sys.argv) > 1 else "."
S = 2048          # working size
F = S / 512       # scale from 512-unit design space


def u(v):
    return v * F


def lin_grad(size, top, bottom, angle=90):
    """Vertical gradient image (RGB) from top colour to bottom colour."""
    h = size[1]
    t = np.linspace(0, 1, h)[:, None]
    arr = np.array(top)[None, None, :] * (1 - t[..., None]) + np.array(bottom)[None, None, :] * t[..., None]
    arr = np.repeat(arr, size[0], axis=1)
    return Image.fromarray(arr.astype(np.uint8), "RGB")


def radial_bg(size, inner, outer, center=None, radius=None):
    w, h = size
    cx, cy = center or (w / 2, h * 0.42)
    radius = radius or w * 0.62
    y, x = np.mgrid[0:h, 0:w]
    d = np.clip(np.hypot(x - cx, y - cy) / radius, 0, 1)[..., None]
    arr = np.array(inner) * (1 - d) + np.array(outer) * d
    return Image.fromarray(arr.astype(np.uint8), "RGB")


def gear_polygon(cx, cy, r_out, r_in, teeth, tooth_frac=0.5, bevel=0.18, steps=12):
    """Points of a gear outline: trapezoid teeth between r_in and r_out."""
    pts = []
    pitch = 2 * math.pi / teeth
    top = pitch * tooth_frac * (1 - bevel)       # angular width of tooth top
    base = pitch * tooth_frac * (1 + bevel)      # angular width of tooth base
    for i in range(teeth):
        a = i * pitch - math.pi / 2
        # valley arc from previous tooth base end to this tooth base start
        a0 = a - pitch + base / 2
        a1 = a - base / 2
        for k in range(steps + 1):
            t = a0 + (a1 - a0) * k / steps
            pts.append((cx + r_in * math.cos(t), cy + r_in * math.sin(t)))
        # tooth flank up, top arc, flank down
        for k in range(steps // 2 + 1):
            t = a - top / 2 + top * k / (steps // 2)
            pts.append((cx + r_out * math.cos(t), cy + r_out * math.sin(t)))
    return pts


def mask_from(draw_fn):
    m = Image.new("L", (S, S), 0)
    draw_fn(ImageDraw.Draw(m))
    return m


def paste_fill(base, fill_img, mask):
    base.paste(fill_img, (0, 0), mask)


def main():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    # --- Tile: outer bevel frame, inner dark border, radial background ------
    outer = mask_from(lambda d: d.rectangle([0, 0, S - 1, S - 1], fill=255))
    frame = lin_grad((S, S), (112, 112, 116), (58, 58, 62))
    paste_fill(img, frame, outer)
    # light top/left edge, dark bottom/right edge of the frame
    d = ImageDraw.Draw(img)
    e = u(6)
    d.polygon([(0, 0), (S, 0), (S - e, e), (e, e), (e, S - e), (0, S)], fill=(150, 150, 154))
    d.polygon([(S, S), (0, S), (e, S - e), (S - e, S - e), (S - e, e), (S, 0)], fill=(38, 38, 42))

    inset = u(26)
    border = mask_from(lambda d: d.rectangle([inset, inset, S - inset, S - inset], fill=255))
    paste_fill(img, Image.new("RGB", (S, S), (14, 14, 16)), border)
    inner = u(38)
    bgmask = mask_from(lambda d: d.rectangle([inner, inner, S - inner, S - inner], fill=255))
    paste_fill(img, radial_bg((S, S), (58, 58, 62), (20, 20, 22)), bgmask)
    # thin inner highlight line around the background
    d = ImageDraw.Draw(img)
    d.rectangle([inner, inner, S - inner, S - inner], outline=(70, 70, 74), width=int(u(2)))

    # --- Cogwheel -------------------------------------------------------------
    cx, cy = S / 2, u(240)
    r_out, r_in, r_hole = u(178), u(140), u(58)
    teeth = 8
    gear_pts = gear_polygon(cx, cy, r_out, r_in, teeth, tooth_frac=0.5, bevel=0.22)

    gear = mask_from(lambda d: d.polygon(gear_pts, fill=255))
    hole = mask_from(lambda d: d.ellipse([cx - r_hole, cy - r_hole, cx + r_hole, cy + r_hole], fill=255))
    gear = ImageChops.subtract(gear, hole)

    # drop shadow
    shadow = gear.filter(ImageFilter.GaussianBlur(u(10)))
    shadow = ImageChops.offset(shadow, int(u(6)), int(u(10)))
    img.paste(Image.new("RGB", (S, S), (0, 0, 0)), (0, 0), shadow.point(lambda p: int(p * 0.75)))

    # dark outline: dilate the gear
    outline = gear.filter(ImageFilter.MaxFilter(int(u(13)) | 1))
    img.paste(Image.new("RGB", (S, S), (12, 12, 14)), (0, 0), outline)

    # metal body: vertical gradient + radial sheen
    body = lin_grad((S, S), (236, 236, 240), (132, 132, 138))
    sheen = radial_bg((S, S), (255, 255, 255), (150, 150, 156), center=(cx - u(60), cy - u(80)), radius=u(260))
    body = Image.blend(body, sheen, 0.45)
    img.paste(body, (0, 0), gear)

    # inner ring (raised hub edge) around the hole
    ring_r = r_hole + u(26)
    ring = mask_from(lambda d: d.ellipse([cx - ring_r, cy - ring_r, cx + ring_r, cy + ring_r], outline=255, width=int(u(7))))
    ring = ImageChops.multiply(ring, gear)
    img.paste(Image.new("RGB", (S, S), (110, 110, 116)), (0, 0), ring.filter(ImageFilter.GaussianBlur(u(1.5))))

    # bevel: light on the top-left edges, dark on the bottom-right
    edge = ImageChops.subtract(gear, gear.filter(ImageFilter.MinFilter(int(u(9)) | 1)))
    hi = ImageChops.multiply(edge, ImageChops.offset(gear, int(u(5)), int(u(5))).point(lambda p: 255 - p))
    lo = ImageChops.multiply(edge, ImageChops.offset(gear, -int(u(5)), -int(u(5))).point(lambda p: 255 - p))
    img.paste(Image.new("RGB", (S, S), (255, 255, 255)), (0, 0), hi.filter(ImageFilter.GaussianBlur(u(2))))
    img.paste(Image.new("RGB", (S, S), (80, 80, 86)), (0, 0), lo.filter(ImageFilter.GaussianBlur(u(2))))

    # hole shows the background, with an inner shadow at its top
    holeshade = hole.filter(ImageFilter.GaussianBlur(u(8)))
    holeshade = ImageChops.multiply(ImageChops.offset(hole, 0, -int(u(10))).point(lambda p: 255 - p), hole)
    img.paste(Image.new("RGB", (S, S), (0, 0, 0)), (0, 0), holeshade.filter(ImageFilter.GaussianBlur(u(6))).point(lambda p: int(p * 0.7)))

    # --- Terminal badge (bottom-right) --------------------------------------
    bx0, by0, bx1, by1 = u(292), u(318), u(462), u(462)
    rad = u(22)
    badge = mask_from(lambda d: d.rounded_rectangle([bx0, by0, bx1, by1], radius=rad, fill=255))
    bshadow = badge.filter(ImageFilter.GaussianBlur(u(10)))
    bshadow = ImageChops.offset(bshadow, int(u(4)), int(u(8)))
    img.paste(Image.new("RGB", (S, S), (0, 0, 0)), (0, 0), bshadow.point(lambda p: int(p * 0.8)))
    boutline = badge.filter(ImageFilter.MaxFilter(int(u(11)) | 1))
    img.paste(Image.new("RGB", (S, S), (10, 10, 12)), (0, 0), boutline)
    img.paste(lin_grad((S, S), (24, 34, 28), (8, 12, 10)), (0, 0), badge)
    # thin green rim
    rim = mask_from(lambda d: d.rounded_rectangle([bx0, by0, bx1, by1], radius=rad, outline=255, width=int(u(4))))
    img.paste(Image.new("RGB", (S, S), (46, 140, 70)), (0, 0), rim)

    # ">" chevron and "_" cursor, with a soft green glow
    glyph = Image.new("L", (S, S), 0)
    gd = ImageDraw.Draw(glyph)
    w = int(u(17))
    p1, p2, p3 = (u(322), u(350)), (u(366), u(390)), (u(322), u(430))
    gd.line([p1, p2, p3], fill=255, width=w, joint="curve")
    for p in (p1, p3):
        gd.ellipse([p[0] - w / 2, p[1] - w / 2, p[0] + w / 2, p[1] + w / 2], fill=255)
    gd.rounded_rectangle([u(380), u(418), u(436), u(436)], radius=u(5), fill=255)
    glow = glyph.filter(ImageFilter.MaxFilter(int(u(9)) | 1)).filter(ImageFilter.GaussianBlur(u(9)))
    img.paste(Image.new("RGB", (S, S), (40, 255, 110)), (0, 0), glow.point(lambda p: int(p * 0.55)))
    img.paste(lin_grad((S, S), (150, 255, 170), (40, 220, 90)), (0, 0), glyph)

    # --- Outputs --------------------------------------------------------------
    img = img.convert("RGBA")
    big = img.resize((512, 512), Image.LANCZOS)
    big.save(f"{OUT}/icon-512.png")
    img.resize((400, 400), Image.LANCZOS).save(f"{OUT}/icon-400.png")
    small = img.resize((64, 64), Image.LANCZOS)
    small.save(f"{OUT}/icon-64.png")
    # WoW reads uncompressed 32-bit TGA; power-of-two size.
    small.save(f"{OUT}/Icon.tga", compression=None)


if __name__ == "__main__":
    main()
