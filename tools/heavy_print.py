"""Opaque livery, inspection plates and instruments for the two desert racers.

Generate with python3 tools/heavy_print.py (Pillow). Use the game's bundled
typefaces. Panels have a 6-pixel inset in heavy.py to allow mip filtering.
"""

from pathlib import Path
from math import sin, cos
from PIL import Image, ImageDraw, ImageFont

ASSETS = Path(__file__).resolve().parents[1] / "assets"
SHEET = Image.new("RGB", (2048, 2048))
WHITE, BLACK, GOLD = "#fff8e6", "#11151b", "#ffae04"
OCHRE, ORANGE, BLUE = "#ff631a", "#ef290c", "#167cbd"


def tile(x, y, w, h, bg):
    d.rectangle((x, y, x + w - 1, y + h - 1), bg)

    def poly(points, color):
        d.polygon([(x + i, y + j) for i, j in points], color)

    def label(text, i, j, width, height, color=WHITE, angle=0, normal=False):
        font = ImageFont.truetype(
            str(ASSETS / "fonts" / ("Outfit.ttf" if normal else "BarlowCondensed-BlackItalic.ttf")), 260
        )
        a, b, c, e = font.getbbox(text)
        mask = Image.new("L", (c - a, e - b))
        ImageDraw.Draw(mask).text((-a, -b), text, font=font, fill=255)
        mask = mask.resize((width * 2, height * 2), Image.Resampling.LANCZOS)
        mask = mask.rotate(angle, resample=Image.Resampling.BICUBIC, expand=True)
        mask = mask.resize((mask.width // 2, mask.height // 2), Image.Resampling.LANCZOS)
        xx, yy = x + i - mask.width // 2, y + j - mask.height // 2
        SHEET.paste(color, (xx, yy, xx + mask.width, yy + mask.height), mask)

    return poly, label


d = ImageDraw.Draw(SHEET)
for i, code in enumerate(["24", "51"]):
    start = i * 1024
    c1, c2 = (ORANGE, OCHRE) if not i else (BLUE, GOLD)
    # Symmetric number panels fit heavily crowned door skins.
    p, t = tile(start, 0, 1024, 640, BLACK)
    p([(0, 0), (1024, 0), (1024, 281), (610, 414), (0, 555)], "#20232b" if not i else "#112642")
    p([(0, 110), (589, 0), (918, 0), (0, 144)], c1)
    for j in range(13):
        x = j * 89 - 82
        p([(x, 410), (x + 88, 162), (x + 149, 162), (x + 102, 312)], BLACK)
    p([(0, 516), (636, 417), (1024, 124), (1024, 640), (0, 640)], c1)
    p([(0, 580), (723, 465), (1024, 230), (1024, 465), (609, 556), (0, 640)], c2)
    p([(0, 491), (618, 401), (909, 214), (640, 424), (0, 551)], WHITE)
    p([(0, 542), (618, 433), (391, 481), (0, 557)], c2)
    p([(0, 619), (612, 535), (1024, 314), (1024, 640), (0, 640)], BLACK)
    for j in range(6):
        x = j * 37
        p(
            [
                (x, 424 - x // 7),
                (x + 118, 120 - x // 7),
                (x + 136, 118 - x // 7),
                (x + 21, 421 - x // 7),
            ],
            "#353941",
        )
    t("PRO   /   " + ("UNLIMITED" if i else "TURBO"), 370, 98, 224, 28, WHITE, 8, True)
    t(code, 466, 271, 395, 240, c2, 8)
    t(code, 456, 261, 395, 240, WHITE, 8)
    t("SLIPCREST", 767, 548, 351, 78, WHITE, 6)
    t("ENDURANCE   DIVISION", 759, 609, 245, 19, c2, 6, True)
    t("APEX", 802, 124, 187, 64)
    t("W O R K S", 797, 174, 149, 16, c2, 0, True)
    # Roof / hood racing panel, usable at a distance and from the chase camera.
    p, t = tile(start, 640, 1024, 640, BLACK)
    for j in range(2):

        def sym(pts, col):
            p([(1024 - x if j else x, y) for x, y in pts], col)

        sym([(0, 0), (245, 0), (36, 393), (115, 640), (0, 640)], c1)
        sym([(64, 0), (275, 0), (87, 296)], WHITE)
        sym([(223, 640), (35, 420), (229, 164), (105, 396)], c2)
        sym([(226, 640), (72, 570), (201, 507)], c1)
        for k in range(9):
            x = k * 12
            sym(
                [(153 + x, 424 + x), (220 + x, 189 + x), (218 + x, 233 + x), (163 + x, 429 + x)],
                "#303338",
            )
    t("SLIPCREST", 512, 75, 496, 90)
    t(code, 522, 345, 453, 366, c2)
    t(code, 509, 335, 453, 366)
    t("F A C T O R Y    R A C I N G", 512, 579, 421, 32, WHITE, 0, True)
    # Long badges for air dams, ribs and sill boards.
    p, t = tile(start, 1280, 1024, 192, BLACK)
    t("SLIPCREST", 509, 96, 651, 132)
    for j in range(3):
        for x in (36, 862):
            a = x + j * 39
            p([(a, 34), (a + 29, 34), (a + 4, 154), (a - 25, 154)], (c1, c2, WHITE)[j])
    p, t = tile(start, 1472, 512, 256, BLACK)
    p([(0, 12), (512, 12), (512, 53), (0, 53)], c1)
    t("DESERT     /     OPEN", 255, 32, 286, 23)
    t(("TT-" if i else "SC-") + code, 250, 140, 410, 136)
    t("N°  " + code + "     •     SLIPCREST", 256, 228, 217, 18, c2, 0, True)
    p, t = tile(start + 512, 1472, 512, 256, WHITE)
    p([(6, 10), (506, 10), (506, 246), (6, 246)], BLACK)
    t(code, 256, 117, 245, 166)
    t("PRO  " + ("TRUCK" if i else "TURBO"), 256, 225, 189, 21, c2)
    p, t = tile(start, 1728, 512, 320, "#212833")
    for j in range(5):
        a = j * 101
        p([(a, 143), (a + 88, 143), (a + 88, 147), (a, 147)], "#465164")
        t(["LIGHT", "FAN", "FUEL", "IGN", "AUX"][j], 59 + a, 71, 73, 25, WHITE, 0, True)
        t(["LO", "AUTO", "ON", "ARM", "12V"][j], 59 + a, 243, 63, 25, c2, 0, True)
    t("C I R C U I T    " + ("51" if i else "24"), 256, 127, 320, 24)
    t("MASTER", 256, 186, 227, 29, c2)
    p, t = tile(start + 512, 1728, 512, 320, "#1a2428")
    # Static route card, fixed on the passenger's dash opposite the live gauges.
    for j in range(20):
        path = [
            (
                start + 512 + u,
                1728 + 32 + j * 14 + sin(0.04 * u + j * 0.15) * 23 + cos(0.029 * u - j * 0.2) * 12,
            )
            for u in range(24, 496, 4)
        ]
        d.line(path, "#394547", 2)
    d.line(
        [
            (start + 512 + u, 1728 + v)
            for u, v in [
                (62, 256),
                (116, 126),
                (178, 106),
                (209, 190),
                (278, 184),
                (396, 100),
                (430, 129),
                (468, 80),
            ]
        ],
        GOLD,
        7,
    )
    for u, v in [(62, 256), (209, 190), (468, 80)]:
        d.ellipse(
            (start + 512 + u - 8, 1728 + v - 8, start + 512 + u + 8, 1728 + v + 8), WHITE, ORANGE, 4
        )
    p([(0, 0), (511, 0), (511, 57), (0, 57)], BLACK)
    t("STAGE     01", 105, 32, 162, 26)
    t("ROADBOOK", 410, 32, 131, 20, WHITE, 0, True)
    t("START", 115, 273, 72, 17)
    t("CP 1", 248, 214, 53, 16)
    t("FINISH", 448, 156, 78, 16)
# The two cabs share a roadbook island. Use the second slot for two
# original component marks on the truck's removable fiberglass arches.
for i, name in enumerate(["APEX", "DUNE LAB"]):
    p, t = tile(1536, 1728 + 160 * i, 512, 160, BLACK)
    t(name, 292, 79, 344, 84)
    for k in range(3):
        x = 42 + 22 * k
        p([(x, 37), (x + 13, 37), (x - 11, 121), (x - 24, 121)], (BLUE, GOLD, WHITE)[k])
SHEET.save(ASSETS / "rides/heavy_print.png", optimize=True)
