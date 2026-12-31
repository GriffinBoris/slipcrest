"""The conveyor and the screen that were left in the gravel pit.

Run python3 tools/landmarks/screen.py. Gravel came in over the ramp at +X, fell
through the shaking decks and rode the belt up towards -X, onto the heap that
tools/island/places.py keeps below the head of it.
"""
from kit import *

OCHRE, GREEN, RUBBER = np.array((0.40, 0.27, 0.075)), np.array((0.13, 0.17, 0.14)), np.array((0.050, 0.049, 0.048))
TAIL, HEAD, WIDE, DEEP = np.array((8.0, 1.15, 0.0)), np.array((-27.0, 10.3, 0.0)), 0.78, 0.95
ANGLE = lambda a: [(0, 0), (a, 0), (a, 0.014), (0.014, 0.014), (0.014, a), (0, a)]
CHANNEL = lambda a, b: [(0, -a), (b, -a), (b, -a + 0.016), (0.016, -a + 0.016), (0.016, a - 0.016), (b, a - 0.016), (b, a), (0, a)]


def brace(kit, a, b, size=0.07, up=Y, solid=False):
    """A piece of rolled angle from one point to another."""
    kit.bar([a, b], ANGLE(size), up, caps=False)
    if solid:
        kit.rod(a, b, size * 0.8)


