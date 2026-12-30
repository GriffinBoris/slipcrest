"""The lighthouse on Lantern Key with the keeper's house and the store.

Run python3 tools/landmarks/lantern.py. The tower stands at the anchor and its
door looks towards +Z, down to the sandbar. The lens is a part of its own that
turns about its mark.
"""
from calloway import banks
from house import *

HIGH = 27.5
RED = np.array((0.36, 0.062, 0.042))
STONE_GREY = (0.52, 0.50, 0.46)


def width(y):
    return 2.25 + 1.95 * np.clip(1 - np.asarray(y, "f8") / HIGH, 0, 1) ** 1.7


def tower(kit):
    kit.part("tower")
    kit.use(CEMENT, 0.7, STONE_GREY)
    kit.lathe([(5.05, -2.5), (4.95, 0.34), (4.85, 0.42), (4.45, 0.42)], 56)
    kit.lathe([(4.45, 0.40), (4.42, 0.95), (4.36, 1.02), (4.1, 1.02)], 56)
    bands = [(0.9, 6.4, PALE), (6.4, 11.6, RED), (11.6, 17.0, PALE), (17.0, 22.2, RED), (22.2, HIGH, PALE)]
    for low, high, colour in bands:
        y = np.linspace(low, high, 12)
        kit.use(WHITEWASH, 0.52 if colour is PALE else 0.60, colour)
        kit.lathe(np.stack([width(y), y], 1), 56, crease=60)
    kit.solid((0, 12, 0), (1.6, 12, 1.6), 2.4)
    # Windows climb with the stair.
    for i, y in enumerate((4.6, 9.2, 13.8, 18.4, 23.0)):
        a = np.radians(-70 + 105 * i)
        out = np.array((np.cos(a), 0, np.sin(a)))
        batter = float(width(y) - width(y + 1)) * 1.0
        with kit.at(out * (float(width(y + 0.6)) - 0.30) + Y * y, np.stack([np.cross(Y, out), Y, out])):
            kit.use(CEMENT, 0.65, STONE_GREY)
            for x in (-0.50, 0.50):
                kit.box((x, 0.65, 0.22), (0.20, 1.5, 0.42), turned(X, -batter), bevel=0.02)
            kit.box((0, 1.45, 0.20), (1.32, 0.24, 0.46), bevel=0.02)
            kit.box((0, -0.12, 0.28), (1.36, 0.16, 0.52), bevel=0.02)
            kit.use(GLASS, 1.0 if i % 2 else 0.35)
            kit.box((0, 0.65, 0.08), (0.80, 1.4, 0.03), bevel=0)
            kit.use(PAINT, 0.45, PALE)
            kit.box((0, 0.65, 0.12), (0.03, 1.4, 0.04), bevel=0.004)
            for h in (0.30, 0.65, 1.0):
                kit.box((0, h, 0.12), (0.80, 0.03, 0.04), bevel=0.004)
    # The door in its porch.
    with kit.at((0, 0.42, float(width(1.5)) - 0.30)):
        kit.use(CEMENT, 0.6, STONE_GREY)
        for x in (-0.72, 0.72):
            kit.box((x, 1.25, 0.45), (0.34, 2.6, 0.75), bevel=0.03, solid=True)
        kit.box((0, 2.70, 0.45), (2.05, 0.36, 0.85), bevel=0.03)
        kit.bar([(0, 2.86, 0.05), (0, 2.86, 0.92)], [(-1.1, 0), (0, 0.42), (1.1, 0)], Y)
        door(kit, -0.56, 0.56, 2.5, np.array((0.055, 0.12, 0.11)), deep=-0.32)
        kit.use(CEMENT, 0.7, STONE_GREY)
        for i in range(4):
            kit.box((0, -0.12 - 0.17 * i, 0.98 + 0.32 * i), (2.3 + 0.35 * i, 0.20, 0.72), bevel=0.02)
        kit.solid((0, -0.15, 1.3), (1.2, 0.15, 0.7), 0.05)


