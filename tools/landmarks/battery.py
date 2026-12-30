"""Battery Point: three gun rooms in the cliff joined by a tunnel.

Run python3 tools/landmarks/battery.py. X runs along the cliff to the north-east
and Z inland, so the guns look towards -Z. The floors take their height from the
hill at both ends of the main tunnel.
"""
from calloway import banks
from tunnel import *

GREY, PALE_GREY, STEEL_GREEN = (0.50, 0.50, 0.48), (0.56, 0.55, 0.52), np.array((0.150, 0.175, 0.150))
HALF, HIGH, ARCH = 3.6, 4.6, 0.42
LID = 7.0
# Where each gun room opens in the cliff: along it, out of it, and what became of the gun.
ROOMS = [(-74, -35.0, "gun"), (-36, -32.5, "lost"), (12, -35.0, "gun")]
DEEP = 14.0
ROOM, CEILING = 6.0, 5.0


def spine(kit):
    line = curve([(-121.5, -2.8), (-103, -1.5), (-84, 3.5), (-60, 4), (-32, 0), (0, -4), (28, -2), (56, 3), (82, 2.5), (98, 1), (111, 1)])
    way = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])
    # The road falls from both gates to the level of the guns.
    straight = np.interp(way, [0, way[-1]], [65.9, 65.8])
    level = 62.7 + (65.9 - 62.7) * (1 - smooth(8, 48, way)) + (65.8 - 62.7) * smooth(way[-1] - 60, way[-1] - 6, way)
    line = np.column_stack([line, level - straight, np.full(len(way), HALF), np.full(len(way), HIGH), np.full(len(way), ARCH)])
    return Bore(kit, "road", line, HILL, HILL, worn(1, [(x, -2.0) for x, _, _ in ROOMS]))


def worn(seed, doors=()):
    """Washed-in earth along the walls, broken concrete and shallow ruts. Doors
    are swept by the traffic."""
    def relief(way, side, plan):
        edge = np.abs(side)
        dirt = 0.16 * smooth(0.72, 1.0, edge) * (0.4 + noise(plan, 3.1, seed, 2).clip(-0.3, 1.2))
        for door in doors:
            dirt = dirt * smooth(3.5, 6.5, np.linalg.norm(plan - door, axis=-1))
        ruts = -0.025 * np.exp(-((edge - 0.33) / 0.09) ** 2)
        return dirt.clip(0) + ruts + 0.012 * noise(plan, 0.9, seed + 3, 3)
    return relief


def rooms(kit, road):
    """Side galleries that widen into the gun rooms."""
    bores = []
    for k, (x, front, _) in enumerate(ROOMS):
        way, side = road.locate(np.array((x, 0.0)))
        start = road.plan(way, 0.0)
        z = np.concatenate([np.arange(start[1], front + DEEP + 2.0, -2.0), [front + DEEP + 1.2, front + DEEP], np.arange(front + DEEP - 2, front - 0.1, -2.0), [front - 2.6]])
        inside = z <= front + DEEP + 0.01
        line = np.column_stack([np.full(len(z), start[0]), z, 0 * z, np.where(inside, ROOM, 2.8), np.where(inside, CEILING, 4.2), np.where(inside, 0.0, 0.45)])
        bores.append(Bore(kit, f"room{k}", line, JOINED, LEVEL, worn(20 + k)))
        # The slope passes through the front half of the room.
        kit.holes.append((start[0], front + 3.2, 0, 1, 5.8, ROOM + 0.9, 0.0, LID))
    return bores


def ribs(kit, bore, ways, others):
    """Arches that carry the joints of the lining, and a dead lamp on each."""
    for s in ways:
        section = bore.at(bore.row(s))
        origin, turn = bore.frame(s)
        r = ring(section, 3, 14)
        path = np.stack([r[:, 0], r[:, 1], 0 * r[:, 0]], 1)
        out = np.stack([r[:, 0] / section[3], np.maximum(0, r[:, 1] - section[4] * (1 - section[5])) / 1.6, 0 * r[:, 0]], 1)
        with kit.at((origin[0], 0, origin[2]), turn):
            if min((-o.room(kit.world(path)).max() for o in others), default=1) < 0.4:
                continue
            kit.use(CEMENT, 0.75, PALE_GREY)
            kit.bar(path, [(-0.22, -0.04), (-0.17, -0.15), (0.17, -0.15), (0.22, -0.04)], unit(out + (0, 1e-6, 0)), caps=False)


