"""Bake Whetstone Mesa, the slickrock on top of West Rim.

Run after sundial.py. Old dunes turned to stone here, so the deck is domes,
fins and bedding ledges with sand in the lows. Nothing below is drawn on top:
the same quarter-metre samples move the mesh, light it and carry the wheels.
"""
from argparse import ArgumentParser

import numpy as np

from layout import inside, mix, path, smooth
from slabs import PITCH, SAND, Boulder, axes, exposure, lowest, meshes, noise, relight, soften, survey, write

ORIGIN = -1728, 764
# The part of the deck that is worn to bare rock.
DECK = [(-1500, 896), (-1448, 912), (-1420, 952), (-1392, 978), (-1346, 1022), (-1330, 1080), (-1332, 1190),
        (-1350, 1250), (-1480, 1262), (-1640, 1262), (-1676, 1200), (-1664, 1080), (-1650, 1000), (-1618, 935), (-1565, 890)]
LEVEL = 152.6
# The way up from Red Bluff (x, z, height): a tongue of rock that lies against the wall.
TONGUE = [(-1330, 768, 104.6), (-1320, 798, 109.5), (-1326, 832, 118), (-1352, 860, 128.5), (-1390, 879, 139),
          (-1426, 899, 148.4), (-1450, 924, 152.6), (-1464, 952, 153.4)]
# Whalebacks: centre, half length, half width, height and heading of the long axis.
DOMES = [
    (-1396, 1046, 44, 25, 8.7, 80), (-1364, 1092, 32, 22, 6.7, 55), (-1420, 1094, 37, 24, 10.2, 105), (-1370, 1152, 42, 25, 9.3, 70),
    (-1428, 1148, 36, 20, 7.0, 95), (-1390, 1210, 46, 28, 11.3, 115), (-1456, 1196, 40, 26, 8.4, 85), (-1346, 1204, 26, 19, 5.8, 95),
    (-1472, 1040, 36, 19, 5.5, 65), (-1512, 1216, 44, 25, 9.9, 60), (-1454, 1246, 34, 20, 5.8, 35), (-1500, 1006, 30, 17, 4.6, 115),
    (-1530, 958, 38, 21, 7.5, 75), (-1484, 964, 26, 15, 3.8, 95), (-1566, 1238, 38, 22, 7.8, 100), (-1356, 1050, 20, 15, 4.3, 35),
    (-1430, 1012, 30, 14, 3.5, 70), (-1640, 1130, 30, 17, 4.9, 60), (-1628, 1222, 34, 21, 6.7, 120), (-1560, 1052, 22, 13, 3.8, 80)]
# The stepped butte. Its beds are thin on the north side and thick on the far one.
CAKE = -1532, 1116, 47, 41, 11.5
# Parallel fins: middle, half length, half width, height, share of the length that ramps at the north and south end.
FINS_AT, FINS_TREND = (-1602, 1012), 9
FINS = [(-27, 2, 47, 3.1, 6.6, .55, .10), (-14.6, -4, 52, 2.5, 8.2, .12, .50), (-3.4, 3, 55, 2.9, 7.2, .62, .20),
        (9.2, -2, 46, 2.3, 8.6, .16, .16), (20.4, 6, 40, 3.4, 5.4, .5, .5)]
POTHOLES = [(-1392, 1206, 3.4, .9), (-1400, 1198, 2.1, .6), (-1384, 1214, 1.7, .5), (-1372, 1150, 2.9, .8), (-1364, 1143, 1.6, .45),
            (-1418, 1092, 2.6, .7), (-1452, 1194, 3.1, .85), (-1445, 1202, 1.5, .4), (-1396, 1046, 2.3, .6), (-1510, 1218, 2.7, .7),
            (-1535, 1113, 2.4, .7), (-1526, 1120, 1.4, .45), (-1426, 976, 1.9, .5), (-1452, 984, 2.7, .6), (-1526, 960, 2.2, .6)]


# In the order of src/world/Boulders.cs. The last three are plainer, for small stones.
BOULDERS = "boulder0", "boulder1", "boulder2", "boulder3", "blockA", "blockB", "blockC"
# The boulder garden: a gully below the fins, crossed from north to south. Rocks
# grow from the sandy line in the east to the one for crawlers in the west.
GARDEN = (-1658, -1600), (1122, 1206)
# Blocks that fell off a ledge or a fin: middle, spread, count and largest size.
FALLEN = [((-1524, 1163), 9, 7, 1.0), ((-1566, 1132), 6, 5, .9), ((-1587, 1066), 5, 5, 1.0), ((-1636, 1050), 5, 5, 1.2),
          ((-1342, 826), 7, 7, 1.3), ((-1301, 792), 4, 4, 1.7), ((-1345, 786), 4, 3, 1.5), ((-1404, 918), 5, 4, .8), ((-1404, 1128), 4, 4, .7)]


