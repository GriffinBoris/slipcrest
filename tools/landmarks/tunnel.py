"""Tunnels: the bores that a machine can ride through and what lines them.

A bore follows stations (x, z, rise, half width, height, arch) in the plan of its
landmark. src/simulation/terrain/Passage.cs reads the same stations, so the walls
stand where a machine meets them. Heights here count from the floor.
"""
from kit import *

ALONG, ACROSS = 4, 24
HILL, LEVEL, JOINED, FIXED_END = 0, 1, 2, 3


class Ground:
    """The survey, in the frame of a landmark. Its heights count from the ground at the anchor."""

    def __init__(self, at, yaw):
        self.high = np.fromfile(ROOT / "assets/island/height.bin", "<u2").reshape(4096, 4096) / 128.0 - 64
        self.at, self.turn, self.level = at, (np.cos(yaw), np.sin(yaw)), 0.0
        self.level = float(self(0, 0))

    def __call__(self, x, z):
        x, z = np.asarray(x, "f8"), np.asarray(z, "f8")
        c, s = self.turn
        u, v = ((self.at[0] + c * x + s * z + 4096) / 2 + 0.5), ((self.at[1] - s * x + c * z + 4096) / 2 + 0.5)
        i, j = np.floor(u).astype(int), np.floor(v).astype(int)
        f, g = u - i, v - j
        part = lambda t: (0.5 * (1 - t) ** 2, 0.75 - (t - 0.5) ** 2, 0.5 * t ** 2)
        return sum(a * b * self.high[j + m - 1, i + n - 1] for m, a in enumerate(part(g)) for n, b in enumerate(part(f))) - self.level


def curve(points, step=2.0):
    """A smooth line through points in plan, sampled at even steps."""
    points = np.asarray(points, "f8")
    ends = np.vstack([2 * points[0] - points[1], points, 2 * points[-1] - points[-2]])
    fine = []
    for a, b, c, d in zip(ends[:-3], ends[1:-2], ends[2:-1], ends[3:]):
        t = np.linspace(0, 1, 60, endpoint=False)[:, None]
        fine.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t ** 2 + (3 * b - a - 3 * c + d) * t ** 3))
    fine = np.vstack(fine + [points[-1:]])
    way = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(fine[:, :2], axis=0), axis=1))])
    s = np.linspace(0, way[-1], int(round(way[-1] / step)) + 1)
    return np.stack([np.interp(s, way, fine[:, k]) for k in range(fine.shape[1])], 1)