def gallery(kit):
    kit.part("lantern")
    top = HIGH
    kit.use(WHITEWASH, 0.45, PALE)
    # The tower flares into a cornice on corbels.
    kit.lathe([(2.25, top - 0.1), (2.34, top + 0.10), (2.34, top + 0.26), (2.52, top + 0.36), (2.52, top + 0.46)], 56)
    kit.use(CEMENT, 0.6, STONE_GREY)
    for i in range(20):
        a = i * np.pi / 10
        out = np.array((np.cos(a), 0, np.sin(a)))
        with kit.at(Y * top + out * 2.45, np.stack([np.cross(Y, out), Y, out])):
            kit.bar([(-0.09, 0, 0), (0.09, 0, 0)], [(-0.2, -0.28), (0.02, -0.28), (0.82, 0.26), (0.82, 0.46), (-0.2, 0.46)], Y)
    kit.lathe([(2.3, top + 0.46), (3.42, top + 0.46), (3.48, top + 0.52), (3.48, top + 0.66), (3.42, top + 0.72), (1.5, top + 0.74)], 56)
    kit.use(PAINT, 0.5, DARK * 1.4)
    for i in range(28):
        a = i * np.pi / 14
        p = np.array((3.32 * np.cos(a), top + 0.70, 3.32 * np.sin(a)))
        kit.tube([p, p + Y * 1.12], 0.021, 7)
    for h, r in ((0.35, 0.012), (0.72, 0.012), (1.12, 0.026)):
        a = np.linspace(0, 2 * np.pi, 85)
        kit.tube(np.stack([3.32 * np.cos(a), np.full(85, top + 0.70 + h), 3.32 * np.sin(a)], 1), r, 6, caps=False)
    # The lantern room: a murette, glazing with slanting bars and a dome.
    base = top + 0.72
    kit.use(PAINT, 0.42, PALE)
    kit.lathe([(1.72, base), (1.72, base + 0.95), (1.80, base + 0.98), (1.80, base + 1.06), (1.60, base + 1.06)], 32)
    glass, sill = 2.35, base + 1.06
    for i in range(16):
        a, b = i * np.pi / 8, (i + 1) * np.pi / 8
        p, q = np.array((np.cos(a), 0, np.sin(a))) * 1.66, np.array((np.cos(b), 0, np.sin(b))) * 1.66
        kit.use(PAINT, 0.35, PALE)
        for u, v in ((0, 0.5), (0.5, 1), (0.5, 0), (1, 0.5)):
            s, e = (p, q) if v > u else (q, p)
            u, v = (u, v) if v > u else (1 - u, 1 - v)
            kit.tube([s + Y * (sill + glass * u), (s + e) / 2 + Y * (sill + glass * (u + v) / 2), e + Y * (sill + glass * v)], 0.020, 5, caps=False)
        kit.tube([p + Y * sill, p + Y * (sill + glass)], 0.022, 5, caps=False)
    for h in (0, 0.5, 1):
        a = np.linspace(0, 2 * np.pi, 49)
        kit.tube(np.stack([1.66 * np.cos(a), np.full(49, sill + glass * h), 1.66 * np.sin(a)], 1), 0.028, 6, caps=False)
    dome = sill + glass
    kit.use(PAINT, 0.48, RED * 0.9)
    kit.lathe([(1.62, dome - 0.02), (1.98, dome - 0.02), (2.02, dome + 0.05), (1.96, dome + 0.12), (1.80, dome + 0.16)], 32)
    t = np.linspace(0, 1, 9)
    kit.lathe(np.stack([1.80 * np.cos(t * 1.38), dome + 0.16 + 1.15 * np.sin(t * 1.38)], 1), 32, crease=70)
    for i in range(16):
        a = i * np.pi / 8
        kit.tube(np.stack([1.815 * np.cos(t * 1.38) * np.cos(a), dome + 0.17 + 1.16 * np.sin(t * 1.38), 1.815 * np.cos(t * 1.38) * np.sin(a)], 1), 0.020, 5, caps=False)
    kit.lathe([(0.36, dome + 1.24), (0.36, dome + 1.52), (0.48, dome + 1.56), (0.30, dome + 1.78), (0.10, dome + 1.86), (0.10, dome + 1.94), (0.21, dome + 2.05), (0.21, dome + 2.12), (0.08, dome + 2.26), (0.02, dome + 2.3)], 18)
    kit.use(PAINT, 0.5, DARK)
    kit.tube([(0, dome + 2.2, 0), (0, dome + 3.9, 0)], 0.016, 6)
    kit.box((0, dome + 3.0, 0.1), (0.012, 0.03, 1.0), bevel=0.002)
    kit.bar([(-0.006, dome + 3.0, 0.42), (0.006, dome + 3.0, 0.42)], [(-0.02, -0.02), (0.30, -0.20), (0.30, 0.20)], Y)
    kit.tube([(3.0, top + 0.5, 1.0), (2.6, top - 1, 0.9), (2.55, 14, 1.0), (4.2, 1.0, 1.6), (4.6, 0.3, 1.8)], 0.012, 4)
    # The first order lens floats on its own part.
    kit.mark("lens", (0, sill + glass * 0.52, 0), Y)
    kit.part("lens", 260, shade=False)
    kit.use(LAMP, 0, (0.42, 0.50, 0.46))
    a = np.linspace(-1.15, 1.15, 15)
    ring = []
    for i, t in enumerate(a):
        r = 0.78 * np.cos(t * 0.92) + 0.03 * (i % 2)
        ring.append((r, 1.0 * np.sin(t)))
    kit.lathe(ring, 24, crease=12)
    kit.use(PAINT, 0.2, (0.42, 0.29, 0.08))
    for i in range(8):
        b = i * np.pi / 4
        kit.tube(np.stack([0.84 * np.cos(a * 0.92) * np.cos(b), 1.02 * np.sin(a), 0.84 * np.cos(a * 0.92) * np.sin(b)], 1), 0.018, 5, caps=False)
    kit.lathe([(0.38, -0.98), (0.62, -1.0), (0.62, -1.22), (0.3, -1.25), (0.3, -1.9)], 20)
    # Two bull's eyes throw the beams.
    kit.use(LAMP, 0, (0.95, 1.0, 0.95))
    for s in (-1, 1):
        with kit.at((0, 0, 0.80 * s), np.stack([X, Z * s, -Y * s])):
            kit.lathe([(0.34, -0.06), (0.33, 0.02), (0.26, 0.05), (0.25, 0.03), (0.16, 0.09), (0, 0.12)], 20)
    kit.part("beam", 0, RIGID, BEAM, shade=False)
    kit.mark("beam", (0, sill + glass * 0.52, 0), Y)
    kit.use(LAMP, 0)
    for s in (-1, 1):
        z = np.linspace(0, 1, 18) ** 1.6 * 230 + 0.9
        kit.tube(np.stack([0 * z, 0 * z, z * s], 1), 0.32 + z * 0.017, 20, caps=False)


