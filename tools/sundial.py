"""Bake the two-metre Sundial Canyon survey, lighting and rideable trail graph.

X and Z are metres in the original Launch Valley frame. All height changes
are relative to the four-metre erg. The original valley, surveyed tracks
and the edges of this region can therefore be left exactly intact.
"""
from argparse import ArgumentParser
from pathlib import Path
from struct import pack

import numpy as np

SAND = Path(__file__).resolve().parents[1] / "assets/sand"
SIZE, PITCH = 2048, 2
X0, Z0 = -2048, -1536
Z, X = np.ogrid[Z0:Z0 + 4096:2, X0:X0 + 4096:2]
Z, X = Z.astype("f"), X.astype("f")

# Nodes shared by multiple lines. Each route specifies a longitudinal
# profile so a graded route can actually climb from the wash to a rim.
FAN = (-148, 431, 34)
SPLIT = (-344, 642, 57)
RIM = (-955, 1018, 157)
CROSS = (-692, 1336, 74)
PASS = (44, 1148, 29.34)
MINE = (311, 443, 35.32)
STAIR = (559, 728, 52)
SEA = (1130, 928, 64.31)
SPUR = (-960, 383, 66)
HOME = (-71, 280, 14.42)
WELLS = (-310, -178, 42.17)
RAZOR = (-828, -1104, 41.97)

# Width at the tread shoulder and profile knots (x, z, height).
LINES = {
    "Sandstone Gate": (5.3, [(-19, 43, 17.4), (-43, 95, 17.9), (-60, 156, 16.3),
        (-64, 220, 14.6), HOME, (-77, 307, 16), (-106, 359, 24), FAN,
        (-201, 478, 41), (-277, 497, 45), (-330, 550, 50), SPLIT]),
    "The Staircase": (4.5, [SPLIT, (-330, 723, 63), (-389, 819, 72),
        (-511, 872, 79), (-619, 864, 91), (-706, 906, 103), (-810, 884, 115),
        (-902, 907, 132), (-945, 958, 145), RIM]),
    "Sunset Rim": (4.1, [RIM, (-956, 1108, 158), (-885, 1166, 153),
        (-808, 1140, 142), (-750, 1055, 127), (-691, 1052, 115),
        (-656, 1110, 101), (-691, 1190, 89), (-733, 1275, 80), CROSS]),
    "Dry Creek": (6.0, [CROSS, (-589, 1357, 70), (-445, 1299, 58),
        (-334, 1323, 47), (-239, 1391, 40), (-128, 1381, 33),
        (-54, 1306, 33), (-32, 1217, 30), PASS]),
    "Sundial Canyon": (4.9, [SPLIT, (-244, 667, 52), (-164, 740, 49),
        (-172, 849, 47), (-123, 951, 42), (-20, 1024, 34), PASS]),
    "Iron Gulch": (4.8, [MINE, (308, 508, 36), (357, 557, 39),
        (423, 586, 40), (491, 629, 46), STAIR]),
    "Juniper Run": (5.5, [STAIR, (532, 805, 55), (460, 831, 52),
        (327, 839, 44), (253, 896, 42), (234, 997, 39), (166, 1080, 32), PASS]),
    "Great Sea Road": (5.0, [STAIR, (649, 790, 56), (731, 775, 59),
        (814, 704, 62), (919, 703, 67), (1011, 791, 70), (1117, 839, 66), SEA]),
    "High Traverse": (3.9, [SEA, (1161, 1045, 66), (1269, 1120, 75),
        (1294, 1259, 84), (1181, 1360, 103), (998, 1445, 124), (919, 1566, 129),
        (813, 1618, 131), (683, 1596, 122), (528, 1440, 96), (465, 1346, 79),
        (345, 1399, 60), (224, 1358, 49), (92, 1246, 36), PASS]),
    "Red Bluff": (4.3, [RIM, (-1057, 1023, 154), (-1139, 954, 139),
        (-1142, 832, 126), (-1239, 750, 110), (-1332, 750, 103),
        (-1347, 660, 93), (-1242, 534, 80), (-1070, 494, 73), SPUR]),
    "Copper Cut": (5.4, [SPUR, (-901, 259, 59), (-806, 194, 57),
        (-710, 208, 62), (-624, 162, 61), (-573, 49, 55), (-539, -67, 53),
        (-488, -143, 47), (-406, -162, 42), WELLS]),
    "Razor Trail": (4.6, [WELLS, (-381, -271, 43), (-503, -343, 46),
        (-529, -446, 57), (-486, -565, 61), (-532, -723, 58),
        (-658, -795, 53), (-763, -788, 49), (-839, -858, 44), (-855, -989, 40), RAZOR]),
    "Lost Lake": (5.1, [RAZOR, (-961, -1135, 43), (-1110, -1083, 48),
        (-1195, -939, 53), (-1156, -806, 59), (-1224, -688, 61),
        (-1335, -653, 63), (-1436, -532, 75), (-1407, -374, 80),
        (-1305, -281, 74), (-1083, -197, 69), (-968, -75, 62),
        (-1004, 98, 64), (-1079, 222, 67), (-1062, 311, 68), SPUR]),
}

