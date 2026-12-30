"""The sea stacks of Blackreach and the blowhole on its headland.

Run python3 tools/landmarks/stacks.py after tools/island/bake.py. The survey only
holds a smooth lump for every stack. This stands columns of basalt around each of
them, so it reads their shape. Heights count from the sea.
"""
import os

from kit import *
from kit import lean as lean_
from nature import broken, joints, split

DATA = Path(os.environ.get("ISLAND_SURVEY", ROOT / "assets/island"))
ANCHOR = np.array((-2296.0, 1588.0))
# As dark as the flows of the headland.
TINT = (0.27, 0.28, 0.31)
# Middle, how far to look, and the character of each stack: how much higher than its
# lump, the width of a column, which way its sheer side faces and how much of it is
# sheer, how the crown tilts, where a gap splits it (way, off the middle, width, depth),
# and how far the whole leans.
STACKS = (
    dict(middle=(-2298, 1649), look=22, extra=7.5, pitch=1.05, sheer=-1.9, share=0.45, tilt=(0.16, -0.22), gap=(0.5, 0.48, 0.13, 0.55), lean=(0.05, 0.02)),
    dict(middle=(-2405, 1713), look=28, extra=4.0, pitch=1.35, sheer=2.6, share=0.30, tilt=(-0.42, 0.10), gap=(1.2, -0.1, 0.10, 0.18), lean=(-0.03, 0.04)),
    dict(middle=(-2502, 1746), look=24, extra=11.0, pitch=1.25, sheer=-1.2, share=0.75, tilt=(0.10, 0.12), gap=(2.4, 0.62, 0.20, 0.75), lean=(0.09, -0.05)),
    dict(middle=(-2427, 1791), look=32, extra=1.5, pitch=1.45, sheer=0.4, share=0.20, tilt=(0.30, 0.45), gap=(0.0, -0.35, 0.16, 0.45), lean=(0.0, -0.03)),
    dict(middle=(-2214, 1801), look=36, extra=5.0, pitch=1.50, sheer=-0.6, share=0.40, tilt=(0.40, -0.15), gap=(2.0, 0.05, 0.12, 0.80), lean=(0.04, 0.05)),
)


def ground():
    raw = np.fromfile(DATA / "height.bin", "<u2").reshape(4096, 4096) / 128 - 64

    def at(x, z):
        u, v = (np.asarray(x) + 4096) / 2, (np.asarray(z) + 4096) / 2
        i, j = np.floor(u).astype(int), np.floor(v).astype(int)
        f, g = u - i, v - j
        return (raw[j, i] * (1 - f) + raw[j, i + 1] * f) * (1 - g) + (raw[j + 1, i] * (1 - f) + raw[j + 1, i + 1] * f) * g
    return at


def bends(line, stray):
    """The points of a line that hold it this close to its shape."""
    if len(line) < 3:
        return list(range(len(line)))
    way = line[-1] - line[0]
    share = np.clip((line - line[0]) @ way / max(way @ way, 1e-9), 0, 1)
    off = np.linalg.norm(line - line[0] - share[:, None] * way, axis=1)
    k = int(off.argmax())
    if off[k] < stray:
        return [0, len(line) - 1]
    return bends(line[:k + 1], stray)[:-1] + [k + v for v in bends(line[k:], stray)]