def fittings(kit, road, others):
    """Pipes and cable trays along the walls, torn loose in places."""
    rng = np.random.default_rng(4)
    for side, y, r, kind in ((-1, 2.35, 0.055, PAINT), (-1, 2.52, 0.032, STEEL), (1, 2.45, 0.045, STEEL)):
        kit.use(kind, 0.72, STEEL_GREEN * 1.3)
        s = 14.0
        while s < road.way[-1] - 22:
            long = rng.uniform(5, 11)
            way = np.linspace(s, s + long, int(long / 0.8))
            x = road.plan(road.row(way), np.full(len(way), side * (HALF - 0.09 - r)))
            fall = (0.9 * rng.uniform(0.5, 1.6) * smooth(0.55, 1, (way - s) / long) ** 2) if rng.uniform() < 0.3 else 0 * way
            p = np.stack([x[:, 0], y - fall, x[:, 1]], 1)
            clear = min(-o.room(p).max() for o in others)
            if clear > 0.3:
                kit.tube(p, r, 7)
                for q in p[1:-1:3]:
                    kit.box(q, (0.05, 0.05 + 2.4 * r, 0.05 + 2.4 * r), bevel=0.004)
            s += long + rng.uniform(0.05, 2.5)
    # Lamps in wire cages. The last of them went out long ago.
    for s in np.arange(18, road.way[-1] - 20, 12):
        origin, turn = road.frame(s)
        with kit.at((origin[0], HIGH - 0.02, origin[2]), turn):
            kit.use(STEEL, 0.6)
            kit.lathe([(0.0, -0.10), (0.13, -0.10), (0.15, 0.0)], 12)
            for a in np.arange(6) * np.pi / 3:
                kit.tube([(0.12 * np.cos(a), -0.08, 0.12 * np.sin(a)), (0.11 * np.cos(a), -0.27, 0.11 * np.sin(a)), (0, -0.32, 0)], 0.006, 4, caps=False)
            kit.use(GLASS, 1.0)
            kit.lathe([(0.0, -0.27), (0.06, -0.24), (0.075, -0.17), (0.06, -0.10)], 10)


class Well:
    """An air shaft through the rock. The lining is open below it."""
    wide = 1.7

    def __init__(self, bore, way):
        self.origin, self.turn = bore.frame(way)
        self.origin = np.array((self.origin[0], 0, self.origin[2]))

    def room(self, p):
        q = (np.asarray(p) - self.origin) @ self.turn.T
        return np.minimum(self.wide / 2 - np.maximum(np.abs(q[..., 0]), np.abs(q[..., 2])), q[..., 1] - 3.0)


def daylight(wells, gain=9.0):
    """The pools of light below the shafts, brighter than they are to a camera."""
    def glow(p, n):
        out = 0.010 + 0.004 * n[:, 1]
        for well in wells:
            q, m = (p - well.origin) @ well.turn.T, n @ well.turn.T
            near = np.flatnonzero((np.abs(q[:, 0]) < 9) & (np.abs(q[:, 2]) < 9))
            w = well.wide / 2
            for x in np.linspace(-w, w, 7)[:-1] + w / 6:
                for z in np.linspace(-w, w, 7)[:-1] + w / 6:
                    d = np.array((x, HIGH + 3.4, z)) - q[near]
                    r = np.linalg.norm(d, axis=1)
                    # The ray has to pass the lower edge of the shaft as well.
                    gate = q[near] + d * ((HIGH - q[near, 1]) / np.maximum(d[:, 1], 0.1))[:, None]
                    clear = smooth(w + 0.15, w - 0.15, np.maximum(np.abs(gate[:, 0]), np.abs(gate[:, 2]))) * (q[near, 1] < HIGH - 0.1)
                    out[near] += gain * clear * np.maximum(0, (m[near] * d).sum(1)) * d[:, 1] / (np.pi * r ** 4) * (well.wide / 6) ** 2
        return out
    return glow


