"""The Old Saltworks: pans behind low walls, salt heaps, mills and a jetty.

Run python3 tools/landmarks/saltworks.py. The sea lies towards -X, the pans
towards +X. The jetty is a deck of Passage, so a machine can ride out on it.
"""
from calloway import banks
from house import *
from tunnel import Bore, LEVEL

GREY, TAR = np.array((0.52, 0.49, 0.44)), np.array((0.20, 0.17, 0.14))
WHITE = np.array((0.545, 0.515, 0.48))
SQUARE = lambda a, b: [(-a, -b), (a, -b), (a, b), (-a, b)]
WIDE, DEEP, COLUMNS, ROWS = 30.0, 22.0, 5, 8
LEFT, NEAR = 4.0, -128.0


def pans(kit):
    """Walls of clay under a crust of salt, low enough to ride over, and brine."""
    rng = np.random.default_rng(12)
    x = LEFT + WIDE * np.arange(COLUMNS + 1)
    z = NEAR + DEEP * np.arange(ROWS + 1)
    corner = np.stack(np.meshgrid(x, z, indexing="ij"), -1) + rng.normal(0, 0.45, (COLUMNS + 1, ROWS + 1, 2))
    kit.part("walls", 0, DRAPED, chunk=48, shade=False)
    sides = [(corner[i, j], corner[i + 1, j], j in (0, ROWS)) for i in range(COLUMNS) for j in range(ROWS + 1)]
    sides += [(corner[i, j], corner[i, j + 1], i in (0, COLUMNS)) for i in range(COLUMNS + 1) for j in range(ROWS)]
    r, sunk = 0.62, 0.34
    for k, (a, b, outer) in enumerate(sides):
        long = np.linalg.norm(b - a)
        d = (b - a) / long
        side = np.array((-d[1], d[0]))
        spans = [(0.0, long)]
        if rng.uniform() < 0.26:
            # The sea or a cart broke through here.
            at, half = rng.uniform(0.25, 0.75) * long, rng.uniform(1.4, 2.6)
            spans = [(0.0, at - half), (at + half, long)]
        for s0, s1 in spans:
            s = np.linspace(s0, s1, max(4, int((s1 - s0) / 0.6)))
            t = np.linspace(-1, 1, 9)
            S, T = np.meshgrid(s, t, indexing="ij")
            low = smooth(0, 0.7, S - s0 + (s0 == 0)) * smooth(0, 0.7, s1 - S + (s1 == long))
            u = 0.60 * T
            y = np.sqrt(np.maximum(0, r * r - u * u)) - sunk
            plan = a + d * S[..., None] + side * u[..., None]
            rough = noise(plan, 0.8, 3, 3)
            y = np.where(np.abs(T) > 0.99, -0.06, y * low + 0.035 * rough - 0.02 * (1 - low))
            points = np.stack([plan[..., 0], y, plan[..., 1]], -1)
            f = grid(len(s), 9)
            if lean(points.reshape(-1, 3), f)[:, 1].mean() < 0:
                f = f[:, ::-1]
            # Clay shows where the crust wore off along the crown.
            bare = smooth(0.1, 0.5, noise(plan, 2.4, 8, 2) + 0.35 * (1 - np.abs(T)) - 0.1)
            tint = WHITE * (1 - bare)[..., None] + np.array((0.40, 0.33, 0.27)) * bare[..., None]
            kit.use(SALT, 0.4)
            kit.add(points, f, plan, tint=tint.reshape(-1, 3))
            if s1 - s0 > 1.6:
                p, q = a + d * (s0 + 0.4 * (s0 > 0)), a + d * (s1 - 0.4 * (s1 < long))
                kit.rod((p[0], r - sunk - r, p[1]), (q[0], r - sunk - r, q[1]), r)
        # Old boards hold some of the walls up.
        if rng.uniform() < 0.30:
            s0 = rng.uniform(0.05, 0.4) * long
            kit.use(WOOD, 0.95, GREY)
            for m in range(rng.integers(2, 5)):
                p = a + d * (s0 + 2.1 * m) + side * 0.50
                turn = np.stack([np.array((d[0], 0, d[1])), Y, np.array((side[0], 0, side[1]))])
                turn = turn if np.linalg.det(turn) > 0 else turn * np.array((1, 1, -1))[:, None]
                kit.box((p[0], 0.10 + rng.normal(0, 0.015), p[1]), (2.0, 0.26, 0.035), turned(X, rng.normal(0.06, 0.05)) @ turn, bevel=0.005)
                q = p + side * 0.05
                kit.box((q[0], 0.10, q[1]), (0.07, 0.62, 0.07), turned(X, rng.normal(0, 0.09)) @ turn, bevel=0.006)
    # Brine in shades from fresh green to the pink of the strongest.
    kit.part("brine", 0, DRAPED, chunk=48, shade=False)
    shades = np.array([(0.72, 0.20, 0.22), (0.90, 0.36, 0.33), (0.70, 0.30, 0.15), (0.26, 0.42, 0.34), (0.88, 0.50, 0.42)])
    for i in range(COLUMNS):
        for j in range(ROWS):
            if rng.uniform() < 0.36:
                continue
            u, v = np.meshgrid(np.linspace(0.02, 0.98, 30), np.linspace(0.025, 0.975, 23), indexing="ij")
            a, b, c, d = corner[i, j], corner[i + 1, j], corner[i, j + 1], corner[i + 1, j + 1]
            plan = (a * (1 - u)[..., None] + b * u[..., None]) * (1 - v)[..., None] + (c * (1 - u)[..., None] + d * u[..., None]) * v[..., None]
            edge = np.minimum(np.minimum(u, 1 - u) * WIDE, np.minimum(v, 1 - v) * DEEP)
            shore = 0.55 * smooth(0.2, 5.0, edge) + 0.62 * noise(plan, 9.0, 21, 3) + rng.uniform(0.02, 0.28)
            kit.use(BRINE, 0.0, shades[rng.integers(len(shades))])
            points = np.stack([plan[..., 0], 0 * u + 0.045, plan[..., 1]], -1)
            age = 1 - smooth(0.0, 0.22, shore)
            if lean(points.reshape(-1, 3), grid(30, 23))[:, 1].mean() < 0:
                points, plan, shore, age = points[:, ::-1], plan[:, ::-1], shore[:, ::-1], age[:, ::-1]
            kit.skin(points, shore + 0.05, 0.0, plan, age=age, back=False)
    # Sluices: a frame in a wall with a board to lift.
    kit.part("sluice", 260)
    kit.use(WOOD, 0.9, GREY)
    for s in (-1, 1):
        kit.box((s * 0.42, 0.40, 0), (0.10, 1.40, 0.12), bevel=0.008)
    kit.box((0, 1.02, 0), (1.10, 0.09, 0.13), bevel=0.008)
    kit.box((0, 0.38, 0), (0.74, 0.62, 0.035), bevel=0.005)
    kit.box((0, 0.88, 0), (0.07, 0.56, 0.045), bevel=0.005)
    for s in (-1, 1):
        kit.box((s * 0.80, 0.10, 0), (0.68, 0.55, 0.04), bevel=0.005)
    for s in (-1, 1):
        kit.rod((s * 0.42, 0.0, 0), (s * 0.42, 1.0, 0), 0.08)
    kit.rod((-0.42, 0.45, 0), (0.42, 0.45, 0), 0.06)
    for i, j in ((1, 1), (2, 3), (3, 2), (1, 5), (4, 6), (2, 7), (0, 3)):
        p, q = corner[i, j], corner[i + 1, j]
        m, d = p + (q - p) * 0.22, q - p
        kit.place("sluice", m[0], m[1], -np.arctan2(d[1], d[0]))