def stack(kit, at, k, middle, look, extra, pitch, sheer, share, tilt, gap, lean):
    """Upright columns of basalt that broke off at different heights. In plan they are
    the cells of a shaken honeycomb, and every wall between two of them runs from the
    top of the lower one to that of the higher."""
    rng = np.random.default_rng(810 + k)
    middle = np.array(middle, "f8")
    even = np.linspace(0, 2 * np.pi, 97)[:-1]
    out = np.arange(0, look, 0.5)
    # The lump of the survey ends where the sea bed begins again.
    line = np.minimum.accumulate(at(middle[0] + np.cos(even)[:, None] * out, middle[1] + np.sin(even)[:, None] * out), axis=1)
    top = float(line.max())
    crown = top + extra
    foot = np.array([out[np.nonzero(row >= 0.8)[0][-1]] if (row >= 0.8).any() else 1.5 for row in line])
    foot = (np.roll(foot, 1) + foot + np.roll(foot, -1)) / 3
    foot = np.maximum(foot, 0.7 * foot.mean()) + 1.6
    foot = foot * (1 + 0.10 * noise(np.stack([np.cos(even), np.sin(even)], -1) * 1.5, 1.0, 811 + k, 2))
    mean = float(foot.mean())

    # The honeycomb. A corner lies in the middle of the three cells that share it.
    n = int(1.7 * mean / pitch) + 3
    i, j = np.meshgrid(np.arange(-n, n + 1), np.arange(-n, n + 1), indexing="ij")
    cell = pitch * np.stack([i + j / 2, j * np.sqrt(0.75)], -1) + rng.uniform(-0.30, 0.30, (*i.shape, 2)) * pitch
    size = 2 * n + 1
    number = np.arange(size * size).reshape(size, size)
    up = (cell[:-1, :-1] + cell[1:, :-1] + cell[:-1, 1:]) / 3
    down = (cell[1:, :-1] + cell[1:, 1:] + cell[:-1, 1:]) / 3
    corner = np.concatenate([up.reshape(-1, 2), down.reshape(-1, 2)])
    upper = np.arange((size - 1) ** 2).reshape(size - 1, size - 1)
    lower = upper + upper.size
    inner = slice(1, size - 1)
    # Two cells, the two corners between them and the cells that lie beyond those corners.
    sides = np.concatenate([np.stack([v.ravel() for v in row], -1) for row in (
        (number[inner, inner], number[2:, inner], upper[1:, 1:], lower[1:, :-1], number[inner, 2:], number[2:, :-2]),
        (number[inner, inner], number[inner, 2:], upper[1:, 1:], lower[:-1, 1:], number[2:, inner], number[:-2, 2:]),
        (number[2:, inner][:-1, :-1], number[inner, 2:][:-1, :-1], upper[1:-1, 1:-1], lower[1:-1, 1:-1], number[inner, inner][:-1, :-1], number[2:, 2:][:-1, :-1]))])
    cell = cell.reshape(-1, 2)

    # Bundles lean and sweep their own way, and the surf has undercut them all.
    def warp(q, y):
        far = np.linalg.norm(q, axis=-1)
        a = np.arctan2(q[..., 1], q[..., 0])
        way = np.stack([noise(q, 9.0, 821 + k), noise(q, 9.0, 826 + k)], -1) * 0.065 + lean
        high = np.maximum(y, 0) / crown
        sweep = 0.30 * smooth(0.1, -0.9, np.cos(a - sheer)) * np.clip(1 - 1.6 * high, 0, 1) ** 2
        bite = 0.085 * (1 + 0.8 * noise(q, 7.0, 828 + k)) * np.exp(-((y - 0.5) / 1.1) ** 2) * smooth(0.4, 1.0, far / mean)
        return q * (1 + sweep - bite)[..., None] + way * np.maximum(y, 0)[..., None]

    # How high each column stands.
    a, far = np.arctan2(cell[:, 1], cell[:, 0]), np.linalg.norm(cell, axis=1)
    inside = 1 - far / np.interp(a % (2 * np.pi), even, foot, period=2 * np.pi)
    edge = np.cos(a - sheer) + 0.35 * noise(cell, 6.0, 831 + k)
    flank = mix(0.62, 0.03, smooth(np.cos(np.pi * share) - 0.25, np.cos(np.pi * share) + 0.25, edge))
    rise = np.clip(inside / flank, 0, 1) ** 0.8
    way = np.array((np.cos(gap[0]), np.sin(gap[0])))
    split_ = gap[3] * np.exp(-((cell @ way / mean - gap[1]) / gap[2]) ** 2)
    high = crown * rise * (1 + cell @ np.array(tilt) / mean * 0.6 - split_)
    # Bundles broke off together, and single columns on their own.
    seeds = rng.uniform(-1.4, 1.4, (60, 2)) * mean
    bundle = np.linalg.norm(cell[:, None] - seeds, axis=-1).argmin(1)
    count = len(cell)
    high += rng.uniform(-0.15, 0.09, 60)[bundle] * crown + rng.normal(0, 0.28, count)
    high -= rng.uniform(0.6, 0.32 * crown, count) * (rng.random(count) < 0.13)
    high = np.minimum(high, crown * 1.12 + rng.normal(0, 0.3, count))
    high[(inside < 0) | (high < 0.4)] = -9
    # A few stumps still stand in the surf.
    stump = (inside < 0) & (inside > -0.16) & (rng.random(count) < 0.35)
    high[stump] = rng.uniform(-0.9, 1.3, stump.sum())
    # None of the lump may show through. Find the columns around each of its points.
    x, z = (v.ravel() for v in np.meshgrid(np.arange(-look, look, 0.5), np.arange(-look, look, 0.5), indexing="ij"))
    lump = at(middle[0] + x, middle[1] + z)
    keep = (lump > -1.0) & (np.hypot(x, z) < 1.25 * mean + 2)
    spot, lump = np.stack([x, z], -1)[keep], lump[keep]
    q = spot.copy()
    for _ in range(25):
        q += 0.7 * (spot - warp(q, lump))
    for c in range(0, count, 400):
        near = np.linalg.norm(cell[c:c + 400, None] - q, axis=-1) < 0.85 * pitch
        need = np.where(near, lump + 0.7, -99).max(1)
        high[c:c + 400] = np.where(need > high[c:c + 400], need + rng.uniform(0, 0.7, len(need)), high[c:c + 400])
    bed = -4.5
    high = np.maximum(high, bed)
    slant = rng.normal(0, 0.10, (count, 2))

    def level(c, v):
        return high[c] + ((corner[v] - cell[c]) * slant[c]).sum(-1)

    # The sea rounds the outline of the foot.
    calm = corner.copy()
    ring = sides[(high[sides[:, 0]] > 1.2) != (high[sides[:, 1]] > 1.2)]
    total, hits = np.zeros_like(corner), np.zeros(len(corner))
    for v, w in ((ring[:, 2], ring[:, 3]), (ring[:, 3], ring[:, 2])):
        np.add.at(total, v, corner[w])
        np.add.at(hits, v, 1)
    calm[hits > 0] = (total / np.maximum(hits, 1)[:, None])[hits > 0]

    def stand(plan, soft, y):
        """Where a point of the honeycomb stands in height y."""
        worn = smooth(2.7, 1.0, y)
        q = mix(plan, mix(plan, soft, 0.62), worn[..., None])
        q = q + 0.16 * worn[..., None] * np.stack([noise(np.concatenate([plan, y[..., None]], -1), 1.7, 841 + c, 2) for c in range(2)], -1)
        q = warp(q, y)
        return np.stack([q[..., 0], y, q[..., 1]], -1)

    kit.part(f"stack{k}", 0, SEA)
    kit.use(BASALT, 0, TINT)
    shade = 1 + rng.normal(0, 0.10, count) + rng.uniform(-0.08, 0.08, 60)[bundle]
    warm = rng.normal(0, 0.035, count)[:, None] * (1, 0, -1)
    tone = np.array(TINT) * shade[:, None] * (1 + warm)
    steps = np.array((-2.0, -0.6, 0.3, 1.1, 1.9, 2.9, *np.arange(5.5, 60, 3.2 if k else 2.4)))
    P, N, F, UV, T, W, far = [], [], [], [], [], [], []
    base = 0
    with kit.at((middle[0] - ANCHOR[0], 0, middle[1] - ANCHOR[1])):
        for one, two, v, w, past, beyond in sides:
            if high[one] < high[two]:
                one, two = two, one
            if high[one] <= bed or high[one] - high[two] < 0.03:
                continue
            ends = np.array((v, w))
            low, tall = level(two, ends), level(one, ends)
            low, tall = np.minimum(low, tall) - 0.04, np.maximum(low, tall)
            mids = steps[(steps > low.max() + 0.35) & (steps < tall.min() - 0.35)]
            y = np.vstack([low, np.repeat(mids[:, None], 2, 1), tall])
            y = np.stack([y[:, 0], y.mean(1), y[:, 1]], 1)
            plan = np.stack([corner[v], (corner[v] + corner[w]) / 2, corner[w]])
            soft = np.stack([calm[v], (calm[v] + calm[w]) / 2, calm[w]])
            p = stand(np.broadcast_to(plan, (*y.shape, 2)), np.broadcast_to(soft, (*y.shape, 2)), y)
            across, along = unit(p[:, 2] - p[:, 0]), unit(np.gradient(p[:, 1], axis=0))
            face = np.cross(across, along)
            toward = cell[two] - cell[one]
            turn = 1 if (face[:, [0, 2]] @ toward).sum() > 0 else -1
            worn = smooth(2.7, 1.0, y)
            bulge = np.array((-1, 0, 1)) * mix(0.42, 0.75, worn)
            normal = unit(turn * face[:, None] + bulge[..., None] * across[:, None])
            # Dark cracks where the next column goes on, worn edges where none does.
            crack = np.stack([high[past] > y[:, 0], 0 * y[:, 1], high[beyond] > y[:, 2]], 1) * (1 - 0.55 * worn)
            wide = np.linalg.norm(corner[w] - corner[v])
            f = grid(len(y), 3)
            # From afar two edges do, bent only where they stray from a straight line.
            rows = np.array(bends(p[:, 1], 0.14))
            plain = (rows[:, None] * 3 + (0, 2)).ravel()[grid(len(rows), 2)]
            q = p.reshape(-1, 3)
            if (lean_(q, f) * normal.reshape(-1, 3)).sum() < 0:
                f, plain = f[:, ::-1], plain[:, ::-1]
            far.append(plain + base)
            P.append(q), N.append(normal.reshape(-1, 3)), F.append(f + base), W.append(crack.ravel())
            UV.append(np.stack([np.broadcast_to(np.array((0, 0.5, 1)) * wide, y.shape), y + one % 17 * 0.37], -1).reshape(-1, 2))
            T.append(np.broadcast_to(tone[one], q.shape))
            base += len(q)
        # The broken tops.
        around = [[] for _ in range(count)]
        for one, two, v, w, *_ in sides:
            around[one].append((v, w))
            around[two].append((v, w))
        for c in np.nonzero(high > bed)[0]:
            rim = np.unique(np.array(around[c]).ravel())
            d = corner[rim] - cell[c]
            rim = rim[np.argsort(np.arctan2(d[:, 1], d[:, 0]))]
            m = len(rim)
            y = np.append(level(c, rim), high[c] + rng.uniform(-0.05, 0.09))
            p = stand(np.vstack([corner[rim], cell[c]]), np.vstack([calm[rim], cell[c]]), y)
            f = np.stack([np.arange(m), (np.arange(m) + 1) % m, np.full(m, m)], 1)
            plain = np.stack([np.zeros(m - 2, int), np.arange(1, m - 1), np.arange(2, m)], 1)
            if lean_(p, f)[:, 1].sum() < 0:
                f, plain = f[:, ::-1], plain[:, ::-1]
            far.append(plain + base)
            normal = lean_(p, f)
            normal[:m] = unit(normal[:m] + 0.35 * unit(p[:m] - p[m]))
            P.append(p), N.append(normal), F.append(f + base), W.append(np.zeros(m + 1))
            UV.append(np.stack([p[:, 0], p[:, 2] * 0 + y], -1)), T.append(np.broadcast_to(tone[c] * 1.05, p.shape))
            base += m + 1
        kit.add(np.vstack(P), np.vstack(F), np.vstack(UV), np.vstack(N), np.vstack(T), np.concatenate(W), far=[np.vstack(far)])
        # Three tiers of rounded boxes.
        for t in range(3):
            lo, hi = mix(-4, crown, t / 3), mix(-4, crown, (t + 1) / 3)
            there = high > mix(lo, hi, 0.7)
            if there.sum() < 6:
                continue
            p = stand(cell[there], cell[there], np.full(there.sum(), (lo + hi) / 2))
            (x0, _, z0), (x1, _, z1) = np.percentile(p, 4, 0), np.percentile(p, 96, 0)
            half = np.array(((x1 - x0 + pitch) / 2, (hi - lo) / 2 + 0.4, (z1 - z0 + pitch) / 2))
            ball = 0.92 * min(half)
            kit.solid(((x0 + x1) / 2, (lo + hi) / 2, (z0 + z1) / 2), half - ball, ball)
        # Around the foot lie worn boulders and drums of fallen columns, awash.
        kit.part(f"fallen{k}", 500, SEA)
        for i in range(30):
            t = rng.uniform(0, 2 * np.pi) if i % 3 else sheer + np.pi + rng.normal(0, 0.6)
            far = np.interp(t % (2 * np.pi), even, foot, period=2 * np.pi) * rng.uniform(0.93, 1.16)
            s = rng.uniform(0.35, 0.75) if i > 8 else rng.uniform(0.9, 1.7)
            place = np.array((np.cos(t) * far, rng.uniform(-0.8, 0.25) * s, np.sin(t) * far))
            if i % 5 == 0:
                drum(kit, place, pitch * rng.uniform(0.42, 0.55), rng.uniform(1.4, 3.6), turned(X, rng.normal(0, 0.35)) @ turned(Y, rng.uniform(0, 6)), 860 + 40 * k + i)
                continue
            kit.use(LAVA, rng.uniform(0, 0.4), TINT)
            kit.rock(place, s * rng.uniform(0.7, 1.2, 3) * (1, 0.75, 1), 3 if s > 0.9 else 2, 860 + 40 * k + i, 5, 0.13, solid=s > 0.9)
    print(f"stack{k}: crown {crown:.1f}, lump {top:.1f}, foot {mean:.1f}, {(high > bed).sum()} columns, {sum(map(len, F))} triangles")


