"""Every spray of leaves in the game, modelled leaf by leaf.

Each spray is real geometry seen from above, lit by an even sky with a soft sun
near its tip, so the inner twigs fall into shade and the tips catch light.

    Blender --background --factory-startup -P tools/boughs.py [-- sheet [tile]]

`sprigs` holds the plants of the coast and `foliage` those of the desert, in the
order of SHEETS. In the first image red is relative reflectance, green the hue of
the single leaf, blue the share of a second pigment (wood, straw or seed) and
alpha the coverage. `*_form` holds the normal of each leaf and its height above
the stem. Reimport, then run tools/stand_bake.gd to redraw the distant plants.
"""
import sys
from math import cos, pi, sin
from pathlib import Path
from random import Random

import bpy
import numpy as np
from mathutils import Matrix, Vector

SIDE = 1024
ASSETS = Path(__file__).resolve().parents[1] / 'assets/ground'
UP = Vector((0, 0, 1))
rng = Random()
u = rng.uniform


class Shape:
    """One mesh with a colour per corner: hue and share of the second pigment."""

    def __init__(self):
        self.points, self.faces, self.marks = [], [], []

    def add(self, points, faces, mark):
        first = len(self.points)
        self.points += points
        self.faces += [tuple(first + i for i in face) for face in faces]
        self.marks += [mark] * len(points)

    def tube(self, path, start, end, sides=5, mark=(0.5, 1.0)):
        rings, faces = [], []
        for i, p in enumerate(path):
            axis = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
            a = axis.orthogonal().normalized()
            b = axis.cross(a)
            r = start + (end - start) * i / (len(path) - 1)
            rings += [p + (a * cos(k * 2 * pi / sides) + b * sin(k * 2 * pi / sides)) * r for k in range(sides)]
            if i:
                faces += [((i - 1) * sides + k, (i - 1) * sides + (k + 1) % sides, i * sides + (k + 1) % sides, i * sides + k) for k in range(sides)]
        self.add(rings, faces, mark)

    def needle(self, at, tip, width, face, hue, second=0.0):
        side = (tip - at).cross(face)
        if side.length < 1e-7:
            return
        side = side.normalized() * width
        mid = at.lerp(tip, 0.55)
        ridge = side.cross(tip - at).normalized() * width * 0.5
        self.add([at - side * 0.5, at + side * 0.5, mid + side, tip, mid - side, mid + ridge],
                 [(0, 1, 5), (1, 2, 5), (2, 3, 5), (3, 4, 5), (4, 0, 5)], (hue, second))

    def leaf(self, at, axis, up, length, wide=0.33, teeth=0.0, hue=0.5, dry=0.0, rows=6, blunt=0.86):
        """An oval leaf, folded along its midrib and drooping at the tip."""
        side = axis.cross(up).normalized()
        up = side.cross(axis).normalized()
        fold, droop, width = u(0.10, 0.50), u(0.02, 0.34), length * wide * u(0.88, 1.12)
        points, faces = [], []
        for i in range(rows + 1):
            t = i / rows
            half = width * sin(pi * min(1, t * 0.96 + 0.035) ** blunt) ** 0.72
            half *= 1 + (teeth if i % 2 else -teeth * 0.6)
            spine = at + axis * (length * t) - up * (droop * length * t * t)
            points += [spine - side * half + up * (fold * half), spine, spine + side * half + up * (fold * half)]
            if i:
                a = i * 3
                faces += [(a - 3, a - 2, a + 1, a), (a - 2, a - 1, a + 2, a + 1)]
        self.add(points, faces, (hue, dry))

    def blade(self, root, reach, tall, width, hue, dry, rows=9, fold=0.35):
        """A grass blade or a leaflet: a folded strip that bows over to its tip."""
        points, faces = [], []
        turn = u(-0.7, 0.7)
        for i in range(rows + 1):
            t = i / rows
            spine = root + reach * (0.25 * t + 0.75 * t * t) + tall * (t - 0.16 * t ** 3)
            ahead = (reach * (0.25 + 1.5 * t) + tall * (1 - 0.48 * t * t)).normalized()
            side = Matrix.Rotation(turn * t, 3, ahead) @ ahead.cross(UP).normalized()
            up = side.cross(ahead)
            half = width * min(1, 0.45 + t * 5) * (1 - t ** 2.4) + 0.0002
            points += [spine - side * half + up * (fold * half), spine, spine + side * half + up * (fold * half)]
            if i:
                a = i * 3
                faces += [(a - 3, a - 2, a + 1, a), (a - 2, a - 1, a + 2, a + 1)]
        self.add(points, faces, (hue, dry))

    def build(self, name):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([tuple(p) for p in self.points], [], self.faces)
        layer = mesh.color_attributes.new('mark', 'FLOAT_COLOR', 'POINT')
        marks = np.ones((len(self.marks), 4), np.float32)
        marks[:, :2] = self.marks
        layer.data.foreach_set('color', marks.ravel())
        body = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(body)
        return body


