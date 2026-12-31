"""The lava tube of The Cauldron, from the outer slope of the volcano down to the
cinders inside, and the cave that leads into it from the foot of the waterfall.

Run python3 tools/landmarks/lava.py. X runs uphill from the crater to the outer
mouth. A piece of the roof fell in below the upper mouth.
"""
from tunnel import *

DARK_LAVA, CINDER = (0.72, 0.71, 0.71), (0.74, 0.62, 0.55)
SILT = (0.50, 0.42, 0.34)
YAW = 0.95  # As it stands on the map, see Landmarks.cs
GORGE = tuple(0.4 * c for c in DARK_LAVA)
GORGE_WALL = (0.17, 0.16, 0.155)
# Where the roof fell in, how wide the hole is, and how far in the roof of the cave begins.
FALL, WELL, CAVE = 112.0, 5.2, 14.7
# A lip that stays under the ground behind the edge of the hole: how high it lies, how far past the edge.
SUNK = np.array([-0.50, -0.70, -1.20, -1.80]), np.array([-0.20, 0.05, 0.40, 1.00])


def tube(kit):
    line = curve([(-162, 0), (-134, 1), (-100, 13), (-52, 24), (0, 7), (46, -15), (88, -11), (126, 1), (162, 0)])
    way = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])
    s = way / way[-1]
    wide = 5.0 + 0.75 * noise(np.stack([way, 0 * way], -1), 46, 3, 2)
    high = 6.6 + 0.7 * noise(np.stack([way, 0 * way], -1), 38, 8, 2)
    # Level below the fallen roof, then steadily down to the cinders. Only the bend
    # counts: both ends take their heights from the ground.
    first, last = 53.3, 104.0
    fall = np.interp(way, [0, 32, way[-1] - 72, way[-1] - 34, way[-1]], [first, first + 4.6, last - 1.2, last - 0.6, last])
    fall = np.convolve(np.pad(fall, 6, mode="edge"), np.ones(13) / 13, "valid")
    rise = (fall - (first + (last - first) * s)) * smooth(0, 6, way) * smooth(0, 6, way[-1] - way)
    middle = np.argmin(np.abs(line[:, 0] - FALL))
    wide = wide + 0.9 * np.exp(-((way - way[middle]) / 9) ** 2)
    high = high + 1.0 * np.exp(-((way - way[middle]) / 9) ** 2)
    line = np.column_stack([line, rise, wide.clip(4.1, 6.2), high.clip(5.6, 8.0), np.full(len(way), 0.74)])
    heap = line[middle, :2] + (0.4, -1.6)

    def relief(way, side, plan):
        """Ropy lava with a gutter along each wall, and the heap below the hole."""
        edge = np.abs(side)
        # Ropes bend downhill in the middle of the flow.
        bow = way + 2.6 * side ** 2
        rope = 0.055 * np.sin(bow * 2 * np.pi / 2.3 + 2.5 * noise(plan, 5, 2)) * smooth(0.75, 0.35, edge)
        flow = 0.12 * noise(plan, 6.5, 4, 2) + 0.05 * noise(plan, 1.4, 6, 2)
        gutter = -0.16 * np.exp(-((edge - 0.80) / 0.07) ** 2) + 0.42 * smooth(0.86, 1.0, edge)
        r = np.linalg.norm((plan - heap) * (0.85, 1.0), axis=-1)
        pile = 1.15 * smooth(8.0, 0.0, r + 0.4 * noise(plan, 4.0, 9, 2)) + 0.05 * smooth(7, 4, r) * noise(plan, 1.3, 12, 2)
        return rope + flow + gutter + pile
    return Bore(kit, "tube", line, HILL, HILL, relief), middle, heap


