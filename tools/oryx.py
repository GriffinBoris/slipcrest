"""Sculpt the oryx as one skin over its muscles. Run blender --background --factory-startup -P tools/oryx.py.

The frame is the one Wildlife.Oryx poses: the origin is the middle of the trunk,
+Z the nose and +Y up, in metres. The body is a smooth union of muscles, meshed at
6 mm and thinned out where nothing shows. Vertices store the coat with baked
occlusion in alpha. UV holds the pull of the neck, plus that of the head, and
the leg a vertex belongs to, plus 8 for horn and hoof and 16 for the eyes. UV2 holds the pull of the upper
and the lower bone of that leg.
"""

import sys
from pathlib import Path

import bpy
import numpy as np
import openvdb

sys.path.insert(0, str(Path(__file__).resolve().parent))
from camp import linear, material  # noqa: E402
from town import occlusion  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
CELL = 0.006
LOW, HIGH = np.array([-0.32, -0.95, -0.82]), np.array([0.32, 0.76, 1.06])
HINGE = np.array([0, 0.104, 0.43])
# The joints of a left leg at rest: shoulder or hip, knee or hock, foot.
FRONT = np.array([(0.132, -0.04, 0.40), (0.1407, -0.5614, 0.427), (0.147, -0.939, 0.412)])
HIND = np.array([(0.132, -0.04, -0.40), (0.1392, -0.4715, -0.5058), (0.147, -0.939, -0.412)])


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def bump(x, at, reach):
    return np.exp(-(((x - at) / reach) ** 2))


def union(a, b, k):
    h = np.clip(0.5 + 0.5 * (a - b) / k, 0, 1)
    return a + (b - a) * h - k * h * (1 - h)


def cone(p, a, b, ra, rb, flat=1.0):
    """A limb between two balls. Flat squeezes it across the body."""
    a, b = np.array(a, "f4"), np.array(b, "f4")
    q = p - a
    ab = b - a
    t = np.clip((q @ ab) / (ab @ ab), 0, 1)
    d = q - t[..., None] * ab
    r = ra + (rb - ra) * t
    return np.sqrt((d[..., 0] / flat) ** 2 + d[..., 1] ** 2 + d[..., 2] ** 2) - r


def ball(p, at, radii):
    d = (p - np.array(at, "f4")) / np.array(radii, "f4")
    return (np.linalg.norm(d, axis=-1) - 1) * min(radii)


def loft(x, along, across, stations, taper=0.0):
    """Ellipses strung on a line: place, low edge, high edge and half width."""
    s, low, high, wide = np.array(stations, "f4").T
    bottom, top, w = (np.interp(along, s, v) for v in (low, high, wide))
    mid, half = (top + bottom) / 2, np.maximum((top - bottom) / 2, 0.004)
    h = (across - mid) / half
    w = np.maximum(w * (1 - taper * np.clip(h, -1, 1)), 0.004)
    beyond = np.maximum(0, np.maximum(s[0] - along, along - s[-1]))
    return (np.sqrt((x / w) ** 2 + h**2) - 1) * np.minimum(w, half) * 0.9 + beyond


def ease(stations, count=40):
    """Round off a table of sections with a cubic through its rows."""
    s = np.array(stations, "f8")
    out = []
    for i in range(len(s) - 1):
        a, b, c, d = s[max(0, i - 1)], s[i], s[i + 1], s[min(len(s) - 1, i + 2)]
        for t in np.linspace(0, 1, max(2, count // len(s)), endpoint=False):
            out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t**3))
    return np.array([*out, s[-1]])


def axis(p, a, b):
    """Coordinates along a line in the plane of symmetry and across it."""
    a, b = np.array(a), np.array(b)
    u = (b - a) / np.linalg.norm(b - a)
    y, z = p[..., 1] - a[0], p[..., 2] - a[1]
    return y * u[0] + z * u[1], y * u[1] - z * u[0], u


NECK, POLL, NOSE = (0.02, 0.34), (0.585, 0.66), (0.384, 0.985)


