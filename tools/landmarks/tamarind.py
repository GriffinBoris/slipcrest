"""The Tamarind, a freighter that the dunes have walked over, and the sand around her.

Run python3 tools/landmarks/tamarind.py. +Z is the bow, +X her left side and Y = 0 the
firm ground at the anchor, between her halves. She points the way the trade wind blows.
She broke her back: the bow half climbs out of the sand, the stern half has settled the
other way. Machines ride up the drifts onto her decks, jump from half to half and off the
bow, and go through the hold.

The sand lies in one of three ways, in her left lee, in her right lee or between the
halves. assets/landmarks/drifts.bin holds all three, for src/simulation/terrain/Drifts.cs.
"""
from tunnel import *

FIXED_END = 3
BEAM, DEEP = 7.5, 8.0
# The picture of the sand: metres from corner to middle, its middle and its step.
REACH, MIDDLE, STEP = (40.0, 80.0), (0.0, 16.0), 0.5


class Half:
    """One half of the ship. In its frame the deck lies at Y = 0 along the side, and its
    broken end is at Z = 0."""

    def __init__(self, origin, pitch, roll, yaw):
        self.origin = np.asarray(origin, "f8")
        self.turn = turned(Z, np.radians(roll)) @ turned(X, np.radians(pitch)) @ turned(Y, np.radians(yaw))

    def out(self, p):
        return self.origin + np.asarray(p, "f8") @ self.turn

    def into(self, x, z, y=1.0):
        """Where points at a height stand in the frame, as they lie across and along."""
        q = (np.stack(np.broadcast_arrays(np.asarray(x, "f8"), y, z), -1) - self.origin) @ self.turn.T
        return q[..., 0], q[..., 2]


AFT, FORE = Half((0, 3.1, -3.3), 2.8, 0.8, -2), Half((0.8, 2.6, 2.4), -5.7, -1.0, 5)
STERN, BOW = -45.5, 41.5


def ends(half, deep):
    """Where stem or stern stands at a depth below the deck."""
    d = np.clip(np.asarray(deep, "f8") / DEEP, 0, 1)
    if half is FORE:
        return BOW - 4.6 * d ** 0.8
    return mix(STERN, STERN + 2.0, smooth(0, 0.5, d)) + 6.5 * smooth(0.52, 0.74, d)


def wide(half, w, deep=0.0):
    """Half the breadth of the hull at a distance along it and a depth below the deck."""
    w, deep = np.broadcast_arrays(np.asarray(w, "f8"), np.asarray(deep, "f8"))
    d, end = np.clip(deep / DEEP, 0, 1), ends(half, deep)
    if half is FORE:
        # The stem rakes forward and the sides flare out above it.
        start, power, blunt = 21 - 7 * d, 2.7 - 1.1 * d, mix(0.85, 1.0, d)
    else:
        # A round stern that is cut away above the screw.
        start, power, blunt = mix(-33, -24, d), mix(2.4, 1.7, d), mix(0.5, 1.0, smooth(0, 0.7, d))
    full = np.clip(1 - np.clip((w - start) / (end - start), 0, 1) ** power, 0, 1) ** blunt
    bilge = np.clip((d - 0.84) / 0.16, 0, 1)
    return BEAM * full * (1 - 0.16 * (1 - np.sqrt(1 - 0.999 * bilge ** 2)))


def sheer(half, w):
    """How far the deck rises over the line along its side."""
    w = np.asarray(w, "f8")
    if half is FORE:
        return 1.35 * np.clip(w / BOW, 0, 1) ** 2
    # The torn edge is bent up and throws whoever rides over it.
    return 0.85 * np.clip(1 + w / 6.0, 0, 1) ** 2 + 0.7 * np.clip((w + 25) / (STERN + 25), 0, 1) ** 2


def deck(half, x, z):
    """The height of a deck at points in plan."""
    y = 4.0
    for _ in range(4):
        v, w = half.into(x, z, y)
        y = half.out(np.stack([v, sheer(half, w), w], -1))[..., 1]
    return y


# The hold of the stern half: the wall between it and the double side, its after end, the
# hatch over it and the breaches in both sides.
WALL, AFTER = 6.0, -26.5
HATCH = (-12.8, -3.9, 3.0)
BREACH, NOTCH = (-24.6, -15.6), 3.1
# How far below the planks the underside of a deck stops what comes from the hold.
CEILING = 0.78


# The sand -----------------------------------------------------------------

def soft(a, b, k=0.35):
    """The greater of two heights with a round valley between them."""
    h = np.clip(0.5 + 0.5 * (a - b) / k, 0, 1)
    return mix(b, a, h) + k * h * (1 - h)


def toe(h, high=0.7, least=0.1):
    """The same heap with a foot that runs out almost level. Where it ended at a slope, a
    low light would draw a line around it."""
    t = np.maximum(h, 0)
    return np.where(h > 0, np.where(t < high, t * (least + (1 - least) * t / (2 * high)), t - 0.5 * high * (1 - least)), least * h)


def landing(x):
    """Metres below the deck's tip of the lee dune ahead of the bow. Whoever leaves the
    deck at any pace meets it about equally hard."""
    grade, blow = 0.163, 5.2
    xs, ys = [4.0], [-1.25]
    while xs[-1] < 60:
        at, y = xs[-1], ys[-1]
        pace = np.sqrt(4.905 * at * at * (1 + grade ** 2) / max(0.05, grade * at - y))
        ys.append(y + 0.1 * np.clip(-grade + 2 * y / at + blow / pace, -0.46, -0.11))
        xs.append(at + 0.1)
    return np.interp(x, [0, 1.5, *xs], [-1.2, -1.05, *ys])


def heap(x, z, crest, grade, flat=1.2):
    """A drift below a crest of (x, z, height): level for a few metres and then as steep as the grade."""
    crest = np.asarray(crest, "f8")
    out = np.full(np.shape(x), -9.0)
    for p, q in zip(crest[:-1], crest[1:]):
        for t in np.linspace(0, 1, max(2, int(np.hypot(*(q - p)[:2]) / 0.5)), endpoint=False):
            cx, cz, top = mix(p, q, t)
            out = np.maximum(out, top - grade * np.maximum(0, np.hypot(x - cx, z - cz) - flat))
    return out


