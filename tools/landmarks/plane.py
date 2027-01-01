"""The cargo plane in the woods: a hull to ride through, a torn-off wing to jump from, and the trees it broke.

Run python3 tools/landmarks/plane.py after a bake of the island: everything lies on the ground of
assets/island/height.bin. +Z is the way it came down, +X its left, and Y = 0 is the ground below
the middle of the hull. Lane, furrow and landing are dug in tools/island/places.py, where PLANE, LIE,
SUNK, LANE and LANDING say the same as here. No maker, owner or number: there never was such a plane.
"""
from nature import limb
from tunnel import *

AT, YAW = (-1013, -1109), -2.094
# How the floor of the hull climbs to the left and falls to the front, and how far it lies above the ground.
LIE, SUNK = (0.035, -0.055), 0.25
# The hull: where it broke, half its width, and its middle, top and bottom above the floor.
BACK, FRONT, WIDE, MIDDLE, TOP, KEEL = -6.3, 5.8, 1.92, 1.10, 2.98, -0.70
ROUND = 2.5
# The torn-off wing: where its tip and its root lie, how wide it is there, and how high its root stands. This last
# number makes the jump. Its landing is LANDING in places.py.
TIP, ROOT = (7.6, -33.4), (6.7, -46.0)
CHORD, LIP = (2.5, 4.0), 1.30
THICK = 0.155
# Trunks to hop on the way up: how far along, how they lie, and how high they stand out.
LOGS = [(-93, 0.10, 0.28), (-80, -0.13, 0.32), (-67, 0.06, 0.34), (-48, -0.16, 0.32)]
WAY, TRUNK, BANK, HEAP = -4.0, 0.27, 0.7, 0.45
CREAM, BARE, EMBER, PRIMER, BLACK = np.array((0.44, 0.42, 0.35)), np.array((0.36, 0.37, 0.38)), np.array((0.42, 0.125, 0.045)), np.array((0.165, 0.19, 0.075)), np.array((0.03, 0.03, 0.032))
BARK, GREY, MOSS = np.array((0.205, 0.175, 0.145)), np.array((0.33, 0.315, 0.285)), np.array((0.15, 0.225, 0.055))

ground = Ground(AT, YAW)
LEFT, AHEAD = unit((1, LIE[0], 0)), unit((0, LIE[1], 1))
ABOVE = unit(np.cross(AHEAD, LEFT))
HULL = np.stack([np.cross(ABOVE, AHEAD), ABOVE, AHEAD])


def eased(t, keys, values, reach=0.05):
    """Round values between keys."""
    return np.mean([np.interp(np.asarray(t) + d, keys, values) for d in np.linspace(-reach, reach, 9)], 0)


# Sheets ------------------------------------------------------------------

def sheet(kit, points, keep, thick, uv, out, **how):
    """A skin whose front looks away from a line or a point inside it."""
    n = lean(points.reshape(-1, 3), grid(*points.shape[:2])).reshape(points.shape)
    if (n * (points - out)).sum() < 0:
        points, uv = points[:, ::-1], uv[:, ::-1]
        keep = np.broadcast_to(keep, points.shape[:2])[:, ::-1]
        how = {k: v[:, ::-1] if isinstance(v, np.ndarray) and v.ndim > 1 else v for k, v in how.items()}
    kit.skin(points, keep, thick, uv, **how)


def girth(a, half, top, low, middle, n=ROUND):
    """Points around a hull. The angle runs from the keel over the right side to the top and back."""
    c, s = -np.sin(a), -np.cos(a)
    x = half * np.sign(c) * np.abs(c) ** (2 / n)
    up = np.sign(s) * np.abs(s) ** (2 / n)
    return x, middle + np.where(up > 0, (top - middle) * up, (middle - low) * up)


def tube(kit, w, shape, keep, tint, age, seed, inside=PRIMER, around=72, lined=None):
    """The skin of a part of the hull and, a hand's breadth inside, its lining. Shape gives half, top, low and middle at w."""
    a = np.linspace(0, 2 * np.pi, around + 1)
    W, A = np.meshgrid(w, a, indexing="ij")
    half, top, low, middle = (np.broadcast_to(v, w.shape)[:, None] for v in shape(w))
    u, v = girth(A, half, top, low, middle)
    # Sheet metal that has lain under trees has dents.
    q = np.stack([W, v, u], -1)
    dent = 0.030 * noise(q, 1.1, seed, 2) - 0.10 * np.clip(noise(q, 2.6, seed + 1) - 0.55, 0, 1)
    out = unit(np.stack([u / half, (v - middle) / (top - low) * 2, 0 * u], -1))
    p = np.stack([u, v, W], -1) + out * dent[..., None]
    # The seams run along the hull and meet at its ends.
    uv = np.stack([W, A * 1.86], -1)
    k = keep(W, u, v)
    core = np.stack([0 * u, 0 * v + middle, W], -1)
    kit.use(ALLOY)
    sheet(kit, p, k, 0.008, uv, core, tint=tint(W, u, v), age=np.clip(age(W, u, v) + 0.35 * smooth(0.5, 0, k), 0, 1))
    if inside is not None:
        n = lean(p.reshape(-1, 3), grid(*p.shape[:2])).reshape(p.shape)
        n = n * np.sign((n * (p - core)).sum(-1, keepdims=True))
        r = p - n * 0.05
        flat = grid(*r.shape[:2])
        kit.use(ALLOY, 0.25, inside)
        far = (k if lined is None else np.minimum(k, lined(W, u, v))) - 0.10 * (1 + noise(q, 0.4, seed + 3))
        # Its front looks to the middle.
        faces_in = (lean(r.reshape(-1, 3), flat).reshape(r.shape) * (core - r)).sum() > 0
        r, far, uv = (r, far, uv) if faces_in else (r[:, ::-1], far[:, ::-1], uv[:, ::-1])
        kit.skin(r, far, 0.0, uv, back=False, age=np.clip(0.24 + 0.25 * noise(r, 1.6, seed + 4, 2), 0.05, 0.7))
    return p


def ribs(kit, at, shape, seed, floor=True, lost=0.0):
    """Frames around the inside, each of bent sheet."""
    for i, w in enumerate(at):
        if kit.rng.uniform() < lost:
            continue
        half, top, low, middle = (float(np.broadcast_to(v, (1,))[0]) for v in shape(np.array([w])))
        reach = 2.15 if floor else np.pi
        a = np.linspace(np.pi - reach, np.pi + reach, 41)
        u, v = girth(a, half - 0.09, top - 0.09, low + 0.09, middle)
        line = np.stack([u, v, 0 * u + w], -1)
        kit.use(ALLOY, kit.rng.uniform(0.10, 0.32), PRIMER * kit.rng.uniform(0.7, 0.95))
        kit.bar(line, [(-0.014, -0.045), (0.014, -0.045), (0.014, 0.045), (-0.014, 0.045)], np.stack([u, v - middle, 0 * u], -1), caps=False)


# The hull ------------------------------------------------------------------

def barrel(w):
    return WIDE, TOP, KEEL, MIDDLE


def floor(x, z):
    """The floor of the hull, with its sheets bent down to the ground at both ends."""
    return SUNK + LIE[0] * x + LIE[1] * z - 0.42 * smooth(BACK + 0.1, BACK - 1.1, z) - 0.42 * smooth(FRONT - 0.1, FRONT + 1.1, z)


def deck(kit, name, top, line):
    """What wheels roll on, along a line of (x, z, half). It rises evenly and the relief holds all the rest."""
    line = np.asarray(line, "f8")
    way = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(line[:, :2], axis=0), axis=1))])
    high = mix(float(top(line[0, 0], line[0, 1])), float(top(line[-1, 0], line[-1, 1])), way / way[-1])
    stations = np.stack([line[:, 0], line[:, 1], high, line[:, 2], 0 * way, 0 * way], 1)
    return Bore(kit, name, stations, FIXED_END, FIXED_END, lambda along, side, plan: top(plan[..., 0], plan[..., 1]) - np.interp(along, way, high))


