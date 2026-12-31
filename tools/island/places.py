"""Places that people dug and built, laid on the finished island. bake.py calls them once the
tracks lie, so nothing here moves a track.

Everything here is x east and z south, as in the game, on windows of the two-metre grid.
Materials have four metres, so a mask is averaged on its way there."""
import numpy as np
from shape import CELL, HALF, N, OY, blur, mix, noise, smooth
SAND, TURF, LITTER, MUD, LAVA, STONE, SALT, GRAVEL = range(8)


class Window:
    """A part of the island to work on. Leave with store()."""

    def __init__(self, isle, west, east, north, south):
        self.isle = isle; i, j, k, l = (4 * round((v + HALF) / 8) for v in (west, east, north, south))
        self.fine, self.wide = (slice(k, l), slice(i, j)), (slice(k // 2, l // 2), slice(i // 2, j // 2))
        self.x, self.z = np.meshgrid(2. * np.arange(i, j) - HALF, 2. * np.arange(k, l) - HALF); self.x, self.z = self.x.astype('f4'), self.z.astype('f4')
        self.h, self.level = isle.high[self.fine].copy(), isle.stand[self.fine].copy()

    def noise(self, wave, seed, octaves=1, gain=.5): return noise(wave, seed, octaves, gain, self.x, OY - self.z)

    def coarse(self, mask):
        a = np.pad(mask, 1, 'edge'); a = a[:-2] + 2 * a[1:-1] + a[2:]; return ((a[:, :-2] + 2 * a[:, 1:-1] + a[:, 2:]) / 16)[::2, ::2]

    def wide_of(self, a):
        """A sheet of the wide grid on the fine one."""
        return np.repeat(np.repeat(a[self.wide], 2, 0), 2, 1)

    def paint(self, mask, colour=None, kind=None, **state):
        """Lay a colour, a material, or a value of the ground such as moisture over a mask."""
        m = np.clip(self.coarse(np.broadcast_to(mask, self.x.shape)), 0, 1).astype('f4'); isle, w = self.isle, self.wide
        if colour is not None: isle.tint[w] += (np.asarray(colour, 'f4') - isle.tint[w]) * m[..., None]
        if kind is not None: part = isle.share[(slice(None), *w)]; part *= 1 - m; part[kind] += m
        for name, value in state.items(): a = getattr(isle, name)[w]; a += (value - a) * m

    def store(self): self.isle.high[self.fine], self.isle.stand[self.fine] = self.h, self.level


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
    along, aside, near = np.zeros_like(w.x), np.full_like(w.x, 1e3), np.full_like(w.x, reach); west, north = w.x[0, 0], w.z[0, 0]; r = int(reach / 2) + 1
    for i, (a, b) in enumerate(zip(line, line[1:])):
        c, k = int((a[0] - west) / 2), int((a[1] - north) / 2); box = slice(max(0, k - r), k + r + 2), slice(max(0, c - r), c + r + 2); d = b - a
        px, pz = w.x[box] - a[0], w.z[box] - a[1]; t = np.clip((px * d[0] + pz * d[1]) / (d @ d), 0, 1); u, v = px - t * d[0], pz - t * d[1]; far = np.hypot(u, v)
        closer = far < near[box]; near[box] = np.where(closer, far, near[box]); along[box] = np.where(closer, i + t, along[box]); aside[box] = np.where(closer, np.where(d[0] * pz - d[1] * px < 0, -far, far), aside[box])
    return along, aside


def away(w, points):
    """Metres outside a closed outline, negative within."""
    line = curve(points, True); far = np.full_like(w.x, 1e6); inside = np.zeros(w.x.shape, bool)
    for a, b in zip(line, line[1:]):
        far = np.minimum(far, (w.x - a[0]) ** 2 + (w.z - a[1]) ** 2)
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
        x, y = (np.clip(from_ + m * sum(a * noise(wave, 401 + 40 * way + 10 * k + n, 2)[j, i] for n, (wave, a) in enumerate(((280, 125), (100, 72), (36, 30), (13, 10)))), 0, N - 1.01) for k, from_ in enumerate((i, j)))
        c, r = x.astype(int), y.astype(int); f, g = x - c, y - r
        for a, into in zip(layers, found): into += ((a[r, c] * (1 - f) + a[r, c + 1] * f) * (1 - g) + (a[r + 1, c] * (1 - f) + a[r + 1, c + 1] * f) * g) * part[way]
    for a, new in zip(layers, found): a[j, i] = new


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


def jump(at, up, high, top, down, end=None):
    """A take-off that steepens to its lip, a top that may rise to its end, and a slope to land on: metres along, then heights."""
    t, end = np.arange(0, up), end or high; ahead = up + top + np.array([0, 1.5, down - 4, down + 4])
    return at + np.r_[t, up, ahead], np.r_[high * (t / up) ** 1.6, high, end * np.array([1, .95, .14, 0])]


def profile(length):
    """What stands on the loop, by the metre."""
    y, s = np.zeros(length), np.arange(length)
    def add(shape): y[:] = np.maximum(y, np.interp(s, *shape, left=0, right=0))
    for shape in JUMPS: add(shape)
    first, count, wave, high = WHOOPS; part = (s >= first) & (s <= first + count * wave); y[part] += high * .5 * (1 - np.cos(2 * np.pi * (s[part] - first) / wave))
    return y


# A tabletop, both halves of a double with the filling that lets it be rolled, a step up to the terrace and a tabletop that comes down from it.
JUMPS = [jump(243, 12, 2.7, 16, 22, 3.6), jump(428, 11, 2.5, 1, 14), ([434, 442, 454, 459], [0, 1.5, 1.7, 0]), jump(440, 17, 2.9, 3, 30), jump(627, 12, 2.0, 12, 17), jump(740, 13, 2.4, 20, 23, 3.4)]
WHOOPS = 673, 8, 7., .62


# Climbs and roads: a line, half its width, its height at each point (None for the ground there) and how steep its sides are cut.
CLIMBS = [([(-262, 372), (-292, 371), (-322, 362), (-346, 344)], 5), ([(-286, 308), (-296, 278), (-305, 238), (-322, 186), (-340, 128)], 5), ([(-168, 288), (-174, 255), (-180, 212), (-185, 170), (-188, 134)], 5)]
HAUL = [(104, 214), (118, 250), (112, 292), (92, 330), (64, 364), (42, 388), (24, 408)]
HEAPS = [(-282, 486, 5.2, 21), (-236, 494, 3.6, 17), (-206, 486, 4.6, 16), (-120, 492, 3.4, 18), (-88, 487, 5.0, 17), (-52, 494, 3.2, 15), (30, 440, 4.4, 15), (-197, 420, 7.2, 14), (-292, 352, 3.4, 13)]


def lane(w, points, half, cut, fill, ragged=0, bow=1., ease=12):
    """Lead a way over the ground from its first point to its last, evenly or steeper towards the top, with sides that may be ragged."""
    line = curve(points); s, u = beside(w, line, 40); at = lambda q: w.h[int(round((q[1] - w.z[0, 0]) / 2)), int(round((q[0] - w.x[0, 0]) / 2))]
    a, b = at(line[0]), at(line[-1]); t = np.arange(len(line)); y = a + (b - a) * (t / t[-1]) ** bow
    if ease: y = np.pad(y, ease, 'edge'); y = even(even(y, ease // 2), ease // 2)[ease:-ease]
    off = np.maximum(0, np.abs(u) - half + ragged); lie = np.interp(s, t, y); w.h = np.where(np.abs(u) < 40, shelf(w.h, lie, off, cut, fill), w.h); return s, u, off


def pit(isle, tracks):
    w = Window(isle, -640, 200, 40, 640); x, z = w.x, w.z; n60, n30, n12, n90 = w.noise(60, 201, 2), w.noise(30, 202, 2), w.noise(12, 203, 2), w.noise(90, 204, 2); before = w.h.copy()
    road = np.full_like(x, 60.)
    for t in tracks:
        if np.any((abs(t[:, 0] + 140) < 340) & (abs(t[:, 1] - 340) < 300)): road = np.minimum(road, np.abs(beside(w, t[:, :2], 60)[1]))
    out = away(w, FLOOR); d = out + 5 * n60 + 1.8 * n30; foot = np.maximum(0, d)
    # The floor: level towards the plain, a terrace in the north and a hole for the water.
    terrace = smooth(328, 316, z + 3 * n30) * smooth(-196, -184, x) * smooth(4, -16, x)
    hole = np.hypot(x - POOL[0], (z - POOL[1]) / 1.45) + 4.5 * n30 + 2.5 * n12
    floor = 31 + 1.3 * smooth(476, 420, z) + 3.6 * terrace + .28 * n30 + .10 * n12 - 2.5 * smooth(30, 8, hole) + smooth(31, 22, hole) * (.2 * w.noise(14, 208) + .16 * w.noise(7, 205, 2))
    # The walls. In the northeast a face of rock over its scree carries the road. Elsewhere gravel has slid to its own
    # angle, with rock showing in short bands and what is left of a bench, neither at one height all the way.
    slide = lambda a, run, r: np.where(r < run, a * r * r / (2 * run), a * (r - run / 2)); rock = smooth(-120, -60, x + 14 * n60)
    first = 31 + 9 * n90; bench = 11 * smooth(-.5, .6, w.noise(110, 206)); over = np.maximum(0, foot - first - bench); band = smooth(-.1, .7, w.noise(70, 207, 2)) * (8 + 3 * n30)
    gravel = slide(.70, 18, np.minimum(foot, first)) + .10 * np.clip(foot - first, 0, bench) + .69 * over + band * smooth(0, 7, over) + .6 * band * smooth(30, 38, over + 8 * n60)
    talus = 20 + 7 * n60; face = np.maximum(0, foot - talus); crag = slide(.68, 14, np.minimum(foot, talus)) + 1.9 * np.minimum(face, 20) + 1.05 * np.maximum(0, face - 20) + 1.6 * n12 * smooth(2, 9, face)
    gravel += 1.7 * np.maximum(0, foot - 44 - 16 * n60 - 6 * n30) * smooth(-250, -330, x)
    wall = mix(gravel, crag, rock) + (.5 * n12 + .4 * np.abs(w.noise(7, 205, 2))) * smooth(3, 14, foot); wall += 60 * smooth(46, 20, road)
    aim = floor + wall; w.h = np.where(w.h > aim, aim, mix(w.h, floor, smooth(0, -16, d) * smooth(540, 485, z + 9 * n60)))
    # Spoil heaps, then the ways up and out.
    for a, b, high, wide in HEAPS:
        r = np.hypot(x - a, (z - b) * 1.25) / wide + .16 * n30 + .05 * n12; w.h = np.maximum(w.h, w.h + high * (np.clip(1.12 - r, 0, 1) ** 1.25))
    ways = [lane(w, line, half, 1.05 + .3 * n30, .62, 1.6 * n12 + 1.2 * n30, 1.25, 28) for line, half in CLIMBS]; ways.append(lane(w, HAUL, 4.5, .9, .62))
    # The loop.
    line = curve(LOOP, True); s, u = beside(w, line, 26); length = len(line); at = line - [x[0, 0], z[0, 0]]; way = w.h[(at[:, 1] / 2).round().astype(int), (at[:, 0] / 2).round().astype(int)]
    head = np.unwrap(np.arctan2(*np.gradient(line, axis=0).T[::-1])); bend = even(np.gradient(even(head, 4)), 5); lean = even(np.clip(bend / .03, -1, 1), 6)
    y = even(even(way, 9, True), 9, True) + profile(length); take = lambda a: np.interp(s, np.arange(length), a); tilt = take(lean); half = 4.6 + .9 * np.abs(tilt)
    berm = lambda q: np.clip((q + 2.5) / 8, 0, 1) ** 2.1
    lie = take(y) + 2.1 * (np.maximum(0, tilt) * berm(-u) + np.maximum(0, -tilt) * berm(u)) - .12; off = np.maximum(0, np.abs(u) - half)
    w.h = np.where(off < 20, shelf(w.h, lie, off, .5, .55), w.h).astype('f4'); w.line, w.bend, w.s, w.u, w.hole = line, bend, s, u, hole
    # What lies where. Gravel wherever something was dug, and grass that comes back on what lies still.
    fray = 34 * n90 + 22 * n30 + 11 * n12; plain = smooth(36, -26, out + fray * smooth(430, 480, z)) * smooth(556, 466, z + fray)
    dug = np.maximum(plain, smooth(.6, 3, before - w.h)); bare = dug * smooth(5, 13, road)
    w.paint(bare * .96, np.array([.40, .39, .372]), GRAVEL, growth=0, moisture=.12, loose=.35)
    w.paint(bare * smooth(.2, 1.1, n30 + .6 * n12) * .5, [.48, .46, .425]); w.paint(bare * smooth(.1, 1.2, n12 - .5 * n30) * .45, [.30, .29, .275])
    green = bare * smooth(.25, .9, n30 + .7 * n60 + .35 * n12) * smooth(1, 6, d + 14 * smooth(470, 486, z)) * .85; w.paint(green, [.31, .32, .17], TURF, growth=.4, moisture=.3)
    for _, u_, o in ways: w.paint(smooth(2.2, -.4, o - .6 * n12) * .7 * (np.abs(u_) < 40), [.285, .262, .23], None, wear=.6, growth=0)
    dirt = smooth(1.6, -.6, off - .5 * n12); spill = smooth(9, 0, off - 4 * n30) * .55; w.paint(np.maximum(dirt * .92, spill * bare), [.168, .15, .13], MUD, moisture=.42, loose=.8, growth=0); w.paint(smooth(3, .5, off - .5 * n12), wear=.42)
    puddled = w.noise(9, 209, 2)
    # Grass holds the sides of the jumps and the outside of the turns.
    built = take(even(profile(length) + 1.2 * np.abs(lean), 5)); side = smooth(.4, 1.6, built) * smooth(.8, 2.5, off) * smooth(11, 5, off)
    w.paint(side * smooth(-.5, .35, n12 + .5 * n30) * .9, [.27, .31, .13], TURF, growth=.55, moisture=.3, wear=0)
    w.paint(smooth(32, 12, hole + 5 * n12 + 5 * puddled), [.14, .122, .103], MUD, moisture=.45, loose=1.2, growth=.1); w.paint(smooth(21, 13, hole + 2 * n12) * smooth(-1, .3, -puddled) * .55, [.125, .106, .088], LITTER, moisture=1)
    w.level = np.where((hole < 26) & (w.h < 31), 30.45, w.level); w.store()
    # The end of a lap lies forty metres before its start, so that both have a gate of their own.
    return [line[:-40:2], *(curve(c)[::2] for c in [*(c for c, _ in CLIMBS), HAUL])]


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
# Where the lip lies, whether one jumps along the track or against it, the shape, and the side of the way round.
# Where tracks are open and fast the take-off is longer and flatter, and so is the landing.
LEAPS = [
    (1950, -551, -1, jump(-17, 17, 2.4, 12, 36), 1), (1825, -1066, -1, jump(-14, 14, 2.2, 10, 30), -1), (1967, -1453, -1, jump(-17, 17, 2.4, 12, 34), 1), (1127, 1791, 1, jump(-18, 18, 2.4, 12, 38), -1),
    (973, 1541, 1, jump(-15, 15, 1.9, 9, 36), -1), (1496, 2024, 1, jump(-15, 15, 2.2, 10, 34), -1), (612, -1620, -1, jump(-18, 18, 2.5, 13, 38), 1), (1132, -1842, -1, jump(-16, 16, 2.3, 10, 38), 1),
    (236, -608, -1, jump(-13, 13, 2.1, 9, 30), -1), (182, -213, 1, jump(-12, 12, 2.0, 10, 24), 1), (-19, 1065, -1, jump(-13, 13, 2.0, 8, 30), -1), (-179, -906, 1, jump(-12, 12, 1.7, 7, 30), -1),
    (-1414, -541, -1, jump(-12, 12, 1.9, 9, 27), -1), (-723, -696, -1, jump(-9, 9, 1.8, 5, 20), 1), (-793, 2158, -1, jump(-13, 13, 2.1, 8, 30), 1), (-2023, 1618, -1, jump(-13, 13, 1.9, 7, 32), 1), (-911, 1058, -1, jump(-11, 11, 1.6, 4, 24), -1)]


def leaps(isle, tracks, drift):
    """A track that runs over the shoulder of a knoll. Wheels have worn a lip into its near side, the far side
    falls as a machine does, and those who would rather stay down have worn a way round its foot."""
    for n, (east, south, way, shape, by) in enumerate(LEAPS):
        lip = np.array([east, south]); line = min((t[:, :2] for t in tracks[:22]), key=lambda t: np.hypot(*(t - lip).T).min())[::way]; k = np.hypot(*(line - lip).T).argmin(); line = line[max(0, k - 55):k + 56]; k = np.hypot(*(line - lip).T).argmin()
        w = Window(isle, east - 136, east + 136, south - 136, south + 136); step = np.hypot(*np.diff(line, axis=0).T).mean(); s, u = beside(w, line, 44); s = (s - k) * step; u = u * -by
        big, mid, small = w.noise(38, 601 + 4 * n, 2), w.noise(17, 602 + 4 * n, 2), w.noise(6, 603 + 4 * n, 2); sand = smooth(.3, .6, w.wide_of(isle.share[SAND])); rock = smooth(.3, .6, w.wide_of(isle.share[LAVA] + isle.share[STONE]))
        # The far side of the track is the higher one, as on a knoll; towards the way round it runs out.
        lie = np.interp(s + .22 * u * smooth(3, 9, np.abs(u)) + 2.2 * mid * smooth(3, 8, np.abs(u)), *shape, left=0, right=0)
        crown = 1 + .085 * np.clip(u - 4, 0, 8) + .3 * big * smooth(5, 11, u); edge = smooth(-9.5, -4, u + 1.3 * mid) * smooth(28, 12, u + 5 * big + 2 * mid); body = lie * crown * edge
        body += (.35 * mid + (.16 + .3 * rock) * small) * (1 - sand) * smooth(0, 1.2, body) * smooth(4, 7, np.abs(u)); w.h += body
        # The way round, level across.
        bend = -13.5 * smooth(-58, -20, s) * smooth(64, 30, s) + 1.2 * big; at = np.interp(np.arange(-70, 71), (np.arange(len(line)) - k) * step, np.arange(len(line)))
        off = np.abs(u - bend); on = (off < 1.6) & (np.abs(s) < 74); t = np.round(s[on]).astype(int) + 75; level = np.bincount(t, w.h[on], 151) / np.maximum(1, np.bincount(t, minlength=151)); seen = np.bincount(t, minlength=151) > 0
        level = even(even(np.interp(np.arange(151), np.flatnonzero(seen), level[seen]), 5), 5); there = smooth(-60, -44, s) * smooth(66, 50, s) * (np.abs(u) < 40)
        w.h = mix(w.h, shelf(w.h, np.interp(s + 75, np.arange(151), level), np.maximum(0, off - 2.8), .45, .45), there * smooth(-3.5, -7, u))
        worn = np.maximum(smooth(4.6, 2.2, off + .9 * small) * there * .75, smooth(5, 2.6, np.abs(u) + .9 * mid) * smooth(-24, -10, s) * smooth(50, 34, s)) * (1 - .9 * w.wide_of(drift))
        clear = smooth(9, 5, np.minimum(np.abs(u), off)) * smooth(-60, -44, s) * smooth(66, 50, s)
        # The earth that shows where nothing grows any more, on the take-off most of all.
        bare = np.maximum(smooth(4.6, 2.4, np.abs(u) + 1.1 * mid + .7 * small) * smooth(shape[0][0] - 9, shape[0][0] + 2, s + 3 * mid) * smooth(4, 0, s + mid), .62 * worn * smooth(-.7, .3, small + mid))
        soil = np.maximum(0, 1 - sand - rock); middle = w.x.shape[0] // 2, w.x.shape[1] // 2; cinder = w.wide_of(isle.share[LAVA])[middle] > w.wide_of(isle.share[STONE])[middle]
        w.paint(bare * soil * .9, [.345, .255, .165]); w.paint(bare * rock * .85, [.40, .325, .27] if cinder else [.83, .56, .40], GRAVEL if cinder else None); w.paint(bare * sand * .7, [.70, .55, .37])
        w.paint(worn, wear=1); w.paint(clear, growth=0); w.paint(sand * smooth(6, 3, np.abs(u)) * smooth(0, .5, lie), loose=.12); w.store()