def flesh(p):
    p = p.astype("f4")
    x, y, z = np.abs(p[..., 0]), p[..., 1], p[..., 2]
    q = np.stack([x, y, z], -1)
    trunk = loft(x, z, y, ease([
        (-0.70, 0.00, 0.09, 0.022), (-0.66, -0.06, 0.150, 0.080), (-0.56, -0.12, 0.222, 0.132), (-0.42, -0.165, 0.244, 0.156),
        (-0.27, -0.205, 0.230, 0.160), (-0.06, -0.262, 0.222, 0.190), (0.12, -0.298, 0.238, 0.196), (0.27, -0.312, 0.300, 0.166),
        (0.39, -0.290, 0.268, 0.146), (0.50, -0.225, 0.200, 0.112), (0.60, -0.115, 0.095, 0.066), (0.655, -0.03, 0.02, 0.012)]), 0.16)
    # Ribs show faintly behind the shoulder and the spine along the loin.
    rib = np.sin((z + 0.30 * y) * 2 * np.pi / 0.062)
    trunk -= 0.0036 * rib * bump(z, -0.02, 0.17) * bump(y, 0.0, 0.13)
    f = trunk
    along, across, _ = axis(p, NECK, POLL)
    # Positive across is the throat side.
    neck = loft(x, along, -across, ease([
        (0.0, -0.225, 0.225, 0.134), (0.10, -0.220, 0.205, 0.122), (0.22, -0.185, 0.172, 0.102), (0.34, -0.148, 0.140, 0.086),
        (0.46, -0.112, 0.115, 0.072), (0.57, -0.078, 0.094, 0.060), (0.66, -0.045, 0.060, 0.042)]), 0.18)
    f = union(f, neck, 0.075)
    f = union(f, cone(q, (0.052, 0.47, 0.62), (0.120, 0.02, 0.47), 0.026, 0.045, 0.8), 0.045)

    # Fore quarter: blade, its spine, triceps, breast and forearm.
    f = union(f, cone(q, (0.088, 0.215, 0.255), (0.150, -0.06, 0.425), 0.062, 0.066, 0.66), 0.026)
    f = union(f, cone(q, (0.136, 0.175, 0.285), (0.192, -0.03, 0.405), 0.011, 0.017), 0.020)
    f = union(f, cone(q, (0.148, 0.03, 0.285), (0.150, -0.185, 0.305), 0.078, 0.052, 0.74), 0.018)
    f = union(f, cone(q, (0.150, -0.02, 0.430), (0.148, -0.19, 0.375), 0.040, 0.036, 0.8), 0.020)
    f = union(f, ball(q, (0.055, -0.175, 0.475), (0.070, 0.100, 0.085)), 0.045)
    fore = cone(q, (0.140, -0.17, 0.335), (0.141, -0.36, 0.392), 0.064, 0.047, 0.80)
    fore = union(fore, cone(q, (0.141, -0.36, 0.392), (0.141, -0.54, 0.420), 0.045, 0.030, 0.92), 0.02)
    fore = union(fore, cone(q, (0.152, -0.20, 0.375), (0.146, -0.40, 0.418), 0.030, 0.020), 0.018)
    fore = union(fore, cone(q, (0.141, -0.538, 0.432), (0.142, -0.585, 0.428), 0.032, 0.029, 0.95), 0.014)
    f = union(f, fore, 0.034)

    # Hind quarter: hip bone, rump, thigh, hamstring, gaskin and its tendon.
    f = union(f, ball(q, (0.112, 0.165, -0.315), (0.050, 0.050, 0.065)), 0.034)
    f = union(f, ball(q, (0.092, 0.085, -0.475), (0.085, 0.130, 0.150)), 0.050)
    f = union(f, cone(q, (0.112, 0.02, -0.425), (0.152, -0.195, -0.318), 0.122, 0.068, 0.72), 0.022)
    f = union(f, cone(q, (0.098, 0.03, -0.575), (0.142, -0.265, -0.500), 0.084, 0.046, 0.78), 0.016)
    f = union(f, cone(q, (0.120, -0.16, -0.23), (0.150, -0.21, -0.32), 0.022, 0.050, 0.5), 0.050)
    shank = cone(q, (0.150, -0.200, -0.330), (0.142, -0.395, -0.462), 0.064, 0.036, 0.80)
    shank = union(shank, cone(q, (0.142, -0.395, -0.462), (0.1392, -0.480, -0.505), 0.036, 0.030), 0.016)
    shank = union(shank, cone(q, (0.138, -0.270, -0.520), (0.139, -0.440, -0.548), 0.024, 0.016), 0.012)
    shank = union(shank, cone(q, (0.139, -0.445, -0.542), (0.140, -0.530, -0.510), 0.021, 0.025), 0.016)
    f = union(f, shank, 0.030)

    # Cannon bones with the tendons behind, fetlocks, pasterns and dew claws.
    for joint, base, sole, side in ((FRONT[1], (0.144, -0.815, 0.420), (0.147, -0.905, 0.446), 1), (HIND[1], (0.145, -0.815, -0.440), (0.147, -0.905, -0.392), 1)):
        shin = cone(q, joint - (0, 0.03, 0), base, 0.0235, 0.0195, 0.86)
        shin = union(shin, cone(q, joint - (0, 0.05, 0.026), np.add(base, (0, 0, -0.022)), 0.0135, 0.0125), 0.009)
        shin = union(shin, cone(q, np.add(base, (0, -0.012, 0.002)), np.add(base, (0, -0.030, -0.008)), 0.0285, 0.0265, 0.92), 0.014)
        shin = union(shin, cone(q, np.add(base, (0, -0.030, 0.0)), sole, 0.0235, 0.0265, 0.96), 0.014)
        for w in (-0.012, 0.012):
            shin = union(shin, cone(q, np.add(base, (w, -0.034, -0.034)), np.add(base, (w, -0.052, -0.036)), 0.009, 0.006), 0.006)
        f = union(f, shin, 0.016)

    # Skull, cheek, brow, nose and jaw.
    along, across, _ = axis(p, POLL, NOSE)
    long = np.hypot(NOSE[0] - POLL[0], NOSE[1] - POLL[1])
    s = along / long
    skull = loft(x, s, across, ease([
        (-0.10, -0.030, 0.030, 0.022), (0.0, -0.075, 0.052, 0.050), (0.14, -0.105, 0.062, 0.060), (0.30, -0.106, 0.064, 0.060),
        (0.46, -0.086, 0.056, 0.050), (0.62, -0.062, 0.046, 0.039), (0.78, -0.050, 0.040, 0.034), (0.90, -0.046, 0.036, 0.034),
        (0.97, -0.036, 0.024, 0.026), (1.005, -0.012, 0.004, 0.010)], 60), -0.10)
    f = union(f, skull, 0.030)

    def face(t, up, out):
        u = np.array([NOSE[0] - POLL[0], NOSE[1] - POLL[1]]) / long
        return np.array([out, POLL[0] + t * long * u[0] + up * u[1], POLL[1] + t * long * u[1] - up * u[0]])

    f = union(f, cone(q, face(0.20, -0.055, 0.046), face(0.36, -0.045, 0.046), 0.034, 0.024, 0.55), 0.020)
    f = union(f, cone(q, face(0.18, 0.036, 0.050), face(0.31, 0.030, 0.052), 0.015, 0.013), 0.018)
    f = union(f, cone(q, face(0.34, -0.012, 0.054), face(0.52, -0.018, 0.044), 0.010, 0.006), 0.018)
    f = union(f, cone(q, face(0.04, 0.052, 0.027), face(-0.02, 0.066, 0.028), 0.026, 0.021), 0.020)
    # Sockets, nostrils and the line of the mouth.
    f = -union(-f, cone(q, face(0.262, 0.010, 0.072), face(0.30, 0.004, 0.072), 0.015, 0.012), 0.010)
    f = -union(-f, cone(q, face(0.955, 0.010, 0.030), face(0.925, 0.018, 0.038), 0.0075, 0.0045), 0.005)
    f = -union(-f, cone(q, face(0.99, -0.022, 0.012), face(0.78, -0.024, 0.038), 0.0035, 0.0025), 0.005)
    return f