def tears(w, u, v):
    """Metres inside the edge of the hull's skin: both breaks, the holes that branches left and its windows."""
    q = np.stack([w, v, u], -1)
    ragged = noise(q, 1.5, 31, 3, 0.6)
    keep = np.minimum(w - BACK - 0.42 * (1 + ragged) * smooth(0.3, 1.2, v), FRONT - w - 0.38 * (1 + noise(q, 1.3, 32, 3, 0.6)) * smooth(0.3, 1.2, v))
    for a, b, c, r in ((3.9, 2.65, 1.1, 0.75), (-3.4, 2.9, -0.5, 0.62)):
        keep = np.minimum(keep, np.sqrt((w - a) ** 2 + (v - b) ** 2 + (u - c) ** 2) - r - 0.30 * noise(q, 0.7, 33, 3, 0.6))
    for a in (-4.9, -3.1, 2.9, 4.5):
        keep = np.minimum(keep, np.hypot(w - a, v - 1.62) - 0.19)
    return keep


def paint(w, u, v):
    """Cream above, bare metal below, and one band that could be seen against snow."""
    band = smooth(0.03, 0, np.abs(v - 1.02) - 0.15)
    return mix(np.broadcast_to(CREAM, (*np.shape(v), 3)), EMBER, band[..., None])


def worn(seed, low=0.95, high=0.34):
    def age(w, u, v):
        q = np.stack([w, v, u], -1)
        return np.clip(mix(low, high, smooth(0.62, 0.90, v)) + 0.20 * noise(q, 1.8, seed, 3), 0.05, 1)
    return age


def hull(kit):
    kit.part("hull", chunk=14)
    w = np.linspace(BACK - 0.1, FRONT + 0.1, 92)
    tube(kit, w, barrel, tears, paint, worn(41), 51)
    for a in (-4.9, -3.1, 2.9, 4.5):
        for side in (-1, 1):
            # A window has a frame, and one in two still has its pane.
            t = np.linspace(0, 2 * np.pi, 21)
            x = float(girth(np.array([np.pi / 2 + 0.31]), WIDE, TOP, KEEL, MIDDLE)[0][0])
            kit.use(ALLOY, 0.9, BARE)
            kit.tube(np.stack([0 * t + side * abs(x), 1.62 + 0.2 * np.sin(t), a + 0.2 * np.cos(t)], 1), 0.022, 6, caps=False)
            if (a > 0) == (side > 0):
                kit.use(GLASS, 1.0)
                disc = np.stack([0 * t[:-1] + side * (abs(x) - 0.03), 1.62 + 0.19 * np.sin(t[:-1]), a + 0.19 * np.cos(t[:-1])], 1)
                fan = np.array([(0, i, i + 1) for i in range(1, 19)])
                for f in (fan, fan[:, ::-1]):
                    kit.add(disc, f, disc[:, [2, 1]])
    kit.part("hold", 260, chunk=14)
    ribs(kit, np.arange(BACK + 0.35, FRONT, 0.56), barrel, 3)
    for a in np.linspace(np.pi - 1.75, np.pi + 1.75, 13):
        # Stringers run through the frames. At the breaks some of them stick out and are bent.
        u, v = (float(k[0]) for k in girth(np.array([a]), WIDE - 0.075, TOP - 0.075, KEEL + 0.075, MIDDLE))
        first, last = BACK + kit.rng.uniform(-0.7, 0.5), FRONT + kit.rng.uniform(-0.5, 0.6)
        z = np.array([first, BACK + 0.9, 0, FRONT - 0.9, last])
        sag = np.array([1, 0, 0, 0, 1]) * kit.rng.uniform(-0.16, 0.05)
        if u > -0.6 and u < 1.8 and v > 2.1:
            z, sag = z[:4] * (1, 1, 1, 0.55), sag[:4]
        kit.use(ALLOY, 0.5, PRIMER * 0.8)
        kit.tube(np.stack([0 * z + u, v + sag, z], 1), 0.017, 5)


def floors(kit):
    """The floor in the frame of the model, where its height is known exactly."""
    line = [(0, z, 1.62) for z in np.linspace(BACK - 1.2, FRONT + 1.2, 18)]
    deck(kit, "hull", floor, line)
    kit.part("deck_floor", 320)
    for i, (a, b) in enumerate(((-1.62, -0.56), (-0.54, 0.52), (0.54, 1.62))):
        cuts = [BACK - kit.rng.uniform(0.45, 1.0), -3.9 + 0.5 * i, -0.8 - 0.4 * i, 2.6 + 0.3 * i, FRONT + kit.rng.uniform(0.45, 1.0)]
        for c, d in zip(cuts, cuts[1:]):
            x, z = np.meshgrid(np.linspace(a, b, 4), np.linspace(c, d - 0.015, max(5, int((d - c) / 0.2))), indexing="ij")
            kit.use(ALLOY, kit.rng.uniform(0.75, 1.0), PRIMER * 0.8)
            p = np.stack([x, floor(x, z) - 0.004, z], -1)
            sheet(kit, p, 1.0, 0.008, np.stack([z, x], -1), p - Y)
    kit.part("hold", 260, chunk=14)
    kit.use(ALLOY, 0.5, PRIMER * 0.6)
    for z in np.arange(BACK + 0.35, FRONT, 0.56):
        kit.bar([(-1.6, float(floor(-1.6, z)) - 0.07, z), (1.6, float(floor(1.6, z)) - 0.07, z)], [(-0.02, -0.05), (0.02, -0.05), (0.02, 0.05), (-0.02, 0.05)], Y)
    # Rails that the load was lashed to.
    for x in (-1.5, 1.5):
        z = np.linspace(BACK + 0.2, FRONT - 0.2, 12)
        kit.use(STEEL, 0.7)
        kit.bar(np.stack([0 * z + x, floor(0 * z + x, z) + 0.012, z], 1), [(-0.05, -0.012), (0.05, -0.012), (0.05, 0.012), (-0.05, 0.012)], Y)


def hull_solids(kit):
    """Walls and roof. They stand inside the skin, so that nobody's head goes through it."""
    kit.part("hull", chunk=14)
    for a, b in zip(np.linspace(BACK + 0.25, FRONT - 0.25, 5)[:-1], np.linspace(BACK + 0.25, FRONT - 0.25, 5)[1:]):
        w, long = (a + b) / 2, (b - a) / 2 - 0.1
        for side in (-1, 1):
            kit.solid((side * 1.84, 1.05, w), (0.04, 0.80, long), 0.10)
            with kit.at((side * 1.50, 2.42, w), turned(Z, side * 0.72)):
                kit.solid((0, 0, 0), (0.03, 0.42, long), 0.10)
        kit.solid((0, 2.98, w), (0.95, 0.02, long), 0.10)


# The wings -----------------------------------------------------------------

def profile(c):
    """Upper and lower side of a wing section as shares of its chord. C runs from the front edge to the back."""
    c = np.clip(c, 0, 1)
    half = 5 * THICK * (0.2969 * np.sqrt(c) - 0.126 * c - 0.3516 * c ** 2 + 0.2843 * c ** 3 - 0.1015 * c ** 4)
    bend = 0.030 * 4 * c * (1 - c)
    return bend + half, bend - half


def loop(n=30):
    """Places around a section, from the back edge over the top to the front and back below."""
    c = 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, n))
    return np.concatenate([c[::-1], c[1:]]), np.concatenate([np.ones(n), np.zeros(n - 1)]).astype(bool)