def shaft(kit, well):
    wide = well.wide
    with kit.at(well.origin, well.turn):
        kit.use(CEMENT, 0.95, (0.42, 0.42, 0.39))
        w = wide / 2
        kit.box((0, HIGH - 0.02, w + 0.08), (wide + 0.32, 0.34, 0.16), bevel=0.02)
        kit.box((0, HIGH - 0.02, -w - 0.08), (wide + 0.32, 0.34, 0.16), bevel=0.02)
        for s in (-1, 1):
            kit.box((s * (w + 0.08), HIGH - 0.02, 0), (0.16, 0.34, wide), bevel=0.02)
        y = np.linspace(HIGH + 3.4, HIGH - 0.1, 8)
        for a in range(4):
            n = turned(Y, a * np.pi / 2)
            p = np.stack([np.stack([np.full(8, -w), y, np.full(8, w)], 1), np.stack([np.full(8, w), y, np.full(8, w)], 1)], 1) @ n
            uv = np.stack([np.tile([-w, w], (8, 1)), np.repeat(y[:, None], 2, 1)], -1)
            if inward(p, np.array((0, HIGH + 1.6, 0))) is None:
                p, uv = p[:, ::-1], uv[:, ::-1]
            kit.add(p, grid(8, 2), uv)
        # Bars across it and the bright sky at its head.
        kit.use(STEEL, 0.8)
        for x in np.linspace(-w, w, 7)[1:-1]:
            kit.tube([(x, HIGH + 0.12, -w), (x, HIGH + 0.12, w)], 0.014, 5, caps=False)


def casemate(kit, x, front, state, seed):
    """The concrete box that stands out of the slope, open towards the sea."""
    rng = np.random.default_rng(seed)
    with kit.at((x, 0, front)):
        kit.use(CEMENT, 0.8, GREY)
        for s in (-1, 1):
            kit.box((s * (ROOM + 0.62), -1.9, 5.2), (1.2, 14.2, 10.6), bevel=0.05)
            # Piers step back from the opening, so that no shell glances in.
            for i, (reach, z) in enumerate(((1.0, -0.45), (1.45, 0.05), (1.9, 0.55))):
                kit.box((s * (ROOM + 0.6 - reach / 2 + 0.3), -2.2, z), (reach + 0.6, 14.4, 0.52), bevel=0.04)
            kit.solid((s * (ROOM - 0.35), 2.0, 0.1), (0.7, 4, 0.5), 0.15)
            kit.solid((s * (ROOM + 0.7), -1.0, 5.0), (0.55, 7.0, 5.0), 0.1)
        # The roof: a slab with a stepped brow.
        for low, high, out in ((CEILING + 0.03, 5.55, 0.25), (5.55, 6.15, -0.45), (6.15, LID, -1.25)):
            kit.box((0, (low + high) / 2, (10.4 + out) / 2), (2 * ROOM + 2.5, high - low, 10.4 - out), bevel=0.05)
        kit.solid((0, 6.0, 4.6), (ROOM + 1.1, 0.8, 5.6), 0.15)
        # Earth and grass wash over the back of it.
        kit.use(CEMENT, 0.9, GREY)
        kit.box((0, -5.0, -0.2), (2 * ROOM, 9.96, 1.5), bevel=0.05)
        if state == "gun":
            kit.box((0, 0.55, 0.12), (2 * ROOM - 2.6, 1.14, 0.75), bevel=0.05)
            kit.box((0, 0.42, -0.55), (2 * ROOM - 2.6, 0.9, 0.7), turned(X, 0.16), bevel=0.04)
            kit.solid((0, 0.5, 0), (ROOM - 1.4, 0.5, 0.4), 0.12)
        else:
            # A shell or the sea broke the parapet. What is left is a ramp into the air.
            for s, wide in ((-1, 1.7), (1, 2.3)):
                kit.box((s * (ROOM - 1.3 - wide / 2), 0.50, 0.12), (wide, 1.04, 0.75), bevel=0.05)
                kit.solid((s * (ROOM - 1.3 - wide / 2), 0.5, 0.1), (wide / 2 - 0.1, 0.45, 0.3), 0.1)
                edge = s * (ROOM - 1.3 - wide)
                for i in range(5):
                    kit.rock((edge - s * rng.uniform(-0.1, 0.35), rng.uniform(0.05, 0.75), rng.uniform(-0.1, 0.35)), rng.uniform(0.16, 0.34, 3), 3, seed * 10 + i + (s > 0) * 5, solid=False)
                kit.use(STEEL, 0.8)
                for i in range(7):
                    a = np.array((edge, rng.uniform(0.15, 0.95), rng.uniform(-0.15, 0.4)))
                    d = np.array((-s * rng.uniform(0.3, 0.8), rng.uniform(-0.35, 0.5), rng.uniform(-0.3, 0.3)))
                    kit.tube([a, a + d * 0.5, a + d + (0, -0.12, 0)], 0.011, 5)
                kit.use(CEMENT, 0.9, GREY)
        # Steel joists under the roof.
        kit.use(STEEL, 0.55)
        joist = np.array([(-0.09, -0.24), (0.09, -0.24), (0.09, -0.215), (0.012, -0.205), (0.012, 0), (-0.012, 0), (-0.012, -0.205), (-0.09, -0.215)])
        for z in np.arange(1.6, DEEP, 1.75):
            kit.bar([(-ROOM, CEILING, z), (ROOM, CEILING, z)], joist, Y, caps=False)
        # Shell lockers in the back wall and a ring of bolts where the gun stands.
        kit.use(CEMENT, 0.6, PALE_GREY)
        for s in (-1, 1):
            for i in range(2):
                with kit.at((s * (ROOM - 0.01), 0.75, 8.2 + 2.6 * i), np.stack([Z, Y, -X * s]) if s > 0 else np.stack([-Z, Y, X])):
                    for q in (-0.85, 0.85):
                        kit.box((q, 0.55, 0.07), (0.16, 1.3, 0.16), bevel=0.012)
                    for h in (-0.05, 1.18):
                        kit.box((0, h, 0.07), (1.86, 0.14, 0.18), bevel=0.012)
                    kit.use(PAINT, 0.75, STEEL_GREEN)
                    kit.box((-0.4 if i else 0.0, 0.56, 0.03), (0.76 if i else 1.54, 1.1, 0.03), bevel=0.004)
                    kit.box((-0.1, 0.6, 0.06), (0.16, 0.05, 0.05), bevel=0.01)
                    kit.use(CEMENT, 0.6, PALE_GREY)
        if state == "lost":
            kit.use(STEEL, 0.8)
            kit.lathe([(1.55, 0.0), (1.55, 0.05), (1.40, 0.06), (1.40, 0.0)], 32)
            for a in np.arange(14) * 2 * np.pi / 14:
                kit.box((1.47 * np.cos(a), 0.09, 4.4 + 1.47 * np.sin(a)), (0.05, 0.10, 0.05), bevel=0.01)