def bent(a, b, sag, steps=5):
    return [a.lerp(b, i / steps) + UP * (sag * 4 * (i / steps) * (1 - i / steps)) for i in range(steps + 1)]


def along(path, t):
    f = min(0.99999, max(0, t)) * (len(path) - 1)
    return path[int(f)].lerp(path[int(f) + 1], f % 1), (path[int(f) + 1] - path[int(f)]).normalized()


def span(path):
    return sum((b - a).length for a, b in zip(path, path[1:]))


def turned(axis, angle, rise=0.0):
    out = Matrix.Rotation(angle, 3, 'Z') @ axis
    out.z += rise
    return out.normalized()


def shoot(shape, path, density, needle, width=0.066, hue=0.5):
    """Needles stand all round a twig and lean towards its tip."""
    shape.tube(path, 0.0026, 0.0011, 4)
    count = max(4, int(span(path) * density))
    for i in range(count):
        t = (i + u(0, 1)) / count
        at, axis = along(path, t)
        around = axis.orthogonal().normalized()
        around.rotate(Matrix.Rotation(i * 2.39996 + u(-0.3, 0.3), 3, axis))
        # Fewer grow straight down, and the rest comb upwards.
        around = (around + Vector((0, 0, 0.35))).normalized()
        lean = u(0.6, 1.15) + 3.5 * max(0, t - 0.8)
        tip = at + (around + axis * lean).normalized() * needle * u(0.72, 1.12) * (1 - 0.25 * t)
        # The new growth at the tip is lighter.
        shape.needle(at, tip, needle * width, Vector((u(-1, 1), u(-1, 1), 1)), hue + 0.35 * max(0, t - 0.55) + u(-0.08, 0.08))


def spruce(shape, side):
    """Flat fans of twigs on both sides of a limb, with sky between them."""
    trunk = bent(Vector((0, -0.01, 0)), Vector((side * 0.05, 0.86, 0.03)), 0.03, 9)
    shape.tube(trunk, 0.0105, 0.003, 7)
    for n in range(1, 21):
        t = n / 21 + u(-0.016, 0.016)
        root, axis = along(trunk, t)
        way = 1 if n % 2 else -1
        reach = (0.46 * (1 - t) ** 0.80 + 0.05) * u(0.62, 1.16) * min(1, 0.5 + 2.6 * t)
        limb = bent(root, root + turned(axis, -way * u(0.72, 1.02), u(-0.26, 0.10)) * reach, u(-0.02, 0.02), 6)
        hue = u(0.32, 0.6)
        shoot(shape, limb, 900, 0.0225, hue=hue)
        for i in range(1, int(reach / 0.029)):
            f = (i + u(-0.3, 0.3)) / (reach / 0.029)
            at, axis = along(limb, f)
            size = (0.118 * (1 - f) + 0.030) * u(0.55, 1.2) * min(1, reach / 0.24)
            shoot(shape, bent(at, at + turned(axis, (1 if i % 2 else -1) * u(0.6, 0.95), u(-0.42, 0.16)) * size, u(-0.01, 0.006), 3), 960, 0.0205, hue=hue + u(-0.05, 0.05))
    shoot(shape, trunk[-4:], 1100, 0.024, hue=0.75)


