"""The hangar at Kite Field with a derelict aeroplane.

Run python3 tools/landmarks/kite.py. The hangar runs along Z and is open at both
ends. The way through lies on the side of -X, the aeroplane stands on the other.
"""
from calloway import banks
from house import *

LONG, HALF, HIGH, FOOT = 45.0, 12.0, 8.0, 0.55
ZINC, FADED, YELLOW = np.array((0.52, 0.53, 0.53)), np.array((0.36, 0.17, 0.13)), np.array((0.66, 0.43, 0.075))

DRUM = [(0, 0), (0.292, 0), (0.292, 0.28), (0.302, 0.29), (0.292, 0.30), (0.292, 0.58), (0.302, 0.59), (0.292, 0.60), (0.292, 0.88), (0.275, 0.88), (0.27, 0.855), (0, 0.855)]


def arch(t, inset=0.0):
    """A point on the roof at a share of the way over it, and the way out."""
    a = np.pi * (1 - np.asarray(t, "f8"))
    n = np.stack([np.cos(a) / HALF, np.sin(a) / HIGH, 0 * a], -1)
    n = unit(n)
    return np.stack([HALF * np.cos(a), FOOT + HIGH * np.sin(a), 0 * a], -1) - n * inset, n


def trusses(kit):
    """Riveted arches with a zigzag of light bars, and the purlins across them."""
    rng = np.random.default_rng(2)
    angle = [(-0.04, -0.035), (0.04, -0.035), (0.04, 0.035), (-0.04, 0.035)]
    for i, z in enumerate(np.linspace(-LONG / 2 + 0.4, LONG / 2 - 0.4, 9)):
        kit.part(f"truss{i // 3}")
        kit.use(PAINT, 0.62, np.array((0.20, 0.235, 0.215)))
        t = np.linspace(0, 1, 21)
        for inset in (0.16, 0.62):
            p, n = arch(t, inset)
            kit.bar(p + (0, 0, z), angle, n)
        # Webs meet the chords in turn.
        t = np.linspace(0.005, 0.995, 45)
        a, n = arch(t, 0.18)
        b, _ = arch(t, 0.60)
        kit.use(STEEL, 0.5)
        for k in range(44):
            p, q = (a[k], b[k + 1]) if k % 2 == 0 else (b[k], a[k + 1])
            kit.bar([p + (0, 0, z), q + (0, 0, z)], [(-0.018, -0.018), (0.018, -0.018), (0.018, 0.018), (-0.018, 0.018)], Z, caps=False)
        for s in (-1, 1):
            kit.use(CEMENT, 0.8, (0.50, 0.49, 0.46))
            kit.box((s * (HALF - 0.35), 0.1, z), (1.25, 1.1, 0.75), bevel=0.04)
            kit.use(STEEL, 0.7)
            kit.box((s * (HALF - 0.36), 0.68, z), (0.75, 0.06, 0.34), bevel=0.01)
            kit.solid((s * (HALF - 0.4), 0.4, z), (0.5, 0.5, 0.3), 0.08)
    kit.part("purlins")
    kit.use(STEEL, 0.55)
    for t in np.linspace(0.045, 0.955, 13):
        p, n = arch(t, 0.075)
        sag = rng.uniform(0, 0.05)
        z = np.linspace(-LONG / 2, LONG / 2, 9)
        kit.bar(np.stack([p[0] + 0 * z, p[1] - sag * np.sin(z * 0.8) ** 2, z], 1), [(-0.028, -0.055), (0.028, -0.055), (0.028, 0.055), (-0.028, 0.055)], n)