def heap(kit, name, high, wide, seed):
    """Salt raked into a cone. Rain gave it a crust and furrows."""
    kit.part(name)
    r = np.linspace(0, 1.08, 15)
    a = np.linspace(0, 2 * np.pi, 41)
    R, A = np.meshgrid(r, a, indexing="ij")
    q = np.stack([np.cos(A), np.sin(A)], -1)
    furrow = noise(np.stack([q[..., 0] * 1.6, q[..., 1] * 1.6, R * 0.35], -1), 0.45, seed, 3)
    y = high * (1.02 - np.sqrt(R * R + 0.012)) + (0.035 * high + 0.03) * furrow * smooth(0, 0.3, R)
    y = np.where(R > 1.0, y - 0.05, np.maximum(y, -0.02 + 0.03 * (1 - R)))
    p = np.stack([wide * R * q[..., 0], y, wide * R * q[..., 1]], -1)
    f = grid(15, 41)
    if lean(p.reshape(-1, 3), f)[:, 1].mean() < 0:
        f = f[:, ::-1]
    grey = smooth(0.05, 0.5, noise(p, 1.6, seed + 2, 3))[..., None]
    kit.use(SALT, 0.25)
    kit.add(p, f, p[..., [0, 2]], tint=(WHITE * (1 - grey) + np.array((0.44, 0.41, 0.38)) * grey).reshape(-1, 3))
    # Balls that touch the flank make the cone solid. The last one touches its foot.
    flank = np.hypot(wide, high)
    for down in np.geomspace(0.22 * high, flank ** 2 / high, 9):
        kit.solid((0, high - down, 0), (0, 0, 0), down * wide / flank - 0.02)


