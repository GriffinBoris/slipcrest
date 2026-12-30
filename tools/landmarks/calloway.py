"""The wreck of the steamer Calloway on Long Beach, and the lugger further north.

Run python3 tools/landmarks/calloway.py. Along the hull +Z is the bow, +X the
sea and Y = 0 the sand at the anchor. She broke her back over the bar. The bow
half lies on its landward bilge and the stern half has settled deeper behind it.
A machine can cross between them, or go in there and leave through the side.
"""
import sys

from kit import *

LONG, DEEP, BEAM = 84.0, 8.6, 6.4
GIRTH = 13.6
FRAME = 0.76
BREAK = 0.455


def hull(s, t):
    """Half breadth, height and length of the shell. s runs from the stern to
    the bow and t up the girth from the keel to the rail."""
    s, t = np.broadcast_arrays(np.asarray(s, "f8"), np.asarray(t, "f8"))
    fore, aft = np.clip((1 - s) / 0.27, 0, 1), np.clip(s / 0.17, 0, 1)
    deep = DEEP + 2.1 * np.clip((s - 0.5) / 0.5, 0, 1) ** 2 + 1.0 * np.clip((0.5 - s) / 0.5, 0, 1) ** 2
    full = np.minimum(fore, np.clip(s / 0.33, 0, 1))
    # Boxy amidships and a wedge towards the ends.
    n = 1.25 + 2.6 * smooth(0, 1, full)
    turn = np.linspace(0, 1, 33)
    # Follow the section and space the points evenly along it.
    a = turn * np.pi / 2
    x = np.sin(a) ** (2 / n[..., None])
    y = (1 - np.cos(a) ** (2 / n[..., None])) * 0.52
    side = np.linspace(0.52, 1, 9)[1:]
    x = np.concatenate([x, np.ones(x.shape[:-1] + (8,))], -1)
    y = np.concatenate([y, np.broadcast_to(side, y.shape[:-1] + (8,))], -1)
    high = y * deep[..., None]
    blunt = mix(0.95, 0.46, smooth(0, 0.9, y))
    stern = mix(1.25, 0.40, smooth(0.35, 0.72, y))
    wide = BEAM * x * np.minimum(fore[..., None] ** blunt, np.clip(s[..., None] / mix(0.34, 0.12, smooth(0.35, 0.72, y)), 0, 1) ** stern)
    wide = wide * (1 - 0.03 * smooth(0.7, 1, y))
    step = np.hypot(np.diff(wide, axis=-1), np.diff(high, axis=-1))
    along = np.concatenate([np.zeros(step.shape[:-1] + (1,)), np.cumsum(step, -1)], -1)
    want = t * along[..., -1]
    k = np.clip((along[..., 1:-1] <= want[..., None]).sum(-1), 0, along.shape[-1] - 2)
    pick = lambda v, i: np.take_along_axis(v, i[..., None], -1)[..., 0]
    f = np.clip((want - pick(along, k)) / np.maximum(pick(along, k + 1) - pick(along, k), 1e-9), 0, 1)
    b, h = mix(pick(wide, k), pick(wide, k + 1), f), mix(pick(high, k), pick(high, k + 1), f)
    # The forecastle and the poop stand on the sides of the hull.
    h = h + (2.1 * smooth(0.868, 0.872, s) + 1.7 * smooth(0.142, 0.138, s)) * np.clip((t - 0.80) / 0.20, 0, 1)
    z = (s - 0.5) * LONG
    # The stem rakes forward and the counter hangs over the screw.
    z = z + 1.3 * smooth(0.90, 1, s) * (h / 11 - 0.4) - 5.0 * smooth(0.16, 0.0, s) * (h / 9 - 0.75)
    return b, h, z


def at_height(s, h):
    """The girth at which the shell reaches a height."""
    t = np.linspace(0, 1, 121)
    y = hull(np.full(121, s), t)[1]
    return float(np.interp(h, y, t))


def wasting(z, v, side):
    """Where the plate has survived a century of surf. The cut lies at zero."""
    q = np.stack([z, v + 40 * side], -1)
    field = 0.62 + 0.42 * noise(q, 9, 3) + 0.30 * noise(q, 3.1, 4) + 0.17 * noise(q, 1.1, 5) + 0.09 * noise(q, 0.42, 6) + 0.05 * noise(q, 0.19, 8)
    # Whole plates have dropped out along their rivets.
    strake = np.floor(v / 1.30)
    shift = np.mod(strake * 0.5, 1) * 2.75 + np.mod(strake * 0.37, 1) * 0.8
    butt = np.floor((z + shift) / 5.5)
    luck = np.random.default_rng(77 + (side > 0)).uniform(0, 1, 4096)[((strake * 97 + butt * 13).astype(int)) & 4095]
    inset = np.minimum(np.minimum(np.mod(v, 1.30), 1.30 - np.mod(v, 1.30)), np.minimum(np.mod(z + shift, 5.5), 5.5 - np.mod(z + shift, 5.5)))
    lost = 0.06 + 0.24 * smooth(9.0, 13.0, v)
    ragged = 0.05 * noise(q, 0.5, 9, 2)
    return np.where(luck < lost, np.minimum(field, 0.02 + ragged - 2.0 * inset + 0.05), field)


# Openings to ride through: the middle along the ship, the side, half the width
# and the height above the sand.
GAPS = ((14.0, 1, 3.3, 4.1), (-17.5, -1, 3.0, 3.9))


def rooted(solid, seeds):
    """The part of a grid that still hangs together with its seeds."""
    seen, count = solid & seeds, -1
    while seen.sum() != count:
        count = seen.sum()
        for _ in range(12):
            near = seen.copy()
            near[1:] |= seen[:-1]
            near[:-1] |= seen[1:]
            near[:, 1:] |= seen[:, :-1]
            near[:, :-1] |= seen[:, 1:]
            seen = near & solid
    return seen