def broadleaf(shape, side, size, wide, teeth, limbs=9, gap=0.034):
    """Leaves alternate along forked twigs and turn their faces to the sky."""
    trunk = bent(Vector((0, -0.01, 0)), Vector((side * 0.09, 0.80, 0.03)), 0.03, 9)
    shape.tube(trunk, 0.0085, 0.0022, 7)

    def leaves(path, first):
        count = max(2, int(span(path) / gap))
        for i in range(count):
            t = first + (1 - first) * (i + 0.5) / count
            at, axis = along(path, t)
            out = turned(axis, (1 if i % 2 else -1) * u(0.6, 1.2), u(-0.5, 0.35))
            face = Vector((u(-0.8, 0.8), u(-0.6, 0.6), 1)).normalized()
            stem = at + out * size * u(0.18, 0.34)
            shape.tube([at, stem], 0.0012, 0.0009, 3, (0.7, 0.4))
            shape.leaf(stem, out, face, size * u(0.62, 1.12) * (0.80 + 0.30 * sin(pi * t)), wide, teeth, u(0.18, 0.82), 0.55 if u(0, 1) < 0.018 else 0.0)
        at, axis = along(path, 1)
        shape.leaf(at, axis, Vector((u(-0.5, 0.5), 0, 1)), size * u(0.55, 0.85), wide, teeth, u(0.6, 1.0))

    for n in range(1, limbs + 1):
        t = n / (limbs + 1) + u(-0.03, 0.03)
        root, axis = along(trunk, t)
        reach = (0.38 * (1 - t) ** 0.6 + 0.07) * u(0.60, 1.22) * min(1, 0.55 + 2.2 * t)
        limb = bent(root, root + turned(axis, (-1 if n % 2 else 1) * u(0.55, 0.95), u(-0.36, 0.36)) * reach, u(-0.03, 0.03), 5)
        shape.tube(limb, 0.0044, 0.0014, 5)
        leaves(limb, 0.22)
        for i in range(1, int(reach / 0.095) + 1):
            at, axis = along(limb, i / (reach / 0.095 + 1))
            twig = bent(at, at + turned(axis, (1 if i % 2 else -1) * u(0.5, 1.0), u(-0.5, 0.45)) * u(0.07, 0.15), u(-0.01, 0.01), 3)
            shape.tube(twig, 0.0022, 0.0010, 4)
            leaves(twig, 0.25)
    leaves(trunk[5:], 0.0)


def sheaf(shape, count, height, width, spread, dry, heads):
    """A tuft of grass. Dead blades lie low around the live ones."""
    for n in range(count):
        out = u(-1, 1)
        old = u(0, 1) < dry
        h = height * u(0.45, 1.0) * (1.12 - 0.34 * abs(out)) * (0.72 if old else 1)
        root = Vector((0.085 * out + u(-0.03, 0.03), -0.01, u(-0.05, 0.05)))
        reach = Vector((out * spread * u(0.35, 1.1) * (1.5 if old else 1), -h * u(0.0, 0.36) * abs(out), u(-0.25, 0.25)))
        shape.blade(root, reach, Vector((0, h, 0)), width * u(0.6, 1.15), u(0.1, 0.9), 0.85 if old else u(0, 0.18))
    for n in range(heads):
        out = u(-1, 1)
        root = Vector((0.06 * out, -0.01, u(-0.03, 0.05)))
        top = root + Vector((out * 0.30, height * u(0.98, 1.16), u(-0.1, 0.1)))
        path = [root.lerp(top, i / 7) + Vector((out * 0.05 * (i / 7) ** 2, 0, 0)) for i in range(8)]
        shape.tube(path, 0.0026, 0.0013, 4, (0.6, 0.7))
        for i in range(70):
            at, axis = along(path, 1 - 0.21 * (i / 70))
            grain = turned(axis, u(-0.55, 0.55), u(-0.4, 0.4))
            shape.needle(at, at + grain * u(0.018, 0.032), 0.0032, Vector((u(-1, 1), 0, 1)), u(0.3, 1), 0.9)


