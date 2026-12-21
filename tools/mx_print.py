"""Create the MX 450 racing print. Requires Pillow and our bundled Barlow typeface.

RGB encodes pigment coverage (garage paint, porcelain, gold). Black leaves
graphite exposed. The engine applies clearcoat and wear after mixing inks.
"""

from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ASSETS = Path(__file__).resolve().parents[1] / "assets"
SHEET = Image.new("RGB", (2048, 2048))
RED = (255, 0, 0)
WHITE = (0, 255, 0)
GOLD = (0, 0, 255)
INK = (0, 0, 0)
SMOKE = (0, 8, 0)
OXIDE = (137, 0, 0)


def label(tile, text, x, y, w, h, color, angle=0, mirror=False):
    # Author as vectors via the font outline at 2x scale, so the small print
    # on the silencer and chain guard survives anisotropic filtering.
    font = ImageFont.truetype(str(ASSETS / "fonts/BarlowCondensed-BlackItalic.ttf"), 440)
    left, top, right, bottom = font.getbbox(text)
    mask = Image.new("L", (right - left, bottom - top))
    ImageDraw.Draw(mask).text((-left, -top), text, font=font, fill=255)
    mask = mask.resize((w * 2, h * 2), Image.Resampling.LANCZOS)
    if mirror:
        mask = mask.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    mask = mask.rotate(angle, resample=Image.Resampling.BICUBIC, expand=True)
    mask = mask.resize((mask.width // 2, mask.height // 2), Image.Resampling.LANCZOS)
    tile.paste(
        color,
        (
            x - mask.width // 2,
            y - mask.height // 2,
            x - mask.width // 2 + mask.width,
            y - mask.height // 2 + mask.height,
        ),
        mask,
    )


def board(mirror):
    tile = Image.new("RGB", (1024, 512), RED)
    d = ImageDraw.Draw(tile)
    d.polygon([(0, 34), (522, 90), (987, 169), (839, 491), (665, 509)], INK)
    d.polygon([(0, 0), (709, 168), (471, 94), (0, 13)], WHITE)
    d.polygon([(0, 40), (527, 99), (720, 136), (889, 153), (611, 144)], GOLD)
    d.polygon([(210, 137), (771, 213), (1015, 138), (794, 451)], SMOKE)
    d.polygon([(125, 66), (503, 159), (748, 141), (509, 126)], WHITE)
    d.polygon([(200, 85), (521, 170), (673, 153), (522, 181)], RED)
    d.polygon([(597, 493), (855, 296), (958, 154), (868, 365)], GOLD)
    d.polygon([(492, 469), (736, 397), (839, 318), (702, 466)], RED)
    d.polygon([(248, 129), (518, 299), (384, 183)], RED)
    for i in range(8):
        x = 407 + i * 24
        d.polygon(
            [(x, 216 + i * 21), (x + 44, 245 + i * 18), (x + 83, 331 + i * 17), (x + 37, 308 + i * 17)],
            INK,
        )
    label(tile, "17", 649, 272, 232, 162, GOLD, -9, mirror)
    label(tile, "17", 644, 267, 232, 162, WHITE, -9, mirror)
    label(tile, "SC   /   450", 686, 389, 89, 19, WHITE, 14, mirror)
    return tile


def cowl(mirror):
    tile = Image.new("RGB", (1024, 640), RED)
    d = ImageDraw.Draw(tile)
    d.polygon([(0, 22), (571, 12), (709, 30), (42, 295)], INK)
    d.polygon([(0, 567), (774, 442), (1024, 93), (972, 611), (0, 639)], INK)
    d.polygon([(0, 145), (777, 0), (226, 182)], WHITE)
    d.polygon([(0, 182), (461, 83), (82, 204)], GOLD)
    d.polygon([(0, 517), (996, 106), (652, 217), (240, 335)], OXIDE)
    d.polygon([(145, 506), (272, 418), (970, 108), (778, 240), (391, 391)], INK)
    d.polygon([(135, 499), (338, 357), (922, 128), (813, 225), (273, 453)], WHITE)
    d.polygon([(269, 482), (859, 235), (841, 258), (460, 445)], GOLD)
    d.polygon([(128, 584), (384, 462), (707, 344), (237, 606)], INK)
    d.polygon([(385, 544), (744, 319), (742, 365), (385, 551)], WHITE)
    d.polygon([(324, 606), (458, 523), (581, 474), (380, 609)], RED)
    for j in range(11):
        x = 133 + 16 * j
        d.polygon(
            [(x, 409 - j * 9), (x + 19, 310 - j * 6), (x + 24, 308 - j * 6), (x + 5, 405 - j * 9)], INK
        )
    for j in range(9):
        x = 543 + 37 * j
        d.polygon(
            [(x, 517 - j * 14), (x + 57, 446 - j * 16), (x + 71, 439 - j * 16), (x + 31, 493 - j * 14)],
            RED,
        )
    label(tile, "SLIPCREST", 558, 255, 489, 115, INK, 20, mirror)
    label(tile, "SLIPCREST", 553, 249, 489, 115, WHITE, 20, mirror)
    label(tile, "MX 450", 466, 146, 181, 35, INK, 19, mirror)
    label(tile, "FACTORY RACING", 613, 462, 195, 29, WHITE, 29, mirror)
    return tile


def nose():
    tile = Image.new("RGB", (512, 512), WHITE)
    d = ImageDraw.Draw(tile)
    d.polygon([(0, 0), (512, 0), (498, 108), (313, 137), (138, 137), (0, 111)], RED)
    d.polygon([(18, 99), (156, 109), (412, 97), (503, 72), (473, 413), (39, 424)], INK)
    d.polygon([(47, 102), (181, 123), (406, 110), (474, 93), (442, 395), (75, 404)], WHITE)
    d.polygon([(31, 95), (194, 117), (395, 104), (478, 84), (432, 106), (195, 128)], GOLD)
    label(tile, "SLIPCREST", 256, 66, 279, 46, WHITE)
    label(tile, "17", 259, 251, 243, 210, RED)
    label(tile, "17", 249, 246, 243, 210, INK)
    d.rectangle((0, 399, 512, 512), RED)
    return tile


def wing(rear):
    tile = Image.new("RGB", (512, 896), RED)
    d = ImageDraw.Draw(tile)
    for s in [-1, 1]:

        def stripe(pts, color):
            d.polygon([(256 + x * s, y) for x, y in pts], color)

        stripe([(28, 0), (239, 357), (168, 893), (91, 785), (177, 388)], INK)
        stripe([(51, 2), (210, 277), (173, 599), (135, 314)], WHITE)
        stripe([(130, 293), (164, 373), (123, 732), (124, 447)], GOLD)
        stripe([(15, 503), (54, 590), (47, 756)], OXIDE)
        for i in range(8):
            x = 110 - i * 4
            stripe(
                [(x, 138 + i * 44), (x + 33, 197 + i * 44), (x + 33, 209 + i * 44), (x, 161 + i * 44)],
                RED,
            )
    label(tile, "SC", 256, 107, 92, 52, INK, 180 if not rear else 0)
    label(tile, "SLIPCREST", 256, 409, 391, 102, WHITE, 90)
    label(tile, "17", 256, 792, 98, 87, WHITE)
    if rear:
        tile = tile.transpose(Image.Transpose.FLIP_TOP_BOTTOM).transpose(
            Image.Transpose.FLIP_LEFT_RIGHT
        )
    return tile


def guards():
    tile = Image.new("RGB", (512, 512), RED)
    d = ImageDraw.Draw(tile)
    d.polygon([(0, 73), (330, 186), (512, 123), (512, 386), (274, 387), (0, 342)], INK)
    d.polygon([(12, 100), (339, 204), (500, 146), (436, 201), (273, 214)], GOLD)
    d.polygon([(14, 161), (187, 220), (387, 225), (396, 359), (212, 371), (16, 322)], WHITE)
    label(tile, "SC", 249, 281, 222, 147, INK)
    return tile


def hand_guards():
    tile = Image.new("RGB", (512, 256), RED)
    d = ImageDraw.Draw(tile)
    d.polygon([(66, 35), (503, 87), (320, 237), (0, 188)], INK)
    d.polygon([(0, 33), (512, 98), (391, 122), (51, 84)], WHITE)
    d.polygon([(0, 57), (416, 177), (221, 186), (0, 117)], GOLD)
    label(tile, "SC", 267, 138, 182, 87, WHITE)
    return tile


def exhaust():
    tile = Image.new("RGB", (512, 256), INK)
    d = ImageDraw.Draw(tile)
    d.polygon([(21, 44), (480, 18), (453, 193), (62, 236)], RED)
    d.polygon([(42, 46), (462, 42), (398, 195), (79, 197)], INK)
    d.polygon([(52, 201), (475, 157), (396, 215)], GOLD)
    label(tile, "APEX", 239, 105, 272, 88, WHITE)
    label(tile, "TITANIUM     /     SC-R", 252, 172, 252, 26, WHITE)
    return tile


for x, reverse in [(0, False), (1024, True)]:
    SHEET.paste(board(reverse), (x, 0))
    SHEET.paste(cowl(reverse), (x, 512))
SHEET.paste(nose(), (0, 1152))
SHEET.paste(guards(), (512, 1152))
SHEET.paste(wing(False), (1024, 1152))
SHEET.paste(wing(True), (1536, 1152))
SHEET.paste(hand_guards(), (0, 1664))
SHEET.paste(exhaust(), (512, 1664))
# Swingarm inlay with exposed graphite beneath the clear laminate.
for x, mirror in [(0, False), (512, True)]:
    guard = Image.new("RGB", (512, 128), INK)
    paint = ImageDraw.Draw(guard)
    for k in range(3):
        u = k * 22
        paint.polygon(
            [(u + 25, 26), (u + 42, 26), (u + 71, 98), (u + 54, 98)], WHITE if k == 2 else RED
        )
    label(guard, "SC PERFORMANCE", 273, 65, 289, 51, WHITE, 0, mirror)
    paint.polygon([(100, 109), (452, 109), (482, 94), (171, 103)], GOLD)
    SHEET.paste(guard, (x, 1920))
SHEET.save(ASSETS / "rides/mx_print.png", optimize=True)