class Bore:
    def __init__(self, kit, name, line, first=HILL, last=HILL, relief=None):
        self.name, self.line, self.first, self.last = name, np.asarray(line, "f8"), first, last
        x = self.line[:, :2]
        self.heading = unit(np.diff(x, axis=0))
        self.plane = unit(np.vstack([self.heading[:1], self.heading[:-1] + self.heading[1:], self.heading[-1:]]))
        self.way = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(x, axis=0), axis=1))])
        self.relief = np.zeros(((len(self.line) - 1) * ALONG + 1, ACROSS + 1))
        if relief is not None:
            row, side = np.meshgrid(np.arange(len(self.relief)) / ALONG, np.linspace(-1, 1, ACROSS + 1), indexing="ij")
            plan = self.plan(row, side * self.at(row)[..., 3])
            self.relief = relief(self.along(row), side, plan)
        kit.bores.append(self)

    def at(self, row):
        """The section at a fraction of the stations."""
        k = np.arange(len(self.line))
        return np.stack([np.interp(row, k, self.line[:, c]) for c in range(6)], -1)

    def along(self, row):
        return np.interp(row, np.arange(len(self.way)), self.way)

    def row(self, way):
        return np.interp(way, self.way, np.arange(len(self.way)))

    def plan(self, row, side):
        """Points in plan, some metres to the right of the line."""
        row, side = np.broadcast_arrays(np.asarray(row, "f8"), np.asarray(side, "f8"))
        i = np.clip(np.floor(row).astype(int), 0, len(self.line) - 2)
        t = (row - i)[..., None]
        h = self.heading[i]
        def corner(j):
            m = self.plane[j]
            return self.line[j, :2] + np.stack([-m[..., 1], m[..., 0]], -1) * (side / (m * h).sum(-1))[..., None]
        return corner(i) * (1 - t) + corner(i + 1) * t

    def locate(self, p):
        """Row and side of points in plan, or a side beyond every wall."""
        p = np.asarray(p, "f8")
        best = np.full(p.shape[:-1], 1e6)
        rows, sides = np.zeros(best.shape), np.full(best.shape, 1e6)
        for i in range(len(self.heading)):
            a, b = p - self.line[i, :2], self.line[i + 1, :2] - p
            u, v = a @ self.plane[i], b @ self.plane[i + 1]
            side = a[..., 1] * self.heading[i, 0] - a[..., 0] * self.heading[i, 1]
            hit = (u >= 0) & (v >= 0) & (np.abs(side) < best)
            best = np.where(hit, np.abs(side), best)
            rows, sides = np.where(hit, i + u / np.maximum(u + v, 1e-9), rows), np.where(hit, side, sides)
        return rows, sides

    def room(self, p):
        """Metres from points (x, height, z) to the nearest wall, below zero in the rock."""
        p = np.asarray(p, "f8")
        row, side = self.locate(p[..., [0, 2]])
        at = self.at(row)
        half, high, rise = at[..., 3], at[..., 4], at[..., 4] * at[..., 5]
        wall, spring = half - np.abs(side), high - rise
        flat = np.minimum(wall, high - p[..., 1])
        a, b = side / half, (p[..., 1] - spring) / np.maximum(rise, 1e-3)
        k = np.sqrt(a * a + b * b)
        steep = np.sqrt((a / half) ** 2 + (b / np.maximum(rise, 1e-3)) ** 2) / np.maximum(k, 1e-6)
        arch = np.where(k > 0.2, (1 - k) / np.maximum(steep, 1e-6), np.minimum(half, rise) * (1 - k))
        return np.where(rise < 0.01, flat, np.where(p[..., 1] <= spring, wall, arch))

    def lump(self, row, side):
        """The relief at a place across the floor."""
        r = np.clip(np.asarray(row) * ALONG, 0, len(self.relief) - 1.001)
        c = np.clip((np.clip(side / self.at(row)[..., 3], -1, 1) + 1) / 2 * ACROSS, 0, ACROSS - 0.001)
        i, k = r.astype(int), c.astype(int)
        f, g = r - i, c - k
        z = self.relief
        return (z[i, k] * (1 - g) + z[i, k + 1] * g) * (1 - f) + (z[i + 1, k] * (1 - g) + z[i + 1, k + 1] * g) * f

    def frame(self, way, side=0.0, turn=0.0):
        """A frame on the floor with Z along the bore, for use with kit.at."""
        row = self.row(way)
        x, z = self.plan(row, side)
        h = self.heading[min(int(row), len(self.heading) - 1)]
        ahead = np.array((h[0], 0, h[1]))
        return (x, float(self.lump(row, np.float64(side))), z), turned(Y, turn) @ np.stack([np.cross(Y, ahead), Y, ahead])


def ring(section, walls=3, arch=12):
    """The outline of a section from the left foot over the roof to the right."""
    half, high, rise = section[3], section[4], section[4] * section[5]
    y = np.linspace(-0.12, high - rise, walls + 1)
    if rise < 0.01:
        x = np.linspace(-half, half, arch + 1)
        return np.concatenate([np.stack([np.full(walls, -half), y[:-1]], 1), np.stack([x, np.full(arch + 1, high)], 1), np.stack([np.full(walls, half), y[-2::-1]], 1)])
    t = np.linspace(np.pi, 0, arch + 1)
    top = np.stack([half * np.cos(t), high - rise + rise * np.sin(t)], 1)
    return np.concatenate([np.stack([np.full(walls, -half), y[:-1]], 1), top, np.stack([np.full(walls, half), y[-2::-1]], 1)])


def inward(points, toward):
    """Order a grid so that its front looks to a point."""
    flat = points.reshape(-1, 3)
    n = lean(flat, grid(*points.shape[:2])).reshape(points.shape)
    return points if ((toward - points) * n).sum() > 0 else None