def sward(shape, _):
    """Short turf: fine blades of many heights across the whole square."""
    for n in range(230):
        x = u(-0.40, 0.40)
        h = u(0.22, 0.95) ** 1.5 * (1 - 0.5 * abs(x))
        old = u(0, 1) < 0.16
        reach = Vector((u(-0.24, 0.24), -h * u(0, 0.3), u(-0.2, 0.2))) * (0.4 + h)
        shape.blade(Vector((x, -0.01, u(-0.06, 0.06))), reach, Vector((0, h * (0.7 if old else 1), 0)), u(0.0036, 0.0074), u(0.05, 0.95), 0.9 if old else 0.0, 7)


def herbs(shape, _):
    """Low broad leaves on short stalks, with grass between them."""
    for n in range(46):
        x, h = u(-0.36, 0.36), u(0.12, 0.52)
        root, top = Vector((x * 0.8, -0.01, u(-0.05, 0.05))), Vector((x + u(-0.08, 0.08), h, u(-0.05, 0.15)))
        shape.tube(bent(root, top, 0.01, 3), 0.0032, 0.0022, 4, (0.5, 0.2))
        for k in range(3):
            shape.leaf(top, turned(Vector((0, 1, 0)), (k - 1) * 1.35 + u(-0.4, 0.4), u(-0.2, 0.6)), Vector((u(-0.6, 0.6), u(-0.6, 0.6), 1)), u(0.07, 0.13), 0.40, 0, u(0.1, 0.9))
    for n in range(70):
        x, h = u(-0.40, 0.40), u(0.2, 0.8)
        shape.blade(Vector((x, -0.01, 0)), Vector((u(-0.2, 0.2), -h * 0.2, u(-0.2, 0.2))), Vector((0, h, 0)), u(0.0036, 0.0066), u(0.1, 0.9), 0.9 if n % 6 == 0 else 0.0, 7)


def cattail(shape, _):
    for i in range(7):
        x = u(-0.17, 0.17)
        lean, tall = u(-0.20, 0.20), u(0.56, 0.87)
        root = Vector((x, -0.01, u(-0.05, 0.05)))
        top = root + Vector((lean, tall, u(-0.05, 0.05)))
        if i % 3:
            shape.tube([root, top], 0.0060, 0.0034, 6, (0.4, 0.2))
            shape.tube([root.lerp(top, 0.84), root.lerp(top, 0.855), root.lerp(top, 0.955), root.lerp(top, 0.97)], 0.0135, 0.0135, 9, (0.1, 1.0))
            shape.tube([root.lerp(top, 0.97), root.lerp(top, 1.03)], 0.004, 0.0015, 4, (0.7, 0.7))
        for j in range(6):
            shape.blade(root, Vector((u(-0.30, 0.30), -u(0, 0.12), u(-0.12, 0.12))), Vector((0, u(0.40, 0.92), 0)), u(0.008, 0.015), u(0.2, 0.9), 0.8 if u(0, 1) < 0.14 else 0.0, 12)


def fern(shape, _):
    """A sword fern frond: a single row of toothed pinnae down either side."""
    stem = [Vector((0.03 * sin(t * 4.4), t * 0.95 - 0.005, 0.05 * sin(pi * t))) for t in [i / 24 for i in range(25)]]
    shape.tube(stem, 0.0062, 0.0014, 6, (0.4, 0.6))
    for j in range(5, 86):
        t = j / 87
        at, axis = along(stem, t)
        way = 1 if j % 2 else -1
        reach = (0.04 + 0.39 * sin(t * pi) ** 0.62) * (1 - t * 0.44) * u(0.88, 1.06)
        out = turned(axis, way * (1.42 - 0.62 * t * t), u(-0.24, 0.02))
        shape.leaf(at, out, Vector((way * u(-0.1, 0.35), u(-0.45, 0.45), 1)), reach, 0.0112 / reach * (1.1 - 0.4 * t), 0.20, u(0.25, 0.75), 0.0, 14, 0.5)


