"""The mine on the spur above the geysers: sheds to ride over and through, a headframe, a chute and a trestle.

Run python3 tools/landmarks/mine.py after a bake of the island: every post reaches down to the
ground of assets/island/height.bin. +X looks toward the hill, +Z south along the spur, and Y = 0
is the yard below the headframe. The terraces are dug in tools/island/places.py, where MINE,
ROOFS, BARN and LONG say the same as here. Roofs are decks on the very plane that wheels meet.
"""
from tunnel import *

FIXED_END = 3
AT, YAW = (-924, 1193), -0.25
RIDGE, WIDE, PITCH = 20.0, 5.25, 0.10
# Ridge of each of the three roofs in line: where it starts, where it ends and how high it is there.
ROOFS = [(-54, -32, 11.3, 9.8), (-27, -5, 8.8, 7.2), (0, 22, 6.0, 3.9)]
# First and last metre along, the height of the upper edge at both, how it falls, and how far it reaches across.
BARN, LONG = (-53, -33, 17.0, 17.0, 0.16, 38.0, 48.0), (-52, -34, 8.33, 6.53, 0.16, -4.5, 7.5)
# What throws one from roof to roof: planks that bend up over the last metres.
LIP, RUN, BROAD = 0.45, 5.0, 3.5
# How far the front edges hang that one lands on, and over what length.
SAG, HANG = 0.30, 1.3
GREY, TAR = np.array((0.47, 0.43, 0.385)), np.array((0.15, 0.125, 0.105))
ZINC, RUST, OCHRE = np.array((0.36, 0.365, 0.37)), np.array((0.215, 0.078, 0.046)), np.array((0.30, 0.15, 0.085))


class Ground:
    """The survey, in the frame of the mine."""

    def __init__(self):
        self.high = np.fromfile(ROOT / "assets/island/height.bin", "<u2").reshape(4096, 4096) / 128.0 - 64
        self.level = 0.0
        self.level = float(self(0, 0))

    def __call__(self, x, z):
        x, z = np.asarray(x, "f8"), np.asarray(z, "f8")
        c, s = np.cos(YAW), np.sin(YAW)
        u, v = ((AT[0] + c * x + s * z + 4096) / 2 + 0.5), ((AT[1] - s * x + c * z + 4096) / 2 + 0.5)
        i, j = np.floor(u).astype(int), np.floor(v).astype(int)
        f, g = u - i, v - j
        part = lambda t: (0.5 * (1 - t) ** 2, 0.75 - (t - 0.5) ** 2, 0.5 * t ** 2)
        return sum(a * b * self.high[j + m - 1, i + n - 1] for m, a in enumerate(part(g)) for n, b in enumerate(part(f))) - self.level


ground = Ground()


# Pieces ------------------------------------------------------------------

def timber(kit, a, b, size=0.2, wide=None, solid=False, up=None):
    """A squared log from point to point."""
    a, b = np.asarray(a, "f8"), np.asarray(b, "f8")
    h, w = size / 2, (wide or size) / 2
    t = unit(b - a)
    up = (X if abs(t[1]) > 0.9 else Y) if up is None else up
    kit.bar([a, b], [(-w, -h), (w, -h), (w, h), (-w, h)], up)
    if solid:
        kit.rod(a, b, min(h, w))


def board(kit, a, b, wide, thick, out):
    """A plank from point to point whose face looks out."""
    a, b = np.asarray(a, "f8"), np.asarray(b, "f8")
    long = np.linalg.norm(b - a)
    y = (b - a) / max(long, 1e-6)
    x = unit(np.cross(y, out))
    kit.stone((a + b) / 2, (wide, long, thick), np.stack([x, y, np.cross(x, y)]))


def boards(kit, a, b, low, high, out, lost=0.06, tint=GREY, wear=(0.7, 1.0), wide=0.22):
    """A wall of upright boards between two places in plan. Low and high are heights at a share of the way."""
    a, b = np.asarray(a, "f8"), np.asarray(b, "f8")
    long = np.linalg.norm(b - a)
    n = max(2, int(long / wide))
    for k in range(n):
        t = (k + 0.5) / n
        p = mix(a, b, t)
        y0, y1 = float(low(t)), float(high(t))
        if y1 - y0 < 0.12 or kit.rng.uniform() < lost:
            continue
        if kit.rng.uniform() < 0.10:
            y0 += min(0.6, 0.3 * (y1 - y0)) * kit.rng.uniform()
        shade = kit.rng.uniform(0.72, 1.12)
        kit.use(WOOD, kit.rng.uniform(*wear), tint * shade)
        tip = kit.rng.normal(0, 0.012)
        board(kit, (p[0], y0, p[1]), (p[0] + tip, y1 + kit.rng.uniform(-0.05, 0.03), p[1] + tip), long / n - 0.008, 0.028, out)