def cave(kit):
    """The older flow below: in beside the waterfall, on through the dark, and up into the tube."""
    line = curve([(202.9, 6.7), (195.6, 2.1), (190.5, -3.5), (185.2, -9.5), (178.6, -19.0), (170.5, -30.5), (156.2, -42.9), (135.2, -49.9), (108.8, -50.7), (81.5, -46.0), (57.3, -38.5), (41.3, -28.3), (30.7, -10.3)])
    way = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])
    wide = 5.0 + 0.6 * noise(np.stack([way, 0 * way], -1), 34, 23, 2)
    high = 6.5 + 0.6 * noise(np.stack([way, 0 * way], -1), 30, 28, 2)
    # Halfway in the roof lifts over a wide dark hall.
    hall = np.exp(-((way - 0.47 * way[-1]) / 13) ** 2)
    wide, high = wide + 2.6 * hall, high + 2.2 * hall
    # Level past the falling water, then up. Both ends take their heights from the ground.
    # The tube comes down past the junction, so the last metres go down with it.
    first, last = 77.9, 90.9
    climb = np.interp(way, [0, 34, way[-1] - 21, way[-1] - 12, way[-1]], [first, first + 0.3, last + 1.5, last + 1.25, last]) + 0.5 * np.sin(way / 9.5) * smooth(30, 60, way) * smooth(way[-1] - 14, way[-1] - 40, way)
    climb = np.convolve(np.pad(climb, 5, mode="edge"), np.ones(11) / 11, "valid")
    rise = (climb - (first + (last - first) * way / way[-1])) * smooth(0, 6, way) * smooth(0, 6, way[-1] - way)
    line = np.column_stack([line, rise, wide.clip(4.4, 8.0) - 0.7 * smooth(12, 2, way), high.clip(5.8, 9.2), np.full(len(way), 0.72)])

    def relief(way, side, plan):
        """Mud that the river left, with two ruts in it, higher along the walls. In front of the
        cut it stays under the ground."""
        edge = np.abs(side)
        mud = 0.10 * noise(plan, 5, 31, 2) + 0.03 * noise(plan, 1.1, 33, 2)
        ruts = -0.09 * np.exp(-((edge - 0.24 - 0.05 * noise(np.stack([way, 0 * way], -1), 12, 35)) / 0.075) ** 2) * smooth(-0.5, 0.4, noise(plan, 9, 37, 2))
        return mud + ruts + 0.45 * smooth(0.80, 1.0, edge) * smooth(10.0, 13.5, way) - 0.3 * smooth(9.4, 7.5, way)
    return Bore(kit, "cave", line, HILL, JOINED, relief)


def crust(way, m, p):
    """How far the rock stands back from the smooth bore."""
    q = p * (0.8, 1.5, 0.8)
    lump = 0.24 * noise(np.stack([q[..., 0] + 0.5 * q[..., 1], q[..., 2] - 0.4 * q[..., 1]], -1), 2.6, 5, 4)
    # Benches mark how high the lava stood, dripping where it sank.
    y = p[..., 1]
    drip = 0.10 * noise(np.stack([way + 0 * y, 0 * y], -1), 0.7, 3, 2)
    bench = sum(d * smooth(0.35, 0.0, np.abs(y - h - drip)) * smooth(-0.6, 0.3, noise(np.stack([way + 0 * y, 0 * y + h], -1), 9, 6, 2)) for h, d in ((0.95, 0.30), (1.75, 0.22), (2.6, 0.16)))
    roof = 0.20 * smooth(3.6, 5.2, y) * noise(p[..., [0, 2]], 1.1, 8, 3)
    return lump - bench + roof


class Fall:
    """The hole in the roof, ragged and a little wider below."""
    def __init__(self, at):
        self.at = np.asarray(at)

    def radius(self, a, y):
        c = np.stack([np.cos(a) * 2.4 + 0.22 * y, np.sin(a) * 2.4 - 0.17 * y], -1)
        return WELL + 0.75 * noise(c, 1.5, 14, 3) + 0.05 * (12 - y).clip(0, 9)

    def room(self, p):
        d = np.asarray(p)[..., [0, 2]] - self.at
        return np.minimum(self.radius(np.arctan2(d[..., 1], d[..., 0]), p[..., 1]) - np.linalg.norm(d, axis=-1), p[..., 1] - 3.5)


def well(kit, bore, fall):
    """The walls of the hole up to the ground, with a lip that lies on it."""
    a = np.linspace(0, 2 * np.pi, 73)
    y = np.concatenate([np.arange(4.4, 30, 0.45), [TALL - 0.30, TALL + 0.10, TALL + 0.14, TALL - 0.45]])
    # The crust overhangs the wall a little.
    out = np.concatenate([np.zeros(len(y) - 4), [-0.16, -0.10, 0.9, 2.2]])
    A, V = np.meshgrid(a, y, indexing="ij")
    seen = np.where(V > FIXED, 12.0, V)
    r = fall.radius(A, seen) + out + 0.16 * noise(np.stack([A * 5, seen * 1.2], -1), 0.8, 21, 3) * (V < FIXED) + 0.6 * (out > 1) * noise(np.stack([A * 5, seen], -1), 1.1, 22)
    points = np.stack([fall.at[0] + r * np.cos(A), V, fall.at[1] + r * np.sin(A)], -1)
    keep = np.where(V < 20, -bore.room(np.stack([points[..., 0], V, points[..., 2]], -1)) + 0.12, 1.0)
    if inward(points[:, :8], np.array((fall.at[0], 6.0, fall.at[1]))) is None:
        points, keep = points[:, ::-1], keep[:, ::-1]
    kit.skin(points, keep, 0.0, points[..., [0, 1]], back=False)