def acacia(shape, side):
    """Twice divided leaves: soft combs of tiny leaflets along a thorny twig."""
    trunk = bent(Vector((0, -0.01, 0)), Vector((side * 0.12, 0.78, 0)), 0.03, 9)
    shape.tube(trunk, 0.0085, 0.0026, 7)

    def comb(at, axis, length, hue):
        path = bent(at, at + axis * length, 0.01, 4)
        shape.tube(path, 0.0014, 0.0008, 3, (0.6, 0.5))
        for j in range(2, 26):
            p, ahead = along(path, j / 25)
            out = turned(ahead, (1 if j % 2 else -1) * u(0.95, 1.25), u(-0.1, 0.3))
            shape.leaf(p, out, Vector((u(-0.3, 0.3), u(-0.3, 0.3), 1)), 0.0165 * (0.7 + 0.5 * sin(pi * j / 25)), 0.24, 0, hue + u(-0.12, 0.12), 0, 2)

    for n in range(1, 13):
        t = n / 13 + u(-0.03, 0.03)
        root, axis = along(trunk, t)
        reach = u(0.16, 0.36) * (1.1 - 0.5 * t * t)
        limb = bent(root, root + turned(axis, (-1 if n % 2 else 1) * u(0.65, 1.1), u(-0.3, 0.3)) * reach, u(-0.02, 0.02), 5)
        shape.tube(limb, 0.0042, 0.0014, 5)
        for k in range(int(reach / 0.027)):
            at, axis = along(limb, 0.2 + 0.8 * k / (reach / 0.027))
            comb(at, turned(axis, (1 if k % 2 else -1) * u(0.5, 1.2), u(-0.4, 0.5)), u(0.052, 0.092), u(0.2, 0.8))
            if k % 3 == 0:
                shape.tube([at, at + turned(axis, u(-1.6, 1.6), 0.2) * 0.022], 0.0012, 0.0003, 3, (1.0, 0.8))
    for _ in range(9):
        comb(*along(trunk, u(0.8, 1))[:1], turned(Vector((0, 1, 0)), u(-0.9, 0.9), u(-0.2, 0.4)), u(0.06, 0.09), u(0.4, 0.9))


def twiggy(shape, forks, reach, leaf, bare):
    """Wiry stems that fork again and again and carry their leaves at the ends."""
    def grow(at, axis, length, depth):
        path = bent(at, at + axis * length, u(-0.012, 0.012), 4)
        shape.tube(path, 0.0014 + 0.0016 * depth, 0.0010 + 0.0012 * depth, 4)
        if depth < 2:
            leaf(path)
        if depth:
            for j in range(forks):
                p, ahead = along(path, bare + (1 - bare) * (j + u(0.3, 1)) / forks)
                grow(p, turned(ahead, (1 if j % 2 else -1) * u(0.30, 0.85), u(-0.35, 0.35)), length * u(0.48, 0.72), depth - 1)
    for j in range(5):
        lean = (j - 2) / 2
        grow(Vector((0.01 * lean, -0.01, 0)), Vector((sin(0.62 * lean), cos(0.62 * lean), u(-0.15, 0.15))).normalized(), reach * u(0.85, 1.1) * (1 - 0.15 * abs(lean)), 2)


def creosote(shape, _):
    # Pairs of small waxy leaves, joined at the base like wings.
    def pairs(path):
        for i in range(max(2, int(span(path) / 0.019))):
            at, axis = along(path, 0.25 + 0.75 * i / max(1, int(span(path) / 0.019) - 1))
            for way in (-1, 1):
                shape.leaf(at, turned(axis, way * u(0.35, 0.8), u(-0.2, 0.6)), Vector((u(-0.7, 0.7), u(-0.7, 0.7), 1)), u(0.017, 0.027), 0.30, 0, u(0.15, 0.95), 0, 3)
    twiggy(shape, 5, 0.41, pairs, 0.30)