def smax(a, b, reach):
    h = np.clip(.5 + .5 * (a - b) / reach, 0, 1)
    return mix(b, a, h) + reach * h * (1 - h)


def beds(level, thick, lip):
    """Turn a slope into ledges. The lip is the share of a bed that the riser takes."""
    n = np.floor(level / thick)
    t = level / thick - n
    return (n + mix(.12 * t, 1, smooth(1 - lip, 1, t))) * thick


def dome(x, z, at, along, across, high, trend):
    a = np.deg2rad(trend)
    u, v = (x - at[0]), (z - at[1])
    u, v = (u * np.cos(a) + v * np.sin(a)) / along, (v * np.cos(a) - u * np.sin(a)) / across
    # Wind came from one side, so the far flank is the steeper one.
    v = np.where(v > 0, 1.25 * v, .9 * v)
    return high * (1 - (u * u + v * v)**.80)


def cracks(rng, across, along, spacing):
    """Metres to the nearest line of a set of long joints, and how far it opened."""
    k = np.arange(np.floor(across.min() / spacing), np.ceil(across.max() / spacing) + 2)
    lines = (k + rng.uniform(-.36, .36, len(k))) * spacing
    i = np.clip(np.searchsorted(lines, across.ravel()).reshape(across.shape), 1, len(k) - 1)
    i = np.where(across - lines[i - 1] < lines[i] - across, i - 1, i)
    # Each joint opens and closes along its length.
    phase, pitch = rng.uniform(0, 7, len(k)), rng.uniform(.028, .055, len(k))
    return np.abs(across - lines[i]).astype("f"), smooth(-.15, .75, np.sin(along * pitch[i] + phase[i])).astype("f")


def tongue(x, z):
    """Distance to the left of the line, and the height it has there."""
    line = path(TONGUE, 3)
    near, side, level = np.full(np.broadcast_shapes(x.shape, z.shape), 1e9, "f"), 0, 0
    for a, b in zip(line, line[1:]):
        d = b[:2] - a[:2]
        u, v = x - a[0], z - a[1]
        t = np.clip((u * d[0] + v * d[1]) / (d @ d), 0, 1)
        sq = (u - t * d[0])**2 + (v - t * d[1])**2
        closer = sq < near
        near = np.where(closer, sq, near)
        side = np.where(closer, (u * d[1] - v * d[0]) / np.hypot(*d), side)
        level = np.where(closer, a[2] + t * (b[2] - a[2]), level)
    return np.sqrt(near) * np.sign(side), level