def conveyor(kit):
    long = np.linalg.norm(HEAD - TAIL)
    run = (HEAD - TAIL) / long
    over = np.cross(Z, run) * -1
    over = over if over[1] > 0 else -over
    at = lambda s, z, y: TAIL + run * s + over * y + Z * z
    bays = 23
    s = np.linspace(0, long, bays + 1)
    kit.part("belt", 0)
    # Two lattice girders carry the rollers. One panel took a blow and hangs.
    for side in (-1, 1):
        kit.use(PAINT, 0.82, OCHRE)
        for y in (0, -DEEP):
            kit.bar([at(q, side * WIDE, y) for q in s], ANGLE(0.11), over, caps=False)
        for k in range(bays + 1):
            kit.use(PAINT, 0.74 + 0.2 * kit.rng.uniform(), OCHRE)
            brace(kit, at(s[k], side * WIDE, 0), at(s[k], side * WIDE, -DEEP), 0.06, run)
            if k < bays and (side, k) != (1, 6):
                a, b = (0, -DEEP) if k % 2 else (-DEEP, 0)
                brace(kit, at(s[k], side * WIDE, a), at(s[k + 1], side * WIDE, b), 0.055, Z)
    kit.use(STEEL, 0.8)
    for k in range(bays + 1):
        brace(kit, at(s[k], -WIDE, -DEEP), at(s[k], WIDE, -DEEP), 0.06, run)
    # Rollers in a trough above and flat ones below for the belt that comes back.
    for q in np.arange(0.9, long - 0.5, 1.45):
        kit.use(STEEL, 0.55, (0.42, 0.40, 0.38))
        kit.tube([at(q, -0.24, 0.17), at(q, 0.24, 0.17)], 0.055, 8)
        for side in (-1, 1):
            kit.tube([at(q, side * 0.27, 0.18), at(q, side * 0.66, 0.36)], 0.055, 8)
            brace(kit, at(q, side * 0.68, 0.0), at(q, side * 0.69, 0.40), 0.05, run)
        if q % 2.9 < 1.45:
            kit.tube([at(q, -0.66, -DEEP + 0.16), at(q, 0.66, -DEEP + 0.16)], 0.045, 7)
    # The belt tore. The lower end still lies in its trough, the upper one slid back and hangs over a girder.
    def strip(first, last, seed, end, sag=0.0):
        q, z = np.linspace(first, last, int((last - first) / 0.22) + 2), np.linspace(-0.62, 0.62, 9)
        Q, V = np.meshgrid(q, z, indexing="ij")
        lift = 0.225 + 0.46 * np.maximum(0, np.abs(V) - 0.25) - 0.022 * np.sin(np.pi * Q / 1.45) ** 2 - sag * smooth(last - 2.4, last, Q) + 0.015 * noise(np.stack([Q, V], -1), 0.8, seed, 2)
        p = TAIL + run * Q[..., None] + over * lift[..., None] + Z * V[..., None]
        tear = last - Q - 0.5 - 0.7 * noise(np.stack([V * 1.4, 0 * V + seed], -1), 0.8, seed, 2)
        uv = np.stack([V, Q], -1)
        kit.skin(p[:, ::-1], tear[:, ::-1] if end else 1.0, 0.016, uv[:, ::-1])
    kit.use(PAINT, 0.10, RUBBER)
    strip(0.1, 20.6, 41, True, 0.10)
    strip(24.5, long - 0.1, 42, False)
    low = np.array([at(24.6, 0.15, 0.24), at(24.0, 0.6, 0.38), at(23.7, 0.98, 0.10), at(23.65, 1.03, -0.9), at(23.7, 1.05, -2.1), at(23.62, 1.02, -3.0)])
    V = np.linspace(-0.55, 0.55, 6)
    edge = low[:, None] + run * V[None, :, None] + 0.05 * noise(np.stack(np.meshgrid(np.arange(6.0), V, indexing="ij"), -1), 1.2, 8, 2)[..., None] * Z
    kit.skin(edge, np.minimum(1, np.arange(6.0)[::-1][:, None] + 0.35 + 0.5 * noise(np.stack([V * 2, V * 0], -1), 0.7, 9)[None]), 0.016, np.stack(np.broadcast_arrays(V[None], np.arange(6.0)[:, None] * 0.8), -1))
    # Drums, the housing of the drive and its hood.
    kit.use(STEEL, 0.6)
    for q, r in ((-0.1, 0.24), (long + 0.05, 0.30)):
        kit.tube([at(q, -0.70, -0.05), at(q, 0.70, -0.05)], r, 16)
        kit.tube([at(q, -0.98, -0.05), at(q, 0.98, -0.05)], 0.05, 8)
    kit.use(PAINT, 0.72, GREEN)
    kit.box(at(long - 0.25, 1.22, -0.05), (0.75, 0.62, 0.42), np.stack([run, over, Z]), 0.03)
    kit.tube([at(long - 1.0, 1.2, 0.05), at(long - 0.4, 1.2, 0.05)], 0.21, 12)
    kit.use(SHEET, 0.80, OCHRE * 0.9)
    a = np.linspace(-0.4, 2.0, 9)
    hood = np.stack([at(long + 0.05, 0, -0.05) + run * (0.52 * np.sin(t)) + over * (0.52 * np.cos(t)) for t in a])
    kit.skin(np.stack([hood + Z * z for z in np.linspace(-0.82, 0.82, 5)], 1), 1.0, 0.006, np.stack(np.broadcast_arrays(np.linspace(0, 1.6, 5)[None], a[:, None] * 0.5), -1))
    # Three bents hold it up. Their feet stand in old sleepers.
    for q, spread in ((9.5, 0.95), (20.5, 1.5), (31.0, 2.1)):
        top = at(q, 0, -DEEP)
        kit.use(PAINT, 0.84, OCHRE)
        feet = []
        for side in (-1, 1):
            head, foot = at(q, side * WIDE, -DEEP), np.array((top[0] + 0.1, -0.45, side * (WIDE + spread)))
            feet.append(foot)
            kit.bar([head, foot], CHANNEL(0.085, 0.07), X, caps=False)
            kit.rod(head, foot, 0.10)
        for k, (u, v) in enumerate(((0.12, 0.50), (0.50, 0.86))):
            if top[1] < 3 and k:
                break
            for side in (0, 1):
                a, b = (at(q, d * WIDE, -DEEP) for d in ((-1, 1) if side else (1, -1)))
                brace(kit, a + (feet[side] - a) * u, b + (feet[1 - side] - b) * v, 0.06, X)
            brace(kit, *(at(q, d * WIDE, -DEEP) * (1 - v) + feet[k2] * v for d, k2 in ((-1, 0), (1, 1))), 0.06, X, solid=True)
        kit.use(WOOD, 0.9, (0.36, 0.33, 0.30))
        kit.box((top[0] + 0.1, 0.02, 0), (0.30, 0.26, 2 * (WIDE + spread) + 0.9), turned(Y, 0.03), 0.02)
    # A plank walk with a rail along the upper half.
    for k, q in enumerate(np.arange(15.5, long - 1.2, 2.4)):
        if k != 4:
            kit.use(WOOD, 0.85, np.array((0.44, 0.42, 0.39)) * kit.rng.uniform(0.8, 1.1))
            kit.box(at(q + 1.2, -WIDE - 0.36, -0.12 - 0.05 * (k == 5)), (2.36, 0.045, 0.44), np.stack([run, over, Z]) @ turned(X, 0.05 * kit.rng.normal()), 0.006)
        kit.use(STEEL, 0.75)
        brace(kit, at(q, -WIDE, -0.16), at(q, -WIDE - 0.62, -0.16), 0.05, run)
        kit.tube([at(q, -WIDE - 0.60, -0.16), at(q, -WIDE - 0.60, 0.90)], 0.022, 6)
    kit.tube([at(q, -WIDE - 0.60, 0.90 - 0.03 * np.sin(q)) for q in np.linspace(15.5, long - 1.6, 12)], 0.022, 6)
    middle = (TAIL + HEAD) / 2 - over * (DEEP / 2 - 0.1)
    with kit.at(middle, np.stack([run, over, np.cross(run, over)])):
        kit.solid((0, 0, 0), (long / 2, DEEP / 2 + 0.05, WIDE), 0.12)