def wing(kit, span, put, keep, seed, long=11.5, name=None, old=0.50):
    """Skin, ribs and spars of a wing. Put turns metres from the root, the share of the chord and the height over the
    chord line, itself a share, into a place."""
    c, upper = loop()
    s = np.linspace(span[0], span[1], int((span[1] - span[0]) / 0.22) + 1)
    S, C = np.meshgrid(s, c, indexing="ij")
    chord = np.interp(s, (0, long), CHORD[::-1])[:, None]
    above, below = profile(C)
    h = np.where(upper[None], above, below)
    p = put(S, C, h)
    core = put(S, 0 * C + 0.45, 0 * C + 0.03)
    arc = (np.where(upper[None], 1 - C, 1 + C)) * chord
    uv = np.stack([S, arc], -1)
    k = keep(S, C, upper[None])
    q = np.stack([S, arc], -1)
    # Bare over the tanks, ember towards the tip, and the front edge is black rubber against ice.
    far = smooth(0.66, 0.70, S / long)
    tint = mix(mix(np.broadcast_to(CREAM, (*S.shape, 3)), EMBER, far[..., None]), BLACK * 1.6, smooth(0.075, 0.06, C)[..., None])
    age = np.clip(np.where(C < 0.07, 0.15, old + 0.28 * noise(q, 1.9, seed, 3) + 0.15 * np.where(upper[None], 0, 1)) + 0.3 * smooth(0.5, 0, k), 0.05, 1)
    half = len(c) // 2 + 1
    kit.use(ALLOY)
    for part, pick in ((name, slice(0, half)), (None, slice(half - 1, None))):
        back = kit.label
        if part:
            kit.part(part, 0)
        sheet(kit, p[:, pick], k[:, pick], 0.008, uv[:, pick], core[:, pick], tint=tint[:, pick], age=age[:, pick])
        if part:
            kit.part(back)
    # What shows where the skin is gone.
    for at in np.arange(span[0] + 0.1, span[1], 0.48):
        d = np.linspace(0.05, 0.97, 21)
        a, b = profile(d)
        edge = np.stack([put(0 * d + at, d, a - 0.008), put(0 * d + at, d, b + 0.008)], 1)
        kit.use(ALLOY, 0.45, PRIMER * kit.rng.uniform(0.7, 1))
        f = grid(21, 2)
        uv_ = np.stack([np.stack([d, a], 1), np.stack([d, b], 1)], 1) * 3
        for g in (f, f[:, ::-1]):
            kit.add(edge, g, uv_)
    for d in (0.16, 0.62):
        z = np.linspace(span[0] + kit.rng.uniform(0.05, 0.25), span[1], 14)
        a, b = profile(np.array([d]))
        rows = np.stack([put(z, 0 * z + d, 0 * z + a - 0.004), put(z, 0 * z + d, 0 * z + b + 0.004)], 1)
        kit.use(ALLOY, 0.7, PRIMER * 0.9)
        for g in (grid(14, 2), grid(14, 2)[:, ::-1]):
            kit.add(rows, g, np.stack([np.stack([z, 0 * z], 1), np.stack([z, 0 * z + 0.5], 1)], 1))
    # The gaps before flap and aileron.
    for a, b, d in ((max(span[0] + 0.5, 0.4), 5.6, 0.74), (5.9, long - 0.5, 0.76)):
        a, b = max(a, span[0] + 0.9), min(b, span[1] - 1.4)
        if b - a < 1:
            continue
        z = np.linspace(a, b, 14)
        for upper_ in (0, 1):
            h = profile(np.array([d]))[upper_]
            kit.use(ALLOY, 0.0, BLACK * 0.7)
            kit.tube(put(z, 0 * z + d, 0 * z + h - 0.001 * (1 - 2 * upper_)), 0.011, 4, caps=False)


def engine(kit, seed, blades=(0.0, 0.0, 0.0), long=2.6):
    """A radial engine in its cowling. +Z is forward, the front of the wing lies at the origin."""
    t = np.linspace(0, 2 * np.pi, 37)
    with kit.at(turn=np.stack([X, Z, -Y])):
        # Y of the lathe is forward now.
        r = [(0.16, -1.9), (0.34, -1.5), (0.50, -0.9), (0.58, -0.2), (0.60, 0.25)]
        kit.use(ALLOY, 0.6, CREAM)
        kit.lathe(r, 28)
        kit.use(ALLOY, 0.72, EMBER)
        kit.lathe([(0.60, 0.30), (0.705, 0.34), (0.72, 0.70), (0.715, 1.15), (0.66, 1.36), (0.58, 1.44), (0.53, 1.40), (0.55, 1.25), (0.60, 1.0), (0.62, 0.6), (0.62, 0.34)], 36, crease=60)
        kit.use(STEEL, 0.9, BLACK * 4)
        kit.lathe([(0.62, 0.42), (0.1, 0.40)], 24)
        kit.use(ALLOY, 0.9, BARE * 0.8)
        kit.lathe([(0.30, 0.45), (0.30, 1.16), (0.24, 1.28), (0.17, 1.40), (0.13, 1.56), (0.0, 1.57)], 20)
        kit.use(STEEL, 0.55, BLACK * 6)
        kit.lathe([(0.0, 1.80), (0.07, 1.79), (0.12, 1.70), (0.13, 1.56), (0.10, 1.50)][::-1], 14)
    first = len(kit.open["blocks"])
    for k in range(9):
        a = k * 2 * np.pi / 9
        out = np.array((np.cos(a), np.sin(a), 0))
        with kit.at(out * 0.27 + (0, 0, 1.02), np.stack([np.cross(out, Z), out, Z])):
            kit.use(STEEL, 0.3)
            kit.lathe([v for y in np.linspace(0.05, 0.26, 8) for v in ((0.088, y), (0.112, y + 0.006), (0.088, y + 0.012))] + [(0.07, 0.30), (0, 0.30)], 10, crease=60)
    # The light inside of a cowling comes from the front alone.
    for block in kit.open["blocks"][first:]:
        block["light"] = np.full(len(block["p"]), 0.45)
    for k, bend in enumerate(blades):
        a = seed + k * 2 * np.pi / 3
        out = np.array((np.cos(a), np.sin(a), 0))
        across = np.cross(Z, out)
        n = 15
        t = np.linspace(0, 1, n)
        far = 0.10 + 1.62 * t
        # Struck while it still turned, a blade curls back.
        curl = bend * t ** 2.2
        line = out * (far * (1 - 0.25 * abs(bend) * t ** 2))[:, None] + Z * (1.62 - curl)[:, None] + across * (0.25 * bend * t ** 2)[:, None]
        wide = eased(t, (0, 0.12, 0.35, 0.75, 0.95, 1), (0.05, 0.06, 0.125, 0.135, 0.10, 0.03))
        twist = mix(1.0, 0.3, t)
        side = across * np.cos(twist)[:, None] + Z * np.sin(twist)[:, None]
        face = np.cross(side, unit(np.gradient(line, axis=0)))
        thick = mix(0.035, 0.010, t)[:, None]
        ring = np.stack([line - side * wide[:, None], line + face * thick, line + side * wide[:, None], line - face * thick, line - side * wide[:, None]], 1)
        tip = smooth(0.86, 0.88, t)
        kit.use(ALLOY)
        f = grid(n, 5)
        if ((ring - line[:, None]).reshape(-1, 3) * lean(ring.reshape(-1, 3), f)).sum() < 0:
            f = f[:, ::-1]
        kit.add(ring, f, np.stack(np.broadcast_arrays(np.array((0, 0.1, 0.2, 0.3, 0.4))[None], far[:, None]), -1),
                tint=np.repeat(mix(BLACK * 1.3, EMBER * 1.1, tip[:, None]), 5, 0), age=np.repeat(0.16 + 0.25 * t ** 3, 5)[:, None])
    kit.rod((0, 0, -0.8), (0, 0, 1.0), 0.52)


def ramp(x, z):
    """The upper side of the torn-off wing, where it is ridden. It lies along a line from tip to root and bends up
    towards its root, which rests on the engine."""
    s, c, mid, chord = flat(x, z)
    return spine(s) + chord * (profile(c)[0] - profile(np.array(0.35))[0]) + 0.055 * (x - mid)


def flat(x, z):
    """Metres from the root and share of the chord of a place on the torn-off wing."""
    t = (np.asarray(z, "f8") - ROOT[1]) / (TIP[1] - ROOT[1])
    mid, chord = mix(ROOT[0], TIP[0], t), mix(CHORD[1], CHORD[0], t)
    return t * (TIP[1] - ROOT[1]), 0.5 + (x - mid) / chord, mid, chord


def spine(s):
    """The height of its back, from its tip in the ground to its root."""
    long = TIP[1] - ROOT[1]
    t = 1 - np.asarray(s, "f8") / long
    low, high = float(ground(*TIP)) - 0.04, float(ground(ROOT[0], ROOT[1])) + LIP
    a, b = -0.02, 0.115
    return (1 + 2 * t) * (1 - t) ** 2 * low + t * t * (3 - 2 * t) * high + long * (a * t * (1 - t) ** 2 - b * t * t * (1 - t))


