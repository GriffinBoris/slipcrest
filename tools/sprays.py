"""Desert foliage for the acacias, palms and shrubs.

Generate with python3 tools/sprays.py (Pillow), then reimport. Four 1024 px
sprays in one atlas. Red stores the leaf light, green how much of the blade
transmits, blue the proportion of woody stem and alpha the coverage. The
shaders supply every colour.
"""
from cmath import phase
from math import cos, pi, sin
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw

SIDE, AA = 1024, 3
M = SIDE * AA
out = Path(__file__).resolve().parents[1] / 'assets/ground/foliage.png'
rng = Random()
u = rng.uniform
canvas = Image.new('RGBA', (M, M))
draw = ImageDraw.Draw(canvas)


def ray(angle):
    return complex(cos(angle), sin(angle))


def rgba(light, clear=0.3, wood=0.0):
    return tuple(min(255, max(0, round(255 * n))) for n in (light, clear, wood)) + (255,)


def fill(points, color):
    draw.polygon([(p.real * M, p.imag * M) for p in points], fill=color)


def stick(a, b, width, color, end=0.5):
    side = (b - a) * 0.5j * width / max(1e-6, abs(b - a))
    fill([a - side, a + side, b + end * side, b - end * side], color)


def twig(a, b, width, light):
    stick(a, b, width, rgba(light * 0.62, 0.05, 1))
    side = (b - a) * 1j / max(1e-6, abs(b - a))
    stick(a + 0.24 * width * side, b + 0.12 * width * side, 0.28 * width, rgba(light, 0.05, 1))


def leaflet(p, axis, width, light):
    # Two halves of one folded blade. Only the lit half is at full value.
    side = 1j * axis * width / abs(axis)
    rim = [(t, sin(pi * t**0.8) ** 0.8) for t in (0.0, 0.2, 0.4, 0.6, 0.8, 1.0)]
    for scale, value in ((1, light), (-0.86, light * 0.72)):
        fill([p + axis * t + side * w * scale for t, w in rim], rgba(value, 0.42 + 0.3 * light))


def pinna(a, axis, light, pairs, size):
    # An acacia leaf: a soft comb of small leaflets in pairs, open near the
    # stalk, closing to a rounded tip.
    twig(a, a + axis, 0.0021, 0.7)
    facing = axis / abs(axis)
    for j in range(pairs):
        t = (j + 0.9) / pairs
        reach = size * (0.62 + 0.5 * sin(pi * t)) * u(0.85, 1.1)
        for sign in (-1, 1):
            tilt = facing * ray(sign * (1.17 - 0.45 * t + u(-0.1, 0.1)))
            leaflet(a + axis * t, tilt * reach, reach * 0.185, light * u(0.78, 1.12))


def acacia():
    base, crown = complex(0.5, 0.995), complex(u(-0.05, 0.05), -0.75)
    bow = u(-0.16, 0.16)

    def stem(t):
        return base + crown * t + bow * t * (1 - t)

    for j in range(16):
        twig(stem(j / 16), stem((j + 1) / 16), 0.014 * (1.06 - j / 16), 0.8)
    for n in range(1, 17):
        t = (n + u(-0.3, 0.3)) / 17
        sign = 1 if n % 2 else -1
        a = stem(t)
        axis = ray(-pi / 2 + sign * u(0.78, 1.25) * (1 - 0.35 * t)) * u(0.25, 0.41) * (1.05 - 0.55 * t * t)
        sag = complex(0, abs(axis) * u(0.02, 0.2))
        light = u(0.42, 0.86)
        last = a
        for j in range(1, 10):
            f = j / 9
            p = a + axis * f + sag * f * f
            twig(last, p, 0.0056 * (1.2 - f), 0.75)
            last = p
            for side in (-1, 1):
                if u(0, 1) < 0.1:
                    continue
                turn = axis / abs(axis) * ray(side * u(0.45, 1.15))
                pinna(p, turn * u(0.052, 0.095), light * (0.68 + 0.42 * f), 11, 0.0135)
    for _ in range(9):
        pinna(stem(u(0.86, 1.0)), ray(-pi / 2 + u(-0.8, 0.8)) * u(0.06, 0.1), u(0.6, 0.95), 12, 0.0135)