def drum(kit, centre, radius, long, turn, seed):
    """A length of a column, lying along Z."""
    rng = np.random.default_rng(seed)
    m = int(rng.integers(5, 7))
    a = (np.arange(m) + rng.uniform(-0.2, 0.2, m)) / m * 2 * np.pi
    ring = np.stack([np.cos(a), np.sin(a)], -1) * radius
    kit.use(LAVA, 0.1, TINT)
    with kit.at(centre, turn):
        for i in range(m):
            q = np.stack([ring[i], (ring[i] + ring[(i + 1) % m]) / 2, ring[(i + 1) % m]])
            z = np.linspace(-long / 2, long / 2, 4)[:, None] + 0 * q[:, 0]
            p = np.stack([np.broadcast_to(q[:, 0], z.shape), np.broadcast_to(q[:, 1], z.shape), z], -1)
            p = p + 0.05 * noise(p, 0.8, seed, 2)[..., None] * unit(p * (1, 1, 0))
            n_ = unit(p * (1, 1, 0) + 0.6 * np.append(q[1], 0))
            f = grid(4, 3)
            f = f if (lean_(p.reshape(-1, 3), f) * n_.reshape(-1, 3)).sum() > 0 else f[:, ::-1]
            kit.add(p, f, np.stack([p[..., 0] + p[..., 1], z], -1), n_)
        for e in (-1, 1):
            p = np.vstack([np.column_stack([ring * 0.98, np.full(m, e * long / 2)]), (0, 0, e * (long / 2 + 0.06))])
            f = np.stack([np.arange(m), (np.arange(m) + 1) % m, np.full(m, m)], 1)
            f = f if lean_(p, f)[:, 2].sum() * e > 0 else f[:, ::-1]
            kit.add(p, f, p[:, :2])
        kit.rod((0, 0, -long / 2 + radius), (0, 0, long / 2 - radius), radius * 0.9)