def rockbed(x, z, bed, rng):
    a, b, c, d, e = (noise(rng, i) for i in (70, 31, 13, 5.5, 2.2))
    g, h, f = noise(rng, 58), noise(rng, 24), noise(rng, 1.1)
    u, v = x + 8 * a + 4.5 * b + 1.3 * c, z + 8 * g + 4.5 * h + 1.3 * noise(rng, 11)
    rock = LEVEL - .2 + 1.5 * noise(rng, 44) + .9 * noise(rng, 20) + .22 * c
    for cx, cz, *shape in DOMES:
        rock = smax(rock, LEVEL - 1.2 + dome(u, v, (cx, cz), *shape) * (1 + .16 * h), 2.4)
    r = np.sqrt(((u - CAKE[0]) / CAKE[2])**2 + ((v - CAKE[1]) / CAKE[3])**2)
    cake = LEVEL - 1.2 + CAKE[4] * np.minimum(1, 1.16 * (1 - r**1.35))
    on_cake = smooth(-.6, 1.2, cake - rock)
    rock = smax(rock, cake, 1.2)
    # How strongly the beds stand out. Most of the rock is worn smooth, and no
    # ledge runs far before it breaks down into a ramp.
    stepped = mix(.95 * smooth(.10, .55, noise(rng, 39) + .4 * h), 1, on_cake)
    stepped *= .25 + .75 * smooth(-.55, -.05, noise(rng, 15) + .3 * d)
    side = np.arctan2(z - CAKE[1], x - CAKE[0])
    # North is easy, east and west are middling and the south side is for crawlers.
    south = smooth(-.75, .75, np.sin(side) + .25 * b)
    level = rock + .030 * (x + 1530) - .019 * (z - 1100) + .75 * b + .30 * c + .10 * d
    ledges = 0
    for thick, lip, share in ((.36, .36, 1 - smooth(.15, .45, south)), (.62, .32, smooth(.15, .45, south) * (1 - smooth(.62, .88, south))),
                              (1.12, .28, smooth(.62, .88, south))):
        ledges = ledges + share * (beds(level, thick, lip) - level)
    rock = rock + stepped * mix(beds(level, .52, .46) - level, ledges, on_cake)
    # Cross-beds: finger-deep ribs. The dunes lay at a slant, each set another way.
    dip = np.where(noise(rng, 37) + .3 * c > 0, .21 * x + .07 * z, .05 * x - .24 * z)
    rib = np.abs(((level + dip) * 2.9 + .5 * d) % 1 - .5) * 2
    rock = rock + .040 * (smooth(.15, .9, rib) - .5) * smooth(-.6, .2, h + .5 * d)

    # The fins, split from one block by joints that weathered into slots.
    t = np.deg2rad(FINS_TREND)
    across = (x - FINS_AT[0]) * np.cos(t) + (z - FINS_AT[1]) * np.sin(t)
    along = (z - FINS_AT[1]) * np.cos(t) - (x - FINS_AT[0]) * np.sin(t)
    for at, mid, half, wide, high, north, south in FINS:
        s = (along - mid + 5 * h) / (2 * half) + .5
        ends = np.minimum(np.clip(s / north, 0, 1), np.clip((1 - s) / south, 0, 1))
        top = high * ends**.9 * (1 + .13 * h) + .55 * c
        # A fin bulges and pinches, and its soft beds are eaten back.
        off = np.abs(across - at - 2.0 * h - 1.1 * c) - wide * (1 + .30 * noise(rng, 17) + .12 * d)
        lean = top - .07 * np.maximum(0, off + wide)**2
        face = lean * (1 - smooth(-.45, 1.1 + .45 * c, off)) - 1.5 * smooth(.6, 1.6, off)
        layer = LEVEL - .7 + face
        rock = np.maximum(rock, layer + .8 * smooth(.3, 1.2, face) * (beds(layer + .3 * c, 1.7, .5) - layer - .3 * c))

    # Joints cross everything. The open ones hold sand.
    for spacing, trend, wide, deep in ((17, 14, .26, .7), (29, 104, .34, .9)):
        q = np.deg2rad(trend)
        near, opened = cracks(rng, x * np.cos(q) + z * np.sin(q) + 2.6 * b + .7 * c + .15 * d, z * np.cos(q) - x * np.sin(q), spacing)
        gap = wide * (.3 + .9 * opened) * (1 + .35 * d)
        rock = rock - deep * opened * (1 - smooth(.35 * gap, 1.5 * gap, near))
    for px, pz, wide, deep in POTHOLES:
        q = np.hypot(x - px + .35 * c + .22 * d, (z - pz) * 1.18 + .3 * d) / wide
        rock = rock - deep * (1 - smooth(.52, 1.06, q)) + .06 * np.exp(-((q - 1.12) / .16)**2)
    return rock + .022 * d + .016 * e + .009 * f


def garden(rng, height, lane):
    """Kind, place, turn and size of each boulder, none of them on the lane."""
    found = []

    def drop(x, z, size):
        j, i = round((z - ORIGIN[1]) / PITCH), round((x - ORIGIN[0]) / PITCH)
        if size < .2 or lane[j, i] < size + 1.5 or any(np.hypot(x - o[1], z - o[3]) < .74 * (size + o[5]) for o in found):
            return
        n = max(1, round(.5 * size / PITCH))
        low = height[j - n:j + n + 1, i - n:i + n + 1].min()
        found.append((rng.integers(4) if size > .6 else 4 + rng.integers(3), x, low + size * rng.uniform(.02, .20), z, rng.uniform(0, 2 * np.pi), size))

    (west, east), (north, south) = GARDEN
    for scale, tries in ((1.25, 90), (.75, 200), (.4, 330)):
        for _ in range(tries):
            share, z = rng.uniform(), rng.uniform(north, south)
            drop(west + (east - west) * share, z, scale * rng.uniform(.75, 1.25) * (1.65 - 1.15 * share))
    for (x, z), spread, count, size in FALLEN:
        for k in range(count):
            drop(x + rng.normal(0, .6 * spread), z + rng.normal(0, .6 * spread), size * (1 if k == 0 else rng.uniform(.25, .7)))
    return found