def heaps(kit):
    rng = np.random.default_rng(4)
    for k, (high, wide) in enumerate(((1.75, 2.6), (1.25, 2.1), (3.6, 5.4))):
        heap(kit, f"heap{k}", high, wide, 30 + k)
    for i in range(9):
        for j in range(2):
            if (i, j) in ((3, 1), (7, 0)):
                continue
            kit.place(f"heap{int(rng.uniform() < 0.35)}", -13.5 + 7.2 * j + rng.normal(0, 0.35), 14 + 6.6 * i + rng.normal(0, 0.4), rng.uniform(0, 6.3), rng.uniform(0.88, 1.12))
    for x, z, s in ((-15.5, -31.0, 1.0), (-13.0, -41.0, 0.82)):
        kit.place("heap2", x, z, rng.uniform(0, 6), s)


def mill(kit):
    """A pump mill on a timber tower. The wheel turns about its mark."""
    top = 8.2
    kit.part("tower")
    foot, head = 1.45, 0.24
    at = lambda y: mix(foot, head, y / top)
    for sx in (-1, 1):
        for sz in (-1, 1):
            kit.use(WOOD, 0.85, GREY)
            kit.bar([(sx * at(-0.6), -0.6, sz * at(-0.6)), (sx * at(top), top, sz * at(top))], SQUARE(0.065, 0.065), Z)
            kit.use(CEMENT, 0.9, (0.48, 0.47, 0.45))
            kit.box((sx * foot, 0.02, sz * foot), (0.55, 0.5, 0.55), bevel=0.03)
            kit.rod((sx * at(-0.5), -0.5, sz * at(-0.5)), (sx * at(top), top, sz * at(top)), 0.09)
    kit.use(WOOD, 0.9, GREY)
    levels = (0.5, 2.4, 4.2, 5.8, 7.2)
    for i, y in enumerate(levels):
        h = at(y)
        for s in (-1, 1):
            kit.box((0, y, s * h), (2 * h + 0.1, 0.09, 0.045), bevel=0.005)
            kit.box((s * h, y, 0), (0.045, 0.09, 2 * h + 0.1), bevel=0.005)
        if i < 4:
            g, y1 = at(levels[i + 1]), levels[i + 1]
            for s in (-1, 1):
                for e in (-1, 1):
                    kit.bar([(-e * h, y, s * (h + 0.03 * e)), (e * g, y1, s * (g + 0.03 * e))], SQUARE(0.012, 0.035), Z, caps=False)
                    kit.bar([(s * (h + 0.03 * e), y, -e * h), (s * (g + 0.03 * e), y1, e * g)], SQUARE(0.012, 0.035), X, caps=False)
    # Ladder, landing, rod, pump and the wooden trough that led to the pans.
    for x in (-0.18, 0.18):
        kit.bar([(x, 0.0, at(0) + 0.14), (x, 7.3, at(7.3) + 0.14)], SQUARE(0.02, 0.035), Z)
    for y in np.arange(0.35, 7.2, 0.36):
        kit.box((0, y, at(y) + 0.14), (0.40, 0.035, 0.03), bevel=0)
    for i in range(6):
        kit.box((-0.55 + 0.22 * i, 7.30, 0), (0.20, 0.045, 1.5), bevel=0.004)
    kit.use(STEEL, 0.6)
    kit.tube([(0, 0.9, 0), (0, top + 0.2, 0)], 0.022, 6)
    kit.lathe([(0.0, 0.0), (0.24, 0.0), (0.24, 0.08), (0.15, 0.10), (0.15, 0.95), (0.19, 0.96), (0.19, 1.02), (0.03, 1.05)], 14)
    kit.tube([(0.1, 0.75, 0), (0.85, 0.75, 0)], 0.055, 8)
    kit.use(WOOD, 0.8, GREY)
    for s in (-1, 1):
        kit.box((2.9, 0.62, s * 0.21), (4.6, 0.30, 0.035), bevel=0.004)
    kit.box((2.9, 0.47, 0), (4.6, 0.035, 0.42), bevel=0.004)
    for x in (1.2, 2.9, 4.8):
        for s in (-1, 1):
            kit.bar([(x, -0.4, s * 0.36), (x, 0.46, s * 0.16)], SQUARE(0.035, 0.035), X)
        kit.box((x, 0.42, 0), (0.07, 0.07, 0.6), bevel=0.005)
    kit.solid((2.9, 0.55, 0), (2.2, 0.10, 0.14), 0.07)
    # Head, axle box and tail.
    kit.use(PAINT, 0.7, np.array((0.20, 0.25, 0.24)))
    kit.lathe([(0.0, top - 0.1), (0.20, top - 0.1), (0.20, top), (0.10, top + 0.05), (0.10, top + 0.22), (0, top + 0.22)], 12)
    kit.box((0, top + 0.42, -0.05), (0.30, 0.42, 0.70), bevel=0.05)
    kit.use(STEEL, 0.6)
    for y in (0.36, 0.52):
        kit.tube([(0, top + y, 0.25), (0, top + 0.44, 2.35)], 0.020, 6)
    y, z = np.meshgrid(np.linspace(-0.5, 0.5, 8), np.linspace(0, 1.5, 12), indexing="ij")
    kit.use(PAINT, 0.72, np.array((0.42, 0.10, 0.07)))
    y = y * (0.55 + 0.45 * z / 1.5)
    kit.skin(np.stack([0.03 * np.sin(z * 3), top + 0.44 + y, 1.7 + z], -1), 0.75 + 0.6 * noise(np.stack([y, z], -1), 0.6, 5, 3), 0.002, np.stack([z, y], -1))
    kit.part("rotor")
    hub = np.array((0, top + 0.44, -0.62))
    kit.mark("rotor", hub, Z)
    kit.use(STEEL, 0.55)
    with kit.at((0, 0, 0), np.stack([X, Z, -Y])):
        kit.lathe([(0, -0.18), (0.10, -0.18), (0.13, -0.06), (0.13, 0.10), (0.05, 0.14), (0.05, 0.32), (0, 0.32)], 12)
    a = np.linspace(0, 2 * np.pi, 41)
    for r, z in ((0.72, -0.02), (1.42, -0.02)):
        kit.tube(np.stack([r * np.cos(a), r * np.sin(a), 0 * a + z], 1), 0.014, 5, caps=False)
    for i in range(6):
        t = i * np.pi / 3 + 0.1
        kit.tube([(0.1 * np.cos(t), 0.1 * np.sin(t), 0), (1.42 * np.cos(t), 1.42 * np.sin(t), -0.02)], 0.014, 5, caps=False)
    for i in range(18):
        if i in (4, 11, 12):
            continue
        t = i * np.pi / 9
        r, w = np.meshgrid(np.linspace(0.62, 1.80, 6), np.linspace(-1, 1, 4), indexing="ij")
        half = 0.085 + 0.095 * (r - 0.62) / 1.18
        out, side = np.array((np.cos(t), np.sin(t), 0)), np.array((-np.sin(t), np.cos(t), 0))
        pitch = 0.62 + (0.5 if i == 7 else 0)
        across = (w * half)[..., None]
        bow = (0.030 * (1 - w ** 2))[..., None]
        p = r[..., None] * out + across * (side * np.cos(pitch) + Z * np.sin(pitch)) + bow * (Z * np.cos(pitch) - side * np.sin(pitch))
        kit.use(PAINT, 0.55 + 0.3 * (i % 3 == 0), np.array((0.50, 0.50, 0.47)))
        kit.skin(p, 1.0, 0.0016, np.stack([w * half + i, r], -1))