def smoothed(h, reach):
    k = np.arange(-int(3 * reach / STEP), int(3 * reach / STEP) + 1) * STEP
    k = np.exp(-0.5 * (k / reach) ** 2)
    k /= k.sum()
    for axis in (0, 1):
        pad = [(len(k) // 2,) * 2 if i == axis else (0, 0) for i in (0, 1)]
        h = np.apply_along_axis(lambda a: np.convolve(a, k, "valid"), axis, np.pad(h, pad, "edge"))
    return h


def along(half, side, w, over=0.0, out=0.3):
    """A point of a crest that lies against the hull, so much over the edge of the deck."""
    x, y, z = half.out((side * (wide(half, w) + out), sheer(half, w), w))
    return x, z, y + over


def sand(way):
    """Heights of the sand over the firm ground, for a lee on the left (0), on the right (1)
    or between the halves (2)."""
    n, m = (int(2 * r / STEP) for r in REACH)
    x, z = np.meshgrid(MIDDLE[0] - REACH[0] + STEP * (np.arange(n) + 0.5), MIDDLE[1] - REACH[1] + STEP * (np.arange(m) + 0.5))
    q = np.stack([x, z], -1)
    av, aw = AFT.into(x, z)
    fv, fw = FORE.into(x, z)
    onto_a, onto_f = deck(AFT, x, z), deck(FORE, x, z)
    # Metres inside each hull, by its sides and by its ends.
    in_a = np.minimum(wide(AFT, aw, 3.5) - np.abs(av), np.minimum(-aw, aw - STERN))
    in_f = np.minimum(wide(FORE, fw, 3.0) - np.abs(fv), np.minimum(fw, BOW - fw))
    # Nothing that the wind has made runs straight, except where it lies against the hull.
    loose = smooth(1, 9, np.maximum(-in_a, 0)) * smooth(1, 9, np.maximum(-in_f, 0))
    bx, bz = x + 2.6 * loose * noise(q, 13, 5, 2), z + 2.6 * loose * noise(q, 13, 6, 2)
    h = 0.22 * noise(q, 14, 7, 2) * loose
    drifts = []
    for side in (1, -1):
        A, F = (lambda w, over=0.0: along(AFT, side, w, over)), (lambda w, over=0.0: along(FORE, side, w, over))
        B = lambda w: along(AFT, side, w, 0, 1.5)[:2]
        if way == (0 if side > 0 else 1):
            # In her lee the sand climbs from the stern to the deck, dips before the gap and lies against the bow.
            drifts.append(([(*B(-37), -0.2), (*B(-24), 2.1), (*B(-12), A(-12, 0.12)[2]), (*B(-3), A(-3, 0.12)[2]), (side * 9.5, 0, 1.5), F(3.5, 0.10), F(10, 0.12), (*F(24)[:2], 1.2)], 0.335, 2.9))
        elif side < 0:
            # Her right shoulder is never bare, so there is always a way up.
            drifts.append(([F(5.5, 0.10), F(12, 0.12), (*F(24)[:2], 1.0)], 0.335, 1.8))
            drifts.append(([(*A(-20)[:2], 0.0), (*A(-10)[:2], 1.0), (*A(-4)[:2], 0.5)], 0.2))
        else:
            drifts.append(([(*F(5)[:2], 1.9), (*F(14)[:2], 2.5), (*F(25)[:2], 1.0)], 0.235))
            drifts.append(([(*A(-20)[:2], 0.0), (*A(-10)[:2], 1.0), (*A(-4)[:2], 0.5)], 0.2))
    # The long dune in the lee of the bow.
    tip = FORE.out((0, sheer(FORE, BOW), BOW))
    ahead = unit(FORE.turn[2] * (1, 0, 1))
    far = np.linspace(0, 47, 48)
    line = tip + (far + 0.3)[:, None] * ahead + (1.5 * np.sin(far * 0.09) * smooth(8, 30, far))[:, None] * (ahead[2], 0, -ahead[0])
    drifts.append((np.column_stack([line[:, 0], line[:, 2], tip[1] + landing(far)]), 0.30))
    for crest, grade, *broad in drifts:
        pile = heap(bx, bz, crest, grade, *(broad or [4.2 if grade == 0.30 else 1.3]))
        if grade == 0.30:
            # The wind comes round the bow on both sides and keeps its foot free.
            pile = np.minimum(pile, tip[1] - 1.05 + 0.5 * (fw - BOW))
        h = soft(h, pile, 0.5)
    # Her stern has settled into the sand, and the wind has dug a shallow ring around it.
    d = np.hypot(np.maximum(np.abs(av) - 3.5, 0), np.maximum(STERN + 4 - aw, 0))
    ring = smooth(-26, -40, aw)
    h = h + ring * (0.75 * np.exp(-(d / 5.0) ** 2) + (0.7 + 0.5 * noise(q, 12, 8)) * np.exp(-((d - 11.5) / 3.8) ** 2))
    # It has along every side that is bare, too.
    off = np.minimum(np.maximum(-in_a, 0), np.maximum(-in_f, 0))
    h = h - 0.55 * smooth(1.2, 0.3, h) * np.exp(-((off - 0.5) / 2.4) ** 2) * smooth(-48, -40, z) * smooth(44, 34, z)
    h = smoothed(h, 0.9)
    # Between the halves it lies low, or reaches from deck to deck.
    between = smooth(-3.2, 0.2, aw) * smooth(3.0, -0.2, fw)
    if way == 2:
        # A slope from the hold up to the foredeck. It keeps clear of the deck over the mouth.
        fill = mix(-0.1, onto_f - 0.06, np.clip(aw / np.maximum(aw - fw, 0.1), 0, 1))
        fill = fill - 0.335 * np.maximum(0, np.abs(x - 0.4 + 0.8 * noise(q, 9, 3)) - 6.6) - 0.3 * np.maximum(0, np.maximum(-3.3 - z, z - 3.0) * smooth(7, 9, np.abs(x)))
        h = soft(h, np.where(np.abs(x) > 7.4, heap(bx, bz, [(-6.0, 1.4, 2.1), (6.0, 1.4, 2.1)], 0.335, 2.2), -9), 0.5)
        h = mix(h, soft(fill, h, 0.4), between)
    else:
        h = mix(h, np.minimum(h, -0.8 + np.maximum(0, 0.42 * (np.abs(x) - 2.5))), between)
    # In the hold it lies level but for a heap below the hatch and what slides in.
    inner = -1.0 + 0.16 * noise(q, 7, 4, 2) + 1.75 * np.exp(-(np.hypot(av, aw + 8.4) / 3.4) ** 2)
    inner = soft(inner, np.where(way == 2, -0.1, -0.75) - 0.455 * np.maximum(0, -aw), 0.4)
    for side in (1, -1):
        foot = AFT.out(np.stack([np.full(m, side * (BEAM + 0.3)), np.zeros(m), z[:, 0] + 3.3], -1))[:, 0]
        sill = h[np.arange(m), np.clip(np.searchsorted(x[0], foot), 0, n - 1)][:, None]
        beside = np.maximum(0, np.maximum(BREACH[0] + 0.7 - aw, aw - BREACH[1] + 0.7))
        slid = sill - 0.56 * np.hypot(np.maximum(0, BEAM - side * av), 1.6 * beside)
        # Under the deck around the breach it stays low.
        out = np.minimum(side * av - NOTCH - 0.4, np.minimum(aw - BREACH[0], BREACH[1] - aw) - 0.3)
        inner = soft(inner, np.minimum(slid, 0.45 + 1.1 * np.maximum(0, out)), 0.4)
    hold = (aw > AFTER - 1.5) & (aw < 0)
    breach = (aw > BREACH[0] + 0.5) & (aw < BREACH[1] - 0.5)
    step = np.where(breach, smooth(-0.2, 0.3, in_a), smooth(0.45, 1.05, wide(AFT, aw, 3.5) - np.abs(av)))
    within = np.where(hold & (in_a > -1), step * np.where(aw > -0.3, smooth(0.0, -0.3, aw), 1), 0)
    # Nobody sees what lies in the closed parts.
    h = mix(h, np.minimum(onto_a - 1.1, 1.0), np.where(hold, 0, smooth(0.75, 1.6, in_a)))
    h = mix(h, np.minimum(inner, onto_a - 0.9 + 1.2 * smooth(-1.5, 0, aw)), within)
    # On the bow half it blows over the deck and lies deep over the hatch. It runs out at a
    # slope, so that its border is where the foot of a thing is dusted and never a cut.
    hump = toe(1.35 * (1 - np.abs((fv + 1.5) / 5.3) ** 2.2 - np.abs((fw - 14.8) / 8.4) ** 2.2) + 0.16 * noise(q, 3.4, 2, 2))
    blown = 0.12 - 0.13 * near(h > onto_f - 0.5, in_f) + 0.08 * noise(q, 3.1, 9, 2)
    h = mix(h, onto_f + np.maximum(soft(hump, blown, 0.25), -0.75), smooth(0.05, 1.3, in_f) * (fw > 0.6))
    return np.clip(h * edge(x, z), -3.9, 11.9)


def near(lap, inside):
    """Metres across the deck from where the sand outside has climbed over its side."""
    far = np.where(lap & (inside < 0.3), 0, 9.0)
    for _ in range(12):
        for shift, step in (((0, 1), 1), ((1, 0), 1), ((1, 1), 1.414), ((1, -1), 1.414)):
            for sign in (1, -1):
                far = np.minimum(far, np.roll(far, (sign * shift[0], sign * shift[1]), (0, 1)) + step * STEP)
    return smoothed(far, 0.7)


def edge(x, z):
    """Nothing is left of it at the border of the picture."""
    return smooth(0, 6, REACH[0] - 1 - np.abs(x - MIDDLE[0])) * smooth(0, 6, REACH[1] - 1 - np.abs(z - MIDDLE[1]))


def room():
    """The least height between a deck and the sand below it where that can move."""
    n, m = (int(2 * r / STEP) for r in REACH)
    x, z = np.meshgrid(MIDDLE[0] - REACH[0] + STEP * (np.arange(n) + 0.5), MIDDLE[1] - REACH[1] + STEP * (np.arange(m) + 0.5))
    v, w = AFT.into(x, z)
    under = (w > AFTER + 0.3) & (w < 0.3) & (np.abs(v) < np.where((w > BREACH[0]) & (w < BREACH[1]), NOTCH + 0.2, WALL))
    under &= ~((w > HATCH[0]) & (w < HATCH[1]) & (np.abs(v) < HATCH[2]))
    ways = np.stack([sand(k) for k in range(3)])
    moves = np.ptp(ways, 0) > 0.05
    return float((deck(AFT, x, z) - CEILING - ways.max(0))[under & moves].min())


def lay(light=None):
    """Write the three ways the sand lies in, with the share of the sky that it sees."""
    clear = room()
    assert clear > 2.4, f"sand that moves comes within {clear:.2f} m of a deck and would press a machine against it"
    ways = [np.rint((sand(k) + 4) * 4096) for k in range(3)]
    rows, columns = ways[0].shape
    light = np.ones_like(ways[0]) if light is None else light
    head = struct.pack("<iiff", columns, rows, *MIDDLE)
    (ROOT / "assets/landmarks/drifts.bin").write_bytes(head + np.stack([*ways, np.rint(light * 65535)], -1).astype("<u2").tobytes())


# The ship -----------------------------------------------------------------

GREEN, RED, CREAM = np.array((0.105, 0.215, 0.185)), np.array((0.30, 0.060, 0.038)), np.array((0.66, 0.63, 0.54))
BUFF, OXIDE, DECK = np.array((0.56, 0.33, 0.085)), np.array((0.26, 0.085, 0.050)), np.array((0.155, 0.165, 0.150))
# Where the bulwark is gone: on both sides of the break, and around the tip of the bow.
OPEN = {AFT: ((-16.0, 1.0),), FORE: ((-1.0, 15.0), (30.5, 99.0))}
# Two posts with their booms stand on each half.
POSTS = {AFT: -15.3, FORE: 21.5}


def sheet(kit, points, keep, thick, uv, toward, **how):
    """A skin whose front looks to a side."""
    n = lean(points.reshape(-1, 3), grid(*points.shape[:2])).reshape(points.shape)
    if (n @ np.asarray(toward, "f8")).sum() < 0:
        points, uv = points[:, ::-1], uv[:, ::-1]
        keep = np.broadcast_to(keep, points.shape[:2])[:, ::-1]
        how = {k: v[:, ::-1] if isinstance(v, np.ndarray) and v.ndim > 1 else v for k, v in how.items()}
    kit.skin(points, keep, thick, uv, **how)


def torn(half, w, q, seed, deep=0.9):
    """Metres from the broken end, which is ragged."""
    return np.abs(w) - deep * (0.5 + 0.5 * noise(q, 1.5, seed, 3, 0.6))


def holed(w, v, q, seed):
    """Metres outside the breach in the stern half, at a distance across."""
    middle, half = (BREACH[0] + BREACH[1]) / 2, (BREACH[1] - BREACH[0]) / 2
    return np.maximum(np.abs(w - middle) - half, NOTCH - np.abs(v)) + 0.28 * noise(q, 1.3, seed, 3, 0.6)


def shell(kit, half, side):
    """The plates of one side, from the rail to below the sand."""
    long = abs(STERN if half is AFT else BOW)
    deep = np.concatenate([np.linspace(-1.08, 0, 5), np.linspace(0.27, 7.6, 28)])
    share = np.linspace(0, 1, int(long / 0.25) + 1)
    S, D = np.meshgrid(share, deep, indexing="ij")
    w = S * ends(half, np.maximum(D, 0))
    b = wide(half, w, np.maximum(D, 0))
    q = np.stack([w * (1 if side > 0 else -1) + 90 * (half is FORE), D], -1)
    # Between the frames the sea has pressed the plates in.
    dent = 0.020 * np.sin(np.pi * np.mod(w / 0.75, 1)) ** 2 * smooth(0.2, 1.0, D) + 0.06 * np.maximum(0, noise(q, 3.6, 21) - 0.3)
    lap = 0.010 * (np.floor(D / 1.9) % 2)
    flare = np.where(D < 0, 0.05 * -D * (1 if half is AFT else smooth(20, 40, w) * 4), 0)
    x = side * np.maximum(b - dent * (D > 0) + lap + flare, 0.02)
    points = np.stack([x, sheer(half, w) * (1 - np.maximum(D, 0) / DEEP) - D, w], -1)
    y = half.out(points)[..., 1]
    keep = np.minimum(torn(half, w, q, 31 + side), y + 2.6)
    if half is AFT:
        keep = np.minimum(keep, holed(w, 9.0, q, 41 + side))
    for first, last in OPEN[half]:
        gone = np.minimum(w - first, last - w) + 0.5 * noise(q, 1.1, 12 + side, 3)
        keep = np.where(D < 0.02, np.minimum(keep, np.maximum(-gone, D + 0.06 + 0.05 * noise(q, 0.6, 5))), keep)
    # Ports along the foot of the bulwark let green water off the deck.
    port = np.maximum(np.abs(np.mod(w, 3.0) - 1.5) - 0.45, np.abs(D + 0.28) - 0.13)
    keep = np.minimum(keep, port * 1.0)
    streak = noise(np.stack([w * 1.0, D * 0.13], -1), 0.55, 24 + side, 2)
    age = 0.50 + 0.20 * noise(q, 5.0, 22, 2) + 0.10 * noise(q, 0.9, 23, 2) + 0.16 * np.maximum(0, streak) * smooth(4.5, 0.2, D) + 0.35 * smooth(1.6, 0.0, np.minimum(keep, 3))
    # Driven sand has scoured the foot of her side.
    age = age + 0.25 * smooth(1.6, 0.2, y)
    tint = np.where((D > 4.75 + 0.02 * streak)[..., None], RED, np.where(((D > 0.02) & (D < 0.34))[..., None], CREAM * 0.9, GREEN * (1 + 0.16 * noise(q, 7, 25, 2))[..., None]))
    kit.use(PAINT, 0.5)
    sheet(kit, points, keep, 0.030, np.stack([w * side, -D], -1), (side, 0, 0), tint=tint, age=np.clip(age, 0.1, 1), inner_age=np.full(age.shape, 0.9))
    # The rail on the bulwark, where there is one.
    along_ = np.arange(0, long - 0.3, 0.5) * np.sign(ends(half, 0))
    here = [not any(first - 0.4 < a < last + 0.4 for first, last in OPEN[half]) and not (half is AFT and BREACH[0] - 0.4 < a < BREACH[1] + 0.4) for a in along_]
    kit.use(PAINT, 0.55, GREEN * 0.8)
    for run in runs(along_, here):
        edge_ = np.stack([side * (wide(half, run) + 0.05 * 1.08), sheer(half, run) + 1.10, run], -1)
        kit.bar(edge_, [(-0.09, -0.03), (0.09, -0.03), (0.09, 0.03), (-0.09, 0.03)], Y)
        for a in run[::3]:
            e = np.array((side * wide(half, a), sheer(half, a), a))
            kit.bar([e + (-side * 0.45, 0, 0), e + (-side * 0.02, 0.98, 0)], [(-0.012, -0.05), (0.012, -0.05), (0.012, 0.05), (-0.012, 0.05)], (side, 0, 0))
        for a, c in zip(run[:-1:6], [*run[6::6], run[-1]]):
            p, r = (np.array((side * wide(half, k), sheer(half, k) + 0.52, k)) for k in (a, c))
            if np.linalg.norm(r - p) > 0.2:
                plank(kit, p, r, (0.05, 0.46), 0.05)


def runs(values, here):
    """The stretches where something is there."""
    out, run = [], []
    for v, h in zip(values, here):
        if h:
            run.append(v)
        elif run:
            out.append(np.array(run))
            run = []
    out += [np.array(run)] if run else []
    return [r for r in out if len(r) > 2]


def plank(kit, p, r, half, radius=0.0):
    """A solid along a line: half its width and half its height."""
    p, r = np.asarray(p, "f8"), np.asarray(r, "f8")
    long = np.linalg.norm(r - p)
    z = (r - p) / long
    x = unit(np.cross(Y, z))
    with kit.at((p + r) / 2, np.stack([x, np.cross(z, x), z])):
        kit.solid((0, 0, 0), (half[0], half[1], long / 2), radius)


def plating(kit, half):
    """The main deck on the very plane that wheels meet."""
    last = -30.5 if half is AFT else BOW - 0.1
    w = np.linspace(0, last, int(abs(last) / 0.3) + 1)
    u = np.linspace(-1, 1, 51)
    W, U = np.meshgrid(w, u, indexing="ij")
    v = U * wide(half, W)
    q = np.stack([v, W + 50], -1)
    keep = torn(half, W, q, 51, 0.7)
    if half is AFT:
        keep = np.minimum(keep, holed(W, v, q, 53))
        a, b, c = HATCH
        keep = np.minimum(keep, np.maximum(np.abs(W - (a + b) / 2) - (b - a) / 2, np.abs(v) - c))
    age = 0.78 + 0.16 * noise(q, 3, 54, 2) + 0.2 * smooth(0.8, 0, np.minimum(keep, 2))
    kit.part("deck", chunk=23)
    kit.use(PAINT, 0.8, DECK)
    sheet(kit, np.stack([v, sheer(half, W) + 0 * v, W], -1), keep, 0.0, np.stack([W, v], -1), Y, back=False, age=np.clip(age, 0, 1))
    kit.part("hull")
    kit.use(PAINT, 0.85, OXIDE)
    sheet(kit, np.stack([v, sheer(half, W) - 0.03, W], -1), keep, 0.0, np.stack([W, v], -1), -Y, back=False, age=np.clip(age, 0, 1))


def dust(kit, half):
    """What the wind has left on a deck: a veil of sand that is thick beside the drifts and
    the bulwarks and elsewhere only grains in the rust."""
    last = -30.5 if half is AFT else BOW - 0.3
    w = np.linspace(-0.3 if half is AFT else 0.3, last, int(abs(last) / 0.34) + 1)
    W, U = np.meshgrid(w, np.linspace(-1, 1, 45), indexing="ij")
    b = wide(half, W)
    v, q = U * (b - 0.02), np.stack([U * b, W + 50], -1)
    keep = torn(half, W, q, 51, 0.7)
    p = half.out(np.stack([v, sheer(half, W), W], -1))
    n, m = (int(2 * r / STEP) for r in REACH)
    at = [(p[..., 2] - MIDDLE[1] + REACH[1]) / STEP - 0.5, (p[..., 0] - MIDDLE[0] + REACH[0]) / STEP - 0.5]
    x, z = np.meshgrid(MIDDLE[0] - REACH[0] + STEP * (np.arange(n) + 0.5), MIDDLE[1] - REACH[1] + STEP * (np.arange(m) + 0.5))
    onto, lies = deck(half, x, z), np.zeros(W.shape)
    fv, fw = half.into(x, z)
    inside = wide(half, fw, 3.0) - np.abs(fv)
    for way in range(3):
        h = sand(way)
        lap = sampled(near(h > onto - 0.5, inside), at)
        lies = np.maximum(lies, np.maximum(0.95 * np.exp(-np.maximum(0, lap - 0.5) / 1.1), 0.95 * smooth(-0.5, 0.0, sampled(h - onto, at)) ** 1.5))
    corner = b - np.abs(v) + 9.0 * np.any([(W > first) & (W < last_) for first, last_ in OPEN[half]], 0)
    if half is AFT:
        first, last_, c = HATCH
        keep = np.minimum(keep, holed(W, v, q, 53))
        beside = np.maximum(np.abs(W - (first + last_) / 2) - (last_ - first) / 2, np.abs(v) - c)
        keep, corner = np.minimum(keep, beside), np.minimum(corner, beside)
    lies = np.maximum(lies, 0.78 * np.exp(-np.maximum(corner, 0) / 0.45))
    lies = lies * (0.86 + 0.3 * noise(q, 2.2, 57, 2)) + 0.20 + 0.16 * noise(q, 4.5, 58, 2)
    kit.part("dust", 170, RIGID, SOFT)
    kit.use(SAND, 1.0)
    sheet(kit, np.stack([v, sheer(half, W) + 0.012, W], -1), keep, 0.0, q, Y, back=False, age=np.clip(lies, 0, 1) * smooth(0, 0.3, keep))


def sampled(field, at):
    """A field of the picture of the sand at rows and columns between its points."""
    r, c = (np.clip(a, 0, k - 1.001) for a, k in zip(at, field.shape))
    i, j = r.astype(int), c.astype(int)
    r, c = r - i, c - j
    return mix(mix(field[i, j], field[i, j + 1], c), mix(field[i + 1, j], field[i + 1, j + 1], c), r)


def strip(kit, half, name, first, last, left, right):
    """A part of a deck to ride on, between two distances across. Right may follow the hull."""
    w = np.linspace(first, last, max(3, int(round(abs(last - first) / 1.2)) + 1))
    left, right = (np.broadcast_to(np.asarray(e(w) if callable(e) else e, "f8"), w.shape) for e in (left, right))
    mid = (left + right) / 2
    p = half.out(np.stack([mid, sheer(half, w), w], -1))
    line = np.stack([p[:, 0], p[:, 2], p[:, 1], (right - left) / 2, 0 * w, 0 * w], 1)

    def relief(way, side, plan):
        middle = plan[:, ACROSS // 2][:, None]
        return deck(half, plan[..., 0], plan[..., 1]) - deck(half, middle[..., 0], middle[..., 1])

    return Bore(kit, name, line, FIXED_END, FIXED_END, relief)


def decks(kit):
    edge_ = BEAM - 0.04
    a, b, c = HATCH
    strip(kit, AFT, "left walk", BREACH[1] + 0.25, -0.35, c + 0.1, edge_)
    strip(kit, AFT, "right walk", BREACH[1] + 0.25, -0.35, -edge_, -c - 0.1)
    strip(kit, AFT, "before the hatch", b + 0.1, -0.35, -c - 0.4, c + 0.4)
    strip(kit, AFT, "behind the hatch", -30.6, a - 0.1, -NOTCH, NOTCH)
    strip(kit, AFT, "left quarter", -30.6, BREACH[0] - 0.25, NOTCH - 0.3, edge_)
    strip(kit, AFT, "right quarter", -30.6, BREACH[0] - 0.25, -edge_, 0.3 - NOTCH)
    strip(kit, FORE, "foredeck", 0.35, BOW - 0.5, lambda w: 0.04 - wide(FORE, w), lambda w: wide(FORE, w) - 0.04)


def body(kit):
    """What machines and cameras run into: the hull below her decks, and deep enough below them that the bellies of the
    heavy machines, which reach some 0.3 m below their wheels, never rest on it."""
    top, low = -0.42, -7.0

    def block(half, first, last, left, right, above, below):
        """A box between two distances along and across that follows the sheer."""
        (p, r), n = half_points(half, first, last), 0.10
        pitch = np.arctan2(r - p, last - first)
        with kit.at(((left + right) / 2, (p + r) / 2 + (above + below) / 2, (first + last) / 2), turned(X, -pitch)):
            kit.solid((0, 0, 0), ((right - left) / 2 - n, (above - below) / 2 - n, abs(last - first) / 2 - n + 0.1), n)

    def half_points(half, first, last):
        return float(sheer(half, first)), float(sheer(half, last))

    with kit.at(AFT.origin, AFT.turn):
        a, b, c = HATCH
        for first, last in ((-15.45, -12.8), (-12.8, -8.4), (-8.4, -4.2), (-4.2, -2.2), (-2.2, -0.4)):
            for side in (-1, 1):
                block(AFT, first, last, *sorted((side * WALL, side * BEAM)), top, low)
                if last <= b or first >= b - 0.5:
                    inner = c if first >= a and last <= b + 0.5 and first < b - 0.4 else 0
                    block(AFT, first, last, *sorted((side * inner, side * (WALL + 0.2))), top, -CEILING)
        block(AFT, BREACH[0] - 0.1, BREACH[1] + 0.3, -NOTCH, NOTCH, top, -CEILING)
        block(AFT, AFTER, BREACH[0] + 0.1, -BEAM + 0.2, BEAM - 0.2, top, -CEILING)
        for side in (-1, 1):
            block(AFT, AFTER, BREACH[0], *sorted((side * WALL, side * BEAM)), top, low)
        stops = np.linspace(AFTER, STERN + 0.5, 8)
        for first, last in zip(stops[1:], stops[:-1]):
            b_ = float(wide(AFT, (first + last) / 2, 1.2))
            block(AFT, first, last, -b_, b_, top, low)
    with kit.at(FORE.origin, FORE.turn):
        stops = np.concatenate([[0.7], np.arange(4, BOW - 1, 2.6), [BOW - 0.6]])
        for first, last in zip(stops[:-1], stops[1:]):
            for above, below in ((top, -2.6), (-2.4, low)):
                b_ = float(wide(FORE, (first + last) / 2 + 0.3, -(above + below) / 2))
                if b_ > 0.35:
                    block(FORE, first, last, -b_, b_, above, below)


def hold(kit):
    """The inside of the stern half: double sides, a bulkhead and what carries the deck."""
    half = AFT
    for side in (-1, 1):
        w, y = np.meshgrid(np.linspace(0, AFTER, 107), np.linspace(0.05, -5.6, 24), indexing="ij")
        q = np.stack([w, y + 20 * side], -1)
        keep = np.minimum(torn(half, w, q, 61 + side, 1.1), holed(w, 9.0, q, 41 + side) + 0.25)
        age = np.clip(0.62 + 0.25 * noise(q, 4, 63, 2) + 0.3 * smooth(1, 0, np.minimum(keep, 2)), 0, 1)
        kit.use(PAINT, 0.7, OXIDE * 1.25)
        sheet(kit, np.stack([side * WALL + 0 * w, y + sheer(half, w) * 0.5, w], -1), keep, 0.02, np.stack([w, y], -1), (-side, 0, 0), age=age)
        # Frames stand on it, and each ends in a bracket below the deck.
        for a in np.arange(-0.9, AFTER, -0.75):
            if BREACH[0] - 0.3 < a < BREACH[1] + 0.3:
                continue
            kit.use(PAINT, kit.rng.uniform(0.5, 0.95), OXIDE)
            kit.bar([(side * (WALL - 0.09), -5.6, a), (side * (WALL - 0.09), -0.10 + sheer(half, a), a)], [(-0.012, -0.09), (0.012, -0.09), (0.012, 0.09), (-0.012, 0.09)], (side, 0, 0), caps=False)
            if round(a / 0.75) % 3 == 0:
                kit.add([(side * (WALL - 0.02), -0.1, a), (side * (WALL - 0.75), -0.1, a), (side * (WALL - 0.02), -0.95, a)], [(0, 1, 2), (0, 2, 1)], [(0, 0), (0.75, 0), (0, 0.85)])
        # Web plates close the double side at the break and at both ends of the breach.
        for a, out in ((-0.75, 1), (BREACH[1] + 0.35, -1), (BREACH[0] - 0.35, 1)):
            u, y = np.meshgrid(np.linspace(WALL, BEAM, 9), np.linspace(0.0, -6.4, 33), indexing="ij")
            keep = np.hypot(u - 6.75, (np.mod(y + 0.9, 1.8) - 0.9) * 0.72) - 0.34
            kit.use(PAINT, 0.8, OXIDE)
            sheet(kit, np.stack([side * u, y, 0 * u + a], -1), keep, 0.02, np.stack([u, y], -1), (0, 0, out))
    # A corrugated bulkhead before the engine room.
    u, y = np.meshgrid(np.linspace(-WALL, WALL, 121), np.linspace(0.3, -6, 15), indexing="ij")
    fold = np.clip(1.6 * np.sin(u * 2 * np.pi / 1.5), -1, 1) * 0.16
    kit.use(PAINT, 0.72, OXIDE * 1.1)
    sheet(kit, np.stack([u, y, AFTER + 0.2 + fold], -1), 1.0, 0.0, np.stack([u, y], -1), (0, 0, 1), back=False, age=np.clip(0.65 + 0.3 * noise(np.stack([u, y], -1), 3, 66, 2), 0, 1))
    # Beams carry the deck, and heavier ones its hatch.
    TEE = [(-0.09, -0.36), (0.09, -0.36), (0.09, -0.335), (0.012, -0.335), (0.012, 0), (-0.012, 0), (-0.012, -0.335), (-0.09, -0.335)]
    a, b, c = HATCH
    for w in np.arange(-1.5, AFTER, -1.5):
        reach = NOTCH - 0.1 if BREACH[0] < w < BREACH[1] else WALL
        kit.use(PAINT, kit.rng.uniform(0.6, 0.95), OXIDE)
        for left, right in ([(-reach, -c - 0.05), (c + 0.05, reach)] if a < w < b else [(-reach, reach)]):
            y = float(sheer(half, w)) - 0.04
            kit.bar([(left, y, w), (right, y, w)], TEE, Y)
    for x in (-c - 0.1, c + 0.1):
        w = np.arange(-1.2, AFTER, -1.5)
        kit.bar(np.stack([0 * w + x, sheer(half, w) - 0.03, w], -1), [(p * 1.2, r * 1.25) for p, r in TEE], Y)
    # Drums and crates lie where the last roll left them.
    for x, z, lean_, r in ((4.9, -11.2, 1.2, 0.29), (5.3, -12.0, 0.1, 0.29), (4.4, -12.4, 1.5, 0.29), (-5.2, -4.4, 0.2, 0.29), (-4.9, -25.7, 0.1, 0.29), (-4.2, -26.0, 1.4, 0.29), (3.6, -25.8, 0.05, 0.29)):
        kit.use(PAINT, kit.rng.uniform(0.6, 0.9), (RED, GREEN, BUFF)[int(abs(z) * 10) % 3] * 0.9)
        with kit.at((x, -4.10 + 0.05 * abs(z), z), turned(Y, x) @ turned(X, lean_)):
            kit.lathe([(0, -0.44), (r, -0.44), (r + 0.012, -0.42), (r, -0.40), (r, -0.14), (r + 0.014, -0.12), (r, -0.10), (r, 0.14), (r + 0.014, 0.16), (r, 0.18), (r, 0.42), (r + 0.012, 0.44), (r - 0.02, 0.44), (r - 0.02, 0.41), (0, 0.41)], 20)
            kit.solid((0, 0, 0), (0.1, 0.25, 0.1), 0.19)


def hatch(kit):
    """The open hatch: its coaming, a girder across it and the last of its covers."""
    a, b, c = HATCH
    kit.use(PAINT, 0.6, GREEN * 0.75)
    for x in (-c, c):
        kit.box((x, 0.42, (a + b) / 2), (0.05, 0.94, b - a + 0.1), bevel=0.01)
        kit.box((x * 1.02, 0.86, (a + b) / 2), (0.16, 0.05, b - a + 0.2), bevel=0.01)
        plank(kit, (x, 0.42, a), (x, 0.42, b), (0.06, 0.40), 0.04)
        for z in np.arange(a + 0.5, b, 1.3):
            kit.add([(x * 1.01, 0.0, z), (x * 1.13, 0.0, z), (x * 1.01, 0.82, z)], [(0, 1, 2), (0, 2, 1)], [(0, 0), (0.4, 0), (0, 0.8)])
    for z in (a, b):
        rise = float(sheer(AFT, z))
        kit.box((0, rise + 0.42, z), (2 * c, 0.94, 0.05), bevel=0.01)
        plank(kit, (-c, rise + 0.42, z), (c, rise + 0.42, z), (0.06, 0.40), 0.04)
    kit.use(PAINT, 0.9, OXIDE)
    # Two boards still lie in their place at the after end.
    for z in (a + 0.55, a + 1.55):
        kit.use(WOOD, 0.75)
        for x in np.arange(-c + 0.2, c, 0.32):
            if kit.rng.uniform() < 0.86:
                kit.box((x, 0.93, z), (0.29, 0.065, 0.98), turned(Z, kit.rng.normal(0, 0.015)), 0.008)
    kit.solid((0, 0.80, a + 1.05), (c - 0.1, 0.05, 0.95), 0.05)


def masts(kit, half):
    """Two posts with a yard between them, and the booms that worked the hatch."""
    w, fore = POSTS[half], half is FORE
    foot, high = float(sheer(half, w)), 11.5
    out = 6.55 if fore else 6.75
    kit.use(PAINT, 0.5, BUFF)
    for side in (-1, 1):
        x = side * out
        kit.tube([(x, foot - 0.2, w), (x, foot + 4, w), (x * 0.985, foot + high, w)], (0.34, 0.33, 0.22), 18)
        kit.rod((x, foot + 0.3, w), (x * 0.985, foot + high - 0.3, w), 0.30)
        for y in (1.6, high - 1.5):
            with kit.at((x, foot + y, w)):
                kit.lathe([(0.34, -0.10), (0.42, -0.10), (0.42, 0.10), (0.34, 0.10)], 18)
        # Rungs on the after side.
        for y in np.arange(0.6, high - 1, 0.42):
            kit.tube([(x - 0.17, foot + y, w - 0.30), (x - 0.17, foot + y, w - 0.42), (x + 0.17, foot + y, w - 0.42), (x + 0.17, foot + y, w - 0.30)], 0.011, 5, caps=False)
    y = foot + high - 1.5
    kit.box((0, y, w), (2 * out, 0.42, 0.34), bevel=0.03)
    kit.rod((-out, y, w), (out, y, w), 0.2)
    kit.box((0, y + 0.30, w), (2.2, 0.06, 1.1), bevel=0.01)
    if fore:
        kit.tube([(0, y, w), (0, y + 5.4, w), (0, y + 7.2, w)], (0.15, 0.10, 0.04), 12)
        kit.box((0, y + 3.9, w), (1.7, 0.07, 0.07), bevel=0.01)
        kit.use(GLASS, 1.0)
        with kit.at((0, y + 3.2, w + 0.22)):
            kit.lathe([(0, -0.16), (0.11, -0.15), (0.12, 0.12), (0, 0.18)], 12)
    # Booms: one still topped, one fallen across the deck edge.
    kit.use(PAINT, 0.6, BUFF * 0.95)
    lay_ = [((out, 1.6), (3.4, 9.3), 1)] if fore else [((-out, 1.6), (-2.2, 8.2), 1)]
    for (x, up), (tx, ty), way in lay_:
        p = np.array((x - np.sign(x) * 0.35, foot + up, w + 0.35 * way))
        e = np.array((tx, foot + ty, w + (7.6 if not fore else -7.4) * (1 if not fore else 1)))
        boom(kit, p, e)
        cable(kit, e, (x * 0.985, foot + high - 0.4, w), 0.25, 0.022)
        cable(kit, e, e - (0.1, 3.4, 0.2), 0.0, 0.016)
        with kit.at(e - (0.1, 3.6, 0.2)):
            kit.use(STEEL, 0.7)
            kit.lathe([(0, -0.22), (0.13, -0.16), (0.16, 0), (0.13, 0.16), (0, 0.22)], 12)
            kit.tube([(0, -0.2, 0), (0.02, -0.42, 0), (0.14, -0.52, 0), (0.16, -0.36, 0)], 0.028, 6)
    if fore:
        # The other one has come down along the side and sticks in the sand.
        kit.use(PAINT, 0.7, BUFF * 0.9)
        boom(kit, np.array((-7.3, foot + 1.0, w - 0.3)), np.array((-11.4, -5.2, w - 8.6)), solid=False)
    # Winches beside the posts.
    for side in (-1, 1):
        with kit.at((side * (out - 1.25), foot, w - 0.1)):
            winch(kit)


def boom(kit, p, e, solid=True):
    t = np.linspace(0, 1, 7)[:, None]
    kit.use(PAINT, 0.62, BUFF * 0.95)
    kit.tube(p + (e - p) * t, 0.10 + 0.07 * np.sin(np.pi * t[:, 0]), 12, wobble=0.0)
    if solid:
        kit.rod(p, e, 0.12)


def cable(kit, a, b, sag, r):
    a, b = np.asarray(a, "f8"), np.asarray(b, "f8")
    t = np.linspace(0, 1, 9)[:, None]
    kind, age, tint = kit.kind, kit.age, kit.tint
    kit.use(STEEL, 0.8)
    kit.tube(a + (b - a) * t - Y * sag * 4 * t * (1 - t), r, 5, caps=False)
    kit.kind, kit.age, kit.tint = kind, age, tint


def winch(kit):
    kit.use(PAINT, 0.75, GREEN * 0.8)
    kit.box((0, 0.10, 0), (1.15, 0.16, 1.1), bevel=0.02)
    for x in (-0.42, 0.42):
        kit.box((x, 0.48, 0), (0.09, 0.66, 0.72), bevel=0.02)
    kit.use(STEEL, 0.6)
    with kit.at((0, 0.55, 0), np.stack([Y, X, -Z])):
        kit.lathe([(0.34, -0.37), (0.34, -0.33), (0.19, -0.32), (0.19, 0.32), (0.34, 0.33), (0.34, 0.37)], 18)
        kit.lathe([(0.06, -0.72), (0.20, -0.72), (0.13, -0.60), (0.20, -0.48), (0.06, -0.47)], 14)
        kit.lathe([(0.06, 0.47), (0.20, 0.48), (0.13, 0.60), (0.20, 0.72), (0.06, 0.72)], 14)
        for y in np.linspace(-0.28, 0.28, 11):
            kit.lathe([(0.19, y - 0.025), (0.22, y), (0.19, y + 0.025)], 14, crease=80)
    kit.solid((0, 0.42, 0), (0.40, 0.32, 0.38), 0.10)


def house(kit):
    """Engine casing, cabins, bridge and funnel on the stern half."""
    base = float(sheer(AFT, -36.0)) - 0.02
    front, back = -31.2, -42.0
    with kit.at((0, base, 0)):
        # Cabins on the main deck. The front steps in where the hull grows narrow.
        storey(kit, 5.3, front, -38.6, 0, 2.5, doors=(3.9, -3.9), ports=7, front_ports=(-1.9, 0, 1.9))
        storey(kit, 4.3, -38.6, back, 0, 2.5, ports=2)
        slab(kit, 6.5, front + 0.9, -38.9, 2.5)
        slab(kit, 5.3, -38.9, back - 0.6, 2.5)
        rails(kit, [(6.35, 2.56, front - 1.4), (6.35, 2.56, -38.8), (5.15, 2.56, -39.0), (5.15, 2.56, back - 0.5), (-5.15, 2.56, back - 0.5), (-5.15, 2.56, -39.0), (-6.35, 2.56, -38.8), (-6.35, 2.56, front - 1.4)], 0.86)
        storey(kit, 3.9, front - 0.5, -37.6, 2.56, 2.4, doors=(), ports=4, front_ports=(-2.6, -0.9, 0.9, 2.6), side_door=True)
        slab(kit, 4.6, front + 0.3, -37.9, 4.96)
        # The wings of the bridge reach out to her sides.
        slab(kit, 7.35, front + 0.25, front - 2.5, 4.97)
        bridge(kit, front)
        for side in (-1, 1):
            kit.use(PAINT, 0.55, CREAM)
            for z in (front - 0.1, front - 2.2):
                kit.tube([(side * 7.0, 2.5, z), (side * 7.0, 4.96, z)], 0.055, 8)
        funnel(kit, (0, 2.56, -40.2))
        for x, z, turn in ((2.4, -38.7, 0.5), (-2.4, -38.7, -0.4), (1.7, -41.7, 2.9)):
            with kit.at((x, 2.56, z), turned(Y, turn)):
                cowl(kit)
        boats(kit)
        # Companion ladders up to the boat deck.
        for side in (-1, 1):
            ladder(kit, (side * 6.0, 0.0, front + 1.0), (side * 6.0, 2.5, front - 1.1), 0.7)


def storey(kit, half, front, back, low, high, doors=(), ports=0, front_ports=(), side_door=False):
    """Walls of plate with round windows."""
    long = front - back

    def face(wide_, holes, seed, grimy=0.0):
        nx, ny = max(3, int(wide_ / 0.16) + 1), int(high / 0.16) + 1
        u, v = np.meshgrid(np.linspace(0, wide_, nx), np.linspace(0, high, ny), indexing="ij")
        q = np.stack([u + seed * 7, v], -1)
        keep = np.full(u.shape, 1.0)
        for x, y, r, tall in holes:
            keep = np.minimum(keep, np.hypot(u - x, v - y) - r if tall is None else np.maximum(np.abs(u - x) - r, np.abs(v - y) - tall))
        run = noise(np.stack([u, v * 0.10], -1), 0.5, 70 + seed, 2)
        age = 0.36 + 0.16 * noise(q, 2.6, 71 + seed, 2) + 0.20 * np.maximum(0, run) + 0.25 * smooth(0.5, 0, v) + 0.15 * smooth(0.3, 0, high - v) + grimy
        kit.use(PAINT, 0.5)
        sheet(kit, np.stack([u, v, 0 * u], -1), keep, 0.02, np.stack([u, v], -1), Z, tint=CREAM * (1 + 0.06 * noise(q, 5, 72))[..., None], age=np.clip(age, 0, 1))
        for x, y, r, tall in holes:
            if tall is None:
                with kit.at((x, y, 0), np.stack([X, Z, -Y])):
                    kit.use(STEEL, 0.5)
                    kit.lathe([(r - 0.05, -0.03), (r - 0.05, 0.04), (r + 0.05, 0.04), (r + 0.06, 0.0)], 18)
                    kit.use(GLASS, 1.0)
                    kit.lathe([(r, -0.015), (0, -0.015)], 14)
            else:
                # An open door, and the dark behind it.
                kit.use(PAINT, 0.6, CREAM * 0.8)
                for s in (-1, 1):
                    kit.box((x + s * (r + 0.03), y, 0.02), (0.07, 2 * tall + 0.1, 0.09), bevel=0.01)
                kit.box((x, y + tall + 0.03, 0.02), (2 * r + 0.13, 0.07, 0.09), bevel=0.01)
                kit.box((x, 0.10, 0.02), (2 * r + 0.1, 0.20, 0.06), bevel=0.01)
                kit.use(PAINT, 0.95, (0.02, 0.02, 0.02))
                kit.box((x, y, -0.9), (2 * r + 0.3, 2 * tall + 0.3, 0.02), bevel=0)
                with kit.at((x - r, y, 0.03), turned(Y, -1.9 if seed % 2 else -0.5)):
                    kit.use(PAINT, 0.65, BUFF * 0.6)
                    kit.box((r, 0, 0), (2 * r, 2 * tall, 0.045), bevel=0.012)

    with kit.at((-half, low, front), np.stack([X, Y, Z])):
        face(2 * half, [(half + x, 1.55, 0.19, None) for x in front_ports] + [(half + x, 1.0, 0.36, 0.86) for x in doors], 1 + int(half), 0.10)
    with kit.at((half, low, back), np.stack([-X, Y, -Z])):
        face(2 * half, [(half, 1.55, 0.19, None)], 3 + int(half))
    for side in (-1, 1):
        where = [(long * (i + 0.5) / max(ports, 1), 1.55, 0.19, None) for i in range(ports)]
        if side_door:
            where[1 if side > 0 else -2] = (where[1 if side > 0 else -2][0], 1.0, 0.36, 0.86)
        with kit.at((side * half, low, front if side > 0 else back), np.stack([-side * Z, Y, side * X])):
            face(long, where, 5 + side + int(half))
    kit.solid((0, low + high / 2, (front + back) / 2), (half - 0.1, high / 2 - 0.02, long / 2 - 0.1), 0.1)


def slab(kit, half, front, back, y):
    """A deck between two storeys with a rim of plate."""
    u, w = np.meshgrid(np.linspace(-half, half, int(half * 5)), np.linspace(front, back, max(3, int((front - back) / 0.4))), indexing="ij")
    q = np.stack([u, w], -1)
    for face, colour, rise in ((1, DECK * 1.3, 0.05), (-1, CREAM * 0.7, -0.02)):
        kit.use(PAINT, 0.7, colour)
        sheet(kit, np.stack([u, 0 * u + y + rise, w], -1), 1.0, 0.0, q, (0, face, 0), back=False, age=np.clip(0.66 + 0.2 * noise(q, 2.4, 81 + int(y * 3), 2), 0, 1))
    kit.use(PAINT, 0.6, CREAM)
    for a, b in (((-half, front), (half, front)), ((half, front), (half, back)), ((half, back), (-half, back)), ((-half, back), (-half, front))):
        mid, long = (np.add(a, b) / 2), np.hypot(*np.subtract(a, b))
        across = abs(a[0] - b[0]) > 0.1
        kit.box((mid[0], y + 0.015, mid[1]), (long + 0.03, 0.14, 0.03) if across else (0.03, 0.14, long), bevel=0.008)


def rails(kit, line, share, high=1.02):
    """Stanchions and three rails along a line, as far as they still stand."""
    kit.use(PAINT, 0.6, CREAM * 0.95)
    for a, b in zip(line[:-1], line[1:]):
        a, b = np.asarray(a, "f8"), np.asarray(b, "f8")
        n = max(1, int(round(np.linalg.norm(b - a) / 1.35)))
        t = np.linspace(0, 1, n + 1)
        feet = a + (b - a) * t[:, None]
        heads = feet + (0, high, 0) + kit.rng.normal(0, 0.05, feet.shape) * (1, 0.3, 1)
        up = kit.rng.uniform(size=n + 1) < share + 0.08
        for p, q, h in zip(feet, heads, up):
            if h:
                kit.tube([p, q], 0.021, 6)
        for i in range(n):
            for lift in (0.36, 0.70, 1.0):
                if up[i] and up[i + 1] and kit.rng.uniform() < share:
                    p, q = mix(feet[i], heads[i], lift), mix(feet[i + 1], heads[i + 1], lift)
                    kit.tube([p, (p + q) / 2 - (0, kit.rng.uniform(0, 0.05), 0), q], 0.016, 5, caps=False)


def bridge(kit, front):
    """The wheelhouse with its row of windows, its wings, and what stands on its roof."""
    half, low, high, back = 3.6, 5.03, 2.45, front - 4.2
    f = front - 0.1
    kit.use(PAINT, 0.5, CREAM)
    walls = [((-half, f), (half, f), 6), ((half, f), (half, back), 3), ((half, back), (-half, back), 2), ((-half, back), (-half, f), 3)]
    for (ax, az), (bx, bz), panes in walls:
        long = np.hypot(bx - ax, bz - az)
        x = np.array((bx - ax, 0, bz - az)) / long
        with kit.at((ax, low, az), np.stack([x, Y, np.cross(x, Y)])):
            u, v = np.meshgrid(np.linspace(0, long, int(long / 0.14) + 1), np.linspace(0, high, 18), indexing="ij")
            pitch = long / panes
            hole = np.maximum(np.abs(np.mod(u, pitch) - pitch / 2) - pitch / 2 + 0.13, np.abs(v - 1.55) - 0.46)
            q = np.stack([u + 11 * panes, v], -1)
            age = 0.50 + 0.2 * noise(q, 2, 91, 2) + 0.2 * np.maximum(0, noise(np.stack([u, v * 0.1], -1), 0.5, 92, 2))
            sheet(kit, np.stack([u, v, 0 * u], -1), hole, 0.03, np.stack([u, v], -1), Z, age=np.clip(age, 0, 1))
            for i in range(panes):
                m = (i + 0.5) * pitch
                kit.use(PAINT, 0.6, CREAM * 0.85)
                for s in (-1, 1):
                    kit.box((m + s * (pitch / 2 - 0.13), 1.55, 0.02), (0.05, 0.98, 0.06), bevel=0.008)
                for s in (-1, 1):
                    kit.box((m, 1.55 + s * 0.46, 0.02), (pitch - 0.22, 0.05, 0.07), bevel=0.008)
                if kit.rng.uniform() < 0.45:
                    kit.use(GLASS, 1.0)
                    kit.box((m, 1.55, -0.02), (pitch - 0.28, 0.9, 0.012), bevel=0)
                kit.use(PAINT, 0.5, CREAM)
    # Inside there is the wheel, and the dark.
    kit.use(PAINT, 0.9, (0.05, 0.045, 0.04))
    kit.box((0, low + 0.02, (f + back) / 2), (2 * half - 0.1, 0.04, f - back - 0.1), bevel=0)
    kit.use(WOOD, 0.4)
    kit.box((0, low + 0.55, f - 1.3), (0.34, 1.1, 0.34), bevel=0.03)
    kit.box((1.8, low + 0.5, f - 0.5), (2.2, 1.0, 0.5), bevel=0.02)
    slab(kit, half + 0.45, f + 0.5, back - 0.3, low + high)
    kit.solid((0, low + high / 2, (f + back) / 2), (half - 0.1, high / 2, (f - back) / 2 - 0.1), 0.1)
    for side in (-1, 1):
        kit.use(PAINT, 0.55, CREAM)
        for a, b in (((half, f + 0.1), (7.3, f + 0.1)), ((7.3, f + 0.1), (7.3, f - 2.35)), ((7.3, f - 2.35), (half + 1.4, f - 2.35))):
            mid, across = np.add(a, b) / 2, abs(a[0] - b[0]) > 0.1
            kit.box((side * mid[0], low + 0.50, mid[1]), (abs(a[0] - b[0]), 1.0, 0.03) if across else (0.03, 1.0, abs(a[1] - b[1])), bevel=0.01)
            kit.box((side * mid[0], low + 1.02, mid[1]), (abs(a[0] - b[0]) + 0.06, 0.05, 0.12) if across else (0.12, 0.05, abs(a[1] - b[1]) + 0.06), bevel=0.01)
        kit.solid((side * 5.5, low + 0.4, f - 1.1), (1.8, 0.45, 1.2), 0.05)
    roof = low + high + 0.05
    rails(kit, [(-half, roof, f), (-half, roof, back), (half, roof, back), (half, roof, f)], 0.7, 0.9)
    kit.use(PAINT, 0.5, BUFF)
    z = back + 0.7
    kit.tube([(0, roof, z), (0, roof + 4.2, z), (0, roof + 6.6, z)], (0.16, 0.11, 0.04), 12)
    for y, w in ((3.0, 2.6), (4.6, 1.5)):
        kit.box((0, roof + y, z), (w, 0.07, 0.07), bevel=0.01)
    kit.use(PAINT, 0.5, CREAM)
    with kit.at((0, roof + 2.3, z + 0.35), turned(Y, 0.6)):
        kit.box((0, 0.2, 0), (0.45, 0.35, 0.45), bevel=0.05)
        kit.box((0, 0.5, 0.05), (1.9, 0.16, 0.20), bevel=0.05)
    for x in (-3.4, 3.4):
        cable(kit, (0, roof + 5.8, z), (x, roof, z - 0.6), 0.08, 0.012)
    with kit.at((1.6, roof, f - 1.0)):
        kit.use(STEEL, 0.5)
        kit.lathe([(0.06, 0), (0.06, 0.9), (0.20, 0.92), (0.22, 1.1), (0.10, 1.25), (0, 1.27)], 14)


def funnel(kit, at):
    with kit.at(at):
        a = np.linspace(0, 2 * np.pi, 49)
        y = np.linspace(0, 5.2, 27)
        A, V = np.meshgrid(a, y, indexing="ij")
        x, z = 0.98 * np.cos(A), 1.45 * np.sin(A) - 0.16 * V * 0.5
        q = np.stack([np.cos(A) * 2, np.sin(A) * 2, V], -1)
        tint = np.where((V > 4.25)[..., None], (0.02, 0.02, 0.022), np.where(((V > 2.9) & (V < 3.7))[..., None], GREEN * 1.3, BUFF))
        kit.use(PAINT, 0.5)
        sheet_ = np.stack([x, V, z], -1)
        n = unit(np.stack([np.cos(A) / 0.98, 0 * A + 0.05, np.sin(A) / 1.45], -1))
        kit.add(sheet_, grid(*A.shape) if (np.cross(sheet_[1, 0] - sheet_[0, 0], sheet_[0, 1] - sheet_[0, 0]) @ n[0, 0]) > 0 else grid(*A.shape)[:, ::-1], np.stack([A * 1.25, V], -1), n, tint=tint.reshape(-1, 3),
                age=np.clip(0.52 + 0.22 * noise(q, 1.9, 95, 2) + 0.2 * smooth(0.6, 0, V), 0, 1).reshape(-1, 1))
        kit.use(PAINT, 0.9, (0.015, 0.015, 0.016))
        top = np.stack([0.9 * np.cos(a), np.full(49, 5.05), 1.36 * np.sin(a) - 0.41], 1)
        kit.add(np.vstack([top, top.mean(0) - (0, 0.5, 0)]), [(i, 49, i + 1) for i in range(48)] + [(i + 1, 49, i) for i in range(48)], np.vstack([top[:, [0, 2]], [[0, 0]]]))
        kit.use(PAINT, 0.7, BUFF * 0.7)
        kit.tube(np.stack([0.98 * np.cos(a), np.full(49, 5.2), 1.45 * np.sin(a) - 0.416], 1), 0.05, 6, caps=False)
        for s in (-1, 1):
            kit.tube([(0.5 * s, 4.9, -0.4), (0.5 * s, 6.1, -0.5)], 0.11, 10)
        kit.tube([(0, 0, 1.60), (0, 5.5, 1.32)], 0.07, 8)
        kit.solid((0, 2.5, -0.2), (0.35, 2.0, 0.8), 0.6)


def cowl(kit):
    """A ventilator with its mouth."""
    kit.use(PAINT, 0.6, CREAM)
    kit.lathe([(0.27, 0), (0.24, 0.05), (0.24, 1.35)], 16)
    t = np.linspace(0, np.pi / 2, 7)
    path = np.stack([0 * t, 1.35 + 0.42 * np.sin(t), 0.42 * (1 - np.cos(t))], 1)
    kit.tube(path, np.linspace(0.24, 0.46, 7), 16, caps=False)
    kit.use(PAINT, 0.9, RED * 0.5)
    with kit.at(path[-1] - (0, 0, 0.03), np.stack([X, Z, -Y])):
        kit.lathe([(0.46, 0), (0, -0.05)], 16)
    kit.solid((0, 0.8, 0.1), (0.05, 0.6, 0.1), 0.25)


def boats(kit):
    """One lifeboat hangs askew in its davits, the other pair is empty."""
    for side in (-1, 1):
        kit.use(PAINT, 0.55, CREAM * 0.95)
        for z in (-33.6, -37.9):
            t = np.linspace(0, 1, 9)
            path = np.stack([side * (5.7 + 1.5 * smooth(0.35, 1, t)), 2.56 + 3.0 * np.sin(np.clip(t * 1.25, 0, 1.25) * 1.35), np.full(9, z)], 1)
            kit.tube(path, np.linspace(0.11, 0.06, 9), 9)
    with kit.at((6.75, 3.25, -35.8), turned(X, -0.16) @ turned(Z, 0.22)):
        t, a = np.meshgrid(np.linspace(-1, 1, 25), np.linspace(-np.pi / 2, np.pi / 2, 13), indexing="ij")
        b = 1.02 * (1 - np.abs(t) ** 2.6)
        p = np.stack([b * np.sin(a), 0.42 - 0.95 * np.cos(a) * (1 - 0.35 * np.abs(t) ** 3) + 0.34 * t ** 2, 2.9 * t], -1)
        kit.use(PAINT, 0.6, CREAM)
        sheet(kit, p, 1.0, 0.03, np.stack([t * 2.9, a], -1), -Y, age=0.6)
        kit.use(WOOD, 0.7)
        for z in (-1.7, -0.6, 0.5, 1.6):
            kit.box((0, 0.22, z), (1.7, 0.04, 0.24), bevel=0.006)
        kit.solid((0, 0.1, 0), (0.45, 0.2, 2.1), 0.35)
    cable(kit, (7.1, 5.4, -33.6), (6.75, 3.9, -33.3), 0, 0.014)
    cable(kit, (7.1, 5.4, -37.9), (6.75, 3.3, -38.2), 0, 0.014)


def ladder(kit, a, b, wide_):
    a, b = np.asarray(a, "f8"), np.asarray(b, "f8")
    kit.use(PAINT, 0.7, CREAM * 0.9)
    for s in (-1, 1):
        kit.bar([a + X * s * wide_ / 2, b + X * s * wide_ / 2], [(-0.02, -0.08), (0.02, -0.08), (0.02, 0.08), (-0.02, 0.08)], Y)
        kit.tube([a + (s * wide_ / 2, 0.95, 0), b + (s * wide_ / 2, 0.95, 0)], 0.018, 6)
        kit.tube([b + (s * wide_ / 2, 0, 0), b + (s * wide_ / 2, 0.95, 0)], 0.018, 6)
    for t in np.linspace(0.06, 0.96, 11):
        kit.box(a + (b - a) * t, (wide_, 0.03, 0.2), bevel=0.005)


def broken(kit):
    """The torn ends: beams, bent plate and pipes that stick out into the gap."""
    for half, out in ((AFT, 1), (FORE, -1)):
        with kit.at(half.origin, half.turn):
            kit.use(PAINT, 0.9, OXIDE)
            for x in np.arange(-6.9, 7, 1.15):
                long = kit.rng.uniform(0.2, 1.1)
                bend = kit.rng.uniform(-0.5, 0.25)
                y = float(sheer(half, 0)) - 0.05
                z = np.linspace(-1.0, long, 6) * out
                path = np.stack([x + 0.1 * (z * out).clip(0) * bend, y - 0.1 + bend * (z * out).clip(0) ** 2, z], -1)
                kit.bar(path, [(-0.06, -0.20), (0.06, -0.20), (0.06, -0.185), (0.010, -0.185), (0.010, 0), (-0.010, 0), (-0.010, -0.185), (-0.06, -0.185)], Y)
            for x, r in ((-5.2, 0.07), (-4.9, 0.05), (3.1, 0.09)):
                kit.use(STEEL, 0.7)
                kit.tube([(x, -0.5, -out * 2.0), (x, -0.52, 0), (x + 0.1, -0.75, out * 0.5), (x + 0.15, -1.2, out * 0.75)], r, 9)
    # The bow half is shut by a bulkhead, buckled in the fall.
    with kit.at(FORE.origin, FORE.turn):
        u, y = np.meshgrid(np.linspace(-BEAM + 0.1, BEAM - 0.1, 141), np.linspace(-0.02, -6.5, 27), indexing="ij")
        q = np.stack([u, y], -1)
        fold = np.clip(1.6 * np.sin(u * 2 * np.pi / 1.5), -1, 1) * 0.15 + 0.35 * np.maximum(0, noise(q, 5, 97))
        kit.use(PAINT, 0.7, OXIDE * 1.1)
        sheet(kit, np.stack([u, y, 0.95 + fold], -1), 0.35 + 0.5 * noise(q, 1.7, 98, 3) + smooth(-0.6, -1.6, y), 0.02, q, (0, 0, -1), age=np.clip(0.7 + 0.3 * noise(q, 3, 99, 2), 0, 1))


FONT = dict(T=[[(0, 1), (1, 1)], [(0.5, 1), (0.5, 0)]], A=[[(0, 0), (0.5, 1), (1, 0)], [(0.2, 0.38), (0.8, 0.38)]], M=[[(0, 0), (0, 1), (0.5, 0.35), (1, 1), (1, 0)]],
            R=[[(0, 0), (0, 1), (0.7, 1), (0.95, 0.85), (0.95, 0.62), (0.7, 0.48), (0, 0.48)], [(0.5, 0.48), (1, 0)]], I=[[(0.5, 0), (0.5, 1)]], N=[[(0, 0), (0, 1), (1, 0), (1, 1)]],
            D=[[(0, 0), (0, 1), (0.6, 1), (1, 0.7), (1, 0.3), (0.6, 0), (0, 0)]])


def bow(kit):
    """Name, stem, anchors, windlass and bollards."""
    for side in (-1, 1):
        kit.use(PAINT, 0.35, CREAM * 1.1)
        for i, letter in enumerate("TAMARIND"):
            for stroke in FONT[letter]:
                q = np.array(stroke, "f8") * (0.42, 0.58) + (i * 0.62, 0)
                w, d = 32.3 - side * (q[:, 0] - 2.4), 1.35 - q[:, 1]
                path = np.stack([side * (wide(FORE, w, d) + 0.045), sheer(FORE, w) * (1 - d / DEEP) - d, w], -1)
                kit.bar(path, [(-0.045, -0.012), (0.045, -0.012), (0.045, 0.012), (-0.045, 0.012)], (side, 0.15, 0.3), caps=False)
        # Hawse pipe and anchor.
        w, d = 34.6, 2.3
        at = (side * (float(wide(FORE, w, d)) + 0.06), float(sheer(FORE, w)) * 0.7 - d, w)
        slant = float(wide(FORE, w + 0.5, d) - wide(FORE, w - 0.5, d))
        ahead = unit((side * slant, 0, 1.0))
        with kit.at(at, np.stack([ahead, Y, np.cross(ahead, Y)]) if side < 0 else np.stack([-ahead, Y, np.cross(-ahead, Y)])):
            kit.use(STEEL, 0.6)
            with kit.at(turn=np.stack([X, Z, -Y])):
                kit.lathe([(0.24, -0.1), (0.24, 0.10), (0.34, 0.12), (0.40, 0.04), (0.38, -0.06)], 18)
            kit.box((0, -0.85, 0.16), (0.19, 1.7, 0.16), bevel=0.03)
            kit.box((0, -1.72, 0.18), (1.25, 0.32, 0.34), bevel=0.07)
            for x in (-0.50, 0.50):
                kit.bar([(x, -1.7, 0.14), (x * 1.12, -1.1, 0.36), (x * 0.98, -0.68, 0.40)], [(-0.12, -0.05), (0.12, -0.05), (0.05, 0.05), (-0.05, 0.05)], Z)
    kit.use(PAINT, 0.7, RED)
    d = np.linspace(-0.9, 7.6, 20)
    kit.bar(np.stack([0 * d, sheer(FORE, BOW) * (1 - np.maximum(d, 0) / DEEP) - d, ends(FORE, np.maximum(d, 0)) + 0.02], -1)[3:], [(-0.07, -0.10), (0.07, -0.10), (0.05, 0.08), (-0.05, 0.08)], Z)
    # The windlass has slid against the right bulwark and left the way clear.
    w = 28.6
    with kit.at((-4.35, float(sheer(FORE, w)), w), turned(Y, 0.5) @ turned(Z, 0.05)):
        kit.use(PAINT, 0.8, GREEN * 0.7)
        kit.box((0, 0.10, 0), (2.5, 0.18, 1.2), bevel=0.02)
        for x in (-0.95, 0.95):
            kit.box((x, 0.55, 0), (0.14, 1.0, 0.95), bevel=0.03)
        kit.use(STEEL, 0.6)
        with kit.at((0, 0.78, 0), np.stack([Y, X, -Z])):
            kit.lathe([(0.07, -1.55), (0.26, -1.55), (0.20, -1.35), (0.26, -1.15), (0.10, -1.12), (0.10, -0.80), (0.40, -0.78), (0.28, -0.55), (0.40, -0.33), (0.12, -0.30),
                       (0.12, 0.30), (0.40, 0.33), (0.28, 0.55), (0.40, 0.78), (0.10, 0.80), (0.10, 1.12), (0.26, 1.15), (0.20, 1.35), (0.26, 1.55), (0.07, 1.55)], 18)
        kit.solid((0, 0.5, 0), (1.0, 0.4, 0.45), 0.12)
    for w, x in ((26.0, 5.7), (26.0, -5.7), (33.4, 4.4)):
        with kit.at((x, float(sheer(FORE, w)), w)):
            kit.use(PAINT, 0.7, GREEN * 0.7)
            kit.box((0, 0.03, 0), (0.45, 0.06, 1.15), bevel=0.01)
            for d_ in (-0.34, 0.34):
                with kit.at((0, 0, d_)):
                    kit.lathe([(0.15, 0), (0.15, 0.50), (0.19, 0.53), (0.19, 0.60), (0, 0.62)], 14)
            kit.solid((0, 0.3, 0), (0.05, 0.22, 0.38), 0.12)
    # Stumps of the rail around the tip.
    kit.use(PAINT, 0.8, GREEN * 0.8)
    for side in (-1, 1):
        for w in np.arange(31.5, 37, 1.3):
            p = np.array((side * (float(wide(FORE, w)) - 0.05), float(sheer(FORE, w)), w))
            bend = kit.rng.uniform(0.2, 0.9)
            kit.tube([p, p + (side * 0.12, 0.25, 0.05), p + (side * bend * 0.6, 0.40 + 0.2 * (1 - bend), 0.15)], 0.022, 6)


def stern(kit):
    """Screw and rudder, which the wind has dug out, and the hull over them."""
    kit.use(PAINT, 0.8, RED * 0.9)
    u, d = np.meshgrid(np.linspace(-1, 1, 9), np.linspace(4.3, 7.6, 14), indexing="ij")
    hub = np.array((0, -6.1, -40.3))
    with kit.at(hub, np.stack([X, Z, -Y])):
        kit.use(STEEL, 0.4)
        kit.lathe([(0.20, 1.4), (0.24, 0.3), (0.34, 0.25), (0.34, -0.25), (0.20, -0.55), (0, -0.62)], 18)
    for k in range(4):
        with kit.at(hub, turned(Z, k * np.pi / 2 + 0.5)):
            r, c = np.meshgrid(np.linspace(0.28, 1.75, 11), np.linspace(-1, 1, 9), indexing="ij")
            chord = 0.62 * np.sqrt(np.clip(1 - ((r - 1.05) / 0.80) ** 2, 0.02, 1)) + 0.05
            pitch = np.arctan2(0.55, r)
            p = np.stack([c * chord * np.cos(pitch), r, c * chord * np.sin(pitch)], -1)
            kit.use(STEEL, 0.35)
            sheet(kit, p, 1.0, 0.035, np.stack([c * chord, r], -1), (0, 0, -1))
    kit.use(PAINT, 0.75, RED * 0.9)
    kit.box((0, -5.3, -42.3), (0.20, 4.4, 1.9), turned(Y, 0.28), bevel=0.06)
    kit.tube([(0, -0.5, -41.9), (0, -7.4, -41.9)], 0.15, 12)
    kit.solid((0, -5.0, -41.6), (0.05, 2.2, 1.6), 0.15)
    rails(kit, [(float(s * wide(AFT, w)) * 0.97, float(sheer(AFT, w)), w) for s, w in ((1, -42.8), (1, -44.6), (0, -45.3), (-1, -44.6), (-1, -42.8))], 0.75)




def main():
    kit = Kit("tamarind", 11)
    decks(kit)
    kit.part("hull", chunk=23)
    for half in (AFT, FORE):
        with kit.at(half.origin, half.turn):
            for side in (-1, 1):
                shell(kit, half, side)
            plating(kit, half)
            dust(kit, half)
            kit.part("hull", chunk=23)
    kit.part("hold", 420, chunk=14)
    with kit.at(AFT.origin, AFT.turn):
        hold(kit)
    broken(kit)
    kit.part("works", chunk=23)
    with kit.at(AFT.origin, AFT.turn):
        hatch(kit)
        masts(kit, AFT)
        house(kit)
        stern(kit)
    with kit.at(FORE.origin, FORE.turn):
        masts(kit, FORE)
        bow(kit)
    kit.part("hull")
    body(kit)
    # The sand takes light away and gives some back. For the ship it lies as low as it ever
    # does and a little lower, or what a storm uncovers would be black.
    ways = [sand(k) for k in range(3)]
    high = np.mean(ways, 0)
    rows, columns = high.shape
    x, z = np.meshgrid(MIDDLE[0] - REACH[0] + STEP * (np.arange(columns) + 0.5), MIDDLE[1] - REACH[1] + STEP * (np.arange(rows) + 0.5))
    top = np.stack([x, high, z], -1)
    faces = grid(rows, columns)
    if lean(top.reshape(-1, 3), faces)[:, 1].sum() < 0:
        faces = faces[:, ::-1]
    bed = (top.reshape(-1, 3), faces)
    kit.bake(floor=-3.9, ground=0.5, extra=(np.stack([x, np.min(ways, 0) - 0.4, z], -1).reshape(-1, 3), faces))
    everything = [m for _, m in kit.merged.values()]
    points, corners, base = [bed[0]], [faces], rows * columns
    for m in everything:
        points.append(m["p"])
        corners.append(m["f"] + base)
        base += len(m["p"])
    with Tracer(np.vstack(points), np.vstack(corners)) as tracer:
        up = lean(bed[0], faces)
        # Nobody sees the sand below her foredeck. Dark as it is there, it would draw a seam
        # where the heap comes through, so that part takes the light of the deck.
        v, w = FORE.into(x, z)
        on = (np.abs(v) < wide(FORE, w) + 0.5) & (w > 0) & (w < BOW)
        spots = np.stack([x, np.where(on, np.maximum(high, deck(FORE, x, z) + 0.06), high) + 0.04, z], -1)
        light = tracer.light(spots.reshape(-1, 3), up, -3.9, 0.5, 128, 2, 0.35).reshape(rows, columns)
    lay(np.clip(smoothed(light, 0.5), 0.05, 1))
    kit.write()


if __name__ == "__main__":
    main()