def lost_wing(kit):
    """The left wing with its engine. Its front edge looks to the lane that leads up."""
    long = TIP[1] - ROOT[1]
    line = []
    for z in np.linspace(TIP[1], ROOT[1], 16):
        _, _, mid, chord = flat(0, z)
        line.append((mid, z, 0.47 * chord))
    deck(kit, "wing", ramp, line)
    kit.part("wing", chunk=14)

    def put(s, c, h):
        z = ROOT[1] + np.asarray(s, "f8")
        _, _, mid, chord = flat(0, z)
        x = mid + (np.asarray(c, "f8") - 0.5) * chord
        return np.stack(np.broadcast_arrays(x, spine(s) + chord * (h - profile(np.array(0.35))[0]) + 0.055 * (x - mid) - 0.004, z), -1)

    def keep(s, c, upper):
        q = np.stack([s, c * 4], -1)
        edge = s - np.where(upper, 0.07 * (1 + noise(q, 0.5, 71, 2)), 0.45 * (1 + noise(q, 1.1, 72, 3, 0.6)))
        # Rivets have let go of a few sheets, never where one rides.
        hole = np.where(upper, 1, np.hypot(s - 6, (c - 0.5) * 3) - 0.6 - 0.3 * noise(q, 0.8, 73, 2))
        return np.minimum(np.minimum(edge, hole), long + 0.35 - s)

    wing(kit, (0.02, long + 0.3), put, keep, 74, long, "deck_wing")
    # The ground has pushed the front of the engine up.
    nod = 0.30
    with kit.at(put(3.3, 0.02, 0.0) - (0, 0.42, 0), np.stack([Z, Y * np.cos(nod) + X * np.sin(nod), Y * np.sin(nod) - X * np.cos(nod)])):
        engine(kit, 1.15, (0.55, 0.25, 0.75))
    # Where it does not lie on the ground nobody gets below it.
    for a, b in zip(np.linspace(0.45, 6.4, 4)[:-1], np.linspace(0.45, 6.4, 4)[1:]):
        m = (a + b) / 2
        p, chord = put(m, 0.5, 0), float(flat(0, ROOT[1] + m)[3])
        top, low = float(p[1]) - 0.42, float(ground(p[0], p[2])) - 0.3
        if top - low > 0.25:
            kit.solid((p[0], (top + low) / 2, p[2]), (0.40 * chord - 0.1, (top - low) / 2 - 0.1, (b - a) / 2 - 0.1), 0.1)


def swallowed(kit):
    """Soil and leaves have crept over the end of the torn-off wing."""
    kit.part("deck_soil", 160, RIGID, SOFT)
    kit.use(SAND, 1.0, (1, 1, 1))
    x, z = np.meshgrid(np.linspace(TIP[0] - 2.1, TIP[0] + 2.1, 29), np.linspace(TIP[1] - 2.6, TIP[1] + 1.4, 29), indexing="ij")
    metal = (z < TIP[1]) & (np.abs(flat(x, z)[1] - 0.5) < 0.49)
    over = np.where(metal, ramp(x, z) - ground(x, z), 0)
    q = np.stack([x, z], -1)
    left = smooth(0.24, 0.02, over + 0.07 * noise(q, 0.9, 91, 3)) * smooth(2.1, 1.2, np.abs(x - TIP[0])) * smooth(1.4, 0.3, z - TIP[1]) * smooth(-0.03, 0, over)
    p = np.stack([x, ground(x, z) + np.maximum(over, 0) + mix(-0.03, 0.018, left), z], -1)
    f = grid(*x.shape)
    f = f[left.reshape(-1)[f].min(1) > 0]
    kit.add(p, f if lean(p.reshape(-1, 3), f)[:, 1].sum() > 0 else f[:, ::-1], q, age=left.reshape(-1, 1), light=0.9)


def hung_wing(kit):
    """The right wing is still in place. It has sunk a little, and a tree took its tip."""
    long = 11.5
    turn = turned(Z, 0.135) @ turned(Y, -0.07)
    with kit.at((-1.35, 2.92, 2.05), turn):
        def put(s, c, h):
            chord = np.interp(s, (0, long), CHORD[::-1])
            sink = -0.010 * np.maximum(0, np.asarray(s, "f8") - 4) ** 2
            return np.stack(np.broadcast_arrays(-np.asarray(s, "f8"), 0.30 + chord * (h - 0.02) + sink, -(np.asarray(c, "f8") - 0.22) * chord), -1)

        def keep(s, c, upper):
            q = np.stack([s, c * 3.4 + 7 * upper], -1)
            edge = 10.1 - s - 0.55 * (1 + noise(q, 1.0, 81, 3, 0.6))
            hole = np.hypot(s - 6.9, (c - 0.3) * 3) - 0.45 - 0.35 * noise(q, 0.8, 83, 3)
            return np.minimum(edge, np.where(upper, hole, 9))

        wing(kit, (0.0, 10.2), put, keep, 84, long)
        with kit.at(put(3.9, 0.02, 0.0) - (0, 0.50, 0)):
            engine(kit, 0.4, (0.0, 0.35, 0.95))
        for a, b in ((0.3, 3.3), (3.3, 6.6), (6.6, 9.4)):
            p, chord = put((a + b) / 2, 0.45, 0.02), float(np.interp((a + b) / 2, (0, long), CHORD[::-1]))
            kit.solid(p, ((b - a) / 2 - 0.1, 0.08, 0.40 * chord - 0.1), 0.1)


def lost_tip(kit):
    """The end of the right wing. It hangs in the tree that took it off, the first metal one sees from the track."""
    x, z, r, _ = SNAGS[PERCH]
    high = float(ground(x, z)) + snapped(PERCH)
    with kit.at((x + 0.1, high - 0.5, z - 0.45), turned(Y, 0.25) @ turned(Z, 0.5) @ turned(X, -1.0)):
        def put(s, c, h):
            chord = np.interp(s, (0, 11.5), CHORD[::-1])
            return np.stack(np.broadcast_arrays(10.4 - np.asarray(s, "f8"), chord * h, -(np.asarray(c, "f8") - 0.45) * chord), -1)

        def keep(s, c, upper):
            q = np.stack([s, c * 3.4 + 7 * upper], -1)
            return s - 8.3 - 0.5 * (1 + noise(q, 1.0, 81, 3, 0.6))

        wing(kit, (8.3, 11.9), put, keep, 84, 11.5, old=0.25)
        kit.solid((0.1, 0.05, 0), (1.3, 0.04, 0.8), 0.1)


def carry(kit):
    """The middle of the wing on top of the hull, torn off on the left."""
    a, b = profile(np.linspace(0, 1, 2))
    with kit.at((0, 2.92, 2.05)):
        def put(s, c, h):
            return np.stack(np.broadcast_arrays(np.asarray(s, "f8") - 1.5, 0.30 + CHORD[1] * (h - 0.02), -(np.asarray(c, "f8") - 0.22) * CHORD[1]), -1)

        def keep(s, c, upper):
            q = np.stack([s, c * 3.4 + 7 * upper], -1)
            return 3.9 - s - 0.5 * (1 + noise(q, 0.9, 91, 3, 0.6))

        wing(kit, (0.0, 4.0), lambda s, c, h: put(s, c, h), keep, 92, 50)
        # A fairing closes the gap to the hull.
        t = np.linspace(-0.25, 1.12, 24)
        w, a = np.meshgrid(-(t - 0.22) * CHORD[1], np.linspace(-1, 1, 15), indexing="ij")
        high = 0.34 * smooth(-0.25, 0.1, np.repeat(t[:, None], 15, 1)) * smooth(1.12, 0.7, np.repeat(t[:, None], 15, 1))
        p = np.stack([1.25 * a, 0.10 - 0.42 * np.abs(a) ** 3 + high * (1 - np.abs(a) ** 4), w], -1)
        kit.use(ALLOY, 0.5, CREAM)
        sheet(kit, p, 1.0, 0.008, np.stack([w, 1.25 * a], -1), p - Y)
        kit.solid((0.3, 0.35, -1.0), (1.5, 0.1, 1.4), 0.1)


# Nose and tail -------------------------------------------------------------

LONG = 4.5