def relics(kit):
    """The mill that fell over in a storm, a broken store and what the works used."""
    kit.part("bones")
    kit.use(WOOD, 0.95, GREY)
    # The fallen tower rests on its head and on the stumps of its feet.
    with kit.at((0, 0.55, 0), turned(X, np.pi / 2 + 0.06) @ turned(Z, 0.12)):
        for sx in (-1, 1):
            for sz in (-1, 1):
                kit.bar([(sx * 1.3, 0, 0.55 + sz * 0.95), (sx * 0.24, 7.6, 0.2 + sz * 0.2)], SQUARE(0.065, 0.065), Z)
                kit.rod((sx * 1.3, 0, 0.55 + sz * 0.95), (sx * 0.24, 7.6, 0.2 + sz * 0.2), 0.09)
        for y in (0.6, 2.5, 4.3, 6.0):
            h = mix(1.3, 0.24, y / 7.6)
            for s in (-1, 1):
                kit.box((0, y, 0.45 + s * h * 0.75), (2 * h, 0.09, 0.05), bevel=0.005)
            kit.bar([(-h, y, 0.45 + h * 0.75), (h * 0.8, y + 1.7, 0.45 + h * 0.6)], SQUARE(0.012, 0.035), Z)
    kit.use(STEEL, 0.75)
    a = np.linspace(0, 2 * np.pi, 33)
    with kit.at((1.2, 0.28, -9.0), turned(X, np.pi / 2 - 0.22)):
        for r in (0.72, 1.42):
            kit.tube(np.stack([r * np.cos(a), r * np.sin(a), 0.06 * np.sin(2 * a)], 1), 0.014, 5, caps=False)
        for i in range(6):
            t = i * np.pi / 3
            kit.tube([(0, 0, 0), (1.42 * np.cos(t), 1.42 * np.sin(t), 0.05)], 0.014, 5, caps=False)
        for i in (0, 1, 2, 6, 7, 10, 13, 14):
            t = i * np.pi / 9
            r, w = np.meshgrid(np.linspace(0.62, 1.75, 5), np.linspace(-1, 1, 4), indexing="ij")
            out, side = np.array((np.cos(t), np.sin(t), 0)), np.array((-np.sin(t), np.cos(t), 0))
            p = r[..., None] * out + (w * 0.13)[..., None] * (side * 0.85 + Z * 0.5)
            kit.use(PAINT, 0.8, np.array((0.50, 0.50, 0.47)))
            kit.skin(p, 1.0, 0.0016, np.stack([w * 0.13 + i, r], -1))
    # A store for salt, open to the yard.
    kit.part("store")
    long, deep, high = 11.0, 6.0, 2.9
    rng = np.random.default_rng(8)
    kit.use(WOOD, 0.9, GREY)
    for i, x in enumerate(np.linspace(-long / 2, long / 2, 5)):
        for z, h in ((-deep / 2, high), (deep / 2, high), (0, high + 1.5)):
            if (i, z) == (3, 0):
                continue
            kit.box((x, h / 2 - 0.3, z), (0.16, h + 0.6, 0.16), turned(Z, rng.normal(0, 0.012)), bevel=0.012)
            kit.solid((x, h / 2 - 0.3, z), (0.03, h / 2 + 0.25, 0.03), 0.05)
        for s in (-1, 1):
            kit.bar([(x, high, s * deep / 2), (x, high + 1.5, 0)], SQUARE(0.05, 0.08), X)
    for z, y in ((-deep / 2, high), (deep / 2, high), (0, high + 1.5)):
        kit.box((0, y, z), (long + 0.2, 0.14, 0.12), bevel=0.01)
    # Boards of the walls. Many are gone.
    for side in range(3):
        run = long if side == 0 else deep
        for k in range(int(run / 0.215)):
            u = -run / 2 + 0.11 + 0.215 * k
            if rng.uniform() < (0.16 if side == 0 else 0.30):
                continue
            tall = high if side == 0 else high + 1.5 * (1 - abs(u) / (deep / 2))
            low = rng.uniform(0.0, 0.10) if rng.uniform() < 0.85 else rng.uniform(0.4, 1.4)
            turn = turned(Z, rng.normal(0, 0.008))
            kit.use(WOOD, rng.uniform(0.75, 1), GREY * rng.uniform(0.82, 1.1))
            if side == 0:
                kit.box((u, (tall + low) / 2 - 0.02, -deep / 2 - 0.10), (0.20, tall - low, 0.024), turn, bevel=0.004)
            else:
                e = -1 if side == 1 else 1
                kit.box((e * (long / 2 + 0.10), (tall + low) / 2 - 0.02, u), (0.20, tall - low, 0.024), turn @ np.stack([-Z, Y, X]), bevel=0.004)
    kit.solid((0, 1.4, -deep / 2 - 0.1), (long / 2, 1.4, 0.01), 0.04)
    for s in (-1, 1):
        kit.solid((s * (long / 2 + 0.1), 1.4, 0), (0.01, 1.4, deep / 2), 0.04)
    for turn, lost, seed in ((0, 0.30, 5), (np.pi, 0.12, 6)):
        with kit.at((0, high + 1.62, 0), turned(Y, turn)):
            iron_roof(kit, long, deep / 2 + 0.1, 1.55, np.array((0.40, 0.36, 0.33)), wear=0.72, lost=lost, seed=seed, kind=RIBBED, pitch=0.25)
    kit.part("barrow", 160)
    kit.use(WOOD, 0.85, GREY)
    for s in (-1, 1):
        kit.bar([(s * 0.22, 0.42, -0.75), (s * 0.30, 0.55, 0.95)], SQUARE(0.03, 0.03), Y)
        kit.box((s * 0.33, 0.66, 0.0), (0.03, 0.34, 0.95), turned(Z, -0.25 * s), bevel=0.004)
        kit.box((s * 0.26, 0.22, 0.40), (0.05, 0.5, 0.05), bevel=0.004)
    kit.box((0, 0.50, 0), (0.55, 0.03, 0.95), bevel=0.004)
    kit.box((0, 0.66, -0.47), (0.62, 0.34, 0.03), bevel=0.004)
    kit.use(STEEL, 0.7)
    a = np.linspace(0, 2 * np.pi, 21)
    kit.tube(np.stack([0 * a, 0.22 + 0.21 * np.cos(a), -0.78 + 0.21 * np.sin(a)], 1), 0.018, 5, caps=False)
    for i in range(3):
        t = i * np.pi / 3
        kit.tube([(0, 0.22 + 0.2 * np.cos(t), -0.78 + 0.2 * np.sin(t)), (0, 0.22 - 0.2 * np.cos(t), -0.78 - 0.2 * np.sin(t))], 0.009, 4, caps=False)
    kit.solid((0, 0.5, 0), (0.25, 0.10, 0.45), 0.08)


