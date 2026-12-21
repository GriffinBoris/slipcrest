"""Original Slipcrest dye sublimation & helmet graphic, for tools/rider.py.

Run with python3 (Pillow). RGB are linear area masks for team dye, bone, and
safety yellow. Ink lives in the unprinted region. Leave a bleed around each
piece to keep its stitching and edge colours intact through MIP selection.
"""

from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
FONT = ROOT / "assets/fonts/BarlowCondensed-BlackItalic.ttf"
out = Image.new("RGB", (2048, 2048))
ink = (0, 0, 0)
iron = (0, 11, 0)
bone = (0, 248, 0)
stitch = (0, 70, 0)
dye = (255, 0, 0)
blood = (126, 0, 0)
flash = (0, 0, 255)
clay = (255, 28, 0)


def piece(x, y, w, h, base):
    global tile, pen
    tile = Image.new("RGB", (w, h), base)
    pen = ImageDraw.Draw(tile)
    return lambda: out.paste(tile, (x, y))


def cut(points, col):
    pen.polygon(points, col)


def twin(x, points, col):
    for f in (-1, 1):
        cut([(x + a * f, b) for a, b in points], col)


def text(x, y, name, w, h, col, stroke=0, outline=ink):
    # Typeset tight athletic lettering at the actual fabric scaling, with
    # ink traps around race numbers for distance legibility.
    font = ImageFont.truetype(FONT, 300)
    left, t, r, b = font.getbbox(name)
    m = Image.new("L", (r - left + 2 * stroke, b - t + 2 * stroke))
    d = ImageDraw.Draw(m)
    layers = [(stroke, outline), (0, col)] if stroke else [(0, col)]
    for n, c in layers:
        d.text((stroke - left, stroke - t), name, 255, font=font, stroke_width=n)
        out_w = w + round(2 * w * stroke / (r - left))
        out_h = h + round(2 * h * stroke / (b - t))
        tile.paste(
            c,
            (x - out_w // 2, y - out_h // 2, x - out_w // 2 + out_w, y - out_h // 2 + out_h),
            m.resize((out_w, out_h), Image.Resampling.LANCZOS),
        )
        m.paste(0, (0, 0, *m.size))


def crest(x, y, w, h, c):
    for j in range(3):
        a = x - w * 0.5 + j * w * 0.24
        cut(
            [
                (a, y + h * 0.52),
                (a + w * 0.32, y - h * 0.48),
                (a + w * 0.506, y - h * 0.48),
                (a + w * 0.186, y + h * (0.52 - 0.125 * j)),
            ],
            c,
        )


def hem(points):
    pen.line(points, ink, 7)
    pen.line(points, stitch, 2)


def punch(x, y, w, h):
    for v in range(y, y + h, 11):
        for u in range(x + (v // 11 % 2) * 6, x + w, 12):
            pen.ellipse([u - 2, v - 2, u + 2, v + 2], ink)
            pen.line((u - 1, v + 3, u + 1, v + 3), stitch, 1)


save = piece(0, 0, 2048, 840, iron)
for x in (0, 1024, 2048):
    punch(x - 77, 22, 154, 804)
for x in (512, 1536):
    for j in range(4):
        twin(x, [(218 + j * 27, 785), (256 + j * 27, 350), (263 + j * 27, 325), (241 + j * 27, 785)], ink)
    twin(
        x, [(268, 826), (362, 513), (474, 275), (416, 366), (362, 53), (276, 0), (196, 0), (304, 229)], ink
    )
    twin(x, [(203, 0), (238, 0), (389, 191), (343, 114), (460, 194), (359, 441), (326, 262)], dye)
    twin(x, [(140, 0), (198, 0), (307, 211), (272, 180)], blood)
    twin(x, [(172, 0), (245, 0), (324, 144), (272, 109)], bone)
    twin(x, [(384, 375), (293, 644), (329, 600), (268, 799), (307, 734), (413, 425)], dye)
    twin(x, [(366, 378), (269, 606), (300, 487)], flash)
    for s in (-1, 1):
        hem([(x + 125 * s, 16), (x + 325 * s, 209), (x + 379 * s, 433), (x + 294 * s, 832)])
    pen.line((x - 299, 735, x + 300, 735), ink, 75)
    for j in range(22):
        u = x - 286 + j * 25
        cut([(u, 757), (u + 30, 706), (u + 41, 706), (u + 11, 757)], iron)
    pen.line((x - 305, 689, x + 304, 689), dye, 8)
    pen.line((x - 298, 712, x + 297, 712), blood, 3)
    # Offset rows of pinholes on the lightweight race mesh.
    for y in range(182, 721, 8):
        for x1 in range(x - 272 + (y // 8 % 2) * 4, x + 273, 8):
            if abs(x1 - x) > 138:
                pen.line((x1, y, x1, y + 1), ink, 2)

# Rear cut and front team inscription.
text(1536, 172, "SLIPCREST", 405, 71, bone)
pen.line((1331, 223, 1740, 223), dye, 7)
for x, name, w in ((1424, "1", 149), (1614, "7", 209)):
    text(x, 426, name, w, 332, ink, 4, bone)
    text(x, 426, name, w - 27, 309, bone)
crest(1536, 647, 105, 44, flash)
text(1536, 734, "M X    /    R A C I N G", 196, 23, bone)
for x in (512, 1536):
    for off in (-204, 204):
        for k in range(3):
            u = x + off
            v = 630 + k * 10
            pen.line((u - 32, v, u + 32, v), stitch, 4)
crest(512, 198, 226, 136, dye)
text(511, 324, "SLIPCREST", 539, 100, bone)
text(512, 420, "M O T O   D I V I S I O N", 349, 32, flash)
text(511, 566, "17", 136, 135, bone, 6, ink)
for j in range(5):
    twin(512, [(88 + 24 * j, 510), (99 + 24 * j, 510), (166 + 24 * j, 619), (155 + 24 * j, 619)], dye)
save()

save = piece(0, 840, 2048, 580, bone)
for x in (512, 1536):
    twin(
        x,
        [(0, 0), (50, 0), (137, 205), (292, 68), (267, 105), (441, 0), (550, 0), (542, 363), (152, 278)],
        ink,
    )
    twin(x, [(47, 0), (118, 0), (119, 117), (331, 0), (412, 0), (135, 199)], dye)
    twin(x, [(150, 202), (371, 101), (334, 129), (546, 56), (524, 107)], dye)
    twin(x, [(217, 196), (504, 124), (504, 133)], flash)
    twin(x, [(11, 236), (86, 239), (496, 162), (488, 206)], bone)
    twin(x, [(79, 530), (178, 401), (316, 302), (500, 343), (511, 535), (364, 445)], dye)
    twin(x, [(0, 464), (99, 403), (495, 377), (501, 401)], ink)
    twin(x, [(0, 567), (152, 480), (386, 431), (318, 450), (521, 466), (510, 583), (0, 583)], ink)
    twin(x, [(49, 557), (198, 487), (429, 447), (287, 486)], bone)
    crest(x, 210, 117, 54, ink)
    crest(x, 499, 95, 32, ink)
for x in (0, 1024, 2048):
    twin(x, [(0, 245), (31, 202), (40, 202), (19, 255), (39, 288), (24, 297)], bone)
    text(x, 511, "M X", 86, 24, flash)
save()

save = piece(0, 1420, 2048, 110, ink)
for v in (12, 97):
    pen.line((0, v, 2048, v), iron, 6)
    for j in range(0, 2048, 12):
        pen.line((j, v, j + 7, v), stitch, 1)
for x in (512, 1536):
    crest(x, 56, 106, 57, flash)
for x in (176, 1872):
    text(x, 55, "SLIPCREST", 282, 55, bone)
for x in (847, 1201):
    for j in range(5):
        u = x - 130 + j * 53
        cut([(u, 92), (u + 55, 18), (u + 88, 18), (u + 33, 92)], bone if j < 3 else dye)
for x in (0, 1024, 2048):
    crest(x, 55, 111, 52, dye)
save()

# Continuous underarm gussets. Each panel runs from cuff to sleevehead and
# meets at the original side seam. Leg and sleeve prints face outward.
for n, (x, w) in enumerate(((0, 721), (721, 636), (1357, 691))):
    save = piece(x, 1530, w, 518, ink)
    punch(13, 7, w - 24, 494)
    c = w // 2
    twin(c, [(0, 0), (0.30 * w, 0), (0.38 * w, 420), (0.26 * w, 510), (0, 518)], dye if n < 2 else iron)
    twin(
        c,
        [(0, 0), (0.31 * w, 0), (0.38 * w, 192), (0.25 * w, 141), (0.29 * w, 193), (0, 89)],
        bone if n == 0 else ink,
    )
    twin(
        c,
        [(0, 94), (0.276 * w, 204), (0.34 * w, 264), (0.235 * w, 199), (0, 128)],
        ink if n == 0 else blood,
    )
    twin(c, [(0, 505), (0.4 * w, 519), (0.34 * w, 343), (0.21 * w, 241), (0.24 * w, 298), (0, 168)], ink)
    twin(c, [(0, 429), (0.39 * w, 530), (0.38 * w, 482), (0.22 * w, 402)], dye)
    for f in (-1, 1):
        hem([(c + f * 0.27 * w, 9), (c + f * 0.325 * w, 226), (c + f * 0.383 * w, 507)])
    if n == 0:
        text(c - 37, 300, "1", 47, 119, bone, 4, ink)
        text(c + 29, 300, "7", 69, 119, bone, 4, ink)
        text(c, 392, "MX DIVISION", 151, 24, flash)
    elif n == 1:
        crest(c, 92, 124, 69, bone)
        text(c, 311, "CREST", 179, 53, bone)
        text(c, 371, "R A C I N G", 155, 20, dye)
    else:
        text(c, 119, "MX", 191, 79, bone)
        twin(c, [(0, 179), (0.28 * w, 287), (0.25 * w, 294), (0, 243)], dye)
        crest(c, 315, 180, 81, bone)
        crest(c, 208, 87, 28, flash)
    save()
out.save(ROOT / "assets/rides/racing_kit.png", optimize=True)