def sheeting(kit):
    """Curved sheets, five courses over the roof. The wind has had some of them."""
    rng = np.random.default_rng(9)
    courses = 6
    sheets = 30
    for i in range(sheets):
        kit.part(f"roof{i * 5 // sheets}")
        for c in range(courses):
            z0 = -LONG / 2 + i * LONG / sheets
            # More is gone near the ridge and at the windward end.
            gone = 0.05 + 0.12 * (c in (2, 3)) + 0.14 * (i > sheets - 6) + 0.10 * (i < 3)
            draw = rng.uniform()
            if draw < gone * 0.75:
                continue
            u = np.linspace(-0.02, LONG / sheets + 0.09, 9)
            t = np.linspace(c / courses - 0.004, (c + 1) / courses + 0.006, 12)
            U, T = np.meshgrid(u, t, indexing="ij")
            p, n = arch(T)
            lift = 0.008 * (i % 2) + 0.014 * (c % 2)
            along = (T - t[0]) / (t[-1] - t[0])
            # Low down old dents, higher up loose corners.
            dent = -0.07 * np.exp(-((U - rng.uniform(0, 1.5)) / 0.4) ** 2 - ((along - rng.uniform(0, 1)) / 0.16) ** 2) * (c in (0, 5)) * (rng.uniform() < 0.5)
            if draw < gone * 1.5:
                edge = along if c > 2 else 1 - along
                lift = lift + rng.uniform(0.25, 1.1) * smooth(0.35, 1, edge) ** 1.7 * (0.5 + 0.5 * U / u[-1])
            p = p + n * (lift + dent)[..., None] + np.stack([0 * U, 0 * U, U + z0], -1)
            metres = np.stack([U, along * 4.8 * (1 if c < 3 else -1)], -1) + rng.uniform(0, 40, 2)
            q = np.stack([z0 + U, 5.0 * (c + along)], -1)
            eaten = 0.62 + 0.55 * noise(q, 1.1, 4, 4) + 1.3 * np.minimum(along, 1 - along) * (rng.uniform() < 0.7) - 0.45 * (rng.uniform() < 0.18)
            if c in (0, 5):
                foot = along if c == 0 else 1 - along
                eaten = np.minimum(eaten, 0.9 * foot + 0.05 + 0.30 * noise(q, 0.5, 6, 3))
            red = rng.uniform() < 0.16
            kit.use(RIBBED, np.clip(rng.normal(0.52, 0.16), 0.2, 0.95), (FADED if red else ZINC) * rng.uniform(0.82, 1.14))
            kit.skin(p, eaten, 0.0016, metres)


def shell(kit):
    """What a machine runs into: the roof as flat boxes, and the footings."""
    t = np.linspace(0, 1, 11)
    p, _ = arch(t, 0.08)
    for a, b in zip(p[:-1], p[1:]):
        d = unit(b - a)
        with kit.at((a + b) / 2, np.stack([d, np.cross(Z, d), Z])):
            kit.solid((0, 0, 0), (np.linalg.norm(b - a) / 2, 0.02, LONG / 2 - 0.1), 0.07)


def ends(kit):
    """Rails for the doors, one door that still hangs and torn sheets above."""
    kit.part("ends")
    rng = np.random.default_rng(5)
    for e in (-1, 1):
        z = e * (LONG / 2 + 0.05)
        kit.use(PAINT, 0.66, np.array((0.20, 0.235, 0.215)))
        for y in (5.6, 6.25):
            w = HALF * np.sqrt(max(0, 1 - ((y - FOOT) / HIGH) ** 2)) - 0.05
            kit.bar([(-w, y, z), (w, y, z)], [(-0.05, -0.09), (0.05, -0.09), (0.05, 0.09), (-0.05, 0.09)], Y)
        w = 9.0
        for x in np.arange(-8.4, 8.5, 1.2):
            kit.bar([(x, 5.65, z), (x + 0.6, 6.2, z)], [(-0.018, -0.018), (0.018, -0.018), (0.018, 0.018), (-0.018, 0.018)], Z, caps=False)
            kit.bar([(x + 0.6, 6.2, z), (x + 1.2, 5.65, z)], [(-0.018, -0.018), (0.018, -0.018), (0.018, 0.018), (-0.018, 0.018)], Z, caps=False)
        # Boards of the gable above the rail.
        x = np.linspace(-9.0, 9.0, 70)
        y = np.linspace(6.15, HIGH + FOOT - 0.05, 11)
        X_, Y_ = np.meshgrid(x, y, indexing="ij")
        inside = FOOT + HIGH * np.sqrt(np.maximum(0, 1 - (X_ / HALF) ** 2)) - Y_ - 0.03
        torn = 0.35 + 0.8 * noise(np.stack([X_, Y_ * 0.4], -1), 1.7, 17 + e, 3)
        kit.use(RIBBED, 0.62, ZINC * 0.95)
        kit.skin(np.stack([X_, Y_, z + 0.05 * e + 0 * X_], -1), np.minimum(inside, torn), 0.0016, np.stack([X_, Y_], -1))
    # A door leaf on its last roller, another flat in the grass.
    def leaf(wear):
        kit.use(PAINT, wear, np.array((0.20, 0.235, 0.215)))
        for x in (-1.9, 0, 1.9):
            kit.box((x, 2.75, 0), (0.08, 5.5, 0.06), bevel=0.008)
        for y in (0.04, 1.9, 3.7, 5.46):
            kit.box((0, y, 0), (3.88, 0.08, 0.06), bevel=0.008)
        x, y = np.meshgrid(np.linspace(-1.95, 1.95, 18), np.linspace(0, 5.5, 24), indexing="ij")
        kit.use(RIBBED, wear, FADED)
        torn = 0.55 + 0.8 * noise(np.stack([x, y], -1), 1.2, 30, 4) + 0.4 * np.minimum(y, 1)
        kit.skin(np.stack([x, y, 0.045 + 0 * x], -1), torn, 0.0016, np.stack([x, y], -1))
    with kit.at((9.2, 0.0, LONG / 2 + 0.22), turned(Z, 0.035)):
        leaf(0.6)
        kit.solid((0, 2.7, 0), (1.9, 2.7, 0.03), 0.06)
    kit.part("leaf", 260)
    with kit.at((0, 0.07, 0), np.stack([X, -Z, Y]) @ turned(X, 0.02)):
        leaf(0.8)
    kit.place("leaf", 5.5, -LONG / 2 - 6.5, 0.5, lean=1.0)