HEAD = 62.0


def jetty(kit):
    """Planks on piles, with rails for the salt tram and a landing at the end."""
    rng = np.random.default_rng(6)
    start = -29.0
    way = np.array([0, 5, 10, 16, 22, 28, 34, 40, 46, 52, HEAD - 9.4, HEAD - 9.0, HEAD - 4.5, HEAD])
    half = np.where(way >= HEAD - 9.0, 5.0, 2.2)
    rise = 0.30 * smooth(0, 9, way) - 0.70 * smooth(12, 48, way)
    bore = Bore(kit, "jetty", np.stack([start - way, 0 * way, rise, half, 0 * way, 0 * way], 1), last=LEVEL)
    # Across the deck is +Z here, for the way runs towards -X.
    x = lambda s: start - s
    wide = lambda s: 5.0 if s >= HEAD - 9.0 else 2.2
    kit.part("deck", 0, LINED)
    # The first planks lie below the sand of the yard.
    s = 3.2
    while s < HEAD - 0.1:
        w = rng.uniform(0.17, 0.24)
        h = wide(s)
        gone = rng.uniform() < 0.035
        if not gone:
            for a, b in (((-h, h),) if h < 3 else ((-h, 0.0), (0.0, h))):
                ragged = rng.uniform(-0.05, 0.09, 2)
                kit.use(WOOD, rng.uniform(0.75, 1), GREY * rng.uniform(0.78, 1.12))
                kit.box((x(s + w / 2), -0.034 + rng.normal(0, 0.002), (a + b) / 2 + (ragged[1] - ragged[0]) / 2), (w - 0.014, 0.065, b - a + ragged.sum()),
                        turned(X, rng.normal(0, 0.0008)) @ turned(Y, rng.normal(0, 0.006)), bevel=0.006)
        s += w
    # Beams below, kerbs above.
    kit.part("frame", 0, LINED)
    kit.use(WOOD, 0.75, GREY * 0.8)
    joints = np.arange(1.0, HEAD + 0.1, 0.5)
    for z in (-1.7, -0.6, 0.6, 1.7):
        for a in range(0, len(joints) - 10, 10):
            kit.box((x(joints[a] + 2.5), -0.21, z), (4.98, 0.28, 0.14), bevel=0.012)
    for s0 in np.arange(5.0, HEAD - 10, 5.0):
        for e in (-1, 1):
            if (round(s0), e) in ((20, 1), (35, -1)):
                continue
            kit.box((x(s0 + 2.5), 0.11, e * 2.08), (4.9, 0.17, 0.17), turned(X, rng.normal(0, 0.05)), bevel=0.02)
            kit.solid((x(s0 + 2.5), 0.10, e * 2.08), (2.40, 0.05, 0.05), 0.04)
    for z in (-4.88, 4.88):
        kit.box((x(HEAD - 4.5), 0.11, z), (8.8, 0.17, 0.17), bevel=0.02)
        kit.solid((x(HEAD - 4.5), 0.10, z), (4.35, 0.05, 0.05), 0.04)
    for z in (-3.4, 3.2):
        kit.box((x(HEAD - 0.12), 0.11, z), (0.17, 0.17, 3.0), bevel=0.02)
        kit.solid((x(HEAD - 0.12), 0.10, z), (0.05, 0.05, 1.45), 0.04)
    # Piles in pairs, some of them higher than the deck. Wet feet are dark.
    kit.part("piles", 0, LINED)
    bents = [6.0, 11.0, 16.0, 21.0, 26.0, 31.0, 36.0, 41.0, 46.0, 51.0]
    rows = [(s, z) for s in bents for z in (-1.95, 1.95)] + [(s, z) for s in (HEAD - 8.6, HEAD - 4.5, HEAD - 0.5) for z in (-4.7, -1.6, 1.6, 4.7)]
    for s, z in rows:
        tall = rng.uniform(0.55, 1.05) if abs(z) != 1.6 and rng.uniform() < 0.42 else -0.35
        out = np.sign(z) * 0.36 if tall > 0 else 0
        lean_ = rng.normal(0, 0.012, 2) + (0, np.sign(z) * 0.05)
        r = rng.uniform(0.13, 0.17)
        p = [(x(s) + lean_[0] * (tall - y) * 0, y, z + out + lean_[1] * (tall - y)) for y in (tall, -0.6, -1.9, -2.6, -3.6, -11.0)]
        kit.use(WOOD, 0.85, GREY * 0.92)
        kit.tube(p[:3], (r * 0.94, r, r), 9)
        kit.use(WOOD, 0.35, TAR)
        kit.tube(p[2:], (r * 1.03, r * 1.10, r * 1.06, r), 9, caps=False)
        kit.rod((x(s), tall - 0.1, z + out), (x(s), -7.0, z + out + lean_[1] * 7), r)
        if tall > 0:
            kit.use(ROPE, 0.8, (0.42, 0.36, 0.27))
            if rng.uniform() < 0.5:
                a = np.linspace(0, 2 * np.pi * 4, 60)
                kit.tube(np.stack([x(s) + (r + 0.015) * np.cos(a), 0.16 + 0.036 * a / 2 / np.pi, z + out + (r + 0.015) * np.sin(a)], 1), 0.017, 5)
    kit.use(WOOD, 0.6, TAR * 1.4)
    for s in bents:
        kit.box((x(s), -0.48, 0), (0.22, 0.24, 4.6), bevel=0.02)
        e = 1 if round(s) % 2 else -1
        kit.bar([(x(s) + 0.16, -0.6, -1.95 * e), (x(s) + 0.16, -2.7, 2.0 * e)], SQUARE(0.03, 0.09), X)
    for s in (HEAD - 8.6, HEAD - 4.5, HEAD - 0.5):
        kit.box((x(s), -0.48, 0), (0.24, 0.24, 9.9), bevel=0.02)
        for e in (-1, 1):
            kit.bar([(x(s) + 0.17 * e, -0.6, -4.6 * e), (x(s) + 0.17 * e, -2.9, 1.5 * e)], SQUARE(0.03, 0.09), X)
    # A ladder down to the water.
    for z in (-0.25, 0.25):
        kit.box((x(HEAD + 0.12), -1.5, z), (0.06, 3.9, 0.07), bevel=0.006)
    for y in np.arange(-3.2, 0.3, 0.33):
        kit.box((x(HEAD + 0.12), y, 0), (0.045, 0.05, 0.5), bevel=0.004)
    # Rails of the tram.
    kit.part("rails", 300, LINED)
    kit.use(STEEL, 0.7)
    rail = [(-0.035, 0), (0.035, 0), (0.035, 0.008), (0.006, 0.014), (0.006, 0.042), (0.017, 0.048), (0.017, 0.060), (-0.017, 0.060), (-0.017, 0.048), (-0.006, 0.042), (-0.006, 0.014), (-0.035, 0.008)]
    for z in (0.95, 1.55):
        kit.bar([(x(s), 0, z) for s in np.arange(1.0, HEAD - 2.0, 3.0)], rail, Y)
    # A derrick for baskets on the landing.
    kit.part("derrick", 0, LINED)
    c = np.array((x(HEAD - 2.2), 0, -3.4))
    kit.use(WOOD, 0.85, GREY)
    kit.box(c + (0, 1.9, 0), (0.24, 3.9, 0.24), bevel=0.02)
    kit.solid(c + (0, 1.6, 0), (0.05, 1.6, 0.05), 0.08)
    for d in ((1.5, 0), (0, 1.3)):
        kit.bar([c + (d[0], 0.05, d[1]), c + (0.06 * np.sign(d[0]), 1.7, 0.06 * np.sign(d[1]))], SQUARE(0.06, 0.06), (0.3, 1, 0.2))
    tip = c + (-3.0, 4.3, -1.6)
    kit.bar([c + (-0.1, 1.0, -0.05), tip], SQUARE(0.075, 0.075), Y)
    kit.use(STEEL, 0.7)
    kit.tube([c + (0, 3.85, 0), tip], 0.012, 5)
    kit.tube([tip, tip - (0, 2.6, 0)], 0.010, 5)
    a = np.linspace(-2.4, 1.6, 9)
    kit.tube(np.stack([tip[0] + 0.09 * np.cos(a), tip[1] - 2.72 + 0.09 * np.sin(a), 0 * a + tip[2]], 1), 0.016, 6)
    with kit.at(c + (0.16, 0.95, 0), np.stack([Y, Z, X])):
        kit.lathe([(0, -0.22), (0.16, -0.22), (0.16, -0.19), (0.07, -0.18), (0.07, 0.18), (0.16, 0.19), (0.16, 0.22), (0, 0.22)], 14)
    kit.tube([c + (0.16, 0.95, 0.22), c + (0.16, 0.95, 0.40), c + (0.16, 0.65, 0.40), c + (0.16, 0.65, 0.58)], 0.014, 6)


