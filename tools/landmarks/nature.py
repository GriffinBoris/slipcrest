"""Loose natural pieces that src/world/Strewn.cs spreads over the island.

Run python3 tools/landmarks/nature.py. Every part stands at its own origin with
the ground at Y = 0 and some of it below. A part named after another with _foot
is the loose ground banked against it. Shelves face downhill, towards +Z.
"""
from kit import *

LAVA_TINT, RED, PALE, SILVER = (0.5, 0.5, 0.5), (0.50, 0.50, 0.50), (0.56, 0.52, 0.44), (0.54, 0.52, 0.48)


def collar(kit, name, points, high=0.16, reach=0.55, seed=0, range_=48):
    """Ground banked around what stands there, higher on some sides than others."""
    a = np.linspace(-np.pi, np.pi, 25)
    low = points[(points[:, 1] > -0.05) & (points[:, 1] < 0.30)]
    if len(low) < 8:
        return
    angle, far = np.arctan2(low[:, 2], low[:, 0]), np.hypot(low[:, 0], low[:, 2])
    edge = np.array([np.max(np.where(np.abs((angle - t + np.pi) % (2 * np.pi) - np.pi) < 0.16, far, 0)) for t in a])
    edge = np.where(edge > 0, edge, np.interp(a, a[edge > 0], edge[edge > 0]) if (edge > 0).any() else 0.3)
    edge = (np.roll(edge[:-1], 1) + 2 * edge[:-1] + np.roll(edge[:-1], -1)) / 4
    edge = np.append(edge, edge[0])
    ring = np.stack([np.cos(a), np.sin(a)], -1)
    heap = np.clip(0.55 + 0.75 * noise(ring * 1.4, 1.0, seed + 60, 2), 0.12, 1.25)
    r = np.linspace(0, 1, 5)
    wide = reach * (0.45 + 0.55 * heap)
    P = ring[:, None] * (edge[:, None] - 0.12 + (wide[:, None] + 0.12) * r)[..., None]
    y = high * heap[:, None] * (1 - r[None]) ** 1.7 - 0.03 * r[None] ** 2 + 0.012
    p, f = np.stack([P[..., 0], y, P[..., 1]], -1), grid(25, 5)
    if lean(p.reshape(-1, 3), f)[:, 1].mean() < 0:
        f = f[:, ::-1]
    kit.part(name + "_foot", range_, RIGID, SOFT)
    kit.use(SAND, 1.0, (1, 1, 1))
    kit.add(p, f, P, age=np.broadcast_to((1 - r) ** 0.6, y.shape).reshape(-1, 1), light=0.85)


def broken(kit, centre, size, detail, seed, cuts=13, rough=0.12, turn=None, solid=True):
    """A block split along planes. Returns its points in the frame of the part."""
    turn = np.eye(3) if turn is None else turn
    p = kit.rock(centre, size, detail, seed, cuts, rough, turn, solid=False)
    size = np.broadcast_to(np.asarray(size, "f8"), 3)
    q = p * size
    # Three balls or a box would leave gaps at the corners. Fit a rounded box to the middle of the block.
    lo, hi = np.percentile(q, 9, 0), np.percentile(q, 91, 0)
    half = (hi - lo) / 2
    r = 0.55 * half.min()
    if solid:
        with kit.at(centre, turn):
            kit.solid((lo + hi) / 2, half - r, r * 1.12)
    return q @ turn + centre


def lava(kit):
    rng = np.random.default_rng(31)
    shapes = (((0, 0.42, 0), (1.05, 0.80, 0.85)), ((0, 0.55, 0), (0.80, 0.95, 0.75)), ((0, 0.30, 0), (1.35, 0.62, 0.95)))
    for k, (at, size) in enumerate(shapes):
        kit.part(f"lava{k}", 280)
        kit.use(LAVA, 0.25 + 0.3 * k, LAVA_TINT)
        turn = turned(X, rng.normal(0, 0.25)) @ turned(Z, rng.normal(0, 0.25))
        p = [broken(kit, at, size, 4, 100 + k, turn=turn)]
        for i in range(7):
            # Splinters that broke off it.
            a, s = rng.uniform(0, 6.28), rng.uniform(0.10, 0.27)
            c = np.array((np.cos(a) * (size[0] + 0.12), s * 0.25, np.sin(a) * (size[2] + 0.12)))
            broken(kit, c, s * rng.uniform(0.7, 1.2, 3), 2, 120 + 10 * k + i, 8, solid=False)
        collar(kit, f"lava{k}", p[0], 0.14, 0.6, k)
    # A heap of blocks that slid together.
    kit.part("lava_heap", 500)
    p = []
    for i, (x, z, s) in enumerate(((0, 0, 1.15), (1.5, 0.5, 0.80), (-1.2, 0.9, 0.72), (0.5, -1.4, 0.85), (-0.8, -1.0, 0.55), (0.55, 0.35, 0.62), (1.9, -0.8, 0.42), (-2.0, -0.2, 0.38), (0.1, 1.7, 0.40))):
        kit.use(LAVA, rng.uniform(0.1, 0.9), LAVA_TINT)
        y = 0.30 * s if i != 5 else 1.35
        turn = turned(X, rng.normal(0, 0.5)) @ turned(Y, rng.uniform(0, 6)) @ turned(Z, rng.normal(0, 0.5))
        p.append(broken(kit, (x, y, z), s * rng.uniform(0.75, 1.15, 3), 4 if s > 0.6 else 3, 160 + i, turn=turn))
    collar(kit, "lava_heap", np.vstack(p), 0.18, 0.7, 8)
    # Crust that froze on a flow and broke into plates.
    kit.part("lava_plate", 240)
    p = []
    for i, (x, z, w, tilt) in enumerate(((0, 0, 1.5, 0.30), (1.6, 0.8, 1.0, -0.42), (-1.3, 1.1, 0.9, 0.16))):
        kit.use(LAVA, 0.12, LAVA_TINT)
        turn = turned(X, tilt) @ turned(Y, rng.uniform(0, 6)) @ turned(Z, rng.normal(0, 0.1))
        p.append(broken(kit, (x, 0.18 + 0.22 * w * abs(tilt), z), (w, 0.21, w * 0.78), 4, 180 + i, 11, 0.07, turn))
    collar(kit, "lava_plate", np.vstack(p), 0.10, 0.6, 9)