def skin():
    count = np.ceil((HIGH - LOW) / CELL).astype(int)
    xs, ys, zs = (LOW[i] + CELL * np.arange(count[i]) for i in range(3))
    # The two halves are alike, so work one out and turn it over.
    half = count[0] // 2
    xs = (np.arange(count[0]) - half + 0.5) * CELL
    grid = np.stack(np.meshgrid(xs[half:], ys, zs, indexing="ij"), -1)
    right = flesh(grid)
    field = np.concatenate([right[::-1][-half:], right])[-count[0]:]
    volume = openvdb.FloatGrid(1.0)
    volume.copyFromArray(field.astype("f4"))
    points, triangles, quads = volume.convertToPolygons(isovalue=0.0, adaptivity=0.0)
    points = points * CELL + (xs[0], ys[0], zs[0])
    return points, [tuple(f) for f in triangles] + [tuple(f) for f in quads]


COAT, GREY, PALE, BLACK, BROWN = linear("8f7a68"), linear("6d625a"), linear("cfc3b0"), linear("1d1714"), linear("5e4130")


def coat(p, n):
    """A gemsbok: fawn grey with black points, a pale belly and a painted face."""
    x, y, z = np.abs(p[:, 0]), p[:, 1], p[:, 2]
    c = np.tile(COAT, (len(p), 1))

    def lay(colour, amount):
        nonlocal c
        c = c + (colour - c) * np.clip(amount, 0, 1)[:, None]

    lay(GREY, 0.70 * smooth(0.05, 0.25, y) * (z < 0.5))
    lay(PALE, 0.45 * smooth(-0.50, -0.68, z) * smooth(-0.32, -0.10, y))
    head_s, head_up, _ = axis(p, POLL, NOSE)
    head_s = head_s / np.hypot(NOSE[0] - POLL[0], NOSE[1] - POLL[1])
    neck_s, neck_a, _ = axis(p, NECK, POLL)
    body = smooth(0.52, 0.44, z) * smooth(-0.62, -0.52, z)
    leg = smooth(-0.255, -0.30, y)
    # The band runs from the elbow to the stifle. Below it the belly is white.
    line = -0.130 - 0.055 * bump(z, 0.12, 0.26) + 0.008 * np.sin(23 * z)
    lay(PALE, smooth(line, line - 0.03, y) * body)
    lay(BROWN, 0.45 * bump(y, line + 0.065, 0.035) * body * smooth(-0.36, -0.26, z) * smooth(0.40, 0.30, z))
    lay(BLACK, smooth(0.046, 0.030, np.abs(y - line)) * body * smooth(-0.37, -0.29, z) * smooth(0.43, 0.36, z))
    # Croup, dorsal stripe and tail root.
    lay(BLACK, 0.85 * smooth(0.030, 0.012, x) * smooth(0.18, 0.21, y) * smooth(-0.20, -0.45, z) * (z < 0))
    lay(BLACK, smooth(-0.655, -0.675, z) * smooth(-0.02, 0.05, y) * smooth(0.05, 0.03, x))
    # Dark gaskins and forearms over white cannons, with a dark patch in front.
    lay(PALE, leg)
    fore = z > 0
    shade = np.where(fore, smooth(-0.24, -0.30, y) * smooth(-0.50, -0.44, y), smooth(-0.24, -0.31, y) * smooth(-0.46, -0.40, y))
    inner = np.where(fore, 1.0, smooth(0.10, 0.125, x))
    lay(BLACK, 0.95 * shade * inner)
    front = smooth(0.0, 0.7, n[:, 2])
    lay(BLACK, 0.9 * front * smooth(-0.60, -0.64, y) * smooth(-0.79, -0.75, y) * fore)
    lay(GREY * 0.8, 0.7 * smooth(-0.85, -0.90, y))
    # Throat stripe down to the breast and a short dark mane.
    throat = smooth(0.03, 0.62, neck_s) * smooth(0.63, 0.56, neck_s)
    lay(BLACK, smooth(0.032, 0.018, x) * smooth(0.3, 0.6, n[:, 2] - 0.4 * n[:, 1]) * smooth(0.06, 0.16, neck_s) * smooth(0.66, 0.60, neck_s) * (head_up < 0.02))
    lay(BROWN, 0.75 * smooth(0.024, 0.008, x) * smooth(0.3, 0.7, n[:, 1] - 0.5 * n[:, 2]) * throat)
    # The face is white with a blaze, a stripe through each eye and a strap.
    head = smooth(0.0, 0.07, head_s) * smooth(0.27, 0.33, y)
    lay(PALE, head)
    lay(COAT, 0.6 * smooth(0.16, 0.05, head_s) * head)
    lay(BLACK, smooth(0.050 - 0.030 * head_s, 0.036 - 0.030 * head_s, x) * smooth(0.012, 0.028, head_up) * smooth(0.10, 0.16, head_s) * smooth(0.80, 0.72, head_s) * smooth(0.0, 0.05, np.abs(head_s - 0.375) - 0.004 + 0.12 * (head_s < 0.33) + 0.12 * (head_s > 0.42)))
    stripe = 0.285 + 1.1 * (0.0 - head_up) * 0.9
    lay(BLACK, smooth(0.055, 0.035, np.abs(head_s - stripe)) * smooth(0.034, 0.044, x + 0.25 * np.maximum(0, -head_up)) * smooth(0.050, 0.035, head_up) * head)
    lay(BLACK, 0.95 * smooth(-0.072, -0.088, head_up) * smooth(0.10, 0.2, head_s) * smooth(0.52, 0.44, head_s) * head)
    lay(linear("4a3b34"), 0.9 * smooth(0.87, 0.92, head_s) * (y > 0.27))
    return c