def smooth(a, b, t):
    u = np.clip((t - a) / (b - a), 0, 1)
    return u * u * (3 - 2 * u)


def mix(a, b, weight):
    return a + (b - a) * weight


def noise(rng, pitch):
    """Interpolated lattice in metres. Intentionally aperiodic across the tile."""
    grid = np.arange(SIZE, dtype="f") * PITCH / pitch
    k = grid.astype("i")
    t = smooth(0, 1, grid - k.astype("f"))
    data = rng.uniform(-1, 1, size=(k[-1] + 2,) * 2).astype("f")
    row = mix(data[k], data[k + 1], t[:, None])
    return mix(row[:, k], row[:, k + 1], t)


def desert():
    erg = np.fromfile(SAND / "erg.bin", "<u2").reshape(4096, 4096)
    i, j = X.astype("i") // 4, Z.astype("i") // 4
    def row(y):
        return mix(erg[y, i].astype("f"), erg[y, i+1].astype("f"), (X % 4) * .25)
    return mix(row(j), row(j+1), (Z % 4) * .25) / 128 - 128


def path(knots):
    """Cubic interpolation with the same tangent on both sides of each knot."""
    v = np.array(knots, "f")
    spacing = np.linalg.norm(np.diff(v[:, :2], axis=0), axis=1)
    d = np.cumsum(np.r_[0., spacing])
    tangent = np.gradient(v, d, axis=0)
    result = []
    for i, span in enumerate(spacing):
        t = np.arange(np.ceil(span / 5), dtype="f")[:, None] / np.ceil(span / 5)
        result.append(mix(v[i], v[i + 1], t * t * (3 - 2 * t)) +
                      t * (1 - t) * span * ((1 - t) * tangent[i] - t * tangent[i + 1]))
    return np.concatenate([*result, v[-1:]])