def barrel(kit, long=7.4, burst=False):
    """A gun tube along -Z from its breech at 0."""
    with kit.at((0, 0, 0), np.stack([X, -Z, Y])):
        kit.use(PAINT, 0.66, STEEL_GREEN)
        kit.lathe([(0.0, -0.95), (0.30, -0.95), (0.33, -0.90), (0.33, -0.45), (0.36, -0.42), (0.36, 1.25), (0.33, 1.30), (0.33, 1.42), (0.285, 1.5), (0.27, 3.1), (0.235, 3.16), (0.17, long - 0.5),
                   (0.175, long - 0.35), (0.20, long - 0.28), (0.20, long), (0.105, long), (0.10, long - 0.6), (0.0, long - 0.62)], 28)


def gun(kit):
    """A six inch gun on its pivot, looking towards -Z."""
    kit.part("gun", 260, LINED)
    kit.use(CEMENT, 0.7, PALE_GREY)
    kit.lathe([(2.05, -0.1), (2.05, 0.10), (1.98, 0.16), (1.2, 0.17)], 40)
    kit.use(PAINT, 0.62, STEEL_GREEN)
    kit.lathe([(1.42, 0.14), (1.42, 0.24), (1.36, 0.27), (1.02, 0.29), (0.92, 0.36), (0.80, 1.02), (0.92, 1.08), (0.98, 1.10), (0.98, 1.24), (0.90, 1.28), (0.0, 1.28)], 36)
    kit.use(STEEL, 0.6)
    for a in np.arange(18) * np.pi / 9:
        with kit.at((1.23 * np.cos(a), 0.27, 1.23 * np.sin(a))):
            kit.lathe([(0.055, 0), (0.055, 0.05), (0.03, 0.055), (0.03, 0.10), (0, 0.105)], 6)
    lift = np.radians(5)
    kit.use(PAINT, 0.62, STEEL_GREEN)
    for s in (-1, 1):
        # Cheeks of the carriage.
        side = np.array([(-0.95, 1.26), (0.75, 1.26), (0.40, 2.16), (0.20, 2.34), (-0.12, 2.34), (-0.30, 2.16)])
        kit.bar([(s * 0.50, 0, 0), (s * 0.58, 0, 0)], side[:, ::1] * (1 if s > 0 else 1, 1), Y)
        with kit.at((s * 0.54, 2.06, 0), np.stack([Y, X * s, Z]) if s > 0 else np.stack([Y, -X, -Z])):
            kit.lathe([(0.24, 0.02), (0.24, 0.10), (0.18, 0.13), (0, 0.13)], 18)
    with kit.at((0, 2.06, 0), turned(X, lift)):
        kit.box((0, 0, -0.35), (0.86, 0.78, 1.9), bevel=0.06)
        for x, y in ((-0.22, 0.46), (0.22, 0.46), (0, -0.50)):
            with kit.at((x, y, 0.5), np.stack([X, -Z, Y])):
                kit.lathe([(0, 0), (0.12, 0), (0.13, 0.03), (0.13, 1.75), (0.105, 1.80), (0.105, 2.35), (0.06, 2.4), (0, 2.4)], 14)
        with kit.at((0, 0, 0.25)):
            barrel(kit)
        kit.use(STEEL, 0.5)
        kit.box((0.02, 0.0, 1.28), (0.42, 0.42, 0.18), bevel=0.04)
        kit.tube([(0.16, 0.05, 1.36), (0.40, 0.18, 1.42), (0.44, 0.30, 1.42)], 0.022, 7)
    # The shield is rolled plate with a slot for the tube.
    a, h = np.meshgrid(np.linspace(-1.02, 1.02, 60), np.linspace(1.05, 3.25, 44), indexing="ij")
    r = 1.85 - 0.45 * smooth(2.4, 3.25, h)
    p = np.stack([r * np.sin(a), h, -r * np.cos(a) + 0.55], -1)
    slot = np.maximum(np.abs(p[..., 0]) - 0.44, np.abs(h - 2.22) - 0.58)
    worn_ = 0.25 + 0.55 * noise(np.stack([a * 2, h], -1), 0.5, 3, 4)
    kit.use(PAINT, 0.7, STEEL_GREEN)
    kit.skin(p, np.minimum(slot, 0.06 + worn_ + 0.6 * np.minimum(3.25 - h, h - 1.05)), 0.028, np.stack([a * 1.85, h], -1))
    for s in (-1, 1):
        kit.tube([(s * 0.62, 1.7, 0.1), (s * 1.25, 1.75, -0.35), (s * 1.42, 1.8, -0.62)], 0.030, 6)
        kit.tube([(s * 0.62, 2.3, 0.05), (s * 1.2, 2.55, -0.40), (s * 1.30, 2.62, -0.70)], 0.030, 6)
        # Hand wheels for turning and lifting.
        with kit.at((s * 0.98, 1.72, 0.45), np.stack([Y, X, -Z])):
            b = np.linspace(0, 2 * np.pi, 25)
            kit.use(STEEL, 0.6)
            kit.tube(np.stack([0.27 * np.cos(b), 0 * b, 0.27 * np.sin(b)], 1), 0.017, 6, caps=False)
            for q in np.arange(4) * np.pi / 2:
                kit.tube([(0, 0, 0), (0.27 * np.cos(q), 0, 0.27 * np.sin(q))], 0.012, 5, caps=False)
            kit.tube([(0, -0.35 * s, 0), (0, 0.05 * s, 0)], 0.028, 7)
            kit.use(PAINT, 0.7, STEEL_GREEN)
    kit.solid((0, 0.7, 0), (0.55, 0.7, 0.55), 0.6)
    kit.solid((0, 2.0, -0.6), (0.9, 0.7, 0.4), 0.3)