def saltbush(shape, _):
    def scales(path):
        for i in range(max(3, int(span(path) / 0.0105))):
            at, axis = along(path, 0.08 + 0.92 * i / max(1, int(span(path) / 0.0105)))
            shape.leaf(at, turned(axis, (1 if i % 2 else -1) * u(0.3, 1.2), u(-0.4, 0.7)), Vector((u(-0.8, 0.8), u(-0.8, 0.8), 1)), u(0.022, 0.039), 0.30, 0, u(0.1, 0.9), 0, 4)
    twiggy(shape, 6, 0.40, scales, 0.15)


def sage(shape, _):
    # Narrow felted leaves in upright bunches, with a few dry flower stalks.
    def bunch(path):
        for i in range(max(4, int(span(path) / 0.0065))):
            at, axis = along(path, 0.15 + 0.85 * i / max(1, int(span(path) / 0.0065)))
            shape.leaf(at, turned(axis, u(-0.75, 0.75), u(-0.3, 0.6)), Vector((u(-0.8, 0.8), u(-0.8, 0.8), 1)), u(0.030, 0.056), 0.085, 0, u(0.1, 0.9), 0, 3)
    twiggy(shape, 6, 0.40, bunch, 0.2)
    for _ in range(6):
        lean = u(-0.4, 0.4)
        path = bent(Vector((0, 0.2, 0.02)), Vector((lean, u(0.86, 0.97), 0.05)), 0.02, 6)
        shape.tube(path, 0.0022, 0.0010, 4, (0.7, 0.8))
        for i in range(36):
            at, axis = along(path, u(0.55, 1))
            shape.needle(at, at + turned(axis, u(-1, 1), u(-0.5, 0.5)) * u(0.010, 0.022), 0.0035, UP, u(0.5, 1), 0.7)


def tamarisk(shape, side):
    """Plumes of threadlike green twigs that hang from a reddish wand."""
    trunk = bent(Vector((0, -0.01, 0)), Vector((side * 0.16, 0.90, 0)), 0.05, 9)
    shape.tube(trunk, 0.0062, 0.0016, 6)
    for n in range(1, 31):
        t = n / 31
        root, axis = along(trunk, t)
        way = 1 if n % 2 else -1
        reach = (0.30 * (1 - t) ** 0.7 + 0.08) * u(0.6, 1.15) * min(1, 0.45 + 3 * t)
        limb = bent(root, root + turned(axis, way * u(0.4, 0.8), u(-0.4, 0.2)) * reach, u(0.0, 0.03), 5)
        shape.tube(limb, 0.0024, 0.0009, 4, (0.4, 0.7))
        hue = u(0.2, 0.8)
        for i in range(int(reach / 0.0075)):
            at, axis = along(limb, 0.12 + 0.88 * i / (reach / 0.0075))
            thread = bent(at, at + turned(axis, (1 if i % 2 else -1) * u(0.25, 0.75), u(-0.3, 0.3)) * u(0.035, 0.085), u(-0.005, 0.005), 3)
            shape.tube(thread, 0.0027, 0.0015, 3, (hue + u(-0.15, 0.15), 0.0))


def frond(shape, _):
    """Date palm: a stiff rib and long folded pinnae in groups of three."""
    rib = bent(Vector((0, 0, 0)), Vector((0, 0.94, 0)), 0.02, 12)
    shape.tube(rib, 0.0105, 0.0022, 6, (0.8, 0.55))
    for way in (-1, 1):
        for i in range(76):
            t = 0.05 + 0.945 * (i + u(0, 0.6)) / 76
            at, axis = along(rib, t)
            reach = 0.47 * min(1.0, 0.16 + 2.5 * t) * (1 - 0.72 * t ** 2.6) * u(0.86, 1.06)
            angle = way * (1.20 - 0.62 * t + 0.13 * ((i % 3) - 1) + u(-0.05, 0.05))
            out = turned(axis, angle, 0.24 * ((i % 3) - 1))
            if t < 0.10:
                shape.tube([at, at + out * 0.05], 0.0022, 0.0004, 3, (0.9, 0.6))
            else:
                shape.blade(at, Vector((0, -reach * u(0.03, 0.18), 0)), out * reach * 1.1, u(0.0056, 0.0074), u(0.2, 0.8), 0.6 if u(0, 1) < 0.03 else 0.0, 7, 0.8)


