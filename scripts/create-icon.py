#!/usr/bin/env python3
"""Draw Koppy's icon and brand assets with the locally installed Pillow package.

Writes Resources/Koppy.icns plus Resources/Assets/{Koppy-icon-1024.png,
Koppy-glyph.png, Koppy-banner.png}. Colors are the Smoke theme's tokens
(Sources/KoppyApp/Theme.swift) so the icon and the panel read as one product.
"""

from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

root = Path(__file__).resolve().parents[1]
assets = root / "Resources/Assets"
assets.mkdir(parents=True, exist_ok=True)

# Tokens. Mint is Smoke's accent; ink is its on-accent color.
MINT = (0x6F, 0xF0, 0xB4)
MINT_DEEP = (0x4C, 0xD0, 0x95)
MINT_LIGHT = (0x9A, 0xF7, 0xCD)
INK = (0x06, 0x25, 0x1A)
FIELD_TOP = (0x1D, 0x27, 0x2E)
FIELD_BOTTOM = (0x08, 0x0C, 0x10)
TEXT = (0xE8, 0xF0, 0xEA)
QUIET = (0xB4, 0xC6, 0xBA)
KEY_FILL = (0x24, 0x2E, 0x34)
KEY_EDGE = (0x3B, 0x47, 0x4E)

SS = 3  # supersampling factor; everything is drawn at SS x and reduced once
SIZE = 1024


