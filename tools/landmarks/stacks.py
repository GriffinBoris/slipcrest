"""The sea stacks of Blackreach and the blowhole on its headland.

Run python3 tools/landmarks/stacks.py after tools/island/bake.py. The survey only
holds a smooth lump for every stack. This puts a jointed wall of lava around each
of them, so it reads their shape. Heights count from the sea.
"""
import os

from kit import *
from nature import broken, joints, split

DATA = Path(os.environ.get("ISLAND_SURVEY", ROOT / "assets/island"))
ANCHOR = np.array((-2296.0, 1583.0))
# As dark as the flows of the headland.
TINT = (0.27, 0.28, 0.31)
# Middle, how far to look, and how much higher the stack stands than its lump.
STACKS = (((-2298, 1649), 22, 5.5), ((-2405, 1713), 28, 4.0), ((-2502, 1746), 24, 7.0), ((-2427, 1791), 32, 2.5), ((-2214, 1801), 36, 3.0))


def ground():
    raw = np.fromfile(DATA / "height.bin", "<u2").reshape(4096, 4096) / 128 - 64

    def at(x, z):
        u, v = (np.asarray(x) + 4096) / 2, (np.asarray(z) + 4096) / 2
        i, j = np.floor(u).astype(int), np.floor(v).astype(int)
        f, g = u - i, v - j
        return (raw[j, i] * (1 - f) + raw[j, i + 1] * f) * (1 - g) + (raw[j + 1, i] * (1 - f) + raw[j + 1, i + 1] * f) * g
    return at