def pulls(p):
    """How far each vertex follows the neck, the upper and the lower leg."""
    x, y, z = np.abs(p[:, 0]), p[:, 1], p[:, 2]
    s = (y - HINGE[1]) * 0.86 + (z - HINGE[2]) * 0.51
    neck = smooth(-0.13, 0.26, s) * smooth(-0.24, -0.06, y) + smooth(-0.10, 0.10, axis(p, POLL, NOSE)[0]) * smooth(0.27, 0.33, y)
    fore = z > -0.02
    joint = np.where(fore, FRONT[1, 1], HIND[1, 1])
    centre = np.where(fore, 0.345, np.interp(y, (-0.30, -0.18), (-0.45, -0.42)))
    reach = np.where(fore, 0.15, 0.21)
    close = smooth(reach + 0.10, reach - 0.05, np.abs(z - centre)) * smooth(0.015, 0.085, x)
    upper = smooth(np.where(fore, 0.12, 0.15), -0.235, y) * close
    upper = np.maximum(upper, smooth(-0.235, -0.32, y))
    lower = smooth(joint + 0.045, joint - 0.045, y)
    leg = np.where(fore, 0, 2) + (p[:, 0] < 0)
    return np.stack([neck, leg, np.maximum(upper, lower), lower], 1)


class Parts:
    """Horns, ears, eyes, hooves and the tail, each following one bone."""

    def __init__(self):
        self.points, self.faces, self.colours, self.marks, self.count = [], [], [], [], 0

    def add(self, points, faces, colours, mark):
        points = np.asarray(points).reshape(-1, 3)
        self.points.append(points)
        self.colours.append(np.broadcast_to(colours, (len(points), 3)))
        self.marks.append(np.tile(np.array(mark, "f8"), (len(points), 1)))
        self.faces += [tuple(self.count + i for i in f) for f in faces]
        self.count += len(points)

    def tube(self, rings, colours, mark, flip=False):
        rings = np.asarray(rings)
        rows, sides = rings.shape[:2]
        faces = [(i * sides + k, i * sides + (k + 1) % sides, (i + 1) * sides + (k + 1) % sides, (i + 1) * sides + k) for i in range(rows - 1) for k in range(sides)]
        if flip:
            faces = [f[::-1] for f in faces]
        self.add(rings, faces, np.repeat(np.asarray(colours).reshape(-1, 3), sides, 0) if np.ndim(colours) > 1 else colours, mark)


