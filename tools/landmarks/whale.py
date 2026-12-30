"""The bones of a whale high on Long Beach, half under the sand.

Run python3 tools/landmarks/whale.py. The spine runs along X with the skull at -X.
"""
from kit import *
from nature import limb

BONE = np.array((0.66, 0.62, 0.55))


def curve(points, count=14):
    """A smooth line through a few points."""
    points = np.asarray(points, "f8")
    s = np.linspace(0, len(points) - 1, count)
    i = np.clip(np.floor(s).astype(int), 0, len(points) - 2)
    f = (s - i)[:, None]
    p = np.vstack([2 * points[0] - points[1], points, 2 * points[-1] - points[-2]])
    a, b, c, d = p[i], p[i + 1], p[i + 2], p[i + 3]
    return 0.5 * (2 * b + (c - a) * f + (2 * a - 5 * b + 4 * c - d) * f ** 2 + (3 * b - 3 * c + d - a) * f ** 3)


def bone(kit, path, radius, seed, sides=9, solid=0.0, flat=1.0):
    """Swollen at its ends, and rough where they are broken."""
    path = curve(path)
    s = np.linspace(0, 1, len(path))
    r = np.interp(s, np.linspace(0, 1, len(radius)), radius)
    p = limb(kit, path, r, seed, sides, 0.0, 0.012, flat)
    if solid:
        for k in range(3):
            kit.rod(path[k * 4], path[min(k * 4 + 5, len(path) - 1)], solid)
    return p


def spine(x):
    """Where the middle of a joint lies, and which way the spine runs."""
    z = 0.55 * np.sin(x * 0.33 + 0.4)
    return np.array((x, np.interp(x, (-4, 0, 4, 9.5), (0.34, 0.30, 0.16, -0.12)), z)), np.arctan2(-0.55 * 0.33 * np.cos(x * 0.33 + 0.4), 1)


def vertebra(kit, k, size, rng):
    """A drum with a tall spine and two wings, worn and chipped."""
    a, v = np.meshgrid(np.linspace(0, 2 * np.pi, 19), np.array((0, 0.55, 0.96, 1.0, 1.0, 1.0, 0.96, 0.55, 0)), indexing="ij")
    along = np.array((-0.44, -0.5, -0.5, -0.42, 0.0, 0.42, 0.5, 0.5, 0.44))[None] * size * 1.05
    waist = np.array((0, 0.55, 0.98, 1.04, 0.84, 1.04, 0.98, 0.55, 0))[None]
    ring = np.stack([np.cos(a), np.sin(a)], -1)
    r = 0.56 * size * waist * (1 + 0.10 * noise(ring + k, 0.8, 100 + k, 2))
    p = np.stack([np.broadcast_to(along, r.shape), r * np.sin(a) * 0.92, r * np.cos(a)], -1)
    f = grid(*p.shape[:2])
    f = f if (lean(p.reshape(-1, 3), f) * p.reshape(-1, 3)).sum() > 0 else f[:, ::-1]
    kit.add(p, f, p[..., [0, 1]] * 2 + p[..., 2:] * (1, 0))
    if rng.random() < 0.8:
        up = size * rng.uniform(0.7, 1.5)
        limb(kit, [(0, 0.4 * size, 0), (0.12 * size, 0.55 * size + up * 0.5, 0.02), (0.30 * size, 0.5 * size + up, 0.03)], np.array((0.17, 0.12, 0.09)) * size, 120 + k, 7, 0)
    for side in (-1, 1):
        if rng.random() < 0.85:
            wide = size * rng.uniform(0.7, 1.35)
            limb(kit, [(0, 0.05 * size, side * 0.42 * size), (0.05 * size, 0.08 * size, side * (0.45 * size + wide * 0.55)), (0.1 * size, -0.02, side * (0.45 * size + wide))], np.array((0.15, 0.115, 0.10)) * size, 140 + 2 * k + (side > 0), 7, 0)
    kit.solid((0, 0, 0), (0.18 * size, 0, 0), 0.52 * size)


def skull(kit):
    """A broad brain case that runs out into a long flat beak."""
    kit.use(STONE, 0.45, BONE * 0.97)
    s, a = np.meshgrid(np.linspace(0, 1, 44), np.linspace(0, 2 * np.pi, 41), indexing="ij")
    wide = np.interp(s, (0, 0.03, 0.12, 0.24, 0.34, 0.46, 0.7, 0.93, 1), (0.05, 0.42, 0.80, 0.98, 0.74, 0.42, 0.31, 0.16, 0.03))
    high = np.interp(s, (0, 0.03, 0.12, 0.24, 0.34, 0.46, 0.7, 0.93, 1), (0.05, 0.38, 0.62, 0.60, 0.42, 0.26, 0.17, 0.09, 0.02))
    c, d = np.cos(a), np.sin(a)
    r = (np.abs(c) ** 2.6 + np.abs(d) ** 2.6) ** (-1 / 2.6)
    x = -s * 4.3
    y = high * r * d + 0.10 * np.sin(s * np.pi) - 0.10 * s
    z = wide * r * c
    # A groove along the beak, the sockets of the eyes and the hole for the breath.
    top = np.clip(d, 0, 1)
    y = y - 0.15 * np.exp(-(z / 0.11) ** 2) * smooth(0.36, 0.5, s) * top - 0.26 * np.exp(-((s - 0.36) / 0.045) ** 2 - (z / 0.20) ** 2) * top
    socket = np.exp(-((s - 0.25) / 0.045) ** 2 - ((y + 0.02) / 0.16) ** 2) * (np.abs(c) > 0.5)
    z = z - np.sign(z) * 0.34 * socket
    p = np.stack([x, y, z], -1)
    p = p + 0.035 * np.stack([noise(p, 0.5, 160 + k, 4) for k in range(3)], -1) * smooth(0, 0.05, s)[..., None]
    p[:, -1] = p[:, 0]
    f = grid(*p.shape[:2])
    q = p.reshape(-1, 3)
    f = f if (lean(q, f) * (q - (0, 0, 0)) * (0, 1, 1)).sum() > 0 else f[:, ::-1]
    kit.add(p, f, np.stack([x + z, y + z], -1) * 1.0)
    kit.solid((-0.95, 0, 0), (0.55, 0.16, 0.42), 0.38)
    kit.solid((-3.0, -0.10, 0), (1.0, 0.0, 0.10), 0.18)
    return p.reshape(-1, 3)


