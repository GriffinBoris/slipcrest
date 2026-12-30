"""Pack the wall scans and paint the signs for tools/town.py.

Fetch the scans first with python3 tools/ground-sources.py --town. Each layer of
town.png holds how much paint is left in red, ranked so that a share of the
surface is a threshold, its shading in green and the slope of the relief in blue
and alpha. town_signs.png is colour with the paint's coverage in alpha.
"""

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

from town_layout import BOARDS, SHEET, SIGNS, cell

ROOT = Path(__file__).resolve().parents[1]
REFS = ROOT / "build/town/refs"
FONT = ROOT / "assets/fonts"
SIZE = 1024
INK, BONE, FLAME, TEAL, SUN, RED = "#1d2426", "#efe3c4", "#c9502a", "#1f5f6b", "#dc9a30", "#a5301f"


def rank(field):
    order = np.empty(field.size, "f4")
    order[np.argsort(field, axis=None)] = np.linspace(0, 1, field.size)
    return order.reshape(field.shape)


def blur(field, r):
    f = np.fft.rfft2(field)
    y, x = np.fft.fftfreq(field.shape[0])[:, None], np.fft.rfftfreq(field.shape[1])[None]
    return np.fft.irfft2(f * np.exp(-2 * (np.pi * r) ** 2 * (x * x + y * y)), field.shape)


def load(name, channel):
    return np.asarray(Image.open(REFS / f"{name}-{channel}.jpg").convert("RGB").resize((SIZE, SIZE), Image.LANCZOS), "f4") / 255


def scan(name, paint):
    colour, normal = load(name, "Diffuse"), load(name, "nor_gl")
    light = colour @ np.array([0.27, 0.62, 0.11], "f4") * load(name, "AO")[..., 0]
    # Large stains stay in the red channel. Green keeps only what a new coat of
    # paint would still show.
    shade = np.clip(0.5 * light / (0.75 * blur(light, 40) + 0.25 * light.mean()), 0, 1)
    return np.stack([rank(paint(colour, light)), shade, normal[..., 0], normal[..., 1]], -1)


def surfaces():
    layers = [
        scan("rusty_metal_04", lambda c, l: (c[..., 2] - 0.75 * c[..., 0]) + 0.2 * l),
        scan("wood_peeling_paint_weathered", lambda c, l: blur(c[..., 2] - 0.8 * c[..., 0], 0.8)),
        scan("clay_plaster", lambda c, l: blur(l, 3) + 0.4 * l),
        scan("concrete_wall_006", lambda c, l: blur(l, 3) + 0.4 * l),
    ]
    stack = np.clip(np.concatenate(layers) * 255 + 0.5, 0, 255).astype("u1")
    Image.fromarray(stack, "RGBA").save(ROOT / "assets/ground/town.png", optimize=True)


def font(size, face="BarlowCondensed-BlackItalic.ttf", weight=700):
    f = ImageFont.truetype(str(FONT / face), size)
    if face == "Outfit.ttf":
        f.set_variation_by_axes([weight])
    return f


def fit(draw, box, text, colour, face="BarlowCondensed-BlackItalic.ttf", weight=700, shade=None, drop=5):
    """Set one line of type as large as its box allows."""
    left, top, right, bottom = box
    size = 400
    a = draw.textbbox((0, 0), text, font=font(size, face, weight))
    size = int(size * min((right - left) / (a[2] - a[0]), (bottom - top) / (a[3] - a[1])))
    f = font(size, face, weight)
    a = draw.textbbox((0, 0), text, font=f)
    x, y = (left + right - a[0] - a[2]) / 2, (top + bottom - a[1] - a[3]) / 2
    if shade:
        for k in range(drop, 0, -1):
            draw.text((x + k, y + k), text, font=f, fill=shade)
    draw.text((x, y), text, font=f, fill=colour)


def round_logo(draw, box):
    x0, y0, x1, y1 = box
    r = (x1 - x0) / 2
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    draw.ellipse(box, fill=BONE)
    draw.ellipse((x0 + 0.05 * r, y0 + 0.05 * r, x1 - 0.05 * r, y1 - 0.05 * r), fill=TEAL)
    draw.ellipse((x0 + 0.20 * r, y0 + 0.20 * r, x1 - 0.20 * r, y1 - 0.20 * r), fill=SUN)
    # A mesa against a low sun.
    for step, half in enumerate((0.34, 0.50, 0.72)):
        y = cy + (0.02 + 0.17 * step) * r
        draw.polygon([(cx - (half - 0.07) * r, y), (cx + (half - 0.07) * r, y), (cx + half * r, y + 0.20 * r), (cx - half * r, y + 0.20 * r)],
                     fill=(RED, FLAME, "#7d2618")[step])
    fit(draw, (cx - 0.5 * r, cy - 0.52 * r, cx + 0.5 * r, cy - 0.12 * r), "CW", INK)