def fallen(kit):
    """The tube of the lost gun, down on the slope."""
    kit.part("tube", 400)
    with kit.at((0, 0.30, 0), turned(X, -0.05)):
        barrel(kit)
        kit.use(PAINT, 0.8, STEEL_GREEN)
        kit.box((0.05, 0.02, -0.4), (0.84, 0.7, 1.3), turned(Z, 0.4), bevel=0.05)
    kit.rod((0, 0.3, 0.8), (0, 0.2, -6.6), 0.27)


def shells(kit):
    kit.part("shells", 60, LINED)
    kit.use(PAINT, 0.85, (0.16, 0.13, 0.09))
    profile = [(0.0, 0.0), (0.072, 0.0), (0.076, 0.012), (0.076, 0.36), (0.066, 0.46), (0.045, 0.57), (0.018, 0.65), (0.0, 0.66)]
    for i in range(9):
        with kit.at((0.17 * (i % 5) + (0.085 if i > 4 else 0), 0.0, 0.16 * (i > 4))):
            kit.lathe(profile, 12)
    for i in range(3):
        with kit.at((-0.3 - 0.19 * i, 0.076, 0.1), np.stack([X, Z, -Y]) @ turned(Y, 0.1 * i)):
            kit.lathe(profile, 12)


def rubble(kit):
    kit.use(CEMENT, 0.9, GREY)
    for k in range(3):
        kit.part(f"lump{k}", 110, LINED)
        kit.rock((0, 0.06, 0), (0.32, 0.20, 0.26), 3, 70 + k, cuts=12, rough=0.05, solid=False)
    kit.part("sheet", 90, LINED)
    kit.use(PAINT, 0.8, STEEL_GREEN)
    kit.box((0, 0.04, 0), (1.1, 0.012, 2.0), turned(X, 0.02) @ turned(Z, 0.03), bevel=0.003)


