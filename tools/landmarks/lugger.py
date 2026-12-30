"""A wooden lugger on Long Beach, open to the weather and full of sand.

Run python3 tools/landmarks/lugger.py. The bow is +Z. The sand has taken her to
the turn of the bilge, and she lies over on one side.
"""
from calloway import banks
from kit import *

LONG, BEAM = 15.5, 2.35


def hull(s, t):
    """Half breadth, height and length. s runs from the stern to the bow, t from
    the keel to the gunwale."""
    s, t = np.broadcast_arrays(np.asarray(s, "f8"), np.asarray(t, "f8"))
    plan = np.clip(np.sin(np.pi * np.clip(0.10 + 0.90 * s, 0, 1)) ** 0.62, 0, 1)
    fine = 1 - 0.55 * np.abs(2 * s - 0.9) ** 2.2
    b = BEAM * plan * (np.clip(t, 0, 1) ** (0.48 + 0.5 * (1 - fine))) * (0.93 + 0.07 * t)
    deep = 2.15 + 0.95 * np.clip((s - 0.45) / 0.55, 0, 1) ** 2 + 0.45 * np.clip((0.45 - s) / 0.45, 0, 1) ** 2
    z = (s - 0.5) * LONG + 1.0 * smooth(0.8, 1, s) * (t - 0.3) - 0.5 * smooth(0.2, 0, s) * (t - 0.5)
    return b, 0.12 + deep * t**1.15, z