def brow(kit, bore, way, outward, wide, seed, sunk=False):
    """The rock face around a mouth. It leans back and ends on the ground above, which its lip covers.
    A sunk one goes into the ground a metre behind the way, before the next rise."""
    origin, turn = bore.frame(way, turn=0 if outward > 0 else np.pi)
    section = bore.at(bore.row(way))
    half, high, rise = section[3], section[4], section[4] * section[5]
    with kit.at((origin[0], 0, origin[2]), turn):
        x = np.linspace(-wide / 2, wide / 2, int(wide / 0.26))
        y = np.concatenate([np.arange(-1.2, 13, 0.26), TALL + (SUNK[0] if sunk else np.array([-0.35, 0.12, 0.16, -0.45]))])
        back = np.concatenate([np.zeros(len(y) - 4), [0.75, 0.6, -0.9, -2.4]])
        X_, Y_ = np.meshgrid(x, y, indexing="ij")
        seen = np.where(Y_ > FIXED, 8.0, Y_)
        a, b = X_ / half, (seen - high + rise) / rise
        k = np.sqrt(a * a + b * b)
        room = np.where(seen < high - rise, half - np.abs(X_), (1 - k) * min(half, rise))
        q = np.stack([X_, seen], -1)
        ragged = 0.35 * noise(q, 1.4, seed, 3)
        depth = 0.75 * noise(q, 3.2, seed + 1, 4) - 0.10 * seen.clip(0, 9) + back + 0.8 * smooth(2.2, 0.2, -room) * 0.5
        points = np.stack([X_, Y_, depth - 0.3], -1)
        if sunk:
            points[:, -4:, 2] = -1.1 - 0.4 * SUNK[1]
        keep = np.where(Y_ > FIXED, 1.0, -room + ragged * smooth(-0.6, 0.6, -room) + 0.12)
        if lean(points[:, :20].reshape(-1, 3), grid(len(x), 20))[:, 2].sum() < 0:
            points, keep = points[:, ::-1], keep[:, ::-1]
        kit.skin(points, keep, 0.5, points[..., :2])


def gully(kit, bore, first, last, seed, sunk=False):
    """Broken rock on both sides of the way to a mouth, spread over the ground above or sunk into it."""
    way = np.linspace(first, last, int(abs(last - first) / 0.4) + 2)
    lip = SUNK[0] if sunk else np.array([-0.35, 0.10, 0.22, 0.10, -0.5])
    y = np.concatenate([np.arange(-0.3, 17, 0.5), TALL + lip])
    out = np.concatenate([(0 if sunk else 0.03) * np.arange(len(y) - len(lip)), 0.32 + SUNK[1] if sunk else [0.02, 0.08, 0.7, 1.6, 2.8]])
    W, V = np.meshgrid(way, y, indexing="ij")
    half = bore.at(bore.row(way))[:, 3:4]
    seen = np.where(V > FIXED, 9.0, V)
    for side in (-1, 1):
        # The rows of a sunk one end where the ground is low, one on top of the other.
        rough = 0 if sunk else 0.26 * noise(np.stack([W, seen * 1.3 + 40 * side], -1), 1.6, seed, 4) + 0.7 * (out > 1.2) * noise(np.stack([W, out + 0 * W], -1), 1.5, seed + 3, 2)
        p = bore.plan(bore.row(W), side * (half + out + 0.18 + rough))
        points = np.stack([p[..., 0], V, p[..., 1]], -1)
        c = bore.plan(bore.row(way), 0 * way)
        toward = np.stack([c[:, 0], np.full(len(way), 3.0), c[:, 1]], 1)[:, None]
        if inward(points[:, :12], toward) is None:
            points = points[:, ::-1]
        kit.skin(points, 1.0, 0.0, np.stack([W, V + out], -1), back=False)