def tram(kit):
    """The rails through the yard, on sleepers sunk in the crust, and two tubs."""
    rng = np.random.default_rng(15)
    path = np.array([(-29.5, 1.25), (-24, 1.25), (-20.5, 2.6), (-18.6, 6.5), (-18.2, 12), (-18.2, 40), (-18.4, 72)])
    from tunnel import curve
    line = curve(np.column_stack([path, np.zeros((len(path), 4))]), 1.1)[:, :2]
    d = unit(np.gradient(line, axis=0))
    side = np.stack([-d[:, 1], d[:, 0]], 1)
    kit.part("track", 300, DRAPED, chunk=30, shade=False)
    kit.use(STEEL, 0.75)
    for s in (-0.3, 0.3):
        p = line + side * s
        kit.bar(np.stack([p[:, 0], 0 * d[:, 0] + 0.035, p[:, 1]], 1), [(-0.02, -0.05), (0.02, -0.05), (0.02, 0.05), (-0.02, 0.05)], Y)
    kit.use(WOOD, 0.95, GREY * 0.85)
    for k in range(1, len(line) - 1):
        if rng.uniform() < 0.12:
            continue
        kit.box((line[k, 0], 0.0 + rng.normal(0, 0.012), line[k, 1]), (1.15, 0.10, 0.17), turned(Y, -np.arctan2(side[k, 1], side[k, 0]) + rng.normal(0, 0.04)), bevel=0.012)
    kit.part("tub", 300)
    kit.use(STEEL, 0.6)
    for z in (-0.42, 0.42):
        for sx in (-1, 1):
            with kit.at((sx * 0.30, 0.24, z), np.stack([Y * -sx, X * sx, Z])):
                kit.lathe([(0, -0.04), (0.19, -0.04), (0.19, 0.0), (0.16, 0.012), (0.15, 0.05), (0.04, 0.05), (0.04, 0.09), (0, 0.09)], 16)
        kit.tube([(-0.3, 0.24, z), (0.3, 0.24, z)], 0.025, 6)
    for sx in (-1, 1):
        kit.box((sx * 0.20, 0.38, 0), (0.07, 0.12, 1.65), bevel=0.01)
    for z in (-0.80, 0.80):
        kit.box((0, 0.38, z), (0.5, 0.14, 0.07), bevel=0.01)
        kit.bar([(-0.2, 0.42, z * 0.9), (0, 0.72, z * 0.9), (0.2, 0.42, z * 0.9)], SQUARE(0.02, 0.025), Z)
    t = np.linspace(-1, 1, 17)
    section = np.stack([0.62 * np.sign(t) * np.abs(t) ** 0.62, 0.55 + 0.72 * np.abs(t) ** 1.7], 1)
    z = np.linspace(-0.70, 0.70, 7)
    P = np.stack([np.broadcast_to(section[None, :, 0], (7, 17)), np.broadcast_to(section[None, :, 1], (7, 17)), np.broadcast_to(z[:, None], (7, 17))], -1)
    kit.use(PAINT, 0.88, np.array((0.20, 0.24, 0.25)))
    uv = np.stack([P[..., 2] + 2, np.broadcast_to(t[None] * 1.1, (7, 17))], -1)
    kit.skin(P, 0.6 + 0.7 * noise(uv, 0.5, 77, 3), 0.006, uv)
    for e in (-0.70, 0.70):
        u, v = np.meshgrid(np.linspace(-1, 1, 11), np.linspace(0, 1, 7), indexing="ij")
        top, low = 1.27, 0.55 + 0.72 * np.abs(u) ** 2.74
        kit.skin(np.stack([0.62 * u, low + (top - low) * v, 0 * u + e], -1), 1.0, 0.006, np.stack([u, v], -1))
    kit.solid((0, 0.80, 0), (0.38, 0.30, 0.60), 0.12)


