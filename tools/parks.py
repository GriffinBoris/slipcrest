"""Bake the east district's metre grid and paired sun horizons (NumPy only)."""
from argparse import ArgumentParser
from pathlib import Path

import numpy as np
from numpy import sin, cos

parser = ArgumentParser(description=__doc__)
parser.add_argument("--park-only", action="store_true", help="leave the independent open desert twilight survey alone")
args = parser.parse_args()

OUT = Path(__file__).resolve().parents[1] / "assets/sand"
rng = np.random.default_rng(566403)
z, x = np.ogrid[-1024:1024, -1024:1024]
z, x = z.astype(np.float32), x.astype(np.float32)


def smooth(a, b, t):
    u = np.clip((t - a) / (b - a), 0, 1)
    return u * u * (3 - 2 * u)


def soft(t, w):
    return .5 * (t + np.sqrt(t * t + w * w))


def bell(t, width):
    return np.exp(-((t / width) ** 2))


def noise(scale):
    """Uncorrelated lattice, bicubic weight curve."""
    n = 2048 // scale + 2
    a = rng.uniform(-1, 1, (n, n)).astype(np.float32)
    p = np.arange(2048, dtype=np.float32) / scale
    i = p.astype(np.int32)
    u = smooth(0, 1, p - i)
    v = a[i] * (1 - u[:, None]) + a[i + 1] * u[:, None]
    return (v[:, i] * (1 - u) + v[:, i + 1] * u).astype(np.float32)


def blend(old, new, mask):
    return old + mask * (new - old)


# Long folds and marching ridges remain passable between all five sites.
a, b, c, d, e = [noise(i) for i in (128, 64, 32, 16, 8)]
h = 49 + 6 * a + 3 * b + 1.2 * c
h += 5.4 * sin(.034 * z + .016 * x + .52 * b) + 3.1 * cos(.032 * x - .017 * z + a)

# Titan Bowl. Steep, scalloped horseshoe with a smooth dogleg into the centre.
dx, dz = (x + 380) / .42, (z + 551) / .42
r = np.hypot(dx, dz * .93)
theta = np.arctan2(dz, dx)
rim = 13 * sin(theta * 4) + 9 * cos(theta * 7) + 13 * sin(theta * 3)
r += smooth(85, 340, r) * (rim + 10 * b + 3 * c)
bowl = 31 + .42 * .47 * (soft(r - 76, 42) - soft(r - 318, 11))
bowl -= .42 * .44 * (soft(r - 352, 22) - soft(r - 525, 21))
bowl += .42 * smooth(83, 240, r) * (5 * a + 2 * b + .8 * c)
h = blend(h, bowl, 1 - smooth(352, 550, r))

# Wall Run. Keep a steep trick lip on a shorter, 108 m hill climb.
dx, s = x + 400, z - 215
side = smooth(17, 113, abs(dx))
u = s + (21 * b + 8 * c) * side
wall = 42 + .214 * (soft(u - 9, 8) - soft(u - 113, 7))
wall += .179 * (soft(u - 34, 10) - soft(u - 109, 7))
wall -= .16 * (soft(u - 141, 12) - soft(u - 290, 17))
wall += (15 * bell(s - 71, 109) + 7 * a + 3 * b) * side
wall += .78 * cos(.039 * dx) + .12 * sin(.07 * s) * bell(s - 73, 41)
h = blend(h, wall, (1 - smooth(124, 310, abs(dx))) * (1 - smooth(246, 381, abs(s - 81))))

# Kite Ridge. Natural staggered kickers with broad return slopes.
dx, s = x - 20, z + 420
side = smooth(6, 77, abs(dx))
line = 55 - .008 * s + side * (9 * b + 3 * c)
for i, (centre, height, width) in enumerate(
    [(38, 1.8, 7.5), (85, 2.45, 10), (143, 2.7, 14), (209, 3.6, 17), (287, 5.5, 22)]
):
    u = s - centre + side * (21 * b + .17 * dx * (-1) ** i)
    line += height * (1 + .47 * side * a) * bell(u, width)
h = blend(h, line, (1 - smooth(43, 208, abs(dx))) * (1 - smooth(334, 499, abs(s - 237))))

# Red Narrows. A sandy drainage winding between resistant sandstone shelves.
# Successive benches recede by different amounts so the cliffs break into
# pillars, stone aprons and side channels. All volumes are actual terrain.
s = z + 670
channel = 410 + (42 * sin(.016 * s - 2.3) + 17 * sin(.029 * s)) * smooth(65, 218, s)
dx = x - channel
wall = abs(dx) - 24 - 5 * cos(.034 * s) - 7 * b
edge = wall + 7 * c + 3 * d + 1.3 * e
floor = 41 - .014 * s + 2.2 * sin(.053 * s) + 2 * a + 1.4 * b + .66 * c
apron = .54 * (soft(edge + 10, 7) - soft(edge - 20, 4))
shelf = smooth(13, 21, edge) * (13 + 6 * b + 2 * c)
shelf += smooth(24, 30, edge + 6 * c) * (22 + 7 * b)
shelf += smooth(37, 48, edge + 11 * c + 17 * b) * (18 + 12 * a + 5 * b)
shelf += smooth(57, 72, edge + 24 * b + 7 * d) * (26 + 15 * a + 9 * b)
shelf += (15 * a + 9 * b + 4 * c + 1.3 * d + .62 * e) * smooth(12, 57, edge)
canyon = (1 - smooth(181, 371, abs(dx))) * (1 - smooth(332, 492, abs(s - 257)))
h = blend(h, floor + apron + shelf, canyon)
rock = canyon * smooth(8, 20, edge + 2 * e)