SHEETS = {
    'sprigs': [
        (spruce, (-1,)), (spruce, (1,)),
        (broadleaf, (-1, 0.066, 0.38, 0.06)), (broadleaf, (1, 0.060, 0.40, 0.06)),
        (sheaf, (74, 0.80, 0.0052, 0.42, 0.34, 9)), (sheaf, (88, 0.76, 0.0058, 0.46, 0.16, 0)),
        (cattail, (0,)), (fern, (0,)),
        (sward, (0,)), (herbs, (0,)),
    ],
    'foliage': [
        (acacia, (1,)), (creosote, (0,)),
        (saltbush, (0,)), (frond, (0,)),
        (tamarisk, (1,)), (sage, (0,)),
    ],
}


def material(kind):
    mat = bpy.data.materials.new(kind)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    nodes.clear()
    out = nodes.new('ShaderNodeOutputMaterial')
    if kind == 'lit':
        front, back, add = nodes.new('ShaderNodeBsdfDiffuse'), nodes.new('ShaderNodeBsdfTranslucent'), nodes.new('ShaderNodeAddShader')
        front.inputs['Color'].default_value = (0.42, 0.42, 0.42, 1)
        back.inputs['Color'].default_value = (0.22, 0.22, 0.22, 1)
        links.new(front.outputs[0], add.inputs[0])
        links.new(back.outputs[0], add.inputs[1])
        links.new(add.outputs[0], out.inputs['Surface'])
        return mat
    glow = nodes.new('ShaderNodeEmission')
    links.new(glow.outputs[0], out.inputs['Surface'])
    if kind == 'mark':
        mark = nodes.new('ShaderNodeAttribute')
        mark.attribute_name = 'mark'
        links.new(mark.outputs['Color'], glow.inputs['Color'])
    else:
        # The height above the stem replaces the third part of the normal.
        shape, scale, split, join = (nodes.new('ShaderNode' + n) for n in ('NewGeometry', 'VectorMath', 'SeparateXYZ', 'CombineXYZ'))
        place, lift = nodes.new('ShaderNodeSeparateXYZ'), nodes.new('ShaderNodeMath')
        scale.operation, lift.operation = 'MULTIPLY_ADD', 'MULTIPLY_ADD'
        scale.inputs[1].default_value = scale.inputs[2].default_value = (0.5, 0.5, 0.5)
        lift.inputs[1].default_value, lift.inputs[2].default_value = 2.0, 0.5
        links.new(shape.outputs['Normal'], scale.inputs[0])
        links.new(scale.outputs[0], split.inputs[0])
        links.new(shape.outputs['Position'], place.inputs[0])
        links.new(place.outputs['Z'], lift.inputs[0])
        links.new(split.outputs['X'], join.inputs['X'])
        links.new(split.outputs['Y'], join.inputs['Y'])
        links.new(lift.outputs[0], join.inputs['Z'])
        links.new(join.outputs[0], glow.inputs['Color'])
    return mat


def pixels(scene, mat, samples):
    scene.cycles.samples = samples
    bpy.context.view_layer.material_override = mat
    path = Path(bpy.app.tempdir) / f'{mat.name}.exr'
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    image = bpy.data.images.load(str(path), check_existing=False)
    out = np.empty(SIDE * SIDE * 4, np.float32)
    image.pixels.foreach_get(out)
    bpy.data.images.remove(image)
    return out.reshape(SIDE, SIDE, 4)