class Half:
    """One half of the ship in its own frame."""

    def __init__(self, first, last, origin, turn):
        self.first, self.last, self.origin, self.turn = first, last, np.asarray(origin, "f8"), turn


FORE = Half(BREAK + 0.02, 1.0, (0.6, -2.75, 1.4), turned(Z, np.radians(9)) @ turned(X, np.radians(-1.6)))
AFT = Half(0.0, BREAK - 0.03, (2.6, -3.35, -2.0), turned(Z, np.radians(13)) @ turned(X, np.radians(0.8)) @ turned(Y, np.radians(-5)))


def torn(half, z):
    """How far a point lies inside the broken end of its half."""
    edge = (BREAK + 0.02 - 0.5) * LONG if half is FORE else (BREAK - 0.03 - 0.5) * LONG
    return z - edge if half is FORE else edge - z


def opening(z, y, side):
    """Below zero inside the gaps, by the height above the sand."""
    out = np.full(np.shape(z), 9.0)
    for middle, where, half, high in GAPS:
        if where == side:
            out = np.minimum(out, np.maximum(np.abs(z - middle) - half, y - high) + 0.25 * noise(np.stack([z, y], -1), 1.6, 12, 3))
    return out


def shell(kit, half, side):
    cell = 0.20
    n = int((half.last - half.first) * LONG / cell)
    s = np.linspace(half.first, half.last, n + 1)
    t = np.linspace(0.10, 1, int(GIRTH * 0.9 / cell) + 1)
    S, T = np.meshgrid(s, t, indexing="ij")
    b, h, z = hull(S, T)
    v = T * GIRTH
    # Water has pressed the plates in between the frames.
    bay = np.mod((z + 100) / FRAME, 1)
    dent = 0.030 * np.sin(np.pi * bay) ** 2 * (0.6 + 0.6 * noise(np.stack([z, v], -1), 2.5, 21)) + 0.07 * np.maximum(0, noise(np.stack([z, v], -1), 4.5, 22 + (side > 0)))
    lap = 0.016 * (np.floor(v / 1.30) % 2)
    b = np.maximum(b - dent + lap, 0.02)
    points = np.stack([side * b, h, z], -1)
    y = kit.world(points)[..., 1]
    keep = wasting(z, v, side)
    keep = keep - 0.72 * smooth(0.62, 1.0, T) * (1 - smooth(0.84, 0.90, S)) + 0.35 * smooth(0.84, 0.90, S) + 0.22 * smooth(0.12, 0.05, S)
    # The surf works hardest just above the sand on the sea side.
    keep = keep + 0.25 * smooth(1.2, 0.0, y) - 0.10 * (side > 0)
    end = torn(half, z)
    keep = np.minimum(keep, 0.32 * end - 0.9 + 0.62 * noise(np.stack([z, v], -1), 2.6, 31 + (side > 0), 3) - 0.16 * smooth(5, 12, v))
    keep = np.minimum(keep, 0.9 * opening(z, y, side))
    # Portholes under the forecastle and the poop.
    for middle in (*np.arange(0.885, 0.965, 0.022), *np.arange(0.035, 0.12, 0.026)):
        hole = np.hypot(z - hull(middle, 0.86)[2], v - 0.862 * GIRTH) - 0.17
        keep = np.where(hole < 0.12, np.minimum(keep, hole * 3), keep)
    buried = smooth(-0.75, -0.55, y)
    keep = np.minimum(keep, buried - 0.5)
    keep = np.where(rooted(keep > 0, y < 0.1), keep, np.minimum(keep, -0.02))
    kit.kept[half.first, side] = s, keep
    age = np.clip(0.78 - 1.35 * np.minimum(keep, 0.5) + 0.12 * smooth(1.4, 0.2, y), 0, 1)
    kit.use(PLATE, 0.5)
    uv = np.stack([z * side, v], -1)
    if side < 0:
        kit.skin(points, keep, 0.022, uv, age=age, inner_age=np.minimum(1, age + 0.25))
    else:
        kit.skin(points[::-1], keep[::-1], 0.022, uv[::-1], age=age[::-1], inner_age=np.minimum(1, age + 0.25)[::-1])
    # Solids stand where most of the plate does.
    step = 12
    for i in range(0, n - step + 1, step):
        for low, high in ((0.1, 1.5), (1.5, 3.4), (3.4, 6.0)):
            rows = (y[i:i + step] > low) & (y[i:i + step] < high)
            if rows.sum() < 8 or (keep[i:i + step][rows] > 0).mean() < 0.45:
                continue
            p = points[i:i + step][rows]
            j = np.where(rows.any(0))[0]
            a, c = points[i + step // 2, j[0]], points[i + step // 2, j[-1]]
            along = unit(points[i + step, j[len(j) // 2]] - points[i, j[len(j) // 2]])
            up = unit((c - a) - ((c - a) @ along) * along)
            with kit.at(p.mean(0), np.stack([np.cross(up, along), up, along])):
                kit.solid((0, 0, 0), (0.05, 0.5 * np.linalg.norm(c - a), 0.5 * step * cell + 0.1), 0.10)
    return S, T


def ribs(kit, half, side):
    kit.use(STEEL, 0.6)
    lo, hi = half.first * LONG, half.last * LONG
    for k, at in enumerate(np.arange(np.ceil(lo / FRAME) * FRAME, hi - 1.5, FRAME)):
        s = at / LONG
        luck = kit.rng.uniform()
        end = torn(half, (s - 0.5) * LONG)
        top = 1.0 if s > 0.87 or s < 0.13 else kit.rng.uniform(0.80, 1.0) if luck > 0.30 else kit.rng.uniform(0.52, 0.8)
        top *= mix(0.62, 1.0, smooth(-0.5, 4.0, end + kit.rng.normal(0, 0.8)))
        t = np.linspace(0.12, top, 15)
        b, h, z = hull(np.full(15, s), t)
        away = np.gradient(np.stack([b, h], -1), axis=0)
        away = unit(np.stack([away[:, 1], -away[:, 0]], -1)) * mix(0.165, 0.23, smooth(0.8, 0.9, s))
        path = np.stack([side * np.maximum(b - away[:, 0], 0.03), h - away[:, 1], z], -1)
        y = kit.world(path)[:, 1]
        gap = opening(z, y, side)
        first = np.argmax(y > -0.4)
        path = path[max(0, first - 1):]
        gap = gap[max(0, first - 1):]
        if len(path) < 3:
            continue
        # Free ends lean and curl where the plate no longer holds them.
        loose = np.linspace(0, 1, len(path)) ** 5
        path = path + loose[:, None] * kit.rng.normal(0, 0.16, 3) * (0, 1, 1) - loose[:, None] * (side * abs(kit.rng.normal(0, 0.2)), 0, 0)
        pieces, start = [], None
        for i, clear in enumerate(np.append(gap > 0.12, False)):
            if clear and start is None:
                start = i
            if not clear and start is not None:
                pieces.append(path[start:i])
                start = None
        w = 0.082 * kit.rng.uniform(0.8, 1.05)
        section = [(-w, -0.075), (w * 0.2, -0.075), (w * 0.2, 0.075), (-w * 0.05, 0.075), (-w * 0.05, -0.055), (-w, -0.055)]
        for piece in pieces:
            if len(piece) > 2:
                kit.age = kit.rng.uniform(0.35, 0.95)
                inward = np.tile((-side, 0.0, 0.0), (len(piece), 1))
                kit.bar(piece, section if side > 0 else [(-x, q) for x, q in section], inward)


def beams(kit, half):
    """Deck beams, stringers and pillars of the main deck and the one below."""
    T_SECTION = [(-0.07, -0.10), (0.07, -0.10), (0.07, -0.085), (0.010, -0.085), (0.010, 0.10), (-0.010, 0.10), (-0.010, -0.085), (-0.07, -0.085)]
    kit.use(STEEL, 0.6)
    for level, share in ((7.45, 0.62), (4.95, 0.42)):
        for at in np.arange(np.ceil(half.first * LONG / FRAME / 2) * FRAME * 2, half.last * LONG - 3, FRAME * 2):
            s = at / LONG
            end = torn(half, (s - 0.5) * LONG)
            low = level + 2.1 * np.clip((s - 0.5) / 0.5, 0, 1) ** 2 + 1.0 * np.clip((0.5 - s) / 0.5, 0, 1) ** 2
            b = float(hull(s, at_height(s, low))[0]) - 0.1
            if b < 0.5 or end < 0.8 or kit.rng.uniform() > share + 0.35 * (s > 0.84) + 0.2 * (s < 0.14):
                continue
            z = (s - 0.5) * LONG
            x = np.linspace(-b, b, 9)
            path = np.stack([x, low + 0.16 * (1 - (x / b) ** 2), np.full(9, z)], -1)
            fate = kit.rng.uniform()
            riding = any(abs(z - g[0]) < g[2] + 5 for g in GAPS)
            if fate < 0.22 and level > 5 and not riding:
                # Torn off at one side and hanging from the other.
                sign = kit.rng.choice((-1, 1))
                drop = kit.rng.uniform(1.0, 3.2)
                path[:, 1] -= drop * np.clip(sign * (x / b) * 0.5 + 0.5, 0, 1) ** 1.3
            elif fate < 0.45:
                keep = kit.rng.integers(3, 7)
                path = path[:keep] if kit.rng.uniform() < 0.5 else path[-keep:]
                path[:, 1] -= np.linspace(0, 0.35, len(path)) ** 1.5 * (1 if path[0, 0] < -b + 0.1 else 0)
            else:
                path[:, 1] -= kit.rng.uniform(0, 0.12) * (1 - (x / b) ** 2)
            kit.age = kit.rng.uniform(0.3, 0.9)
            kit.bar(path, T_SECTION, Y)
            if fate >= 0.45 and level < 5 and kit.rng.uniform() < 0.5 and not riding:
                kit.tube([(0, -0.5, z), (0, low, z)], 0.055, 7, solid=True)


def decks(kit, half):
    """What is left of the deck: ragged plate along the sides, planks at the ends."""
    cell = 0.25
    s = np.arange(half.first, half.last, cell / LONG)
    u = np.linspace(-1, 1, 49)
    S, U = np.meshgrid(s, u, indexing="ij")
    for level, seed in ((7.56, 51), (5.06, 61)):
        low = level + 2.1 * np.clip((s - 0.5) / 0.5, 0, 1) ** 2 + 1.0 * np.clip((0.5 - s) / 0.5, 0, 1) ** 2
        fore = (s > 0.872) | (s < 0.138)
        if seed == 51:
            low = low + np.where(s > 0.872, 2.0, np.where(s < 0.138, 1.6, 0))
        wide = np.array([hull(a, at_height(a, l))[0] for a, l in zip(s, low)]) - 0.05
        x, z = U * wide[:, None], (S - 0.5) * LONG
        p = np.stack([x, low[:, None] + 0.16 * (1 - U**2) - 0.12 * np.maximum(0, noise(np.stack([x, z], -1), 3.0, seed + 4)), z], -1)
        q = np.stack([x, z], -1)
        edge = wide[:, None] * (1 - np.abs(U))
        keep = 0.30 - 0.55 * smooth(0.3, 2.2, edge) + 0.42 * noise(q, 4.0, seed) + 0.22 * noise(q, 1.2, seed + 1) + 0.10 * noise(q, 0.4, seed + 2)
        if seed == 51:
            keep = keep + 0.50 * fore[:, None]
        # Hatches stay open to the sky.
        for a, b in ((0.56, 0.66), (0.74, 0.83), (0.20, 0.30)):
            keep = np.where((S > a) & (S < b) & (np.abs(x) < 2.6), np.minimum(keep, -0.1), keep)
        keep = np.minimum(keep, 0.35 * torn(half, z) - 0.8 + 0.4 * noise(q, 2.0, seed + 3))
        if seed == 61:
            keep = keep - 0.22 - 0.5 * (np.min([np.abs(z - g[0]) - g[2] for g in GAPS], 0) < 3)
        keep = np.where(wide[:, None] < 0.3, -1, keep)
        # A deck without a side below it has long fallen in.
        seeds = np.zeros(keep.shape, bool)
        for side, column in ((-1, slice(0, 3)), (1, slice(-3, None))):
            along, left = kit.kept[half.first, side]
            at = np.clip(np.searchsorted(along, s), 0, len(along) - 1)
            girth = np.array([at_height(a, l) for a, l in zip(s, low)])
            row = np.clip(((girth - 0.10) / 0.90 * (left.shape[1] - 1)).astype(int) - 1, 0, left.shape[1] - 1)
            seeds[:, column] = (left[at, row] > 0)[:, None]
        keep = np.where(rooted(keep > 0, seeds), keep, np.minimum(keep, -0.02))
        kit.use(PLATE, 0.7)
        kit.skin(p[:, ::-1], keep[:, ::-1], 0.018, np.stack([z, x + 20], -1)[:, ::-1], age=np.clip(0.85 - keep, 0.2, 1)[:, ::-1])
    for a, b in ((0.56, 0.66), (0.74, 0.83), (0.20, 0.30)):
        if half.first < a < half.last:
            low = 7.62 + 2.1 * np.clip((a - 0.5) / 0.5, 0, 1) ** 2 + 0.7 * np.clip((0.5 - a) / 0.5, 0, 1) ** 2
            kit.use(PLATE, 0.6)
            for x in (-2.6, 2.6):
                kit.box((x, low + 0.35, ((a + b) / 2 - 0.5) * LONG), (0.03, 0.75, (b - a) * LONG), bevel=0.01)
            for c in (a, b):
                z = (c - 0.5) * LONG
                kit.box((0, low + 0.35, z), (5.2, 0.75, 0.03), bevel=0.01)
                # Strong beams and pillars carry the hatch.
                kit.use(STEEL, 0.7)
                wide = float(hull(c, at_height(c, low))[0]) - 0.1
                x = np.linspace(-wide, wide, 9)
                kit.bar(np.stack([x, low - 0.22 + 0.1 * (1 - (x / wide) ** 2), np.full(9, z)], -1), [(-0.09, -0.16), (0.09, -0.16), (0.09, 0.16), (-0.09, 0.16)], Y)
                for x in (-2.6, 2.6):
                    kit.tube([(x, -0.2, z), (x, low - 0.1, z)], 0.075, 8, solid=True)
                kit.use(PLATE, 0.6)


LETTERS = dict(C=[[(1, 0.15), (0.75, 0), (0.25, 0), (0, 0.2), (0, 0.8), (0.25, 1), (0.75, 1), (1, 0.85)]], A=[[(0, 0), (0.5, 1), (1, 0)], [(0.2, 0.38), (0.8, 0.38)]],
               L=[[(0, 1), (0, 0), (0.9, 0)]], O=[[(0.25, 0), (0, 0.2), (0, 0.8), (0.25, 1), (0.75, 1), (1, 0.8), (1, 0.2), (0.75, 0), (0.25, 0)]],
               W=[[(0, 1), (0.25, 0), (0.5, 0.8), (0.75, 0), (1, 1)]], Y=[[(0, 1), (0.5, 0.48), (1, 1)], [(0.5, 0.48), (0.5, 0)]])


def bow(kit):
    """The forecastle: stem bar, name, anchors, windlass, bitts and rails."""
    kit.use(STEEL, 0.55)
    t = np.linspace(0.02, 1, 16)
    b, h, z = hull(np.full(16, 0.9995), t)
    stem = np.stack([0 * h, h, z + 0.05], -1)
    kit.bar(stem, [(-0.05, -0.13), (0.05, -0.13), (0.05, 0.13), (-0.05, 0.13)], Z)
    kit.rod(stem[4], stem[-1], 0.16)
    kit.use(PAINT, 0.30, (0.80, 0.78, 0.70))
    for side in (-1, 1):
        for i, letter in enumerate("CALLOWAY"):
            for stroke in LETTERS[letter]:
                q = np.array(stroke, "f8") * (0.30, 0.42) + (i * 0.43, 0)
                s = 0.935 - side * (q[:, 0] - 1.7) / LONG
                p = [hull(a, 0.925 + c / GIRTH) for a, c in zip(s, q[:, 1])]
                path = np.array([(side * (float(b) + 0.045), float(h), float(z)) for b, h, z in p])
                kit.bar(path, [(-0.028, -0.012), (0.028, -0.012), (0.028, 0.012), (-0.028, 0.012)], (side, 0.15, 0.25), caps=False)
    kit.use(STEEL, 0.6)
    for side in (-1, 1):
        b, h, z = [float(v) for v in hull(0.952, 0.80)]
        with kit.at((side * (b + 0.08), h, z), np.stack([(0, 0, side), (0, 1, 0), (-side, 0, 0)])):
            # Hawse pipe and a stockless anchor hanging from it.
            with kit.at(turn=np.stack([X, -Z, Y])):
                kit.lathe([(0.20, 0.10), (0.27, 0.12), (0.32, 0.05), (0.30, -0.06)], 16)
            if side < 0:
                kit.box((0, -0.75, -0.16), (0.16, 1.5, 0.14), bevel=0.03)
                kit.box((0, -1.5, -0.14), (1.05, 0.26, 0.30), bevel=0.06)
                for x in (-0.42, 0.42):
                    kit.bar([(x, -1.5, -0.1), (x * 1.12, -1.0, -0.36), (x * 1.0, -0.62, -0.42)], [(-0.10, -0.05), (0.10, -0.05), (0.04, 0.05), (-0.04, 0.05)], Z)
            else:
                chain(kit, [(0, 0, -0.1), (0.1, -2.0, -0.30), (0.25, -4.6, -0.55), (0.6, -6.2, -1.4)], 0.055)
    low = float(hull(0.93, 0.93)[1])
    with kit.at((0, low - 0.35, (0.925 - 0.5) * LONG)):
        windlass(kit)
    for s, x in ((0.958, 1.1), (0.958, -1.1), (0.89, 3.0), (0.89, -3.0)):
        with kit.at((x, low - 0.2 + 2.0 * (s - 0.93), (s - 0.5) * LONG)):
            for d in (-0.32, 0.32):
                with kit.at((0, 0, d)):
                    kit.lathe([(0.15, 0), (0.13, 0.04), (0.12, 0.50), (0.17, 0.55), (0.17, 0.62), (0, 0.66)], 14)
    rail(kit, 0.876, 0.985, 0.62)


def rail(kit, a, b, share):
    """Stanchions and what is left of the rails between them."""
    kit.use(STEEL, 0.8)
    for side in (-1, 1):
        s = np.arange(a, b, 1.35 / LONG)
        feet = np.array([[side * float(q[0]), float(q[1]), float(q[2])] for q in (hull(x, 1.0) for x in s)])
        heads = feet + (0, 1.0, 0) + kit.rng.normal(0, 0.07, feet.shape)
        for p, q in zip(feet, heads):
            if kit.rng.uniform() < share:
                kit.tube([p, q], 0.018, 5)
        for up in (0.52, 1.0):
            for i in range(len(s) - 1):
                if kit.rng.uniform() < share * 0.7:
                    p, q = mix(feet[i], heads[i], up), mix(feet[i + 1], heads[i + 1], up)
                    kit.tube([p, (p + q) / 2 - (0, 0.05, 0), q], 0.014, 5, caps=False)


def chain(kit, path, r):
    """Stud links along a path, every other one turned."""
    path = np.asarray(path, "f8")
    d = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    pitch = r * 3.9
    for i, at in enumerate(np.arange(0, d[-1] - pitch, pitch)):
        p = np.array([np.interp(at + e, d, path[:, k]) for e in (0, pitch) for k in range(3)]).reshape(2, 3)
        t = unit(p[1] - p[0])
        side = unit(np.cross(t, X if i % 2 else unit((0.3, 0.2, 1))))
        a = np.linspace(0, 2 * np.pi, 9)
        ring = p.mean(0) + np.cos(a)[:, None] * t * pitch * 0.80 + np.sin(a)[:, None] * side * r * 1.35
        kit.tube(ring, r * 0.5, 5, caps=False)


def windlass(kit):
    kit.use(STEEL, 0.6)
    for x in (-0.95, 0.95):
        kit.box((x, 0.45, 0), (0.12, 0.95, 0.85), bevel=0.03)
    with kit.at((0, 0.72, 0), np.stack([Y, X, -Z])):
        kit.lathe([(0.07, -1.55), (0.26, -1.55), (0.20, -1.35), (0.26, -1.15), (0.10, -1.12), (0.10, -0.86), (0.36, -0.80), (0.30, -0.55), (0.36, -0.35), (0.12, -0.32),
                   (0.12, 0.32), (0.36, 0.35), (0.30, 0.55), (0.36, 0.80), (0.10, 0.86), (0.10, 1.12), (0.26, 1.15), (0.20, 1.35), (0.26, 1.55), (0.07, 1.55)], 18)
        kit.lathe([(0.52, -0.09), (0.55, -0.09), (0.55, 0.09), (0.52, 0.09)], 26)
    kit.box((0, 0.05, 0), (2.3, 0.12, 1.1), bevel=0.02)


def boiler(kit, holes=True, solid=True):
    """A Scotch boiler with three furnaces, its axis along Z."""
    R, L = 2.25, 3.5
    kit.use(PLATE, 0.62)
    a = np.linspace(0, 2 * np.pi, 97)
    l = np.linspace(-L / 2, L / 2, 25)
    A, S = np.meshgrid(a, l, indexing="ij")
    q = np.stack([A * R, S], -1)
    r = R - 0.05 * np.maximum(0, noise(np.stack([np.cos(A) * 2, np.sin(A) * 2, S], -1), 1.7, 71))
    p = np.stack([r * np.cos(A), r * np.sin(A), S], -1)
    age = np.clip(0.55 + 0.35 * noise(np.stack([np.cos(A) * 2, np.sin(A) * 2, S], -1), 1.0, 72, 3), 0, 1)
    keep = 0.62 + 0.5 * noise(np.stack([np.cos(A) * 2, np.sin(A) * 2, S], -1), 1.5, 74, 3)
    kit.skin(p, keep, 0.03, np.stack([q[..., 0], q[..., 1] + 2.6], -1), age=age)
    for s in (-1, 1):
        with kit.at((0, 0, s * (L / 2 - 0.10)), np.stack([X * s, Y, Z * s])):
            g = np.linspace(-R, R, 73)
            U, V = np.meshgrid(g, g, indexing="ij")
            keep = R - 0.01 - np.hypot(U, V)
            if s > 0:
                for x, y in ((-1.25, -0.62), (0, -1.12), (1.25, -0.62)):
                    keep = np.minimum(keep, np.hypot(U - x, V - y) - 0.52)
            kit.skin(np.stack([U, V, 0 * U], -1)[::-1], keep[::-1], 0.03, np.stack([U + 8, V + 8], -1)[::-1], age=0.7)
            kit.use(STEEL, 0.7)
            with kit.at((0, 0, 0.09), np.stack([X, Z, -Y])):
                kit.lathe([(R - 0.10, 0.0), (R - 0.10, 0.06), (R + 0.035, 0.06), (R + 0.035, -0.05)], 64)
            if s > 0:
                for x, y in ((-1.25, -0.62), (0, -1.12), (1.25, -0.62)):
                    with kit.at((x, y, 0), np.stack([X, Z, -Y])):
                        kit.lathe([(0.52, -2.4), (0.52, 0.10), (0.58, 0.10), (0.58, 0.0)], 26, inside=False)
                        kit.lathe([(0.50, 0.10), (0.50, -2.4), (0, -2.4)], 26)
                # Rows of smoke tubes above the furnaces.
                kit.part("detail", 60)
                for i in range(-9, 10):
                    for j in range(0, 8):
                        x, y = i * 0.17, 0.12 + j * 0.17
                        if np.hypot(x, y) < 1.75 and abs(i) > 0 and kit.rng.uniform() > 0.1:
                            with kit.at((x, y, 0.02), np.stack([X, Z, -Y])):
                                kit.lathe([(0.055, 0), (0.055, 0.04), (0.038, 0.04), (0.030, -0.03), (0, -0.03)], 7)
                kit.part("works")
            kit.use(PLATE, 0.62)
    if solid:
        kit.solid((0, 0, 0), (R * 0.62, R * 0.62, L / 2 - 0.2), R * 0.32)


def engine(kit):
    """A triple expansion engine on its bed. The cylinders have lost their lagging."""
    kit.use(STEEL, 0.5)
    for x in (-1.05, 1.05):
        kit.box((x, 0.25, 0), (0.34, 0.5, 5.6), bevel=0.04)
    kit.tube([(0, 0.62, -3.4), (0, 0.62, 3.2)], 0.17, 14)
    for z, r, h in ((-1.85, 0.95, 1.5), (0.05, 0.66, 1.4), (1.65, 0.44, 1.3)):
        for x in (-1.0, 1.0):
            for d in (-0.42, 0.42):
                kit.bar([(x, 0.45, z + d), (x * 0.72, 3.0, z + d * 0.9)], [(-0.10, -0.14), (0.10, -0.14), (0.10, 0.14), (-0.10, 0.14)], X)
        with kit.at((0, 3.0, z)):
            kit.lathe([(r * 0.4, 0), (r + 0.16, 0), (r + 0.16, 0.10), (r + 0.02, 0.10), (r + 0.02, h - 0.14), (r + 0.16, h - 0.14), (r + 0.16, h), (r * 0.9, h + 0.02), (r * 0.7, h + 0.14), (0, h + 0.2)], 28)
            kit.box((r + 0.32, h / 2, 0), (0.5, h * 0.8, r * 1.3), bevel=0.05)
        kit.tube([(0, 3.0, z), (0, 2.0, z)], 0.08, 10)
        kit.tube([(0, 2.0, z), (0.30 * np.sin(z * 2), 0.9 + 0.2 * np.cos(z * 2), z)], 0.10, 10)
        kit.box((0.18 * np.sin(z * 2), 0.72, z), (0.5, 0.75, 0.18), turned(Z, z), 0.05)
    kit.solid((0, 1.6, 0), (0.95, 1.7, 2.6), 0.15)


def stern(kit):
    kit.use(STEEL, 0.65)
    z = hull(0.035, 0.5)[2]
    kit.bar([(0, 0.2, z - 0.2), (0, 3.2, z - 0.5), (0, 6.0, z - 1.6)], [(-0.09, -0.16), (0.09, -0.16), (0.09, 0.16), (-0.09, 0.16)], Z)
    g, h = np.meshgrid(np.linspace(0, 1.9, 16), np.linspace(0, 5.0, 40), indexing="ij")
    keep = 0.45 + 0.4 * noise(np.stack([g, h], -1), 1.6, 81, 3) - 0.6 * smooth(1.3, 2.0, g + 0.15 * h)
    with kit.at((0, 0.8, z - 0.55), turned(Y, 0.35)):
        kit.use(PLATE, 0.7)
        kit.skin(np.stack([0 * g, h, -g], -1), keep, 0.06, np.stack([g, h], -1), age=0.75)
    with kit.at((0, 1.9, z + 1.1), np.stack([X, Z, -Y])):
        kit.use(STEEL, 0.6)
        kit.lathe([(0.0, -0.75), (0.16, -0.65), (0.27, -0.35), (0.30, 0.2), (0.26, 0.4), (0.13, 0.5), (0.13, 3.0)], 18)
        for i in range(4):
            a = i * np.pi / 2 + 0.5
            u, v = np.meshgrid(np.linspace(0.2, 1, 13), np.linspace(-1, 1, 11), indexing="ij")
            r = 0.25 + 1.75 * u
            wide = 0.52 * np.sin(np.clip(u * 0.95, 0, 1) * np.pi) ** 0.55 + 0.05
            twist = 1.0 - 0.55 * u
            p = np.stack([r, v * wide * np.sin(twist), v * wide * np.cos(twist)], -1)
            p = p @ np.array([(np.cos(a), 0, np.sin(a)), (0, 1, 0), (-np.sin(a), 0, np.cos(a))])
            kit.skin(p, 1.0 if i != 2 else 0.55 - u + 0.1 * noise(p, 0.4, 5), 0.07, np.stack([r, v], -1), age=0.6)
    rail(kit, 0.01, 0.13, 0.5)


def spars(kit):
    """The foremast still stands. Its derrick has come down across the rail."""
    kit.use(STEEL, 0.5)
    z = (0.700 - 0.5) * LONG
    lean = lambda y: np.array([0.05 * (y / 10) ** 2, y, z - 0.35 * (y / 10) ** 1.5])
    path = np.array([lean(y) for y in np.linspace(0, 21.5, 14)])
    kit.tube(path, np.linspace(0.33, 0.14, 14), 16)
    kit.rod(path[0], path[6], 0.32)
    for y, w in ((14.6, 1.15), (15.0, 0.8)):
        kit.box(lean(y), (2 * w, 0.09, 0.22), bevel=0.03)
    kit.tube([lean(21.3), lean(21.3) + (0.02, 1.9, 0)], (0.06, 0.03), 7)
    with kit.at(lean(2.2)):
        kit.lathe([(0.34, 0), (0.52, 0), (0.52, 0.10), (0.36, 0.16)], 16)
    foot, head = lean(8.6) + (-0.4, 0, 0.1), np.array((-9.6, 5.2, z + 8.5))
    kit.tube(np.linspace(foot, head, 7) - np.array([0, 0.25, 0]) * np.sin(np.linspace(0, np.pi, 7))[:, None], np.linspace(0.13, 0.09, 7), 10)
    kit.tube([lean(11.2) + (0, 0, -0.2), lean(12.6) + (3.6, 2.0, -2.8), lean(13.0) + (6.4, 3.4, -4.4)], (0.13, 0.11, 0.08), 10)
    # Stays that still hold, and some that hang.
    kit.use(ROPE, 0.6, (0.25, 0.2, 0.17))
    for side, dz, up in ((1, 5.5, 14.4), (-1, 5.0, 14.4), (1, 7.2, 14.4)):
        s = 0.700 + dz / LONG
        b, h, zz = [float(v) for v in hull(s, 1.0)]
        a, c = lean(up), np.array((side * b, h, zz))
        t = np.linspace(0, 1, 12)[:, None]
        kit.tube(a + (c - a) * t - np.array([0, 0.35, 0]) * 4 * t * (1 - t), 0.014, 4, caps=False)
    b, h, zz = [float(v) for v in hull(0.985, 1.0)]
    a, c = lean(20.8), np.array((0, h, zz))
    t = np.linspace(0, 1, 16)[:, None]
    kit.tube(a + (c - a) * t - np.array([0, 1.1, 0]) * 4 * t * (1 - t), 0.016, 4, caps=False)
    kit.tube([lean(14.9) + (1.0, 0, 0), lean(9) + (1.5, 0, 0.4), lean(5) + (1.25, 0, 0.2)], 0.012, 4, caps=False)


def funnel(kit):
    """Rolled off its base and half full of sand."""
    a, l = np.linspace(0, 2 * np.pi, 65), np.linspace(0, 7.6, 45)
    A, L = np.meshgrid(a, l, indexing="ij")
    # Its own weight has squashed it.
    r = 0.98 + 0.05 * noise(np.stack([np.cos(A), np.sin(A), L], -1), 1.4, 91, 2)
    p = np.stack([r * 1.18 * np.cos(A), r * 0.80 * np.sin(A) + 0.42, L - 3.8], -1)
    q = np.stack([np.cos(A) * 1.5, np.sin(A) * 1.5, L], -1)
    keep = 0.50 + 0.45 * noise(q, 1.9, 92, 3) + 0.10 * noise(q, 0.4, 95, 2) - 0.7 * smooth(6.6, 7.6, L)
    keep = np.minimum(keep, p[..., 1] + 0.4)
    kit.use(PLATE, 0.6)
    kit.skin(p, keep, 0.02, np.stack([A * 1.0, L + 12], -1), age=np.clip(0.9 - keep, 0.1, 1))
    kit.use(STEEL, 0.6)
    for z in (-3.7, -1.2, 1.3):
        c = np.linspace(-0.3, np.pi + 0.3, 19)
        kit.tube(np.stack([1.21 * np.cos(c), 0.83 * np.sin(c) + 0.42, np.full(19, z)], -1), 0.035, 6)
    kit.solid((0, 0.35, -0.4), (0.5, 0.12, 2.9), 0.62)


def scrap(kit, k):
    """A torn plate with the stumps of its frames."""
    rng = np.random.default_rng(300 + k)
    L, W = rng.uniform(2.0, 5.2), rng.uniform(1.2, 2.5)
    u, v = np.meshgrid(np.linspace(-L / 2, L / 2, int(L / 0.14)), np.linspace(-W / 2, W / 2, int(W / 0.14)), indexing="ij")
    q = np.stack([u, v], -1)
    bend = rng.uniform(-0.16, 0.30)
    y = bend * v**2 + 0.10 * noise(q, 1.8, 310 + k, 2) + rng.uniform(0.02, 0.12) * u
    keep = 0.55 + 0.35 * noise(q, 1.3, 320 + k, 3) - np.maximum(smooth(0.72, 1.0, np.abs(u) * 2 / L), smooth(0.72, 1.0, np.abs(v) * 2 / W)) * 0.8
    kit.use(PLATE, 0.7)
    kit.skin(np.stack([u, y + 0.06, v], -1)[::-1], keep[::-1], 0.02, np.stack([u + 7 * k, v + 3.25 + 1.3 * k], -1)[::-1], age=np.clip(1 - keep, 0.2, 1)[::-1])
    kit.use(STEEL, 0.8)
    for x in np.arange(-L / 2 + 0.5, L / 2 - 0.3, FRAME):
        if rng.uniform() < 0.6:
            w = np.linspace(-W * 0.42, W * rng.uniform(0.1, 0.5), 7)
            kit.bar(np.stack([np.full(7, x), bend * w**2 + 0.12 + 0.05 * w, w], -1), [(-0.04, -0.07), (0.04, -0.07), (0.04, -0.055), (0.0, -0.055), (0.0, 0.07), (-0.04, 0.07)], Y)


def girder(kit, k):
    rng = np.random.default_rng(400 + k)
    L = rng.uniform(2.5, 6.0)
    z = np.linspace(-L / 2, L / 2, 9)
    path = np.stack([0.25 * noise(np.stack([z, z * 0 + k], -1), 3, 401), 0.10 + 0.3 * rng.uniform(0, 1) * (z / L + 0.5) ** 2, z], -1)
    kit.use(STEEL, rng.uniform(0.4, 0.95))
    kit.bar(path, [(-0.08, -0.12), (0.08, -0.12), (0.08, -0.10), (0.012, -0.10), (0.012, 0.12), (-0.012, 0.12), (-0.012, -0.10), (-0.08, -0.10)], Y)


def banks(kit, runs, seed, yaw):
    """Sand heaped along lines on the ground: a start, an end, height and reach. The
    trade wind piles it up against the north side and draws it out behind the lee,
    so this has to know the yaw of the landmark in Landmarks.Sites."""
    c, s = np.cos(yaw), np.sin(yaw)
    wind = np.array((-0.287 * c - 0.958 * s, -0.287 * s + 0.958 * c))
    kit.use(SAND, 1.0)
    for line, high, reach in runs:
        line = np.asarray(line, "f8")
        d = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])
        t = np.linspace(0, d[-1], max(4, int(d[-1] / 0.30)))
        p = np.stack([np.interp(t, d, line[:, k]) for k in (0, 1)], -1)
        out = unit(np.gradient(p, axis=0))[:, ::-1] * (1, -1)
        q = np.stack([t, 0 * t + seed], -1)
        heap = np.clip(0.50 + 0.55 * noise(q, 3.6, seed, 3), 0.06, 1.2) * smooth(0, 1.4, t) * smooth(0, 1.4, d[-1] - t)
        r = np.linspace(0, 1, 9)
        lee = out @ wind
        heap = heap * (1 - 0.45 * lee)
        wide = reach * (0.35 + 0.65 * heap) * (1 + 1.3 * np.maximum(0, lee))
        P = p[:, None] + out[:, None] * (wide[:, None] * r[None])[..., None] - out[:, None] * 0.015
        y = high * heap[:, None] * (1 - r[None]) ** 1.8 * (1 + 0.14 * noise(P, 0.7, seed + 3)) - 0.035 * r[None] ** 2 + 0.012
        points, faces = np.stack([P[..., 0], y, P[..., 1]], -1), grid(len(t), 9)
        if lean(points.reshape(-1, 3), faces)[:, 1].mean() < 0:
            faces = faces[:, ::-1]
        kit.add(points, faces, P, age=np.broadcast_to((1 - r) ** 0.6, y.shape).reshape(-1, 1), light=0.85)


def calloway():
    kit = Kit("calloway", 7)
    foot, kit.kept = {}, {}
    for name, half in (("fore", FORE), ("aft", AFT)):
        with kit.at(half.origin, half.turn):
            for side in (-1, 1):
                kit.part(name + ("_land" if side < 0 else "_sea"), chunk=11)
                shell(kit, half, side)
                ribs(kit, half, side)
                # The line where the shell meets the sand.
                line = []
                for s in np.arange(half.first, half.last, 1 / LONG):
                    b, h, z = hull(np.full(60, s), np.linspace(0.1, 0.9, 60))
                    w = kit.world(np.stack([side * b, h, z], -1))
                    k = np.argmax(w[:, 1] > 0)
                    line.append((w[k, 0], w[k, 2], opening(z[k], 0.5, side) > 0.3 and torn(half, z[k]) > 2.6))
                foot[name, side] = line
            kit.part(name + "_decks", chunk=14)
            beams(kit, half)
            decks(kit, half)
            if half is FORE:
                kit.part("bow")
                bow(kit)
                kit.part("spars")
                spars(kit)
            else:
                kit.part("works")
                with kit.at((0.2, 2.3, (0.30 - 0.5) * LONG)):
                    engine(kit)
                stern(kit)
    kit.part("works")
    with kit.at((-0.6, 1.35, -5.2), turned(Y, 0.42) @ turned(Z, 0.15)):
        boiler(kit)
    with kit.at((13.5, 0.55, 8.5), turned(Y, 1.9) @ turned(X, 0.18)):
        boiler(kit)
    with kit.at((-14.5, 0, -8.0), turned(Y, 2.35)):
        funnel(kit)
    kit.part("drifts", 260, DRAPED, SOFT)
    runs = []
    for (name, side), line in foot.items():
        piece = []
        for x, z, stands in [*line, (0, 0, False)]:
            if stands:
                piece.append((x, z))
                continue
            if len(piece) > 3:
                # Deeper in the lee on the landward side.
                runs.append((piece if side > 0 else piece[::-1], 0.42 if side < 0 else 0.22, 2.0 if side < 0 else 1.1))
                runs.append((piece[::-1] if side > 0 else piece, 0.36, 1.7))
            piece = []
    a = np.linspace(0, 2 * np.pi, 20)[::-1]
    runs += [(np.stack([-0.6 + 2.0 * np.cos(a), -5.2 + 2.2 * np.sin(a)], -1), 0.40, 1.3), (np.stack([13.5 + 2.1 * np.cos(a), 8.5 + 2.2 * np.sin(a)], -1), 0.30, 1.2)]
    banks(kit, runs, 5, 0.16)
    for k in range(6):
        kit.part(f"scrap{k}", 220)
        scrap(kit, k)
    for k in range(4):
        kit.part(f"girder{k}", 180)
        girder(kit, k)
    rng = np.random.default_rng(44)
    clear = lambda x, z: abs(x) > 9 and not (6 < z < 22 and x > 0) and not (-24 < z < -11 and x < 0) and not (-9 < z < 0)
    count = 0
    while count < 34:
        x, z = rng.normal(0, 15), rng.uniform(-50, 50)
        if not clear(x, z):
            continue
        name = f"scrap{count % 6}" if count % 3 else f"girder{count // 3 % 4}"
        kit.place(name, x, z, rng.uniform(0, 6.28), rng.uniform(0.6, 1.1), rng.uniform(-0.16, 0.0), 1.0)
        count += 1
    kit.bake(samples=80)
    kit.write()


if __name__ == "__main__":
    calloway()