def pillar(kit, tall, seed):
    """One column of basalt, broken off at both ends, its top on the ground."""
    rng = np.random.default_rng(seed)
    n = rng.integers(5, 8)
    a = 2 * np.pi * (np.arange(n) + rng.uniform(-0.22, 0.22, n)) / n
    rim = (0.42 * rng.uniform(0.9, 1.12, n))[:, None] * np.stack([np.cos(a), np.sin(a)], 1)
    slant = rng.normal(0, 0.16, (2, 2))
    ends = [rim @ slant[0] - tall, rim @ slant[1]]

    def show(points, f, uv, age):
        out = (lean(points, f) * (points - (0, -tall / 2, 0))).sum()
        kit.add(points, f if out > 0 else f[:, ::-1], uv, age=age)
    for i in range(n):
        j = (i + 1) % n
        side = np.stack([rim[i], (rim[i] + rim[j]) / 2, rim[j]])
        y = np.array([[e[i], (e[i] + e[j]) / 2, e[j]] for e in ends])
        points = np.stack([np.broadcast_to(side[:, 0], y.shape), y, np.broadcast_to(side[:, 1], y.shape)], -1)
        wide = np.linalg.norm(rim[j] - rim[i])
        # Dark where the next column begins.
        show(points.reshape(-1, 3), grid(2, 3), np.stack([np.broadcast_to((0, wide / 2, wide), y.shape), y + 0.37 * i], -1).reshape(-1, 2), np.tile([0.85, 0, 0.85], 2))
    for y, turn in ((ends[1], 1), (ends[0], -1)):
        points = np.vstack([np.stack([rim[:, 0], y, rim[:, 1]], 1), (0, y.mean() + 0.06 * turn, 0)])
        show(points, np.stack([np.arange(n), (np.arange(n) + 1) % n, np.full(n, n)], 1), points[:, [0, 2]], 0)


def pipes(kit, bore, first, last):
    """Broken columns around a mouth in a sheer wall: a row of stumps up each side of the cut, and
    over the mouth the ones that lost their foot."""
    rng = np.random.default_rng(91)
    whole = 14.0
    for k in range(3):
        for name, tall in (("pillar", whole), ("stub", (1.7, 2.5, 3.3)[k])):
            kit.part(f"{name}{k}", 260, RIGID)
            kit.use(BASALT, 0, GORGE_WALL)
            pillar(kit, tall, 95 + k + 3 * (tall < whole))
    half = bore.at(bore.row(last))[3]
    for off in (0.66, 1.24):
        for side in (-1, 1):
            # The wall begins earlier on the one side. It climbs two metres from column to column,
            # and each has to reach up to where the next one stands, or one looks into the hill.
            for s in np.arange(first - 0.7 * (1 + side), last + 0.9, 0.6):
                climbs = s < last - 1.2
                p = bore.plan(bore.row(s + rng.uniform(-0.12, 0.12)), side * (bore.at(bore.row(s))[3] + off + rng.uniform(-0.08, 0.08)))
                kit.place(f"pillar{rng.integers(3)}", p[0], p[1], rng.uniform(0, 6), rng.uniform(0.95, 1.15), rng.uniform(*((1.3, 2.3) if climbs else (0.05, 0.75))))
        for u in np.arange(-half - 0.2, half + 0.3, 0.6):
            p = bore.plan(bore.row(last + off - 0.6), u + rng.uniform(-0.1, 0.1))
            kit.place(f"stub{min(2, int(3.4 * (u / half) ** 2 + rng.uniform(0, 1)))}", p[0], p[1], rng.uniform(0, 6), rng.uniform(0.95, 1.15), rng.uniform(0.05, 0.45))


def icicles(kit, bore, gaps):
    """Drips that froze on the roof, which ends well inside the bore."""
    rng = np.random.default_rng(3)
    for i in range(380):
        s = rng.uniform(28, bore.way[-1] - 33)
        row = bore.row(s)
        section = bore.at(row)
        a = rng.normal(0, 0.42)
        if abs(a) > 1.1:
            continue
        u, v = section[3] * np.sin(a), section[4] * (1 - section[5]) + section[4] * section[5] * np.cos(a)
        x, z = bore.plan(row, u)
        if max(g.room(np.array((x, 7.0, z))) for g in gaps) > -0.8:
            continue
        long = rng.uniform(0.12, 0.34) * (1.7 if rng.uniform() < 0.12 else 1)
        r = 0.035 + 0.12 * long
        with kit.at((x, v + 0.42, z), np.stack([X, -Y, -Z])):
            kit.lathe([(r * 1.7, 0.0), (r, 0.30), (r * 0.55, 0.30 + long * 0.6), (0.004, 0.30 + long)], 5, crease=80)