def cottage(kit, length, deep, high, rise, holes_front, holes_back, tint, lost, roof_wear, chimneys=(), seed=1):
    """A gabled house of rubble under whitewash, its front at +Z."""
    walls = ((length, (-length / 2, 0, deep / 2), np.eye(3), holes_front, None), (length, (length / 2, 0, -deep / 2), np.stack([-X, Y, -Z]), holes_back, None),
             (deep, (length / 2, 0, deep / 2), np.stack([-Z, Y, X]), (), rise), (deep, (-length / 2, 0, -deep / 2), np.stack([Z, Y, -X]), (), rise))
    for long, at, turn, holes, gable in walls:
        with kit.at(at, turn):
            kit.use(WHITEWASH, 0.62, PALE)
            peak = None if gable is None else (lambda x, long=long: high + rise * (1 - np.abs(np.asarray(x) / long * 2 - 1)))
            wall(kit, long, high + (rise if gable else 0), [h[:4] for h in holes], top=peak)
            for a, b, c, d, what, wear in holes:
                if what == "door":
                    door(kit, a, b, d, np.array((0.055, 0.12, 0.11)), open_by=wear)
                elif what == "window":
                    window(kit, a, b, c, d, lit=wear)
                kit.use(CEMENT, 0.55, STONE_GREY)
                kit.box(((a + b) / 2, d + 0.11, -0.05), (b - a + 0.4, 0.22, 0.16), bevel=0.015)
    kit.use(CEMENT, 0.8, STONE_GREY)
    kit.box((0, -0.95, 0), (length + 0.24, 2.1, deep + 0.24), bevel=0.03)
    for s in (-1, 1):
        with kit.at((0, high + rise + 0.05, 0), np.stack([X * s, Y, Z * s])):
            iron_roof(kit, length, deep / 2, rise, tint, roof_wear, lost=lost, seed=seed + s, over=0.28)
        kit.use(WOOD, 0.85, (0.4, 0.38, 0.35))
        run = np.hypot(deep / 2, rise)
        for x in np.linspace(-length / 2 + 0.3, length / 2 - 0.3, int(length / 0.9)):
            kit.bar([(x, high + rise - 0.03, 0), (x, high - 0.08, s * (deep / 2 + 0.15))], [(-0.03, -0.12), (0.03, -0.12), (0.03, 0), (-0.03, 0)], Y)
    ridge(kit, (-length / 2 - 0.28, high + rise + 0.10, 0), (length / 2 + 0.28, high + rise + 0.10, 0), tint, roof_wear)
    for x in chimneys:
        chimney(kit, (x, high + rise - 0.5, 0), 1.7)