def blowhole(kit):
    """A lip of spatter and broken crust around a shaft to a cave in the surf."""
    kit.part("lip", 700, DRAPED)
    a, s = np.meshgrid(np.linspace(0, 2 * np.pi, 145), np.linspace(0, 1, 44), indexing="ij")
    ring = np.stack([np.cos(a), np.sin(a)], -1)
    # From the dark of the shaft over the lip and out to the rock.
    r = np.interp(s, (0, 0.14, 0.32, 0.52, 1), (0.55, 0.95, 1.45, 2.20, 5.4))
    y = np.interp(s, (0, 0.14, 0.28, 0.42, 0.60, 1), (0.03, 0.10, 0.70, 0.86, 0.42, -0.45))
    r = r * (1 + 0.20 * noise(ring * 1.6, 1.0, 872, 3))
    plan = ring * r[..., None]
    # The spray has broken the crust into plates, each with its own height and tilt.
    rng = np.random.default_rng(871)
    seeds = rng.uniform(-5.6, 5.6, (190, 2))
    off = (plan + 0.12 * np.stack([noise(plan, 0.7, 875, 2), noise(plan, 0.7, 876, 2)], -1))[..., None, :] - seeds
    far = np.linalg.norm(off, axis=-1)
    near = np.argsort(far, -1)[..., :2]
    first, second = (np.take_along_axis(far, near[..., k:k + 1], -1)[..., 0] for k in (0, 1))
    own, lie = near[..., 0], np.take_along_axis(off, near[..., :1, None], -2)[..., 0, :]
    plate = rng.uniform(-0.16, 0.13, 190)[own] + (lie * rng.normal(0, 0.16, (190, 2))[own]).sum(-1)
    worn = smooth(0.12, 0.30, s) * smooth(1.0, 0.75, s)
    y = y + (plate - 0.13 * np.exp(-((second - first) / 0.07) ** 2)) * worn
    y = y + (0.05 * noise(plan, 0.6, 873, 3) + 0.10 * noise(plan, 1.6, 874, 2)) * smooth(0.1, 0.35, s) * smooth(1.0, 0.8, s)
    points, f = np.stack([plan[..., 0], y, plan[..., 1]], -1).reshape(-1, 3), grid(145, 44)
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
        stack(kit, at, k, **spec)
    blowhole(kit)
    kit.bake(samples=110, floor=-0.5, ground=0.30)
    kit.write(0.05)


if __name__ == "__main__":
    stacks()
