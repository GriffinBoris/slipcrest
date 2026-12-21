"""Build vehicle vinyl ink masks with Pillow and the bundled Barlow typeface.

The first three inks encode workshop paint, porcelain and vermilion coverage.
Empty pixels are exposed graphite. The same trim rectangles are read by the
Blender builder to cut the vinyl pieces to size on moulded bodywork.
"""

from pathlib import Path

RECT = {
    "door": (0, 0, 1024, 448),
    "trail": (1024, 0, 1024, 448),
    "roof": (0, 448, 1024, 640),
    "bonnet": (1024, 448, 512, 640),
    "race": (1536, 448, 512, 384),
    "plate": (1536, 832, 512, 256),
    "scoop": (0, 1088, 512, 960),
    "tail": (512, 1088, 512, 960),
    "nose": (1024, 1088, 512, 640),
    "quad": (1536, 1088, 512, 320),
    "case": (1536, 1408, 512, 320),
    "back": (1024, 1728, 1024, 192),
    "label": (1024, 1920, 512, 128),
    "catch": (1536, 1920, 512, 128),
}

ASSETS = Path(__file__).resolve().parents[1] / "assets"
PAINT, MILK, FIRE = (255, 0, 0), (0, 255, 0), (0, 0, 255)
INK, SMOKE, GREY, DARK = (0, 0, 0), (0, 8, 0), (0, 82, 0), (85, 0, 0)


