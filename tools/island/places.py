"""Places that people dug and built, laid on the finished island. bake.py calls them once the
tracks lie, so nothing here moves a track.

Everything here is x east and z south, as in the game, on windows of the two-metre grid.
Materials have four metres, so a mask is averaged on its way there."""
import numpy as np
from shape import CELL, HALF, N, OY, blur, mix, noise, smooth
SAND, TURF, LITTER, MUD, LAVA, STONE, SALT, GRAVEL = range(8)


def spline(high, x, z):
    """The height at any place, read as the game reads it."""
    u, v = (x + HALF) / 2 + .5, (z + HALF) / 2 + .5; i, j = u.astype(int), v.astype(int); f, g = u - i, v - j; wide = high.shape[1]; flat = high.ravel(); n = i - 1 + (j - 1) * wide
    row = lambda k, f: .5 * (1 - f) ** 2 * flat[k] + (.75 - (f - .5) ** 2) * flat[k + 1] + .5 * f ** 2 * flat[k + 2]
    return (.5 * (1 - g) ** 2 * row(n, f) + (.75 - (g - .5) ** 2) * row(n + wide, f) + .5 * g ** 2 * row(n + 2 * wide, f)).astype('f4')


class Window:
    """A part of the island to work on. Leave with store(). With cells of less than two metres it only
    holds heights and colours of its own, and sheets() makes a finer sheet of it. Where they cut rock its colours count on walls too."""

    def __init__(self, isle, west, east, north, south, cell=2., rock=False):
        self.isle, self.cell, self.rock = isle, cell, rock; i, j, k, l = (4 * round((v + HALF) / 8) for v in (west, east, north, south))
        self.fine, self.wide = (slice(k, l), slice(i, j)), (slice(k // 2, l // 2), slice(i // 2, j // 2))
        self.x, self.z = (a.astype('f4') for a in np.meshgrid(np.arange(2. * i, 2. * j, cell) - HALF, np.arange(2. * k, 2. * l, cell) - HALF))
        if cell == 2: self.h, self.level = isle.high[self.fine].copy(), isle.stand[self.fine].copy()
        else: self.h = spline(isle.high, self.x, self.z); self.tint = np.stack([spline(np.repeat(np.repeat(isle.tint[..., c], 2, 0), 2, 1), self.x + 1, self.z + 1) for c in range(3)], -1)

    def noise(self, wave, seed, octaves=1, gain=.5): return noise(wave, seed, octaves, gain, self.x, OY - self.z)

    def coarse(self, mask):
        a = np.pad(mask, 1, 'edge'); a = a[:-2] + 2 * a[1:-1] + a[2:]; return ((a[:, :-2] + 2 * a[:, 1:-1] + a[:, 2:]) / 16)[::2, ::2]

    def wide_of(self, a):
        """A sheet of the wide grid on the fine one."""
        return np.repeat(np.repeat(a[self.wide], 2, 0), 2, 1)

    def paint(self, mask, colour=None, kind=None, **state):
        """Lay a colour, a material, or a value of the ground such as moisture over a mask."""
        mask = np.clip(np.broadcast_to(mask, self.x.shape), 0, 1).astype('f4')
        if self.cell < 2:
            if colour is not None: self.tint += (np.asarray(colour, 'f4') - self.tint) * mask[..., None]
            return
        m = self.coarse(mask); isle, w = self.isle, self.wide
        if colour is not None: isle.tint[w] += (np.asarray(colour, 'f4') - isle.tint[w]) * m[..., None]
        if kind is not None: part = isle.share[(slice(None), *w)]; part *= 1 - m; part[kind] += m
        for name, value in state.items(): a = getattr(isle, name)[w]; a += (value - a) * m

    def store(self): self.isle.high[self.fine], self.isle.stand[self.fine] = self.h, self.level

    def sheet(self, high):
        """What the written survey lacks here: the missing height, which fades out at the border, and the colour, which
        fades more slowly. The colour also ends where the game lays bare the rock of a wall."""
        rows, columns = self.h.shape; j, i = np.ogrid[:rows, :columns]; rim = self.cell * np.minimum(np.minimum(i, columns - 1 - i), np.minimum(j, rows - 1 - j)); keep = smooth(1, 9, rim)
        lack = (self.h - spline(high, self.x, self.z)) * keep; gy, gx = np.gradient(self.h, self.cell); there = smooth(3, 25, rim + 5 * self.noise(14, 213, 2)) * keep * (1 if self.rock else smooth(.8, .62, np.hypot(gx, gy)))
        return np.clip(np.rint((lack + 8) * 4096), 0, 65535).astype('<u2'), np.rint(np.dstack([self.tint, there]).clip(0, 1) * 255).astype('u1')


def sheets(windows, high):
    """All finer sheets side by side in one picture: how many, then west, north, columns and rows of each, the heights and the colours."""
    head = [len(windows), *(int(v) for w in windows for v in (w.x[0, 0], w.z[0, 0], *w.h.shape[::-1]))]; tall = max(len(w.h) for w in windows); parts = [w.sheet(high) for w in windows]
    pad = lambda a, value: np.pad(a, [(0, tall - len(a))] + [(0, 0)] * (a.ndim - 1), constant_values=value)
    return np.array(head, '<i4').tobytes() + np.hstack([pad(lack, 32768) for lack, _ in parts]).tobytes() + np.hstack([pad(colour, 0) for _, colour in parts]).tobytes()


def curve(points, closed=False):
    """A round line through points, one place per metre."""
    p = np.array(points, float); n = len(p); q = p if closed else np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]]); t = np.arange(0, 1, .02)[:, None]; out = []
    for i in range(n if closed else n - 1):
        a, b, c, d = (q[(i + k - 1) % n] if closed else q[i + k] for k in range(4))
        out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t ** 2 + (3 * b - a - 3 * c + d) * t ** 3))
    out = np.vstack(out + [p[:1] if closed else p[-1:]]); s = np.r_[0, np.hypot(*np.diff(out, axis=0).T).cumsum()]
    at = np.linspace(0, s[-1], round(s[-1]) + 1); return np.stack([np.interp(at, s, out[:, k]) for k in (0, 1)], 1)


def even(a, reach, closed=False):
    k = np.ones(2 * reach + 1) / (2 * reach + 1); return np.convolve(np.pad(a, reach, 'wrap' if closed else 'edge'), k, 'valid')


def beside(w, line, reach):
    """For every point near a line: metres along it and metres to its right, 1e3 beyond the reach."""
    along, aside, near = np.zeros_like(w.x), np.full_like(w.x, 1e3), np.full_like(w.x, reach); west, north = w.x[0, 0], w.z[0, 0]; r = int(reach / w.cell) + 1
    for i, (a, b) in enumerate(zip(line, line[1:])):
        c, k = int((a[0] - west) / w.cell), int((a[1] - north) / w.cell); box = slice(max(0, k - r), max(0, k + r + 2)), slice(max(0, c - r), max(0, c + r + 2)); d = b - a
        px, pz = w.x[box] - a[0], w.z[box] - a[1]; t = np.clip((px * d[0] + pz * d[1]) / (d @ d), 0, 1); u, v = px - t * d[0], pz - t * d[1]; far = np.hypot(u, v)
        closer = far < near[box]; near[box] = np.where(closer, far, near[box]); along[box] = np.where(closer, i + t, along[box]); aside[box] = np.where(closer, np.where(d[0] * pz - d[1] * px < 0, -far, far), aside[box])
    return along, aside


def away(w, points):
    """Metres outside a closed outline, negative within."""
    line = curve(points, True)[:-1:4]; line = np.vstack([line, line[:1]]); far = np.full_like(w.x, 1e6); inside = np.zeros(w.x.shape, bool)
    for a, b in zip(line, line[1:]):
        d = b - a; px, pz = w.x - a[0], w.z - a[1]; t = np.clip((px * d[0] + pz * d[1]) / (d @ d), 0, 1); far = np.minimum(far, (px - t * d[0]) ** 2 + (pz - t * d[1]) ** 2)
        if a[1] != b[1]: inside ^= ((a[1] > w.z) != (b[1] > w.z)) & (w.x < a[0] + (w.z - a[1]) / (b[1] - a[1]) * (b[0] - a[0]))
    far = np.sqrt(far); return np.where(inside, -far, far)


def shelf(h, road, off, cut, fill): return np.clip(h, road - fill * off, road + cut * off)


# ---- borders
def fray(isle, regions, still):
    """Let one ground run into the next. Near the border of each region everything that lies on the survey is
    fetched from three places some way off, and those ways wind, so a smooth outline breaks into tongues, bays
    and patches, with their plants. Now one of the three counts more, now another: an even mix would be a grey film. Where still is one, nothing moves. The heights stay as they are."""
    near = np.zeros_like(still)
    for region in regions: b = blur(region.astype('f4'), 75); near = np.maximum(near, smooth(.03, .36, 2 * np.minimum(b, 1 - b)))
    j, i = np.nonzero(near * (1 - still) > .01); m = (near * (1 - still))[j, i] / CELL; layers = (*isle.share, *(isle.tint[..., k] for k in range(3)), isle.moisture, isle.loose, isle.growth); found = np.zeros((len(layers), len(i)), 'f4')
    part = np.stack([np.exp(2.6 * noise(38, 531 + way, 3)[j, i]) for way in range(3)]); part /= part.sum(0)
    for way in range(3):
        x, y = (np.clip(from_ + m * sum(a * noise(wave, 1301 + 40 * way + 10 * k + n, 2)[j, i] for n, (wave, a) in enumerate(((280, 125), (100, 72), (36, 30), (13, 10)))), 0, N - 1.01) for k, from_ in enumerate((i, j)))
        c, r = x.astype(int), y.astype(int); f, g = x - c, y - r
        for a, into in zip(layers, found): into += ((a[r, c] * (1 - f) + a[r, c + 1] * f) * (1 - g) + (a[r + 1, c] * (1 - f) + a[r + 1, c + 1] * f) * g) * part[way]
    # Islands would look like blots of ink on the salt. Only what reaches in from its edge, or lies close to it, may stay.
    white = regions[1] > .5; dark = white.copy(); dark[j, i] &= found[SALT] < .5; dark &= isle.share[SALT] > .5; bay = ~white | dark & (blur(white.astype('f4'), 60) < .9)
    for _ in range(90): step = bay.copy(); step[1:] |= bay[:-1]; step[:-1] |= bay[1:]; step[:, 1:] |= bay[:, :-1]; step[:, :-1] |= bay[:, 1:]; bay = step & (dark | ~white)
    kept = 1 - smooth(.05, .35, blur((dark & ~bay).astype('f4'), 14))[j, i]
    for a, new in zip(layers, found): a[j, i] += (new - a[j, i]) * kept


def meadow(isle, plain, strip):
    """A grass plain is not of one colour, and moss creeps over an airstrip nobody uses. It stays firm: people race there."""
    dry, lush, small = noise(230, 451, 3), noise(170, 452, 3), noise(22, 453, 2)
    def lay(mask, colour, kind=None):
        m = np.clip(mask, 0, 1)[..., None]; isle.tint += (np.asarray(colour, 'f4') - isle.tint) * m
        if kind is not None: isle.share *= 1 - m[..., 0]; isle.share[kind] += m[..., 0]
    lay(plain * smooth(.1, .9, lush + .3 * small) * .75, [.43, .43, .22]); lay(plain * smooth(.1, .9, dry + .3 * small) * .7, [.57, .50, .32]); lay(plain * .25, [.50, .47, .26])
    lay(plain * smooth(.02, .3, strip) * smooth(.2, 1.2, noise(75, 454, 2) + .7 * small) * .5, [.52, .49, .265])


# ---- the gravel pit
FLOOR = [(-306, 474), (-312, 400), (-308, 334), (-302, 288), (-262, 270), (-190, 277), (-130, 282), (-70, 286), (-12, 291), (28, 312), (43, 360), (40, 412), (26, 452), (14, 486), (-60, 540), (-240, 540)]
LOOP = [(-55, 452), (-125, 459), (-178, 450), (-212, 434), (-224, 409), (-209, 390), (-176, 384), (-140, 393), (-104, 398), (-76, 387), (-67, 368), (-82, 351), (-118, 353), (-162, 345), (-203, 347), (-234, 336), (-245, 316), (-229, 299),
    (-190, 296), (-140, 304), (-85, 305), (-35, 311), (0, 326), (15, 358), (11, 396), (-12, 434)]
POOL = (-28, 380)


def jump(lip, high, rise, top, fall, bend=7):
    """A bend, a straight face that ends in a lip, a top, an edge and a straight slope to land on, which
    runs out in another bend: metres along, then heights. Rise and fall are metres per metre."""
    up, down = high / rise + bend / 2, high / fall + 3; t, back = np.arange(0, up, .25), np.arange(0, down, .25)
    return np.r_[lip - up + t, lip, lip + top + back, lip + top + down], np.r_[np.where(t < bend, rise * t * t / (2 * bend), rise * (t - bend / 2)), high, np.where(down - back < 6, fall * (down - back) ** 2 / 12, high - fall * back), 0]


def standing(s):
    """What stands on the loop, by the metre along it."""
    y = np.zeros_like(s)
    for shape in JUMPS: y = np.maximum(y, np.interp(s, *shape, left=0, right=0))
    first, count, pitch, high, wide = WHOOPS; t = (s - first) % pitch / wide; return np.where((s > first) & (s < first + count * pitch) & (t < 1), np.maximum(y, high * np.sin(np.pi * t) ** 2), y)


# A tabletop, a double with a trough that can be rolled, a step up to the terrace and a tabletop that comes down from it.
JUMPS = [jump(255, 2.8, .33, 15, .15), jump(439, 2.4, .35, 1.2, .62), ([440, 445.2, 446, 449.2, 452.4, 470, 477], [1, 1, 1.12, 2.4, 2.4, .35, 0]), jump(639, 2.0, .24, 12, .15), jump(753, 2.8, .29, 18, .15)]
# The first one, how many, from one to the next, how high and how long.
WHOOPS = 675, 8, 7., .48, 5.
WALL = 2.2