def lugger():
    kit = Kit("lugger", 3)
    rng = kit.rng
    with kit.at((0, -0.72, 0), turned(Z, np.radians(-17)) @ turned(X, np.radians(-3.5))):
        kit.part("hull", 400)
        kit.use(WOOD, 0.55, (0.46, 0.43, 0.40))
        z = np.linspace(-LONG / 2, LONG / 2, 18)
        kit.bar(np.stack([0 * z, 0 * z, z], -1), [(-0.13, -0.16), (0.13, -0.16), (0.13, 0.16), (-0.13, 0.16)], Y)
        for s, top in ((1.0, 1.16), (0.0, 1.05)):
            t = np.linspace(0, top, 10)
            b, h, zz = hull(s, t)
            kit.bar(np.stack([0 * t, h, zz + (0.06 if s else -0.06)], -1), [(-0.09, -0.15), (0.09, -0.15), (0.09, 0.15), (-0.09, 0.15)], Z)
        kit.rod((0, 0.3, 7.4), (0, 3.6, 8.6), 0.16)
        # Frames: sawn timbers, some of them broken short.
        for s in np.arange(0.05, 0.97, 0.046):
            for side in (-1, 1):
                top = rng.choice((1.0, 1.04, rng.uniform(0.55, 0.95)), p=(0.5, 0.2, 0.3))
                t = np.linspace(0.02, top, 11)
                b, h, zz = hull(np.full(11, s), t)
                path = np.stack([side * np.maximum(b - 0.085, 0.0), h, zz], -1)
                kit.age = rng.uniform(0.6, 1.0)
                kit.tint = np.full(3, 0.5) * rng.uniform(0.75, 1.1)
                w = rng.uniform(0.045, 0.06)
                kit.bar(path, [(-w, -0.055), (w, -0.055), (w, 0.055), (-w, 0.055)], np.tile((-side, 0.3, 0.0), (11, 1)))
        # Planking, plank by plank. The weather side has lost most of it.
        rows = 13
        for side in (-1, 1):
            for r in range(rows):
                lo, hi = (r + 0.0) / rows, (r + 1.03) / rows
                if side > 0:
                    lost = smooth(3, 9, r) * 0.85
                else:
                    lost = smooth(8, 13, r) * 0.6
                start = 0.0
                while start < 0.99:
                    end = min(1.0, start + rng.uniform(0.22, 0.42))
                    if rng.uniform() > lost:
                        a, c = start + 0.002, end - 0.002
                        if rng.uniform() < 0.35 + lost * 0.5:
                            c -= rng.uniform(0.02, 0.15)
                        n = max(4, int((c - a) * LONG / 0.22))
                        s = np.linspace(a, c, n)
                        S, T = np.meshgrid(s, np.linspace(lo, hi, 4), indexing="ij")
                        b, h, zz = hull(S, T)
                        spring = 0.0 if rng.uniform() > 0.25 else rng.uniform(0.06, 0.4)
                        away = spring * smooth(0.45, 1, (S - a) / (c - a)) ** 1.5
                        p = np.stack([side * (b + 0.012 + away), h - 0.3 * away, zz], -1)
                        # Broken ends splinter along the grain.
                        q = np.stack([T * 40, S * 3], -1)
                        tail = (c - S) * LONG
                        keep = 0.6 * tail + 0.05 + 0.5 * noise(q, 1.0, 5 + r, 2) if c < end - 0.01 else np.ones_like(S)
                        kit.age = rng.uniform(0.55, 1.0)
                        tint = np.array((0.5, 0.49, 0.48)) * rng.uniform(0.75, 1.15)
                        # Traces of the blue she was painted.
                        if r > 8 and rng.uniform() < 0.5:
                            tint = tint * (0.72, 0.95, 1.12)
                        kit.tint = tint
                        uv = np.stack([T * 2.6 + r * 0.37, zz + rng.uniform(0, 5)], -1)
                        flip = slice(None, None, -1) if side > 0 else slice(None)
                        kit.skin(p[flip], keep[flip], 0.032, uv[flip])
                    start = end
            for i in range(9):
                s = 0.12 + i * 0.09
                b, h, zz = hull(s, 0.55)
                if h > 0 and (side < 0 or i < 5):
                    c = np.array((side * float(b), float(h), float(zz)))
                    kit.solid(c, (0.06, 0.55, 0.72), 0.06)
        # Thwarts, a stringer and the stump of the mast.
        kit.use(WOOD, 0.8)
        for s in (0.24, 0.40, 0.72):
            b, h, zz = [float(v) for v in hull(s, 0.78)]
            kit.box((0, h, zz), (2 * b - 0.12, 0.05, 0.26), turned(Z, rng.uniform(-0.04, 0.04)), 0.012)
        for side in (-1, 1):
            s = np.linspace(0.06, 0.95, 22) if side < 0 else np.linspace(0.06, 0.5, 12)
            b, h, zz = hull(s, 0.80)
            kit.bar(np.stack([side * (b - 0.16), h, zz], -1), [(-0.03, -0.07), (0.03, -0.07), (0.03, 0.07), (-0.03, 0.07)], Y)
            s = np.linspace(0.02, 0.99, 30) if side < 0 else np.linspace(0.02, 0.33, 10)
            b, h, zz = hull(s, 1.02)
            kit.bar(np.stack([side * (b + 0.01), h, zz], -1), [(-0.06, -0.04), (0.06, -0.04), (0.06, 0.04), (-0.06, 0.04)], Y)
        kit.tube([(0, 0.1, 1.9), (0.04, 2.0, 1.95), (0.07, 3.3, 1.98)], (0.13, 0.125, 0.11), 14, wobble=0.02, solid=True)
        for k in range(7):
            a = k * 0.9
            kit.tube([(0.07 + 0.05 * np.cos(a), 3.25, 1.98 + 0.05 * np.sin(a)), (0.07 + 0.08 * np.cos(a), 3.3 + rng.uniform(0.1, 0.5), 1.98 + 0.08 * np.sin(a))], (0.04, 0.006), 5)
    kit.part("rudder", 200)
    kit.use(WOOD, 0.7)
    for i in range(3):
        kit.box((2.6 + 0.27 * i, 0.07, -8.4), (0.26, 0.055, 2.1 - 0.35 * i), turned(Y, 0.02 * i) @ turned(X, 0.05), 0.012)
    kit.use(STEEL, 0.9)
    for z in (-7.8, -8.9):
        kit.box((2.85, 0.115, z), (0.9, 0.012, 0.06), bevel=0.003)
    for k in range(3):
        kit.part(f"plank{k}", 140)
        kit.use(WOOD, 0.9, np.array((0.5, 0.49, 0.47)) * (0.85 + 0.15 * k))
        n = 9
        z = np.linspace(-1.3 - 0.3 * k, 1.3, n)
        kit.bar(np.stack([0.03 * k * z**2, 0.045 + 0.02 * z * (k - 1) + 0.02 * z**2 * (k == 1), z], -1), [(-0.10, -0.018), (0.10, -0.018), (0.10, 0.018), (-0.10, 0.018)], Y)
    for i in range(13):
        a, r = rng.uniform(0, 6.28), rng.uniform(3.4, 8.5)
        kit.place(f"plank{i % 3}", r * np.cos(a), 1.25 * r * np.sin(a), rng.uniform(0, 6.28), rng.uniform(0.7, 1.1), -0.01, 1.0)
    kit.part("drifts", 160, DRAPED, SOFT)
    t = np.linspace(-0.96, 0.96, 26)
    edge = 2.15 * np.sqrt(1 - t**2) ** 1.2
    port, sea = np.stack([-edge - 0.05, t * 7.6], -1), np.stack([edge * 0.92, t * 7.6], -1)
    banks(kit, [(port[::-1], 0.50, 1.9), (port, 0.55, 1.6), (sea, 0.22, 1.1), (sea[::-1], 0.30, 1.4)], 12, 2.1)
    kit.bake(samples=96)
    kit.write(0.008)


if __name__ == "__main__":
    lugger()