def trails():
    # Work in the footprint of each short segment. Heights on overlapping
    # aprons are weighted to avoid a discontinuity at the nearest-line divide.
    distance, width, target, weight = (np.zeros((SIZE, SIZE), "f") for _ in range(4))
    distance.fill(1000)
    routes = []
    for label, (shoulder, knots) in LINES.items():
        points = path(knots)
        routes.append(points)
        for (ax, az, ah), (bx, bz, bh) in zip(points, points[1:]):
            def region(a, b, origin):
                return slice(int((min(a, b) - origin - 66) // PITCH),
                             int((max(a, b) - origin + 66) // PITCH + 2))
            span = region(az, bz, Z0), region(ax, bx, X0)
            u, v = X[:, span[1]] - ax, Z[span[0], :] - az
            dx, dz = bx - ax, bz - az
            t = np.clip((u * dx + v * dz) / (dx * dx + dz * dz), 0, 1)
            sq = (u - dx * t)**2 + (v - dz * t)**2
            near = sq < distance[span]**2
            distance[span][near] = np.sqrt(sq[near])
            width[span][near] = shoulder
            k = np.exp(-sq / 164) * np.hypot(dx, dz)
            target[span] += k * mix(ah, bh, t)
            weight[span] += k
    return distance, width, target / np.maximum(weight, 1.e-20), routes


def joints(rng, x, z, pitch, stretch, trend):
    """Metres to the nearest joint of an uneven network, and how far it opened."""
    angle = np.deg2rad(np.float32(trend))
    u = (x * np.cos(angle) + z * np.sin(angle)) / pitch
    v = (z * np.cos(angle) - x * np.sin(angle)) / (pitch * stretch)
    u, v = u - u.min() + 1, v - v.min() + 1
    m = int(max(u.max(), v.max())) + 3
    seat, key = rng.uniform(.08, .92, (2, m, m)).astype("f"), rng.random((m, m)).astype("f")
    i, j = u.astype("i"), v.astype("i")
    near = [np.full_like(u, 1e9), 0., 0., 0.]
    second = [np.full_like(u, 1e9), 0., 0., 0.]
    for dj in (-1, 0, 1):
        for di in (-1, 0, 1):
            a, b = i + di, j + dj
            du, dv = a + seat[0, b, a] - u, b + seat[1, b, a] - v
            cell = [du * du + dv * dv, du, dv, key[b, a]]
            first = cell[0] < near[0]
            runner = np.where(first, near[0], cell[0]) < second[0]
            second = [np.where(runner, np.where(first, n, c), o) for n, c, o in zip(near, cell, second)]
            near = [np.where(first, c, n) for n, c in zip(near, cell)]
    # The joint is the bisector of the two closest blocks. Both blocks give
    # it the same share, so its width is constant along each side.
    gap = np.hypot(second[1] - near[1], second[2] - near[2])
    return (second[0] - near[0]) / (2 * gap) * pitch, smooth(.38, 1, (near[3] + second[3]) % 1)


def escarpment(heights, rock, drift, x, z, base, warp, grit, weather, lobes, faults, spec):
    """Sheer jointed sandstone over an apron of debris, with one sand ramp."""
    cx, cz, rx, rz, degrees, crest = spec
    # The apron is up to 180 m deep and the ramp up to 330 m long.
    pad = max(rx, rz) + 370
    def cut(c, begin):
        return slice(max(0, int((c - pad - begin) / PITCH)), max(0, int((c + pad - begin) / PITCH)))
    region = cut(cz, Z0), cut(cx, X0)
    angle = np.deg2rad(np.float32(degrees))
    p, q = x[region] - cx, z[region] - cz
    u = np.abs(p * np.cos(angle) + q * np.sin(angle)) + 1e-3
    v = np.abs(q * np.cos(angle) - p * np.sin(angle)) + 1e-3
    small = min(rx, rz)
    # Metres inside the outline. Dividing by the gradient keeps the apron as
    # deep at the ends of a long mesa as it is along the sides.
    n = ((u / rx)**3 + (v / rz)**3)**(1/3)
    fall = np.hypot(u**2 / rx**3, v**2 / rz**3) / n**2
    d = (1 - n) / np.maximum(fall, 1 / max(rx, rz))
    detail, chips, wind, lobe = warp[region], grit[region], weather[region], lobes[region]
    distance, opened, crevice, split = (f[region] for f in faults)
    # Water works back along the open joints and leaves alcoves in the rim.
    d += (lobe * 13 + detail * 5 + chips * 1.1) * min(1., small / 62)
    d -= 17 * opened * np.exp(-(distance / 13)**2) * (1 - smooth(8, 58, d))
    level = crest - .031 * (p - cx * .13) + .012 * q + wind * 3.7
    toe = base[region]
    section = (level - toe) / 106
    w = np.clip(.48 + .65 * section, .55, 1.7)
    s = d / w
    # Concave debris, a lower band, a bench of soft beds, the main wall and
    # a thin caprock. The bench narrows and widens around the mesa.
    bench = 5 + 5 * lobe
    rise = (.30 * smooth(-101, -8, s)**1.35 + .13 * smooth(-19, -11, s)
            + .07 * smooth(-12, bench, s) + .385 * smooth(bench, bench + 9, s)
            + .115 * smooth(bench + 12, bench + 15, s))
    deck = smooth(14, 40, s)
    weathering = (.8 * detail + .45 * chips) * smooth(-90, -20, s) * (1 - .6 * deck)
    weathering += deck * (2.6 * lobe + 1.1 * detail)
    wall = smooth(-24, -9, s)
    reach = 2 + 4.6 * opened
    weathering -= wall * opened * (13 - 7 * deck) * (1 - smooth(.3, 1, distance / reach))
    weathering -= wall * split * (2.1 - 1.1 * deck) * (1 - smooth(.2, 2.3, crevice))
    cap = mix(toe, level, rise) + weathering
    outcrop = np.maximum(heights[region], cap)
    exposed = .22 * smooth(-96, -35, s) + .78 * smooth(-22, -13, s)
    exposed *= 1 - deck * (.28 + .5 * smooth(-.25, .55, wind - lobe))
    exposed *= smooth(-9, -1, cap - outcrop)
    rock[region] = np.maximum(rock[region], exposed)
    heights[region] = outcrop
    # Wind out of the north piles sand against the walls it meets. The bank
    # reaches the rim at a grade a loaded truck can climb.
    side = np.deg2rad((cx * 7 + cz * 13) % 76 - 38)
    across = p * np.cos(side) + q * np.sin(side)
    facing = smooth(-20, 30, p * np.sin(side) - q * np.cos(side))
    out = (bench + 15 - s) * w
    crown = level + .6 - .37 * np.maximum(0, out) - .2 * np.maximum(0, -out)
    crown -= .52 * (np.sqrt(np.maximum(0, np.abs(across + 7 * lobe) - 9)**2 + 36) - 6)
    drift[region] = np.maximum(drift[region], mix(-1000, crown + .5 * detail, facing))


def flow(h):
    """Steepest of eight downhill directions, no wrapped drainage at borders."""
    pitch = np.float32(PITCH)
    cell = np.arange(h.size, dtype=np.int32).reshape(h.shape)
    down = np.full(h.shape, h.size, dtype=np.int32)
    grade = np.zeros_like(h)
    for dz, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)):
        a = slice(max(0, -dz), h.shape[0] - max(0, dz)), slice(max(0, -dx), h.shape[1] - max(0, dx))
        b = slice(max(0, dz), h.shape[0] + min(0, dz)), slice(max(0, dx), h.shape[1] + min(0, dx))
        drop = (h[a] - h[b]) / (pitch * (np.float32(1.414214) if dx and dz else 1))
        np.copyto(down[a], cell[b], where=drop > grade[a])
        np.maximum(grade[a], drop, out=grade[a])

    # Each hop doubles the collected upstream reach. One extra index is a
    # drain beyond all sinks. No sorting, recursion or direction cycles.
    target = np.append(down.ravel(), np.int32(h.size))
    area = np.ones(h.size + 1, dtype="f")
    for _ in range(14):
        if target[:-1].min() >= h.size:
            break
        area += np.bincount(target, area, minlength=h.size + 1)
        target = target[target]
        area[-1] = 0
    return grade, area[:-1].reshape(h.shape)


def weathered(h, exposed, fault):
    # Simplified stream-power incision, in relative units. Drainage forms
    # before the road is cut. The resistant beds recede more slowly than
    # the soft intervening strata. Keep the original wind-shaped dunes.
    for i in range(3):
        gradient, area = flow(h)
        bedding = h + .017 * X - .009 * Z + .87 * fault
        soft = .38 + .62 * smooth(-.93, .84, np.sin(bedding * .32))
        power = area**.44 * np.minimum(2, gradient)**.81
        cut = soft * exposed * np.minimum(3.3, power * .29)
        # Small slumps widen incisions. Ignore the isolated screen-space
        # sample that would otherwise become a grid-sized shaft.
        shoulders = sum(np.roll(cut, d, axis) for d in (-1, 1) for axis in (0, 1)) * .25
        h = h - .49 * cut - .51 * shoulders
    return h


def relief(base, distance, width, target):
    rng = np.random.default_rng(92011)
    a, b, c, d, e, f, g = (noise(rng, i) for i in (320, 139, 62, 29, 13, 6, 3))
    # Structural joints run in two directions, sheared by broad faults.
    x = X + a * 38 + b * 17 + c * 9 + d * 2.6
    z = Z + noise(rng, 192) * 19 - c * 7 + noise(rng, 28) * 3
    chips = e + .61 * f + .41 * g
    wear = d + .43 * e
    rock = np.zeros_like(base)
    drift = np.full_like(base, -1000)
    relief = base.copy()
    faults = (*joints(rng, x + 7 * d, z + 5 * e, 92, 1.9, 14), *joints(rng, x + 5 * e, z + 4 * d, 27, 1.4, -31))
    # The decks are part of the bed. A rider can traverse the top, use
    # a cleft as a climb, or follow the channel underneath the escarpment.
    for spec in [
        # Twin forewalls and the isolated shadow-casting needle.
        (-221, 656, 85, 195, 17, 138), (-127, 576, 42, 61, 11, 148),
        (-71, 706, 56, 88, -22, 103), (-342, 506, 79, 80, -18, 96),
        (141, 710, 112, 242, -25, 122), (218, 583, 54, 67, 10, 118),
        (307, 715, 80, 110, -19, 135), (481, 492, 56, 86, -24, 99),
        # Faulted ridge overlooking the jump park and a climbable rim.
        (-645, 679, 91, 245, 24, 142), (-718, 550, 58, 99, 16, 153),
        (-874, 1035, 265, 160, -18, 156), (-1086, 905, 120, 193, 16, 146),
        (-538, 1055, 135, 162, 17, 117), (-405, 1126, 82, 149, 25, 126),
        (-337, 941, 42, 63, 21, 133), (-574, 1398, 176, 95, -12, 93),
        (-1092, 1338, 230, 104, -33, 129), (-1291, 913, 58, 112, 24, 118),
        # Layered eastern benches above the Great Sea.
        (670, 1019, 116, 125, 13, 98), (853, 825, 83, 175, 39, 104),
        (813, 1525, 414, 137, -22, 135), (942, 1746, 315, 114, -8, 172),
        (1150, 1609, 145, 87, -12, 148), (1479, 1468, 123, 288, 29, 158),
        (1578, 986, 134, 212, -19, 127), (1332, 451, 156, 86, 49, 116),
        (630, 289, 91, 174, -21, 112), (736, 205, 84, 69, 0, 95),
        # The southern divide opens toward a broad dry lake basin.
        (-655, -221, 139, 214, -26, 120), (-593, -5, 52, 76, 8, 126),
        (-414, -610, 171, 109, 17, 103), (-533, -836, 99, 161, -38, 132),
        (-1378, -905, 193, 285, 21, 148), (-1551, -451, 118, 221, 12, 134),
        (-1215, -34, 87, 170, -11, 106), (-1270, 265, 194, 121, -28, 119),
        (-1608, 479, 113, 388, 24, 166), (-1553, 1418, 175, 289, -29, 155),
        (136, -855, 391, 152, -18, 132), (459, -646, 93, 176, 13, 140),
        (-87, 1812, 334, 177, 14, 113), (-460, 1993, 282, 88, -22, 121),
    ]:
        escarpment(relief, rock, drift, x, z, base, wear, chips, b, c, faults, spec)

    relief = weathered(relief, rock, wear)
    # Bank the sand after the rain has cut the rock. It has no gullies.
    bank = drift - relief
    rock *= 1 - smooth(-.6, 1.2, bank)
    relief = np.maximum(relief, drift) + .7 * np.maximum(0, 1 - np.abs(bank) / 1.7)**2

    # Windblown sediment descends to an old lake bed west of Razorback.
    lake = np.hypot((x + 910) * .69, z + 545)
    playa = 1 - smooth(109, 315, lake)
    floor = 31.7 + .036 * c + .028 * d + .041 * e + .012 * f
    relief = mix(relief, floor + .042 * np.maximum(0, lake - 64), playa)
    rock *= 1 - playa

    # Carve bends through the outcrop. Widen low runs into drainage fans.
    # Keep a continuous graded shelf in cuts, with a short crown and a berm.
    toe = distance - width
    cut = relief - target
    outside = smooth(1, 62, toe)
    # Side ravines follow joints through the sandstone. A debris fan
    # collects below each scarp. Local beds create resistant rock shelves.
    fault = np.sin(.034 * X + .019 * Z + 2.1 * c + .44 * e)
    cleft = (1 - smooth(.04, .67, abs(fault))) * (.76 + .45 * d)
    flank = np.clip(29 + 14 * c + 12 * b + 8 * a + 3 * e + 19 * cleft, 16., 79.)
    depth = np.clip(toe - 1.1, 0, None)
    bend = np.maximum(0, 7.4 + 4.3 * d + 6.8 * b + 3 * chips)
    bench = smooth(0., 18 + bend, depth) * .13
    headwall = .66 * smooth(bend + 3.7, bend + flank, depth)
    cap = .21 * smooth(bend + flank * .74, bend + flank * 1.43, depth)
    channel = (1 - np.minimum(1, bench + headwall + cap)) * (1 - smooth(48, 63, distance))
    channel = mix(channel, 1 - outside, smooth(0, 19, -cut))
    crown = .019 * np.maximum(0, 5 - distance)
    berm = .24 * np.exp(-((toe - 1.78) / 1.54)**2) * (.9 + .61 * d)
    washboard = .20 * c + .13 * d + .069 * e + .018 * f
    shelf = target + crown + berm + washboard
    rock = np.maximum(rock, smooth(8, 34, cut) * smooth(3, 14, toe) * (1 - outside))
    rock *= smooth(-1.2, 5.7, toe)

    # Preserve the delivery and MX loop and the nearby timing strip. Fade
    # to the original dune field on all four sides, including distant LOD.
    edge = np.maximum(abs(X), abs(Z - 512))
    core = np.maximum(np.maximum(-342-X, X-420), np.maximum(-335-Z, Z-293))
    mine = np.hypot(X - 296, Z - 360) - 127
    racing = np.hypot(X, np.maximum(abs(Z - 113) - 445, 0)) - 53
    jump = np.hypot(X + 484, np.maximum(abs(Z - 567) - 191, 0)) - 58
    return_leg = np.maximum(abs(X - 96) - 184, abs(Z - 333) - 70)
    protected = np.minimum.reduce([core, mine, racing, jump, return_leg])
    weight = smooth(0, 69, protected) * (1 - smooth(1730, 2020, edge))
    # The spur follows the unmodified approach beside the drag strip. Only
    # start grading beyond each junction with an existing service road.
    apron = np.where((X > -256) & (X < 120) & (Z > -200), smooth(282, 304, Z), 1.)
    apron = np.where((X > 120) & (X < 450) & (Z > 250), smooth(446, 466, Z), apron)
    apron = np.where((X < -256) & (Z < 40), smooth(311, 337, -X), apron)
    delta = mix((relief - base) * weight, shelf - base, channel * apron)
    # Break the upper beds into jointed ledges. The shallower sandy
    # shoulders can still be driven off the graded line.
    bed = (base + delta + .017 * X - .009 * Z + .69 * b + .31 * d) / 21
    t = bed - np.floor(bed)
    terrace = 21 * (.42 * (smooth(.26, .78, t) - t))
    delta += rock * weight * smooth(6., 19., toe) * (terrace + .4 * chips)
    # A broad sandy chute continues the launch line between the two
    # central walls. Two wind ramps share a shallow, long landing bench.
    # Higher, steeper lips on the outside reward choosing a line.
    axis = X + 9 + 7 * np.sin(.019 * Z)
    edge = np.abs(axis)
    chute = (1 - smooth(40, 77, edge + 2.4 * wear)) * smooth(514, 586, Z) * (1 - smooth(876, 965, Z))
    chute *= smooth(17, 57, distance)
    knots = [(496, 0, 21), (548, 0, 32), (601, 0, 38.5), (634, 0, 41.6),
             (661, 0, 47.4), (690, 0, 47.3), (739, 0, 51.6), (782, 0, 53.5),
             (825, 0, 47.3), (868, 0, 36.8), (910, 0, 32), (970, 0, 33.2)]
    roll = path(knots)
    surge = np.interp(Z + .07 * axis, roll[:, 0], roll[:, 2]).astype("f")
    bank = .00155 * axis**2 * (.56 + .53 * d + .25 * e)
    rim = (1.5 + 3.6 * smooth(13, 48, edge)) * np.exp(-((Z - 657 + .09 * axis) / 14)**2)
    loose = (.31 * d + .17 * e + .056 * f) * (.5 + .8 * smooth(21, 51, edge))
    delta = mix(delta, surge + bank + rim + loose - base, chute)
    rock *= 1 - chute
    # Loose sand cannot rest on a wall. Whatever the passes above decided,
    # faces past the angle of repose are bare sandstone.
    face = np.hypot(*np.gradient(base + delta, PITCH))
    for axis in (0, 1):
        face = (np.roll(face, 1, axis) + 2 * face + np.roll(face, -1, axis)) * .25
    rock = np.maximum(rock, smooth(.76, 1.12, face))
    # Let the trail join the existing lanes without a vertical kerb.
    track = 1 - np.clip(distance / 12., 0., 1.)
    # Earthworks retain a compact wearing course over very different beds.
    # A bench cut into the original bluff has less loose debris beneath it
    # than a filled draw. Large joints accumulate deeper pockets of fines.
    # Keep the pre-grading relief here so runtime contacts need no ray tests.
    fill = smooth(-13., 5., -cut)
    fan = smooth(-.67, .88, .69 * c + .52 * d + .38 * e + .27 * f + .55 * cleft)
    deposit = .26 + .44 * fill + (.23 + .23 * fill) * fan
    # Four-metre samples at 5 mm precision. Include a halo for the graded
    # shoulders and bilinear lookups. Zeroes outside it compress well.
    cover = np.where(distance <= 13., deposit, 0.)[::2, ::2]
    return delta, rock * weight, track, cover


def horizon(h, slope):
    shadow = h.copy()
    for i in range(11):
        k = 1 << i
        a = shadow[:-k, :-k]
        np.maximum(a, shadow[k:, k:] - k * PITCH * slope, out=a)
    # Square root encoding preserves centimetres near the contact and
    # leaves enough overhead for the crowns of trees and sandstone arches.
    return np.sqrt(np.maximum(0, shadow - h)) * 32


def bake(folder, proof):
    folder.mkdir(parents=True, exist_ok=True)
    base = desert()
    distance, width, target, routes = trails()
    delta, rock, track, cover = relief(base, distance, width, target)
    assert np.isfinite(delta).all() and abs(delta).max() < 255
    raw = np.rint(delta * 128 + 32768).astype("<u2")
    h = base + raw.astype("f") / 128 - 256
    raw.tofile(folder / "sundial.bin")
    assert np.isfinite(cover).all() and 0 <= cover.min() <= cover.max() <= 1.275
    np.rint(cover * 200).astype("u1").tofile(folder / "subgrade.bin")
    light = np.stack([horizon(h, .608), horizon(h, .162), rock * 255, track * 255], axis=-1)
    np.clip(np.rint(light), 0, 255).astype("u1").tofile(folder / "sundial_light.bin")
    with (folder / "trails.bin").open("wb") as dest:
        dest.write(pack("<4sI", b"SC01", len(routes)))
        for name, line in zip(LINES, routes):
            label = name.encode("utf-8")
            dest.write(pack("<IH", len(line), len(label)))
            dest.write(label)
            dest.write(line[:, :2].astype("<f4").tobytes())
    total = sum(np.linalg.norm(np.diff(line[:, :2], axis=0), axis=1).sum() for line in routes)
    print(f"{len(routes)} trails, {total:.0f} m. Bed {h.min():.1f} to {h.max():.1f} m.")
    if proof:
        from PIL import Image
        grad = np.gradient(h, PITCH)
        light = (.62 + .59 * np.clip(-grad[0] * .7 - grad[1] * .7, -1, 1))
        color = mix(np.array([.9,.74,.56]), np.array([.66,.34,.19]), rock[...,None])
        color = color * light[...,None] * (1 + .36 * (h[...,None] - 64) / 80)
        color = mix(color, np.array([.04,.84,.94]), track[...,None])
        Image.fromarray(np.clip(color[::-1,::-1]*255,0,255).astype("u1")).save(proof)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=SAND)
    parser.add_argument("--proof", type=Path, help="optional relief plot with the trails")
    args = parser.parse_args()
    bake(args.out, args.proof)