def joints(x, seed, wide):
    """Which block of a jointed face a place belongs to, and how far off its crack."""
    rng = np.random.default_rng(seed)
    cuts = np.cumsum(rng.uniform(0.6, 1.5, 60) * wide) - 30 * wide
    i = np.searchsorted(cuts, x)
    near = np.minimum(np.abs(x - cuts[np.clip(i - 1, 0, 59)]), np.abs(x - cuts[np.clip(i, 0, 59)]))
    return i, near


def ledge(kit, name, long, high, deep, kind, seed, tint, wide, layers, over=0.0, range_=700):
    """The broken edge of a flat bed of rock. It faces +Z and runs back into the hill."""
    kit.part(name, range_)
    kit.use(kind, 0.35, tint)
    x = np.linspace(-long / 2, long / 2, int(long / 0.17))
    # From the back over the top to the lip, then down the face.
    top, face = np.linspace(-deep, 0, int(deep / 0.30)), np.linspace(0, 1, int((high + 1.6) / 0.14))
    s = np.concatenate([top, face[1:] + 0.0])
    S, K = np.meshgrid(x, np.arange(len(s)), indexing="ij")
    X_ = S
    on_top = K < len(top)
    along = s[K]
    drop = np.where(on_top, 0, along)
    y = np.where(on_top, high, high - drop * (high + 1.6))
    block, crack = joints(X_ + 0.10 * noise(np.stack([y, X_], -1), 0.9, seed + 4, 2), seed, wide)
    rng = np.random.default_rng(seed + 1)
    push, sink = rng.normal(0, 0.34, 64) * wide, rng.uniform(-0.30, 0.06, 64) * min(1.0, high)
    push2 = rng.normal(0, 0.16, (64, 12))
    bed = np.clip(((high - y) / (high + 1.6) * layers).astype(int), 0, 11)
    ends = smooth(0, 1.6, long / 2 - np.abs(X_))
    lip = push[block] + np.where(on_top, 0, push2[block, bed]) + 0.45 * noise(np.stack([X_, 0 * X_], -1), 3.0, seed + 7, 2)
    z = np.where(on_top, along * (1 + lip / deep) + lip, lip + (0.22 - over) * drop * (high + 1.6))
    z = z - 0.13 * np.exp(-(crack / 0.055) ** 2) * np.where(on_top, smooth(-1.2, -0.1, along), 1)
    # The upper edge is worn round.
    z = z - 0.12 * np.exp(-(drop * (high + 1.6) / 0.10) ** 2) * ~on_top
    y = y + sink[block] * smooth(-deep, -0.4, np.where(on_top, along, 0)) * smooth(0.55, 0, drop) - 0.10 * np.exp(-(crack / 0.05) ** 2) * (drop < 0.02)
    # Both ends run back into the hill, however steep it is.
    y, z = mix(-1.3, y, ends), mix(-0.85 * deep, z, ends)
    q = np.stack([X_, y, z], -1)
    z = z + 0.11 * noise(q, 0.75, seed + 2, 4)
    y = y + 0.055 * noise(q[..., [0, 2]], 0.6, seed + 3, 4) * smooth(1.0, 0.0, drop)
    p = np.stack([X_, y, z], -1)
    f = grid(len(x), len(s))
    if lean(p.reshape(-1, 3), f)[:, 1].sum() < 0:
        f = f[:, ::-1]
    # Break the normals at the edges, so that blocks stay sharp.
    corners = p.reshape(-1, 3)[f]
    kit.add(corners.reshape(-1, 3), np.arange(len(f) * 3).reshape(-1, 3), corners.reshape(-1, 3)[:, [0, 1]], split(p.reshape(-1, 3), f, 38))
    count = round(long / 1.1)
    for i in range(count):
        c = (i + 0.5) / count * long - long / 2
        near = np.abs(x - c) < long / count / 2
        lip_ = float(np.median(z[near][:, len(top) + 3]))
        level = float(np.median(y[near][:, len(top) // 2 :len(top)]))
        if level < 0.15:
            continue
        r = 0.22
        kit.solid((c, (level - 1.4) / 2, (lip_ - deep) / 2 - 0.06), (long / count / 2 - r * 0.6, (level + 1.4) / 2 - r, (deep + lip_) / 2 - r), r)
    return p


def split(points, faces, degrees):
    """A normal per corner that ignores neighbours beyond an angle."""
    n = np.cross(points[faces[:, 1]] - points[faces[:, 0]], points[faces[:, 2]] - points[faces[:, 0]]) * -1.0
    flat, limit = unit(n), np.cos(np.radians(degrees))
    corner = faces.ravel()
    order = np.argsort(corner, kind="stable")
    start = np.searchsorted(corner[order], np.arange(len(points) + 1))
    owner = order // 3
    out = np.zeros((len(corner), 3))
    most = int(np.diff(start).max())
    for k in range(most):
        at = start[corner] + k
        fine = at < start[corner + 1]
        other = owner[np.minimum(at, len(owner) - 1)]
        close = fine & ((flat[other] * flat[np.arange(len(corner)) // 3]).sum(1) > limit)
        out += np.where(close[:, None], n[other], 0)
    out = unit(out)
    # Corners of a vertex that nearly agree take the same normal, and so one vertex.
    todo = np.ones(len(corner), bool)
    while todo.any():
        lead = np.full(len(points), -1)
        lead[corner[todo][::-1]] = np.nonzero(todo)[0][::-1]
        like = todo & ((out * out[lead[corner]]).sum(1) > 0.93)
        like[lead[lead >= 0]] = True
        mean = np.stack([np.bincount(corner[like], out[like, c], len(points)) for c in range(3)], -1)
        out[like] = unit(mean + 1e-12)[corner[like]]
        todo &= ~like
    return out


def bedded(kit, centre, size, seed, turn=None, detail=5, tint=RED, cuts=5, solid=True, step=0.16):
    """A block of layered sandstone: square, with soft beds worn back."""
    rng = np.random.default_rng(seed)
    p, f = ball(detail)
    size = np.asarray(size, "f8")
    p = p / (np.abs(p) ** 5.0).sum(1, keepdims=True) ** (1 / 5.0)
    for _ in range(cuts):
        n = unit(rng.normal(size=3) * (1, 0.5, 1))
        over = np.maximum(0, p @ n - rng.uniform(0.92, 1.12))
        p = p - over[:, None] * n * 0.96
    q = p * size
    # Hard beds stand out, soft ones are hollow. They run through the block.
    t = q[:, 1] / step + 0.35 * noise(q[:, [0, 2]], 1.6, seed + 2, 2)
    i, g = np.floor(t).astype(int), t - np.floor(t)
    hard = rng.uniform(0, 1, 97)[i % 97]
    worn = (0.018 + 0.085 * hard ** 2) * (1 - np.abs(2 * g - 1) ** 4) + 0.03 * (1 - smooth(0, 0.10, np.minimum(g, 1 - g)))
    side = 1 - smooth(0.55, 0.95, np.abs(p[:, 1]))
    out = unit(p * (1, 0, 1) + 1e-9)
    q = q - out * (worn * side)[:, None] * min(1.0, size.min() * 1.6)
    q = q + unit(p) * (0.030 * noise(q, 0.8, seed + 4, 3) + 0.012 * noise(q, 0.2, seed + 5, 2))[:, None]
    turn = np.eye(3) if turn is None else turn
    kit.use(SANDSTONE, 0.35, tint)
    with kit.at(centre, turn):
        kit.add(q, f, q[:, [0, 2]] + q[:, 1:2], lean(q, f))
        if solid:
            r = 0.30 * size.min()
            kit.solid((0, 0, 0), size * 0.93 - r, r)
    return q @ turn + centre


def sandstone(kit):
    rng = np.random.default_rng(71)
    for k, (at, size, tilt) in enumerate((((0, 0.36, 0), (1.05, 0.85, 0.90), (0.10, -0.06)), ((0, 0.24, 0), (0.85, 0.70, 1.25), (-0.22, 0.12)))):
        kit.part(f"stone{k}", 340)
        p = bedded(kit, at, size, 300 + k, turned(X, tilt[0]) @ turned(Z, tilt[1]))
        for i in range(6):
            a, s = rng.uniform(0, 6.28), rng.uniform(0.10, 0.26)
            bedded(kit, (np.cos(a) * (size[0] + 0.25), s * 0.3, np.sin(a) * (size[2] + 0.25)), s * rng.uniform(0.7, 1.3, 3) * (1, 0.6, 1), 310 + 10 * k + i,
                   turned(Y, rng.uniform(0, 6)), 2, solid=False)
        collar(kit, f"stone{k}", p, 0.20, 0.8, 20 + k)
    # Beds that fell flat, whole or in two.
    kit.part("slab0", 340)
    p = bedded(kit, (0, 0.10, 0), (2.1, 0.32, 1.45), 340, turned(X, 0.10) @ turned(Z, -0.05), cuts=7, step=0.13)
    collar(kit, "slab0", p, 0.15, 0.9, 24)
    kit.part("slab1", 340)
    p = [bedded(kit, (-0.95, 0.17, 0.1), (1.25, 0.28, 1.3), 341, turned(Z, 0.20) @ turned(X, 0.06), cuts=6, step=0.12),
         bedded(kit, (1.25, 0.02, -0.1), (0.95, 0.28, 1.15), 342, turned(Z, -0.09) @ turned(Y, 0.16), cuts=6, step=0.12)]
    collar(kit, "slab1", np.vstack(p), 0.16, 0.8, 25)
    # One that still leans on what it fell from.
    kit.part("slab_leaning", 340)
    p = [bedded(kit, (0, 0.62, 0), (1.5, 0.26, 1.35), 343, turned(X, 0.62), cuts=6, step=0.12), bedded(kit, (0.15, 0.22, -0.90), (0.9, 0.62, 0.60), 344, turned(Y, 0.3), 4)]
    collar(kit, "slab_leaning", np.vstack(p), 0.20, 0.8, 26)


def cobbles(kit):
    """Grey blocks that came down a gravel wall, with smaller ones around them."""
    rng = np.random.default_rng(91)
    for k, size in enumerate(((0.62, 0.46, 0.55), (0.50, 0.52, 0.72), (0.80, 0.40, 0.50))):
        kit.part(f"cobble{k}", 260)
        kit.use(STONE, 0.35, np.array((0.40, 0.395, 0.38)) * (0.85 + 0.15 * k))
        broken(kit, (0, 0.26, 0), size, 4, 330 + k, 11, 0.10, turned(X, rng.normal(0, 0.2)))
        for i in range(5 + 2 * k):
            a, r, s = rng.uniform(0, 6.28), rng.uniform(0.6, 1.5), rng.uniform(0.07, 0.20)
            kit.rock((r * np.cos(a), 0.35 * s, r * np.sin(a)), s * np.array((1, 0.7, 0.85)), 2, 340 + 10 * k + i, 7, solid=False)


def beach(kit):
    """Sand that the sea cemented bed by bed. The beds break along straight joints,
    wear at different speeds and overhang where the swash gnaws below them."""
    for k, (long, wide, beds) in enumerate(((4.0, 1.9, 3), (2.6, 1.5, 3), (1.7, 1.1, 2))):
        kit.part(f"beachrock{k}", 220)
        rng = np.random.default_rng(405 + k)
        a = np.linspace(0, 2 * np.pi, 53)
        ring = np.stack([np.cos(a), np.sin(a)], -1)
        # Joints cut pieces off a rounded slab.
        plain = np.full(len(a), 1.0)
        for _ in range(6):
            t = rng.uniform(0, 2 * np.pi)
            n, d = np.array((np.cos(t), np.sin(t))), rng.uniform(0.66, 0.98)
            plain = np.minimum(plain, d / np.maximum(ring @ n, 1e-3))
        dip = np.array((rng.uniform(-0.03, 0.03), -0.075))
        level = 0.31 if beds == 3 else 0.22
        for j in range(beds):
            thick = (0.085, 0.12, 0.20)[j]
            # Each bed ends somewhere else, so that steps and shadows run around the slab.
            edge = plain * (1 + (0.0, 0.05, 0.10)[j] + 0.13 * noise(ring * 1.3, 0.6, 420 + 10 * k + j, 3)) - 0.16 * np.clip(noise(ring * 3.0, 0.5, 430 + 10 * k + j, 2) - 0.25, 0, 1)
            bite = np.clip(0.55 + 0.8 * noise(ring * 1.7, 0.8, 440 + 10 * k + j, 2), 0.05, 1.3)
            own = thick * np.clip(1 + 0.55 * noise(ring * 1.1, 0.7, 450 + 10 * k + j, 2), 0.5, 1.6)
            rows = [(r, 0.0, 0.0) for r in ((0.0, 0.34, 0.62, 0.80, 0.92, 0.98) if j == 0 else (0.62, 0.84, 0.97))]
            rows += [(1.0, 0.016, 0.0), (1.0, 0.45, 0.10), (1.0, 0.8, 0.55), (1.0, 1.02, 1.0)]
            P = []
            for r, down, back in rows:
                plan = ring * (r * edge)[:, None] * (long / 2, wide / 2) - ring * (0.15 * back * bite)[:, None]
                pit = 0.035 * np.clip(noise(plan, 0.30, 460 + 10 * k + j, 2), 0, 1) ** 0.6 * (r > 0) * (down == 0)
                y = level + plan @ dip + 0.02 * noise(plan, 0.9, 470 + k, 3) - pit - (down if down < 0.1 else down * own)
                P.append(np.stack([plan[:, 0], y, plan[:, 1]], -1))
            p = np.stack(P, 1)
            f = grid(*p.shape[:2])
            if lean(p.reshape(-1, 3), f)[:, 1].sum() < 0:
                f = f[:, ::-1]
            kit.use(STONE, 0.25 + 0.3 * j, np.array(PALE) * (1.0, 0.84, 0.92)[j])
            corners = p.reshape(-1, 3)[f].reshape(-1, 3)
            kit.add(corners, np.arange(len(corners)).reshape(-1, 3), corners[:, [0, 2]] + corners[:, 1:2], split(p.reshape(-1, 3), f, 42))
            level -= thick * 0.93
        top = 0.31 if beds == 3 else 0.22
        kit.solid((0, top - 0.24, 0), (long / 2 * 0.76 - 0.1, 0.12, wide / 2 * 0.74 - 0.1), 0.12)


def limb(kit, path, radius, seed, sides=11, twist=2.0, bend=0.05, flat=1.0):
    """Wood that the sea has stripped: ribbed along the grain, and never round."""
    path, radius = np.asarray(path, "f8"), np.asarray(radius, "f8")
    way = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    s = np.linspace(0, way[-1], max(6, int(way[-1] / 0.16)))
    line = np.stack([np.interp(s, way, path[:, k]) for k in range(3)], 1)
    line = line + bend * np.stack([noise(np.stack([s, 0 * s + k], -1), 1.0, seed + k, 2) for k in range(3)], 1) * smooth(0, 0.4, s)[:, None]
    r = np.interp(s, way, radius)
    t = unit(np.gradient(line, axis=0))
    # Seen from the side it lies along, or the rings of an upright trunk would spin.
    side = unit(np.cross(t, Y + 0.01 * X if abs(line[-1] - line[0])[1] < 0.9 * way[-1] else X))
    up = np.cross(side, t)
    a = np.linspace(0, 2 * np.pi, sides + 1)
    A = a[None] + (s / max(way[-1], 0.1) * twist)[:, None]
    lump = 1 + 0.20 * noise(np.stack([np.cos(a)[None] * 1.2 + 0 * A, np.sin(a)[None] * 1.2 + 0 * A, s[:, None] * 0.35 + 0 * A], -1), 0.7, seed + 9, 3)
    p = line[:, None] + (side[:, None] * flat * np.cos(A)[..., None] + up[:, None] * np.sin(A)[..., None]) * (r[:, None] * lump)[..., None]
    f = grid(len(s), sides + 1)
    c = p.reshape(-1, 3)
    if ((c.reshape(p.shape) - line[:, None]) * lean(c, f).reshape(p.shape)).sum() < 0:
        f = f[:, ::-1]
    kit.add(p, f, np.stack([A * r.max(), np.broadcast_to(s[:, None], A.shape)], -1))
    for i, e in ((0, -1), (-1, 1)):
        # A broken end, hollow in the middle.
        q = np.vstack([p[i], line[i:i + 1 or None] - t[i] * e * r[i] * 0.35])
        g = np.stack([np.arange(sides), np.arange(1, sides + 1), np.full(sides, sides + 1)], 1)
        if (lean(q, g) @ t[i] * e).sum() < 0:
            g = g[:, ::-1]
        kit.add(q, g, q[:, [0, 1]] * 2)
    return p.reshape(-1, 3)


def wood(kit):
    rng = np.random.default_rng(81)
    kit.part("log0", 320)
    kit.use(WOOD, 0.95, SILVER)
    p = limb(kit, [(-2.4, 0.10, 0.1), (-0.8, 0.15, 0.0), (0.9, 0.12, 0.06), (2.6, 0.02, -0.15)], (0.29, 0.25, 0.21, 0.13), 500, 13)
    limb(kit, [(0.7, 0.18, 0.05), (1.1, 0.48, 0.32), (1.25, 0.70, 0.50)], (0.08, 0.06, 0.035), 503, 7)
    limb(kit, [(-0.6, 0.2, 0.0), (-0.75, 0.42, -0.24)], (0.07, 0.045), 504, 7)
    kit.rod((-2.2, 0.10, 0.08), (2.3, 0.05, -0.1), 0.22)
    kit.rod((0.7, 0.18, 0.05), (1.2, 0.62, 0.44), 0.06)
    collar(kit, "log0", p, 0.11, 0.45, 50)
    # A trunk with the plate of its roots.
    kit.part("stump", 380)
    kit.use(WOOD, 0.9, SILVER)
    p = [limb(kit, [(0.1, 0.42, 0), (1.2, 0.34, 0.05), (2.6, 0.16, 0.2), (3.7, 0.04, 0.3)], (0.34, 0.27, 0.23, 0.17), 510, 13)]
    for i in range(17):
        # Roots leave the plate, bend, fork and end in the air or in the sand.
        a = i / 17 * 6.28 + rng.normal(0, 0.2)
        d, long = np.array((0, np.sin(a), np.cos(a))), rng.uniform(0.35, 1.0)
        far = np.array((0, 0.14, 0.40, 0.70, 1.0)) * long
        q = np.array((0.14, 0.46, 0)) + np.outer(0.06 + far, d) + np.cumsum(rng.normal(0, 0.075, (5, 3)), 0) * (1, 1, 1)
        q[:, 0] -= np.array((0, 0.04, 0.12, 0.22, 0.40)) * rng.uniform(0.0, 1.1)
        thick = rng.uniform(0.55, 1.15)
        kit.use(WOOD, rng.uniform(0.55, 0.95), np.array(SILVER) * rng.uniform(0.62, 0.92))
        p.append(limb(kit, q, np.array((0.13, 0.085, 0.052, 0.03, 0.010)) * thick, 520 + i, 7))
        if i % 2:
            limb(kit, [q[2], q[2] + (q[3] - q[2]) * 0.8 + rng.normal(0, 0.12, 3), q[3] + rng.normal(0, 0.24, 3)], np.array((0.040, 0.026, 0.008)) * thick, 560 + i, 5)
    kit.rod((0.2, 0.40, 0), (3.5, 0.05, 0.28), 0.23)
    kit.solid((-0.02, 0.45, 0), (0.05, 0.42, 0.42), 0.14)
    collar(kit, "stump", np.vstack(p), 0.16, 0.6, 51)
    # Branches tangled by the surf.
    kit.part("tangle", 220)
    p = []
    for i in range(17):
        # A few branches with one end in the sand, and twigs caught between them.
        big = i < 6
        kit.use(WOOD, rng.uniform(0.6, 1), np.array(SILVER) * rng.uniform(0.75, 1.05))
        a, c = rng.normal(0.0, 0.5 if big else 0.9), rng.normal(0, (0.55, 0.0, 0.24))
        long = rng.uniform(0.8, 1.5) if big else rng.uniform(0.25, 0.7)
        d, h = np.array((np.cos(a), 0, np.sin(a))), 0.03 + 0.035 * (i % 3)
        q = np.array([c - d * long, c + rng.normal(0, 0.12 * long, 3), c + d * long * 0.8])
        q[:, 1] = (-0.05, h + rng.uniform(0.0, 0.05), h + rng.uniform(0.0, 0.20 if big else 0.10))
        p.append(limb(kit, q, np.array((0.075, 0.055, 0.025)) * (rng.uniform(0.7, 1.35) if big else rng.uniform(0.2, 0.42)), 540 + i, 7 if big else 5))


def drowned(kit):
    """Trees that died when the water rose. The bark is gone and the crown has broken
    down to its stubs. Some still stand and some lie in the mud."""
    for k, (high, thick, boughs, sway) in enumerate(((8.6, 0.34, 9, 0.9), (6.4, 0.27, 7, 1.5), (10.4, 0.40, 11, 0.6), (3.1, 0.30, 2, 0.4))):
        rng = np.random.default_rng(120 + k)
        kit.part(f"snag{k}", 460)
        kit.use(WOOD, 0.9, np.array(SILVER) * (0.80 + 0.08 * (k % 2)))
        h = np.array((-0.7, 0.0, 0.10, 0.30, 0.55, 0.80, 1.0)) * high
        h[0] = -0.7
        lean_, bent = rng.uniform(0, 6.28), rng.normal(0, 0.10, (7, 2)) * sway
        x = np.cos(lean_) * sway * (np.maximum(h, 0) / high) ** 1.5 + bent[:, 0] * (h > 0.2 * high)
        z = np.sin(lean_) * sway * (np.maximum(h, 0) / high) ** 1.5 + bent[:, 1] * (h > 0.2 * high)
        trunk = np.stack([x, h, z], 1)
        limb(kit, trunk, np.array((1.25, 1.18, 1.0, 0.84, 0.64, 0.40, 0.13 if k < 3 else 0.55)) * thick, 600 + 20 * k, 13, 0.25, 0.07)
        # Roots run out from it and dive into the mud.
        for i in range(6 + k % 2):
            a, long = i * 6.28 / (6 + k % 2) + rng.normal(0, 0.22), thick * rng.uniform(4.2, 7.5)
            d = np.array((np.cos(a), 0, np.sin(a)))
            q = np.outer(np.array((0.35 * thick, 1.15 * thick, 0.42 * long, 0.72 * long, long)), d) + np.outer(np.array((2.3, 1.15, 0.42, 0.10, -1.6)) * thick, Y) + rng.normal(0, 0.16 * thick, (5, 3)) * (1, 0, 1)
            limb(kit, q, np.array((0.50, 0.46, 0.32, 0.22, 0.10)) * thick * rng.uniform(0.8, 1.15), 640 + 20 * k + i, 8, 0.2, 0.03)
        for i in range(boughs):
            at = high * (rng.uniform(0.34, 0.97) if k < 3 else rng.uniform(0.5, 0.8))
            foot = np.array([np.interp(at, h, trunk[:, c]) for c in (0, 1, 2)])
            a = i * 2.4 + rng.normal(0, 0.4)
            long = high * rng.uniform(0.16, 0.40) * (1.15 - 0.75 * at / high)
            d = np.array((np.cos(a), 0, np.sin(a)))
            rise = np.array((0, 0.22, 0.30, 0.62, 1.0))[:, None] * Y * long * rng.uniform(0.35, 0.95)
            q = foot + d * long * np.array((0, 0.28, 0.55, 0.80, 1.0))[:, None] + rise + np.cumsum(rng.normal(0, 0.05 * long, (5, 3)), 0) * np.array((0, 1, 1, 1, 1))[:, None]
            r = thick * np.interp(at, h, (1.55, 1.30, 1.0, 0.82, 0.62, 0.38, 0.13)) * 0.52
            limb(kit, q, np.array((1, 0.74, 0.52, 0.34, 0.12)) * max(r, 0.035), 605 + 20 * k + i, 7, 1.0, 0.04)
            for j in range(rng.integers(1, 4)):
                m = rng.integers(1, 4)
                to = unit(d + rng.normal(0, 0.55, 3) + 0.35 * Y)
                e = q[m] + (q[m + 1] - q[m]) * rng.uniform(0, 1)
                span = long * rng.uniform(0.2, 0.5)
                limb(kit, [e, e + to * span * 0.5 + rng.normal(0, 0.05, 3), e + to * span + 0.12 * span * Y], np.array((0.42, 0.26, 0.07)) * max(r, 0.035), 700 + 40 * k + 3 * i + j, 5)
        kit.rod(trunk[0], trunk[3], thick * 0.95)
        kit.rod(trunk[3], trunk[5], thick * 0.6)
    for k, (long, thick) in enumerate(((6.2, 0.33), (4.4, 0.26))):
        rng = np.random.default_rng(140 + k)
        kit.part(f"fallen{k}", 330)
        kit.use(WOOD, 0.55, np.array((0.36, 0.33, 0.27)))
        x = np.linspace(-long / 2, long / 2, 5)
        trunk = np.stack([x, 0.05 + 0.10 * np.sin(x + k) + 0.10 * k, 0.16 * np.sin(x * 0.8 + k)], 1)
        limb(kit, trunk, np.array((1.0, 0.98, 0.88, 0.74, 0.55)) * thick, 800 + k, 12)
        for i in range(5):
            e = np.array([np.interp(x[1] + i * long * 0.16, x, trunk[:, c]) for c in (0, 1, 2)])
            to = unit(np.array((0.7, rng.uniform(0.3, 1.0), rng.normal(0, 0.8))))
            span = rng.uniform(0.35, 1.3)
            limb(kit, [e, e + to * span * 0.5, e + to * span + 0.1 * Y], np.array((0.30, 0.20, 0.06)) * thick, 810 + 8 * k + i, 6)
        kit.rod(trunk[0], trunk[-1], thick * 0.85)


def wrack(kit):
    """What a tide leaves behind. weed.webp draws the straps, here is only how high
    they lie: rolls in two sheets with a gap between them, thin runs, and scraps."""
    def roll(k, long, wide, high, sheets):
        n = int(long * 7)
        for sheet in range(sheets):
            x, v = np.meshgrid(np.linspace(-long / 2, long / 2, n), np.linspace(-1, 1, 9), indexing="ij")
            fade = smooth(0, 0.8, long / 2 - np.abs(x))
            # Waves leave cusps: the roll swells, narrows to a string and wanders.
            swell = np.clip(0.62 + 0.95 * noise(np.stack([x, 0 * x + 9], -1), 1.1, 601 + k, 2), 0.16, 1.5) * (0.25 + 0.75 * fade)
            z = 0.24 * noise(np.stack([x, 0 * x + 5], -1), 1.4, 605 + k, 2) * fade + v * wide * swell * (1 - 0.22 * sheet)
            plan = np.stack([x, z], -1)
            heap = np.exp(-(v / 0.42) ** 2) * (0.6 + 0.7 * noise(plan, 0.45, 610 + k, 3)) * swell
            y = 0.012 + high * (1 if sheet == 0 else 1.36) * np.maximum(heap, 0) + 0.012 * noise(plan, 0.2, 615 + k + 7 * sheet, 2) + 0.012 * sheet
            p, f = np.stack([x, y, z], -1).reshape(-1, 3), grid(n, 9)
            if lean(p, f)[:, 1].sum() < 0:
                f = f[:, ::-1]
            # The upper sheet shows another stretch of the picture the other way round.
            uv = np.stack([x / 2 + 0.37 * k + 0.53 * sheet, 0.5 + (0.5 if sheet == 0 else -0.5) * v * np.minimum(1, wide * swell / 0.45)], -1)
            left = np.clip(0.60 + 1.1 * noise(plan, 0.7, 640 + k, 2) - 0.25 * np.abs(v), 0, 1) * smooth(0, 0.9, long / 2 - np.abs(x)) * smooth(1.0, 0.55, np.abs(v))
            kit.add(p, f, uv, tint=np.repeat(left.reshape(-1, 1), 3, 1), age=float(sheet))

    for k, (long, wide, high, sheets) in enumerate(((3.4, 0.62, 0.12, 2), (3.0, 0.44, 0.09, 2), (3.2, 0.20, 0.04, 1))):
        kit.part(f"wrack{k}", 130)
        kit.use(WEED, 0.5, (0.5, 0.5, 0.5))
        roll(k, long, wide, high, sheets)
    for k in range(2):
        # Single straps and tufts, thrown about by the last waves.
        kit.part(f"scrap{k}", 80)
        kit.use(WEED, 0.5, (0.5, 0.5, 0.5))
        rng = np.random.default_rng(660 + k)
        for i in range(15):
            long = 0.14 + 0.60 * rng.uniform() ** 2.2
            wide = long * rng.uniform(0.22, 0.9)
            c, t = np.array((rng.uniform(-1.5, 1.5), rng.normal(0, 0.62))), rng.uniform(0, 6.28)
            u, v = np.meshgrid(np.linspace(-1, 1, 4), np.linspace(-1, 1, 4), indexing="ij")
            plan = c + np.stack([u * long * np.cos(t) - v * wide * np.sin(t), u * long * np.sin(t) + v * wide * np.cos(t)], -1)
            r = np.hypot(u, v)
            y = 0.010 + 0.10 * long * np.maximum(0, 1 - r) + 0.004 * (i % 3)
            p, f = np.stack([plan[..., 0], y, plan[..., 1]], -1).reshape(-1, 3), grid(4, 4)
            if lean(p, f)[:, 1].sum() < 0:
                f = f[:, ::-1]
            uv = np.stack([rng.uniform() + u * long / 2, 0.5 + rng.uniform(-0.12, 0.12) + v * np.minimum(0.36, wide)], -1)
            left = np.clip(1.15 - 1.15 * r, 0, 1)
            kit.add(p, f, uv, tint=np.repeat(left.reshape(-1, 1), 3, 1), age=1.0)


def crust(kit):
    """Plates of salt that swelled until their edges rode up on one another."""
    rng = np.random.default_rng(101)
    for k in range(2):
        kit.part(f"crust{k}", 90)
        seeds = np.stack(np.meshgrid(np.arange(-3, 4), np.arange(-3, 4), indexing="ij"), -1).reshape(-1, 2) * 0.95 + rng.uniform(-0.36, 0.36, (49, 2))
        x, z = np.meshgrid(np.linspace(-2.3, 2.3, 56), np.linspace(-2.3, 2.3, 56), indexing="ij")
        plan = np.stack([x, z], -1)
        warped = plan + 0.10 * np.stack([noise(plan, 0.5, 700 + k, 2), noise(plan, 0.5, 710 + k, 2)], -1)
        d = np.sort(np.linalg.norm(warped[:, :, None] - seeds, axis=-1), axis=-1)
        rim = d[..., 1] - d[..., 0]
        grow = np.clip(0.6 + 0.8 * noise(plan, 1.1, 720 + k, 2), 0.15, 1.3)
        y = 0.095 * grow * np.exp(-(rim / 0.085) ** 2) + 0.012 * noise(plan, 0.15, 730 + k, 2) + 0.012
        out = np.maximum(np.hypot(x, z) / 2.2 + 0.28 * noise(plan, 1.3, 740 + k, 3), 0)
        y = y * smooth(1.0, 0.7, out) - 0.03 * smooth(0.75, 1.0, out)
        p = np.stack([x, y, z], -1)
        if lean(p.reshape(-1, 3), grid(56, 56))[:, 1].sum() < 0:
            p, out, plan = p[:, ::-1], out[:, ::-1], plan[:, ::-1]
        kit.use(SALT, 0.35, (0.53, 0.51, 0.49))
        kit.skin(p, 0.96 - out, 0.0, plan, back=False)


def nature():
    kit = Kit("nature", 61)
    lava(kit)
    ledge(kit, "shelf0", 8.5, 1.35, 4.6, LAVA, 200, LAVA_TINT, 1.0, 3)
    ledge(kit, "shelf1", 6.0, 0.95, 3.6, LAVA, 210, LAVA_TINT, 0.75, 2)
    ledge(kit, "shelf2", 11.0, 2.10, 5.0, LAVA, 220, LAVA_TINT, 1.25, 4, 0.10)
    sandstone(kit)
    cobbles(kit)
    beach(kit)
    wood(kit)
    drowned(kit)
    wrack(kit)
    crust(kit)
    for name in list(kit.parts):
        if kit.parts[name]["blocks"]:
            kit.place(name, 0, 0)
    kit.bake(samples=110, ground=0.35)
    kit.places = []
    kit.write(0.036)


if __name__ == "__main__":
    nature()