def grounds(kit):
    """Yard walls, path, posts and stones, each on the ground below it."""
    rng = np.random.default_rng(5)
    ring = [(-9, 15), (-13, 4), (-12, -10), (2, -17), (17, -16), (27, -11), (28, 6), (24, 16), (9, 18), (3.4, 18)]
    for (a, b), (c, d) in zip(ring[:-1], ring[1:]):
        start, end = np.array((a, b), "f8"), np.array((c, d), "f8")
        long = np.linalg.norm(end - start)
        t = unit(end - start)
        turn = np.stack([(t[0], 0, t[1]), Y, np.cross((t[0], 0, t[1]), Y)])
        # Whole lengths have been pushed over by the wind and by sheep.
        def crest(x):
            p = start + t * x
            return 1.05 * (1 - 0.75 * smooth(0.25, 0.75, noise(np.array([[p[0], p[1]]]), 7, 8)[0]))
        y = -0.35
        while y < 1.05:
            # Courses, with stones of any length and no joint above another.
            h = rng.uniform(0.15, 0.24)
            x = -rng.uniform(0, 0.4)
            while x < long:
                w = rng.uniform(0.26, 0.74)
                mid = x + w / 2
                x += w
                if y + h * 0.4 > crest(mid) or not 0 < mid < long:
                    continue
                p = start + t * mid
                with kit.at((p[0], 0, p[1]), turn):
                    kit.use(STONE, rng.uniform(0.3, 1), np.array((0.40, 0.385, 0.35)) * rng.uniform(0.7, 1.15))
                    tall = h * rng.uniform(0.98, 1.12)
                    block = ((0, y + h / 2, rng.uniform(-0.035, 0.035)), (w * 1.03, tall, 0.46 - 0.1 * y), turned(Y, rng.normal(0, 0.05)) @ turned(Z, rng.normal(0, 0.03)))
                    kit.part("wall", 24, DRAPED, chunk=14)
                    kit.box(*block, 0.04)
                    kit.part("wall_far", 700, DRAPED, chunk=14, begin=24)
                    kit.stone(*block)
            y += h
        n = int(long / 0.55)
        for i in range(n):
            s = (i + 0.5) / n * long
            high = crest(s)
            if high > 0.45:
                p = start + t * s
                with kit.at((p[0], 0, p[1]), turn):
                    kit.solid((0, high / 2, 0), (0.28, high / 2, 0.12), 0.1)
    kit.part("path", 260, DRAPED)
    # Flagstones from the gate to the door.
    kit.use(CEMENT, 0.9, STONE_GREY)
    for i in range(34):
        s = i / 33
        x, z = mix(0, 6.2, smooth(0, 1, s)) + rng.uniform(-0.45, 0.45), mix(6.2, 17.5, s)
        r = rng.uniform(0.35, 0.6)
        a = np.sort(rng.uniform(0, 2 * np.pi, 7))
        ring_ = np.stack([x + r * np.cos(a), 0 * a, z + r * np.sin(a)], 1)
        top = np.vstack([ring_ * (1, 0, 1) + (0, 0.035, 0), [(x, 0.045, z)]])
        k = np.arange(7)
        f = np.stack([k, (k + 1) % 7, np.full(7, 7)], 1)
        if lean(top, f)[-1, 1] < 0:
            f = f[:, ::-1]
        kit.add(top, f, top[:, [0, 2]], np.tile(Y, (8, 1)))
        side = np.concatenate([ring_ + (0, 0.035, 0), ring_ * 1.0 - (0, 0.10, 0)])
        g = np.concatenate([np.stack([k, (k + 1) % 7, k + 7], 1), np.stack([(k + 1) % 7, (k + 1) % 7 + 7, k + 7], 1)])
        n = np.tile(unit(ring_ - (x, 0, z)), (2, 1))
        if (np.einsum("ij,ij->i", lean(side, g), n)).mean() < 0:
            g = g[:, ::-1]
        kit.add(side, g, side[:, [0, 2]], n)
    kit.part("post", 200)
    kit.use(WOOD, 0.9, (0.5, 0.48, 0.45))
    kit.box((0, 0.45, 0), (0.13, 1.9, 0.13), turned(Z, 0.05), 0.02, solid=True)
    for x, z in ((3.0, 18.3), (-8.6, 15.4)):
        kit.place("post", x, z, 0.3)
    kit.part("staff", 500)
    kit.use(PAINT, 0.45, PALE)
    kit.tube([(0, -0.5, 0), (0.02, 9.2, 0)], (0.075, 0.035), 10, solid=True)
    kit.tube([(-1.5, 6.6, 0), (1.5, 6.6, 0)], (0.035, 0.03), 8)
    kit.lathe([(0.0, 9.2), (0.07, 9.25), (0.07, 9.33), (0, 9.4)], 10)
    kit.use(ROPE, 0.5, (0.45, 0.42, 0.35))
    kit.tube([(0.06, 9.1, 0), (0.12, 5, 0.03), (0.08, 1.2, 0)], 0.006, 4)
    for s in (-1.45, 1.45):
        kit.tube([(s, 6.6, 0), (s * 0.5, 7.9, 0), (0, 9.1, 0)], 0.006, 4)
    kit.place("staff", -6.5, 9.5)
    for k in range(3):
        kit.part(f"stone{k}", 160)
        kit.use(STONE, 0.6, np.array((0.40, 0.385, 0.35)))
        kit.rock((0, 0.12, 0), (0.42, 0.28, 0.34), 3, 40 + k, solid=False)
    for i in range(26):
        a, b = ring[i % 9], ring[i % 9 + 1]
        s = rng.uniform()
        kit.place(f"stone{i % 3}", a[0] + (b[0] - a[0]) * s + rng.normal(0, 0.8), a[1] + (b[1] - a[1]) * s + rng.normal(0, 0.8), rng.uniform(0, 6), rng.uniform(0.4, 1.2), -0.05, 1)