def snout(w):
    t = np.clip(w / LONG, 0, 1)
    keys = (0, 0.2, 0.38, 0.52, 0.66, 0.80, 0.91, 1)
    top = eased(t, keys, (2.98, 2.98, 2.90, 2.48, 1.95, 1.70, 1.48, 1.36), 0.03)
    low = eased(t, keys, (-0.70, -0.69, -0.62, -0.52, -0.34, -0.02, 0.28, 0.46), 0.03)
    half = eased(t, keys, (1.92, 1.92, 1.88, 1.78, 1.56, 1.18, 0.78, 0.60), 0.03)
    middle = mix(1.10, 0.90, t)
    end = np.sqrt(np.clip(1 - (np.clip(t - 0.90, 0, 1) / 0.10) ** 2, 0, 1))
    return np.maximum(half * end, 0.002), middle + (top - middle) * end, middle - (middle - low) * end, middle


def panes(w, u, v):
    """Metres to the frame of the nearest window of the cockpit, positive within a pane."""
    turn = np.degrees(np.arctan2(u, w - 1.15))
    band = np.minimum(v - 1.96, 2.56 - v)
    post = np.abs((turn + 128) % 32 - 16)
    reach = np.hypot(u, w - 1.15)
    return np.minimum(np.minimum(band, (16 - post) / 57.3 * reach - 0.035), (112 - np.abs(turn)) / 57.3 * reach)