# Climbs and roads: a line, half its width, its height at each point (None for the ground there) and how steep its sides are cut.
CLIMBS = [([(-262, 372), (-292, 371), (-322, 362), (-346, 344)], 5), ([(-286, 308), (-296, 278), (-305, 238), (-322, 186), (-340, 128)], 5), ([(-168, 288), (-174, 255), (-180, 212), (-185, 170), (-188, 134)], 5)]
HAUL = [(104, 214), (118, 250), (112, 292), (92, 330), (64, 364), (42, 388), (24, 408)]
# Where trucks went between the ramp, the heaps and the plain. Only their traces are left.
TRUCKS = [[(26, 412), (-6, 416), (-44, 424), (-84, 416), (-128, 421), (-150, 420)], [(-122, 440), (-108, 456), (-96, 474), (-74, 484), (-66, 498)], [(-126, 442), (-160, 440), (-196, 456), (-216, 478), (-256, 478), (-296, 494)],
    [(-128, 534), (-142, 506), (-150, 480), (-138, 456), (-124, 438)], [(-216, 478), (-262, 452), (-280, 412), (-262, 374)], [(-150, 480), (-60, 482), (8, 474), (30, 448)], [(-126, 442), (-112, 408), (-126, 400)]]
# What the screen has sorted, and the rows that trucks have tipped: a place, a height and how light it is.
HEAPS = [(-197, 420, 7.2, 1.12), (-187, 432, 3.6, .95), (-178, 408, 3.0, 1.2), (-146, 408, 3.9, 1.15), (-138, 412, 2.6, 1.1), (-145, 433, 4.6, .82), (-134, 437, 3.0, .85), (-114, 424, 5.2, 1.05), (-106, 431, 3.4, 1),
    (-286, 486, 5.0, 1), (-278, 492, 4.1, .9), (-268, 489, 3.0, .95), (-238, 497, 4.4, 1.1), (-206, 490, 5.2, .9), (-198, 495, 4.4, .92), (-190, 501, 4.8, .9), (-181, 498, 2.8, 1), (-124, 500, 3.6, 1.1), (-90, 488, 5.4, .95), (-82, 494, 3.2, 1), (-60, 505, 4.6, 1.05), (-52, 501, 3.4, 1.1), (-292, 351, 3.4, .95)]