def ring(at, u, v, a, b, sides):
    t = np.arange(sides) * 2 * np.pi / sides
    return at + np.cos(t)[:, None] * u * a + np.sin(t)[:, None] * v * b


def trimmings():
    parts = Parts()
    X, Y, Z = np.eye(3)
    for side in (-1, 1):
        flip = side < 0
        # Horns: nearly straight, ringed over the lower half.
        rows = []
        tones = []
        for f in np.concatenate([np.linspace(0, 0.60, 53), np.linspace(0.64, 1, 9)]):
            at = HINGE + (side * (0.028 + 0.058 * f), 0.508 + 0.70 * f, 0.215 - 0.262 * f - 0.085 * f * f)
            ridge = 1 + 0.11 * np.sin(f * 2 * np.pi * 26 * 0.5) ** 2 * (f < 0.60)
            r = 0.0195 * (1 - f) ** 0.68 * ridge + 0.0010
            rows.append(ring(at, X, -Z, r * 0.92, r, 9))
            tones.append(linear("2b231d") * (0.75 + 0.6 * (ridge - 1) / 0.11))
        parts.tube(rows, tones, (2, 8, 0, 0))
        # Ears are cupped leaves, white with a dark edge.
        root, tip = HINGE + (side * 0.046, 0.462, 0.190), HINGE + (side * 0.178, 0.520, 0.135)
        long = (tip - root) / np.linalg.norm(tip - root)
        out = np.cross(long, Y) * side
        out /= np.linalg.norm(out)
        up = np.cross(out, long) * side
        rows, tones = [], []
        for f in np.linspace(0, 1, 11):
            wide = 0.036 * np.sin(np.pi * (0.16 + 0.84 * f)) ** 0.75 + 0.0008
            at = root + (tip - root) * f + Y * 0.012 * np.sin(np.pi * f)
            t = np.arange(12) * 2 * np.pi / 12
            # The front of the leaf folds in, the back is round.
            depth = np.where(np.sin(t) > 0, -0.55 * np.sin(t) * (1 - 0.3 * f), 0.42 * np.sin(t))
            cup = np.where(np.sin(t) > 0, -0.42, 0.42) * np.abs(np.sin(t)) * wide
            rows.append(at + np.cos(t)[:, None] * up * wide - out * (0.42 * np.abs(np.sin(t)) * np.where(np.sin(t) > 0, 0.55, 1.0) * wide)[:, None])
            edge = np.abs(np.cos(t)) > 0.8
            tones.append(np.where((edge | (f > 0.86))[:, None], BLACK * 1.4, np.where((np.sin(t) > 0)[:, None], PALE * 0.72, COAT)))
        rings = np.array(rows)
        sides = 12
        faces = [(i * sides + k, i * sides + (k + 1) % sides, (i + 1) * sides + (k + 1) % sides, (i + 1) * sides + k) for i in range(10) for k in range(sides)]
        parts.add(rings, faces if side > 0 else [f[::-1] for f in faces], np.concatenate(tones), (2, 0, 0, 0))
        # Eyes, set into their sockets.
        long_head = np.hypot(NOSE[0] - POLL[0], NOSE[1] - POLL[1])
        u = np.array([0, NOSE[0] - POLL[0], NOSE[1] - POLL[1]]) / long_head
        lift = np.array([0, u[2], -u[1]])
        eye = np.array([0, POLL[0], POLL[1]]) + u * 0.281 * long_head + lift * 0.007 + X * side * 0.0535
        rows = [eye + Y * 0.0165 * np.sin(a) + 0.0165 * np.cos(a) * (np.cos(np.arange(12) * np.pi / 6)[:, None] * X + -np.sin(np.arange(12) * np.pi / 6)[:, None] * Z) for a in np.linspace(-np.pi / 2, np.pi / 2, 8)]
        parts.tube(rows, linear("140d08"), (2, 16, 0, 0))
        # Hooves: two toes with a cleft between them.
        for leg, foot in ((0, FRONT[2]), (2, HIND[2])):
            for toe in (-1, 1):
                centre = foot * (side, 1, 1) + (toe * 0.0165, 0, 0.034 if leg == 0 else 0.020)
                rows = []
                for h, long_z, wide, shift in ((0.052, 0.020, 0.0135, -0.012), (0.040, 0.029, 0.0165, -0.006), (0.0, 0.043, 0.0180, 0.006), (-0.034, 0.055, 0.0185, 0.018), (-0.035, 0.001, 0.001, 0.018)):
                    t = np.arange(12) * 2 * np.pi / 12
                    point = np.where(np.sin(t) > 0, 1.0, 0.72)
                    rows.append(centre + np.stack([wide * np.cos(t) * (1 - 0.35 * np.maximum(0, np.sin(t)) ** 2), np.full(12, h), shift + long_z * np.sin(t) * point], 1))
                parts.tube(rows, linear("26201c"), (0, 8 + leg + (side < 0), 1, 1))
    # The tail hangs from the croup and ends in a long black brush.
    path = np.array([(0.115, -0.655, 0.026), (0.070, -0.715, 0.021), (-0.05, -0.745, 0.015), (-0.17, -0.752, 0.015), (-0.24, -0.755, 0.030), (-0.36, -0.760, 0.040), (-0.50, -0.762, 0.026), (-0.60, -0.764, 0.004)])
    path = ease(path, 48)
    rows = [ring(np.array([0, y, z]), X, Z, r * 0.9, r, 12) for y, z, r in path]
    # Locks of the brush part toward the end.
    for i, (y, _, r) in enumerate(path):
        lock = 1 + 0.22 * smooth(-0.22, -0.36, y) * np.sin(3 * np.arange(12) * 2 * np.pi / 12 + 9 * y)
        centre = rows[i].mean(0)
        rows[i] = centre + (rows[i] - centre) * lock[:, None]
    tones = [BLACK if y < -0.10 else COAT * 0.55 for y, _, _ in path]
    parts.tube(rows, tones, (0, 0, 0, 0))
    return parts


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    points, faces = skin()
    mesh = bpy.data.meshes.new("raw")
    mesh.from_pydata(points, [], faces)
    raw = bpy.data.objects.new("raw", mesh)
    bpy.context.collection.objects.link(raw)
    bpy.context.view_layer.objects.active = raw
    # The face and the edges of the markings keep more of their vertices.
    near = smooth(0.60, 0.70, points[:, 2]) * smooth(0.25, 0.34, points[:, 1]) * 0.8 + 0.25 * smooth(-0.24, -0.34, points[:, 1])
    group = raw.vertex_groups.new(name="keep")
    for level in np.unique(np.round(near, 1)):
        group.add(np.nonzero(np.round(near, 1) == level)[0].tolist(), float(1 - level), "REPLACE")
    thin = raw.modifiers.new("thin", "DECIMATE")
    thin.ratio = 0.10
    thin.vertex_group = "keep"
    thin.vertex_group_factor = 1.0
    bpy.ops.object.modifier_apply(modifier=thin.name)
    mesh.validate()
    points = np.empty(3 * len(mesh.vertices))
    mesh.vertices.foreach_get("co", points)
    points = points.reshape(-1, 3)
    faces = [tuple(f.vertices) for f in mesh.polygons]
    p = points[list(faces[0])]
    e = 0.004
    slope = np.stack([flesh(points + d) - flesh(points - d) for d in np.eye(3) * e], 1)
    slope /= np.linalg.norm(slope, axis=1, keepdims=True)
    if np.dot(np.cross(p[1] - p[0], p[2] - p[0]), slope[faces[0][0]]) < 0:
        faces = [f[::-1] for f in faces]
    bpy.data.objects.remove(raw)
    parts = trimmings()
    # Hollows between the muscles hold shade, which keeps the form in flat light.
    hollow = np.clip(1.15 - flesh(points + slope * 0.035) / 0.035, 0, 0.6)
    colours = np.vstack([coat(points, slope) * (1 - 0.75 * hollow)[:, None], *parts.colours])
    marks = np.vstack([pulls(points), *parts.marks])
    body = len(points)
    faces += [tuple(body + i for i in f) for f in parts.faces]
    points = np.vstack([points, *parts.points])
    ground = np.array([0, 0.973, 0])
    shade = occlusion(points + ground, faces, 64)

    mesh = bpy.data.meshes.new("oryx")
    mesh.from_pydata(np.stack([points[:, 0], -points[:, 2], points[:, 1]], 1), [], faces)
    mesh.materials.append(material("hide"))
    mesh.polygons.foreach_set("use_smooth", np.ones(len(faces), "?"))
    layer = mesh.color_attributes.new("Shade", "FLOAT_COLOR", "POINT")
    layer.data.foreach_set("color", np.column_stack([colours, shade]).astype("f4").ravel())
    mesh.color_attributes.active_color = layer
    corner = np.concatenate([np.array(f) for f in faces])
    for name, pair in (("Neck", marks[:, :2]), ("Leg", marks[:, 2:])):
        # Blender counts V from the bottom of an image and glTF from the top.
        mesh.uv_layers.new(name=name).data.foreach_set("uv", (pair * (1, -1) + (0, 1))[corner].astype("f4").ravel())
    # The sculpture's own slope lights the thinned mesh.
    normals = np.empty(3 * len(points))
    mesh.vertices.foreach_get("normal", normals)
    normals = normals.reshape(-1, 3)
    normals[:body] = np.stack([slope[:, 0], -slope[:, 2], slope[:, 1]], 1)
    mesh.normals_split_custom_set_from_vertices(normals)
    bpy.context.collection.objects.link(bpy.data.objects.new("oryx", mesh))
    print(f"oryx: {sum(len(f) - 2 for f in faces)} triangles, {len(points)} vertices")
    target = ROOT / "assets/ground/oryx.glb"
    bpy.ops.export_scene.gltf(filepath=str(target), export_format="GLB", export_yup=True, export_animations=False,
                              export_materials="PLACEHOLDER", export_vertex_color="ACTIVE")
    print(target, target.stat().st_size)


if __name__ == "__main__":
    main()
