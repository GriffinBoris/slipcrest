"""The lie of the land: one map, shared by terrain.py, sundial.py and coast.py.

Metres from the start in Launch Valley, +X east, +Z south. A dry riverbed
drains the valley northwards between two tablelands into Heron Wash, the marsh
at Alder Flats and the sea. Wind off the beach carries sand inland. It piles
up in the east and south, where nothing stands in its way.
"""
import numpy as np

# Trail junctions (x, z, height). Each trail is a line through its knots, so a
# graded route can climb from the valley floor to a rim.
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
TRAILS = {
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

# Sandstone tablelands. Outline, height of the deck and its fall to the east.
PLATEAUS = {
    "Sunset Mesa": (146, .014, [(-1360, -1190), (-1290, -1010), (-1335, -800), (-1490, -640), (-1565, -430),
        (-1500, -265), (-1325, -130), (-1215, -70), (-1290, 40), (-1480, 20), (-1600, -120), (-1760, -90),
        (-1850, -250), (-1770, -420), (-1640, -520), (-1700, -690), (-1690, -860), (-1560, -930), (-1540, -1110)]),
    "West Rim": (151, .012, [(-1200, 330), (-1345, 420), (-1490, 590), (-1500, 800), (-1395, 925), (-1260, 1030),
        (-1215, 1190), (-1290, 1380), (-1225, 1560), (-1330, 1730), (-1520, 1790), (-1640, 1690), (-1600, 1530),
        (-1740, 1420), (-1870, 1230), (-1820, 1010), (-1690, 900), (-1720, 720), (-1860, 560), (-1800, 390),
        (-1620, 340), (-1500, 250), (-1330, 240)]),
    "High Divide": (157, .034, [(-1190, 1080), (-1125, 860), (-980, 800), (-800, 760), (-735, 560), (-640, 470),
        (-545, 545), (-560, 730), (-455, 800), (-330, 890), (-295, 1010), (-400, 1200), (-545, 1190), (-615, 1000),
        (-700, 960), (-790, 1230), (-975, 1235)]),
    "South Table": (122, .006, [(-790, 1430), (-640, 1455), (-480, 1390), (-330, 1450), (-190, 1500), (-70, 1440),
        (90, 1500), (215, 1650), (250, 1810), (110, 1960), (-150, 2000), (-420, 2085), (-690, 2035), (-810, 1860),
        (-900, 1640)]),
    "Star Mesa": (142, -.010, [(410, 1590), (480, 1360), (640, 1300), (790, 1410), (930, 1350), (1080, 1250),
        (1210, 1190), (1320, 1330), (1290, 1540), (1110, 1760), (820, 1845), (560, 1770)]),
    "Gate West": (134, .02, [(-300, 520), (-190, 470), (-92, 530), (-86, 700), (-95, 860), (-125, 905), (-225, 800),
        (-300, 650)]),
    "Gate East": (128, .01, [(90, 500), (170, 490), (260, 555), (350, 590), (420, 690), (385, 790), (250, 800),
        (180, 950), (100, 900)]),
    "Juniper Bench": (103, .02, [(545, 890), (640, 835), (770, 865), (860, 765), (965, 790), (1045, 900),
        (930, 1010), (800, 1175), (620, 1160), (545, 1040)]),
    "Ore Ridge": (109, .0, [(690, 430), (668, 250), (725, 110), (850, 130), (890, 300), (815, 450)]),
    "North Ridge": (127, .0, [(-455, -960), (-330, -1035), (-60, -1045), (140, -965), (205, -830), (110, -705),
        (-130, -690), (-255, -560), (-420, -500), (-425, -650), (-470, -800)]),
    "Copper Butte": (118, .0, [(-800, -170), (-755, -350), (-640, -425), (-580, -320), (-570, -140), (-625, 10),
        (-710, 50), (-795, -40)]),
    "Mirage Butte": (104, .0, [(1700, -640), (1745, -760), (1850, -770), (1880, -650), (1800, -580)]),
    "The Anvil": (84, .0, [(930, -420), (900, -510), (965, -575), (1020, -500)]),
}

# Riverbed from Iron Gulch to the marsh (x, z, height of the bed, half width).
RIVER = [(655, 520, 45, 9), (590, 380, 37.5, 12), (548, 190, 31, 15), (600, -20, 26, 18), (585, -250, 21.5, 20),
         (505, -450, 18, 22), (455, -660, 15, 24), (505, -880, 12.6, 26), (470, -1090, 10.7, 27),
         (430, -1230, 9.6, 30), (430, -1340, 9, 34), (372, -1465, 8.2, 26), (270, -1600, 6.8, 24),
         (215, -1760, 4.4, 24), (150, -1920, 2.3, 26), (95, -2080, .8, 30), (40, -2220, .32, 34), (5, -2350, .12, 26), (-14, -2425, -.1, 15)]
# Water stands in this basin. Match Simulation/Terrain/Wash.cs.
HERON = (430, -1340, 9.)
# Salt pan (x, z, half axes, level). Match TerrainField.Playa and playa().
MIRAGE = (1330, -560, 330, 760, 31.)
LAKE = (-910, -545)
# Nothing shelters the ground beyond this line, and the great dunes begin.
SEA_LINE = [(1700, 240), (1420, 420), (1290, 700), (1330, 1000), (1480, 1300), (1420, 1700), (1050, 2060),
            (420, 2220), (-300, 2260), (-1000, 2200), (-1700, 2020), (-2060, 1600), (-2130, 900), (-2080, 200),
            (-2150, -500), (-2400, -1000), (-6000, -1150), (-6000, 9000), (9000, 9000), (9000, -400), (2300, -200)]


def smooth(a, b, t):
    u = np.clip((t - a) / (b - a), 0, 1)
    return u * u * (3 - 2 * u)


def mix(a, b, weight):
    return a + (b - a) * weight


def inside(outline, x, z):
    """Metres from the outline of a polygon, positive inside it."""
    shape = np.broadcast_shapes(np.shape(x), np.shape(z))
    near, odd = np.full(shape, 1e12, "f"), np.zeros(shape, bool)
    for (ax, az), (bx, bz) in zip(outline, outline[1:] + outline[:1]):
        dx, dz = np.float32(bx - ax), np.float32(bz - az)
        u, v = x - np.float32(ax), z - np.float32(az)
        t = np.clip((u * dx + v * dz) / (dx * dx + dz * dz), 0, 1)
        np.minimum(near, (u - t * dx)**2 + (v - t * dz)**2, out=near)
        if az != bz:
            odd ^= ((z < az) != (z < bz)) & (u < v * dx / dz)
    return np.where(odd, 1, -1) * np.sqrt(near)


def path(knots, step=5):
    """Cubic interpolation with the same tangent on both sides of each knot."""
    v = np.array(knots, "f")
    spacing = np.linalg.norm(np.diff(v[:, :2], axis=0), axis=1)
    tangent = np.gradient(v, np.cumsum(np.r_[0., spacing]), axis=0)
    result = []
    for i, span in enumerate(spacing):
        t = np.arange(np.ceil(span / step), dtype="f")[:, None] / np.ceil(span / step)
        result.append(mix(v[i], v[i + 1], t * t * (3 - 2 * t)) +
                      t * (1 - t) * span * ((1 - t) * tangent[i] - t * tangent[i + 1]))
    return np.concatenate([*result, v[-1:]]).astype("f")


def along(line, x, z, reach):
    """Distance to a line and the height and width of its nearest point."""
    points = path(line, 20)
    shape = np.broadcast_shapes(np.shape(x), np.shape(z))
    near = np.full(shape, reach * reach, "f")
    height, width = np.full(shape, points[0, 2], "f"), np.full(shape, points[0, 3], "f")
    for a, b in zip(points, points[1:]):
        rows = np.flatnonzero(abs(z[:, 0] - (a[1] + b[1]) / 2) < reach + 20)
        cols = np.flatnonzero(abs(x[0] - (a[0] + b[0]) / 2) < reach + 20)
        if not len(rows) or not len(cols):
            continue
        part = slice(rows[0], rows[-1] + 1), slice(cols[0], cols[-1] + 1)
        u, v = x[:, part[1]] - a[0], z[part[0]] - a[1]
        d = b - a
        t = np.clip((u * d[0] + v * d[1]) / (d[0]**2 + d[1]**2), 0, 1)
        sq = (u - t * d[0])**2 + (v - t * d[1])**2
        closer = sq < near[part]
        near[part][closer] = sq[closer]
        height[part][closer] = (a[2] + t * d[2])[closer]
        width[part][closer] = (a[3] + t * d[3])[closer]
    return np.sqrt(near), height, width


def river(h, x, z, a=0, b=0, c=0, d=0, e=0, f=0):
    """Cut a braided bed of sand and gravel between its banks, and its last pool.

    The letters are noise, from 320 m features down to 6 m. Returns the height
    and the share of the ground that the river has worked.
    """
    distance, level, width = along(RIVER, x, z, 330)
    distance = distance + 7 * b + 4 * c + 1.5 * d
    width = width * (1 + .3 * a)
    edge = distance - width
    # Threads of the last flood weave between low bars.
    bed = level + .34 * np.sin(distance * .21 + 3 * b + .013 * z) * smooth(0, 12, width - distance)
    bed = bed + .16 * c + .10 * d + .05 * e + .02 * f + .5 * smooth(-9, 0, edge)
    # The outer bank is undercut and steep, then the ground lies back.
    bank = 1.5 + .9 * smooth(-.4, .6, c)
    shore = bed + bank * smooth(-1, 4.5, edge) + .055 * np.maximum(0, edge - 4)
    # Tributaries and slumps break up the foot of the valley sides.
    shore += (.24 + .07 * a) * np.maximum(0, edge - 46 - 34 * b - 17 * c)
    # Fill hollows under the bed too, or the water would never have left.
    cut = mix(np.minimum(h, shore), shore, 1 - smooth(4, 60, edge))
    near = 1 - smooth(210, 300, distance)
    h, worked = mix(h, cut, near), 1 - smooth(4, 60, edge)

    # Heron Wash. A gravel bar parts two crossings. Follow it west to stay
    # out of the deeper one. A dry rim holds the pool.
    dx, dz = x - HERON[0], z - HERON[1]
    radius = np.hypot(dx, 1.45 * dz)
    edge = np.hypot(dx + .25 * dz + 8 * c, 1.52 * dz + 9 * b + 4 * d) + 6 * c + 2.4 * d + 1.2 * e
    pool = HERON[2] - .36 + .086 * d + .045 * e + .13 * c + .12 * np.sin(.053 * dx)
    pool = pool + .74 * smooth(46, 83, edge) + 1.76 * smooth(75, 121, edge)
    bar = dz - 3 - 5 * np.sin(dx * .092) - .14 * dx + 2.2 * e
    pool += (1.28 + .28 * c) * np.exp(-(bar / (10 + 2 * d))**2) * (1 - smooth(9, 47, dx))
    pool += 1.36 * np.exp(-((dx + 18) / 9)**2 - ((bar - 2) / 6)**2)
    pool += .84 * np.exp(-((dx + 59) / 16)**2 - ((dz + 11) / 41)**2)
    rise = pool + smooth(90, 132, radius) * (1.5 + .8 * b + .5 * c)
    limit = 1 - smooth(136, 225, radius)
    return mix(h, rise, limit).astype("f"), np.maximum(worked, limit).astype("f")