def battery():
    kit = Kit("battery", 21)
    road = spine(kit)
    galleries = rooms(kit, road)
    gates = (11.5, road.way[-1] - 27.0)
    print("gates at", [np.round(road.frame(s)[0], 1).tolist() for s in gates], "length", round(road.way[-1], 1))
    south, north = gates

    kit.part("road", 0, LINED, chunk=26)
    kit.use(CEMENT, 0.72, PALE_GREY)
    rough = lambda way, m, p: 0.02 * noise(p[..., [0, 1]] * (1, 2.2) + p[..., 2:] * 0.7, 1.3, 5, 3)
    wells = [Well(road, s) for s in (32.0, 70.0, 108.0, 146.0, 184.0)]
    lining(kit, road, 0.75, galleries + wells, south, north, 0.13, rough=rough)
    ribs(kit, road, np.arange(24, north - 4, 12.0), galleries)
    fittings(kit, road, galleries)
    for well in wells:
        shaft(kit, well)
    kit.part("road_floor", 0, FLOOR, chunk=26)
    kit.use(CEMENT, 0.85, (0.62, 0.59, 0.53))
    floor(kit, road, age=lambda way, side, x: 0.55 + 0.45 * np.abs(side))
    for k, bore in enumerate(galleries):
        x, front, state = ROOMS[k]
        kit.part(f"room{k}", 0, LINED)
        kit.use(CEMENT, 0.72, PALE_GREY)
        lining(kit, bore, 1.0, [road], 0, bore.way[-1] - DEEP - 2.6 - 1.2, 0.10, rough=rough)
        # The back wall, and the bare room behind the casemate.
        lining(kit, bore, 0.6, [road], bore.way[-1] - DEEP - 2.6 - 1.2, bore.way[-1] - DEEP - 2.6, 0.0)
        lining(kit, bore, 1.0, [road], bore.way[-1] - DEEP - 2.6, bore.way[-1] - 2.6, 0.0)
        with kit.at((0, 0, 0)):
            casemate(kit, bore.line[-1, 0], front, state, 30 + k)
        kit.part(f"room{k}_floor", 0, FLOOR)
        kit.use(CEMENT, 0.85, (0.62, 0.59, 0.53))
        floor(kit, bore, [road], age=lambda way, side, x: 0.55 + 0.45 * np.abs(side))

    kit.part("gates", 0, LINED)
    kit.use(CEMENT, 0.8, GREY)
    portal(kit, road, south, 9.4, 5.3, facing=-1, deep=1.6)
    portal(kit, road, north, 9.4, 5.3, facing=1, deep=1.6)
    for s, f in ((south, -1), (north, 1)):
        origin, turn = road.frame(s, turn=0 if f > 0 else np.pi)
        with kit.at((origin[0], 0, origin[2]), turn):
            for x in (-1, 1):
                kit.solid((x * (HALF + 1.2), 3.0, -0.4), (1.0, 3.5, 0.3), 0.15)
    kit.part("cuttings", 0, CUTTING)
    kit.use(CEMENT, 0.85, GREY)
    headwall(kit, road, south + 0.45, 9.4)
    headwall(kit, road, north - 0.45, 9.4)
    cutting(kit, road, 1.0, south + 0.2)
    cutting(kit, road, north - 0.2, road.way[-1] - 1.0)
    for a, b in ((0.6, south + 0.35), (north - 0.35, road.way[-1] - 0.6)):
        # One box per stretch follows the bend.
        for s in np.arange(a, b, 4.0):
            e = min(b, s + 4.0)
            p, q = road.plan(road.row(s), 0.0), road.plan(road.row(e), 0.0)
            d = unit(q - p)
            m = (p + q) / 2
            kit.holes.append((m[0], m[1], d[0], d[1], np.linalg.norm(q - p) / 2 + 0.15, HALF + 0.25, 0.0, 0.0))

    # Soil has washed over the edge of the road at both mouths.
    kit.part("drifts", 220, DRAPED, SOFT)
    lines = []
    for s, f in ((0.3, 1), (road.way[-1] - 0.3, -1)):
        a, b = road.plan(road.row(s), -HALF - 0.9), road.plan(road.row(s), HALF + 0.9)
        lines += [((a, b), 0.16, 2.6), ((b, a), 0.16, 2.2)]
    banks(kit, lines, 6, 0.97)

    gun(kit)
    fallen(kit)
    shells(kit)
    rubble(kit)
    rng = np.random.default_rng(8)
    for k, (x, front_, state) in enumerate(ROOMS):
        if state == "gun":
            kit.place("gun", x, front_ + 4.4, 0.10 - 0.14 * k)
        for i in range(3):
            kit.place("shells", x + rng.choice((-1, 1)) * rng.uniform(4.6, 5.3), front_ + rng.uniform(5, 12), rng.uniform(0, 6))
        for i in range(26):
            # Debris lies along the walls.
            z = front_ + rng.uniform(1.0, 13.5)
            side = rng.choice((-1, 1)) * (ROOM - abs(rng.normal(0, 0.9)) - 0.2)
            kit.place(f"lump{i % 3}", x + side, z, rng.uniform(0, 6), rng.uniform(0.3, 1.3))
    # Rock that came down with the slope lies against the walls.
    for k in range(4):
        kit.part(f"scree{k}", 500)
        kit.use(STONE, 0.7, (0.42, 0.40, 0.37))
        kit.rock((0, 0.10, 0), (1.0, 0.72, 0.85), 5, 90 + k, cuts=12)
    for x, front_, _ in ROOMS:
        for i in range(34):
            s = rng.choice((-1, 1))
            if i < 20:
                at = (x + s * (ROOM + 1.3 + abs(rng.normal(0, 1.1))), front_ + rng.uniform(-1.5, 9))
            else:
                # Beyond the edge of the opening, where there is ground again.
                at = (x + rng.uniform(-7, 7), front_ - 3.3 - abs(rng.normal(0, 1.6)))
            kit.place(f"scree{i % 4}", *at, rng.uniform(0, 6), rng.uniform(0.25, 1.25) * (1.25 if i % 7 == 0 else 0.7), -0.1, 0.8)
    kit.place("tube", ROOMS[1][0] + 3, ROOMS[1][1] - 11, 0.5, 1.0, 0.0, 1.0)
    for i in range(70):
        s = rng.uniform(4, road.way[-1] - 4)
        side = rng.choice((-1, 1)) * (HALF - abs(rng.normal(0, 0.45)) - 0.15)
        p = road.plan(road.row(s), side)
        if max(g.room(np.array((p[0], 0.5, p[1]))) for g in galleries) < 0:
            kit.place(f"lump{i % 3}", p[0], p[1], rng.uniform(0, 6), rng.uniform(0.25, 1.1))
    for x, z, a in ((-66, -20, 0.4), (-30, -14, 1.9), (16, -21, 2.6)):
        kit.place("sheet", x, z, a)
    kit.bake(floor=-0.3, samples=256, bounces=3, albedo=0.55, ground=0.4, adapt=0.40, glow=daylight(wells))
    kit.write(0.008)


if __name__ == "__main__":
    battery()