def build():
    from PIL import Image, ImageDraw, ImageFont

    sheet = Image.new("RGB", (2048, 2048))
    font = ImageFont.truetype(str(ASSETS / "fonts/BarlowCondensed-BlackItalic.ttf"), 400)

    def tile(name, base=INK):
        nonlocal canvas, x, y, draw
        if canvas:
            sheet.paste(canvas, (x, y))
        x, y, w, h = RECT[name]
        canvas = Image.new("RGB", (w, h), base)
        draw = ImageDraw.Draw(canvas)

    def word(text, cx, cy, w, h, color=MILK, angle=0):
        left, top, right, bottom = font.getbbox(text)
        stamp = Image.new("L", (right - left, bottom - top))
        ImageDraw.Draw(stamp).text((-left, -top), text, font=font, fill=255)
        stamp = stamp.resize((w * 2, h * 2), Image.Resampling.LANCZOS)
        stamp = stamp.rotate(angle, resample=Image.Resampling.BICUBIC, expand=True)
        stamp = stamp.resize((stamp.width // 2, stamp.height // 2), Image.Resampling.LANCZOS)
        cx, cy = cx - stamp.width // 2, cy - stamp.height // 2
        canvas.paste(color, (cx, cy, cx + stamp.width, cy + stamp.height), stamp)

    def slash(x, y, h, color, width=26):
        draw.polygon([(x, y), (x + width, y), (x + width - h // 3, y + h), (x - h // 3, y + h)], color)

    def line(points, tint):
        draw.polygon(points, tint)

    def checkers(x, y, n, size, shade):
        for j in range(4):
            for i in range(n):
                if (j + i) % 2:
                    a = x + i * size - j * size // 4
                    b = y + j * size
                    line(
                        [(a, b), (a + size, b), (a + 3 * size // 4, b + size), (a - size // 4, b + size)],
                        shade,
                    )

    canvas = x = y = draw = None
    tile("door", PAINT)
    line([(0, 0), (390, 0), (154, 270), (0, 345)], SMOKE)
    line([(0, 0), (287, 0), (225, 50), (0, 136)], INK)
    line([(82, 448), (456, 304), (1024, 204), (1024, 448)], INK)
    line([(0, 361), (372, 265), (824, 97), (269, 207)], MILK)
    line([(0, 384), (480, 236), (730, 102), (559, 241)], DARK)
    line([(0, 369), (881, 156), (1024, 24), (1024, 105), (765, 204), (427, 273)], FIRE)
    line([(0, 378), (774, 185), (1024, 76), (1024, 159), (298, 304)], MILK)
    for i in range(14):
        slash(312 + 32 * i, 254 - i * 9, 64, INK, 26)
    checkers(55, 64, 10, 27, SMOKE)
    word("SLIPCREST", 478, 185, 663, 147, INK, 12)
    word("SLIPCREST", 466, 175, 663, 147, MILK, 12)
    word("D E S E R T   /   1 6 0 0", 549, 312, 261, 33, MILK, 12)
    for i in range(3):
        slash(812 + 53 * i, 311, 82, FIRE if i < 2 else PAINT, 42)
    tile("trail", DARK)
    line([(0, 0), (258, 0), (563, 448), (0, 448)], PAINT)
    for i in range(14):
        x0 = i * 77
        line(
            [
                (x0 - 255, 442),
                (x0 + 34, 131),
                (x0 + 100, 78),
                (x0 + 139, 130),
                (x0 + 220, 0),
                (x0 + 303, 0),
                (x0 + 126, 165),
                (x0 + 99, 112),
                (x0 + 63, 145),
            ],
            PAINT,
        )
    line([(0, 60), (630, 112), (1024, 0), (1024, 344), (454, 413), (0, 301)], INK)
    line([(0, 59), (210, 77), (532, 87), (1011, 0), (560, 127)], FIRE)
    line([(0, 338), (508, 406), (1024, 333), (706, 447)], GREY)
    line([(5, 344), (514, 412), (993, 339), (614, 439)], FIRE)
    word("RANGE", 348, 207, 419, 114)
    word("700", 721, 205, 251, 124, FIRE)
    word("S L I P C R E S T    /    4 W D", 495, 323, 298, 30, GREY)
    tile("roof")
    checkers(41, 103, 18, 64, SMOKE)
    for i in [0, 1]:
        x1 = i * 1024
        s = 1 - i * 2
        line([(x1, 0), (x1 + s * 212, 0), (x1 + s * 138, 391), (x1 + s * 260, 640), (x1, 640)], PAINT)
        line([(x1 + s * 230, 0), (x1 + s * 165, 361), (x1 + s * 186, 180), (x1 + s * 205, 0)], MILK)
        line([(x1 + s * 233, 42), (x1 + s * 198, 372), (x1 + s * 301, 629)], FIRE)
        for k in range(7):
            line([(x1, 31 + 40 * k), (x1 + s * 114, 33 + 40 * k), (x1 + s * 26, 50 + 40 * k)], DARK)
    word("17", 520, 291, 466, 367, FIRE)
    word("17", 503, 277, 466, 367)
    word("S L I P C R E S T", 512, 561, 368, 56)
    tile("bonnet", PAINT)
    line([(12, 0), (500, 0), (438, 413), (256, 622), (74, 413)], INK)
    line([(0, 122), (122, 427), (330, 640), (210, 610), (0, 352)], MILK)
    line([(512, 122), (390, 427), (182, 640), (303, 610), (512, 352)], MILK)
    line([(0, 129), (171, 481), (11, 365)], FIRE)
    line([(512, 129), (341, 481), (501, 365)], FIRE)
    word("SC", 256, 355, 186, 118)
    word("1600", 256, 475, 115, 37, PAINT)
    tile("race", MILK)
    line([(0, 0), (512, 0), (509, 86), (251, 69), (0, 73)], PAINT)
    word("PRO   /   OPEN", 249, 46, 237, 30, INK)
    word("17", 253, 214, 307, 219, INK)
    line([(0, 317), (241, 355), (512, 326), (512, 384), (0, 384)], FIRE)
    tile("plate", MILK)
    draw.rounded_rectangle((10, 12, 501, 244), radius=16, outline=INK, width=9)
    word("S A N D   S E A", 256, 49, 274, 30, FIRE)
    word("SC  1600", 256, 149, 366, 119, INK)
    for name in ["scoop", "tail"]:
        tile(name, PAINT)
        line([(0, 75), (124, 258), (411, 959), (0, 960)], INK)
        line([(512, 13), (259, 96), (25, 45), (423, 525), (512, 496)], DARK)
        line([(0, 5), (251, 272), (481, 874), (0, 437)], MILK)
        line([(0, 0), (0, 80), (392, 588), (230, 275)], INK)
        line([(0, 83), (263, 287), (512, 732), (416, 414), (512, 825), (232, 565)], PAINT)
        line([(511, 149), (507, 257), (326, 511), (96, 845)], INK)
        line([(500, 688), (486, 463), (454, 340), (476, 540)], FIRE)
        line([(0, 139), (371, 579), (199, 320)], FIRE)
        for i in range(8):
            slash(135 + 31 * i, 614 + 21 * i, 112, SMOKE, 20)
        if name == "tail":
            word("17", 245, 398, 324, 284, INK, -13)
            word("17", 242, 388, 324, 284, MILK, -13)
            word("SLIPCREST", 224, 766, 266, 64)
            word("RACING", 263, 827, 138, 31, FIRE)
        else:
            word("SLIPCREST", 278, 450, 552, 123, INK, 67)
            word("SLIPCREST", 266, 436, 552, 123, MILK, 67)
            word("TWIN  350", 219, 745, 212, 69, FIRE)
    tile("nose", PAINT)
    line([(0, 0), (512, 0), (467, 494), (256, 623), (34, 482)], INK)
    line([(0, 0), (52, 179), (96, 519), (0, 152)], FIRE)
    line([(512, 0), (460, 179), (416, 519), (512, 152)], FIRE)
    word("17", 256, 365, 305, 236, FIRE)
    word("17", 251, 357, 305, 236)
    word("FACTORY   350", 258, 537, 189, 37, PAINT)
    tile("quad", MILK)
    line([(0, 0), (512, 0), (391, 69), (3, 22)], PAINT)
    word("17", 256, 157, 308, 202, INK)
    line([(0, 283), (320, 270), (512, 226), (512, 320), (0, 320)], INK)
    word("D U N E   T W I N", 294, 287, 207, 26)
    tile("case", SMOKE)
    draw.rounded_rectangle((14, 14, 498, 306), radius=23, outline=GREY, width=7)
    draw.rectangle((22, 29, 88, 291), fill=FIRE)
    word("SC", 293, 127, 244, 111)
    word("T R A I L    /    7 0 0", 286, 234, 289, 37)
    tile("back")
    for i in range(3):
        slash(84 + 57 * i, 34, 121, FIRE, 41)
    word("SLIPCREST", 563, 90, 599, 99)
    word("4x4", 920, 117, 87, 46, GREY)
    tile("label", FIRE)
    word("RECOVERY", 253, 64, 379, 71, INK)
    tile("catch")
    word("SC   MOTORSPORT", 256, 62, 442, 69)
    sheet.paste(canvas, (x, y))
    sheet.save(ASSETS / "rides/sport_print.png", optimize=True)


if __name__ == "__main__":
    build()