def lane(w, points, half, cut, fill, ragged=0, bow=1., ease=12):
    """Lead a way over the ground from its first point to its last, evenly or steeper towards the top, with sides that may be ragged.
    Returns how far every place is from its ends, from its middle and from its edge."""
    line = curve(points); s, u = beside(w, line, 40); at = lambda q: spline(w.isle.dug, q[:1], q[1:])[0]
    a, b = at(line[0]), at(line[-1]); t = np.arange(len(line)); y = a + (b - a) * (t / t[-1]) ** bow
    if ease: y = np.pad(y, ease, 'edge'); y = even(even(y, ease // 2), ease // 2)[ease:-ease]
    off = np.maximum(0, np.abs(u) - half + ragged); lie = np.interp(s, t, y); w.h = np.where(np.abs(u) < 40, shelf(w.h, lie, off, cut, fill), w.h); return np.minimum(s, t[-1] - s), u, off


def pit(isle, tracks):
    """Dug twice: once in the cells of the survey and once in half metres, where jumps, banks and heaps get
    their edges. Returns the ways through it and the finer window."""
    w = Window(isle, -640, 200, 40, 640); close = Window(isle, -312, 32, 272, 536, .5); line = curve(LOOP, True)
    for a in (w, close): dig(a, line, tracks)
    w.store()
    # The end of a lap lies forty metres before its start, so that both have a gate of their own.
    return [line[:-40:2], *(curve(c)[::2] for c in [*(c for c, _ in CLIMBS), HAUL]), line[-42:]], close


def dig(w, line, tracks):
    isle, x, z = w.isle, w.x, w.z; n60, n30, n12, n7, n90 = w.noise(60, 201, 2), w.noise(30, 202, 2), w.noise(12, 203, 2), w.noise(7, 205, 2), w.noise(90, 204, 2); before = w.h.copy()
    n3, n1 = (w.noise(3.2, 210, 2), w.noise(1.3, 211)) if w.cell < 2 else (0, 0)
    road = np.full_like(x, 60.)
    for t in tracks:
        if np.any((abs(t[:, 0] + 140) < 340) & (abs(t[:, 1] - 340) < 300)): road = np.minimum(road, np.abs(beside(w, t[:, :2], 60)[1]))
    out = away(w, FLOOR); d = out + 5 * n60 + 1.8 * n30; foot = np.maximum(0, d)
    # The floor: level towards the plain, a terrace in the north and a hole for the water.
    terrace = smooth(328, 316, z + 3 * n30) * smooth(-196, -184, x) * smooth(4, -16, x)
    hole = np.hypot(x - POOL[0], (z - POOL[1]) / 1.45) + 4.5 * n30 + 2.5 * n12
    floor = 31 + 1.3 * smooth(476, 420, z) + 3.6 * terrace + .28 * n30 + .10 * n12 - 2.5 * smooth(30, 8, hole) + smooth(31, 22, hole) * (.2 * w.noise(14, 208) + .16 * n7)
    # The walls. In the northeast a face of rock over its scree carries the road. Elsewhere gravel has slid to its own
    # angle, with rock showing in short bands and what is left of a bench, neither at one height all the way.
    slide = lambda a, run, r: np.where(r < run, a * r * r / (2 * run), a * (r - run / 2)); rock = smooth(-120, -60, x + 14 * n60)
    first = 31 + 9 * n90; bench = 11 * smooth(-.5, .6, w.noise(110, 206)); over = np.maximum(0, foot - first - bench); band = smooth(-.1, .7, w.noise(70, 207, 2)) * (8 + 3 * n30)
    gravel = slide(.65, 16, np.minimum(foot, first)) + .10 * np.clip(foot - first, 0, bench) + .65 * over + band * smooth(0, 7, over) + .6 * band * smooth(30, 38, over + 8 * n60)
    talus = 28 + 9 * n60; face = np.maximum(0, foot - talus); crag = slide(.65, 14, np.minimum(foot, talus)) + 1.9 * np.minimum(face, 20) + 1.05 * np.maximum(0, face - 20) + 1.6 * n12 * smooth(2, 9, face)
    gravel += 1.7 * np.maximum(0, foot - 44 - 16 * n60 - 6 * n30) * smooth(-250, -330, x)
    wall = mix(gravel, crag, rock) + (.5 * n12 + .4 * np.abs(n7)) * smooth(3, 14, foot); wall += 60 * smooth(46, 20, road)
    aim = floor + wall; w.h = np.where(w.h > aim, aim, mix(w.h, floor, smooth(0, -16, d) * smooth(540, 485, z + 9 * n60)))
    # Both windows take the lie of the loop and the roads from the floor as the wide one has it.
    if w.cell == 2: isle.dug = isle.high.copy(); isle.dug[w.fine] = w.h
    way = spline(isle.dug, *line.T)
    # Loose gravel stands as steep as it can. Its foot runs out a little.
    heap, pale = np.zeros_like(x), np.ones_like(x)
    for a, b, high, light in HEAPS:
        r = np.hypot(x - a, z - b) + .5 * n12 + .16 * n3; cone = high + .3 - .72 * np.hypot(r, .45); cone = np.where(cone < .5, .5 * np.exp(np.minimum(cone, .5) / .5 - 1), cone) * (r < 3 * high); pale = np.where(cone > heap, light, pale); heap = np.maximum(heap, cone)
    w.h += heap
    # The ways up and out.
    ways = [lane(w, line_, half, 1.05 + .3 * n30, .62, 1.6 * n12 + 1.2 * n30, 1.25, 28) for line_, half in CLIMBS]; ways.append(lane(w, HAUL, 4.5, .9, .62))
    # The loop. A wall stands on the outside of every bend: nearly level where the short way lies, then ever steeper.
    s, u = beside(w, line, 26); length = len(line)
    head = np.unwrap(np.arctan2(*np.gradient(line, axis=0).T[::-1])); bend = even(np.gradient(even(head, 4)), 5); lean = even(np.clip(bend / .03, -1, 1), 6)
    take = lambda a: np.interp(s, np.arange(length), a); tilt = take(lean); steep = np.abs(tilt); half = 4.7 + 1.5 * steep + .25 * n12 * (1 - steep); built = standing(s)
    bank = WALL * steep * np.clip((-u * np.sign(tilt) - .8) / 4.9, 0, 1) ** 1.8; edge = np.abs(u) - half; off = np.maximum(0, edge + .3 * n3 * smooth(0, 1.5, edge))
    ridge = .16 * np.exp(-((edge - .3) / .45) ** 2) * smooth(-.6, .8, n3 + .5 * n12) * (built < .05) * (bank < .3)
    w.h = np.where(off < 22, shelf(w.h, take(even(even(way, 9, True), 9, True)) + built + bank + ridge - .12, off, .5, .68), w.h).astype('f4')
    # What lies where. Gravel wherever something was dug: fine and even on the floor, coarser below the walls.
    # Towards the plain it breaks up into patches, with dusty grass between them.
    fray = 28 * n90 + 20 * n30; wide = smooth(52, -30, out + fray * smooth(430, 480, z)) * smooth(566, 452, z + fray); plain = smooth(.2, .8, wide + 2 * wide * (1 - wide) * (n12 + .8 * n7))
    dug = np.maximum(plain, smooth(.6, 3, before - w.h)); bare = dug * smooth(5, 13, road)
    w.paint(smooth(.02, .5, wide) * smooth(5, 13, road) * .7, [.405, .378, .30]); w.paint(bare * .96, [.44, .418, .378], GRAVEL, growth=0, moisture=.1, loose=.35)
    w.paint(bare * smooth(0, 1.6, n30 + .6 * n12) * .45, [.505, .475, .42]); w.paint(bare * smooth(.2, 1.6, n12 - .5 * n30) * .35, [.375, .358, .33]); w.paint(bare * smooth(.3, 1.6, n3 + .5 * n1) * .25, [.54, .51, .455])
    w.paint(bare * smooth(-6, 3, d) * smooth(26, 8, d) * .45, [.37, .36, .345])
    for k, way_ in enumerate(TRUCKS):
        t, v = beside(w, curve(way_), 6); v = v + .5 * n12; w.paint(bare * np.exp(-((np.abs(v) - 1.05) / .42) ** 2) * smooth(-.9, .5, n12 + .6 * n3 + .4 * np.sin(t / 23 + k)) * .55, [.30, .283, .255], moisture=.25); w.paint(bare * smooth(3.4, 1.5, np.abs(v)) * smooth(-1, .8, n30 + .5 * n3) * .3, [.36, .34, .305])
    green = bare * smooth(.35, 1, n30 + .7 * n60 + .35 * n12) * smooth(3, 9, d + 14 * smooth(470, 486, z)); w.paint(green * smooth(-.3, .5, n3 + .6 * n1) * .5, [.33, .33, .20], TURF); w.paint(green, growth=.85, moisture=.3)
    for e, u_, o in ways: w.paint(smooth(2.2, -.4, o - .6 * n12) * smooth(0, 18, e + 5 * n7) * .7 * (np.abs(u_) < 40), [.30, .27, .232], None, wear=.6, growth=0)
    tipped = smooth(.1, .7, heap); w.paint(tipped, [.47, .447, .405], GRAVEL, growth=0, wear=0); w.paint(tipped * smooth(1, 1.2, pale) * .7, [.58, .55, .49]); w.paint(tipped * smooth(1, .8, pale) * .7, [.34, .335, .325])
    # The sides of what was built are the same dirt with the stones left in it. Grass has come back on some.
    raised = even(standing(np.arange(length) * 1.) + WALL * np.abs(lean), 3); side = smooth(.35, 1.2, take(raised)) * smooth(-.2, .8, edge) * smooth(3.4 + .6 * n3, 1.6, edge - 1.45 * take(raised))
    w.paint(side * .9, [.30, .272, .235], GRAVEL, moisture=.15, loose=.4, wear=0); w.paint(side * smooth(.2, 1.1, n3 + n1) * .5, [.42, .39, .34])
    grown = side * smooth(.2, .8, n12 + .6 * n30); w.paint(grown * smooth(-.4, .4, n3 + .7 * n1) * .55, [.285, .285, .16], TURF); w.paint(grown, growth=1, moisture=.35)
    # Dark dirt that keeps its damp, thrown over the edge in crumbs. Wheels have polished the faces and the tops to a pale crust, in lines that run to the lip.
    dirt = smooth(.5, -.25, edge - .4 * n12 - .3 * n3); crumbs = smooth(.1, .5, 1.1 * n1 + .2 * n3 - .7 - .26 * np.maximum(0, edge)) * smooth(9, 4, edge); film = smooth(6, 0, off - 3 * n12) * .3 * bare * (1 - side)
    w.paint(np.maximum(np.maximum(dirt * .95, crumbs * .85), film), [.19, .16, .131], MUD, moisture=.42, loose=.8, growth=0); w.paint(smooth(3, .5, off - .5 * n12), wear=.42)
    if w.cell < 2:
        lines_ = noise(1.5, 212, 2, .6, u, s / 11); w.paint(dirt * smooth(.1, 1.3, lines_) * .5, [.235, .20, .165]); w.paint(dirt * smooth(-.2, -1.4, lines_) * .4, [.125, .105, .088])
        crust = smooth(.25, .9, built) * dirt * smooth(4.6, 3.2, np.abs(u) + .5 * n3); w.paint(crust * smooth(-1.6, .5, lines_ + .3 * n3), [.44, .36, .28])
    w.paint(smooth(.25, .9, built) * dirt, moisture=.05)
    puddled = w.noise(9, 209, 2)
    w.paint(smooth(26, 18, hole + 5 * n12 + 5 * puddled + 3 * n7 + 1.5 * n3 + n1) * (1 - dirt), [.14, .122, .103], MUD, moisture=.45, loose=.5, growth=.1); w.paint(smooth(21, 13, hole + 2 * n12) * smooth(-1, .3, -puddled) * .55, [.125, .106, .088], LITTER, moisture=1)
    if w.cell == 2: w.level = np.where((hole < 26) & (w.h < 31), 30.45, w.level)


# ---- the swamp at the mouth of the river
STILL = 1.15
# The land side of it, along the foot of the hills. The first way closes it towards the sea.
SHORE = [(-190, -1024), (-240, -1016), (-320, -1008), (-355, -1026), (-400, -1040), (-440, -1056), (-480, -1060), (-510, -1086), (-555, -1112), (-600, -1138), (-628, -1168)]
WAYS = [[(-172, -1066), (-205, -1078), (-238, -1094), (-280, -1086), (-322, -1108), (-368, -1112), (-402, -1140), (-446, -1146), (-476, -1176), (-528, -1180), (-566, -1202), (-636, -1200)],
    [(-196, -1034), (-228, -1048), (-262, -1040), (-300, -1052), (-334, -1046), (-362, -1072), (-398, -1070), (-428, -1096), (-470, -1096), (-496, -1126), (-538, -1132), (-566, -1160), (-618, -1166)],
    [(-322, -996), (-326, -1022), (-310, -1050), (-318, -1078), (-300, -1096)], [(-476, -1052), (-462, -1084), (-478, -1112), (-464, -1140), (-474, -1172)]]


def swamp(isle, tracks):
    w = Window(isle, -760, 40, -1360, -900); x, z = w.x, w.z; n70, n40, n16, n7 = w.noise(70, 301, 2), w.noise(40, 302, 2), w.noise(16, 303, 2), w.noise(7, 304, 2)
    lines = [curve(q) for q in WAYS]; near = [beside(w, line, 60) for line in lines]
    out = away(w, SHORE + WAYS[0][::-1]); d = out + 6 * n40 + 3 * n16
    # Pools from ankle to axle deep, flats that just rise out of them, and tussocks.
    tussock = smooth(.35, .8, w.noise(5, 305) + .25 * n16); bed = STILL + np.clip(-.17 + .40 * n40 + .20 * n16 + .07 * n7, -.58, .16) + .32 * tussock * smooth(-.45, -.1, n40)
    w.h = mix(w.h, bed, smooth(2, -16, d))
    # The ways: firm backs of soil that wind, swell and sink. The inner ones dip under the water here and there.
    back = np.full_like(x, -9.); rut = np.zeros_like(x)
    for k, (s, u) in enumerate(near):
        dip = .18 if k else 0; high = .62 + .26 * np.sin(s / 17 + 2 * k) + .16 * np.sin(s / 7.3 + k) - 1.1 * dip * smooth(.55, .95, np.sin(s / 31 + 1.3 * k)) * 5
        back = np.maximum(back, np.where(np.abs(u) < 60, STILL + np.maximum(high, -.16) + .13 * n7 + .05 * w.noise(4.4, 306) - np.where((u > 0) & (k == 0), .08, .20) * np.maximum(0, np.abs(u) - 2.8 - 1.1 * n16 - .7 * n40), -9)); rut = np.maximum(rut, smooth(2.6, 1.2, np.abs(u) + .5 * n16))
    inland = smooth(3.6, 2.4, w.h); over = back > w.h; w.h = np.where(over, mix(w.h, back, inland), w.h).astype('f4')
    w.h -= .07 * rut * smooth(-.2, .6, n7)
    river = smooth(-150, -172, x); wet = smooth(30, -10, d) * river; tide = smooth(75, 20, near[0][1].clip(-1e3, 1e3).__abs__() + 25 * n40) * (out > 0) * smooth(3, 1.6, w.h) * river
    reach = np.maximum(wet * smooth(2.8, 1.9, w.h), .85 * tide)
    w.paint(reach, np.array([.25, .187, .132]), MUD, moisture=1, loose=.9, growth=0)
    w.paint(smooth(4, -10, d) * smooth(STILL + .1, STILL - .12, w.h) * .62, [.20, .148, .10], LITTER)
    ridge = smooth(STILL + .08, STILL + .30, w.h) * smooth(40, 0, d) * river * smooth(3.4, 2.4, w.h)
    grass = np.maximum(ridge * (1 - .9 * rut) * smooth(-1.3, -.2, n16 + .5 * n7), tussock * smooth(6, -4, d) * smooth(STILL - .05, STILL + .12, w.h) * (1 - rut))
    w.paint(grass * .94, [.31, .345, .135], TURF, growth=.75, moisture=.3)
    w.paint(rut * smooth(40, 10, d) * river, [.225, .17, .122], MUD, moisture=.6, loose=.35, growth=0, wear=.55); w.paint(rut * smooth(40, 10, d) * river * .5, None, GRAVEL)
    w.level = np.where((out < -1) & (w.h < STILL + .02), STILL, w.level); w.store()
    return [line[::2] for line in lines]


# ---- jumps on the tracks
def knoll(at, up, high, top, down):
    """A take-off that steepens to its lip, a top, and a slope to land on: metres along, then heights."""
    t = np.arange(0, up); return at + np.r_[t, up, up + top + np.array([0, 1.5, down - 4, down + 4])], np.r_[high * (t / up) ** 1.6, high, high * np.array([1, .95, .14, 0])]


# Where the lip lies, whether one jumps along the track or against it, the shape, and the side of the way round.
# Where tracks are open and fast the take-off is longer and flatter, and so is the landing.
LEAPS = [
    (2100, -624, -1, knoll(-17, 17, 2.4, 12, 36), 1), (1920, -1254, -1, knoll(-14, 14, 2.2, 10, 30), -1), (2266, -1245, -1, knoll(-17, 17, 2.4, 12, 34), 1), (1127, 1791, 1, knoll(-18, 18, 2.4, 12, 38), -1),
    (973, 1541, 1, knoll(-15, 15, 1.9, 9, 36), -1), (1496, 2024, 1, knoll(-15, 15, 2.2, 10, 34), -1), (612, -1620, -1, knoll(-18, 18, 2.5, 13, 38), 1), (1132, -1842, -1, knoll(-16, 16, 2.3, 10, 38), 1),
    (236, -608, -1, knoll(-13, 13, 2.1, 9, 30), -1), (182, -213, 1, knoll(-12, 12, 2.0, 10, 24), 1), (-19, 1065, -1, knoll(-13, 13, 2.0, 8, 30), -1), (-179, -906, 1, knoll(-12, 12, 1.7, 7, 30), -1),
    (-1414, -541, -1, knoll(-12, 12, 1.9, 9, 27), -1), (-911, 1058, -1, knoll(-11, 11, 1.6, 4, 24), -1), (-793, 2158, -1, knoll(-13, 13, 2.1, 8, 30), 1), (-2023, 1618, -1, knoll(-13, 13, 1.9, 7, 32), 1),
    (2810, -340, -1, knoll(-16, 16, 2.3, 11, 34), 1), (2455, 1569, -1, knoll(-17, 17, 2.4, 12, 36), -1)]


def leaps(isle, tracks, drift):
    """A track that runs over the shoulder of a knoll. Wheels have worn a lip into its near side, the far side
    falls as a machine does, and those who would rather stay down have worn a way round its foot."""
    for n, (east, south, way, shape, by) in enumerate(LEAPS):
        lip = np.array([east, south]); line = min((t[:, :2] for t in tracks), key=lambda t: np.hypot(*(t - lip).T).min())[::way]; k = np.hypot(*(line - lip).T).argmin(); line = line[max(0, k - 55):k + 56]; k = np.hypot(*(line - lip).T).argmin()
        w = Window(isle, east - 136, east + 136, south - 136, south + 136); step = np.hypot(*np.diff(line, axis=0).T).mean(); s, u = beside(w, line, 44); s = (s - k) * step; u = u * -by
        big, mid, small = w.noise(38, 601 + 4 * n, 2), w.noise(17, 602 + 4 * n, 2), w.noise(6, 603 + 4 * n, 2); sand = smooth(.3, .6, w.wide_of(isle.share[SAND])); rock = smooth(.3, .6, w.wide_of(isle.share[LAVA] + isle.share[STONE]))
        # The far side of the track is the higher one, as on a knoll; towards the way round it runs out.
        lie = np.interp(s + .22 * u * smooth(3, 9, np.abs(u)) + 2.2 * mid * smooth(3, 8, np.abs(u)), *shape, left=0, right=0)
        crown = 1 + .085 * np.clip(u - 4, 0, 8) + .3 * big * smooth(5, 11, u); edge = smooth(-9.5, -4, u + 1.3 * mid) * smooth(28, 12, u + 5 * big + 2 * mid); body = lie * crown * edge
        body += (.35 * mid + (.16 + .3 * rock) * small) * (1 - sand) * smooth(0, 1.2, body) * smooth(4, 7, np.abs(u)); w.h += body
        # The way round, level across.
        bend = -13.5 * smooth(-58, -20, s) * smooth(64, 30, s) + 1.2 * big
        off = np.abs(u - bend); on = (off < 1.6) & (np.abs(s) < 74); t = np.round(s[on]).astype(int) + 75; level = np.bincount(t, w.h[on], 151) / np.maximum(1, np.bincount(t, minlength=151)); seen = np.bincount(t, minlength=151) > 0
        level = even(even(np.interp(np.arange(151), np.flatnonzero(seen), level[seen]), 5), 5); there = smooth(-60, -44, s) * smooth(66, 50, s) * (np.abs(u) < 40)
        w.h = mix(w.h, shelf(w.h, np.interp(s + 75, np.arange(151), level), np.maximum(0, off - 2.8), .45, .45), there * smooth(-3.5, -7, u))
        worn = np.maximum(smooth(4.6, 2.2, off + .9 * small) * there * .75, smooth(5, 2.6, np.abs(u) + .9 * mid) * smooth(-24, -10, s) * smooth(50, 34, s)) * (1 - .9 * w.wide_of(drift))
        clear = smooth(9, 5, np.minimum(np.abs(u), off)) * smooth(-60, -44, s) * smooth(66, 50, s)
        # The earth that shows where nothing grows any more, from the run-up to the lip.
        foot = shape[0][0]; soil = np.maximum(0, 1 - sand - rock); cinder = np.sum(isle.share[LAVA][w.wide]) > np.sum(isle.share[STONE][w.wide])
        bare = np.maximum(smooth(4.6, 2.4, np.abs(u) + 1.1 * mid + .7 * small) * smooth(foot - 34, foot - 10, s + 6 * mid) * smooth(4, 0, s + mid), 1.1 * worn * smooth(-.9, .1, small + mid))
        w.paint(bare * soil * .8, [.36, .275, .19], GRAVEL); w.paint(bare * rock * .85, [.40, .325, .27] if cinder else [.70, .45, .32], GRAVEL if cinder else None); w.paint(bare * sand * .7, [.70, .55, .37])
        # Tires have rubbed the face down to what is pale below, right up to the lip. That shows from a hundred metres off.
        # Damp sand is what they lay bare on a beach, and there it is the darker.
        wide = 2.9 + 3.3 * smooth(foot - 12, foot + 6, s); face = smooth(foot - 16, foot - 1, s + 3 * mid + 2 * small) * smooth(5, 2.6, s + .6 * mid) * smooth(1, -1.3, np.abs(u) - wide + .9 * mid + small) * (.64 + .36 * smooth(-.9, .4, small + .5 * mid))
        # A dune is sand all the way down, only damp under its skin.
        below = np.argmax([np.sum(face * kind) for kind in (soil, rock, sand)]); dune = np.sum(face * w.wide_of(drift)) > .5 * np.sum(face)
        # Wheels keep the bushes off it, which would take root where the sand is firm.
        if dune: w.paint(face, [.58, .44, .29]); w.paint(smooth(6, 3, np.abs(u)) * smooth(0, .5, lie), wear=.5)
        else: w.paint(face, [[.80, .66, .475], [.68, .59, .51] if cinder else [1, .82, .665], [.54, .39, .255]][below], None if below == 1 and not cinder else GRAVEL)
        w.paint(worn, wear=1); w.paint(clear, growth=0); w.paint(sand * smooth(6, 3, np.abs(u)) * smooth(0, .5, lie), loose=.12); w.store()


# ---- the long way down from the rim of the volcano
# A point may carry a height of its own. Without one the way follows the ground.
FLOW = [(-1344, 688), (-1420, 702), (-1495, 725), (-1580, 745), (-1660, 764), (-1728, 786), (-1768, 815), (-1752, 846), (-1706, 862), (-1664, 880), (-1662, 912), (-1706, 930), (-1760, 940), (-1794, 978), (-1802, 1030), (-1822, 1085), (-1848, 1140), (-1856, 1200),
    (-1874, 1262), (-1880, 1330), (-1872, 1400), (-1880, 1450), (-1860, 1510), (-1826, 1560), (-1796, 1606), (-1762, 1656), (-1757, 1706), (-1792, 1750), (-1832, 1784), (-1822, 1828), (-1770, 1856), (-1726, 1894), (-1690, 1940)]
FAST = [(-1344, 688), (-1318, 726), (-1268, 806), (-1218, 886), (-1172, 962), (-1132, 1024), (-1098, 1078), (-1082, 1150), (-1088, 1230), (-1104, 1306), (-1140, 1366), (-1196, 1410), (-1268, 1440, 80), (-1340, 1455, 78), (-1412, 1465, 76), (-1470, 1484, 74),
    (-1512, 1530, 73), (-1535, 1590, 71), (-1562, 1645, 65), (-1590, 1695, 54), (-1612, 1745), (-1640, 1808), (-1662, 1858), (-1650, 1908, 5), (-1590, 1928), (-1500, 1900)]
ROUGH = [(-1344, 688), (-1366, 730), (-1352, 786), (-1338, 836), (-1330, 884), (-1316, 912), (-1302, 940), (-1296, 978), (-1262, 1004), (-1214, 1016), (-1190, 1046), (-1194, 1086), (-1214, 1122), (-1206, 1172)]
STEPS = [(-1520, 1548, 73), (-1520, 1600, 71), (-1514, 1645, 69), (-1503, 1682, 63), (-1488, 1722), (-1466, 1768), (-1428, 1806), (-1380, 1836)]
ACROSS = [(-1664, 900), (-1630, 922), (-1580, 946), (-1510, 962), (-1430, 968), (-1360, 974), (-1300, 980), (-1236, 1004), (-1170, 1010), (-1120, 1040)]
SADDLE = [(-1796, 1606), (-1740, 1592), (-1690, 1584), (-1640, 1592), (-1590, 1602, 82), (-1546, 1614, 70)]
ASCENT = [(-727, 875), (-766, 854), (-800, 822), (-822, 790), (-840, 762), (-860, 730), (-888, 712), (-930, 716), (-966, 706), (-988, 686), (-1020, 672), (-1070, 680), (-1150, 706), (-1220, 722), (-1284, 712), (-1344, 688)]


def lead(w, points, half, stiff, cut, fill, wall=0., down=True, built=None, open_=1.):
    """A long way over the ground, that rolls with it as far as stiff allows, and only down if it should. On the outside
    of its bends stands a bank, but not where open_ is zero. Returns metres along, across and from the edge, and what was built on it."""
    line = curve([p[:2] for p in points]); s, u = beside(w, line, 60); t = np.arange(len(line)); side = np.gradient(line, axis=0)[:, ::-1] * (-1, 1); at = lambda k: spline(w.isle.high, *(line + k * side).T)
    round_ = lambda a: even(np.r_[2 * a[0] - a[stiff:0:-1], a, 2 * a[-1] - a[-2:-stiff - 2:-1]], stiff)[stiff:-stiff]
    y = round_((at(-half / 2) + at(0) + at(half / 2)) / 3); own = [(np.hypot(*(line - p[:2]).T).argmin(), p[2] if len(p) > 2 else None) for p in points]; y += round_(np.interp(t, [k for k, _ in own], [0 if v is None else v - y[k] for k, v in own]))
    if down: y = round_(.5 * (np.minimum.accumulate(y) + np.maximum.accumulate(y[::-1])[::-1]))
    head = np.unwrap(np.arctan2(*np.gradient(line, axis=0).T[::-1])); lean = even(np.clip(even(np.gradient(even(head, 5)), 6) / .03, -1, 1), 8)
    take = lambda a: np.interp(s, t, a); tilt = take(lean); steep = np.abs(tilt) * (wall > 0); y = y + (0 if built is None else built(t))
    bank = open_ * wall * steep * np.clip((-u * np.sign(tilt) - .25 * half) / half, 0, 1) ** 1.8; edge = np.abs(u) - half - 1.5 * steep; off = np.maximum(0, edge); near = np.abs(u) < 59
    w.h = np.where(near, shelf(w.h, take(y) + bank, off, cut, fill), w.h).astype('f4'); return s, np.where(near, u, 1e3), np.where(near, edge, 1e3), line


def rollers(first, count, pitch, high):
    return lambda s: high * np.sin(np.pi * np.clip((s - first) / pitch, 0, count)) ** 2


def descent(isle, tracks):
    """Three lines from the rim to the sea that split and join: a round one over the western ridge, a fast one
    through the hollow in the east and out by the ravine, and a rough one down a gully and the black dunes."""
    w = Window(isle, -2040, -680, 600, 2000); x, z = w.x, w.z; n120, n50, n20, n8 = w.noise(120, 701, 2), w.noise(50, 702, 2), w.noise(20, 703, 2), w.noise(8, 704, 2)
    kinds = [w.wide_of(isle.share[k]) for k in range(8)]; dune = smooth(.25, .6, kinds[SAND])
    # Room to stop and look down, where all lines begin.
    look = np.hypot(x + 1344, z - 681) + 5 * n20; w.h = mix(w.h, 288.6 - .10 * (z - 681) + .2 * n8, smooth(27, 16, look)); w.isle.high[w.fine] = w.h
    waves = [rollers(150, 6, 15, .55), rollers(700, 5, 14, .5), rollers(1010, 7, 16, .6)]; lips = [knoll(120, 16, 1.5, 5, 40), knoll(300, 16, 1.7, 6, 40), knoll(560, 18, 2, 8, 34), knoll(960, 16, 1.6, 6, 30)]
    hop = lambda s: np.max([np.interp(s, *q, left=0, right=0) for q in lips], 0); step = lambda s: .42 * (np.clip(2.2 * ((s / 13) % 1), 0, 1) - (s / 13) % 1)
    ways = [lead(w, ROUGH, 2.2, 7, 1.1, .8, built=step), lead(w, ACROSS, 3, 16, .8, .6), lead(w, SADDLE, 3, 16, .7, .6), lead(w, STEPS, 2.6, 8, .9, .7, built=step), lead(w, ASCENT, 3.2, 20, .8, .6, down=False)]
    # Where one way leaves another there is no bank to climb over.
    gap = smooth(4, 10, np.minimum.reduce([np.abs(way[1]) for way in ways]))
    ways += [lead(w, FAST, 5.5, 22, .8, .6, 1.2, built=hop, open_=gap), lead(w, FLOW, 4.5, 18, .75, .6, 1.7, built=lambda s: sum(q(s) for q in waves), open_=gap)]
    gy, gx = np.gradient(w.h, 2.); slope = np.hypot(gx, gy)
    # Black and grey gravel on everything that is not too steep for it, rock on the ribs.
    crest = np.interp(x, [-2040, -1900, -1700, -1500, -1400, -1250, -1100, -900, -680], [760, 716, 712, 716, 690, 680, 660, 640, 760]); region = smooth(-8, 30, z - crest + 10 * n20) * smooth(-930, -1020, x + 60 * n120 + 25 * n50 - .25 * (z - 700)) * smooth(1900, 1790, z + 50 * n120 + 20 * n20) * (1 - dune) * smooth(6, 14, w.h)
    gravel = region * smooth(.62, .42, slope + .10 * n20 + .07 * n8) * smooth(-1.4, -.2, n50 + .5 * n20)
    w.paint(region * .8, [.150, .142, .138]); w.paint(gravel, [.185, .175, .168], GRAVEL, growth=0, loose=.4, moisture=.05); w.paint(gravel * smooth(.1, 1.4, n50 + .6 * n20) * .6, [.255, .243, .232]); w.paint(gravel * smooth(.3, 1.5, n20 - .6 * n50) * .5, [.115, .108, .106]); w.paint(region, growth=0)
    for k, (s, u, edge, line) in enumerate(ways):
        braid = 7.5 * noise(60, 711 + k, 1, .5, s, np.full_like(s, 9)); wide = [1.2, 2, 2, 1.4, 2.2, 4.2, 3.6][k]; there = smooth(0, 10, s) * smooth(0, 10, len(line) - 1 - s)
        worn = smooth(1.6, -1.2, np.abs(u) - wide + .8 * n8 + .5 * n20); beside_ = smooth(1.3, -.8, np.abs(u - braid) - 1.1 + .7 * n8) * smooth(-.6, .5, n50 + .4 * n20)
        # The rough one starts in the shade of the rim. Wheels have rubbed it paler there, between darker edges, or one would not see where it goes.
        shaded = (k == 0) * smooth(330, 230, s); worn = np.maximum(worn, shaded * there * smooth(1.2, -.8, np.abs(u) - 2.4 + .7 * n8)); w.paint(shaded * there * smooth(9, 4, np.abs(u) + 1.5 * n8) * .6, [.105, .098, .095])
        w.paint(np.maximum(worn, .6 * beside_) * (1 - .6 * dune) * .85, [.455, .418, .375], GRAVEL, loose=.15); w.paint(shaded * worn, [.66, .62, .55]); w.paint(smooth(4, -1, np.abs(u) - wide - 1.5 + n8), growth=0, wear=.9)
    w.store(); return [line[::2] for *_, line in ways]


# ---- the geyser field
# Pools with a rim of their own making: where, how wide and how deep. Then the vents, as in Geyser.cs.
POOLS = [(-1032, 1121, 8, .42), (-1062, 1122, 4.5, .35), (-1028, 1074, 6.5, .5), (-1075, 1075, 4.5, .4), (-1005, 1127, 6, .38), (-1028, 976, 8, .45), (-1064, 965, 6, .4), (-1128, 973, 6, .4), (-1032, 1008, 5.5, .35)]
VENTS = [(-1052, 1095, 25), (-1046, 1117, 2.6), (-1016, 1084, 3.4), (-1046, 974, 2.2), (-1117, 984, 1.8)]


def geysers(isle):
    """Hot water comes up through black ground. What it carries settles where it cools: white and ochre crusts
    that build a rim round every pool and a low cone round the great vent. Machines ride over all of it."""
    w = Window(isle, -1240, -920, 880, 1200); x, z = w.x, w.z; n40, n14, n6 = w.noise(40, 751, 2), w.noise(14, 752, 2), w.noise(6, 753, 2); road = w.wide_of(isle.wear)
    field = np.minimum.reduce([np.hypot(x - a, z - b) - 2.2 * r for a, b, r, _ in POOLS] + [np.hypot(x - a, z - b) - 12 for a, b, _ in VENTS]) + 9 * n40 + 4 * n14
    wet = smooth(26, 2, field); south_, east_ = np.gradient(blur(w.h, 9), 2.); crust, pale, basin = np.zeros_like(x), np.zeros_like(x), np.zeros_like(x)
    for a, b, r, deep in POOLS:
        far = np.hypot(x - a, z - b); off = np.hypot((x - a) * (1 + .12 * np.sin(a)), (z - b) * (1 - .12 * np.sin(a))) + 1.4 * n14 + .5 * n6; near = far < 40
        lip = np.percentile(w.h[far < r + 3], 50); rim = lip + .16 - .4 * np.maximum(0, off - r - 5.5) + .05 * n6; hole = lip - deep * smooth(r + .8, r - 3, off)
        built = np.where(off < r + 1.4, mix(hole, rim, smooth(r - .6, r + 1, off)), np.maximum(rim, np.minimum(w.h, lip + .16 + .4 * np.maximum(0, off - r - 2.5)))); w.h = np.where(near, built, w.h)
        # What runs over leaves a tongue of crust down the slope.
        at = far.argmin(); fall = np.array([-east_.flat[at], -south_.flat[at]]); fall /= np.hypot(*fall) + 1e-6; along = (x - a) * fall[0] + (z - b) * fall[1]; run = np.hypot(np.maximum(0, np.abs(along - 1.5 * r) - 1.5 * r), (x - a) * fall[1] - (z - b) * fall[0] + 3 * n14)
        crust = np.maximum(crust, np.maximum(near * smooth(r + 10, r + 6, off + 2.2 * n6 + 2.6 * n14), (far < 60) * smooth(.75 * r + 3, .75 * r - 1, run + 1.6 * n6 + .12 * np.maximum(0, along))))
        pale = np.maximum(pale, near * smooth(2.8, .6, np.abs(off - r - 2) + .6 * n6)); basin = np.maximum(basin, near * smooth(r + 1.6, r - .8, off)); w.level = np.where(near & (off < r + .6), lip, w.level)
    # The cone of the great vent is low enough to ride over and has a shallow bowl on top.
    east, south, high = VENTS[0]; far = np.hypot(x - east, z - south); ring = far + 1.6 * n14 * smooth(3, 8, far) + .4 * n6; base = w.h.flat[far.argmin()]
    w.h = base + (w.h - base) * (1 - .55 * smooth(20, 6, ring)) + 1.25 * smooth(13, 3, ring) - .7 * smooth(3.2, 1, far)
    crust = np.maximum(crust, smooth(14, 8, ring)); pale = np.maximum(pale, smooth(7, 3, ring)); w.level = np.where(far < 2.4, base + .72, w.level)
    crust *= 1 - .7 * road; dark = wet * (1 - crust) * (1 - .8 * road)
    w.paint(dark, [.088, .082, .08], GRAVEL, moisture=.85, loose=.3, growth=0); w.paint(dark * smooth(.2, 1.3, n14) * .5, [.20, .15, .10])
    w.paint(crust, [.66, .47, .25], SALT, moisture=.9, loose=.05, growth=0); w.paint(crust * smooth(-.1, 1, n6 + .5 * n14) * .6, [.80, .66, .45]); w.paint(crust * smooth(.3, 1.4, n14 - .4 * n6) * .5, [.50, .29, .13]); w.paint(pale * .9, [.90, .86, .78], SALT)
    w.paint(basin, [.13, .40, .41], SALT, moisture=1); w.store()


# ---- the ridge in the northwest
RIDGE = [(-1300, -1046), (-1306, -1108), (-1290, -1166), (-1250, -1226), (-1214, -1284), (-1184, -1308), (-1140, -1329), (-1104, -1352), (-1086, -1378), (-1080, -1420), (-1072, -1464), (-1067, -1496), (-1054, -1530), (-1048, -1566), (-1044, -1612), (-1030, -1648), (-1000, -1664), (-962, -1668), (-926, -1698)]
# Along the shore, then straight up the steep east face, and over a shoulder to the crest.
CLIMB = [(-926, -1698), (-898, -1640), (-872, -1580), (-838, -1532), (-846, -1500), (-878, -1480), (-922, -1452), (-966, -1424), (-1010, -1396), (-1044, -1390), (-1072, -1400)]


def ridge(isle):
    """A narrow trail that keeps to the crest from the plateau to the sea, and a hill climb beside it."""
    w = Window(isle, -1400, -840, -1800, -960); x, z = w.x, w.z; n40, n14, n6 = w.noise(40, 771, 2), w.noise(14, 772, 2), w.noise(6, 773, 2)
    # Where rock lies across the crest the trail falls off it, a knee high to a hip high.
    drops = [(350, .7), (430, .6), (520, .9), (585, .7)]; falls = lambda s: sum(high * (smooth(at - 22, at, s) - smooth(at, at + 1.6, s)) for at, high in drops)
    a, v, _, climb = lead(w, CLIMB, 4.5, 8, .8, .7, down=False)
    # A clear top: the face ends in an edge, and behind it there is room to stand and turn.
    head = np.hypot(x + 1019, z + 1391) + 3 * n14; w.h = mix(w.h, w.h.flat[np.hypot(x + 1012, z + 1395).argmin()] + .6 + .15 * n6, smooth(14, 8, head))
    s, u, edge, line = lead(w, RIDGE, 2.1, 9, .7, .75, down=False, built=falls)
    rock = smooth(.3, .6, w.wide_of(isle.share[LAVA] + isle.share[STONE])); there = smooth(0, 8, s) * (np.abs(u) < 50)
    face = smooth(200, 225, a) * smooth(425, 405, a) * (np.abs(v) < 48)
    path = smooth(1.5, -.8, np.abs(u) - 1.9 + .5 * n6 + .4 * n14) * there; scar = np.maximum(smooth(1.5, -2.5, np.abs(v) - 4.4 + 1.6 * n14 + n6) * face, smooth(12, 6, head + 2 * n6)); path = np.maximum(path, smooth(1.9, -.4, np.abs(v) - 1.4 + .5 * n6 + .3 * n14) * (np.abs(v) < 48))
    for mask in (path, scar): w.paint(mask * (1 - rock) * .9, [.52, .405, .28], GRAVEL, loose=.12, moisture=.1); w.paint(mask * rock * .7, [.43, .37, .31])
    # Wheels that spun and slid have cut darker furrows into the face.
    w.paint(scar * smooth(.2, 1.1, noise(3.4, 774, 2, .5, v, a / 14)) * .45, [.31, .235, .16], loose=.35)
    w.paint(smooth(5, 2.5, np.abs(u)) * there, growth=0, wear=.85); w.paint(np.maximum(smooth(5, 2.5, np.abs(v)) * (1 - face), smooth(17, 13, head)), growth=0, wear=.8)
    # Nothing packs a face this steep: it lies as loose as it was dug up.
    w.paint(smooth(10, 6, np.abs(v)) * face, None, GRAVEL, growth=0, wear=.06, loose=1.4, moisture=.05); w.store(); return [line[::2], climb[::2]]


# ---- the stone quarry
# Cut along straight lines: a point at the foot of each wall, which way it faces out of the hole and how much wider its
# benches are than usual. The walls stand in a half circle, open to the plain in the east.
WALLS = [((-489, 745), (-.447, .894), 1.02), ((-528, 716), (-.8, .6), .95), ((-537, 690), (-1, -.02), 1), ((-513, 620), (-.79, -.61), .96), ((-470, 583), (-.34, -.94), 1.05)]
DEEP, FACES, BENCHES = 33.4, (8.4, 9.4, 8, 9, 7.6, 8.2), (12, 10.6, 12.4, 10.4, 11.6)
# The road leaves the track, goes around the shoulder of the hill and enters at the southern rim.
YARD = (-520, 785)
APPROACH, RIMSIDE = [(-400, 1022), (-398, 984), (-402, 944), (-424, 900), (-458, 858), (-492, 826), (-515, 801)], 74
# Straight down over every bench, for those who dare.
PLUNGE = [(-655, 806), (-648, 780), (-640, 750), (-630, 718), (-618, 688), (-600, 664), (-572, 655), (-537, 652), (-500, 655), (-462, 660)]
# Rubble tipped against a face, to ride up and down: which wall, the bench on top, metres along the wall and which way it falls.
RUBBLE = [(3, 1, 26, 1), (1, 2, 4, 1), (0, 3, 30, -1), (2, 5, -8, 1), (3, 4, 22, 1), (3, 5, -16, 1)]
# Slopes to land on: the edge above, the way there, how far off the top is, how high, and on which bench.
LANDINGS = [((-513, 620), (.79, .61), 7, 5.6, 0), ((-529.5, 734.5), (.8, -.6), 2.4, 3.4, 1)]
# Three cut blocks that make a flight of steps: where, how they turn, how wide, long and high they are. Match STEPS in tools/landmarks/quarry.py.
BLOCKS = [(-484, 617.6, .12, 3.6, 3, .42), (-483.6, 620.7, .05, 3.4, 3.1, .84), (-483.9, 624, .16, 3.6, 3.3, 1.26)]
# The hole at the bottom lies along the first wall: how far it reaches out from there, and where along the wall the way into the water begins.
HOLE, FLOODED = (42, -26), 30.4


def soft(v): return .5 * (v + np.sqrt(v * v + 3))


def luck(n, salt): return np.modf(np.abs(np.sin(n * 127.1 + salt * 311.7)) * 4375.8547)[0]


def flight(w, wall, n):
    """How far a place lies out of the hole and along one wall, and where each face stands there. Its line jumps to and
    fro where a row of blocks ended."""
    (px, pz), way, wide = wall; ox, oz = np.array(way) / np.hypot(*way); out, along = (w.x - px) * ox + (w.z - pz) * oz, (w.z - pz) * ox - (w.x - px) * oz; edges = []
    for k, at in enumerate(np.r_[0, np.cumsum(BENCHES)] * wide):
        salt = 17 * n + k; edges.append(at + 2.4 * luck(np.floor(along / (9 + 6 * luck(salt, 1)) + .4 * np.sin(along / 19 + salt)), salt) - 1.2 + np.sin(along / 31 + 2 * salt))
    return out, along, np.array(edges)


def haul(isle, fall=.15):
    """The way of the haul road and its heights: evenly down to the rim, then from wall to wall, always on the bench that has its height."""
    sill = DEEP + np.r_[0, np.cumsum(FACES)]; middle = np.r_[-7, np.cumsum(BENCHES) - np.array(BENCHES) / 2, sum(BENCHES) + 8]
    line = curve(APPROACH); n, y, p, path = 0, RIMSIDE, line[-1], []; short = lambda n: np.interp(y, sill, middle * WALLS[n][2]) - (p - WALLS[n][0]) @ WALLS[n][1] / np.hypot(*WALLS[n][1])
    while y > DEEP:
        if n + 1 < len(WALLS) and short(n + 1) < 0: n += 1
        out = np.array(WALLS[n][1]) / np.hypot(*WALLS[n][1]); p = p + min(1, .05 + len(path) / 40) * short(n) * out + (-out[1], out[0]); y -= fall; path.append((*p, y))
    path = np.vstack([np.column_stack([line, np.linspace(spline(isle.high, *line[:1].T)[0], RIMSIDE, len(line))]), path]); ends = np.vstack([2 * path[0] - path[9:0:-1], path, 2 * path[-1] - path[-2:-11:-1]])
    return np.stack([even(ends[:, k], 9)[9:-9] for k in range(3)], 1)


def quarry(isle):
    """Stone was cut here, not dug: faces eight metres high with broad benches between them, a haul road that winds down
    along the walls and a flooded hole at the bottom. Cut twice, as the gravel pit."""
    w = Window(isle, -720, -368, 520, 1040); close = Window(isle, -640, -424, 528, 808, .5, rock=True); road, down = haul(isle), curve(PLUNGE)
    drop = hew(w, road, down); hew(close, road, down, drop); w.store(); return [road[::2, :2], down[::2]], close


def hew(w, road, down, drop=None):
    x, z, before = w.x, w.z, w.h.copy(); n60, n24, n9 = w.noise(60, 801, 2), w.noise(24, 802, 2), w.noise(9, 803, 2); n3, n1 = (w.noise(3, 804, 2), w.noise(1.2, 805)) if w.cell < 2 else (0, 0)
    sill = DEEP + np.r_[0, np.cumsum(FACES)]; walls = [flight(w, wall, n) for n, wall in enumerate(WALLS)]; cut = np.full_like(x, DEEP)
    for n, (out, along, edges) in enumerate(walls):
        stairs = np.full_like(x, DEEP); rise = lambda at: np.clip((out - at) / 1.1 + .5, 0, 1)
        for k, high in enumerate(FACES):
            # Here and there a block is left standing at the foot, or one has gone from the edge.
            block, salt = np.floor(along / 2.6 + n), 9 * k + n; kind, part = luck(block, salt + 3), high * (.2 + .4 * luck(block, salt + 5)); shift = np.where(kind < .14, -1, np.where(kind > .88, 1, 0)) * (.8 + 1.2 * luck(block, salt + 7))
            stairs += (high - part) * rise(edges[k]) + part * rise(edges[k] + shift)
        # Above the last bench lies soil and broken rock.
        cut = np.maximum(cut, stairs + 1.05 * np.maximum(0, out - sum(BENCHES) * WALLS[n][2] - 4 + n24 + .6 * n9))
    row = np.clip(np.searchsorted(sill, cut + 1.5) - 1, 0, len(FACES)); foot = np.full_like(x, 99)
    for out, _, edges in walls: foot = np.minimum(foot, np.take_along_axis(edges, np.minimum(row, len(FACES) - 1)[None], 0)[0] - out)
    # Dust and splinters lie against the foot of every face, here more and there less.
    dust = np.clip(1.1 + 1.1 * n24 + .5 * n9 - .62 * np.maximum(0, foot), 0, 2.2) * (foot > -.6) * (row < len(FACES)); deep = before - cut - .12 * n9 - .05 * n3 - dust; w.h = before - np.maximum(0, deep) * smooth(.2, 1.4, deep)
    # The hole: into the water by a slope along the wall, flat enough to climb out from the bottom in first gear, over a ledge below the water from the floor, and straight down from the walls.
    reach, start = HOLE; out, along, _ = walls[0]; q = reach + out + 1.2 * n9 + 1.5 * n24
    bed = np.maximum(np.maximum(DEEP - .15 * np.maximum(0, along - start + 3 * n24), 23.2 + .9 * n24), np.select([q < 0, q < 6 + n9], [DEEP, 28.4], 0)); bed = np.where(cut < DEEP + 1, bed + .1 * n9, 1e3); w.h = np.minimum(w.h, bed)
    tipped = np.zeros_like(x)
    # How far a place lies inside the edge of a bench, whichever wall that belongs to.
    inside = [np.full_like(x, 40), *(np.max([out - edges[k] for out, _, edges in walls], 0) for k in range(len(FACES)))]
    for wall, k, at, way in RUBBLE:
        out, along, edges = walls[wall]; q, v = (along - at) * way + 1.5 * n9, edges[k - 1] - out
        # It lies on its own bench and stops short of the next edge.
        heap = sill[k] + .5 - .56 * soft(q) - .98 * soft(v - 2.4 + .8 * n9 + .6 * n24) - .95 * soft(-5 - q) - 1.2 * soft(1.2 + .5 * n9 - inside[k - 1]) + .10 * n3 + .2 * n9; heap = np.where((v > -1.5) & (v < 16) & (inside[k - 1] > -.5) & (q > -18) & (q < 26), heap, 0); tipped = np.maximum(tipped, smooth(-.3, .3, heap - w.h)); w.h = np.maximum(w.h, heap)
    for (a, b), way, gap, high, k in LANDINGS:
        c, d = np.array(way) / np.hypot(*way); q, v = (x - a) * c + (z - b) * d, np.abs((x - a) * d - (z - b) * c); ground = sill[k] if k else w.h.flat[np.hypot(q - gap - 8, v).argmin()]
        heap = ground + high + .4 - .42 * np.maximum(0, q - gap) - 1.1 * soft(gap - 1.5 - q) - .7 * soft(v - 4 + .7 * n9) - 1.2 * soft(1.2 - inside[k]) + .05 * n3 + .1 * n9; heap = np.where((q > -2) & (q < gap + 16) & (v < 14) & (inside[k] > -.5), heap, 0); tipped = np.maximum(tipped, smooth(-.3, .3, heap - w.h)); w.h = np.maximum(w.h, heap)
    ground = w.h.flat[np.hypot(x - BLOCKS[0][0], z - BLOCKS[0][1]).argmin()]
    for a, b, turn, wide, long, high in BLOCKS:
        c, d = np.cos(turn), np.sin(turn); within = np.minimum(wide / 2 - np.abs((x - a) * c - (z - b) * d), long / 2 - np.abs((x - a) * d + (z - b) * c)) - .2; w.h = np.maximum(w.h, mix(w.h, ground + high, np.clip(within / .5 + .5, 0, 1)))
    # On the straight way down half of every face has come off its edge and lies at its foot.
    s, u = beside(w, road[:, :2], 40); lie = np.interp(s, np.arange(len(road)), road[:, 2])
    if drop is None: t = np.arange(len(down)); y = np.where(np.abs(u) < 5, lie, w.h)[tuple(((down[:, k] - a[0, 0]) / w.cell).round().astype(int) for k, a in ((1, z), (0, x)))]; far = .9 * np.abs(t - t[:, None]); drop = even(.5 * ((y + far).min(1) + (y - far).max(1)), 3); drop = mix(drop, even(even(drop, 9), 9), smooth(218, 230, t))
    t, v = beside(w, down, 24); chute = np.where(np.abs(v) < 23, np.abs(v) - 2.8 + .5 * n9, 1e3); w.h = np.where(chute < 20, shelf(w.h, np.interp(t, np.arange(len(down)), drop) + .07 * n3, np.maximum(0, chute), 3, .85), w.h)
    # Trucks once waited for each other in a yard above the rim, where a group starts today. The road
    # is cut into the face above it and lies on blocks below, with a low bank of stones on its outer side that has gaps. Where the two cross it stays level.
    half = 4.2 + 4.6 * smooth(30, 17, np.abs(s - np.hypot(road[:, 0] - YARD[0], road[:, 1] - YARD[1]).argmin())); edge = np.where(np.abs(u) < 39, np.abs(u) - half, 1e3); crossed = smooth(4, .5, chute); bank = .6 * np.exp(-((u - half - .7 - .3 * n3) / .55) ** 2) * smooth(-.5, .1, n24 + .4 * n9) * smooth(230, 260, s) * (1 - crossed)
    w.h = np.where(edge < 34, shelf(w.h, lie + bank + .04 * n3, np.maximum(0, edge), mix(3.5, 1.1, crossed), mix(2.1 + .4 * np.clip(n9, -1.5, 1.5), 1.05, crossed)), w.h).astype('f4')
    # What was cut is grey and pale with dust, where water runs down it ochre or black, and nearly white where it broke lately.
    gy, gx = np.gradient(w.h, w.cell); slope = np.hypot(gx, gy); n5, n14 = w.noise(5, 806, 3), w.noise(14, 807, 2); yard = smooth(1, -7, np.max([out - edges[0] for out, _, edges in walls], 0) + 4 * n9) * smooth(-448, -486, x + 16 * n24 + 9 * n9); there = np.where(edge < 34, smooth(1.4, -.8, edge + .4 * n9), 0)
    bare = np.maximum(np.maximum(yard, smooth(.4, 1.8, before - w.h)), smooth(.3, 1, w.h - before)); bare = np.maximum(bare, tipped); track = np.maximum(there, .8 * smooth(1.2, -1, chute))
    w.paint(bare * .97, [.475, .452, .41], GRAVEL, growth=0, moisture=.08, loose=.18); w.paint(bare * smooth(.1, 1.3, n14 + .5 * n5) * .55, [.56, .535, .485]); w.paint(bare * smooth(.2, 1.5, n24 - .5 * n9) * .5, [.36, .345, .32]); w.paint(bare * smooth(.5, 1.5, n3 + .6 * n1) * .3, [.60, .575, .53])
    w.paint(bare * smooth(.55, 1, slope), [.35, .325, .28]); face = smooth(1, 1.7, slope); w.paint(face, [.205, .198, .19]); w.paint(face * smooth(.2, 1.3, n9 + .6 * n24) * .6, [.35, .265, .17]); w.paint(face * smooth(.4, 1.4, n14 - .5 * n9) * .55, [.17, .166, .162])
    w.paint(track, [.545, .52, .47], GRAVEL, growth=0, loose=.1); w.paint(track * smooth(.2, 1.2, n9 + .6 * n3) * .4, [.43, .41, .37]); w.paint(there * smooth(1.5, 0, np.abs(u)), wear=.5); w.paint(smooth(3.2, 1.6, edge), wear=.5); w.paint(smooth(2.5, .5, chute), growth=0, wear=.35)
    w.paint(tipped * (1 - face), [.40, .385, .355], GRAVEL, loose=.6, wear=.8); w.paint(tipped * (1 - face) * smooth(0, 1.2, n3 + .5 * n1 + .4 * n9) * .5, [.48, .46, .42])
    tuft = bare * (1 - track) * (1 - face) * (1 - .8 * tipped) * smooth(.5, 1.2, n14 + .5 * n24) * smooth(DEEP + 5, DEEP + 12, w.h); w.paint(tuft * .6, [.36, .37, .20], TURF); w.paint(tuft, growth=.8, moisture=.3)
    w.paint((bed < 1e2) * smooth(FLOODED + 1, FLOODED + .2, w.h), [.30, .30, .27], moisture=1); w.paint((bed < 1e2) * smooth(FLOODED - .3, FLOODED - 1.2, w.h), [.60, .61, .55], GRAVEL, moisture=1, loose=.05)
    if w.cell == 2: w.level = np.where((bed < FLOODED + 1) & (w.h < FLOODED), FLOODED, w.level)
    return drop


# ---- the waterfall
# The river used to run down a slope. Now it keeps its height as far as an edge of hard lava and falls into a pool, which has eaten a
# gorge back into the valley. S runs from the lip out over the pool, U to its right.
LIP, OUT, POOLED = (-785, -270), (.8, -.6), 77.
ABOVE = [(-810, -229.5, 112.4), (-800.5, -242, 107.4), (-793.5, -253, 102.9), (-788.6, -261.6, 101.4), (-785, -270, 100.5), (-777, -276, 100.4)]
# A small arm leaves the river, crosses the rock in front of the lava tube and drops over the mouth of the cave.
ARM = [(-794.6, -256, 102.6), (-793.6, -265, 101.6), (-795.8, -272, 101.3), (-798.8, -278, 101.05), (-799.2, -284, 100.85), (-796.8, -289, 100.7), (-792.1, -291.2, 100.6)]
BELOW = [(-770, -282, 77.), (-751, -291.6, 77.), (-735, -294.5, 76.7), (-715, -296, 76.2), (-695, -297.5, 75.7), (-672, -301, 75.), (-655, -304.5, 74.2)]
# The way up the valley to the foot, and one along the southern edge to the lip.
FOOTWAY = [(-572, -633), (-570, -600), (-575, -560), (-583, -520), (-592, -480), (-605, -440), (-620, -400), (-634, -360), (-645, -332), (-663, -316, 75.6)]
FLOORWAY = [(-663, -316), (-690, -311.5), (-718, -311), (-742, -307.5), (-758, -304.5), (-768.5, -300.5), (-775.5, -296.6), (-782.5, -293.9), (-790, -293)]
LIPWAY = [(-646, -329), (-649, -312), (-655, -294, 75.6), (-672, -286), (-692, -280), (-718, -269), (-742, -257), (-762, -249), (-781, -245.5), (-792.5, -253, 103), (-797.5, -271, 101.6)]


def fall(isle):
    """A river drops 23 m over an edge of lava. Behind the water there is room to ride, and beside it a cave begins."""
    w, close = Window(isle, -864, -456, -648, -200), Window(isle, -832, -664, -344, -216, .5)
    lines = plunge(w); plunge(close); w.store(); return lines, close


def plunge(w):
    x, z = w.x, w.z; isle, before = w.isle, w.h.copy(); n40, n14, n6 = w.noise(40, 811, 2), w.noise(14, 812, 2), w.noise(6, 813, 2); n3, n1 = (w.noise(2.6, 814, 2), w.noise(1.1, 815)) if w.cell < 2 else (0, 0)
    (dx, dz), px, pz = OUT, x - LIP[0], z - LIP[1]; s, u = px * dx + pz * dz, pz * dx - px * dz
    def stream(points, reach=30):
        line = curve([p[:2] for p in points]); t, v = beside(w, line, reach); near = [np.hypot(*(line - p[:2]).T).argmin() for p in points]; lead_ = np.gradient(line, axis=0); lead_ /= np.hypot(*lead_.T)[:, None]; i = np.clip(t.round().astype(int), 0, len(line) - 1)
        return t, v, np.interp(t, near, [p[2] for p in points]), lead_[i]
    up, arm, low = stream(ABOVE), stream(ARM), stream(BELOW, 40); lines = [curve(FLOORWAY)]; a, c = beside(w, lines[0], 40); ruts = [(a + 400, c, np.abs(c) - 2.6)]
    for points, half in ((FOOTWAY, 2.6), (LIPWAY, 2.4)): a, c, edge, line = lead(w, points, half, 9, 1.7, .7, down=False); lines.append(line); ruts.append((a, c, edge))
    # A shelf of worn lava between the tube, the river and the edge. The mouth of the tube keeps its ground.
    tube = np.hypot(x + 804, z + 268); kept = smooth(5, 11, np.where(z > -268, np.abs((x + 804) * .85 + (z + 268) * .53), tube)); flat = smooth(20, 11, np.hypot(x + 794, z + 277) + 2.5 * n14) * kept
    w.h = mix(w.h, mix(102.2, 101, smooth(7, 16, tube)) + .16 * n6 + .05 * n3, flat)
    for (t, v, y, _), half, deep, bank in ((arm, 1.7, .2, 3), (up, 3.6, .42, 4.5)):
        off = np.maximum(0, np.abs(v) - half - .5 * n6); w.h = np.where(np.abs(v) < 28, shelf(w.h, y - deep * smooth(2.4, 0, off) + .55 * smooth(1, 4, off) + .07 * n3, np.maximum(0, off - bank) + 40 * smooth(12, 1, t), 1.7, .7), w.h)
    w.h = mix(before, w.h, np.where(np.hypot(x + 804, z + 268) < 60, kept, 1))
    # The gorge: how far a place lies behind the foot of its walls. They stand sheer around the pool and lean back farther down.
    t, v, y, way = low; ring = np.hypot((s - 24) / 19.5, u / 21.5); round_ = np.where(ring > .4, (ring - 1) * np.hypot(s - 24, u) / np.maximum(ring, .4), -12); aside = np.abs(v + 4.5 * smooth(10, 40, t)) - mix(15.5, 11, smooth(20, 90, t)); aside = np.where(np.abs(v) < 39, aside, 1e3)
    k = .16; behind = -np.log(np.exp(-k * np.clip(round_, -40, 90)) + np.exp(-k * np.clip(aside, -40, 90))) / k + 1.1 * n14 + .55 * n6 + .4 * n3; behind += 4.6 * smooth(13, 5, np.abs(u - 1)) * smooth(16, 5, s) - 4 * smooth(9, 3, np.hypot(x + 782, z + 302)); ease = mix(1, 2.6, smooth(26, 62, s)); b = np.maximum(0, behind) / ease
    wall = np.interp(b, [0, .9, 2.1, 3, 4.3, 5.1, 9, 60], [0, 8, 8.7, 15.4, 16.2, 23.5, 33, 150])
    # In front of the cave the foot of the wall leans back far enough to cut a way into it, up to a ledge on which the rock around the mouth ends.
    mouth = smooth(9, 6.5, np.abs(z + 293)) * (x < -770); wall = mix(wall, np.interp(np.maximum(0, -785.2 - x), [0, 3, 4.6, 5.4, 7, 60], [0, 9.5, 10.3, 11, 23.5, 100]), mouth)
    floor = np.where(np.abs(v) < 39, mix(77.75, y + .75, smooth(18, 34, t)), np.where(ring < 2.4, 77.75, 1e3)) + .18 * n6 + .1 * n14 + .05 * n3
    w.h = np.minimum(w.h, np.where((b < 40) & (s > -14), floor + wall, 1e3))
    # The pool: deep where the water comes down, a ramp of gravel at its lower end. The shelf behind the fall stays dry.
    hole = np.hypot((s - 23.6) / (16.4 + 4 * smooth(24, 32, s)), (u - 2.9) / 12.3) + .05 * n6; inside = (hole < 1.15) & (s > 4); bed = POOLED - np.minimum(6.8 * smooth(1.02, .55, hole), np.maximum(0, .3 * (42 - s)) + .3) + .5 * smooth(.96, 1.1, hole); w.h = np.where(inside, np.minimum(w.h, bed + .12 * n6), w.h)
    off = np.maximum(0, np.abs(v) - 3.8 - .8 * n6); w.h = np.where((np.abs(v) < 14) & (t > 14), np.minimum(w.h, y - .42 + .12 * n6 + .04 * n3 + .3 * off), w.h)
    # Water: none between the lip and the pool, or a sheet of it would hang in the air.
    new = np.zeros_like(w.h)
    for (t_, v_, y_, _), half, last in ((up, 6.9, s < -8), (low, 6, t > 14)): new = np.where((np.abs(v_) < half) & last & (new == 0), y_, new)
    new = np.where((hole < 1.02) & (s > 7), POOLED, new); old = (np.abs(up[1]) < 26) & (up[0] > 3) | (np.abs(v) < 34) | (np.hypot(s - 20, u) < 34)
    if w.cell == 2:
        w.level = np.where(old, new, w.level)
        for a, k in ((isle.fx, 0), (isle.fz, 1)):
            q = a[w.fine]
            for (t_, v_, _, lead_), pace, here in ((up, 3., s < 0), (low, 1.7, t > 14)): q = np.where(old & (np.abs(v_) < 13) & here & (new > 0), pace * lead_[..., k], q)
            a[w.fine] = np.where(old & (hole < 1.1) & (s > 4), .45 * OUT[k], np.where(old & (new == 0), 0, q))
    # Wet black rock, moss and ferns on its ledges, mud on the shelf and gravel in the bends of the river.
    gy, gx = np.gradient(w.h, w.cell); slope = np.hypot(gx, gy); spray = smooth(46, 14, np.hypot(s - 12, u)); gorge = smooth(9, 2, b) * smooth(-16, -10, s) * (floor < 999)
    w.paint(gorge, [.215, .225, .15], LITTER, moisture=.75, loose=.25, growth=.75)
    stands = np.clip(4 * blur(smooth(.9, 1.5, slope), round(5 / w.cell)), 0, 1); foot = np.maximum(smooth(-4.8, -2.5, behind), stands) * smooth(7.5, 5.5, b) * smooth(-16, -10, s) * (floor < 999); w.paint(foot, [.165, .163, .158], LAVA, moisture=.35, growth=.12, loose=.05); w.paint(foot * smooth(.1, 1, n6 + .7 * n14) * .7, [.13, .165, .075]); w.paint(foot * spray * smooth(9, 2, np.abs(u)) * .7, [.085, .083, .082])
    low_ = smooth(-2.5, -4.8, behind) * (1 - stands) * (floor < 999); w.paint(low_, [.165, .160, .095], LITTER, moisture=.45, loose=.2, growth=.6); w.paint(low_ * smooth(-.5, .7, n14 + .5 * n6), [.155, .185, .08], TURF, growth=.85); w.paint(low_ * smooth(4, .5, np.minimum(np.abs(v) - 5 + 2 * n6, 15 * (hole - 1.12) + 1.5 * n6)) * .9, [.20, .19, .175], GRAVEL, moisture=.4, loose=.14, growth=0)
    w.paint(np.maximum(flat, smooth(7, 4, np.abs(up[1])) * (up[0] > 6)) * smooth(-2, 1, behind) * .85, [.18, .172, .162], LAVA, moisture=.4, growth=.12, loose=.03); w.paint(flat * smooth(.2, 1, n6 + .5 * n14) * .6, [.17, .20, .09])
    under = new - w.h; wet = smooth(-.25, .1, under) * (new > 0); w.paint(wet, [.155, .15, .135], GRAVEL, moisture=1, growth=0, loose=.1); w.paint(smooth(1.5, 4, under) * (new > 0), [.13, .17, .155])
    w.paint(spray * foot, moisture=.85); w.paint(smooth(12, 8, tube), [.17, .155, .14], LAVA, growth=0)
    for (a, c, edge), first in zip(ruts, (250, 250, 30)):
        path = smooth(1.3, -.7, edge + .5 * n6 + .4 * n14) * (1 - .9 * stands); mud = path * smooth(first - 30, first + 30, a) * (under < .1); w.paint(path * (1 - mud) * .9, [.40, .345, .26], GRAVEL, loose=.12); w.paint(mud * .92, [.168, .128, .09], MUD, moisture=.55, loose=.16)
        w.paint(mud * smooth(.2, 1.1, n6 + .5 * n3) * .6, [.11, .082, .058], moisture=.8); w.paint(smooth(3, .5, edge), growth=0, wear=.85)
    w.paint(smooth(7, 5, np.hypot(x + 785, z + 293)) * low_, growth=0, wear=.8); return [np.vstack([lines[1], lines[0][1:]])[::2], lines[2][::2]]


# ---- the ship in the dunes
SHIP, SHIPWAY = (1500, 1230, -.291, 26.4), [(1048, 1638), (1078, 1560), (1130, 1480), (1196, 1404), (1262, 1338), (1330, 1290), (1396, 1262), (1452, 1256)]


def ship(isle):
    """Firm level ground for the Tamarind, below the slip face of a great dune. tools/landmarks/tamarind.py lays the
    sand around her on top of it. A sandy track leads there from the mesas."""
    w = Window(isle, 1016, 1720, 984, 1664); x, z = w.x, w.z; east, south, yaw, level = SHIP; n30, n8 = w.noise(30, 871, 2), w.noise(8, 872, 2)
    u, v = (x - east) * np.cos(yaw) - (z - south) * np.sin(yaw), (x - east) * np.sin(yaw) + (z - south) * np.cos(yaw)
    out = np.hypot(np.maximum(0, np.abs(u) - 41), np.maximum(0, np.abs(v - 16) - 81)); flat = smooth(30, 8, out)
    # The face of the dune runs out into the flat in one sweep, so that one can ride down it to her.
    sweep = .8 * (np.hypot(out, 12) - 12); w.h = np.clip(w.h, level - .3 * sweep, level + sweep).astype('f4')
    w.paint(flat, None, SAND, growth=0, loose=3.98, moisture=0); w.paint(smooth(70, 40, out), growth=0)
    # Not a trace of lava in the face, or a block of it lies in the middle of the way down.
    w.paint(smooth(140, 110, out), None, SAND)
    s, off, edge, line = lead(w, SHIPWAY, 3, 14, .5, .5, down=False); there = smooth(0, 12, s) * smooth(0, 30, len(line) - 1 - s)
    w.paint(smooth(1.4, -.8, edge + .8 * n8 + .6 * n30) * there * .6, [.72, .565, .375]); w.paint(smooth(3, 0, edge) * there, growth=0, wear=.55); w.store(); return [line[::2]]


# ---- the mining village
# In the plan of tools/landmarks/mine.py: metres toward the hill and metres south along the spur, seen from MINE, which
# lies on the yard below the headframe. Heights count from there. Keep all of it in step with that file.
MINE = (-924, 1193, -.25, 163.4)
# Ridge of each of the three roofs in line: where it starts, where it ends and how high it is there.
ROOFS = [(-54, -32, 11.3, 9.8), (-27, -5, 8.8, 7.2), (0, 22, 6.0, 3.9)]
# The roof of the barn above and of the long shed below the street: first and last metre along, the height of its upper edge
# at both, and how it falls away from the hill.
BARN, LONG = (-53, -33, 17.0, 17.0, .16), (-52, -34, 8.33, 6.53, .16)
STREET = [(17, -159, None), (15, -146, None), (10, -128, None), (8, -110, 2.2), (9, -92, 6.1), (9.4, -74, 8.0), (9.4, -50, 8.1)]
RUNUP = [(17, -159, None), (22, -142, None), (22, -124, None), (20, -106, 6.4), (20, -98, 8.35), (20, -90, 9.8), (20, -82, 10.85), (20, -74, 11.45), (20, -66, 11.68), (20, -58, 11.53), (20, -48, 11.3)]
DOWN = [(11, 18, .1), (10, 29, -.1), (7, 45, -3.7), (7, 60, -7.9), (9, 75, -12.4), (11, 90, -17.1), (8, 103, -21.1), (0, 110, -24.4), (-21, 124, None), (-47, 122, None), (-102, 90, None), (-149, 74, None)]
# From the foot of the tip past the pools to the fast line, and up behind the barn.
FOOT = [(-82, 12, None), (-98, 8, None), (-118, 0, None), (-142, -6, None), (-166, 2, None)]
BEHIND = [(22, -126, None), (38, -118, None), (54, -98, None), (64, -72, None), (65, -54, None), (58, -44, None), (50, -43, None)]


def mine(isle):
    """Terraces for the sheds of a mine on the spur above the geysers, with the street between them, and the tip where
    all that came out of the hill went over the edge. Roofs lie level with the ground behind them, so that one rides on
    to them, and their landings are ground that falls away as a machine does."""
    w = Window(isle, -1136, -792, 1016, 1352); east, south, yaw, level = MINE; c, s = np.cos(yaw), np.sin(yaw); x, z = (w.x - east) * c - (w.z - south) * s, (w.x - east) * s + (w.z - south) * c
    n40, n12, n5 = w.noise(40, 891, 2), w.noise(12, 892, 2), w.noise(5, 893, 2)
    world = lambda line: [(east + c * a + s * b, south - s * a + c * b, *(() if high is None else (level + high,))) for a, b, high in line]
    outside = lambda a, b, d, e: np.hypot(np.maximum(0, np.maximum(a - x, x - b)), np.maximum(0, np.maximum(d - z, z - e)))
    def bench(high, off, cut, fill): w.h = shelf(w.h, level + high, off, cut, fill).astype('f4')
    ways = [lead(w, world(RUNUP), 4.5, 10, .6, .6, down=False), lead(w, world(BEHIND), 2.4, 14, .6, .6, down=False), lead(w, world(STREET), 3.2, 10, .8, .6, down=False)]
    floor, road = np.interp(z, [-54, -32, -5, 22, 29], [7.3, 5.5, 2.9, .1, -.1]), np.interp(z, [-76, -62, -54, -32, -20, -5, 22, 29], [7.9, 8.5, 8.5, 6.3, 4.5, 2.9, .1, -.1])
    # Behind each roof the ground meets its eave. Above the first it is the landing below the barn.
    for first, last, a, b in ROOFS:
        eave = np.interp(z, [first, last], [a, b]) - .56; rise = np.interp(z, [-60, -54, -32, -28], [.12, .38, .38, .2]) if first == -54 else .2; brow = 36 if first == -54 else 32.5
        bench(eave + rise * (np.clip(x, 24, brow) - 25.5), outside(24, brow, first - (0 if first == -54 else 2), last + 2), .5, .8)
    first, last, a, b, fall = BARN; bench(a - .04, outside(46.5, 54, first - 2, last + 2), .45, .6); bench(11.75, outside(38, 42.5, first - 3, last + 5), 1.05, .5)
    # The run-up ends where the first roof begins, and that shed has earth behind it on this side, too.
    bench(np.interp(z, [-66, -58, -54], [11.68, 11.53, 11.33]) - .1 * np.abs(x - 20), outside(15, 25.5, -64, -53), .5, .8); bench(road, outside(6.2, 12.4, -76, -50), 1.05, .62)
    # Level ground for the winding house and the office.
    bench(6.6, outside(35.5, 44.5, 12, 24), .9, .62); bench(11.4, outside(31.5, 40, -97, -87), .9, .62)
    # The tip: as steep as what is tipped comes to lie, with the long shed half buried in its upper edge.
    first, last, a, b, fall = LONG; crest = np.interp(z, [first, last, last + 9, 30], [a - 12 * fall - .6, b - 12 * fall - .6, -.1, -.1]); brink = np.interp(z, [last, last + 9], [-5.6, -6.5])
    off = np.hypot(np.maximum(0, brink - x + 1.2 * n12 * smooth(8, 20, brink - x)), np.maximum(0, np.maximum(first - 2 - z, z - 28))); tip = crest - .62 * off + .25 * n5 * smooth(3, 9, off) + .8 * n12 * smooth(10, 25, off)
    tipped = smooth(-.5, .6, level + tip - w.h) * smooth(9, 5, x) * smooth(1, 5, off); w.h = np.where(x < 9, np.maximum(w.h, level + tip), w.h).astype('f4')
    # What fell out of the chute lies heaped below its end.
    spill = np.where(x > -44.5, -21.3 - .9 * (x + 44.5), -21.3 + .55 * (x + 44.5) + .09 * np.minimum(0, x + 52)) - .6 * np.maximum(0, np.abs(z - 10) - 2.2); w.h = np.where(x < -38, np.maximum(w.h, level + spill), w.h).astype('f4')
    bench(mix(road, floor, np.clip((x - 11.8) / 3, 0, 1)), outside(6.2, 21.1, -50, 29), 1.05, .62)
    # From the street on to the long roof, and down through the shed to the yard.
    eave = np.interp(z, [first, last], [a, b]) - fall * np.maximum(0, 7.5 - x) - .02; bench(eave, outside(5.3, 7.9, first - .5, last + .5), .6, 1.6)
    under = np.interp(z, [-68, first, last, -22], [6.6, 3.2, 1.2, 0]); bench(under, outside(-2.7, 1.6, -64, -20), 1.5, .62); bench(0 * z, outside(-5.5, 4, -21, 27), .6, .62)
    # Where the last roof throws one: a slope that grows steeper, as a flight does.
    bench(np.interp(z, [27.5, 80, 112], [2.7, -12.6, -24]), outside(14.5, 26.5, 28.2, 106), .8, .8)
    ways += [lead(w, world(DOWN), 3.6, 8, .7, .6, down=False), lead(w, world(FOOT), 3, 10, 1.1, .5)]
    # Cinders, and among them what the ore has stained.
    built = smooth(34, 12, outside(-8, 46, -66, 34) + 9 * n40 + 4 * n12); near = smooth(60, 30, outside(-20, 50, -90, 60) + 12 * n40)
    w.paint(near * .7, [.150, .142, .138]); w.paint(built, [.168, .156, .148], GRAVEL, growth=0, loose=.35, moisture=.05); w.paint(near * smooth(.2, 1.1, n12 + .5 * n5), growth=0)
    w.paint(tipped, [.118, .110, .106], GRAVEL, growth=0, loose=1.1, moisture=.04); streak = noise(7, 894, 2, .5, z, x / 9)
    w.paint(tipped * smooth(.2, 1.1, streak + .4 * n12) * .7, [.205, .145, .105]); w.paint(tipped * smooth(.3, 1.2, -streak + .3 * n5) * .6, [.20, .19, .182])
    trod = smooth(3, -1, np.minimum.reduce([outside(7, 21, -52, 30), outside(-2, 4, -62, -18), outside(-5, 7, -20, 27), outside(33, 42, -56, -28)]) + 1.5 * n5 + n12)
    w.paint(trod * .75, [.27, .245, .222], GRAVEL, growth=0, loose=.2, wear=.35)
    for k, (t, u, edge, line) in enumerate(ways):
        wide = (3.4, 1.5, 2.6, 2.8, 1.8)[k]; there = smooth(0, 9, t) * smooth(0, 9, len(line) - 1 - t); worn = smooth(1.5, -1.2, np.abs(u) - wide + .8 * n5 + .5 * n12) * there
        w.paint(worn * .85, [.40, .365, .325], GRAVEL, loose=.12); w.paint(smooth(4, -1, np.abs(u) - wide - 1.2 + n5) * there, growth=0, wear=.9)
    # The line over the roofs goes on where the last of them throws one.
    flight = smooth(4.2, 1.8, np.abs(x - 20) + .8 * n5) * smooth(31, 38, z) * smooth(112, 96, z); w.paint(flight * .7, [.37, .335, .30], growth=0, wear=.7)
    # Where nobody rides the hill has begun to take it back.
    used = np.maximum.reduce([smooth(4.6, 3, np.abs(u)) for _, u, *_ in ways] + [tipped, trod, smooth(9, 6, np.abs(x - 20)) * smooth(-70, -60, z) * smooth(114, 108, z), smooth(5, 2, outside(38, 48, -56, -30))])
    tuft = near * (1 - used) * smooth(.15, .8, n12 + .5 * n40 + .3 * n5); w.paint(tuft * smooth(-.4, .5, n5 + .5 * n12) * .7, [.25, .27, .115], TURF); w.paint(tuft, growth=.6, moisture=.3)
    w.store(); return [line[::2] for *_, line in ways]


# ---- the plane in the woods
# In the plan of tools/landmarks/plane.py: metres to the left of its course and metres along it, seen from PLANE, which
# lies below the middle of its hull. Heights count from there. Keep all of it in step with that file.
PLANE = (-1013, -1109, -2.094, 145.4)
# How the floor of the hull climbs to the left and falls to the front. The ground lies this much below it.
LIE, SUNK = (.035, -.055), .25
LANE = [(-4, -124, None), (-4, -112, None), (-4.2, -100, None), (-4, -60, None), (-4, -42, None), (-2.8, -28, None), (-.8, -17, None), (0, -9, .5), (0, 0, 0), (0, 9, -.5), (.8, 15, None), (4, 25, None), (10, 32, None), (17, 32, None), (21, 25, None), (19, 15, None), (14, 6, None), (10.5, -4, None), (8.8, -17, None), (8, -30, None), (7.6, -38, None)]
# The torn-off wing throws one down the lane. Its landing begins level and grows as steep as a flight.
LANDING = [(6.7, -42, 1.85), (6.7, -48, 1.45), (6.7, -52, .95), (6.8, -56, .2), (6.9, -60, -.75), (7, -64, -1.85), (7, -68, -3), (7.1, -74, -4.75), (7.3, -82, -7), (7.2, -90, -9.1), (5.5, -99, None), (1, -107, None), (-2.5, -117, None)]
# Whoever is too wide for the hull goes round it here.
ROUND = [(-4, -46, None), (-2, -32, None), (4, -21, None), (9.4, -10, None)]


def plane(isle):
    """A lane that a plane tore through the woods when it came down: open ground again under young trees, a furrow where
    the hull slid, and the landing of the jump from its wing."""
    w = Window(isle, -1088, -872, -1168, -1016); east, south, yaw, level = PLANE; c, s = np.cos(yaw), np.sin(yaw); x, z = (w.x - east) * c - (w.z - south) * s, (w.x - east) * s + (w.z - south) * c
    n30, n9, n4 = w.noise(30, 911, 2), w.noise(9, 912, 2), w.noise(4.5, 913, 2)
    world = lambda line: [(east + c * a + s * b, south - s * a + c * b, *(() if high is None else (level + high,))) for a, b, high in line]
    off = np.abs(x + np.interp(z, [-34, -14], [2.6, .2])); there = smooth(-40, -26, z) * smooth(-2, -10, z)
    w.h = (w.h + there * (.32 * np.exp(-((off - 3.6) / 1.3) ** 2) - .30 * smooth(3, 1.2, off))).astype('f4')
    ways = [lead(w, world(LANE), 1.9, 9, .7, .6, down=False), lead(w, world(LANDING), 3, 4, .55, .5, down=False), lead(w, world(ROUND), 1.6, 9, .7, .6, down=False)]
    out = np.hypot(np.maximum(0, np.abs(x) - 2.6), np.maximum(0, np.abs(z) - 9)); w.h = shelf(w.h, level + LIE[0] * x + LIE[1] * z, out, .7, .5).astype('f4')
    # What the nose pushed up before it stopped.
    w.h = (w.h + .8 * np.exp(-((x + 5.6) ** 2 + (z - 16) ** 2) / 9)).astype('f4')
    torn = np.maximum(smooth(2.2, -1.2, np.abs(x - 1.5) - np.interp(z, [-112, -101, -86, -60, -14], [1, 4, 9.5, 12.5, 9]) + 2.2 * n9 + 1.5 * n30) * smooth(-113, -105, z) * smooth(-6, -16, z), smooth(2, -1, np.hypot(np.maximum(0, np.abs(x) - 3), np.maximum(0, np.abs(z + 1) - 11)) - 5 + 1.5 * n9))
    near = np.minimum.reduce([np.abs(u) for _, u, *_ in ways]); torn = np.maximum(torn, smooth(4.4, 2.6, near + .6 * n4))
    w.paint(torn * .8, [.285, .272, .140], TURF, growth=.5); w.paint(torn * smooth(.1, 1, n9 + .5 * n4) * .7, [.262, .242, .13], LITTER)
    w.paint(smooth(3.6, 2, near + .5 * n4), growth=.1); w.paint(smooth(1.5, .2, out), [.235, .2, .12], LITTER, growth=0)
    for t, u, edge, line in ways: w.paint(smooth(2.2, .4, np.abs(u) + .5 * n4) * smooth(0, 9, t) * smooth(0, 9, len(line) - 1 - t) * smooth(.3, 1.5, out), wear=.45)
    w.store(); return [ways[0][3][::2], ways[1][3][::2]]


# ---- the bars across the north bay and toward Lantern Key
# Each bar: its middle, its length and width at mean sea level, how it is turned from east to south, how far its ends hang
# back toward the shore, and a second back beside it: how far along, how far toward the shore, how long, how wide.
# The gaps between them run straight, or nobody could skim them. They grow from 22 m at either
# shore to 72 m, and the channel in the middle takes 94 m.
BARS = [(-606, -1450, 65, 33, -.12, 6, 14, 15, 34, 16), (-500, -1467, 60, 27, .02, 9, -16, 14, 30, 15), (-382, -1460, 56, 38, -.04, 5, 6, 17, 40, 17), (-250, -1471, 60, 30, -.20, 8, 17, 12, 26, 13),
        (-94, -1489, 62, 37, -.02, 6, -13, 16, 36, 18), (38, -1485, 59, 28, -.13, 9, 15, 13, 27, 14), (156, -1500, 60, 37, -.02, 5, -9, 17, 38, 16), (264, -1505, 65, 30, -.14, 8, 18, 14, 32, 15)]
FAR_BARS = [(2232, -2191, 68, 36, -.70, 7, -12, -14, 34, 16), (2340, -2301, 68, 39, -.88, 6, 10, -15, 38, 17)]
# How high their backs lie above the mean sea, how the beach around them falls, how far out it ends, and how steep they go down from there.
BACK, BEACH, APRON, BRINK = .3, .05, 32, (.16, .28)
# Firm sand from the land to the water, with its height: room to get up to speed.
RUNS = [[(-792, -1410, 1.9), (-772, -1423, 1.7), (-740, -1429, 1.35), (-706, -1434, 1.05), (-690, -1437, .55), (-674, -1439, -.1)], [(474, -1486, 1.5), (452, -1506, 1.5), (420, -1512, 1.35), (366, -1510, 1.05), (350, -1509, .55), (334, -1508, -.1)]]
# From the end of the Drowned Road along the shore to the western one, and down to it from the climb.
COMING = [[(-648, -1207), (-670, -1258), (-708, -1314), (-748, -1362), (-772, -1396), (-766, -1418), (-740, -1429)], [(-844, -1514), (-829, -1472), (-808, -1440), (-778, -1426), (-740, -1429)]]
# A shallow way behind the first three bars of each row, for whoever sank, with its branches.
WADES = [[(-378, -1438), (-420, -1419), (-500, -1409), (-560, -1414), (-612, -1422), (-650, -1426), (-676, -1434)], [(-504, -1448), (-510, -1426), (-504, -1409)], [(44, -1464), (84, -1450), (156, -1458), (212, -1466), (264, -1478), (312, -1494), (336, -1508)], [(150, -1480), (158, -1470), (156, -1458)]]
WADE = -.05
# The sand that the wind piled up against the cliff of Lantern Key: along the line of its two bars, from the water to the grass.
FAR_RUNS = [[(2018, -1972, 3.2), (2060, -2014, 2.2), (2100, -2054, 1.35), (2132, -2087, .7), (2151, -2106, -.1)]]
HEAP = [(2414, -2377, -1), (2430, -2393, 0), (2450, -2413, 1.4), (2468, -2431, 4.2), (2484, -2447, 8.3), (2500, -2463, 12.9), (2512, -2475, 15.6), (2526, -2488, 16.3)]


def dune(out, crest, apron, brink):
    """The height of a heap of sand in the sea, so many metres outside its edge at mean sea level."""
    return np.where(out < 0, crest * (1 - np.exp(np.minimum(out, 0) * .09 / crest)), -BEACH * out - brink * np.maximum(0, out - apron))


def bar(w, x, z, long, wide, turn, bend, along, aside, length, width, salt):
    """Two backs that grew together. The outline wanders, and the side to the open sea is the steeper one."""
    u, v = (w.x - x) * np.cos(turn) + (w.z - z) * np.sin(turn), (w.z - z) * np.cos(turn) - (w.x - x) * np.sin(turn)
    u, v = u + 3 * w.noise(31, 971 + salt, 2), v - bend * ((2 * u / long) ** 2 - .4) + 3.4 * w.noise(42, 951 + salt, 2)
    def outside(u, v, long, wide): half = .5 * wide * (1 + .3 * np.tanh(2 * u / long * (-1) ** salt)); return np.hypot(np.maximum(0, np.abs(u) - .5 * long + half), v) - half
    one, two = outside(u, v, long, wide), outside(u - along, v - aside, length, width); out = np.where(np.abs(one - two) < 9, np.minimum(one, two) - (9 - np.abs(one - two)) ** 2 / 36, np.minimum(one, two))
    brink = mix(*BRINK, smooth(-.2, .8, -v / np.maximum(1, np.abs(out) + .5 * wide)))
    return dune(out + 1.2 * w.noise(11, 991 + salt, 2), BACK, APRON + 5 * w.noise(31, 981 + salt), brink) + .05 * w.noise(15, 961 + salt, 2)


def bars(isle):
    """Two rows of low sandbars, from each shore toward the channel in the middle of the bay, and two bars in the strait to
    Lantern Key, where sand lies up the cliff to the lighthouse. isle.bars is where they are, for they are no shore."""
    laid, isle.bars = [], np.zeros(isle.high.shape, bool)
    for box, rows, wades, runs, shore in (((-880, 520, -1640, -1180), BARS, WADES, RUNS, COMING), ((1940, 2640, -2600, -1900), FAR_BARS, [], FAR_RUNS, [])):
        w = Window(isle, *box); rise = np.full_like(w.x, -99); n17 = w.noise(17, 995, 2)
        for points in shore:
            t, u, edge, line = lead(w, points, 2.2, 14, .6, .5, down=False); there = smooth(0, 9, t); laid.append(line[::2])
            w.paint(smooth(1.6, -1, np.abs(u) - 1.9 + .8 * n17) * there * .6, [.36, .30, .215], loose=.1); w.paint(smooth(4, 0, np.abs(u) - 2 + n17) * there, growth=0, wear=.6)
        for k, row in enumerate(rows): rise = np.maximum(rise, bar(w, *row, k))
        for k, points in enumerate(wades):
            far = np.abs(beside(w, curve(points), 58)[1]) - 6 + 4 * w.noise(29, 941 + k, 3); rise = np.maximum(rise, np.where(far < 45, WADE + .07 * w.noise(36, 931 + k, 2) + np.minimum(0, dune(far, .1, 12 + 5 * w.noise(40, 921 + k), .2)), -99))
        for k, points in enumerate(runs):
            line = curve([q[:2] for q in points]); s, u = beside(w, line, 58); top = np.interp(s, [np.hypot(*(line - q[:2]).T).argmin() for q in points], [q[2] for q in points]) + .14 * w.noise(14, 904 + k, 2); far = np.abs(u) - 8 + 3.5 * w.noise(26, 911 + k, 3); laid.append(line[::2])
            w.h = np.where(far < 45, np.maximum(w.h, top - .07 * np.maximum(0, far) - .2 * np.maximum(0, far - 24)), w.h).astype('f4')
            # Inland it thins out between the mud and the grass. The little wear on all of it keeps the rocks away.
            sand = smooth(7, -3, far + 5 * n17 + 3 * w.noise(6, 903) + 9 * smooth(75, 5, s) - 6 * smooth(70, 120, s)) * smooth(0, 22, s + 6 * n17)
            w.paint(sand, [.66, .575, .43], SAND, growth=0, moisture=.9, loose=.2); w.paint(smooth(3, -2, far), wear=.06); w.paint(smooth(6, 2, np.abs(u) + n17), wear=.3)
        lift = .5 * (rise - w.h + np.sqrt((rise - w.h) ** 2 + .25)) * smooth(-3, -1, rise - w.h); w.h = (w.h + lift).astype('f4'); isle.bars[w.fine] = lift > .02
        w.paint(smooth(-1, .5, rise - w.h + .8), [.72, .635, .47], SAND, growth=0, moisture=.95, loose=.15)
        w.store()
    # Sand that the wind piled up against the cliff. The old bar beside it is sand as well, without an edge in the middle.
    low = smooth(1.2, .8, w.h) * smooth(-3, -2, w.h) * smooth(2385, 2365, w.x); w.paint(low, [.80, .69, .50], SAND, growth=0, moisture=.95, loose=.2)
    line = curve([q[:2] for q in HEAP]); s, u = beside(w, line, 59); top = np.interp(s, [np.hypot(*(line - q[:2]).T).argmin() for q in HEAP], [q[2] for q in HEAP]); far = np.abs(u) + 7 * w.noise(38, 906, 2) + 1.5 * w.noise(11, 907)
    heap = top + .25 * w.noise(23, 908) - .5 * soft(far - np.interp(s, [0, len(line)], [17, 9])) * smooth(-1, 4, top) - .1 * np.maximum(0, far - 17); heap = np.where(np.abs(u) < 58, heap, -99)
    w.paint(smooth(-.5, .3, heap - w.h) * smooth(0, 6, len(line) - s), [.82, .70, .50], SAND, growth=0, loose=.3); w.h = np.maximum(w.h, heap).astype('f4')
    w.store(); return laid