def whale():
    kit = Kit("whale", 91)
    rng = np.random.default_rng(91)
    kit.part("skull", 600, DRAPED)
    turn = turned(Z, 0.05) @ turned(X, 0.16) @ turned(Y, -0.10)
    head = np.array((-4.4, 0.34, 0.12))
    with kit.at(head, turn):
        skull(kit)
    # Both halves of the lower jaw: one still stands like a gate post, one fell.
    kit.part("jaws", 700, DRAPED)
    kit.use(STONE, 0.35, BONE)
    bone(kit, [(-4.6, -0.6, 2.1), (-5.0, 0.9, 2.6), (-6.0, 2.3, 2.7), (-7.4, 3.2, 2.3)], (0.17, 0.25, 0.19, 0.075), 170, 11, 0.17, 0.72)
    bone(kit, [(-3.6, 0.05, -1.7), (-5.2, 0.10, -2.5), (-6.9, 0.10, -2.5), (-8.3, -0.02, -1.7)], (0.16, 0.24, 0.18, 0.07), 173, 11, 0.16, 0.8)

    kit.part("spine", 420, DRAPED)
    x = -3.7
    for k in range(17):
        size = np.interp(x, (-4, 1, 5, 9), (0.40, 0.54, 0.44, 0.22)) * rng.uniform(0.94, 1.05)
        at, yaw = spine(x)
        kit.use(STONE, rng.uniform(0.2, 0.8), BONE * rng.uniform(0.86, 1.04))
        if k not in (4, 11):
            with kit.at(at, turned(X, rng.normal(0, 0.16)) @ turned(Z, rng.normal(0, 0.05)) @ turned(Y, yaw + rng.normal(0, 0.10))):
                vertebra(kit, k, size, rng)
        x += size * rng.uniform(1.25, 1.5)

    kit.part("ribs", 600, DRAPED)
    for k in range(10):
        x = -2.9 + 0.66 * k
        at, _ = spine(x)
        tall = np.interp(k, (0, 3, 6, 9), (1.35, 2.25, 2.05, 1.15)) * rng.uniform(0.92, 1.06)
        for side in (-1, 1):
            kit.use(STONE, rng.uniform(0.2, 0.8), BONE * rng.uniform(0.84, 1.04))
            back = rng.uniform(0.0, 0.35)
            if side > 0:
                # The seaward side still stands, some of it broken off.
                keep = 0.55 if k in (2, 7) else 1.0
                # They rise out of the sand and close in over the spine.
                line = np.array([(0, -0.45, 0.95), (0.04, 0.35 * tall, 1.50), (0.12 + back * 0.5, 0.80 * tall, 1.32), (0.26 + back, 1.10 * tall, 0.50)])
                line = curve(line, 12)[: max(5, int(12 * keep))]
                bone(kit, line + (at[0], 0, at[2]), (0.105, 0.098, 0.080, 0.040), 180 + k, 9, 0.06, 0.55)
            elif k not in (0, 5):
                # The other side has fallen outwards and lies in the sand.
                a = rng.normal(0, 0.22)
                line = np.array([(0, 0.05, -0.6), (a * 0.6, 0.16, -1.2), (a * 1.4, 0.10, -1.9), (a * 2.4, rng.uniform(-0.16, 0.05), -2.5)])
                bone(kit, line + (at[0], 0, at[2]), (0.10, 0.095, 0.075, 0.040), 200 + k, 8, 0, 0.6)
    # Sand gathers between the ribs and along the spine.
    kit.part("drifts", 200, DRAPED, SOFT)
    kit.use(SAND, 1.0, (1, 1, 1))
    u, v = np.meshgrid(np.linspace(-4.2, 7.6, 60), np.linspace(-1, 1, 21), indexing="ij")
    middle = np.stack([spine(s)[0] for s in u[:, 0]])
    plan = np.stack([u, middle[:, 2:3] + 0.25 + v * 2.0], -1)
    high = (0.26 * np.exp(-(v / 0.42) ** 2) + 0.10 * noise(plan, 1.4, 7, 3)) * smooth(0, 1.4, u + 4.2) * smooth(0, 2.6, 7.6 - u) * (1 - np.abs(v) ** 3)
    p = np.stack([plan[..., 0], np.maximum(high, 0) + 0.012 - 0.05 * np.abs(v) ** 6, plan[..., 1]], -1)
    f = grid(*u.shape)
    f = f if lean(p.reshape(-1, 3), f)[:, 1].sum() > 0 else f[:, ::-1]
    kit.add(p, f, plan, age=np.clip(high * 9, 0, 1).reshape(-1, 1), light=0.92)
    kit.bake(samples=110, ground=0.45)
    kit.write(0.012)


if __name__ == "__main__":
    whale()