def daylight(fall, gain=7.0):
    """Light that falls through the hole, which stands ten metres higher in the hill
    than where the tracer sees it."""
    def glow(p, n):
        out = 0.018 + 0.006 * n[:, 1]
        c = np.array((fall.at[0], 0, fall.at[1]))
        near = np.flatnonzero(np.linalg.norm((p - c)[:, [0, 2]], axis=1) < 16)
        k = np.arange(40)
        a, r = k * 2.39996, WELL * np.sqrt((k + 0.5) / 40)
        for x, z in zip(r * np.cos(a), r * np.sin(a)):
            d = c + (x, 15.0, z) - p[near]
            long = np.linalg.norm(d, axis=1)
            gate = p[near] + d * ((7.4 - p[near, 1]) / np.maximum(d[:, 1], 0.1))[:, None] - c
            clear = smooth(WELL + 0.6, WELL - 0.6, np.linalg.norm(gate[:, [0, 2]], axis=1)) * (p[near, 1] < 7.4)
            out[near] += gain * clear * np.maximum(0, (n[near] * d).sum(1)) * d[:, 1] / (np.pi * long ** 4) * np.pi * WELL ** 2 / 40
        return out
    return glow


def lava():
    kit = Kit("lava", 31)
    bore, middle, heap = tube(kit)
    lower = cave(kit)
    fall = Fall(bore.line[middle, :2])
    low, high = 27.0, bore.way[-1] - 32.0
    print("cave", round(lower.way[-1], 1), "length", round(bore.way[-1], 1), "mouths", [np.round(bore.frame(s)[0], 1).tolist() for s in (low, high)], "hole", np.round(fall.at, 1))
    kit.part("walls", 0, LINED, chunk=30)
    kit.use(LAVA, 0.55, DARK_LAVA)
    lining(kit, bore, 0.75, [fall, lower], low - 0.8, high + 0.8, 0.30, rough=crust, walls=5, arch=16)
    lining(kit, lower, 0.75, [bore], CAVE - 0.8, None, 0.30, rough=crust, walls=5, arch=16)
    icicles(kit, bore, [fall])
    kit.part("floor", 0, FLOOR, chunk=30)
    kit.use(LAVA, 0.45, (0.74, 0.74, 0.76))
    floor(kit, bore)
    kit.use(LAVA, 0.5, SILT)
    # As far as the cut in the ground, whose edge lies open in front of the mouth.
    floor(kit, lower, [bore], under=0.62)
    kit.part("mouths", 0, CUTTING)
    kit.use(LAVA, 0.6, DARK_LAVA)
    well(kit, bore, fall)
    brow(kit, bore, low, -1, 17.0, 41)
    brow(kit, bore, high, 1, 17.0, 52)
    gully(kit, bore, 0.3, low + 0.3, 60)
    gully(kit, bore, high - 0.3, bore.way[-1] - 0.3, 70)
    # This mouth stands in a shaded gorge, which the tracer does not see. The ground around it is
    # a wall. A lip that lies on it would look like a door frame.
    kit.use(LAVA, 0.6, GORGE)
    brow(kit, lower, CAVE, -1, 13.0, 63, True)
    gully(kit, lower, 9.6, CAVE + 0.3, 80, True)
    pipes(kit, lower, 11.4, CAVE + 0.85)
    kit.holes.append((fall.at[0], fall.at[1], 1, 0, WELL + 1.0, WELL + 1.0, WELL + 1.0, 0.0))
    for way, a, b in ((bore, 0.6, low + 0.2), (bore, high - 0.2, bore.way[-1] - 0.6), (lower, 9.8, CAVE + 0.6)):
        for s in np.arange(a, b, 4.0):
            e = min(b, s + 4.0)
            p, q = way.plan(way.row(s), 0.0), way.plan(way.row(e), 0.0)
            d, m = unit(q - p), (p + q) / 2
            kit.holes.append((m[0], m[1], d[0], d[1], np.linalg.norm(q - p) / 2 + 0.15, way.at(way.row((s + e) / 2))[3] + 0.5, 0.0, 0.0))

    rng = np.random.default_rng(12)
    for k in range(4):
        # Blocks from the roof below ground, and the same rock above it.
        for name, seat in (("block", LINED), ("crag", RIGID)):
            kit.part(f"{name}{k}", 340, seat)
            kit.use(LAVA, (0.3, 0.8, 0.5, 0.95)[k], CINDER if k == 3 else DARK_LAVA)
            kit.rock((0, 0.14, 0), (0.95, 0.66, 0.78), 4, 110 + k, cuts=13, rough=0.12)
    for i in range(64):
        s = rng.uniform(4, bore.way[-1] - 4)
        half = bore.at(bore.row(s))[3]
        side = rng.choice((-1, 1)) * (half - abs(rng.normal(0, 0.35)) - 0.25)
        p = bore.plan(bore.row(s), side)
        kit.place(f"block{i % 4}", p[0], p[1], rng.uniform(0, 6), rng.uniform(0.25, 0.95), -0.05, 0.6)
    for i in range(44):
        s = rng.uniform(CAVE + 2, lower.way[-1] - 12)
        half = lower.at(lower.row(s))[3]
        p = lower.plan(lower.row(s), rng.choice((-1, 1)) * (half - abs(rng.normal(0, 0.35)) - 0.25))
        kit.place(f"block{i % 4}", p[0], p[1], rng.uniform(0, 6), rng.uniform(0.25, 0.9), -0.05, 0.6)
    for i in range(46):
        # The heap: big blocks on its far side, so that a line over it stays open.
        a, r = rng.uniform(0, 2 * np.pi), 5.2 * np.sqrt(rng.uniform(0.05, 1))
        big = r * np.sin(a) < -1.2
        kit.place(f"block{i % 4}", heap[0] + r * np.cos(a), heap[1] + r * np.sin(a), rng.uniform(0, 6), rng.uniform(0.5, 1.25) if big else rng.uniform(0.12, 0.26), -0.1, 0.7)
    # What fell from the walls of the gorge lies at their foot, and the river has rolled some of
    # it down its bed. The way in and the way out of the pool stay open.
    river = curve([(-760, -288), (-751, -291.6), (-735, -294.5), (-715, -296), (-695, -297.5), (-672, -301)])
    foot = curve([(-774, -262.5), (-768, -261), (-761, -262), (-754, -266), (-748, -273), (-741, -280), (-728, -283.5), (-705, -286)])
    clear = np.vstack([curve([(-742, -307.5), (-758, -304.5), (-768.5, -300.5), (-775.5, -296.6), (-782.5, -293.9)]), curve([(-756, -290.5), (-750, -296), (-744, -304)]), curve([(-742, -307.5), (-718, -311), (-690, -311.5), (-663, -316)])])
    laid = 0
    while laid < 34:
        line, wide = (river, 3.4) if laid < 19 else (foot, 1.0)
        at, size = line[rng.integers(len(line))] + rng.normal(0, wide, 2), rng.uniform(0.5, 1.5) * (1.9 if laid % 5 == 0 else 1)
        if np.hypot(*(clear - at).T).min() < 3.4 + size:
            continue
        x, z = at + (898, 136)
        kit.place(f"crag{laid % 3}", np.cos(YAW) * x - np.sin(YAW) * z, np.sin(YAW) * x + np.cos(YAW) * z, rng.uniform(0, 6), size, -0.2 * size, 0.5)
        laid += 1
    for i in range(110):
        if i < 34:
            a = rng.uniform(0, 2 * np.pi)
            p = fall.at + (WELL + 1.4 + abs(rng.normal(0, 1.3))) * np.array((np.cos(a), np.sin(a)))
        else:
            s = rng.uniform(-1, low + 4) if i % 2 else rng.uniform(high - 4, bore.way[-1] + 2)
            t = np.clip(s, 0, bore.way[-1])
            half = bore.at(bore.row(t))[3]
            p = bore.plan(bore.row(t), rng.choice((-1, 1)) * (half + 1.5 + abs(rng.normal(0, 1.5))))
        kit.place(f"crag{i % 4}", p[0], p[1], rng.uniform(0, 6), rng.uniform(0.3, 1.3) * (2.4 if i % 8 == 0 else 1), -0.12, 0.8)
    kit.bake(floor=-0.4, samples=256, bounces=2, albedo=0.22, ground=0.25, adapt=0.38, glow=daylight(fall))
    kit.write(0.05)


if __name__ == "__main__":
    lava()