def nose(kit):
    kit.part("nose", 0)
    w = np.concatenate([np.linspace(-0.1, 2.9, 62), np.linspace(2.95, 4.05, 14), 4.05 + 0.45 * np.sin(np.linspace(0.12, 1, 11) * np.pi / 2)])

    def keep(W, u, v):
        q = np.stack([W, v, u], -1)
        edge = W - 0.34 * (1 + noise(q, 1.3, 32, 3, 0.6)) * smooth(-0.2, 1.0, v)
        return np.minimum(edge, -panes(W, u, v))

    def tint(W, u, v):
        cap = smooth(3.72, 3.76, W)
        glare = smooth(0.05, 0, np.abs(u) - 0.62) * smooth(2.2, 2.3, W) * smooth(1.3, 1.5, v)
        return mix(paint(W, u, v), BLACK * 1.7, np.maximum(cap, glare)[..., None])

    tube(kit, w, snout, keep, tint, worn(43), 55, lined=lambda W, u, v: 3.3 - W)
    ribs(kit, (0.35, 0.9, 1.45), snout, 5)
    a = np.linspace(np.pi - 1.5, np.pi + 1.5, 61)
    s = np.linspace(0.9, 3.4, 52)
    W, A = np.meshgrid(s, a, indexing="ij")
    half, top, low, middle = (np.broadcast_to(v, s.shape)[:, None] for v in snout(s))
    u, v = girth(A, half - 0.03, top - 0.03, low, middle)
    turn = np.degrees(np.arctan2(u, W - 1.15))
    whole = np.isin(((turn + 128) // 32).astype(int), (1, 2, 4, 6))
    kit.use(GLASS, 1.0)
    p = np.stack([u, v, W], -1)
    sheet(kit, p, np.where(whole, panes(W, u, v) + 0.03, -1), 0.008, np.stack([W, v], -1), np.stack([0 * u, 0 * v + 1, 0 * u + 1.2], -1))
    # Each pane sits in a frame.
    def spot(turn, v):
        far = np.linspace(0.6, 3.2, 400)
        u, w = far * np.sin(np.radians(turn)), 1.15 + far * np.cos(np.radians(turn))
        half, top, low, middle = snout(w)
        inside = np.abs(u / half) ** ROUND + np.abs((v - middle) / (top - middle)) ** ROUND < 1
        k = np.nonzero(inside)[0][-1] if inside.any() else 0
        return np.array((u[k], v, w[k]))

    kit.use(ALLOY, 0.35, CREAM * 0.8)
    for turn in range(-112, 113, 32):
        kit.tube([spot(turn, v) for v in np.linspace(1.93, 2.58, 6)], 0.032, 6)
    for v in (1.95, 2.57):
        kit.tube([spot(turn, v) for turn in np.linspace(-113, 113, 58)], 0.028, 6)
    # Behind them: a floor, two seats, the panel and the columns.
    kit.use(ALLOY, 0.6, PRIMER * 0.7)
    kit.box((0, 0.42, 1.35), (3.0, 0.05, 2.5), bevel=0.01)
    kit.box((0, 1.42, 2.52), (2.3, 0.62, 0.07), turned(X, -0.25), 0.02)
    kit.use(ALLOY, 0.2, BLACK * 1.5)
    kit.box((0, 1.44, 2.47), (2.1, 0.50, 0.05), turned(X, -0.25), 0.01)
    kit.use(GLASS, 1.0)
    for i in range(9):
        for j in range(2):
            with kit.at((-0.92 + 0.23 * i, 1.33 + 0.21 * j, 2.44 + 0.05 * j), turned(X, -np.pi / 2 - 0.25)):
                kit.lathe([(0.075, -0.01), (0.075, 0.012), (0, 0.012)], 12)
    for x in (-0.72, 0.72):
        kit.use(PAINT, 0.12, (0.060, 0.064, 0.045))
        kit.box((x, 0.88, 1.45), (0.52, 0.16, 0.52), bevel=0.06)
        kit.box((x, 1.28, 1.18), (0.48, 0.66, 0.13), turned(X, -0.14), 0.06)
        kit.box((x, 1.74, 1.10), (0.28, 0.20, 0.10), turned(X, -0.14), 0.04)
        kit.use(STEEL, 0.7)
        for dx in (-0.2, 0.2):
            kit.tube([(x + dx, 0.44, 1.3), (x + dx, 0.84, 1.3)], 0.02, 5)
        kit.tube([(x, 0.45, 2.1), (x, 1.15, 2.02)], 0.03, 6)
        t = np.linspace(-0.3, np.pi + 0.3, 12)
        kit.tube(np.stack([x + 0.17 * np.cos(t), 1.20 - 0.12 * np.sin(t), 0 * t + 1.99], 1), 0.018, 5)
    for z, r, y in ((0.95, 1.18, 1.05), (2.4, 1.0, 0.95), (3.4, 0.62, 0.9)):
        kit.solid((0, y, z), (max(0.05, 0.55 * r), 0.35 * r, 0.25), r - 0.05)


TAIL = 6.4


def rump(w):
    t = np.clip(w / TAIL, 0, 1)
    keys = (0, 0.25, 0.5, 0.75, 1)
    return (eased(t, keys, (1.92, 1.70, 1.25, 0.78, 0.26)), eased(t, keys, (2.98, 2.96, 2.86, 2.72, 2.50)),
            eased(t, keys, (-0.70, -0.25, 0.55, 1.25, 1.85)), eased(t, keys, (1.10, 1.30, 1.72, 2.0, 2.2)))


def blade(kit, root, tip, chords, out, keep, seed, tint, thick=0.11):
    """A fin: a symmetric section led from root to tip. Its front edge looks towards -Z."""
    root, tip, out = (np.asarray(v, "f8") for v in (root, tip, out))
    c, upper = loop(18)
    n = max(8, int(np.linalg.norm(tip - root) / 0.2))
    s = np.linspace(0, 1, n)
    S, C = np.meshgrid(s, c, indexing="ij")
    half = 5 * thick * (0.2969 * np.sqrt(C) - 0.126 * C - 0.3516 * C ** 2 + 0.2843 * C ** 3 - 0.1015 * C ** 4) * np.where(upper, 1, -1)
    chord = mix(chords[0], chords[1], S) * np.sqrt(np.clip(1 - np.clip((S - 0.86) / 0.145, 0, 1) ** 2, 0.02, 1))
    line = root + (tip - root) * S[..., None]
    p = line + Z * (C * chord)[..., None] + out * (half * chord)[..., None]
    k = keep(S, C)
    long = np.linalg.norm(tip - root)
    q = np.stack([S * long, C * chord + 5 * upper], -1)
    kit.use(ALLOY)
    sheet(kit, p, k, 0.008, np.stack([C * chord + 3 * upper, S * long], -1), line + Z * (0.4 * chord)[..., None], tint=tint(S, C), age=np.clip(0.48 + 0.27 * noise(q, 1.6, seed, 3) + 0.3 * smooth(0.2, 0, k), 0.05, 1))
    # The gap before the rudder.
    for side in (-1, 1):
        d = 0.64
        e = 5 * thick * (0.2969 * np.sqrt(d) - 0.126 * d - 0.3516 * d ** 2 + 0.2843 * d ** 3 - 0.1015 * d ** 4)
        a = s[(s > 0.06) & (s < 0.9)]
        ch = mix(chords[0], chords[1], a) * np.sqrt(np.clip(1 - np.clip((a - 0.86) / 0.145, 0, 1) ** 2, 0.02, 1))
        kit.use(ALLOY, 0.0, BLACK * 0.7)
        kit.tube(root + np.outer(a, tip - root) + np.outer(d * ch, Z) + np.outer(side * e * ch, out), 0.012, 4, caps=False)


def tail(kit):
    kit.part("tail", 0)
    w = np.linspace(-0.1, TAIL, 62)

    def keep(W, u, v):
        q = np.stack([W, v, u], -1)
        return W - 0.50 * (1 + noise(q, 1.5, 31, 3, 0.6))

    tube(kit, w, rump, keep, paint_tail, worn(45, 0.9, 0.36), 57, around=56)
    ribs(kit, np.arange(0.5, 4.6, 0.6), rump, 7, False)
    kit.use(ALLOY, 0.5, CREAM)
    with kit.at((0, 2.18, TAIL - 0.02), np.stack([X, Z, -Y])):
        kit.lathe([(0.27, 0), (0.24, 0.10), (0.12, 0.20), (0, 0.23)], 16)
    ember = lambda a, b: lambda S, C: mix(np.broadcast_to(CREAM, (*S.shape, 3)), EMBER, smooth(a, b, S)[..., None])
    whole = lambda S, C: np.ones(S.shape)
    blade(kit, (0, 2.55, 2.9), (0, 6.35, 4.75), (3.2, 1.55), X, whole, 61, ember(0.60, 0.62))
    # The long foot of the fin.
    p = np.array([[(0.05 * s, 2.93, 1.2), (0.04 * s, 2.93, 3.1), (0.03 * s, 3.95, 3.55)] for s in (-1, 1)])
    for s, q in zip((-1, 1), p):
        kit.add(q, [(0, 1, 2)] if s > 0 else [(0, 2, 1)], q[:, [2, 1]], tint=CREAM, age=0.45)
    def stump(S, C):
        return 0.50 - S - 0.10 * noise(np.stack([S * 4, C * 2], -1), 0.8, 64, 3)
    blade(kit, (0.35, 2.45, 3.9), (4.5, 2.62, 4.5), (2.1, 1.15), Y, whole, 62, ember(0.62, 0.64))
    blade(kit, (-0.35, 2.45, 3.9), (-4.5, 2.62, 4.5), (2.1, 1.15), Y, stump, 63, ember(0.62, 0.64))
    kit.rod((0, 1.05, 0.9), (0, 1.35, 2.2), 1.05)
    kit.rod((0, 1.7, 2.6), (0, 2.1, 5.2), 0.75)
    kit.solid((0, 4.5, 4.7), (0.03, 1.6, 0.7), 0.08)
    kit.solid((2.4, 2.53, 5.0), (1.7, 0.02, 0.5), 0.08)


def paint_tail(w, u, v):
    band = smooth(0.03, 0, np.abs(v - 1.02 - 0.16 * w) - 0.15) * smooth(5.2, 4.8, w)
    return mix(np.broadcast_to(CREAM, (*np.shape(v), 3)), EMBER, band[..., None])


# Trees -----------------------------------------------------------------------

def mossy(kit, points, line, seed, up=0.25, most=1.0):
    """Recolour the last shape: moss on what looks up and to the north."""
    block = kit.open["blocks"][-1]
    n = block["n"]
    m = smooth(0.55, 1.0, n[:, 1] * 0.75 - n[:, 2] * 0.35 + up + 0.55 * noise(block["p"], 0.8, seed, 3)) * most
    block["tint"] = mix(block["tint"], MOSS, m[:, None])
    block["age"] = mix(block["age"], 1.0, m)


def trunk(kit, path, radius, seed, moss=0.3, old=0.4, sides=12, bend=0.03):
    first = len(kit.open["blocks"])
    kit.use(WOOD, old, mix(BARK, GREY, old))
    limb(kit, path, radius, seed, sides, bend=bend)
    last = kit.open["blocks"][first:]
    for block in last:
        keep = kit.open["blocks"]
        kit.open["blocks"] = [block]
        mossy(kit, None, None, seed, moss)
        kit.open["blocks"] = keep


def splinters(kit, at, axis, r, seed, long=0.7):
    """A trunk that was torn and not sawn ends in long splinters, pale inside."""
    rng = np.random.default_rng(seed)
    axis = unit(axis)
    side = unit(np.cross(axis, X if abs(axis[0]) < 0.8 else Z))
    other = np.cross(axis, side)
    for k in range(9):
        a = k * 2 * np.pi / 9 + rng.normal(0, 0.2)
        out = side * np.cos(a) + other * np.sin(a)
        foot = at + out * r * 0.62 - axis * 0.15
        high = long * (0.25 + 0.75 * rng.uniform()) * (1 + 0.8 * np.cos(a - seed))
        kit.use(WOOD, 0.45, np.array((0.48, 0.39, 0.27)) * rng.uniform(0.75, 1.05))
        kit.tube([foot, foot + axis * (0.15 + high * 0.5) + out * 0.02, foot + axis * (0.15 + high) + out * rng.uniform(-0.02, 0.06)], np.array((0.36, 0.25, 0.03)) * r, 5)


def stubs(kit, a, b, r, seed, count, long=0.9):
    """What is left of branches along a trunk."""
    rng = np.random.default_rng(seed + 400)
    axis = unit(b - a)
    side = unit(np.cross(axis, X if abs(axis[0]) < 0.8 else Z))
    other = np.cross(axis, side)
    for k in range(count):
        t, angle = rng.uniform(0.25, 0.97), rng.uniform(0, 2 * np.pi)
        out = side * np.cos(angle) + other * np.sin(angle)
        p, size = mix(a, b, t) + out * r * 0.7, rng.uniform(0.35, 1.0) * long
        kit.use(WOOD, 0.8, mix(BARK, GREY, 0.7) * rng.uniform(0.7, 1))
        kit.tube([p, p + out * size * 0.5 + Y * 0.02, p + out * size - Y * 0.14 * size + axis * 0.1], (0.045 * (0.5 + size / 2), 0.03, 0.008), 5, caps=False)


def snag(kit, x, z, high, r, tilt, seed, fallen=None):
    """A tree that broke. Fallen gives the place where its top came down, which still hangs on the stump."""
    foot = np.array((x, float(ground(x, z)), z))
    top = foot + (tilt[0] * high, high, tilt[1] * high)
    line = [foot - (0, 0.4, 0), mix(foot, top, 0.08), mix(foot, top, 0.5), top]
    trunk(kit, line, (r * 1.55, r * 1.12, r * 0.92, r * 0.78), seed, 0.30)
    splinters(kit, top, top - foot, r * 0.78, seed)
    if high > 2.5:
        stubs(kit, foot, top, r * 0.85, seed, int(2 + high * 2), 1.5)
    for k in range(5):
        # Roots that grip the ground.
        a = seed + k * 1.26
        out = np.array((np.cos(a), 0, np.sin(a)))
        q = np.array([foot + out * r * 0.7 + (0, 0.32, 0), foot + out * r * 1.9 + (0, 0.05, 0), foot + out * r * 3.4])
        q[1:, 1] = ground(q[1:, 0], q[1:, 2]) + (0.04, -0.12)
        trunk(kit, q, (r * 0.5, r * 0.34, r * 0.12), seed + 20 + k, 0.45, sides=6)
    kit.rod(foot + (0, 0.2, 0), top - (0, 0.1, 0), r)
    if fallen is not None:
        hung(kit, top - (0, 0.15, 0), fallen, r * 0.74, seed + 50)


def hung(kit, a, place, r, seed, moss=0.35):
    """A trunk from a point in the air to one on the ground, with dead branches."""
    b = np.array((place[0], float(ground(*place)) + 0.05, place[1]))
    b = b + unit(b - a) * 0.5
    trunk(kit, [a, mix(a, b, 0.5) - (0, 0.22, 0), b], (r, r * 0.66, r * 0.22), seed, moss)
    stubs(kit, a, b, r * 0.5, seed, 26, 1.7)
    kit.rod(a, mix(a, b, 0.85), r * 0.7)


def lying(kit, a, b, r, seed, moss=0.45, solid=True, branches=5):
    """A fallen trunk, sunk a little into the ground."""
    n = 6
    t = np.linspace(0, 1, n)
    x, z = mix(a[0], b[0], t), mix(a[1], b[1], t)
    y = np.polyval(np.polyfit(t, ground(x, z), 1), t) + r * 0.55
    line = np.stack([x, y, z], 1)
    trunk(kit, line, mix(r, r * 0.6, t), seed, moss)
    axis = line[-1] - line[0]
    splinters(kit, line[0], -axis, r, seed, 0.5)
    stubs(kit, line[0], line[-1], r * 0.8, seed, branches, 0.8)
    if solid:
        kit.rod(line[0], line[-1], r * 0.85)


def hop(k):
    """A trunk across the way up, with the soil and moss of many years against it."""
    along, lie, high = LOGS[k]
    x = np.linspace(WAY - 2.6, WAY + 2.6, 9)
    z = along + np.tan(lie) * (x - WAY)
    fit = np.polyfit(x, ground(x, z), 1)
    uneven = lambda x_, salt: noise(np.stack([np.asarray(x_, "f8"), 0 * np.asarray(x_, "f8") + k], -1), 1.9, 240 + salt, 2)
    crown = lambda x_: np.polyval(fit, x_) + high + 0.035 * uneven(x_, 0)
    thick = lambda x_: TRUNK * (1 + 0.09 * uneven(x_, 1))

    def away(x_, z_):
        return (z_ - along - np.tan(lie) * (x_ - WAY)) * np.cos(lie)

    def bank(x_, z_):
        share = np.clip(1 - np.abs(away(x_, z_)) / BANK, 0, 1)
        return ground(x_, z_) + HEAP * high * share ** 1.5 - 0.08 * smooth(0.15, 0, share)

    def top(x_, z_):
        r = thick(x_)
        log = crown(x_) - r + np.sqrt(np.maximum(0, r ** 2 - away(x_, z_) ** 2))
        return np.maximum(bank(x_, z_), np.where(np.abs(away(x_, z_)) < r, log, -99))

    return top, bank, crown, thick


def logs(kit):
    for k, (along, lie, high) in enumerate(LOGS):
        top, bank, crown, thick = hop(k)
        half = 2.6
        deck(kit, f"log {k + 1}", top, [(WAY, z, half) for z in np.linspace(along - BANK - 0.55, along + BANK + 0.55, 11)])
        x = np.linspace(WAY - 5.2 + 0.4 * k, WAY + 4.4 - 0.5 * k, 60)
        a = np.linspace(0, 2 * np.pi, 21)
        r = thick(x)[:, None] * (1 + 0.02 * noise(np.stack(np.broadcast_arrays(x[:, None], np.cos(a) * 0.3, np.sin(a) * 0.3), -1), 0.5, 200 + k, 2))
        r[:, -1] = r[:, 0]
        flow = unit((1, 0, np.tan(lie)))
        out = unit(np.cross(flow, Y))
        centre = np.stack([x, crown(x) - thick(x), along + np.tan(lie) * (x - WAY)], -1)
        p = centre[:, None] + (out * np.cos(a)[:, None] + Y * np.sin(a)[:, None])[None] * r[..., None]
        kit.use(WOOD, 0.5, mix(BARK, GREY, 0.4))
        f = grid(60, 21)
        if (lean(p.reshape(-1, 3), f).reshape(p.shape) * (p - centre[:, None])).sum() < 0:
            f = f[:, ::-1]
        p, n, wrap = p.reshape(-1, 3), lean(p.reshape(-1, 3), f), np.stack(np.broadcast_arrays(a[None] * TRUNK, x[:, None]), -1)
        # Only its back carries wheels.
        back = (n[f][:, :, 1] > 0.75).all(1)
        for name, some in (("deck_log", f[back]), ("log", f[~back])):
            kit.part(name, 320)
            kit.add(p, some, wrap, n)
            mossy(kit, None, None, 210 + k, 0.25 - 0.1 * (k % 2))
            # Wheels have worn the moss off its middle.
            block = kit.open["blocks"][-1]
            bare = smooth(1.5, 0.7, np.abs(block["p"][:, 0] - WAY) + 0.4 * noise(block["p"], 0.5, 220 + k, 2)) * smooth(0.2, 0.7, block["n"][:, 1])
            block["tint"] = mix(block["tint"], np.array((0.27, 0.22, 0.165)), bare[:, None])
        kit.part("stumps", 320)
        for i, e in ((0, -1), (-1, 1)):
            splinters(kit, centre[i], flow * e, TRUNK, 230 + 2 * k + i, 0.45)
        # Beyond the way it is a thing to run into.
        for a_, b_ in ((x[0], WAY - 3.1), (WAY + 3.1, x[-1])):
            if b_ - a_ > 0.5:
                e = [np.array((v, crown(v) - TRUNK, along + np.tan(lie) * (v - WAY))) for v in (a_, b_)]
                kit.rod(e[0], e[1], TRUNK * 0.9)
        kit.part("deck_bank", 160, RIGID, SOFT)
        kit.use(SAND, 1.0, (1, 1, 1))
        x, d = np.meshgrid(np.linspace(WAY - 5.0 + 0.4 * k, WAY + 4.2 - 0.5 * k, 46), np.linspace(-BANK, BANK, 23), indexing="ij")
        z = along + np.tan(lie) * (x - WAY) + d / np.cos(lie)
        ends = np.minimum(1, 1.6 * np.minimum(x - x[0, 0], x[-1, 0] - x))
        p = np.stack([x, bank(x, z) + 0.004, z], -1)
        kit.add(p, grid(46, 23) if lean(p.reshape(-1, 3), grid(46, 23))[:, 1].sum() > 0 else grid(46, 23)[:, ::-1], np.stack([x, z], -1),
                age=(np.clip(1 - np.abs(d) / BANK, 0, 1) ** 0.55 * ends).reshape(-1, 1), light=0.9)


def cut(z):
    """How high above the ground the plane went through the trees."""
    return np.interp(z, (-106, -92, -78, -62, -46, -26, -6), (12.0, 8.6, 5.6, 3.2, 1.7, 1.1, 0.7))


# Broken trees: across, along, thickness, and for some the place where the top came down.
SNAGS = [(-10.0, -103, 0.30, None), (0.6, -101, 0.27, None), (-9.2, -93, 0.27, None), (1.4, -92, 0.31, None), (13.0, -86, 0.28, None),
         (-10.8, -85, 0.29, None), (1.0, -81, 0.24, None), (13.8, -77, 0.30, None), (-9.4, -75, 0.28, (-11.5, -65.5)), (1.8, -70, 0.30, (1.4, -59.5)), (-12.6, -69, 0.25, None),
         (12.8, -67, 0.27, (14.4, -56.5)), (-9.9, -60, 0.31, None), (12.6, -54, 0.30, None), (0.8, -56, 0.25, None), (-13.2, -53, 0.30, None),
         (-9.8, -45, 0.31, None), (12.4, -44, 0.28, None), (-9.0, -35, 0.27, None), (13.2, -29, 0.30, None), (-9.6, -12, 0.26, None)]


# The one that holds the tip of the wing.
PERCH = 5


def snapped(k):
    """How high a tree broke."""
    x, z, *_ = SNAGS[k]
    return float(cut(z)) * np.random.default_rng(600 + k).uniform(0.8, 1.15) + max(0.0, abs(x - 1.5) - 8.5) * 0.35


def trees(kit):
    kit.part("snags", 0, chunk=24)
    for k, (x, z, r, fallen) in enumerate(SNAGS):
        tilt = np.random.default_rng(900 + k).normal(0, 0.05, 2) + (0, 0.05)
        snag(kit, x, z, snapped(k), r, tilt * (k != PERCH), 620 + k, fallen)
    # Trunks that lie as they fell, all about the same way.
    for k, (a, b, r) in enumerate((((-8.3, -99), (-10.5, -88.5), 0.24), ((1.9, -89), (1.2, -82.5), 0.25), ((-8.6, -58), (-12.0, -48), 0.27), ((11.9, -83), (15.6, -74), 0.24), ((0.2, -47), (1.9, -39), 0.22), ((12.0, -52), (15.0, -42), 0.26), ((-8.6, -43), (-7.8, -34), 0.23))):
        lying(kit, a, b, r, 660 + k)
    # The dead pine that the tail came to rest against, and one below the right wing.
    snag(kit, -14.3, -18.6, 10.5, 0.36, (0.03, 0.02), 690)
    snag(kit, -12.6, 3.4, 2.5, 0.30, (-0.05, 0.08), 691)


# What fell out ------------------------------------------------------------------

def crate(kit, x, z, size, yaw, tip=(0, 0), sunk=0.12, broken=False):
    wide, high, deep = size
    y = float(ground(x, z)) + high / 2 - sunk
    with kit.at((x, y, z), turned(Z, tip[0]) @ turned(X, tip[1]) @ turned(Y, yaw)):
        for axis, out in ((0, X), (0, -X), (2, Z), (2, -Z), (1, Y)):
            if broken and out[0] + out[1] > 0.5:
                continue
            long, n = (deep if axis == 0 else wide), 5
            for i in range(n):
                off = (i + 0.5) / n - 0.5
                kit.use(WOOD, kit.rng.uniform(0.75, 1), mix(GREY * 0.85, MOSS * 0.8, 0.5 * kit.rng.uniform()) * kit.rng.uniform(0.7, 1))
                if axis == 1:
                    kit.box((0, high / 2, off * deep), (wide, 0.02, deep / n - 0.01), bevel=0.004)
                elif axis == 0:
                    kit.box((out[0] * wide / 2, off * high, 0), (0.02, high / n - 0.01, long), bevel=0.004)
                else:
                    kit.box((0, off * high, out[2] * deep / 2), (long, high / n - 0.01, 0.02), bevel=0.004)
            for e in (-1, 1):
                kit.use(WOOD, 0.9, GREY * 0.6)
                if axis == 0:
                    kit.box((out[0] * (wide / 2 + 0.015), 0, e * (deep / 2 - 0.05)), (0.025, high, 0.09), bevel=0.004)
                elif axis == 2:
                    kit.box((e * (wide / 2 - 0.05), 0, out[2] * (deep / 2 + 0.015)), (0.09, high, 0.025), bevel=0.004)
        kit.solid((0, 0, 0), (wide / 2 - 0.08, high / 2 - 0.08, deep / 2 - 0.08), 0.1)


def drum(kit, x, z, tip, tint):
    kit.use(PAINT, 0.9, tint)
    with kit.at((x, float(ground(x, z)) + (0.36 if not tip else 0.20), z), turned(Y, x) @ turned(X, tip)):
        kit.lathe([(0, -0.44), (0.29, -0.44), (0.30, -0.42), (0.29, -0.40), (0.29, -0.14), (0.305, -0.12), (0.29, -0.10), (0.29, 0.14), (0.305, 0.16), (0.29, 0.18), (0.29, 0.42), (0.30, 0.44), (0, 0.42)], 18)
        kit.solid((0, 0, 0), (0.1, 0.25, 0.1), 0.19)


def scrap(kit, x, z, wide, long, yaw, seed, tint=CREAM):
    """A torn sheet of skin, bent and half grown in."""
    u, v = np.meshgrid(np.linspace(-1, 1, 15), np.linspace(-1, 1, 15), indexing="ij")
    q = np.stack([u * wide, v * long], -1)
    keep = 1 - np.maximum(np.abs(u), np.abs(v)) - 0.16 * (1 + noise(q, 0.6, seed, 3))
    bend = 0.20 * u * u * wide + 0.07 * noise(q, 0.7, seed + 1, 2) + 0.10 * v * long * np.cos(seed)
    c, s = np.cos(yaw), np.sin(yaw)
    X_, Z_ = x + c * u * wide + s * v * long, z - s * u * wide + c * v * long
    p = np.stack([X_, ground(X_, Z_) + bend + 0.02, Z_], -1)
    kit.use(ALLOY)
    sheet(kit, p, keep, 0.006, q, p - Y, tint=np.broadcast_to(tint, (*u.shape, 3)), age=np.clip(0.6 + 0.3 * noise(q, 0.8, seed + 2, 2), 0, 1))


def wheel(kit, x, z):
    """A main wheel with a piece of its leg."""
    with kit.at((x, float(ground(x, z)) + 0.22, z), turned(Z, 1.15) @ turned(Y, 0.7)):
        kit.use(PAINT, 0.15, BLACK * 1.5)
        kit.lathe([(0.27, -0.14), (0.42, -0.17), (0.54, -0.12), (0.57, 0), (0.54, 0.12), (0.42, 0.17), (0.27, 0.14)], 26, crease=70)
        kit.use(ALLOY, 0.6, CREAM * 0.8)
        kit.lathe([(0.0, 0.05), (0.10, 0.07), (0.20, 0.02), (0.28, 0.12)][::-1], 20)
        kit.lathe([(0.0, -0.05), (0.10, -0.07), (0.20, -0.02), (0.28, -0.12)], 20)
        kit.use(STEEL, 0.6)
        kit.tube([(0, 0.02, 0), (0, 0.45, 0.04), (0.55, 0.62, 0.1)], 0.06, 8)
        kit.solid((0, 0, 0), (0.25, 0.02, 0.25), 0.16)


def leavings(kit):
    kit.part("load", 220)
    crate(kit, -1.9, 15.2, (1.1, 0.85, 0.9), 0.4, (0.10, -0.06))
    crate(kit, -3.0, 18.3, (0.9, 0.7, 0.9), 1.1, (-0.16, 0.22), 0.2)
    crate(kit, 5.0, 12.2, (1.0, 0.8, 1.2), -0.5, (0.05, 0.12), 0.18, True)
    crate(kit, 11.9, 20.0, (0.9, 0.7, 0.8), 0.9, (0.3, 0.1), 0.15)
    for x, z, tip in ((12.9, 18.6, 1.5), (4.2, 15.4, 1.45), (-6.1, -9.8, 0.25)):
        drum(kit, x, z, tip, EMBER * 0.5 if x > 5 else PRIMER)
    wheel(kit, 1.2, -36.5)
    for k, (x, z, wide, long, yaw) in enumerate(((-8.0, -88, 0.5, 0.8, 0.4), (1.3, -101, 0.45, 0.6, 1.2), (11.5, -78, 0.6, 1.0, 2.0), (1.0, -57.5, 0.7, 1.1, 0.3), (-7.9, -53, 0.6, 0.9, 2.6), (2.5, -28.5, 0.8, 1.2, 0.8),
                                                 (-6.6, -31, 0.5, 0.8, 1.9), (5.0, -14.5, 0.6, 0.9, 0.2), (-5.2, -12.5, 0.9, 1.2, 2.3), (12.8, -36, 0.7, 1.0, 1.0), (4.4, 7.4, 0.5, 0.9, 1.5), (-9.2, 9.8, 0.8, 1.2, 0.5))):
        scrap(kit, x, z, wide, long, yaw, 800 + 4 * k, (CREAM, EMBER, BARE)[k % 3])


def main():
    kit = Kit("plane", 37)
    floors(kit)
    with kit.at((0, SUNK, 0), HULL):
        hull(kit)
        hull_solids(kit)
        kit.part("wings", chunk=14)
        hung_wing(kit)
        carry(kit)
    lost_wing(kit)
    lost_tip(kit)
    swallowed(kit)
    # The nose broke off last and lies turned aside.
    x, z = -3.75, 9.3
    with kit.at((x, float(ground(x, z)) + 0.42, z), turned(Z, 0.10) @ turned(X, -0.04) @ turned(Y, -0.46)):
        nose(kit)
    # The tail broke off first, rolled, and leans on a tree with its end in the air.
    x, z = -7.4, -20.6
    with kit.at((x, float(ground(x, z)) + 0.15, z), turned(Z, 0.16) @ turned(X, -0.50) @ turned(Y, -1.72)):
        tail(kit)
    trees(kit)
    logs(kit)
    leavings(kit)
    # The hill takes light away and gives some back.
    x, z = np.meshgrid(np.arange(-46.0, 48, 2), np.arange(-124.0, 52, 2), indexing="ij")
    top, faces = np.stack([x, ground(x, z) - 0.06, z], -1).reshape(-1, 3), grid(*x.shape)
    if lean(top, faces)[:, 1].sum() < 0:
        faces = faces[:, ::-1]
    kit.bake(floor=-60, ground=0.16, extra=(top, faces), albedo=0.15)
    kit.write()


if __name__ == "__main__":
    main()