def saltworks():
    kit = Kit("saltworks", 51)
    pans(kit)
    heaps(kit)
    mill(kit)
    relics(kit)
    jetty(kit)
    tram(kit)
    for x, z, yaw in ((-6.0, -20.0, 0.35), (4.0 + WIDE * 3 + 4.5, NEAR + DEEP * 6 + 4.0, 0.62), (LEFT + 6.0, NEAR - 8.0, 0.15)):
        kit.place("tower", x, z, yaw)
        kit.place("rotor", x, z, yaw)
    kit.place("bones", LEFT + WIDE * 5 + 8.5, NEAR + DEEP * 3 + 10, 2.3)
    kit.place("store", -11.0, -56.0, np.pi / 2 + 0.05)
    kit.place("heap1", -11.6, -57.4, 1.0, 0.9)
    kit.place("barrow", -9.4, 21.5, 0.7)
    kit.place("barrow", -6.2, -47.5, 2.4)
    kit.place("tub", -18.2, 31.0, 0.0, rise=0.05)
    kit.place("tub", -18.25, 34.2, 0.02, rise=0.05)
    kit.part("drifts", 200, DRAPED, SOFT)
    banks(kit, [(((-32.0, -2.4), (-36.5, -2.4)), 0.24, 1.0), (((-36.5, 2.4), (-32.0, 2.4)), 0.24, 1.0)], 5)
    kit.bake(samples=80, ground=0.75)
    kit.write(0.018)


if __name__ == "__main__":
    saltworks()