def stack(kit, at, k, middle, look, extra):
    """Columns of basalt, each broken off in its own steps. The points stand in pairs
    on both sides of every joint, so that the blocks have sharp edges."""
    rng = np.random.default_rng(810 + k)
    middle = np.array(middle, "f8")
    out = np.arange(0, look, 0.5)
    even = np.linspace(0, 2 * np.pi, 97)[:-1]
    ring = np.stack([np.cos(even), np.sin(even)], -1)
    # A stack ends where the sea bed begins again.
    line = np.minimum.accumulate(np.maximum(at(middle[0] + ring[:, :1] * out, middle[1] + ring[:, 1:] * out), -9), axis=1)
    crown = float(line.max()) + extra
    foot = np.array([out[np.nonzero(row >= 0.8)[0][-1]] if (row >= 0.8).any() else 1.5 for row in line])
    foot = np.maximum(foot, 0.75 * foot.mean()) + 1.4
    mean = float(foot.mean())
    # Great faces that split off whole.
    toward = np.cumsum(rng.uniform(0.7, 1.3, 8))
    toward = toward / toward[-1] * 2 * np.pi + rng.uniform(0, 6)
    away = np.array([np.interp(t % (2 * np.pi), even, foot, period=2 * np.pi) for t in toward]) * rng.uniform(0.84, 0.99, 8)
    lean_ = rng.uniform(0.03, 0.17, 8)

    # Only the first stack is seen from close by. The others have broader blocks.
    coarse = 1.0 if k == 0 else 1.4
    count = round(2 * np.pi * mean / max(1.7, 0.155 * mean) / coarse)
    cuts = np.cumsum(rng.uniform(0.55, 1.5, count))
    cuts = cuts / cuts[-1] * 2 * np.pi
    first = np.roll(cuts, 1) - (np.arange(count) == 0) * 2 * np.pi
    eps = 0.05 / mean
    # Three points on every column: at both joints and on the face between them.
    s = np.array((0, 0.45, 1.0))
    a = (first[:, None] + eps + (cuts - first - 2 * eps)[:, None] * s).ravel()
    column = np.repeat(np.arange(count), 3)
    a, column = np.append(a, a[0] + 2 * np.pi), np.append(column, 0)

    low = -6.5
    levels = [low]
    while levels[-1] < crown - 1.0:
        levels.append(levels[-1] + rng.uniform(0.8, 2.0) * coarse)
    levels = np.array(levels[:-1])
    y = np.sort(np.concatenate([levels, levels[1:] - 0.09, [crown]]))
    tier = np.searchsorted(levels, y + 1e-6) - 1
    # Where a column stands back from the height of a joint on, how far each block sits out,
    # and where the next flow lies on the rubble of the last.
    back = np.zeros((count, len(levels)))
    for c in range(count):
        for _ in range(rng.integers(1, 4)):
            back[c, rng.integers(3, len(levels)):] += rng.uniform(0.25, 0.95)
    back = 0.55 * back + 0.45 * np.roll(back, 1, 0)
    back += rng.normal(0, 0.17, count)[:, None] + rng.normal(0, 0.07, back.shape)
    seam = [np.argmin(np.abs(levels - crown * t)) for t in ((0.38, 0.74) if crown > 11 else (0.55,))]
    for i in seam:
        back[:, i] += rng.uniform(0.15, 0.65, count)
    A, Y_ = np.meshgrid(a, y, indexing="ij")
    wall = np.min(away[:, None, None] * (1 - lean_[:, None, None] * np.maximum(Y_, 0) / mean) / np.maximum(np.cos(A - toward[:, None, None]), 0.25), 0)
    wall = np.minimum(wall, np.interp(A.ravel(), even, foot, period=2 * np.pi).reshape(A.shape) * 1.06)
    r = wall - back[column][:, tier]
    # None of the lump may show through.
    lump = np.array([[out[np.nonzero(row >= h)[0][-1]] if (row >= h).any() else 0 for h in y - 0.9] for row in line])
    lump = np.stack([np.interp(a, even, lump[:, j], period=2 * np.pi) for j in range(len(y))], 1)
    lump = np.maximum(lump, np.maximum(np.roll(lump, 2, 0), np.roll(lump, -2, 0)))
    r = np.maximum(r, lump + 0.5 + 0.5 * rng.random((count, len(levels)))[column][:, tier])
    # The surf undercuts what stands in it.
    r = np.maximum(r - 0.75 * np.exp(-((Y_ - 0.4) / 0.8) ** 2), lump + 0.35) + 0.8 * smooth(-1.0, -4, Y_)
    q = np.stack([np.cos(A) * r, Y_, np.sin(A) * r], -1)
    r = r + 0.10 * noise(q, 1.3, 820 + k, 3) + 0.30 * noise(q, 6.0, 830 + k, 2)
    crest = (rng.uniform(-1.9, 0.0, count) * rng.integers(0, 2, count))[column]
    # The joints of one column do not meet those of the next.
    Y_ = Y_ + (rng.uniform(-0.75, 0.75, count)[column])[:, None] * smooth(crown, crown - 2.5, Y_)
    p = np.stack([np.cos(A) * r, np.minimum(Y_, crown + crest[:, None] - 0.02 * (crown - Y_)) + 0.05 * noise(q, 0.8, 835 + k, 2), np.sin(A) * r], -1)
    p[-1] = p[0]
    # The crown is a floor of broken columns.
    cells = rng.uniform(-1, 1, (150, 2)) * mean
    tops = 0.45 * np.floor(2.4 * noise(cells, 3.5, 840 + k, 2)) + rng.uniform(-0.3, 0.2, 150)
    cap = []
    for t in (0.985, 0.88, 0.87, 0.72, 0.71, 0.5, 0.25, 0.0):
        plan = p[:, -1, [0, 2]] * t
        near = np.linalg.norm(plan[:, None] - cells, axis=-1).argmin(1)
        cap.append(np.stack([plan[:, 0], mix(p[:, -1, 1], crown + tops[near] * (t > 0), smooth(1.0, 0.88, t)) + 0.08 * noise(plan, 0.9, 850 + k, 3), plan[:, 1]], -1))
    p = np.concatenate([p, np.stack(cap, 1)], 1)
    place = middle - ANCHOR
    points, f = p.reshape(-1, 3), grid(*p.shape[:2])
    n = lean(points, f)
    if (n * (points - (0, points[:, 1].mean(), 0))).sum() < 0:
        f = f[:, ::-1]
    kit.part(f"stack{k}", 0, SEA)
    kit.use(LAVA, 0.35, TINT)
    corners = points[f].reshape(-1, 3)
    with kit.at((place[0], 0, place[1])):
        kit.add(corners, np.arange(len(corners)).reshape(-1, 3), corners[:, [0, 1]], split(points, f, 34))
        # Three tiers of rounded boxes.
        for t in range(3):
            lo, hi = mix(-6, crown - 0.6, t / 3), mix(-6, crown - 0.6, (t + 1) / 3)
            row = np.nonzero((y >= lo) & (y <= hi))[0]
            x0, x1 = np.percentile(p[:, row, 0], (4, 96))
            z0, z1 = np.percentile(p[:, row, 2], (4, 96))
            half = np.array(((x1 - x0) / 2, (hi - lo) / 2 + 0.4, (z1 - z0) / 2))
            ball = 0.92 * min(half)
            kit.solid(((x0 + x1) / 2, (lo + hi) / 2, (z0 + z1) / 2), half - ball, ball)
        # What fell off lies around the foot, awash.
        kit.part(f"fallen{k}", 500, SEA)
        for i in range(12):
            t = rng.choice(toward) + rng.normal(0, 0.35)
            far = np.interp(t % (2 * np.pi), even, foot, period=2 * np.pi) + rng.uniform(-0.6, 2.6)
            s = rng.uniform(0.5, 1.0) if i > 4 else rng.uniform(1.1, 2.0)
            kit.use(LAVA, rng.uniform(0, 0.8), TINT)
            broken(kit, (np.cos(t) * far, rng.uniform(-0.9, 0.25) * s * 0.7, np.sin(t) * far), s * rng.uniform(0.7, 1.2, 3), 3 if s > 1.5 else 2, 860 + 20 * k + i, turn=turned(X, rng.normal(0, 0.4)) @ turned(Y, t))