def saltbush():
    # Stiff, forked grey stems with small oval leaves held close to them.
    def shoot(a, axis, depth, light):
        b = a + axis
        twig(a, b, 0.0032 + 0.0030 * depth, 0.85)
        count = int(abs(axis) * (150 if depth == 0 else 84))
        for j in range(count):
            t = (j + u(0, 0.9)) / count
            if depth and t < 0.3:
                continue
            turn = axis / abs(axis) * ray((1 if j % 2 else -1) * u(0.35, 1.2))
            size = u(0.017, 0.031) * (1.1 - 0.4 * t)
            leaflet(a + axis * t, turn * size, size * u(0.24, 0.34), light * (0.62 + 0.46 * t) * u(0.8, 1.15))
        if depth == 0:
            return
        for j in range(4 + depth):
            t = 0.28 + 0.72 * (j + u(0.2, 0.8)) / (4 + depth)
            turn = ray((1 if j % 2 else -1) * u(0.38, 0.86))
            shoot(a + axis * t, axis * turn * u(0.36, 0.58), depth - 1, light * u(0.85, 1.12))

    root = complex(0.5, 0.998)
    for j in range(7):
        lean = (j - 3) / 3
        shoot(root, ray(-pi / 2 + 0.72 * lean + u(-0.06, 0.06)) * u(0.41, 0.55) * (1 - 0.24 * abs(lean)), 2, u(0.55, 0.85))


def frond():
    # Date palm: a stiff rib, long narrow pinnae folded along their length and
    # set in small groups at different angles, with bare thorns at the foot.
    root, tip = complex(0.5, 1.0), complex(0.5, 0.1)
    for sign in (-1, 1):
        for i in range(74):
            t = (i + u(0, 0.7)) / 74
            bud = root + (tip - root) * (0.07 + 0.925 * t)
            reach = 0.47 * min(1.0, 0.16 + 2.5 * t) * (1 - 0.77 * t**2.6) * u(0.86, 1.06)
            rise = 0.36 + 0.62 * t + 0.13 * ((i % 3) - 1) + u(-0.05, 0.05)
            axis = complex(sign * cos(rise), -sin(rise)) * reach
            droop = complex(0, 0.16 * reach * u(0.4, 1.5))
            light = u(0.55, 0.98) * (0.86 if i % 3 == 1 else 1)
            width = 0.0088 if t > 0.09 else 0.004

            def at(f):
                return bud + axis * f + droop * f * f

            last = at(0)
            for j in range(1, 7):
                f = j / 6
                p = at(f)
                side = (p - last) * 1j / abs(p - last)
                w0, w1 = (width * sin(pi * (0.17 + 0.83 * g) ** 0.75) ** 0.7 if g < 1 else 0.0 for g in ((j - 1) / 6, f))
                fill([last, last + side * w0 * 0.6, p + side * w1 * 0.6, p], rgba(light * (0.8 + 0.2 * f), 0.62))
                fill([last, last - side * w0 * 0.6, p - side * w1 * 0.6, p], rgba(light * 0.66, 0.5))
                last = p
    for j in range(30):
        a, b = (root + (tip - root) * (k / 30) for k in (j, j + 1))
        twig(a, b, 0.019 * (1.05 - j / 30) + 0.003, 0.95)


atlas = Image.new('RGBA', (SIDE * 2, SIDE * 2))
for index, paint in enumerate((acacia, acacia, saltbush, frond)):
    rng.seed(7312 + 19 * index)
    draw.rectangle((0, 0, M, M), fill=(134, 70, 0, 0))
    paint()
    draw.rectangle((0, 0, M - 1, 6 * AA), fill=(134, 70, 0, 0))
    atlas.paste(canvas.resize((SIDE, SIDE), Image.Resampling.LANCZOS), (index % 2 * SIDE, index // 2 * SIDE))
atlas.save(out)
