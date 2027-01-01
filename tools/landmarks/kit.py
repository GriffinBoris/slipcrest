"""Shared shapes, light and file format of the landmark models.

A model is a list of parts in metres, +Y up, around its anchor. Vertices carry a
tint around neutral grey (0.5), the skylight that reaches them, UV in metres, and
the kind and wear of the surface that shaders/relic.gdshader draws. A model also
lists its solids: boxes with rounded edges, which are capsules when only one side
has a length and balls when none has. src/world/LandmarkModel.cs reads the file.
"""
import ctypes
import os
import struct
import subprocess
import tempfile
import zlib
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
# Kinds of surface, in the order relic.gdshader tests them.
(PLATE, STEEL, PAINT, SHEET, WOOD, CEMENT, WHITEWASH, LAVA, STONE, SANDSTONE, SALT, SAND, GLASS, LAMP, ROPE, BRICK, RIBBED, BRINE, FLUTED, WEED, BASALT, ALLOY) = range(22)
# How a part stands: at the height of the anchor, with every vertex on the ground
# below it or on the floor of a tunnel, or between both: metres above that floor
# up to FIXED but never above the ground, and around TALL metres from the edge
# of the ground. A
# floor lies exactly where wheels meet it.
RIGID, DRAPED, LINED, CUTTING, FLOOR, SEA = 0, 1, 2, 3, 4, 5
FIXED, TALL = 40.0, 41.0
# Which shader draws a part.
SOLID, SOFT, BEAM, ROCK = 0, 1, 2, 3
X, Y, Z = np.eye(3)