def blowhole(kit):
    """A lip of spatter and broken crust around a shaft to a cave in the surf."""
    kit.part("lip", 700, DRAPED)
    a, s = np.meshgrid(np.linspace(0, 2 * np.pi, 97), np.linspace(0, 1, 30), indexing="ij")
    ring = np.stack([np.cos(a), np.sin(a)], -1)
    # From the dark of the shaft over the lip and out to the rock.
    r = np.interp(s, (0, 0.18, 0.40, 0.58, 1), (0.55, 0.95, 1.45, 2.10, 5.4))
    y = np.interp(s, (0, 0.18, 0.36, 0.50, 0.66, 1), (0.03, 0.10, 0.72, 0.95, 0.50, -0.55))
    block, crack = joints(a * 2.6, 870, 0.75)
    rng = np.random.default_rng(871)
    y = y * (1 + rng.uniform(-0.45, 0.18, 64)[block] * smooth(0.2, 0.5, s) * smooth(0, 0.3, np.minimum(a, 2 * np.pi - a)))
    y = y - 0.10 * np.exp(-(crack / 0.05) ** 2) * smooth(0.3, 0.45, s) * smooth(1, 0.7, s)
    r = r * (1 + 0.20 * noise(ring * 1.6, 1.0, 872, 3))
    plan = ring * r[..., None]
    y = y + (0.07 * noise(plan, 0.8, 873, 3) + 0.10 * noise(plan, 1.6, 874, 2)) * smooth(0.1, 0.35, s) * smooth(1.0, 0.8, s)
    points, f = np.stack([plan[..., 0], y, plan[..., 1]], -1).reshape(-1, 3), grid(97, 30)
    if lean(points, f)[:, 1].sum() < 0:
        f = f[:, ::-1]
    kit.use(LAVA, 0.15, TINT)
    corners = points[f].reshape(-1, 3)
    kit.add(corners, np.arange(len(corners)).reshape(-1, 3), corners[:, [0, 2]], split(points, f, 40))
    for i in range(8):
        t = i * np.pi / 4
        kit.solid((1.95 * np.cos(t), 0.15, 1.95 * np.sin(t)), (0, 0, 0), 0.68)
    for i in range(16):
        t, far, s_ = rng.uniform(0, 6.28), rng.uniform(2.4, 7.0), rng.uniform(0.12, 0.42)
        kit.part(f"crumb{i % 4}", 200)
        if i < 4:
            kit.use(LAVA, rng.uniform(0, 0.6), TINT)
            broken(kit, (0, 0.25 * s_, 0), s_ * rng.uniform(0.8, 1.3, 3), 3, 880 + i, solid=False)
        kit.place(f"crumb{i % 4}", far * np.cos(t), far * np.sin(t), rng.uniform(0, 6), rng.uniform(0.6, 1.4), lean=1.0)
    kit.mark("blowhole", (0, 0.4, 0), Y)


def stacks():
    kit = Kit("stacks", 71)
    at = ground()
    for k, spec in enumerate(STACKS):
        stack(kit, at, k, *spec)
    blowhole(kit)
    kit.bake(samples=110, floor=-0.5, ground=0.30)
    kit.write(0.05)


if __name__ == "__main__":
    stacks()