def screen(kit):
    """A box on springs between four legs, with two decks of wire, chutes below it and a hopper on top."""
    kit.part("screen", 0)
    legs = [(x, z) for x in (9.6, 15.2) for z in (-1.55, 1.55)]
    kit.use(PAINT, 0.80, GREEN)
    for x, z in legs:
        kit.bar([(x, -0.5, z), (x, 4.5, z)], CHANNEL(0.10, 0.09), X, caps=False)
        kit.rod((x, -0.4, z), (x, 4.4, z), 0.12)
    for y in (2.1, 4.45):
        for a, b in ((0, 1), (2, 3), (0, 2), (1, 3)):
            kit.bar([(legs[a][0], y, legs[a][1]), (legs[b][0], y, legs[b][1])], CHANNEL(0.09, 0.07), Y, caps=False)
    for z in (-1.55, 1.55):
        kit.use(PAINT, 0.88, GREEN)
        brace(kit, (9.6, 0.1, z), (15.2, 2.0, z), 0.07, Z)
        brace(kit, (15.2, 0.1, z), (9.6, 2.0, z), 0.07, Z)
    # The box leans towards the belt, so that what is too coarse walks off its lower end.
    lean_ = turned(Z, 0.23)
    with kit.at((12.3, 3.35, 0), lean_):
        for z in (-1.22, 1.22):
            kit.use(PAINT, 0.78, OCHRE)
            kit.box((0, 0, z), (5.4, 1.25, 0.05), bevel=0.008)
            for x in np.linspace(-2.4, 2.4, 7):
                kit.box((x, 0, z + 0.06 * np.sign(z)), (0.07, 1.22, 0.08), bevel=0.006)
        kit.use(STEEL, 0.7)
        for y in (0.30, -0.35):
            for x in np.linspace(-2.6, 2.6, 27):
                kit.tube([(x, y, -1.2), (x, y, 1.2)], 0.014, 5, caps=False)
            for z in np.linspace(-1.1, 1.1, 12):
                if y < 0 or abs(z - 0.5) > 0.3:
                    kit.tube([(-2.6, y + 0.02, z), (2.6, y + 0.02, z)], 0.014, 5, caps=False)
        for x in (-1.7, 0, 1.7):
            kit.tube([(x, -0.52, -1.35), (x, -0.52, 1.35)], 0.075, 10)
        # The shaft with its weights, and the wheel that drove it.
        kit.tube([(0.2, 0.02, -1.75), (0.2, 0.02, 1.45)], 0.10, 12)
        with kit.at((0.2, 0.02, -1.62), np.stack([X, Z, -Y])):
            kit.lathe([(0, -0.07), (0.52, -0.07), (0.52, 0.07), (0.44, 0.07), (0.44, -0.02), (0.12, -0.02), (0.12, 0.09), (0, 0.09)], 22)
        kit.solid((0, 0, 0), (2.7, 0.62, 1.25), 0.05)
    # Chutes: from the decks to the tail of the belt and out to the side.
    kit.use(SHEET, 0.86, OCHRE * 0.8)
    for z0, z1, x0, x1 in ((-1.1, 1.1, 14.4, 9.5),):
        p = np.array([[(x0, 2.35, z0), (x0, 2.35, z1)], [(x1, 1.75, z0 * 0.55), (x1, 1.75, z1 * 0.55)], [(8.0, 1.62, -0.42), (8.0, 1.62, 0.42)]])
        kit.skin(p, 1.0, 0.008, np.stack(np.broadcast_arrays(np.array((0, 2.2))[None], np.array((0, 5.0, 6.6))[:, None]), -1))
        for side in (0, 1):
            wall = np.stack([p[:, side], p[:, side] + (0, 0.42, 0)], 1)
            kit.skin(wall, 1.0, 0.008, np.stack(np.broadcast_arrays(np.array((0, 0.42))[None], np.array((0, 5.0, 6.6))[:, None]), -1))
    # The hopper: four plates that lean together, one of them bent outwards.
    kit.use(SHEET, 0.80, GREEN * 1.2)
    top, foot = [(12.9, -1.75), (17.2, -1.75), (17.2, 1.75), (12.9, 1.75)], [(14.2, -0.7), (15.6, -0.7), (15.6, 0.7), (14.2, 0.7)]
    for k in range(4):
        a, b, c, d = top[k], top[(k + 1) % 4], foot[(k + 1) % 4], foot[k]
        t, v = np.meshgrid(np.linspace(0, 1, 7), np.linspace(0, 1, 5), indexing="ij")
        up = (1 - v)[..., None] * (np.array(d) * (1 - t)[..., None] + np.array(c) * t[..., None]) + v[..., None] * (np.array(a) * (1 - t)[..., None] + np.array(b) * t[..., None])
        out = np.array(((b[1] - a[1]), -(b[0] - a[0]))) / np.hypot(b[0] - a[0], b[1] - a[1])
        up = up + (0.05 * noise(np.stack([t * 3 + k, v * 2], -1), 1.0, 30 + k, 2) + (0.4 * v ** 2 * t if k == 1 else 0))[..., None] * out
        kit.skin(np.stack([up[..., 0], 4.65 + 1.75 * v, up[..., 1]], -1), 1.0 if k != 1 else 1 - 0.9 * v * t + 0.5 * noise(np.stack([t * 3, v * 2], -1), 0.8, 37), 0.010, np.stack([t * 3.5, v * 1.9], -1))
    kit.solid((15.0, 5.5, 0), (1.5, 0.8, 1.2), 0.1)
    kit.use(PAINT, 0.8, GREEN)
    for x in (12.95, 17.15):
        for z in (-1.7, 1.7):
            brace(kit, (x, 6.35, z), (min(x, 15.3) if x > 14 else x + 0.6, 4.45, np.sign(z) * 1.55), 0.08, Z)
    # A ladder up to it.
    kit.use(STEEL, 0.7)
    for z in (0.5, 0.95):
        kit.tube([(17.6, -0.2, z - 1.6), (15.4, 4.7, z - 1.6)], 0.024, 6)
    for t in np.linspace(0.08, 0.95, 14):
        kit.tube([(17.6 - 2.2 * t, -0.2 + 4.9 * t, -1.1), (17.6 - 2.2 * t, -0.2 + 4.9 * t, -0.65)], 0.014, 5, caps=False)
    kit.rod((17.6, 0, -0.9), (15.4, 4.7, -0.9), 0.12)