def slab(kit):
    """The concrete floor in bays, some of them broken up by grass."""
    rng = np.random.default_rng(3)
    kit.part("bed", 260, DRAPED)
    x, z = np.meshgrid(np.linspace(-HALF + 0.42, HALF - 0.42, 13), np.linspace(-LONG / 2 - 2.58, LONG / 2 + 2.6, 25), indexing="ij")
    kit.use(CEMENT, 1.0, (0.30, 0.25, 0.18))
    kit.skin(np.stack([x, 0.022 + 0 * x, z], -1), 1.0, 0.0, np.stack([x, z], -1), back=False)
    kit.part("slab", 260, DRAPED, chunk=24)
    for i in range(8):
        for j in range(15):
            if rng.uniform() < 0.06:
                continue
            x0, z0 = -HALF + 0.4 + i * 2.9, -LONG / 2 - 2.6 + j * 3.36
            kit.use(CEMENT, rng.uniform(0.55, 1), np.array((0.50, 0.49, 0.45)) * rng.uniform(0.88, 1.08))
            u, v = np.meshgrid(np.linspace(0, 2.9, 9), np.linspace(0, 3.36, 10), indexing="ij")
            q = np.stack([u + x0, v + z0], -1)
            edge = np.minimum(np.minimum(u, 2.9 - u), np.minimum(v, 3.36 - v))
            crack = np.abs(noise(q, 2.3, 8, 3)) * 2.2 + 0.05
            tip = rng.normal(0, 0.0015, 2)
            y = 0.055 - 0.012 * smooth(0.10, 0.0, edge) + tip[0] * (u - 1.4) + tip[1] * (v - 1.7)
            p = np.stack([u + x0, y, v + z0], -1)
            uv = q
            if lean(p.reshape(-1, 3), grid(9, 10))[:, 1].sum() < 0:
                p, uv, crack = p[:, ::-1], uv[:, ::-1], crack[:, ::-1]
            kit.skin(p, crack, 0.0, uv, back=False)


def airfoil(n=9):
    """Upper and lower side of a wing as one loop from the tail over the top."""
    x = (1 - np.cos(np.linspace(0, np.pi, n))) / 2
    t = 0.60 * (0.2969 * np.sqrt(x) - 0.126 * x - 0.3516 * x ** 2 + 0.2843 * x ** 3 - 0.1015 * x ** 4)
    c = 0.16 * x * (1 - x)
    return np.concatenate([np.stack([x, c + t], 1)[::-1], np.stack([x, c - t * 0.75], 1)[1:]])