def tin(kit, top, x0, x1, z0, z1, seed, along=True, rust=0.5, lost=0.0):
    """Corrugated iron on a roof whose height is top(x, z). Its waves run down the slope, across Z or else across X."""
    rng = np.random.default_rng(seed)
    a0, a1, b0, b1 = (z0, z1, x0, x1) if along else (x0, x1, z0, z1)
    n, rows = int(round((a1 - a0) / 0.82)), max(1, int(round(abs(b1 - b0) / 2.3)))
    patch = rng.uniform(-1, 1, (n // 5 + 2, rows + 1))
    for i in range(n):
        for j in range(rows):
            if rng.uniform() < lost:
                continue
            a = np.linspace(a0 + (a1 - a0) * i / n, a0 + (a1 - a0) * (i + 1) / n + 0.04 * (i < n - 1), 3)
            b = np.linspace(b0 + (b1 - b0) * j / rows, b0 + (b1 - b0) * (j + 1) / rows + 0.08 * np.sign(b1 - b0) * (j < rows - 1), 5)
            A, B = np.meshgrid(a, b, indexing="ij")
            px, pz = (B, A) if along else (A, B)
            lift = 0.001 + 0.003 * ((rows - 1 - j) + (i % 2)) + 0.003 * rng.uniform() * (np.abs(B - b[0]) / abs(b[-1] - b[0])) ** 2
            p = np.stack([px, top(px, pz) + lift, pz], -1)
            old = rust + 0.35 * patch[i // 5, j] + rng.uniform(-0.2, 0.2)
            if rng.uniform() < 0.20:
                old -= 0.55
            kit.use(FLUTED, float(np.clip(0.45 + 0.5 * old, 0.25, 1)), mix(ZINC, RUST if rng.uniform() < 0.7 else OCHRE, np.clip(old, 0, 1)) * rng.uniform(0.8, 1.15))
            uv = np.stack([A + 3.1 * i, B], -1)
            faces = grid(3, 5)
            if lean(p.reshape(-1, 3), faces)[:, 1].sum() < 0:
                faces = faces[:, ::-1]
            kit.add(p, faces, uv)
            kit.use(FLUTED, 0.9, RUST * 0.7)
            kit.add(p - (0, 0.012, 0), faces[:, ::-1], uv)


def plate(kit, top, x0, x1, z0, z1, parts=(1, 3), thick=(0.45, 0.85)):
    """The solid of a roof, so that nothing drives up through it. It lies deep enough that the bellies of the heavy
    machines, which reach some 0.3 m below their wheels, never rest on it."""
    for xa, xb in zip(np.linspace(x0, x1, parts[0] + 1)[:-1], np.linspace(x0, x1, parts[0] + 1)[1:]):
        for za, zb in zip(np.linspace(z0, z1, parts[1] + 1)[:-1], np.linspace(z0, z1, parts[1] + 1)[1:]):
            c = lambda x, z: float(top(np.float64(x), np.float64(z)))
            xm, zm = (xa + xb) / 2, (za + zb) / 2
            u, v = unit((xb - xa, c(xb, zm) - c(xa, zm), 0)), unit((0, c(xm, zb) - c(xm, za), zb - za))
            n = unit(np.cross(v, u))
            v = np.cross(u, n)
            mid = (thick[0] + thick[1]) / 2
            kit.solid(np.array((xm, c(xm, zm), zm)) - n * mid, ((xb - xa) / 2 - 0.1, (thick[1] - thick[0]) / 2 - 0.09, (zb - za) / 2 - 0.1), 0.09)
            kit.solids[-1] = (*kit.solids[-1][:2], np.stack([u, n, v]) @ kit.axes, *kit.solids[-1][3:])


def deck(kit, name, top, x0, x1, z0, z1):
    """What wheels roll on, led along Z. Its line rises evenly and the relief holds all the rest."""
    z = np.linspace(z0, z1, int(round((z1 - z0) / 1.6)) + 1)
    x = (x0 + x1) / 2
    line = np.stack([0 * z + x, z, mix(top(x, z0), top(x, z1), (z - z0) / (z1 - z0)), 0 * z + (x1 - x0) / 2, 0 * z, 0 * z], 1)

    def relief(way, side, plan):
        return top(plan[..., 0], plan[..., 1]) - np.interp(plan[..., 1], z, line[:, 2])

    return Bore(kit, name, line, FIXED_END, FIXED_END, relief)


# The three sheds in line ----------------------------------------------------

def roof(k):
    last, flat = ROOFS[k][1], plain(k)

    def top(x, z):
        away = np.abs(x - RIDGE)
        s = np.clip((z - last + RUN) / RUN, 0, 1)
        return flat(x, z) + LIP * s * s * np.clip((BROAD + 0.4 - away) / 0.4, 0, 1)
    return top


def plain(k):
    """A roof without its planks. The front edge hangs, so that a short jump rolls up over it."""
    return lambda x, z: straight(k)(x, z) - (SAG * np.clip((ROOFS[k][0] + HANG - z) / HANG, 0, 1) ** 2 if k else 0)


def straight(k):
    """What the rafters carry."""
    first, last, a, b = ROOFS[k]
    return lambda x, z: np.interp(z, [first, last], [a, b]) - PITCH * np.abs(x - RIDGE)


def shed(kit, k):
    first, last, *_ = ROOFS[k]
    top, flat = roof(k), plain(k)
    left, right, front, back = RIDGE - WIDE, RIDGE + WIDE, RIDGE - WIDE + 0.45, RIDGE + 1.35
    deck(kit, f"roof {k + 1}", top, left + 0.02, right, first, last)
    kit.part(f"deck_tin{k}", 0, chunk=14)
    for x0, x1 in ((RIDGE, left), (RIDGE, right)):
        tin(kit, flat, x0, x1, first, last, 20 + 3 * k + (x1 > x0), rust=(0.62, 0.45, 0.72)[k])
    kit.part(f"ridge{k}", 0)
    z = np.linspace(first, last, 45)
    kit.use(FLUTED, 0.8, RUST)
    kit.bar(np.stack([0 * z + RIDGE, flat(RIDGE, z) + 0.030, z], 1), [(-0.17, -0.030), (0, 0.012), (0.17, -0.030), (0.16, -0.036), (0, 0.004), (-0.16, -0.036)], Y, caps=False)
    # The planks at the end, on wedges, worn by what has gone over them.
    kit.part(f"deck_lip{k}", 260)
    n = 24
    for i in range(n):
        x = RIDGE + BROAD * (2 * (i + 0.5) / n - 1)
        short = kit.rng.uniform(0.0, 0.25)
        z = np.linspace(last - RUN + 0.9 + short, last + kit.rng.uniform(-0.05, 0.10), 7)
        y = top(0 * z + x, np.minimum(z, last)) - 0.004
        kit.use(WOOD, kit.rng.uniform(0.65, 1), GREY * kit.rng.uniform(0.75, 1.15))
        kit.bar(np.stack([0 * z + x, y, z], 1), [(-0.139, -0.045), (0.139, -0.045), (0.139, 0), (-0.139, 0)], Y)
    kit.use(WOOD, 0.8, GREY * 0.7)
    for side in (-1, 1):
        z = np.linspace(last - RUN + 1.5, last, 6)
        x = RIDGE + side * BROAD
        y0, y1 = flat(0 * z + x, z), top(0 * z + RIDGE + side * BROAD, z) - 0.03
        for i in range(5):
            quad = np.array([(x, y0[i], z[i]), (x, y0[i + 1], z[i + 1]), (x, y1[i + 1], z[i + 1]), (x, y1[i], z[i])])
            kit.add(quad, [(0, 1, 2), (0, 2, 3), (0, 2, 1), (0, 3, 2)], quad[:, [1, 2]])
    # What carries it.
    kit.part(f"frame{k}", 0, chunk=14)
    under, hung = (lambda x, z, high=high: float(high(np.float64(x), np.float64(z))) for high in (straight(k), flat))
    start = first + (HANG if k else 0.03)
    bays = np.linspace(start + 0.2, last - 0.25, 7)
    for i, z in enumerate(bays):
        kit.use(WOOD, 0.75, GREY * 0.72)
        for x, y_ in ((left, RIDGE), (RIDGE, right)):
            timber(kit, (x, under(x, z) - 0.17, z), (y_, under(y_, z) - 0.17, z), 0.20, 0.10)
        kit.use(WOOD, 0.85, GREY * kit.rng.uniform(0.75, 1.0))
        timber(kit, (back, float(ground(back, z)) - 0.5, z), (back, under(back, z) - 0.28, z), 0.20)
        # Only every other rafter has a post in front, so that the widest machine gets in between. Knees reach to the beam.
        if i % 2:
            continue
        foot = float(ground(front, z)) - 0.5
        timber(kit, (front, foot, z), (front, under(front, z) - 0.45, z), 0.24)
        kit.rod((front, foot + 0.3, z), (front, under(front, z) - 0.6, z), 0.12)
        y = under(front, z) - 0.55
        for s in (-1, 1):
            if 0 <= i + s < len(bays):
                timber(kit, (front, y - 0.75, z), (front, y + 0.05, z + 0.75 * s), 0.12, 0.09)
        timber(kit, (front, y - 0.55, z), (front + 1.1, under(front + 1.1, z) - 0.27, z), 0.14, 0.10)
    for x, size in ((front, 0.30), (back, 0.24)):
        kit.use(WOOD, 0.8, GREY * 0.78)
        timber(kit, (x, under(x, start) - 0.40, start), (x, under(x, last) - 0.40, last), size, 0.2)
    kit.use(WOOD, 0.7, GREY * 0.66)
    for x in np.linspace(left + 0.15, right - 0.15, 9):
        timber(kit, (x, under(x, start) - 0.045, start), (x, under(x, last) - 0.045, last - 0.03), 0.075, 0.09)
    # Not where the ground reaches the roof, nor where one lands short: a wheel would meet the edge.
    begin = first + (HANG + 0.4 if k else 2.2)
    plate(kit, flat, left + 0.1, RIDGE, begin, last - 0.1)
    plate(kit, flat, RIDGE, right - 1.4, begin, last - 0.1)
    # The wall that holds back the hill, and the gables above it.
    kit.part(f"walls{k}", 0, chunk=14)
    low = lambda t: float(ground(back, mix(first, last, t))) - 0.3
    boards(kit, (back - 0.12, first + 0.1), (back - 0.12, last - 0.1), low, lambda t: under(back, mix(first, last, t)) - 0.12, (-1, 0, 0), 0.03, GREY * 0.8, wide=0.27)
    long = (last - first) / 2
    for a, b in ((first + 0.1, (first + last) / 2), ((first + last) / 2, last - 0.1)):
        m = (a + b) / 2
        y0, y1 = float(ground(back, m)) - 0.6, under(back, m) - 0.5
        kit.solid((back + 0.25, (y0 + y1) / 2, m), (0.20, (y1 - y0) / 2 - 0.1, (b - a) / 2 - 0.15), 0.15)
    for z, out in ((first + 0.06, -1), (last - 0.06, 1)):
        x1 = right - 0.1
        boards(kit, (back, z), (x1, z), lambda t: float(ground(mix(back, x1, t), z + 0.6 * out)) - 0.5, lambda t: hung(mix(back, x1, t), z) - 0.03, (0, 0, out), 0.04, GREY * 0.85)
        boards(kit, (left + 0.05, z), (back, z), lambda t: hung(left, z) - 0.55 - 0.05 * np.sin(9 * t), lambda t: hung(mix(left, back, t), z) - 0.03, (0, 0, out), 0.06, GREY * 0.9)
        kit.use(WOOD, 0.85, GREY * 0.8)
        timber(kit, (front, hung(left, z) - 0.58, z - 0.1 * out), (back, hung(left, z) - 0.58, z - 0.1 * out), 0.2, 0.12)
    if k == 0:
        # The first has the hill behind it on this side as well.
        z = first + 2.6
        boards(kit, (front, z), (back, z), lambda t: float(ground(mix(front, back, t), z)) - 0.5, lambda t: under(mix(front, back, t), z) - 0.15, (0, 0, 1), 0.03, GREY * 0.8, wide=0.27)
    fronts = {1: [(0, 2), (5, 6)], 2: [(2, 3), (3, 4)]}.get(k, [])
    for i, j in fronts:
        a, b = bays[i] + 0.12, bays[j] - 0.12
        tall = lambda t: under(front, mix(a, b, t)) - (0.5 if (i + k) % 2 else 2.3)
        boards(kit, (front - 0.13, a), (front - 0.13, b), lambda t: float(ground(front, mix(a, b, t))) - 0.2, tall, (-1, 0, 0), 0.10)
        kit.use(WOOD, 0.8, GREY * 0.8)
        for t in (0.6, 1.5):
            timber(kit, (front + 0.02, float(ground(front, a)) + t, a - 0.1), (front + 0.02, float(ground(front, b)) + t, b + 0.1), 0.11, 0.06)
        m = (a + b) / 2
        y = float(ground(front, m))
        kit.solid((front - 0.1, y + 0.8, m), (0.02, 0.7, (b - a) / 2 - 0.1), 0.08)


# The barn above and the long shed below -------------------------------------

def leaning(spec):
    first, last, a, b, fall, left, right = spec
    return lambda x, z: np.interp(z, [first, last], [a, b]) - fall * (right - x)


def lean_to(kit, name, spec, front, back, seed, low=None):
    """A shed with one slope, whose upper edge lies on the ground behind it."""
    first, last, a, b, fall, left, right = spec
    top = leaning(spec)
    under = lambda x, z: float(top(np.float64(x), np.float64(z)))
    deck(kit, name, top, left + 0.02, right, first, last)
    kit.part(f"deck_{name}", 0, chunk=14)
    tin(kit, top, right, left, first, last, seed, rust=0.55)
    plate(kit, top, left + 0.1, right - 1.6, first + 0.1, last - 0.1, (1, 2))
    kit.part(name, 0, chunk=14)
    bays = np.linspace(first + 0.25, last - 0.25, 7)
    for i, z in enumerate(bays):
        kit.use(WOOD, 0.75, GREY * 0.72)
        timber(kit, (left, under(left, z) - 0.17, z), (right, under(right, z) - 0.17, z), 0.20, 0.10)
        for x in (front, back):
            foot = float(ground(x, z)) - 0.5
            kit.use(WOOD, 0.85, GREY * kit.rng.uniform(0.75, 1.0))
            timber(kit, (x, foot, z), (x, under(x, z) - 0.40, z), 0.22)
            if x == front:
                kit.rod((x, foot + 0.3, z), (x, under(x, z) - 0.6, z), 0.11)
        y = under(front, z) - 0.5
        for s in (-1, 1):
            if 0 <= i + s < len(bays):
                timber(kit, (front, y - 0.75, z), (front, y + 0.05, z + 0.75 * s), 0.12, 0.09)
    for x in (front, back):
        kit.use(WOOD, 0.8, GREY * 0.78)
        timber(kit, (x, under(x, first) - 0.38, first), (x, under(x, last) - 0.38, last), 0.24, 0.2)
    kit.use(WOOD, 0.7, GREY * 0.66)
    for x in np.linspace(left + 0.15, right - 0.15, 9):
        timber(kit, (x, under(x, first) - 0.045, first + 0.03), (x, under(x, last) - 0.045, last - 0.03), 0.075, 0.09)
    boards(kit, (back - 0.12, first + 0.1), (back - 0.12, last - 0.1), lambda t: float(ground(back, mix(first, last, t))) - 0.3, lambda t: under(back, mix(first, last, t)) - 0.12, (-1, 0, 0), 0.03, GREY * 0.8, wide=0.27)
    for m in (mix(first, last, 0.25), mix(first, last, 0.75)):
        y0, y1 = float(ground(back, m)) - 0.6, under(back, m) - 0.5
        kit.solid((back + 0.25, (y0 + y1) / 2, m), (0.20, (y1 - y0) / 2 - 0.1, (last - first) / 4 - 0.15), 0.15)
    for z, out in ((first + 0.06, -1), (last - 0.06, 1)):
        x1 = right - 0.2
        boards(kit, (back, z), (x1, z), lambda t: float(ground(mix(back, x1, t), z + 0.6 * out)) - 0.5, lambda t: under(mix(back, x1, t), z) - 0.03, (0, 0, out), 0.04, GREY * 0.85)
    return top, bays


def barn(kit):
    *_, left, right = BARN
    top, bays = lean_to(kit, "barn", BARN, left + 0.4, 42.8, 41)
    # Two of its bays are boarded up, and a door hangs open.
    for i in (0, 4):
        a, b = bays[i] + 0.12, bays[i + 1] - 0.12
        boards(kit, (left + 0.28, a), (left + 0.28, b), lambda t: float(ground(left + 0.3, mix(a, b, t))) - 0.2, lambda t: float(top(left + 0.3, mix(a, b, t))) - 0.5, (-1, 0, 0), 0.10)
        m = (a + b) / 2
        kit.solid((left + 0.32, float(ground(left, m)) + 1.4, m), (0.02, 1.3, (b - a) / 2 - 0.1), 0.08)


def long_shed(kit):
    first, last, a, b, fall, left, right = LONG
    top, bays = lean_to(kit, "long", LONG, left + 1.6, 1.9, 42)
    # The side to the valley is half buried in the tip. Boards hold it back.
    x = left + 1.48
    boards(kit, (x, first + 0.1), (x, last - 0.1), lambda t: float(ground(x + 0.4, mix(first, last, t))) - 0.5, lambda t: float(top(x, mix(first, last, t))) - (0.45 if int(t * 6) % 3 != 1 else 1.6), (-1, 0, 0), 0.05, GREY * 0.9, wide=0.26)
    for m in (mix(first, last, 0.25), mix(first, last, 0.75)):
        y = float(ground(x + 0.9, m))
        kit.solid((x - 0.1, y + 0.8, m), (0.05, 1.2, (last - first) / 4 - 0.15), 0.10)


# Headframe, winding house and office ------------------------------------------

MAST = (0.0, 10.0)


def headframe(kit):
    """Four splayed legs with the wheels on top, two stays that lean toward the winder, and a skip that never came down again."""
    x0, z0 = MAST
    high, foot, head = 15.4, (3.5, 3.2), (1.35, 1.25)
    kit.part("headframe", 0)
    at = lambda sx, sz, y: np.array((x0 + sx * mix(foot[0], head[0], y / high), y, z0 + sz * mix(foot[1], head[1], y / high)))
    for sx in (-1, 1):
        for sz in (-1, 1):
            kit.use(WOOD, 0.85, GREY * kit.rng.uniform(0.8, 1.0))
            a, b = at(sx, sz, -1.2), at(sx, sz, high)
            timber(kit, a, b, 0.34, up=Z)
            kit.rod(a, b, 0.17)
            kit.use(CEMENT, 0.85, (0.42, 0.41, 0.40))
            kit.box(at(sx, sz, 0.05), (0.85, 0.55, 0.85), bevel=0.05)
    levels = (4.6, 8.4, 11.9, high)
    for i, y in enumerate(levels):
        kit.use(WOOD, 0.85, GREY * 0.85)
        for s in (-1, 1):
            timber(kit, at(-1, s, y) - (0.35, 0, 0), at(1, s, y) + (0.35, 0, 0), 0.26, 0.2)
            timber(kit, at(s, -1, y) - (0, 0, 0.35), at(s, 1, y) + (0, 0, 0.35), 0.26, 0.2)
        if i < 3:
            for s in (-1, 1):
                for e in (-1, 1):
                    kit.use(WOOD, 0.9, GREY * kit.rng.uniform(0.75, 1.05))
                    off = 0.10 * e
                    timber(kit, at(-e, s, y) + (0, 0, off), at(e, s, levels[i + 1]) + (0, 0, off), 0.17, 0.10)
                    timber(kit, at(s, -e, y) + (off, 0, 0), at(s, e, levels[i + 1]) + (off, 0, 0), 0.17, 0.10, up=X)
    for s in (-1, 1):
        # Knees over the ways through, high enough for a cage.
        for e in (-1, 1):
            timber(kit, at(s, e, 3.3), at(s, e * 0.45, 4.5), 0.18, 0.12, up=X)
            timber(kit, at(e, s, 3.3), at(e * 0.5, s, 4.5), 0.18, 0.12)
    # Stays over the street.
    for s in (-1, 1):
        kit.use(WOOD, 0.85, GREY * 0.9)
        a, b = at(1, s, high - 0.6), np.array((13.1, float(ground(13.1, z0 + 2.9 * s)) - 0.7, z0 + 2.9 * s))
        timber(kit, a, b, 0.32, up=Z)
        kit.rod(a, b, 0.16)
        kit.use(CEMENT, 0.85, (0.42, 0.41, 0.40))
        kit.box(b + (0, 0.75, 0), (0.9, 0.5, 0.9), bevel=0.05)
    for t in (0.30, 0.55):
        a, b = (mix(at(1, s, high - 0.6), np.array((13.1, 0.8, z0 + 2.9 * s)), t) for s in (-1, 1))
        kit.use(WOOD, 0.85, GREY * 0.8)
        timber(kit, a, b, 0.22, 0.16)
    # The landing with its rail.
    kit.use(WOOD, 0.9, GREY * 0.9)
    for k in range(13):
        kit.box((x0 - 2.1 + 0.35 * k, high + 0.16, z0), (0.32, 0.06, 4.3 + kit.rng.uniform(-0.2, 0.2)), bevel=0.008)
    for s in (-1, 1):
        for x in (-2.1, 0, 2.1):
            timber(kit, (x0 + x, high, z0 + 2.05 * s), (x0 + x, high + 1.25, z0 + 2.05 * s), 0.09)
        timber(kit, (x0 - 2.2, high + 1.2, z0 + 2.05 * s), (x0 + 2.2, high + 1.2, z0 + 2.05 * s), 0.08)
    kit.solid((x0, high, z0), (1.8, 0.1, 1.6), 0.2)
    # Two wheels side by side, their bearings and the ropes to the drum.
    hub = high + 1.95
    a = np.linspace(0, 2 * np.pi, 41)
    for s in (-0.55, 0.55):
        kit.use(WOOD, 0.8, GREY * 0.8)
        for e in (-1, 1):
            timber(kit, (x0 + e * 1.0, high + 0.2, z0 + s * 1.9), (x0, hub, z0 + s * 1.9), 0.2, 0.16, up=Z)
        kit.use(STEEL, 0.6)
        for r, w in ((1.62, 0.055), (1.52, 0.03)):
            kit.tube(np.stack([x0 + r * np.cos(a), hub + r * np.sin(a), 0 * a + z0 + s], 1), w, 6, caps=False)
        for k in range(6):
            t = k * np.pi / 3 + 0.3 * s
            kit.tube([(x0 - 1.5 * np.cos(t), hub - 1.5 * np.sin(t), z0 + s), (x0 + 1.5 * np.cos(t), hub + 1.5 * np.sin(t), z0 + s)] if k < 3 else [(x0, hub, z0 + s - 0.12), (x0, hub, z0 + s + 0.12)], 0.035 if k < 3 else 0.17, 6)
        # From the top of the wheel to the winder, and down into the frame.
        b = np.array((WINDER[0] - 3.9, WINDER[1] + 3.9, WINDER[2] + s))
        t = np.linspace(0, 1, 12)[:, None]
        p = np.array((x0 + 0.3, hub + 1.6, z0 + s))
        kit.tube(p + (b - p) * t - Y * 1.1 * 4 * t * (1 - t), 0.022, 5, caps=False)
        kit.tube([(x0 - 1.6, hub, z0 + s), (x0 - 1.6 + 1.2 * (s > 0), 7.4 if s > 0 else 9.6, z0 + s * (1 if s < 0 else 0))], 0.022, 5, caps=False)
    kit.solid((x0, hub, z0), (0.9, 0.9, 0.4), 0.4)
    kit.tube([(x0, hub, z0 - 1.15), (x0, hub, z0 + 1.15)], 0.06, 8)
    # The skip hangs where it stopped.
    with kit.at((x0 - 0.4, 6.35, z0), turned(Y, 0.15) @ turned(X, 0.06)):
        kit.use(PAINT, 0.95, RUST)
        for s in (-1, 1):
            kit.box((0, 0, 0.58 * s), (1.0, 1.5, 0.04), bevel=0.01)
            kit.box((0.50 * s, 0, 0), (0.04, 1.5, 1.16), bevel=0.01)
        kit.box((0, -0.74, 0), (1.0, 0.04, 1.16), bevel=0.01)
        kit.use(STEEL, 0.8)
        kit.tube([(0, 0.75, -0.58), (0, 1.15, 0), (0, 0.75, 0.58)], 0.035, 6)
    # A ladder up one leg, and boards over the shaft.
    kit.use(WOOD, 0.9, GREY)
    for y in np.arange(0.5, high, 0.42):
        p = at(1, 1, y) + (0.0, 0, 0.24)
        kit.box(p, (0.5, 0.045, 0.045), bevel=0)
    for k in range(9):
        kit.use(WOOD, kit.rng.uniform(0.7, 1), GREY * kit.rng.uniform(0.65, 0.95))
        kit.box((x0 - 1.6 + 0.4 * k, 0.005, z0), (0.37, 0.05, 3.3 + kit.rng.uniform(-0.3, 0.3)), turned(Y, kit.rng.normal(0, 0.02)), bevel=0.008)


WINDER = (40.0, 6.6, 18.0)


def house(kit, name, at, size, high, rise, doors, windows, yaw=0.0, seed=1):
    """A shut building of boards under a tin gable: long along X of its own frame. Doors and windows are (side, place, width, low, high)."""
    long, deep = size
    kit.part(name, 0, chunk=14)
    with kit.at(at, turned(Y, yaw)):
        here = lambda x, z: float(ground(*(kit.world((x, 0, z))[[0, 2]]))) - at[1]
        gable = lambda x, z: high + rise * (1 - np.abs(z) / (deep / 2 + 0.35)) + 0.05
        sides = ((( -long / 2, deep / 2), (long / 2, deep / 2), (0, 0, 1)), ((-long / 2, -deep / 2), (long / 2, -deep / 2), (0, 0, -1)), ((long / 2, -deep / 2), (long / 2, deep / 2), (1, 0, 0)), ((-long / 2, -deep / 2), (-long / 2, deep / 2), (-1, 0, 0)))
        for k, (a, b, out) in enumerate(sides):
            a, b = np.array(a), np.array(b)
            wide = np.linalg.norm(b - a)
            head = (lambda t, a=a, b=b: float(gable(0, mix(a, b, t)[1])) - 0.08) if k > 1 else (lambda t: high)
            holes = sorted([(p / wide, (p + w) / wide, lo, hi) for s, p, w, lo, hi in (*doors, *windows) if s == k])
            edges = [0.0, *(v for h in holes for v in h[:2]), 1.0]
            for i, (s, e) in enumerate(zip(edges[:-1], edges[1:])):
                if e - s < 0.01:
                    continue
                p, q = mix(a, b, s), mix(a, b, e)
                if i % 2 == 0:
                    boards(kit, p, q, lambda t: min(here(*mix(p, q, t)) - 0.3, 0.0), lambda t: head(mix(s, e, t)), out, 0.04)
                else:
                    lo, hi = holes[i // 2][2:]
                    boards(kit, p, q, lambda t: hi, lambda t: head(mix(s, e, t)), out, 0.0)
                    if lo > 0.05:
                        boards(kit, p, q, lambda t: min(here(*mix(p, q, t)) - 0.3, 0.0), lambda t: lo, out, 0.0)
                    kit.use(WOOD, 0.6, GREY * 0.7)
                    o = np.array(out) * 0.05
                    for c in (p, q):
                        timber(kit, np.array((c[0], lo, c[1])) + o, np.array((c[0], hi, c[1])) + o, 0.10, 0.08)
                    for y in ((lo, hi) if lo > 0.05 else (hi,)):
                        timber(kit, np.array((p[0], y, p[1])) + o, np.array((q[0], y, q[1])) + o, 0.10, 0.08)
            kit.use(PAINT, 1.0, (0.030, 0.027, 0.024))
            o = -np.array(out) * 0.9
            quad = np.array([(a[0], 0, a[1]), (b[0], 0, b[1]), (b[0], high, b[1]), (a[0], high, a[1])]) + o
            kit.add(quad, [(0, 1, 2), (0, 2, 3), (0, 2, 1), (0, 3, 2)], [(0, 0), (wide, 0), (wide, high), (0, high)])
        for s in (-1, 1):
            tin(kit, gable, -long / 2 - 0.3, long / 2 + 0.3, 0.0, s * (deep / 2 + 0.35), seed + s, along=False, rust=0.6)
            kit.use(WOOD, 0.8, GREY * 0.75)
            for e in (-1, 1):
                timber(kit, (e * (long / 2 + 0.28), float(gable(0, 0)) - 0.08, 0), (e * (long / 2 + 0.28), float(gable(0, deep / 2 + 0.35)) - 0.08, s * (deep / 2 + 0.35)), 0.16, 0.05)
        kit.use(FLUTED, 0.8, RUST)
        kit.bar([(-long / 2 - 0.3, float(gable(0, 0)) + 0.035, 0), (long / 2 + 0.3, float(gable(0, 0)) + 0.035, 0)], [(-0.17, -0.05), (0, 0.012), (0.17, -0.05), (0.16, -0.06), (0, 0.004), (-0.16, -0.06)], Y, caps=False)
        kit.solid((0, high / 2 - 0.3, 0), (long / 2 - 0.1, high / 2 + 0.2, deep / 2 - 0.1), 0.1)
        slope = np.arctan2(rise, deep / 2 + 0.35)
        for s in (-1, 1):
            with kit.at((0, high + rise / 2 - 0.10, s * deep / 4), turned(X, s * slope)):
                kit.solid((0, 0, 0), (long / 2 + 0.1, 0.05, np.hypot(deep / 2, rise) / 2), 0.08)


def winder(kit):
    house(kit, "winder", WINDER, (7.4, 9.6), 3.7, 1.9, [(0, 2.6, 2.2, 0, 2.7)], [(3, 3.6, 2.4, 2.5, 3.6), (1, 1.2, 1.1, 1.1, 2.3), (1, 4.6, 1.1, 1.1, 2.3), (2, 2.0, 1.1, 1.1, 2.3), (2, 6.2, 1.1, 1.1, 2.3)], seed=51)
    kit.part("winder")
    with kit.at(WINDER):
        # Smoke went out here when it still ran.
        kit.use(PAINT, 0.9, RUST)
        kit.tube([(2.2, 3.0, -2.4), (2.2, 7.4, -2.4), (2.26, 8.3, -2.38)], 0.24, 14)


def office(kit):
    house(kit, "office", (36.0, 11.4, -92.0), (5.2, 6.4), 2.7, 1.3, [(3, 2.6, 1.0, 0, 2.1)], [(3, 0.8, 1.0, 1.0, 2.0), (3, 4.6, 1.0, 1.0, 2.0), (0, 1.6, 1.0, 1.0, 2.0), (1, 2.6, 1.0, 1.0, 2.0)], seed=61)
    # A porch toward the run-up.
    kit.part("office")
    with kit.at((36.0, 11.4, -92.0)):
        top = lambda x, z: 2.55 + 0.22 * (x + 2.6)
        tin(kit, top, -2.65, -4.6, -3.2, 3.2, 64, rust=0.7)
        kit.use(WOOD, 0.85, GREY * 0.85)
        for z in (-3.0, 0.0, 3.0):
            low = float(ground(36 - 4.45, -92 + z)) - 11.4
            timber(kit, (-4.45, low - 0.4, z), (-4.45, 2.10, z), 0.14)
            kit.rod((-4.45, low, z), (-4.45, 2.0, z), 0.07)
        timber(kit, (-4.45, 2.10, -3.2), (-4.45, 2.10, 3.2), 0.14)


# The chute and the trestle ------------------------------------------------------

CHUTE_Z, CHUTE_HALF = 10.0, 1.95


def chute_rise(x):
    """Level below the headframe, then as steep as the tip, a little flatter at its end."""
    down = np.array([(-3.2, 0.03), (-5.5, -0.06), (-8, -0.75), (-10.5, -1.95), (-13, -3.40), (-38, -17.9), (-41, -19.45), (-44, -20.9)])
    return np.interp(-np.asarray(x, "f8"), -down[:, 0], down[:, 1])


def chute(kit):
    x = np.arange(-3.2, -44.1, -1.7)
    x[-1] = -44.0
    y = chute_rise(x)
    y[1:-1] = 0.25 * y[:-2] + 0.5 * y[1:-1] + 0.25 * y[2:]
    Bore(kit, "chute", np.stack([x, 0 * x + CHUTE_Z, y, 0 * x + CHUTE_HALF, 0 * x, 0 * x], 1), FIXED_END, FIXED_END)
    fall = lambda a: float(np.interp(-a, -x, y))
    kit.part("deck_chute", 0, chunk=14)
    # Boards along it, polished by the ore.
    n = 13
    for i in range(n):
        z = CHUTE_Z - CHUTE_HALF + (i + 0.5) * 2 * CHUTE_HALF / n
        cuts = [0, *sorted(kit.rng.choice(np.arange(2, len(x) - 2), 4, replace=False)), len(x) - 1]
        for a, b in zip(cuts[:-1], cuts[1:]):
            kit.use(WOOD, kit.rng.uniform(0.35, 0.8), GREY * kit.rng.uniform(0.62, 0.95))
            p = np.stack([x[a:b + 1], y[a:b + 1] - 0.004, 0 * x[a:b + 1] + z], 1)
            kit.bar(p, [(-CHUTE_HALF / n + 0.006, -0.05), (CHUTE_HALF / n - 0.006, -0.05), (CHUTE_HALF / n - 0.006, 0), (-CHUTE_HALF / n + 0.006, 0)], Y)
    # Beams below it, and sides of planks.
    kit.part("chute", 0, chunk=14)
    for s in (-1, 1):
        kit.use(WOOD, 0.8, GREY * 0.7)
        kit.bar(np.stack([x, y - 0.24, 0 * x + CHUTE_Z + s * (CHUTE_HALF - 0.1)], 1), [(-0.09, -0.17), (0.09, -0.17), (0.09, 0.17), (-0.09, 0.17)], Y)
        for h in (0.16, 0.42, 0.68):
            for a, b in ((2, 9), (9, 16), (16, len(x) - 1)):
                if kit.rng.uniform() < 0.92:
                    kit.use(WOOD, kit.rng.uniform(0.7, 1), GREY * kit.rng.uniform(0.75, 1.05))
                    p = np.stack([x[a:b + 1], y[a:b + 1] + h, 0 * x[a:b + 1] + CHUTE_Z + s * (CHUTE_HALF + 0.06)], 1)
                    kit.bar(p, [(-0.022, -0.12), (0.022, -0.12), (0.022, 0.12), (-0.022, 0.12)], Y)
        for a, b in ((-6.0, -13.0), (-13.0, -25.5), (-25.5, -38.0), (-38.0, -43.8)):
            p, q = np.array((a, fall(a) + 0.42, CHUTE_Z + s * (CHUTE_HALF + 0.12))), np.array((b, fall(b) + 0.42, CHUTE_Z + s * (CHUTE_HALF + 0.12)))
            d = unit(q - p)
            with kit.at((p + q) / 2, np.stack([np.cross(Y, d) / np.linalg.norm(np.cross(Y, d)), unit(np.cross(d, unit(np.cross(Y, d)))), d])):
                kit.solid((0, 0, 0), (0.02, 0.38, np.linalg.norm(q - p) / 2), 0.05)
    # Bents under it.
    for a in np.arange(-9.5, -44, -4.3):
        top = fall(a) - 0.42
        kit.use(WOOD, 0.85, GREY * 0.8)
        timber(kit, (a, top, CHUTE_Z - 2.5), (a, top, CHUTE_Z + 2.5), 0.24, 0.2)
        feet = []
        for s in (-1, 1):
            z = CHUTE_Z + s * 2.0
            low = float(ground(a, z + s * 0.3)) - 0.5
            lean_ = 0.13 * (top - low)
            feet.append((a, low, z + s * lean_))
            kit.use(WOOD, 0.85, GREY * kit.rng.uniform(0.75, 1))
            timber(kit, feet[-1], (a, top, z), 0.22)
            kit.rod(feet[-1], (a, top, z), 0.11)
        if top - feet[0][1] > 1.6:
            timber(kit, np.array(feet[0]) + (0.14, 0.6, 0), (a + 0.14, top - 0.1, CHUTE_Z + 1.9), 0.14, 0.07)
    # The gallery: a frame every couple of metres, tin over it and boards down its sides.
    first, last, half, tall = -7.0, -31.0, CHUTE_HALF + 0.35, 3.25
    kit.part("gallery", 0, chunk=14)
    frames = np.linspace(first, last, 11)
    for a in frames:
        kit.use(WOOD, 0.8, GREY * 0.78)
        for s in (-1, 1):
            timber(kit, (a, fall(a) - 0.35, CHUTE_Z + s * half), (a, fall(a) + tall, CHUTE_Z + s * half), 0.16)
            timber(kit, (a, fall(a) + tall, CHUTE_Z + s * (half + 0.25)), (a, fall(a) + tall + 0.95, CHUTE_Z), 0.14, 0.08)
        timber(kit, (a, fall(a) + tall, CHUTE_Z - half), (a, fall(a) + tall, CHUTE_Z + half), 0.14)
    arch = lambda px, pz: np.interp(-px, -x, y) + tall + 0.12 + 0.95 * (1 - np.abs(pz - CHUTE_Z) / half)
    for s in (-1, 1):
        tin(kit, arch, last - 0.5, first + 0.5, CHUTE_Z, CHUTE_Z + s * (half + 0.35), 71 + s, along=False, rust=0.8, lost=0.14)
        for a, b in zip(frames[:-1], frames[1:]):
            lost = kit.rng.uniform()
            # Light comes in where boards are gone.
            steps = [(0.95, 3.2)] if lost < 0.45 else [(2.1, 3.2)] if lost < 0.85 else []
            for lo, hi in steps:
                boards(kit, (a, CHUTE_Z + s * (half + 0.10)), (b, CHUTE_Z + s * (half + 0.10)), lambda t: fall(mix(a, b, t)) + lo, lambda t: fall(mix(a, b, t)) + hi, (0, 0, s), 0.08)
    for a, b in ((first, -13.0), (-13.0, -22.0), (-22.0, last)):
        p, q = np.array((a, fall(a) + tall + 0.42, CHUTE_Z)), np.array((b, fall(b) + tall + 0.42, CHUTE_Z))
        d = unit(q - p)
        across = unit(np.cross(Y, d))
        with kit.at((p + q) / 2, np.stack([across, np.cross(d, across), d])):
            kit.solid((0, 0.08, 0), (half - 0.1, 0.10, np.linalg.norm(q - p) / 2 - 0.05), 0.10)


# Out over the steep flank and back to the road below: across, along and how high.
TRESTLE = [(-2, 24, 0.0), (-4, 33, -1.0), (-7, 45, -3.2), (-9.2, 57, -5.9), (-9.4, 69, -8.8), (-7.2, 80, -11.8), (-2.4, 90.5, -15.2), (4, 99.5, -18.9)]


def trestle(kit):
    """A tramway on bents, not four metres wide."""
    line = np.array(TRESTLE, "f8")
    line[-1, 2] = float(ground(*line[-1, :2])) + 0.01
    line = curve(line, 1.5)
    half = 1.9
    bore = Bore(kit, "trestle", np.column_stack([line, np.full(len(line), half), 0 * line[:, :2]]), FIXED_END, FIXED_END)
    x, y, z = line[:, 0], line[:, 2], line[:, 1]
    path = np.stack([x, y, z], 1)
    out = np.stack([-bore.plane[:, 1], 0 * x, bore.plane[:, 0]], 1)
    whole = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    at = lambda s: np.array([np.interp(s, whole, path[:, k]) for k in range(3)])
    side = lambda s: unit([np.interp(s, whole, out[:, k]) for k in range(3)])
    kit.part("deck_trestle", 0, chunk=14)
    s = 0.1
    while s < whole[-1] - 0.2:
        w = kit.rng.uniform(0.2, 0.27)
        p, e = at(s + w / 2), side(s + w / 2)
        d = unit(at(s + w) - at(s))
        kit.use(WOOD, kit.rng.uniform(0.7, 1), GREY * kit.rng.uniform(0.7, 1.1))
        if kit.rng.uniform() > 0.03:
            a, b = half + kit.rng.uniform(-0.03, 0.14, 2)
            kit.stone(p + e * (a - b) / 2 - (0, 0.034, 0), (a + b, 0.06, w - 0.016), np.stack([e, np.cross(d, e), d]))
        s += w
    kit.part("trestle", 0, chunk=14)
    kit.use(WOOD, 0.8, GREY * 0.7)
    for e in (-1.4, 1.4):
        kit.bar(path + out * e - (0, 0.24, 0), [(-0.09, -0.17), (0.09, -0.17), (0.09, 0.17), (-0.09, 0.17)], Y)
    kit.use(STEEL, 0.75)
    rail = [(-0.03, 0), (0.03, 0), (0.03, 0.008), (0.007, 0.014), (0.007, 0.040), (0.018, 0.046), (0.018, 0.058), (-0.018, 0.058), (-0.018, 0.046), (-0.007, 0.040), (-0.007, 0.014), (-0.03, 0.008)]
    for e in (-0.33, 0.33):
        kit.bar(path[:-4] + out[:-4] * e, rail, Y, caps=False)
    for s in np.arange(4.0, whole[-1] - 3, 4.4):
        p, e = at(s), side(s)
        top = p[1] - 0.42
        kit.use(WOOD, 0.85, GREY * 0.8)
        timber(kit, p + e * 2.2 - (0, 0.52, 0), p - e * 2.2 - (0, 0.52, 0), 0.24, 0.2)
        feet = []
        for k in (-1, 1):
            a = p + e * k * 1.4
            low = float(ground(a[0], a[2])) - 0.5
            spread = 0.16 * max(0, top - low)
            b = p + e * k * (1.4 + spread)
            b[1] = float(ground(b[0], b[2])) - 0.5
            feet.append(b)
            kit.use(WOOD, 0.85, GREY * kit.rng.uniform(0.75, 1))
            if top - b[1] > 0.4:
                timber(kit, b, (a[0], top - 0.1, a[2]), 0.24)
                kit.rod(b, (a[0], top - 0.1, a[2]), 0.12)
        tall = top - max(feet[0][1], feet[1][1])
        if tall > 2.2:
            d = np.cross(e, Y) * 0.14
            for k in (0, 1):
                a, b = feet[k], p + e * (1 if k == 0 else -1) * 1.35 + Y * (top - p[1] - 0.25)
                timber(kit, mix(a, b, 0.14) + d * (1 if k else -1), b + d * (1 if k else -1), 0.15, 0.07)
    # What is left of its rail, on the outer side of the bend.
    kit.use(WOOD, 0.9, GREY * 0.95)
    posts = np.arange(7.0, whole[-1] - 8, 2.2)
    stands = kit.rng.uniform(size=len(posts)) < 0.72
    for i, s in enumerate(posts):
        if stands[i]:
            p = at(s) + side(s) * (half + 0.14)
            timber(kit, p - (0, 0.4, 0), p + (kit.rng.normal(0, 0.04), 1.0, kit.rng.normal(0, 0.04)), 0.10)
            if i and stands[i - 1] and kit.rng.uniform() < 0.75:
                q = at(posts[i - 1]) + side(posts[i - 1]) * (half + 0.14)
                timber(kit, p + (0, 0.9, 0), q + (0, 0.9, 0), 0.12, 0.05)


# What they left behind ------------------------------------------------------------

def cart(kit, at, yaw, tip=0.0):
    y = float(ground(at[0], at[1]))
    with kit.at((at[0], y, at[1]), turned(Z, tip) @ turned(Y, yaw)):
        kit.use(PAINT, 0.9, RUST * 1.1)
        u = np.array([(-0.42, 0.35), (-0.62, 1.05), (0.62, 1.05), (0.42, 0.35)])
        for z in (-0.85, 0.85):
            quad = np.array([(p, q, z) for p, q in u])
            kit.add(quad, [(0, 1, 2), (0, 2, 3), (0, 2, 1), (0, 3, 2)], u)
        for (a, b), (c, d) in zip(u[:-1], u[1:]):
            if b == d == 1.05:
                continue
            quad = np.array([(a, b, -0.85), (a, b, 0.85), (c, d, 0.85), (c, d, -0.85)])
            kit.add(quad, [(0, 1, 2), (0, 2, 3), (0, 2, 1), (0, 3, 2)], [(0, 0), (1.7, 0), (1.7, 0.7), (0, 0.7)])
        quad = np.array([(-0.42, 0.35, -0.85), (-0.42, 0.35, 0.85), (0.42, 0.35, 0.85), (0.42, 0.35, -0.85)])
        kit.add(quad, [(0, 1, 2), (0, 2, 3), (0, 2, 1), (0, 3, 2)], [(0, 0), (1.7, 0), (1.7, 0.84), (0, 0.84)])
        kit.use(STEEL, 0.8)
        for z in (-0.5, 0.5):
            for x in (-0.33, 0.33):
                with kit.at((x, 0.18, z), np.stack([Y, X, -Z])):
                    kit.lathe([(0, -0.04), (0.18, -0.04), (0.18, 0.02), (0.21, 0.02), (0.21, 0.04), (0, 0.04)], 14)
            kit.tube([(-0.36, 0.18, z), (0.36, 0.18, z)], 0.03, 6)
        kit.solid((0, 0.62, 0), (0.35, 0.30, 0.70), 0.12)


def leavings(kit):
    kit.part("carts", 190)
    cart(kit, (-3.6, 21.5), 0.3)
    cart(kit, (4.6, 24.2), -0.25, 1.35)
    cart(kit, (24.5, -60.5), 1.2)
    # Timber that was meant for the shaft, drums, and a sheet or two that the wind took.
    kit.part("timber", 190)
    for k, (x, y, z) in enumerate([(-4.4, 0.13, -9.0), (-4.05, 0.13, -9.1), (-3.7, 0.13, -8.9), (-4.2, 0.36, -9.0), (-3.85, 0.36, -9.05), (-4.05, 0.59, -8.9)]):
        kit.use(WOOD, 0.9, GREY * (0.7 + 0.06 * k))
        y += float(ground(-4, -9))
        timber(kit, (x, y, z - 2.2), (x + 0.05, y, z + 2.2), 0.23)
    kit.solid((-4.05, float(ground(-4, -9)) + 0.3, -9.0), (0.35, 0.22, 2.0), 0.12)
    for x, z, tip in ((3.9, -14.6, 0), (3.4, -15.3, 0), (4.4, -15.9, 1.5), (34.6, 9.4, 0), (35.3, 9.0, 0)):
        kit.use(PAINT, 0.9, RUST)
        with kit.at((x, float(ground(x, z)) + (0.44 if not tip else 0.28), z), turned(Y, x) @ turned(X, tip)):
            kit.lathe([(0, -0.44), (0.29, -0.44), (0.30, -0.42), (0.29, -0.40), (0.29, -0.14), (0.305, -0.12), (0.29, -0.10), (0.29, 0.14), (0.305, 0.16), (0.29, 0.18), (0.29, 0.42), (0.30, 0.44), (0, 0.42)], 16)
            kit.solid((0, 0, 0), (0.1, 0.25, 0.1), 0.19)


def main():
    kit = Kit("mine", 23)
    for k in range(3):
        shed(kit, k)
    barn(kit)
    long_shed(kit)
    headframe(kit)
    winder(kit)
    office(kit)
    chute(kit)
    trestle(kit)
    leavings(kit)
    # The hill takes light away and gives some back.
    x, z = np.meshgrid(np.arange(-70.0, 76, 2), np.arange(-130.0, 126, 2), indexing="ij")
    top, faces = np.stack([x, ground(x, z) - 0.06, z], -1).reshape(-1, 3), grid(*x.shape)
    if lean(top, faces)[:, 1].sum() < 0:
        faces = faces[:, ::-1]
    kit.bake(floor=-60, ground=0.25, extra=(top, faces), albedo=0.2)
    kit.write()


if __name__ == "__main__":
    main()