def lantern():
    kit = Kit("lantern", 11)
    tower(kit)
    gallery(kit)
    # Each building takes its own height from the ground below it.
    kit.part("house")
    kit.place("house", 15.0, 3.0, 0.12, rise=0.45)
    with kit.at():
        front = [(1.0, 1.9, 0.95, 2.25, "window", 1.0), (3.1, 4.0, 0.95, 2.25, "window", 0.2), (5.3, 6.3, 0.0, 2.15, "door", 0.0), (7.5, 8.4, 0.95, 2.25, "window", 0.15), (9.6, 10.5, 0.95, 2.25, "window", 1.0)]
        back = [(2.0, 2.9, 0.95, 2.25, "window", 1.0), (6.0, 6.9, 0.95, 2.25, "window", 1.0), (9.0, 9.9, 0.95, 2.25, "window", 1.0)]
        cottage(kit, 11.5, 6.6, 2.75, 2.15, front, back, OXIDE, 0.0, 0.42, (-5.2, 5.2), 3)
        gutter(kit, (-5.9, 2.72, 3.62), (5.9, 2.72, 3.62), -0.25)
        tank(kit, (6.9, -0.35, 2.4))
        kit.use(CEMENT, 0.7, STONE_GREY)
        kit.box((0.05, -0.28, 3.9), (1.8, 0.36, 0.9), bevel=0.03)
    kit.part("store")
    kit.place("store", 13.5, -9.0, 1.45, rise=0.30)
    with kit.at():
        cottage(kit, 5.6, 4.2, 2.35, 1.35, [(2.0, 3.3, 0.0, 2.05, "door", -1.1)], [(2.4, 3.1, 1.1, 1.8, "gap", 0)], np.array((0.36, 0.36, 0.35)), 0.22, 0.75, (), 9)
        kit.use(WOOD, 0.7, (0.5, 0.42, 0.33))
        for x, z, r in ((3.6, 1.2, 0.0), (3.9, 0.3, 0.6)):
            with kit.at((x, -0.15, z), turned(Y, r)):
                y = np.linspace(0, 0.88, 9)
                kit.lathe(np.stack([0.27 + 0.065 * np.sin(np.pi * y / 0.88), y], 1), 18, crease=60, solid=True)
                kit.lathe([(0.25, 0.86), (0, 0.86)], 18)
    grounds(kit)
    kit.bake(samples=96, ground=0.35)
    kit.write(0.010)


if __name__ == "__main__":
    lantern()