def paint(name, w, h):
    image = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(image)

    def ground(colour, edge=None, inset=0):
        d.rectangle((0, 0, w, h), fill=colour)
        if edge:
            d.rectangle((inset, inset, w - 1 - inset, h - 1 - inset), outline=edge, width=max(4, h // 40))

    if name == "canopy":
        fit(d, (360, 26, 1200, 124), "COPPER WELLS", BONE, shade="#123a42", drop=6)
        fit(d, (1290, 42, 1700, 108), "FUEL  &  SERVICE", SUN, "Outfit.ttf", 760)
        round_logo(d, (214, 12, 340, 138))
        for i, c in enumerate((SUN, FLAME, RED)):
            d.rectangle((0, 60 + 14 * i, 190, 68 + 14 * i), fill=c)
            d.rectangle((1722, 60 + 14 * i, 2048, 68 + 14 * i), fill=c)
    elif name == "parts":
        ground("#d8c69c", RED, 14)
        fit(d, (50, 34, 610, 186), "PARTS", RED, shade=INK, drop=7)
        fit(d, (650, 46, 950, 120), "TIRES", INK)
        fit(d, (650, 134, 950, 186), "OIL + CHAIN", INK, "Outfit.ttf", 640)
        d.rectangle((50, 202, 950, 214), fill=RED)
    elif name == "service":
        ground("#1c4c57", BONE, 14)
        fit(d, (60, 32, 940, 168), "SERVICE", BONE, shade="#0d2a31", drop=7)
        fit(d, (110, 182, 890, 218), "WELDING   SUSPENSION   DIESEL", SUN, "Outfit.ttf", 660)
    elif name == "fuel":
        ground(BONE, FLAME, 12)
        fit(d, (40, 32, 330, 168), "FUEL", FLAME, shade=INK, drop=5)
        fit(d, (370, 46, 720, 100), "COLD DRINKS", INK, "Outfit.ttf", 700)
        fit(d, (370, 118, 720, 156), "BAIT  MAPS  WATER", TEAL, "Outfit.ttf", 660)
    elif name == "cafe":
        # Painted straight on the plaster, so the wall shows between the letters.
        fit(d, (30, 14, 610, 168), "CAFE", "#7c2a18", shade="#d29a4a", drop=8)
        fit(d, (60, 188, 580, 232), "GREEN CHILE  &  PIE", "#235661", "Outfit.ttf", 720)
    elif name == "post":
        ground("#3b2c20", "#b99a63", 10)
        fit(d, (36, 26, 596, 122), "TRADING POST", "#dcc48d", shade="#1d140d", drop=4)
        fit(d, (90, 140, 542, 174), "MAIL   HARDWARE   FEED", "#c98d4a", "Outfit.ttf", 640)
    elif name == "logo":
        round_logo(d, (4, 4, w - 5, h - 5))
    elif name == "pump":
        ground("#e8dcc0")
        d.rectangle((14, 14, w - 14, 104), fill="#10181a")
        for i, (label, price) in enumerate((("TOTAL $", "31.40"), ("GALLONS", "8.075"))):
            fit(d, (22, 24 + 40 * i, 80, 40 + 40 * i), label, "#91a39a", "Outfit.ttf", 600)
            fit(d, (90, 20 + 40 * i, w - 24, 48 + 40 * i), price, "#c9d9b8", "Outfit.ttf", 500)
        for i, (label, c) in enumerate((("87", FLAME), ("89", TEAL), ("91", INK))):
            x = 16 + 51 * i
            d.rounded_rectangle((x, 118, x + 45, 172), 6, fill=c)
            fit(d, (x + 8, 130, x + 37, 160), label, BONE, "Outfit.ttf", 800)
        fit(d, (16, 188, w - 16, 224), "NO SMOKING", RED)
    elif name == "prices":
        ground(BONE, INK, 4)
        round_logo(d, (64, 16, 176, 128))
        for i, (label, price) in enumerate((("REG", "3.89"), ("PLUS", "4.19"), ("DIESEL", "4.55"))):
            y = 142 + 80 * i
            d.rectangle((14, y, w - 14, y + 70), fill=(RED, TEAL, INK)[i])
            fit(d, (22, y + 24, 84, y + 48), label, BONE, "Outfit.ttf", 700)
            fit(d, (96, y + 12, w - 22, y + 58), price, BONE)
    elif name == "menu":
        ground("#20251f", "#8a6a43", 0)
        fit(d, (40, 22, 180, 62), "TODAY", "#e8dfc6")
        rng = np.random.default_rng(5)
        for i in range(11):
            y = 86 + 22 * i
            d.line((26, y, 26 + int(rng.uniform(70, 120)), y), fill="#c9c6b4", width=5)
            d.line((172, y, 198, y), fill="#d8b46a", width=5)
    elif name == "ice":
        ground("#dfe7e6", "#2b6a86", 6)
        fit(d, (26, 24, 234, 126), "ICE", "#2b6a86", shade="#a9c8d2", drop=6)
    elif name == "open":
        ground(RED, BONE, 8)
        fit(d, (32, 26, 228, 84), "OPEN", BONE)
    elif name == "cola":
        ground("#8f2018")
        d.polygon([(0, 214), (w, 130), (w, 186), (0, 270)], fill=BONE)
        fit(d, (20, 30, 180, 110), "COLD", BONE, shade="#4d0f0b", drop=4)
        for i in range(5):
            d.rounded_rectangle((26, 282 + 11 * i, 100, 289 + 11 * i), 3, fill="#d7cdb6")
        d.rectangle((126, 280, 178, 330), fill="#15100f")
    elif name == "danger":
        ground("#e0b23a", INK, 6)
        fit(d, (22, 24, 178, 66), "DANGER", INK)
        fit(d, (22, 82, 178, 112), "FLAMMABLE", RED, "Outfit.ttf", 800)
    elif name == "poster":
        ground("#d9c08c")
        d.polygon([(0, 130), (40, 78), (74, 104), (104, 64), (140, 120), (140, 192), (0, 192)], fill="#8c3a22")
        d.ellipse((84, 22, 122, 60), fill=FLAME)
        fit(d, (12, 140, 128, 180), "RALLY", BONE)
    elif name == "mail":
        ground("#24506e")
        fit(d, (16, 18, 154, 72), "US MAIL", BONE)
    elif name == "tyres":
        fit(d, (10, 12, 430, 178), "TIRES", BONE)
    elif name == "plate":
        ground("#6d2417", BONE, 8)
        fit(d, (30, 24, 398, 82), "IRON CUT", BONE)
        fit(d, (30, 96, 398, 126), "HARD HATS BEYOND THIS POINT", SUN, "Outfit.ttf", 700)
    else:
        ground("#24383b", BONE, 8)
        fit(d, (150 if len(name) > 6 else 380, 24, 874 if len(name) > 6 else 644, 88), name, BONE)
        for x in (30, 940):
            d.polygon([(x, 34), (x + 34, 55), (x, 76), (x + 14, 55)], fill=FLAME)
            d.polygon([(x + 24, 34), (x + 58, 55), (x + 24, 76), (x + 38, 55)], fill=FLAME)
    return image


def signs():
    atlas = Image.new("RGBA", SHEET, (0, 0, 0, 0))
    rng = np.random.default_rng(11)
    for name in [*SIGNS, *BOARDS]:
        x, y, w, h = cell(name)
        big = paint(name, w, h)
        rgba = np.asarray(big, "f4").copy()
        # The sun takes the reds first and the brush leaves the coat uneven.
        rgba[..., :3] *= 1 + rng.normal(0, 0.012, (h, w, 1)) + np.cumsum(rng.normal(0, 0.0015, (1, w, 1)), 1)
        atlas.paste(Image.fromarray(np.clip(rgba, 0, 255).astype("u1"), "RGBA"), (x, y))
    # Spread the colours under the clear parts, or mipmaps pull black into the edges.
    spread = atlas
    for _ in range(5):
        soft = spread.filter(ImageFilter.GaussianBlur(5))
        a = np.asarray(soft, "f4")
        fill = np.where(a[..., 3:] > 0.5, a[..., :3] / np.maximum(a[..., 3:] / 255, 0.002), a[..., :3])
        top = np.asarray(spread, "f4")
        keep = top[..., 3:] / 255
        spread = Image.fromarray(np.clip(np.concatenate([top[..., :3] * keep + fill * (1 - keep), np.maximum(top[..., 3:], 1)], -1), 0, 255).astype("u1"), "RGBA")
    out = np.concatenate([np.asarray(spread)[..., :3], np.asarray(atlas)[..., 3:]], -1)
    Image.fromarray(out, "RGBA").save(ROOT / "assets/ground/town_signs.png", optimize=True)


if __name__ == "__main__":
    surfaces()
    signs()