def leavings(kit):
    """What fell beside it: a stretch of belt, a roller, a gearbox and coarse stone under the chute."""
    kit.part("scraps", 160, DRAPED)
    kit.use(PAINT, 0.10, RUBBER)
    q, z = np.meshgrid(np.linspace(0, 6.2, 22), np.linspace(-0.6, 0.6, 5), indexing="ij")
    p = np.stack([-9 + q * 0.95 + 0.2 * z, 0.05 + 0.16 * np.maximum(0, noise(np.stack([q, z * 0.3], -1), 1.5, 71, 2)) + 0.22 * smooth(5.0, 6.2, q), 4.6 + 0.28 * q + z + 0.3 * np.sin(q * 0.7)], -1)
    kit.skin(p[:, ::-1], np.minimum(q, 6.2 - q)[:, ::-1] + 0.25 + 0.4 * noise(np.stack([z, z * 0], -1), 0.5, 72, 2)[:, ::-1], 0.016, np.stack([z, q], -1)[:, ::-1])
    kit.use(STEEL, 0.7)
    for x, z, turn in ((4.5, 3.4, 0.4), (-4.0, -4.1, 1.3), (-14.5, 3.9, 2.2)):
        d = np.array((np.cos(turn), 0, np.sin(turn)))
        kit.tube([np.array((x, 0.05, z)) - d * 0.6, np.array((x, 0.05, z)) + d * 0.6], 0.06, 9)
    kit.use(PAINT, 0.85, GREEN)
    kit.box((6.6, 0.22, -3.1), (0.9, 0.55, 0.62), turned(Y, 0.5) @ turned(X, 0.12), 0.05, solid=True)
    kit.tube([(6.3, 0.30, -3.5), (6.05, 0.32, -3.95)], 0.05, 8)
    rng = np.random.default_rng(5)
    kit.use(STONE, 0.3, (0.30, 0.295, 0.28))
    for k in range(34):
        r, a = 2.1 * rng.uniform() ** 0.6, rng.uniform(0, 6.28)
        size = rng.uniform(0.07, 0.24)
        kit.rock((11.2 + 1.3 * r * np.cos(a), 0.30 * size + 0.24 * (1 - r / 2.1), -2.6 - 0.8 * abs(r * np.sin(a))), size * np.array((1, 0.75, 0.9)), 2, 400 + k, 7, solid=size > 0.19)


def model():
    kit = Kit("screen", 83)
    conveyor(kit)
    screen(kit)
    leavings(kit)
    kit.bake(samples=90, ground=0.45)
    kit.write(0.02)


if __name__ == "__main__":
    model()