def lining(kit, bore, step=1.0, others=(), first=0.0, last=None, grow=0.0, age=None, rough=None, walls=3, arch=12):
    """Walls and roof, open where another bore passes. Rough moves the wall by
    metres that depend on the way along, the way round and the point."""
    last = bore.way[-1] if last is None else last
    way = np.linspace(first, last, max(2, int(round((last - first) / step)) + 1))
    points, metres = [], []
    for s in way:
        r = ring(bore.at(bore.row(s)), walls, arch)
        x = bore.plan(np.full(len(r), bore.row(s)), r[:, 0])
        points.append(np.stack([x[:, 0], r[:, 1], x[:, 1]], 1))
        metres.append(np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(r, axis=0), axis=1))]))
    points, metres = np.array(points), np.array(metres)
    middle = bore.plan(bore.row(way), 0 * way)
    middle = np.stack([middle[:, 0], np.full(len(way), 1.6), middle[:, 1]], 1)[:, None]
    if grow or rough is not None:
        n = lean(points.reshape(-1, 3), grid(*points.shape[:2])).reshape(points.shape)
        n = n * np.sign(((middle - points) * n).sum(-1, keepdims=True))
        out = grow if rough is None else grow + rough(way[:, None], metres, points)
        points = points - n * np.broadcast_to(out, metres.shape)[..., None]
    keep = np.ones(points.shape[:2])
    for other in others:
        keep = np.minimum(keep, -other.room(points))
    # Height on a wall counts from its foot, so stains run down.
    half = metres[:, -1:] / 2
    uv = np.stack([np.broadcast_to(way[:, None], metres.shape), half - np.abs(metres - half)], -1)
    if inward(points, middle) is None:
        points, uv, keep = points[:, ::-1], uv[:, ::-1], keep[:, ::-1]
        age = None if age is None else age[:, ::-1]
    kit.skin(points, keep, 0.0, uv, age=None if age is None else age[..., None], back=False)


