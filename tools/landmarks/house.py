"""Walls, roofs, doors and windows for the old buildings of the island."""
from kit import *

PALE, SLATE, OXIDE = np.array((0.80, 0.78, 0.72)), np.array((0.20, 0.21, 0.22)), np.array((0.42, 0.085, 0.05))
DARK, TRIM = np.array((0.055, 0.06, 0.065)), np.array((0.62, 0.61, 0.55))


def wall(kit, length, high, holes=(), thick=0.45, top=None, step=0.8, solid=True, rough=0.012, inside=True):
    """A thick wall in the plane of the frame: X along, Y up, its face at Z = 0.
    Holes are (left, right, bottom, top). A top makes a gable."""
    top = top or (lambda x: np.full(np.shape(x), high))
    xs = np.unique(np.round(np.concatenate([np.linspace(0, length, max(2, int(length / step) + 1)), [length / 2], *[h[:2] for h in holes]]), 4))
    ys = np.unique(np.round(np.concatenate([np.linspace(0, high, max(2, int(high / step) + 1)), *[h[2:] for h in holes]]), 4))
    # Thin slivers between a hole and the even grid shade badly.
    fixed = {round(v, 4) for h in holes for v in h}
    trim = lambda v: np.array([a for i, a in enumerate(v) if a in fixed or i in (0, len(v) - 1) or min([abs(a - b) for b in fixed] or [9]) > 0.12])
    xs, ys = trim(xs), trim(ys)
    peak = np.asarray(top(xs), "f8")
    grid_x = np.repeat(xs[:, None], len(ys) + 1, 1)
    grid_y = np.concatenate([np.minimum(np.repeat(ys[None], len(xs), 0), peak[:, None]), peak[:, None]], 1)
    solid_cell = np.ones((len(xs) - 1, len(ys)), bool)
    for a, b, c, d in holes:
        mx, my = (xs[:-1] + xs[1:]) / 2, (ys[:-1] + ys[1:]) / 2
        solid_cell[:, :-1] &= ~(((mx > a) & (mx < b))[:, None] & ((my > c) & (my < d))[None])
    i, j = np.nonzero(solid_cell)
    n = len(ys) + 1
    a = i * n + j
    faces = np.concatenate([np.stack([a, a + 1, a + n], 1), np.stack([a + n, a + 1, a + n + 1], 1)])
    q = np.stack([grid_x, grid_y], -1)
    bulge = rough * noise(np.concatenate([q, 0 * q[..., :1] + kit.origin.sum()], -1), 1.7, 3, 2)
    front = np.stack([grid_x, grid_y, bulge], -1).reshape(-1, 3)
    kit.add(front, faces, q.reshape(-1, 2))
    if inside:
        kit.add(front * (1, 1, 0) - (0, 0, thick), faces[:, ::-1], q.reshape(-1, 2) + 3)
    for a, b, c, d in holes:
        # Reveals of the opening.
        ring = np.array([(a, c), (b, c), (b, d), (a, d)])
        for k in range(4):
            p, r = ring[k], ring[(k + 1) % 4]
            long = np.linalg.norm(r - p)
            quad = np.array([(*p, 0), (*r, 0), (*r, -thick), (*p, -thick)])
            kit.add(quad, [(0, 2, 1), (0, 3, 2)], [(0, 0), (long, 0), (long, thick), (0, thick)])
    if solid:
        edges = [0, *sorted(v for h in holes if h[2] < 0.6 for v in h[:2]), length]
        for a, b in zip(edges[::2], edges[1::2]):
            if b - a > 0.1:
                kit.solid(((a + b) / 2, high / 2, -thick / 2), ((b - a) / 2, high / 2, max(0.02, thick / 2 - 0.1)), 0.1)