def unit(v):
    v = np.asarray(v, "f8")
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def smooth(a, b, x):
    t = np.clip((np.asarray(x, "f8") - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    return a + (b - a) * t


def noise(p, wave, seed=0, octaves=1, gain=0.5):
    """Smooth value noise between about -1 and 1 at points (..., 2 or 3)."""
    p = np.asarray(p, "f8")
    out, amp, total = 0.0, 1.0, 0.0
    for o in range(octaves):
        table = np.random.default_rng(seed * 101 + o).uniform(-1, 1, 65536)
        q = p / (wave / 2**o) + 17.31 * (seed + 1) + 5.7 * o
        i = np.floor(q).astype("i8")
        f = q - i
        f = f * f * f * (f * (f * 6 - 15) + 10)
        value = 0.0
        for corner in range(2 ** p.shape[-1]):
            weight, key = 1.0, 0
            for k in range(p.shape[-1]):
                side = corner >> k & 1
                weight = weight * (f[..., k] if side else 1 - f[..., k])
                key = key * 7919 + (i[..., k] + side) * 104729
            value = value + weight * table[(key ^ key >> 13) & 65535]
        out = out + amp * value
        total += amp * amp
        amp *= gain
    return out / np.sqrt(total) * 1.6


def turned(axis, angle):
    a, (x, y, z) = np.asarray(angle, "f8"), unit(axis)
    c, s = np.cos(a), np.sin(a)
    k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return (np.eye(3) * c + s * k + (1 - c) * np.outer((x, y, z), (x, y, z))).T


class Kit:
    def __init__(self, name, seed=1):
        self.name, self.rng = name, np.random.default_rng(seed)
        self.origin, self.axes = np.zeros(3), np.eye(3)
        self.kind, self.age, self.tint = STEEL, 0.5, np.full(3, 0.5)
        self.parts, self.solids, self.places, self.marks = {}, [], [], []
        self.bores, self.holes = [], []
        self.roofed = False  # placed pieces stand below a roof of this model
        self.open = None
        self.part("main")

    # Where and with what -------------------------------------------------

    def part(self, name, range=0.0, seat=RIGID, look=SOLID, shade=True, chunk=0.0, begin=0.0):
        """Start or continue a mesh. It is drawn up to its range in metres. A
        long one is cut into chunks, so that each can simplify on its own. One
        that begins at a distance is the plain form of another."""
        self.label = name
        self.open = self.parts.setdefault(name, dict(range=range, seat=seat, look=look, shade=shade, chunk=chunk, begin=begin, blocks=[]))
        return self

    def use(self, kind, age=None, tint=None):
        self.kind = kind
        if age is not None:
            self.age = age
        self.tint = np.full(3, 0.5) if tint is None else np.broadcast_to(np.asarray(tint, "f8"), 3)
        return self

    @contextmanager
    def at(self, origin=(0, 0, 0), turn=None):
        """Work in a frame whose rows are its axes."""
        old = self.origin, self.axes
        self.origin = old[0] + np.asarray(origin, "f8") @ old[1]
        if turn is not None:
            self.axes = np.asarray(turn, "f8") @ old[1]
        yield self
        self.origin, self.axes = old

    def world(self, p):
        return self.origin + np.asarray(p, "f8") @ self.axes

    def add(self, points, faces, uv, normals=None, tint=None, age=None, light=None, far=None):
        """Far holds plainer choices of triangles between the same points."""
        points = np.asarray(points, "f8").reshape(-1, 3)
        faces = np.asarray(faces, "i8").reshape(-1, 3)
        if not len(faces):
            return
        if normals is None:
            normals = lean(points, faces)
        n = len(points)
        spread = lambda v, w: np.broadcast_to(np.asarray(v, "f8").reshape(-1, w) if np.ndim(v) else np.full((1, w), v), (n, w))
        self.open["blocks"].append(dict(
            p=self.world(points), n=unit(np.asarray(normals, "f8").reshape(-1, 3) @ self.axes), f=faces, uv=np.asarray(uv, "f8").reshape(-1, 2),
            kind=np.full(n, self.kind), age=spread(self.age if age is None else age, 1)[:, 0],
            tint=spread(self.tint if tint is None else tint, 3), light=None if light is None else spread(light, 1)[:, 0], far=far or []))

    # Shapes --------------------------------------------------------------

    def box(self, centre, size, turn=None, bevel=0.012, solid=False):
        """A box with rounded edges. The bevel borrows the normals of the big
        faces, so it catches the light like worn material."""
        half = np.asarray(size, "f8") / 2
        b = min(bevel, 0.45 * half.min())
        turn = np.eye(3) if turn is None else np.asarray(turn)
        points, normals, uv, where = [], [], [], {}
        long = int(np.argmax(half))
        for axis in range(3):
            u, v = [k for k in range(3) if k != axis]
            # Wood grain and streaks run along V.
            if u == long:
                u, v = v, u
            for s in (-1, 1):
                for a in (-1, 1):
                    for c in (-1, 1):
                        p = np.empty(3)
                        p[axis], p[u], p[v] = s * half[axis], a * (half[u] - b), c * (half[v] - b)
                        sign = np.empty(3, "i8")
                        sign[axis], sign[u], sign[v] = s, a, c
                        where[(axis, *sign)] = len(points)
                        points.append(p)
                        normals.append(np.eye(3)[axis] * s)
                        uv.append((p[u], p[v]))
        faces = []

        def quad(q):
            pts = np.array([points[i] for i in q])
            n = np.cross(pts[1] - pts[0], pts[2] - pts[0])
            if n @ pts.mean(0) > 0:
                q = q[::-1]
            faces.extend([(q[0], q[1], q[2]), (q[0], q[2], q[3])])

        ring = ((-1, -1), (1, -1), (1, 1), (-1, 1))
        for axis in range(3):
            u, v = [k for k in range(3) if k != axis]
            for s in (-1, 1):
                q = []
                for a, c in ring:
                    sign = [0, 0, 0]
                    sign[axis], sign[u], sign[v] = s, a, c
                    q.append(where[(axis, *sign)])
                quad(q)
            for a, c in ring:
                q = []
                for s, first, second in ((-1, u, v), (1, v, u)):
                    sign = [0, 0, 0]
                    sign[axis], sign[u], sign[v] = s, a, c
                    q += [where[(first, *sign)], where[(second, *sign)]]
                quad(q)
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    q = [where[(axis, sx, sy, sz)] for axis in range(3)]
                    pts = np.array([points[i] for i in q])
                    if np.cross(pts[1] - pts[0], pts[2] - pts[0]) @ pts.mean(0) > 0:
                        q = q[::-1]
                    faces.append(q)
        shift = self.rng.uniform(0, 3, 2)
        with self.at(centre, turn):
            self.add(points, faces, np.array(uv) + shift, normals)
            if solid:
                self.solid((0, 0, 0), half)

    def stone(self, centre, size, turn=None):
        """A small block whose edges are only rounded by its normals."""
        half = np.asarray(size, "f8") / 2
        points, normals, uv, faces = [], [], [], []
        for axis in range(3):
            u, v = [(1, 2), (2, 0), (0, 1)][axis]
            for s in (-1, 1):
                base = len(points)
                for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    p = np.zeros(3)
                    p[axis], p[u], p[v] = s, a, b
                    points.append(p * half * (1 + self.rng.normal(0, 0.03, 3)))
                    normals.append(unit(np.eye(3)[axis] * s + 0.32 * p))
                    uv.append((p[u] * half[u], p[v] * half[v]))
                faces += [(base, base + 2, base + 1), (base, base + 3, base + 2)] if s > 0 else [(base, base + 1, base + 2), (base, base + 2, base + 3)]
        with self.at(centre, turn):
            self.add(points, faces, np.array(uv) + self.rng.uniform(0, 3, 2), normals)

    def tube(self, path, radius, sides=8, caps=True, solid=False, wobble=0.0):
        """A round bar along a path. V runs along it."""
        path = np.asarray(path, "f8").reshape(-1, 3)
        r = np.broadcast_to(np.asarray(radius, "f8"), len(path))
        t = unit(np.gradient(path, axis=0) if len(path) > 2 else np.repeat([path[1] - path[0]], 2, 0))
        side = unit(np.cross(t[0], Y if abs(t[0][1]) < 0.95 else X))
        rows = []
        for i in range(len(path)):
            side = unit(side - (side @ t[i]) * t[i])
            rows.append((side, np.cross(t[i], side)))
        rows = np.array(rows)
        a = np.arange(sides + 1) * 2 * np.pi / sides
        ring = np.cos(a)[None, :, None] * rows[:, None, 0] + np.sin(a)[None, :, None] * rows[:, None, 1]
        swell = 1.0 if not wobble else 1 + wobble * self.rng.normal(size=(len(path), sides + 1, 1))
        if wobble:
            swell[:, -1] = swell[:, 0]
        points = path[:, None] + ring * r[:, None, None] * swell
        v = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]) + self.rng.uniform(0, 3)
        uv = np.stack(np.broadcast_arrays(a[None] * max(r.mean(), 0.01) + self.rng.uniform(0, 3), v[:, None]), -1)
        self.add(points, grid(len(path), sides + 1), uv, ring)
        if caps:
            for end, i, s in ((path[0], 0, -1), (path[-1], -1, 1)):
                if r[i] < 0.004:
                    continue
                cap = np.vstack([points[i, :-1], end])
                k = np.arange(sides)
                f = np.stack([k, (k + 1) % sides, np.full(sides, sides)], 1)
                self.add(cap, f[:, ::-1] if s > 0 else f, np.vstack([ring[i, :-1] @ rows[i].T, [[0, 0]]]) * r[i], np.tile(t[i] * s, (sides + 1, 1)))
        if solid:
            for p, q, rp, rq in zip(path[:-1], path[1:], r[:-1], r[1:]):
                self.rod(p, q, (rp + rq) / 2)

    def lathe(self, profile, sides=24, solid=False, crease=35, arc=(0, 1), inside=False):
        """Turn (radius, height) pairs about Y. A corner sharper than the crease
        gets a normal of its own on each side."""
        profile = np.asarray(profile, "f8")
        lengths = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(profile, axis=0), axis=1))])
        t = unit(np.diff(profile, axis=0))
        out = np.stack([t[:, 1], -t[:, 0]], 1)
        a = (arc[0] + (arc[1] - arc[0]) * np.arange(sides + 1) / sides) * 2 * np.pi
        ring = np.stack([np.cos(a), np.zeros_like(a), np.sin(a)], 1)
        wide = np.abs(profile[:, 0]).max()
        start = 0
        for i in range(1, len(profile)):
            last = i == len(profile) - 1
            if not last and out[i - 1] @ out[i] > np.cos(np.radians(crease)):
                continue
            rows = np.arange(start, i + 1)
            n = np.array([unit(out[max(start, k - 1)] + out[min(i - 1, k)]) for k in rows])
            p = profile[rows]
            points = ring[None] * p[:, None, :1] + Y * p[:, None, 1:]
            normals = ring[None] * n[:, None, :1] + Y * n[:, None, 1:]
            uv = np.stack(np.broadcast_arrays(a[None] * wide, lengths[rows][:, None]), -1)
            f = grid(len(rows), sides + 1)
            self.add(points, f if inside else f[:, ::-1], uv, -normals if inside else normals)
            start = i
        if solid:
            low, high = profile[:, 1].min(), profile[:, 1].max()
            self.rod((0, low + wide, 0), (0, max(low + wide, high - wide), 0), wide)

    def bar(self, path, section, up, caps=True, uv=None):
        """Sweep a closed outline (across, up) along a path, with flat sides."""
        path, section = np.asarray(path, "f8").reshape(-1, 3), np.asarray(section, "f8")
        t = unit(np.gradient(path, axis=0) if len(path) > 2 else np.repeat([path[1] - path[0]], 2, 0))
        up = np.broadcast_to(np.asarray(up, "f8"), path.shape)
        across = unit(np.cross(up, t))
        up = np.cross(t, across)
        m, n = len(path), len(section)
        points = path[:, None] + section[None, :, :1] * across[:, None] + section[None, :, 1:] * up[:, None]
        area = np.sum(section[:, 0] * np.roll(section[:, 1], -1) - np.roll(section[:, 0], -1) * section[:, 1])
        v = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]) + self.rng.uniform(0, 3)
        shift = self.rng.uniform(0, 3)
        for k in range(n):
            a, b = points[:, k], points[:, (k + 1) % n]
            wide = np.linalg.norm(section[(k + 1) % n] - section[k])
            pair = np.stack([a, b], 1)
            q = np.stack([np.stack([np.full(m, shift), v], 1), np.stack([np.full(m, shift + wide), v], 1)], 1)
            f = grid(m, 2)
            self.add(pair, f if area > 0 else f[:, ::-1], q)
        if caps and n <= 6:
            fan = np.array([(0, i, i + 1) for i in range(1, n - 1)])
            for i, s in ((0, -1), (-1, 1)):
                self.add(points[i], fan if (area > 0) == (s < 0) else fan[:, ::-1], section)

    def skin(self, points, keep, thick, uv, normals=None, tint=None, age=None, inner_age=None, back=True):
        """A sheet of plate from a grid of points. It exists where keep is above
        zero. The cut follows that line and shows the thickness of the plate."""
        points = np.asarray(points, "f8")
        rows, cols = points.shape[:2]
        faces = grid(rows, cols)
        flat = points.reshape(-1, 3)
        if normals is None:
            normals = lean(flat, faces)
        spread = lambda v: None if v is None else np.asarray(np.broadcast_to(v, points.shape[:2] + np.shape(v)[2:]), "f8").reshape(rows * cols, -1)
        layers = [flat, np.asarray(normals).reshape(-1, 3), np.asarray(uv, "f8").reshape(-1, 2)]
        extra = [spread(tint), spread(age), spread(inner_age)]
        layers += [e for e in extra if e is not None]
        faces, layers = cut(faces, np.broadcast_to(np.asarray(keep, "f8"), (rows, cols)).ravel(), layers)
        if not len(faces):
            return
        p, n, uv = layers[:3]
        n = unit(n)
        rest = iter(layers[3:])
        tint, age, inner = [next(rest) if e is not None else None for e in extra]
        inner = age if inner is None else inner
        half = 0.5 * thick
        self.add(p + n * half, faces, uv, n, tint, age)
        if not back:
            return
        self.add(p - n * half, faces[:, ::-1], uv, -n, tint, inner)
        # The rim of every hole and torn edge.
        edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
        size = len(p)
        key, mirror = edges[:, 0] * size + edges[:, 1], edges[:, 1] * size + edges[:, 0]
        rim = edges[~np.isin(key, mirror)]
        a, b = rim[:, 0], rim[:, 1]
        out = unit(np.cross(n[a], p[b] - p[a]))
        q = np.stack([p[a] + n[a] * half, p[b] + n[b] * half, p[b] - n[b] * half, p[a] - n[a] * half], 1).reshape(-1, 3)
        k = np.arange(len(rim))[:, None] * 4
        edge_uv = np.stack([uv[a], uv[b], uv[b] + (0, thick), uv[a] + (0, thick)], 1).reshape(-1, 2)
        pick = lambda v: None if v is None else np.repeat(np.asarray(v)[a], 4, 0)
        self.add(q, np.concatenate([k + (0, 2, 1), k + (0, 3, 2)]), edge_uv, np.repeat(out, 4, 0), pick(tint), pick(age))

    def rock(self, centre, size, detail=5, seed=0, cuts=9, rough=0.10, turn=None, solid=True, squash=0.0, tint=None):
        """A boulder split along planes and worn by weather."""
        rng = np.random.default_rng(seed + 9000)
        p, f = ball(detail)
        for _ in range(cuts):
            n, d = unit(rng.normal(size=3)), rng.uniform(0.55, 0.88)
            over = np.maximum(0, p @ n - d)
            p = p - over[:, None] * n * 0.94
        p = p * (1 + rough * noise(p, 0.9, seed, 2)[:, None] + 0.32 * rough * noise(p, 0.28, seed + 5, 3)[:, None])
        p[:, 1] = np.where(p[:, 1] < 0, p[:, 1] * (1 - squash), p[:, 1])
        size = np.broadcast_to(np.asarray(size, "f8"), 3)
        turn = turned(Y, rng.uniform(0, 6.28)) if turn is None else turn
        q = p * size
        n = lean(q, f)
        with self.at(centre, turn):
            self.add(q, f, q[:, [0, 2]] + q[:, 1:2], n, tint)
            if solid:
                r = 0.72 * size.min()
                self.solid((0, 0, 0), np.maximum(0, 0.80 * size - r), r)
        return p

    # What a machine runs into -------------------------------------------

    def solid(self, centre, half, radius=0.0):
        """A box in the present frame, grown by a radius. It goes where its part goes."""
        self.solids.append((self.label, self.world(centre), self.axes.copy(), np.broadcast_to(np.asarray(half, "f8"), 3).copy(), float(radius)))

    def rod(self, a, b, radius):
        a, b = np.asarray(a, "f8"), np.asarray(b, "f8")
        long = np.linalg.norm(b - a)
        if long < 1e-6:
            return self.solid(a, (0, 0, 0), radius)
        z = (b - a) / long
        x = unit(np.cross(Y if abs(z[1]) < 0.9 else X, z))
        with self.at((a + b) / 2, np.stack([x, np.cross(z, x), z])):
            self.solid((0, 0, 0), (0, 0, long / 2), radius)

    def mark(self, name, at, toward=(0, 0, 1)):
        """A named point, for a lamp, a rotor or a place to look from."""
        self.marks.append((name, self.world(at), np.asarray(toward, "f8") @ self.axes))

    def place(self, part, x, z, yaw=0.0, scale=1.0, rise=0.0, lean=0.0):
        """Stand a part on the ground at a point. Without any it stands at the
        anchor. Lean is the share of the slope that it follows."""
        self.places.append((part, x, z, yaw, scale, rise, lean, 1.0))

    # Finish --------------------------------------------------------------

    def bake(self, floor=0.0, ground=0.55, samples=96, bounces=2, albedo=0.30, extra=None, adapt=1.0, glow=None):
        """Skylight for every part that has none of its own. Adapt below one lifts
        the dark like an eye that has grown used to it. Glow adds light at points
        with normals."""
        merged = {k: gather(v["blocks"]) for k, v in self.parts.items() if v["blocks"]}
        moving = {p[0] for p in self.places}
        fixed = [k for k in merged if k not in moving]
        for group in (fixed, *[[k] for k in merged if k in moving]):
            solid = [k for k in group if self.parts[k]["look"] in (SOLID, ROCK) and self.parts[k]["shade"] and not self.parts[k]["begin"]]
            points = [level(merged[k]["p"]) if self.parts[k]["seat"] == CUTTING else merged[k]["p"] for k in solid]
            faces, base = [], 0
            for k in solid:
                faces.append(merged[k]["f"] + base)
                base += len(merged[k]["p"])
            if extra is not None:
                points.append(extra[0])
                faces.append(extra[1] + base)
            with Tracer(np.vstack(points) if points else np.zeros((3, 3)), np.vstack(faces) if faces else np.zeros((1, 3), "i4")) as tracer:
                for k in group:
                    m = merged[k]
                    # The foot of a wall stands in the floor and would look out below it.
                    spots = m["p"]
                    if self.parts[k]["seat"] == CUTTING:
                        spots = level(spots)
                    if self.parts[k]["seat"] in (LINED, CUTTING):
                        spots = np.where(((spots[:, 1] < 0.45) & (m["n"][:, 1] < 0.6))[:, None], spots * (1, 0, 1) + (0, 0.45, 0) + 0.10 * m["n"], spots)
                    seen = tracer.light(spots, m["n"], floor, ground, samples, bounces, albedo)
                    if glow is not None and k not in moving:
                        seen = seen + glow(spots, m["n"])
                    seen = np.minimum(1, seen) ** adapt
                    m["light"] = np.where(np.isnan(m["light"]), seen, m["light"])
                if group is fixed:
                    # What stands in a tunnel is as dark as its place.
                    inside = [i for i, p in enumerate(self.places) if self.parts[p[0]]["seat"] == LINED or self.roofed]
                    if inside:
                        spots = np.array([(self.places[i][1], 0.7, self.places[i][2]) for i in inside])
                        dim = np.mean([tracer.light(spots, np.tile(unit(n), (len(spots), 1)), floor, ground, samples * 2, bounces, albedo)
                                       for n in ((0.7, 0.7, 0), (-0.7, 0.7, 0), (0, 0.7, 0.7), (0, 0.7, -0.7))], axis=0)
                        if glow is not None:
                            dim = dim + glow(spots, np.tile(Y, (len(spots), 1)))
                        for i, light in zip(inside, dim):
                            self.places[i] = (*self.places[i][:-1], min(1.0, float(light)) ** adapt)
        self.merged = {}
        for name, m in merged.items():
            size, part = self.parts[name]["chunk"], self.parts[name]
            if not size:
                self.merged[name] = part, m
                continue
            middle = m["p"][m["f"]].mean(1)
            cell = np.floor(middle[:, [0, 2]] / size).astype(int)
            for key in np.unique(cell, axis=0):
                f = m["f"][(cell == key).all(1)]
                used, back = np.unique(f, return_inverse=True)
                self.merged[f"{name}{key[0]}{key[1]}"] = part, {k: back.reshape(-1, 3) if k == "f" else v[used] for k, v in m.items() if k != "far"}

    def write(self, fine=0.016):
        """Simplify, pack and save. Detail finer than this many metres is dropped."""
        shapes = [(name, part, quantise(m)) for name, (part, m) in self.merged.items()]
        raw = sum(len(q["f"]) for _, _, q in shapes)
        counts = np.zeros(4, int)
        body, vertices = bytearray(struct.pack("<i", len(shapes))), 0
        for (name, part, q), lods in zip(shapes, levels([q for _, _, q in shapes])):
            if os.environ.get("KIT_SIZES"):
                print(name, len(q["f"]), [(round(size, 4), len(index) // 3) for size, index in lods])
            while lods and lods[0][0] <= fine:
                q["f"] = lods.pop(0)[1].reshape(-1, 3)
            head, renamed = encode(name, part, q, lods)
            body += head + struct.pack("<i", len(lods))
            for size, index in lods:
                body += struct.pack("<fi", size, len(index)) + pack_index(renamed[index])
            vertices += int((renamed >= 0).sum())
            every = [len(q["f"])] + [len(index) // 3 for _, index in lods]
            counts += [every[min(k, len(every) - 1)] for k in (0, 1, 2, 99)]
        text = lambda s: struct.pack("<B", len(s)) + s.encode()
        body += struct.pack("<i", len(self.solids))
        for part, centre, axes, half, radius in self.solids:
            body += text(part) + struct.pack("<B", self.parts[part]["seat"]) + np.concatenate([centre, axes.ravel(), half, [radius]]).astype("<f4").tobytes()
        body += struct.pack("<i", len(self.places))
        for part, *numbers in self.places:
            body += text(part) + np.array(numbers, "<f4").tobytes()
        body += struct.pack("<i", len(self.marks))
        for name, at, toward in self.marks:
            body += text(name) + np.concatenate([at, toward]).astype("<f4").tobytes()
        # Tunnels: stations, how both ends meet the ground, and the relief in millimetres.
        body += struct.pack("<i", len(self.bores))
        for bore in self.bores:
            body += text(bore.name) + struct.pack("<BBi", bore.first, bore.last, len(bore.line)) + bore.line.astype("<f4").tobytes()
            body += planes(np.round(bore.relief.ravel() * 1000).astype("<i2"))
        body += struct.pack("<i", len(self.holes)) + np.array(self.holes, "<f4").tobytes()
        path = ROOT / "assets/landmarks" / (self.name + ".bin")
        path.write_bytes(b"SLM1" + struct.pack("<i", len(body)) + zlib.compress(bytes(body), 9))
        print(f"{self.name}: {len(shapes)} parts, {raw} triangles modelled, {counts.tolist()} by level, {vertices} vertices, {len(self.solids)} solids, {path.stat().st_size / 1024:.0f} KB", flush=True)


def level(p):
    """A cutting as it stands where the ground lies six metres above the floor."""
    return np.where(p[:, 1:2] > FIXED, p - (0, TALL - 6.0, 0), np.minimum(p, (np.inf, 6.0, np.inf)))


# Geometry ----------------------------------------------------------------

def grid(rows, cols):
    i = (np.arange(rows - 1)[:, None] * cols + np.arange(cols - 1)[None]).ravel()
    return np.concatenate([np.stack([i, i + cols, i + 1], 1), np.stack([i + 1, i + cols, i + cols + 1], 1)])


def lean(points, faces):
    """Vertex normals weighted by area."""
    n = np.cross(points[faces[:, 1]] - points[faces[:, 0]], points[faces[:, 2]] - points[faces[:, 0]])
    # Godot and this file wind front faces clockwise.
    out = np.zeros_like(points)
    for k in range(3):
        for c in range(3):
            out[:, c] -= np.bincount(faces[:, k], n[:, c], len(points))
    return unit(out)


_balls = {}


def ball(detail):
    if detail not in _balls:
        t = (1 + 5**0.5) / 2
        p = unit(np.array([(-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0), (0, -1, t), (0, 1, t), (0, -1, -t), (0, 1, -t), (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1)], "f8"))
        f = np.array([(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
                      (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)])
        for _ in range(detail):
            e = np.sort(np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]]), 1)
            pairs, back = np.unique(e, axis=0, return_inverse=True)
            back = back.ravel()
            mid = unit(p[pairs[:, 0]] + p[pairs[:, 1]])
            a, b, c = (back.reshape(3, -1) + len(p))
            f = np.concatenate([np.stack(t, 1) for t in ((f[:, 0], a, c), (f[:, 1], b, a), (f[:, 2], c, b), (a, b, c))])
            p = np.vstack([p, mid])
        _balls[detail] = p, f[:, ::-1]
    p, f = _balls[detail]
    return p.copy(), f


def cut(faces, field, layers):
    """Clip triangles to where a field at the vertices is above zero."""
    inside = field[faces] > 0
    count = inside.sum(1)
    out = [faces[count == 3]]
    made, table = [], {}
    size = len(field)
    fresh = []

    def edge(a, b):
        key = np.minimum(a, b) * size + np.maximum(a, b)
        fresh.append(key)
        return key

    pieces = []
    for want in (1, 2):
        f, side = faces[count == want], inside[count == want]
        if not len(f):
            continue
        lone = np.argmax(side if want == 1 else ~side, 1)
        r = np.arange(len(f))
        a, b, c = f[r, lone], f[r, (lone + 1) % 3], f[r, (lone + 2) % 3]
        pieces.append((want, a, b, c, edge(a, b), edge(a, c)))
    if fresh:
        keys = np.unique(np.concatenate(fresh))
        i, j = keys // size, keys % size
        t = field[i] / (field[i] - field[j])
        layers = [np.vstack([v, v[i] * (1 - t[:, None]) + v[j] * t[:, None]]) for v in layers]
        for want, a, b, c, ab, ac in pieces:
            ab, ac = np.searchsorted(keys, ab) + size, np.searchsorted(keys, ac) + size
            out += [np.stack([a, ab, ac], 1)] if want == 1 else [np.stack([ab, b, c], 1), np.stack([ab, c, ac], 1)]
    faces = np.concatenate(out)
    p = layers[0]
    faces = faces[np.linalg.norm(np.cross(p[faces[:, 1]] - p[faces[:, 0]], p[faces[:, 2]] - p[faces[:, 0]]), axis=1) > 1e-7]
    used, back = np.unique(faces, return_inverse=True)
    return back.reshape(-1, 3), [v[used] for v in layers]


def gather(blocks):
    base, faces, far = 0, [], [[] for _ in range(max(len(b["far"]) for b in blocks))]
    for b in blocks:
        faces.append(b["f"] + base)
        for k, step in enumerate(far):
            step.append((b["far"][k] if k < len(b["far"]) else b["f"]) + base)
        base += len(b["p"])
    join = lambda k: np.concatenate([b[k] for b in blocks])
    return dict(p=join("p"), n=join("n"), uv=join("uv"), kind=join("kind"), age=join("age"), tint=join("tint"), f=np.concatenate(faces),
                far=[np.concatenate(step) for step in far],
                light=np.concatenate([np.full(len(b["p"]), np.nan) if b["light"] is None else b["light"] for b in blocks]))


class Tracer:
    """Skylight from light.c, on every core but one."""
    _lib = None

    def __init__(self, points, faces):
        if Tracer._lib is None:
            path = Path(tempfile.mkdtemp()) / "light.dylib"
            subprocess.run(["cc", "-O3", "-ffast-math", "-shared", "-fPIC", str(Path(__file__).with_name("light.c")), "-o", str(path)], check=True)
            Tracer._lib = lib = ctypes.CDLL(str(path))
            lib.scene.restype = ctypes.c_void_p
            lib.scene.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int]
            lib.drop.argtypes = [ctypes.c_void_p]
            lib.light.argtypes = [ctypes.c_void_p] * 3 + [ctypes.c_int] * 4 + [ctypes.c_float] * 4 + [ctypes.c_void_p]
            lib.apart.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
        self.points, self.faces = np.ascontiguousarray(points, "f4"), np.ascontiguousarray(faces, "i4")

    def __enter__(self):
        self.scene = Tracer._lib.scene(self.points.ctypes.data, self.faces.ctypes.data, len(self.faces))
        return self

    def __exit__(self, *_):
        Tracer._lib.drop(self.scene)

    def light(self, p, n, floor, ground, samples, bounces, albedo, lift=0.008):
        p, n, out = np.ascontiguousarray(p, "f4"), np.ascontiguousarray(n, "f4"), np.empty(len(p), "f4")
        step = 2000
        run = lambda a: Tracer._lib.light(self.scene, p.ctypes.data, n.ctypes.data, a, min(a + step, len(p)), samples, bounces, albedo, floor, ground, lift, out.ctypes.data)
        with ThreadPoolExecutor(max(1, os.cpu_count() - 1)) as pool:
            list(pool.map(run, range(0, len(p), step)))
        return out

    def apart(self, p):
        p, out = np.ascontiguousarray(p, "f4"), np.empty(len(p), "f4")
        Tracer._lib.apart(self.scene, p.ctypes.data, len(p), out.ctypes.data)
        return out


# File --------------------------------------------------------------------

def planes(values):
    """Differences between neighbours, low bytes first, which pack far better."""
    values = np.asarray(values)
    step = np.diff(values, axis=0, prepend=np.zeros_like(values[:1]))
    raw = step.astype(values.dtype.newbyteorder("<")).tobytes()
    wide = values.dtype.itemsize
    return np.frombuffer(raw, "u1").reshape(-1, wide).T.tobytes()


def pack_index(index):
    return planes(np.asarray(index, "i4").reshape(-1, 3).T.ravel().astype("<i4"))


def welded(f):
    return f[(f[:, 0] != f[:, 1]) & (f[:, 1] != f[:, 2]) & (f[:, 0] != f[:, 2])]


def quantise(m):
    """Round and weld the vertices to what the file can hold."""
    p, uv, n = m["p"], m["uv"], m["n"]
    lo, ulo = p.min(0), uv.min(0)
    span, uspan = np.maximum(p.max(0) - lo, 1e-3), np.maximum(uv.max(0) - ulo, 1e-3)
    flat = n[:, :2] / np.maximum(np.abs(n).sum(1, keepdims=True), 1e-9)
    fold = (1 - np.abs(flat[:, ::-1])) * np.where(flat >= 0, 1, -1)
    octa = np.where(n[:, 2:] < 0, fold, flat)
    table = np.concatenate([
        np.rint((p - lo) / span * 65535), np.rint((uv - ulo) / uspan * 65535), np.rint(octa * 127) + 128,
        m["kind"][:, None], np.rint(np.clip(m["age"], 0, 1)[:, None] * 255), np.rint(np.clip(m["tint"], 0, 1) * 255),
        np.rint(np.clip(m["light"], 0, 1)[:, None] * 255)], 1).astype("i4")
    table, back = np.unique(table, axis=0, return_inverse=True)
    f = welded(back.ravel()[m["f"]])
    d = (table[:, 5:7] - 128) / 127
    z = 1 - np.abs(d).sum(1)
    t = np.maximum(-z, 0)[:, None]
    far = [welded(back.ravel()[step]) for step in m.get("far", [])]
    return dict(table=table, f=f, far=far, frame=np.concatenate([lo, span, ulo, uspan]).astype("<f4"), p=table[:, :3] / 65535 * span + lo,
                n=unit(np.column_stack([d - np.where(d >= 0, t, -t), z])), uv=table[:, 3:5] / 65535 * uspan + ulo)


def encode(name, part, q, lods):
    """Pack the vertices that are used in the order of their use. Returns the
    bytes and the new number of every old vertex."""
    # A plain level may use a vertex that a finer one has lost.
    used, first = np.unique(np.concatenate([q["f"].ravel()] + [index for _, index in lods]), return_index=True)
    used = used[np.argsort(first)]
    renamed = np.full(len(q["table"]), -1)
    renamed[used] = np.arange(len(used))
    table, f = q["table"][used], renamed[q["f"]]
    head = struct.pack("<B", len(name)) + name.encode() + struct.pack("<BBff", part["seat"], part["look"], part["begin"], part["range"])
    head += q["frame"].tobytes() + struct.pack("<ii", len(table), f.size)
    head += b"".join(planes(table[:, k].astype("<u2")) for k in range(5)) + b"".join(planes(table[:, k].astype("u1")) for k in range(5, 13))
    return head + pack_index(f), renamed


def drift(points, full, plain, rng):
    """How far the full surface lies from its plain form. The mesh tool counts
    bent normals as distance and would keep every level up to the horizon."""
    def scatter(f, count):
        a, b, c = points[f].transpose(1, 0, 2)
        area = np.linalg.norm(np.cross(b - a, c - a), axis=1)
        if not area.sum():
            return a
        pick = rng.choice(len(f), count, p=area / area.sum())
        u, v = rng.random((2, count, 1))
        flip = u + v > 1
        u, v = np.where(flip, 1 - u, u), np.where(flip, 1 - v, v)
        return a[pick] + (b - a)[pick] * u + (c - a)[pick] * v
    with Tracer(points, plain) as tracer:
        return float(np.quantile(tracer.apart(scatter(full, 6000)), 0.99))


def levels(models):
    """Simplified index lists from the engine's own mesh tool. It never closes a
    crease, so sharp things stay heavy. From afar only the shape counts: a second
    pass sees every corner as one point without a normal."""
    whole = []
    for m in models:
        spots, first, back = np.unique(np.round(m["p"], 4), axis=0, return_index=True, return_inverse=True)
        # The vertex that faces most like the whole corner stands for it.
        mean = np.zeros((len(spots), 3))
        np.add.at(mean, back.ravel(), m["n"])
        order = np.lexsort((-(m["n"] * mean[back.ravel()]).sum(1), back.ravel()))
        stand = order[np.searchsorted(back.ravel()[order], np.arange(len(spots)))]
        f = welded(back.ravel()[(m["far"] or [m["f"]])[-1]])
        whole.append((stand, dict(p=m["p"][stand], n=np.tile((0.0, 1.0, 0.0), (len(stand), 1)), uv=np.zeros((len(stand), 2)), f=f)))
    found = simplified(list(models) + [m for _, m in whole])
    rng = np.random.default_rng(1)
    result = []
    for m, own, (stand, _), plain in zip(models, found, whole, found[len(models):]):
        rows = []
        count = m["f"].size
        # Without its creases a thing looks soft from nearby.
        steps = [(i, 0.0) for i in own + [step.ravel() for step in m["far"]]] + [(stand[i], 0.10) for i in plain]
        for size, index in sorted(((max(least, 1.15 * drift(m["p"], m["f"], index.reshape(-1, 3), rng)), index) for index, least in steps), key=lambda step: step[0]):
            # Each step has to be plainer and coarser than the last.
            if len(index) > 0.72 * count:
                continue
            rows.append((max(size, rows[-1][0] * 1.2 if rows else 0.001), index))
            count = len(index)
        result.append(rows)
    return result


def simplified(models):
    """The index lists of every level of some meshes."""
    folder = ROOT / "build/landmarks"
    source, out = folder / f"lod-{os.getpid()}.in", folder / f"lod-{os.getpid()}.out"
    data = [struct.pack("<i", len(models))]
    for m in models:
        data += [struct.pack("<ii", len(m["p"]), m["f"].size), m["p"].astype("<f4").tobytes(), m["n"].astype("<f4").tobytes(), m["uv"].astype("<f4").tobytes(),
                 m["f"].astype("<i4").tobytes()]
    source.write_bytes(b"".join(data))
    run = subprocess.run([str(ROOT / "tools/godot"), "--headless", "--path", str(ROOT), "-s", "tools/landmarks/levels.gd", "--", str(source), str(out)],
                         capture_output=True, text=True, timeout=110)
    if not out.exists():
        raise RuntimeError(run.stdout + run.stderr)
    raw, at, result = out.read_bytes(), 0, []
    source.unlink()
    out.unlink()
    for m in models:
        count, = struct.unpack_from("<i", raw, at)
        at += 4
        rows = []
        for _ in range(count):
            n, = struct.unpack_from("<i", raw, at + 4)
            rows.append(np.frombuffer(raw, "<i4", n, at + 8))
            at += 8 + 4 * n
        result.append(rows)
    return result