# Lantern camp, flanked by low windbreak berms and a gentle runout.
dx, s = x - 210, z - 475
camp = 43 + x * 0 + .027 * soft(s - 74, 3)
# Raised rock outcrops support the tents and masts. The lip the
# wheels encounter follows the same metre grid as the visible ledge.
pad = np.hypot(abs(abs(dx) - 18), np.maximum(abs(s - 37) - 19, 0))
camp += 2.1 * bell(np.maximum(0, pad - 5), 7)
camp += 2.3 * (1 - smooth(4.8, 7.8, pad))
rock = np.maximum(rock, (1 - smooth(6.2, 8.7, pad)) * .97)
camp += smooth(23, 83, abs(dx)) * (11 * a + 4 * b + 1.3 * c)
h = blend(h, camp, (1 - smooth(48, 156, abs(dx))) * (1 - smooth(85, 234, abs(s - 32))))
# The western playa sits between an old shoreline and the bowl. The
# measured half mile has a further 475 m of level braking room to the north.
shore = np.maximum(abs(x + 819), abs(z) - 620)
salt = 71 + .04 * sin(.022 * z) + .017 * a + .012 * c
h = blend(h, salt, 1 - smooth(39, 182, shore))
# Heron Wash. The water table sits at 44 m. A raised central gravel bar
# separates two crossings. Follow the bar west to skirt the deeper fork.
# The dry rim encloses the entire rendered water patch, even at low LOD.
dx, dz = x - 580, z - 260
radius = np.hypot(dx, 1.45 * dz)
edge = np.hypot(dx + .25 * dz + 8 * c, 1.52 * dz + 9 * b + 4 * d)
edge += 6 * c + 2.4 * d + 1.2 * e
bed = 43.64 + .086 * d + .045 * e + .13 * c + .12 * sin(.053 * dx)
bed += .74 * smooth(46, 83, edge) + 1.76 * smooth(75, 121, edge)
bar = dz - 3 - 5 * sin(dx * .092) - .14 * dx + 2.2 * e
bed += (1.28 + .28 * c) * bell(bar, 10 + 2 * d) * (1 - smooth(9, 47, dx))
bed += 1.36 * bell(dx + 18, 9) * bell(bar - 2, 6)
bed += .84 * bell(dx + 59, 16) * bell(dz + 11, 41)
rim = smooth(90, 132, radius)
bed += rim * (4 + 1.8 * b + 1.25 * c + .6 * d) + 2.4 * bell(edge - 104, 17) * smooth(17, 55, abs(dx))
limit = 1 - smooth(152, 221, radius)
h = blend(h, bed, limit)
rock *= 1 - limit

# A gravel fan under the finish lip. Carry the crest down the middle of the
# ravine and let the original steep faces show through along both flanks.
# The patch begins beyond the water boundary and leaves both channels intact.
fall = soft(z - 377, 5) - soft(z - 442, 10)
fan = 50.16 - .198 * fall + .28 * b + .24 * c + .09 * d
span = abs(dx + 8 + 2.5 * c) / (1 + .006 * np.maximum(z - 377, 0))
apron = smooth(373, 388, z) * (1 - smooth(434, 480, z)) * (1 - smooth(23, 61, span))
h += apron * soft(fan - h, .54)

raw = np.rint((128 + h) * 128).astype("<u2")
raw.tofile(OUT / "park.bin")
h = raw.astype(np.float32) / 128 - 128


def horizon(slope):
    # Parallel prefix maximum along a ray towards the sun.
    shadow = h.copy()
    for i in range(11):
        k = 1 << i
        a = shadow[:-k, :-k]
        np.maximum(a, shadow[k:, k:] - k * slope, out=a)
    return np.minimum((shadow - h) * 96, 255)


# Prebaked horizon occlusion, exposed rock fraction, broad crevice shadows.
occlusion = np.zeros_like(h)
for spacing in (3, 7, 16, 32):
    average = sum(np.roll(h, i, j) for i in (-spacing, spacing) for j in (0, 1)) / 4
    occlusion += np.clip((average - h) / spacing, 0, 1)
light = np.stack([horizon(.608), horizon(.162), rock * 255, occlusion * 63], axis=-1)
light.astype("u1").tofile(OUT / "park_light.bin")

if args.park_only:
    raise SystemExit(0)

# Low-angle shadows also reach far beyond the riders on the legacy dunes.
# Store at 8 m pitch with a filtered transition at the penumbra.
base = np.fromfile(OUT / "erg.bin", "<u2").reshape(4096, 4096).astype(np.float32) / 128
occ = base.copy()
for i in range(10):
    k = 1 << i
    np.maximum(occ, np.roll(occ, (-k, -k), (0, 1)) - k * 4 * .162, out=occ)
shade = np.clip((occ - base) * 38, 0, 255)
shade.reshape(2048, 2, 2048, 2).mean((1, 3)).astype("u1").tofile(OUT / "twilight.bin")