def studio():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    prefs = bpy.context.preferences.addons['cycles'].preferences
    try:
        prefs.compute_device_type = 'METAL'
        prefs.get_devices()
        for device in prefs.devices:
            device.use = True
        scene.cycles.device = 'GPU'
    except TypeError:
        pass
    scene.cycles.use_denoising = False
    scene.cycles.max_bounces = 3
    scene.render.resolution_x = scene.render.resolution_y = SIDE
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = 'OPEN_EXR'
    scene.render.image_settings.color_mode = 'RGBA'
    scene.view_settings.view_transform = 'Raw'
    scene.world = bpy.data.worlds.new('sky')
    scene.world.use_nodes = True
    scene.world.node_tree.nodes['Background'].inputs[0].default_value = (0.62, 0.62, 0.62, 1)
    lamp = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
    lamp.data.energy, lamp.data.angle = 1.9, 0.7
    # The crown stands in daylight from above, which is towards the tip.
    lamp.rotation_euler = Vector((0.1, 0.55, 0.84)).to_track_quat('Z', 'Y').to_euler()
    bpy.context.collection.objects.link(lamp)
    eye = bpy.data.objects.new('eye', bpy.data.cameras.new('eye'))
    eye.data.type, eye.data.ortho_scale = 'ORTHO', 1.0
    eye.location = (0, 0.5, 4)
    bpy.context.collection.objects.link(eye)
    scene.camera = eye
    return scene


def draw(scene, coats, index, grow, args):
    """One spray as two square tiles."""
    rng.seed(51203 + 77 * index)
    shape = Shape()
    grow(shape, *args)
    body = shape.build(f'spray{index}')
    # Several twigs reach past the square. Draw them in, never cut them.
    wide, tall = max(abs(p.x) for p in shape.points), max(p.y for p in shape.points)
    body.scale = (min(1, 0.485 / wide), min(1, 0.985 / tall), 1)
    light, marks, form = (pixels(scene, mat, n) for mat, n in zip(coats, (48, 16, 16)))
    bpy.data.objects.remove(body)
    cover = np.clip(light[..., 3:], 0, 1)
    solid = np.maximum(cover, 1e-4)
    shade = light[..., :3].mean(-1, keepdims=True) / solid
    inside = cover[..., 0] > 0.5
    low, top = np.percentile(shade[inside], (3, 98))
    red = 0.16 + 0.80 * np.clip((shade - low) / (top - low), 0, 1.05)
    paint = np.concatenate([red, marks[..., :2] / solid, cover], -1)
    form = np.concatenate([form[..., :3] / solid, np.ones_like(cover)], -1)
    # Bleed the mean colour outwards so the mips keep no dark fringe.
    empty = cover[..., 0] < 0.02
    paint[empty, :3] = paint[inside, :3].mean(0)
    form[empty, :3] = 0.5
    print('SPRAY', grow.__name__, 'faces', len(shape.faces), 'cover', round(float(inside.mean()), 3), 'red', round(float(red[inside].mean()), 3))
    return np.clip(paint, 0, 1), np.clip(form, 0, 1)


def main():
    asked = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    scene = studio()
    coats = [material(kind) for kind in ('lit', 'mark', 'form')]
    for sheet, sprays in SHEETS.items():
        if asked and asked[0] != sheet:
            continue
        rows = len(sprays) // 2
        sides = [np.zeros((SIDE * rows, SIDE * 2, 4), np.float32) for _ in range(2)]
        for index, (grow, args) in enumerate(sprays):
            if len(asked) > 1 and int(asked[1]) != index:
                continue
            x, y = index % 2 * SIDE, (rows - 1 - index // 2) * SIDE
            for side, tile in zip(sides, draw(scene, coats, index, grow, args)):
                side[y:y + SIDE, x:x + SIDE] = tile
        for side, suffix in zip(sides, ('', '_form')):
            image = bpy.data.images.new(sheet + suffix, SIDE * 2, SIDE * rows, alpha=not suffix)
            image.colorspace_settings.name = 'Non-Color'
            image.alpha_mode = 'CHANNEL_PACKED'
            image.pixels.foreach_set(side.ravel())
            image.filepath_raw = str(ASSETS / f'{sheet}{suffix}.png') if len(asked) < 2 else f'{asked[2]}{suffix}.png'
            image.file_format = 'PNG'
            image.save()


main()