def bake(proof):
    x, z = axes(*ORIGIN)
    rng = np.random.default_rng(40417)
    bed = survey(x, z)
    share = exposure(x, z)
    rock = rockbed(x, z, bed, rng)
    broad, small, fine = noise(rng, 34), noise(rng, 9), noise(rng, 2.7)
    edge = inside(DECK, x, z) + 9 * broad + 2.5 * small
    worn = smooth(0, 17, edge)

    # Sand lies level in the lows and thins out against the rock.
    low = soften(lowest(soften(rock, .75), 6), 4)
    sand = low + .16 + .30 * broad + .10 * small
    pits = soften(lowest(rock, .75), .5) + .05 + .06 * small
    sand = np.maximum(sand, pits)

    side, level = (soften(f, 1.6) for f in tongue(x, z))
    lobe, knob = noise(rng, 16), noise(rng, 5)
    # The foot spreads into an apron, so the way up shows from the trail.
    foot = 1 - smooth(6, 58, np.hypot(x - TONGUE[0][0], z - TONGUE[0][1]))
    off = np.abs(side + 1.8 * broad + .9 * small)
    # A smooth lane keeps to the left. Low ledges cross the rest in places, and
    # the flanks fall away in thicker beds between worn shoulders.
    crown = level - .010 * np.minimum(off, 9)**2 + .22 * lobe + .12 * small + .04 * fine
    bedded = crown + .8 * broad + .5 * lobe + .30 * small + .08 * fine
    ledges = mix(beds(bedded, .34, .34), beds(bedded, .58, .36), smooth(-.1, .3, broad)) - bedded
    crown = crown + ledges * smooth(-3.6, -1.4, side + .5 * small) * smooth(.05, .5, lobe + .4 * small)
    flank = np.maximum(0, off - 7 - 9 * foot - 2.4 * lobe - 1.2 * small)
    fall = crown - (.62 + .22 * broad) * flank - .012 * flank**2 + (1.5 * lobe + .7 * small + .3 * knob) * smooth(0, 7, flank)
    worn_bed = fall + 1.5 * broad + 1.1 * lobe + .35 * small
    thick = mix(beds(worn_bed, 1.1, .5), beds(worn_bed, 2.7, .42), smooth(-.25, .25, lobe + .5 * broad)) - worn_bed
    spur = fall + smooth(1, 5, flank) * smooth(-.45, .25, noise(rng, 12) + .4 * knob) * .8 * thick
    notch = crown + .62 * np.maximum(0, off - 9 - 9 * foot)
    ends = smooth(0, 9, np.hypot(x - TONGUE[0][0], z - TONGUE[0][1]) + 3 * small)
    # The deck takes over where the line runs out on top.
    top = smooth(LEVEL - 5, LEVEL - .6, level)
    # Where the way cuts through a dune, its sand slumps to a soft shoulder.
    open_bed = np.minimum(bed, -smax(-bed, -notch, 4))
    ground = np.maximum(open_bed, spur)
    swept = 1 - smooth(5 + 7 * foot, 9 + 9 * foot, off + 2 * small + knob)
    bare = np.maximum(smooth(.0, .16, spur - open_bed), swept) * ends

    surface = np.maximum(rock, sand)
    bared = 1 - smooth(.0, .07, sand - rock)
    on_deck = worn * (1 - (1 - top) * (1 - smooth(7, 15, off)))
    height = mix(ground, surface, on_deck)
    cover = mix(np.maximum(share * (1 - bare), bare), bared, on_deck)
    stones = np.zeros_like(height)
    shapes = meshes(SAND.parent / "ground/landforms.glb")
    shapes = [Boulder(*shapes[name]) for name in BOULDERS]
    poses = garden(rng, height, np.abs(side + 2.5))
    for kind, *pose in poses:
        shapes[kind].raise_on(stones, height, *ORIGIN, *pose)
    np.array(poses, "<f4").tofile(SAND / "boulders.bin")
    height = write("slickrock", bed, height, cover, stones)
    print(f"{len(poses)} boulders, rock over {(cover * on_deck).sum() / 16:.0f} m2 of {on_deck.sum() / 16:.0f} m2 of deck")
    relight(*ORIGIN, height)
    if proof:
        from PIL import Image
        gz, gx = np.gradient(height, .25)
        height = height + stones
        gz, gx = np.gradient(height, .25)
        lit = np.clip((.55 + .6 * (-gx * .7 + gz * .7)) / np.sqrt(1 + gx**2 + gz**2), .05, 1.2)
        colour = mix(np.array([.93, .76, .55]), np.array([.72, .38, .22]), cover[..., None]) * lit[..., None]
        Image.fromarray(np.clip(colour * 255, 0, 255).astype("u1")).save(proof)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--proof", help="optional shaded plan")
    bake(parser.parse_args().proof)