def floor(kit, bore, others=(), first=0.0, last=None, fine=1, age=None, tint=None, under=0.24):
    """The floor on the very points that a wheel meets."""
    last = bore.way[-1] if last is None else last
    rows = np.arange(0, len(bore.relief), fine) / ALONG
    rows = rows[(bore.along(rows) >= first - 1e-6) & (bore.along(rows) <= last + 1e-6)]
    # A little more on both sides reaches below the rough lining, and down, so that nobody sees under it.
    row, share = np.meshgrid(rows, np.concatenate([[-1.001], np.linspace(-1, 1, ACROSS // fine + 1), [1.001]]), indexing="ij")
    side = np.clip(share, -1, 1) * bore.at(row)[..., 3] + np.where(np.abs(share) > 1, under * np.sign(share), 0)
    x = bore.plan(row, side)
    points = np.stack([x[..., 0], bore.lump(row, side) - 0.2 * (np.abs(share) > 1), x[..., 1]], -1)
    keep = np.ones(row.shape)
    for other in others:
        keep = np.minimum(keep, -other.room(points + (0, 0.02, 0)))
    if lean(points.reshape(-1, 3), grid(*row.shape))[:, 1].sum() < 0:
        points, keep, x, share = points[:, ::-1], keep[:, ::-1], x[:, ::-1], share[:, ::-1]
        row = row[:, ::-1]
    where = (bore.along(row), share, x)
    kit.skin(points, keep, 0.0, x, back=False, age=None if age is None else age(*where)[..., None], tint=None if tint is None else tint(*where))


def cutting(kit, bore, first, last, thick=0.5, lip=0.28):
    """Retaining walls from the floor to the edge of the ground, in a CUTTING part."""
    way = np.linspace(first, last, max(2, int(round(abs(last - first) / 1.0)) + 1))
    for side in (-1, 1):
        half = bore.at(bore.row(way))[:, 3]
        rows = []
        # In front, over the coping and down behind it.
        shape = [(0, -0.3), (0, 1.7), (0, 3.4), (0, 5.0), (0, TALL - 0.02), (-0.05, TALL), (-0.05, TALL + lip), (thick, TALL + lip), (thick, 4.5)]
        for out, y in shape:
            x = bore.plan(bore.row(way), side * (half + out))
            rows.append(np.stack([x[:, 0], np.full(len(way), y), x[:, 1]], 1))
        for a, b in zip(rows[:-1], rows[1:]):
            q = np.stack([a, b], 1)
            v = level(np.stack([a, b], 1).reshape(-1, 3))[:, 1].reshape(-1, 2)
            uv = np.stack([np.stack([way, way], 1), np.where(v[:, :1] == v[:, 1:], v + (0, thick), v)], -1)
            middle = bore.plan(bore.row(way), 0 * way)
            mid = np.stack([middle[:, 0], np.full(len(way), 9.0), middle[:, 1]], 1)[:, None]
            if a is rows[-2]:
                mid = 2 * q.mean(1, keepdims=True) - mid
            if inward(q, mid) is None:
                q, uv = q[:, ::-1], uv[:, ::-1]
            kit.add(q, grid(*q.shape[:2]), uv)


def headwall(kit, bore, way, wide, thick=0.88):
    """The upper half of a portal, which ends at the hill, in a CUTTING part."""
    origin, turn = bore.frame(way)
    with kit.at((origin[0], 0, origin[2]), turn):
        # Only what is in the open may light it, so it needs points between its ends.
        x, y = np.meshgrid(np.linspace(-wide / 2, wide / 2, 25), (5.0, TALL + 0.1), indexing="ij")
        for s in (-1, 1):
            p = np.stack([x, y, 0 * x + s * thick / 2], -1)
            if inward(p, np.array((0, 20.0, 60.0 * s))) is None:
                p = p[:, ::-1]
            kit.add(p, grid(*x.shape), p[..., :2])
        along = np.stack([np.linspace(-wide / 2 - 0.25, wide / 2 + 0.25, 25), np.full(25, TALL + 0.07), np.zeros(25)], 1)
        out = thick / 2 + 0.22
        kit.bar(along, [(-out, 0), (out, 0), (out + 0.02, 0.05), (out + 0.02, 0.32), (out - 0.04, 0.37), (-out, 0.37)], Y)


def portal(kit, bore, way, wide, tall, thick=0.9, deep=1.0, facing=-1):
    """A portal: a wall across the end of a bore with the arch cut out of it."""
    origin, turn = bore.frame(way, turn=0 if facing > 0 else np.pi)
    half, high, rise = (lambda s: (s[3], s[4], s[4] * s[5]))(bore.at(bore.row(way)))
    with kit.at((origin[0], 0, origin[2]), turn):
        x, y = np.meshgrid(np.linspace(-wide / 2, wide / 2, int(wide / 0.22)), np.linspace(-deep, tall, int((tall + deep) / 0.22)), indexing="ij")
        a, b = x / half, (y - high + rise) / max(rise, 1e-3)
        k = np.sqrt(a * a + b * b)
        room = np.where(y < high - rise, half - np.abs(x), (1 - k) * min(half, rise))
        points = np.stack([x, y, 0 * x - thick / 2], -1)
        uv = np.stack([x, y], -1)
        if lean(points.reshape(-1, 3), grid(*x.shape))[:, 2].sum() < 0:
            points, uv, room = points[:, ::-1], uv[:, ::-1], room[:, ::-1]
        kit.skin(points, -room, thick, uv)
        # A raised ring of stones around the arch.
        r = ring((0, 0, 0, half, high, rise / high), 4, 16)
        path = np.stack([r[:, 0], r[:, 1], 0 * r[:, 0]], 1)
        path[0, 1] = path[-1, 1] = -deep
        kit.bar(path, [(-0.02, -0.03), (0.11, -0.03), (0.14, 0.02), (0.14, 0.36), (0.10, 0.40), (-0.02, 0.40)],
                unit(np.stack([r[:, 0], np.maximum(0, r[:, 1] - high + rise) * 1.4, 0 * r[:, 0]], 1) + (0, 1e-6, 0)), caps=False)
