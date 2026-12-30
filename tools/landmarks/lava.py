"""The lava tube of The Cauldron, from the outer slope of the volcano down to the
cinders inside.

Run python3 tools/landmarks/lava.py. X runs uphill from the crater to the outer
mouth. A piece of the roof fell in below the upper mouth.
"""
from tunnel import *

DARK_LAVA, CINDER = (0.72, 0.71, 0.71), (0.74, 0.62, 0.55)
FALL, WELL = 112.0, 5.2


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


def brow(kit, bore, way, outward, wide, seed):
    """The rock face around a mouth. It leans back and ends on the ground above."""
    origin, turn = bore.frame(way, turn=0 if outward > 0 else np.pi)
    section = bore.at(bore.row(way))
    half, high, rise = section[3], section[4], section[4] * section[5]
    with kit.at((origin[0], 0, origin[2]), turn):
        x = np.linspace(-wide / 2, wide / 2, int(wide / 0.26))
        y = np.concatenate([np.arange(-1.2, 13, 0.26), [TALL - 0.35, TALL + 0.12, TALL + 0.16, TALL - 0.45]])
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
        keep = np.where(Y_ > FIXED, 1.0, -room + ragged * smooth(-0.6, 0.6, -room) + 0.12)
        if lean(points[:, :20].reshape(-1, 3), grid(len(x), 20))[:, 2].sum() < 0:
            points, keep = points[:, ::-1], keep[:, ::-1]
        kit.skin(points, keep, 0.5, points[..., :2])


def gully(kit, bore, first, last, seed):
    """Broken rock on both sides of the way to a mouth, spread over the ground above."""
    way = np.linspace(first, last, int(abs(last - first) / 0.4) + 2)
    y = np.concatenate([np.arange(-0.3, 17, 0.5), [TALL - 0.35, TALL + 0.10, TALL + 0.22, TALL + 0.10, TALL - 0.5]])
    out = np.concatenate([0.03 * np.arange(len(y) - 5), [0.02, 0.08, 0.7, 1.6, 2.8]])
    W, V = np.meshgrid(way, y, indexing="ij")
    half = bore.at(bore.row(way))[:, 3:4]
    seen = np.where(V > FIXED, 9.0, V)
    for side in (-1, 1):
        rough = 0.26 * noise(np.stack([W, seen * 1.3 + 40 * side], -1), 1.6, seed, 4) + 0.7 * (out > 1.2) * noise(np.stack([W, out + 0 * W], -1), 1.5, seed + 3, 2)
        p = bore.plan(bore.row(W), side * (half + out + 0.18 + rough))
        points = np.stack([p[..., 0], V, p[..., 1]], -1)
        c = bore.plan(bore.row(way), 0 * way)
        toward = np.stack([c[:, 0], np.full(len(way), 3.0), c[:, 1]], 1)[:, None]
        if inward(points[:, :12], toward) is None:
            points = points[:, ::-1]
        kit.skin(points, 1.0, 0.0, points[..., [0, 1]], back=False)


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
    fall = Fall(bore.line[middle, :2])
    low, high = 27.0, bore.way[-1] - 32.0
    print("length", round(bore.way[-1], 1), "mouths", [np.round(bore.frame(s)[0], 1).tolist() for s in (low, high)], "hole", np.round(fall.at, 1))
    kit.part("walls", 0, LINED, chunk=30)
    kit.use(LAVA, 0.55, DARK_LAVA)
    lining(kit, bore, 0.75, [fall], low - 0.8, high + 0.8, 0.30, rough=crust, walls=5, arch=16)
    icicles(kit, bore, [fall])
    kit.part("floor", 0, FLOOR, chunk=30)
    kit.use(LAVA, 0.45, (0.74, 0.74, 0.76))
    floor(kit, bore)
    kit.part("mouths", 0, CUTTING)
    kit.use(LAVA, 0.6, DARK_LAVA)
    well(kit, bore, fall)
    brow(kit, bore, low, -1, 17.0, 41)
    brow(kit, bore, high, 1, 17.0, 52)
    gully(kit, bore, 0.3, low + 0.3, 60)
    gully(kit, bore, high - 0.3, bore.way[-1] - 0.3, 70)
    kit.holes.append((fall.at[0], fall.at[1], 1, 0, WELL + 1.0, WELL + 1.0, WELL + 1.0, 0.0))
    for a, b in ((0.6, low + 0.2), (high - 0.2, bore.way[-1] - 0.6)):
        for s in np.arange(a, b, 4.0):
            e = min(b, s + 4.0)
            p, q = bore.plan(bore.row(s), 0.0), bore.plan(bore.row(e), 0.0)
            d, m = unit(q - p), (p + q) / 2
            kit.holes.append((m[0], m[1], d[0], d[1], np.linalg.norm(q - p) / 2 + 0.15, bore.at(bore.row((s + e) / 2))[3] + 0.5, 0.0, 0.0))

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
    for i in range(46):
        # The heap: big blocks on its far side, so that a line over it stays open.
        a, r = rng.uniform(0, 2 * np.pi), 5.2 * np.sqrt(rng.uniform(0.05, 1))
        big = r * np.sin(a) < -1.2
        kit.place(f"block{i % 4}", heap[0] + r * np.cos(a), heap[1] + r * np.sin(a), rng.uniform(0, 6), rng.uniform(0.5, 1.25) if big else rng.uniform(0.12, 0.26), -0.1, 0.7)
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