def surface(kit, root, tip, chords, thick, torn, seed, ribs=8, tint=YELLOW):
    """A wing or a tail plane of fabric over ribs. Chord points forward, to -Z."""
    root, tip = np.asarray(root, "f8"), np.asarray(tip, "f8")
    s = np.linspace(0, 1, max(12, int(np.linalg.norm(tip - root) / 0.13)))
    f = airfoil()
    span = tip - root
    up = unit(np.cross(Z, span) * np.sign(np.cross(Z, span)[1] if abs(np.cross(Z, span)[1]) > 1e-3 else 1))
    round_ = np.sqrt(np.clip(1 - ((s - 0.86) / 0.142).clip(0, 1) ** 2, 0.03, 1))
    c = mix(chords[0], chords[1], s) * round_
    base = root + span * s[:, None]
    # The fabric sinks between the ribs.
    sag = 1 - 0.13 * np.sin(np.pi * s * ribs) ** 2
    p = base[:, None] + Z * ((f[None, :, 0] - 0.35) * c[:, None])[..., None] + up * (f[None, :, 1] * thick * (c * sag)[:, None])[..., None]
    uv = np.stack(np.broadcast_arrays(s[:, None] * np.linalg.norm(span), f[None, :, 0] * chords[0] + (np.arange(len(f)) > len(f) // 2) * 2.3), -1)
    keep = torn + 0.95 * noise(uv, 0.8, seed, 3) + 0.35 * np.abs(np.sin(np.pi * s * ribs))[:, None] ** 0.5 * -1 + 0.35
    kit.use(PAINT, 0.20, tint)
    if inward(p, base[:, None] + up * 0) is not None:
        p, uv, keep = p[:, ::-1], uv[:, ::-1], keep[:, ::-1]
    kit.skin(p, keep, 0.002, uv)
    kit.use(WOOD, 0.45, (0.55, 0.47, 0.36))
    for k in range(ribs + 1):
        at = k / ribs * 0.985
        i = np.interp(at, s, np.arange(len(s)))
        q = base[int(i)] + (base[min(int(i) + 1, len(s) - 1)] - base[int(i)]) * (i % 1)
        cc = np.interp(at, s, c) * 0.97
        line = q + Z * ((f[:, :1] - 0.35) * cc) + up * (f[:, 1:] * thick * cc * 0.93)
        kit.bar(line, [(-0.006, -0.012), (0.006, -0.012), (0.006, 0.012), (-0.006, 0.012)], unit(np.gradient(line, axis=0))[:, [0, 2, 1]] * (1, 1, -1) + up * 1e-3, caps=False)
    for x in (0.18, 0.62):
        kit.bar([root + Z * (x - 0.35) * chords[0], root + span * 0.96 + Z * (x - 0.35) * chords[1]], [(-0.014, -0.045 * thick * 3), (0.014, -0.045 * thick * 3), (0.014, 0.045 * thick * 3), (-0.014, 0.045 * thick * 3)], up)


def inward(points, toward):
    flat = points.reshape(-1, 3)
    n = lean(flat, grid(*points.shape[:2])).reshape(points.shape)
    return points if ((toward - points) * n).sum() > 0 else None


def aeroplane(kit):
    """A small high wing machine, nose to -Z, on soft tyres and with one wing down."""
    kit.part("plane", 160)
    # Fuselage sections: z, half width, bottom, top, how square.
    shape = np.array([(-2.42, 0.10, 1.08, 1.27), (-2.40, 0.22, 0.98, 1.37), (-2.35, 0.27, 0.92, 1.42), (-2.25, 0.36, 0.84, 1.50), (-1.55, 0.40, 0.76, 1.56), (-1.40, 0.41, 0.74, 1.60), (-0.95, 0.42, 0.70, 1.98), (-0.55, 0.42, 0.68, 2.16),
                      (0.55, 0.42, 0.70, 2.14), (1.2, 0.36, 0.80, 1.92), (2.4, 0.22, 0.98, 1.66), (3.6, 0.10, 1.13, 1.48), (4.15, 0.035, 1.20, 1.42)])
    a = np.linspace(0, 2 * np.pi, 33)
    def section(z):
        w, lo, hi = (np.interp(z, shape[:, 0], shape[:, k]) for k in (1, 2, 3))
        c, s = np.cos(a), np.sin(a)
        e = 0.42
        return np.stack([np.multiply.outer(w, np.sign(c) * np.abs(c) ** e), (lo + hi)[:, None] / 2 + np.multiply.outer((hi - lo) / 2, np.sign(s) * np.abs(s) ** e), np.broadcast_to(z[:, None], (len(z), 33))], -1)
    for first, last, kind, tint, torn in ((-2.42, -1.45, PAINT, np.array((0.20, 0.21, 0.21)), 2.0), (-1.42, 4.15, PAINT, YELLOW, 0.42)):
        z = np.linspace(first, last, int((last - first) / 0.08) + 2)
        p = section(z)
        uv = np.stack(np.broadcast_arrays(z[:, None] + 8, np.cumsum(np.linalg.norm(np.diff(p, axis=1, prepend=p[:, :1]), axis=-1), 1)), -1)
        # Windows of the cabin and the screen are open frames.
        x, y = p[..., 0], p[..., 1]
        window = np.maximum(np.abs(p[..., 2] - np.clip(p[..., 2], -1.12, 0.35)) - 0.0, np.abs(y - 1.82) - 0.19)
        keep = torn + 0.75 * noise(uv, 0.75, 44, 4)
        if last > 0:
            keep = np.minimum(keep, np.where(np.abs(x) > 0.2, window - 0.005, 1) + 0.0)
            keep = np.where((p[..., 2] < -0.62) & (y > 1.66), np.minimum(keep, np.abs(x) - 0.36 + 0.2 * (y > 2.05)), keep)
        middle = np.stack([0 * z, section(z)[..., 1].mean(1), z], 1)[:, None]
        if inward(p, middle) is not None:
            p, uv, keep = p[:, ::-1], uv[:, ::-1], keep[:, ::-1]
        kit.use(kind, 0.45 if last < 0 else 0.20, tint)
        kit.skin(p, keep, 0.0025, uv)
    # The welded frame inside it.
    kit.use(PAINT, 0.6, np.array((0.16, 0.20, 0.18)))
    z = np.linspace(-1.4, 4.1, 9)
    corner = {(i, j): np.stack([i * 0.90 * np.interp(z, shape[:, 0], shape[:, 1]), np.interp(z, shape[:, 0], shape[:, 2 if j < 0 else 3]) - 0.045 * j, z], 1) for i in (-1, 1) for j in (-1, 1)}
    for line in corner.values():
        kit.tube(line, 0.013, 6, caps=False)
    for k in range(9):
        q = [corner[c][k] for c in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        for u, v in zip(q, q[1:] + q[:1]):
            kit.tube([u, v], 0.010, 5, caps=False)
        if k < 8:
            for i in (-1, 1):
                kit.tube([corner[i, -1 if k % 2 else 1][k], corner[i, 1 if k % 2 else -1][k + 1]], 0.009, 5, caps=False)
    # Four cylinders stick out of the cowl. The propeller lost half a blade.
    for s in (-1, 1):
        for z0 in (-2.02, -1.68):
            with kit.at((s * 0.36, 1.16, z0), np.stack([Y, X * s, Z]) if s < 0 else np.stack([-Y, X, Z])):
                kit.use(STEEL, 0.45)
                fins = [(0.10, -0.05)]
                for i in range(7):
                    fins += [(0.115, 0.028 * i), (0.115, 0.028 * i + 0.012), (0.085, 0.028 * i + 0.014), (0.085, 0.028 * i + 0.026)]
                kit.lathe(fins + [(0.10, 0.21), (0.0, 0.225)], 14)
        kit.tube([(s * 0.44, 1.05, -2.0), (s * 0.40, 0.86, -1.8), (s * 0.30, 0.72, -1.4)], 0.030, 7)
    with kit.at((0, 1.17, -2.35), np.stack([X, -Z, Y])):
        kit.use(PAINT, 0.5, YELLOW)
        kit.lathe([(0.13, -0.02), (0.13, 0.05), (0.10, 0.14), (0.04, 0.20), (0, 0.21)], 16)
    kit.use(WOOD, 0.35, (0.50, 0.38, 0.26))
    for s, long in ((1, 0.98), (-1, 0.55)):
        r = np.linspace(0.05, long, 12)
        d = np.array((0.45 * s, 0.89 * s, 0))
        side = np.array((0.89, -0.45, 0))
        w = 0.075 * np.sin(np.clip(r / 0.98, 0, 0.97) * np.pi) ** 0.45 + 0.012
        pitch = np.radians(52 - 34 * r)
        rows = [np.array((0, 1.17, -2.44)) + d * r[:, None] + (side * np.cos(pitch)[:, None] - Z * np.sin(pitch)[:, None] * s) * (w * k)[:, None] for k in (-1, 0, 1)]
        p = np.stack(rows, 1)
        kit.skin(p, 1.0, 0.022, np.stack(np.broadcast_arrays(np.linspace(0, 0.2, 3)[None], r[:, None]), -1))
    # Wings: the left one hangs on its strut with the tip on the floor.
    surface(kit, (0.40, 2.14, -0.10), (5.25, 2.40, -0.10), (1.60, 1.60), 0.75, 0.62, 51, 11)
    surface(kit, (-0.40, 2.10, -0.05), (-5.02, 0.24, 0.42), (1.60, 1.60), 0.75, 0.42, 52, 11)
    kit.use(PAINT, 0.5, YELLOW)
    for z in (-0.32, 0.42):
        kit.tube([(0.41, 0.80, -0.1), (2.75, 2.20, z)], 0.024, 7)
    kit.tube([(-0.41, 0.80, -0.1), (-1.7, 0.42, 0.7), (-2.6, 0.06, 1.0)], 0.024, 7)
    surface(kit, (0.05, 1.44, 3.62), (1.45, 1.44, 3.72), (0.95, 0.66), 0.40, 0.5, 53, 5)
    surface(kit, (-0.05, 1.44, 3.62), (-1.45, 1.38, 3.72), (0.95, 0.66), 0.40, 0.7, 54, 5)
    surface(kit, (0, 1.40, 3.85), (0.01, 2.42, 4.05), (1.05, 0.62), 0.35, 0.6, 55, 4, tint=YELLOW * 0.9)
    # Legs, wheels on flat tyres and the tail skid.
    for s in (-1, 1):
        kit.use(PAINT, 0.55, YELLOW)
        hub = np.array((s * 0.92, 0.25, -0.95))
        for q in ((s * 0.38, 0.74, -1.25), (s * 0.38, 0.72, -0.45)):
            kit.tube([q, hub], 0.022, 7)
        kit.tube([hub, (s * 0.05, 0.62, -0.95)], 0.018, 6)
        with kit.at(hub - (0, 0.03, 0), np.stack([Y, X * s, Z]) if s < 0 else np.stack([-Y, X, Z])):
            kit.use(PAINT, 0.05, (0.055, 0.055, 0.055))
            b = np.linspace(-np.pi, np.pi, 17)
            kit.lathe(np.stack([0.17 + 0.078 * np.cos(b), 0.085 * np.sin(b)], 1), 26, crease=80)
            kit.use(PAINT, 0.6, (0.34, 0.33, 0.30))
            kit.lathe([(0.0, -0.05), (0.06, -0.05), (0.12, -0.02), (0.14, 0.0), (0.12, 0.05), (0.05, 0.07), (0, 0.07)], 18)
    kit.use(STEEL, 0.6)
    kit.tube([(0, 1.20, 3.9), (0, 0.95, 4.15), (0, 0.86, 4.35)], 0.016, 6)
    # A trestle carries the tail.
    kit.use(WOOD, 0.8, (0.5, 0.45, 0.38))
    for z in (3.0, 3.5):
        for s in (-1, 1):
            kit.bar([(s * 0.45, 0.0, z), (s * 0.12, 1.0, z)], [(-0.035, -0.035), (0.035, -0.035), (0.035, 0.035), (-0.035, 0.035)], Z)
    kit.box((0, 1.03, 3.25), (0.40, 0.08, 0.75), bevel=0.01)
    kit.rod((0, 1.35, -2.1), (0, 1.35, 3.2), 0.40)
    kit.rod((0.5, 2.2, 0), (5.1, 2.4, 0), 0.10)
    kit.rod((-0.5, 2.1, 0), (-5.0, 0.35, 0.4), 0.10)
    kit.rod((-0.9, 0.3, -0.95), (0.9, 0.3, -0.95), 0.25)


def clutter(kit):
    """What people leave behind in a hangar."""
    kit.part("bench", 200)
    kit.use(WOOD, 0.6, (0.46, 0.38, 0.30))
    for i in range(4):
        kit.box((0, 0.90, -0.30 + 0.2 * i), (3.6, 0.05, 0.19), bevel=0.006)
    for x in (-1.6, 1.6):
        for z in (-0.3, 0.3):
            kit.box((x, 0.44, z), (0.09, 0.88, 0.09), bevel=0.006)
        kit.box((x, 0.25, 0), (0.05, 0.10, 0.6), bevel=0.006)
    kit.box((0, 0.28, 0), (3.4, 0.03, 0.6), bevel=0.004)
    kit.use(PAINT, 0.7, np.array((0.10, 0.18, 0.24)))
    kit.box((0.9, 1.02, -0.1), (0.62, 0.20, 0.26), bevel=0.015)
    kit.box((-1.0, 0.37, 0), (0.5, 0.15, 0.4), bevel=0.01)
    kit.use(STEEL, 0.55)
    kit.box((-1.2, 1.02, 0.18), (0.14, 0.16, 0.30), bevel=0.02)
    kit.tube([(-1.2, 1.04, 0.33), (-1.2, 1.04, 0.52)], 0.016, 6)
    kit.solid((0, 0.5, 0), (1.7, 0.42, 0.26), 0.07)
    kit.part("drum", 200)
    kit.use(PAINT, 0.7, np.array((0.36, 0.10, 0.06)))
    kit.lathe(DRUM, 22)
    kit.rod((0, 0.25, 0), (0, 0.63, 0), 0.27)
    kit.part("fallen_drum", 200)
    kit.use(PAINT, 0.8, np.array((0.12, 0.20, 0.22)))
    with kit.at((0, 0.29, -0.44), np.stack([X, Z, -Y])):
        kit.lathe(DRUM, 22)
    kit.rod((0, 0.29, -0.2), (0, 0.29, 0.2), 0.27)
    kit.part("tyre", 160)
    kit.use(PAINT, 0.04, (0.055, 0.055, 0.055))
    b = np.linspace(-np.pi, np.pi, 15)
    kit.lathe(np.stack([0.26 + 0.10 * np.cos(b), 0.10 + 0.095 * np.sin(b)], 1), 24, crease=80)
    kit.part("crate", 180)
    kit.use(WOOD, 0.75, (0.5, 0.45, 0.36))
    for s in (-1, 1):
        for i in range(4):
            kit.box((0, 0.10 + 0.18 * i, 0.40 * s), (1.2, 0.165, 0.025), bevel=0.004)
            kit.box((0.60 * s, 0.10 + 0.18 * i, 0), (0.025, 0.165, 0.78), bevel=0.004)
        for x in (-0.5, 0.5):
            kit.box((x, 0.37, 0.425 * s), (0.10, 0.74, 0.025), bevel=0.004)
    kit.box((0, 0.02, 0), (1.18, 0.03, 0.78), bevel=0.004)
    kit.solid((0, 0.37, 0), (0.54, 0.31, 0.34), 0.06)
    kit.part("fallen", 200)
    x, y = np.meshgrid(np.linspace(-0.75, 0.75, 34), np.linspace(-2.2, 2.2, 14), indexing="ij")
    kit.use(SHEET, 0.7, ZINC)
    curl = 0.05 + 0.05 * y ** 2 + 0.25 * smooth(0.8, 2.2, y) ** 2 + 0.016 * np.cos(x / 0.2 * 2 * np.pi)
    kit.skin(np.stack([x, curl, y], -1), 0.6 + 0.8 * noise(np.stack([x, y], -1), 1.0, 60, 3), 0.0016, np.stack([x, y], -1))
    # Boards along the strip, once white.
    kit.part("marker", 420)
    kit.use(WHITEWASH, 0.55, PALE)
    kit.box((0, 0.22, 0), (1.5, 0.05, 0.42), turned(X, 0.55), bevel=0.008)
    kit.use(WOOD, 0.8, (0.5, 0.45, 0.38))
    for x in (-0.55, 0.55):
        kit.box((x, 0.10, -0.06), (0.06, 0.42, 0.06), bevel=0.006)


def sock(kit):
    """The wind sock on its lattice mast. What is left of it hangs in ribbons."""
    kit.part("mast", 700)
    kit.use(PAINT, 0.5, PALE)
    kit.tube([(0, -0.4, 0), (0.02, 7.0, 0)], (0.06, 0.04), 10, solid=True)
    for i, y in enumerate((1.2, 3.0, 4.8)):
        kit.use(PAINT, 0.45, np.array((0.46, 0.09, 0.05)))
        kit.lathe([(0.066 - 0.004 * i, y), (0.066 - 0.004 * i, y + 0.9)], 10)
    kit.use(STEEL, 0.6)
    b = np.linspace(0, 2 * np.pi, 25)
    kit.tube(np.stack([0.42 * np.cos(b), 6.7 + 0.42 * np.sin(b), 0 * b + 0.18], 1), 0.014, 6, caps=False)
    kit.tube([(0, 7.0, 0), (0, 7.12, 0.18)], 0.014, 6)
    s, t = np.meshgrid(np.linspace(0, 1, 26), np.linspace(0, 2 * np.pi, 29), indexing="ij")
    r = 0.41 - 0.20 * s
    drop = 1.25 * s ** 1.6
    p = np.stack([r * np.cos(t), 6.7 - drop + r * np.sin(t) * (1 - 0.55 * s), 0.18 + 2.3 * s - 0.45 * s ** 2], -1)
    kit.use(PAINT, 0.12, np.array((0.62, 0.20, 0.05)))
    uv = np.stack([t * 0.4, s * 2.6], -1)
    kit.skin(p, 1.05 - 1.15 * s + 0.75 * noise(np.stack([t * 0.8, s * 0.6], -1), 0.35, 70, 3), 0.002, uv)


def kite():
    kit = Kit("kite", 41)
    trusses(kit)
    sheeting(kit)
    ends(kit)
    slab(kit)
    kit.part("purlins")
    shell(kit)
    aeroplane(kit)
    clutter(kit)
    sock(kit)
    kit.place("plane", 5.4, 3.0, 0.42, rise=0.05)
    kit.place("mast", -22, 26)
    kit.place("bench", 10.0, -13.0, np.pi / 2, rise=0.04)
    for x, z, r in ((10.3, -8.6, 0.2), (9.6, -8.2, 1.3), (10.2, -7.7, 2.6), (-10.4, 12.0, 0.9)):
        kit.place("drum", x, z, r, rise=0.04)
    kit.place("fallen_drum", 8.7, -6.7, 1.1, rise=0.04)
    kit.place("fallen_drum", -10.1, -15.5, 2.0, rise=0.04)
    for i, (x, z) in enumerate(((10.4, -17.2), (10.4, -17.2), (10.4, -17.2), (9.5, -16.6))):
        kit.place("tyre", x + 0.03 * i, z, i, rise=0.04 + (0.195 * i if i < 3 else 0))
    kit.place("crate", 10.0, 15.2, 0.15, rise=0.04)
    kit.place("crate", 10.2, 16.4, -0.2, rise=0.04)
    for x, z, r in ((-4.2, -9.0, 0.7), (2.6, 17.5, 2.2), (-16.5, 6.0, 1.0), (-19.0, -9.5, 2.9), (15.6, -18.0, 0.4), (17.0, 11.0, 1.9)):
        kit.place("fallen", x, z, r, rise=0.03, lean=1.0)
    # The strip passes the hangar on the side of -X.
    for i in range(12):
        for x in (-48, -78):
            kit.place("marker", x, -165 + 30 * i, np.pi / 2 if x < -60 else -np.pi / 2, lean=0.6)
    kit.part("drifts", 260, DRAPED, SOFT)
    banks(kit, [(((s * (HALF + 0.15), -LONG / 2 * s), (s * (HALF + 0.15), LONG / 2 * s)), 0.34, 1.5) for s in (-1, 1)]
          + [(((-HALF + 1.0, e * LONG / 2 * s + 2.4 * e * s), (HALF - 1.0, e * LONG / 2 * s + 2.4 * e * s))[::s], 0.09, 2.6) for e in (1,) for s in (-1, 1)], 8, 0.35)
    kit.roofed = True
    kit.bake(samples=110, ground=0.4, adapt=0.6)
    kit.write(0.025)


if __name__ == "__main__":
    kite()