def blend(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def canvas(w=SIZE, h=SIZE):
    return Image.new("RGBA", (w * SS, h * SS), (0, 0, 0, 0))


def box(x0, y0, x1, y1):
    return tuple(round(v * SS) for v in (x0, y0, x1, y1))


def rrect_mask(rect, radius, w=SIZE, h=SIZE):
    mask = Image.new("L", (w * SS, h * SS), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box(*rect), radius=radius * SS, fill=255)
    return mask


def squircle_mask(x0, y0, x1, y1, n=5.0):
    """Superellipse: the continuous-corner shape macOS icons use."""
    import math
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    a, b = (x1 - x0) / 2, (y1 - y0) / 2
    pts = []
    for i in range(720):
        t = i / 720 * 2 * math.pi
        c, s = math.cos(t), math.sin(t)
        x = cx + a * math.copysign(abs(c) ** (2 / n), c)
        y = cy + b * math.copysign(abs(s) ** (2 / n), s)
        pts.append((x * SS, y * SS))
    mask = Image.new("L", (SIZE * SS, SIZE * SS), 0)
    ImageDraw.Draw(mask).polygon(pts, fill=255)
    return mask


def vertical_gradient(top, bottom, y0, y1, w=SIZE, h=SIZE):
    strip = Image.new("RGBA", (1, 256))
    for i in range(256):
        strip.putpixel((0, i), blend(top, bottom, i / 255) + (255,))
    img = Image.new("RGBA", (w * SS, h * SS), top + (255,))
    band = strip.resize((w * SS, max(1, round((y1 - y0) * SS))), Image.Resampling.BILINEAR)
    img.paste(band, (0, round(y0 * SS)))
    img.paste(bottom + (255,), (0, round(y1 * SS), w * SS, h * SS))
    return img


def fill(color, mask):
    layer = Image.new("RGBA", mask.size, color[:3] + (255,))
    alpha = mask if len(color) == 3 else mask.point(lambda v: v * color[3] // 255)
    layer.putalpha(alpha)
    return layer


def shadow(mask, blur, dy, opacity):
    shifted = ImageChops.offset(mask, 0, round(dy * SS))
    soft = shifted.filter(ImageFilter.GaussianBlur(blur * SS))
    return fill((0, 0, 0, round(255 * opacity)), soft)


def kmark_mask(cx, cy, height, w=SIZE, h=SIZE):
    """The K: a rounded stem and two arms that meet on the stem, drawn as one shape."""
    unit = height / 200
    stroke = 46 * unit
    left = cx - 78 * unit
    top, bottom = cy - 100 * unit, cy + 100 * unit
    mid = cy + 4 * unit
    mask = Image.new("L", (w * SS, h * SS), 0)
    d = ImageDraw.Draw(mask)

    def bar(p, q):
        (x0, y0), (x1, y1) = p, q
        r = stroke / 2
        import math
        ang = math.atan2(y1 - y0, x1 - x0)
        nx, ny = -math.sin(ang) * r, math.cos(ang) * r
        d.polygon([((x0 + nx) * SS, (y0 + ny) * SS), ((x1 + nx) * SS, (y1 + ny) * SS),
                   ((x1 - nx) * SS, (y1 - ny) * SS), ((x0 - nx) * SS, (y0 - ny) * SS)], fill=255)
        for x, y in ((x0, y0), (x1, y1)):
            d.ellipse(box(x - r, y - r, x + r, y + r), fill=255)

    r = stroke / 2
    bar((left + r, top + r), (left + r, bottom - r))                     # stem
    bar((left + r + 6 * unit, mid), (left + 150 * unit - r, top + r))    # upper arm
    bar((left + 52 * unit, mid - 18 * unit), (left + 156 * unit - r, bottom - r))  # leg
    return mask


def stack_geometry():
    """Three cards receding upward. Returns [(rect, radius)] back to front."""
    top = 262
    return [
        ((332, top, 692, top + 200), 46),
        ((292, top + 66, 732, top + 266), 54),
        ((252, top + 132, 772, top + 506), 66),
    ]


def draw_icon():
    img = canvas()
    body = squircle_mask(100, 100, 924, 924)

    img.alpha_composite(shadow(body, 20, 16, 0.50))
    field = vertical_gradient(FIELD_TOP, FIELD_BOTTOM, 100, 924)
    field.putalpha(body)
    img.alpha_composite(field)

    # Quiet mint bloom behind the stack, clipped to the field.
    bloom = Image.new("L", img.size, 0)
    ImageDraw.Draw(bloom).ellipse(box(212, 360, 812, 900), fill=255)
    bloom = bloom.filter(ImageFilter.GaussianBlur(70 * SS))
    bloom = ImageChops.multiply(bloom, body).point(lambda v: v * 38 // 255)
    img.alpha_composite(fill(MINT, bloom))

    cards = stack_geometry()
    dark = blend(FIELD_TOP, FIELD_BOTTOM, 0.45)
    tones = [blend(dark, MINT, 0.20), blend(dark, MINT, 0.46)]
    for i, (rect, radius) in enumerate(cards[:2]):
        mask = rrect_mask(rect, radius)
        img.alpha_composite(shadow(mask, 14, 8, 0.45))
        img.alpha_composite(fill(tones[i], mask))
        # top edge light
        inner = ImageChops.subtract(mask, ImageChops.offset(mask, 0, 3 * SS))
        img.alpha_composite(fill((255, 255, 255, 34), inner))

    rect, radius = cards[2]
    mask = rrect_mask(rect, radius)
    img.alpha_composite(shadow(mask, 22, 14, 0.55))
    face = vertical_gradient(MINT_LIGHT, MINT_DEEP, rect[1], rect[3])
    face.putalpha(mask)
    img.alpha_composite(face)
    inner = ImageChops.subtract(mask, ImageChops.offset(mask, 0, 4 * SS))
    img.alpha_composite(fill((255, 255, 255, 120), inner))

    kcy = (rect[1] + rect[3]) / 2
    k = kmark_mask(512 + 2, kcy, 210)
    # Letterpress: a 3px light lip under the carved K, then the K itself.
    img.alpha_composite(fill((255, 255, 255, 70), ImageChops.offset(k, 0, 3 * SS)))
    img.alpha_composite(fill(INK, k))

    # Hairline rim on the field edge.
    rim = ImageChops.subtract(body, ImageChops.offset(body, 0, 3 * SS))
    img.alpha_composite(fill((255, 255, 255, 46), rim))
    return img.resize((SIZE, SIZE), Image.Resampling.LANCZOS)


def draw_glyph():
    """Monochrome template mark: black on transparent, for menu bar or docs use."""
    img = canvas()
    gap = 22
    cards = stack_geometry()
    black = (0, 0, 0)
    for i, (rect, radius) in enumerate(cards):
        x0, y0, x1, y1 = rect
        if i > 0:
            halo = rrect_mask((x0 - gap, y0 - gap, x1 + gap, y1 + gap), radius + gap)
            img.paste((0, 0, 0, 0), mask=halo)
        img.alpha_composite(fill(black, rrect_mask(rect, radius)))
    rect = cards[2][0]
    k = kmark_mask(514, (rect[1] + rect[3]) / 2, 210)
    img.paste((0, 0, 0, 0), mask=k)
    img = img.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    bbox = img.getbbox()
    return img.crop(bbox).resize((512, round(512 * (bbox[3] - bbox[1]) / (bbox[2] - bbox[0]))),
                                 Image.Resampling.LANCZOS)


def mono(size, index=0):
    return ImageFont.truetype("/System/Library/Fonts/Menlo.ttc", size, index=index)


def draw_banner(icon):
    w, h = 1280, 640
    banner = vertical_gradient(FIELD_TOP, FIELD_BOTTOM, 0, h, w, h).convert("RGBA")
    banner = banner.resize((w, h), Image.Resampling.LANCZOS)

    glow = Image.new("L", (w, h), 0)
    ImageDraw.Draw(glow).ellipse((-120, 40, 620, 700), fill=255)
    glow = glow.filter(ImageFilter.GaussianBlur(110)).point(lambda v: v * 46 // 255)
    banner.alpha_composite(Image.composite(Image.new("RGBA", (w, h), MINT + (255,)),
                                           Image.new("RGBA", (w, h), (0, 0, 0, 0)), glow))

    mark = icon.resize((380, 380), Image.Resampling.LANCZOS)
    banner.alpha_composite(mark, (110, 130))

    d = ImageDraw.Draw(banner)
    x = 560
    d.text((x, 168), "koppy", font=mono(124, 1), fill=TEXT)
    d.text((x, 330), "clipboard history that stays", font=mono(34), fill=QUIET)
    d.text((x, 374), "on your Mac.", font=mono(34), fill=QUIET)

    # Keycaps for the global shortcut.
    kx, ky = x, 458
    for label, width in (("ctrl", 124), ("opt", 108), ("V", 76)):
        d.rounded_rectangle((kx, ky, kx + width, ky + 70), radius=14,
                            fill=KEY_FILL, outline=KEY_EDGE, width=2)
        tw = d.textlength(label, font=mono(30, 1))
        d.text((kx + (width - tw) / 2, ky + 17), label, font=mono(30, 1), fill=MINT)
        kx += width + 16
    d.text((x, 562), "No network code. No account. Apple silicon.", font=mono(22), fill=QUIET)
    return banner


icon = draw_icon()
icon.save(assets / "Koppy-icon-1024.png")
draw_glyph().save(assets / "Koppy-glyph.png")
draw_banner(icon).convert("RGB").save(assets / "Koppy-banner.png")

sizes = ((16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
         (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
         (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
         (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
         (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"))

with TemporaryDirectory(prefix="KoppyIcon-") as temporary:
    iconset = Path(temporary) / "Koppy.iconset"
    iconset.mkdir()
    for pixels, name in sizes:
        icon.resize((pixels, pixels), Image.Resampling.LANCZOS).save(iconset / name)
    subprocess.run(["iconutil", "-c", "icns", str(iconset),
                    "-o", str(root / "Resources/Koppy.icns")], check=True)

print(root / "Resources/Koppy.icns")