def window(kit, a, b, c, d, deep=0.18, lit=1.0, panes=(2, 3), frame=PALE):
    """A sash window set back in its opening, with a stone sill."""
    kit.use(GLASS, lit, (0.5, 0.5, 0.5))
    x, y = (a + b) / 2, (c + d) / 2
    kit.box((x, y, -deep - 0.03), (b - a, d - c, 0.02), bevel=0)
    kit.use(PAINT, 0.42, frame)
    w = 0.055
    for px in (a + w / 2, b - w / 2):
        kit.box((px, y, -deep), (w, d - c, 0.07), bevel=0.006)
    for py in (c + w / 2, y, d - w / 2):
        kit.box((x, py, -deep + 0.012 * (py > y)), (b - a, w, 0.07), bevel=0.006)
    for i in range(1, panes[0]):
        kit.box((a + (b - a) * i / panes[0], y, -deep), (0.024, d - c, 0.045), bevel=0.004)
    for j in range(1, 2 * panes[1] // 2 * 2 // 2 + 1):
        py = c + (d - c) * j / (panes[1] + 1)
        kit.box((x, py, -deep), (b - a, 0.024, 0.045), bevel=0.004)
    kit.use(CEMENT, 0.5, (0.5, 0.5, 0.48))
    kit.box((x, c - 0.045, 0.02), (b - a + 0.24, 0.10, 0.32), bevel=0.015)


def door(kit, a, b, d, colour, deep=0.16, open_by=0.0, wear=0.5):
    """A ledged door of upright boards."""
    kit.use(PAINT, wear, PALE)
    for px in (a + 0.045, b - 0.045):
        kit.box((px, d / 2, -deep + 0.02), (0.09, d, 0.10), bevel=0.01)
    kit.box(((a + b) / 2, d - 0.045, -deep + 0.02), (b - a, 0.09, 0.10), bevel=0.01)
    wide = b - a - 0.18
    with kit.at((a + 0.09, 0, -deep), turned(Y, open_by)):
        n = max(3, round(wide / 0.14))
        for i in range(n):
            kit.use(PAINT, wear + kit.rng.uniform(-0.1, 0.15), colour * kit.rng.uniform(0.85, 1.12))
            kit.box((wide * (i + 0.5) / n, (d - 0.09) / 2, 0), (wide / n - 0.006, d - 0.10, 0.035), bevel=0.005)
        kit.use(STEEL, 0.8)
        for y in (0.35, d - 0.45):
            kit.box((wide * 0.42, y, 0.022), (wide * 0.8, 0.05, 0.010), bevel=0.003)
        kit.tube([(wide - 0.08, 0.98, 0.02), (wide - 0.08, 0.98, 0.07)], 0.022, 8)


def iron_roof(kit, length, run, rise, tint, wear=0.45, over=0.25, lost=0.0, seed=1, kind=PAINT, pitch=0.076):
    """One slope of corrugated iron: X along the eave, Z from the ridge down.
    Lost is how much of it has blown away."""
    slope = np.hypot(run, rise)
    down = unit((0, -rise, run))
    up = unit((0, run, rise))
    sheet, lap = 0.76, 1.9
    n = int(np.ceil((length + 2 * over) / sheet))
    rows = max(1, round((slope + over) / lap))
    rng = np.random.default_rng(seed)
    for i in range(n):
        for j in range(rows):
            if rng.uniform() < lost:
                continue
            waves = int(sheet / pitch)
            x = np.linspace(0, sheet + pitch * 0.5, waves * 4 + 3)
            v = np.linspace(0, (slope + over) / rows + 0.10, 4)
            X_, V_ = np.meshgrid(x, v, indexing="ij")
            kit.use(kind, min(1, wear + rng.uniform(-0.16, 0.22)), tint * rng.uniform(0.8, 1.15))
            wave = 0.009 * np.cos(X_ / pitch * 2 * np.pi)
            lift = 0.004 + 0.012 * (rows - 1 - j) + 0.003 * (i % 2) + wave
            # Loose sheets curl at their lower edge.
            loose = rng.uniform() < 0.10 + lost
            if loose:
                lift = lift + rng.uniform(0.05, 0.30) * smooth(0.3, 1, V_ / v[-1]) ** 2 * (0.6 + 0.4 * np.cos(X_ * 3 + seed))
            along = j * (slope + over) / rows + V_
            p = (X_ - length / 2 - over + i * sheet)[..., None] * X + along[..., None] * down + lift[..., None] * up
            kit.skin(p, 1.0, 0.002, np.stack([X_ + i * 0.76 + 3 * j, along], -1), back=loose or lost > 0)


def chimney(kit, at, high=1.5, wide=(0.62, 0.95)):
    with kit.at(at):
        kit.use(WHITEWASH, 0.75, PALE * 0.9)
        kit.box((0, high / 2, 0), (wide[0], high, wide[1]), bevel=0.02)
        kit.box((0, high - 0.09, 0), (wide[0] + 0.14, 0.18, wide[1] + 0.14), bevel=0.02)
        kit.use(BRICK, 1.0, (0.5, 0.36, 0.28))
        for z in (-0.22, 0.22):
            with kit.at((0, high, z)):
                kit.lathe([(0.12, 0), (0.105, 0.35), (0.13, 0.38), (0.13, 0.43), (0.09, 0.43), (0.08, 0.1)], 12)


def ridge(kit, a, b, tint, wear=0.5):
    kit.use(PAINT, wear, tint)
    kit.bar([a, b], [(-0.16, -0.07), (0, 0.035), (0.16, -0.07), (0.155, -0.085), (0, 0.018), (-0.155, -0.085)], Y, caps=False)


def gutter(kit, a, b, drop=None):
    a, b = np.asarray(a, "f8"), np.asarray(b, "f8")
    kit.use(PAINT, 0.7, TRIM)
    turn = np.linspace(np.pi, 2 * np.pi, 7)
    outer = np.stack([0.062 * np.cos(turn), 0.062 * np.sin(turn)], 1)
    kit.bar([a, b], np.vstack([outer, outer[::-1] * 0.88]), Y, caps=False)
    if drop:
        kit.tube([b - (0, 0.05, 0), b - (0, 0.25, 0), b + (0, -0.45, drop), b + (0, 0, drop) - (0, a[1] - 0.15, 0)], 0.036, 8)


def tank(kit, at, r=0.75, high=1.7):
    """A rain tank of corrugated iron on a stone stand."""
    with kit.at(at):
        kit.use(BRICK, 0.8)
        kit.lathe([(r + 0.12, -0.4), (r + 0.10, 0.38), (0, 0.40)], 20)
        kit.use(SHEET, 0.62, (0.42, 0.43, 0.43))
        rings = np.linspace(0, high, 85)
        kit.lathe(np.stack([r + 0.011 * np.cos(rings / 0.085 * 2 * np.pi), rings + 0.40], 1), 28, crease=80)
        kit.lathe([(r + 0.02, high + 0.40), (r * 0.5, high + 0.50), (0, high + 0.52)], 28)
        kit.tube([(r, 0.55, 0), (r + 0.14, 0.55, 0), (r + 0.14, 0.45, 0)], 0.018, 6)
        kit.solid((0, 1.2, 0), (0.25, 0.9, 0.25), r - 0.25)
