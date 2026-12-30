"""Build Copper Wells, the ore yard and the roadside boards.

Run python3 tools/town_print.py, then blender --background --factory-startup -P tools/town.py.
The front of a shop is +X. Every wall is a frame with S along it, H up and D
outward, and all parts are made in the frame they hang on. Vertices store the
paint colour with baked occlusion in alpha, UV in metres, and UV2 the kind of
surface and its age. A model called name_far is the same building without the
small parts.
"""

import sys
from contextlib import contextmanager
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from camp import Model, crate, jerrycan, linear, material  # noqa: E402
from town_layout import BOARDS, SHEET, cell  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
# Kinds of surface, in the order shaders/siding.gdshader tests them.
IRON, STEEL, ZINC, WOOD, PLASTER, CEMENT, PRINT, RUBBER, INSIDE, LAMP, SAND = range(11)
RUST, BLUE, CREAM, GREY = linear("8a4a33"), linear("3b6b78"), linear("cfc3a4"), linear("a9aca6")
DARK, WHITE, YELLOW, TEAL = linear("34373a"), linear("d8d2c2"), linear("c9912f"), linear("2f6f72")
ADOBE, TIMBER, RED, BONE = linear("cdbda9"), linear("7c6450"), linear("9c3a25"), linear("cbb98f")
CONCRETE, BLACK, DUST, GALV = linear("9a9182"), linear("1b1c1d"), linear("b39a7e"), linear("a8acab")
X, Y, Z = np.eye(3)


class Kit(Model):
    def __init__(self, far, seed):
        super().__init__()
        self.far, self.rng = far, np.random.default_rng(seed)
        self.frame = (np.zeros(3), np.eye(3))
        self.kind, self.age, self.pane = STEEL, 0.2, 0
        self.marks, self.grains, self.given, self.parts = [], [], [], []

    @contextmanager
    def on(self, origin, u=X, v=Y):
        old = self.frame
        axes = np.stack([u, v, np.cross(u, v)])
        self.frame = (old[0] + np.asarray(origin, "f8") @ old[1], axes @ old[1])
        yield self
        self.frame = old

    def use(self, kind, age=None):
        self.kind = kind
        self.age = self.age if age is None else age
        return self

    def add(self, points, faces, colours, slot=0, uv=None, grain=None):
        origin, axes = self.frame
        points = np.asarray(points, "f8").reshape(-1, 3)
        super().add(origin + points @ axes, faces, np.asarray(colours, "f8")[..., :3] @ np.eye(3, 4) + (0, 0, 0, 1), self.pane, uv)
        self.marks += [(self.kind, self.age)] * len(faces)
        self.grains += [None if grain is None else np.asarray(grain) @ axes] * len(faces)
        self.given += [uv is not None] * len(faces)
        self.parts += [len(self.points)] * len(faces)

    def box(self, centre, size, colour, metal=0, turn=0.0, bevel=0.008):
        self.block(centre, size, colour, bevel, turn)

    def block(self, centre, size, colour, bevel=0.008, turn=0.0):
        size = np.asarray(size, "f8")
        grain = np.eye(3)[np.argmax(size)] if self.kind == WOOD else None
        c, s = np.cos(turn), np.sin(turn)
        turned = np.array([[c, 0, -s], [0, 1, 0], [s, 0, c]])
        if grain is not None:
            grain = grain @ turned
        if self.far or bevel == 0 or size.min() < 0.03:
            corner = np.array([(x, y, z) for x in (-0.5, 0.5) for y in (-0.5, 0.5) for z in (-0.5, 0.5)]) * size
            faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
            self.add(corner @ turned + centre, faces, colour, grain=grain)
            return
        super().box(centre, size, colour, 0, turn, bevel)
        for i in range(-26, 0):
            self.grains[i] = None if grain is None else grain @ self.frame[1]

    def tube(self, a, b, r0, colour, metal=0, r1=None, sides=8, caps=True):
        super().tube(a, b, r0, colour, 0, r1, min(sides, 5) if self.far else sides, caps)
        if self.kind == WOOD:
            along = np.subtract(b, a) / np.linalg.norm(np.subtract(b, a)) @ self.frame[1]
            count = (min(sides, 5) if self.far else sides) + 2 * caps
            self.grains[-count:] = [along] * count

    def pipe(self, path, r, colour, sides=7):
        for a, b in zip(path[:-1], path[1:]):
            self.tube(a, b, r, colour, sides=sides)

    def lathe(self, at, profile, colour, sides=18, axis=Y):
        """Turn a list of (radius, height) about an axis."""
        sides = max(7, sides // 2) if self.far else sides
        side = np.cross(axis, X if abs(axis[0]) < 0.9 else Y)
        side /= np.linalg.norm(side)
        ahead = np.cross(axis, side)
        turn = np.arange(sides) * 2 * np.pi / sides
        ring = np.cos(turn)[:, None] * side + np.sin(turn)[:, None] * ahead
        points = np.concatenate([np.asarray(at) + ring * r + np.asarray(axis) * h for r, h in profile])
        faces = [(i * sides + k, i * sides + (k + 1) % sides, (i + 1) * sides + (k + 1) % sides, (i + 1) * sides + k)
                 for i in range(len(profile) - 1) for k in range(sides)]
        self.add(points, faces, colour)

    def grid(self, points, colour, uv, skip=None, both=False):
        rows, cols = points.shape[:2]
        faces = [(i * cols + j, i * cols + j + 1, (i + 1) * cols + j + 1, (i + 1) * cols + j)
                 for i in range(rows - 1) for j in range(cols - 1) if skip is None or not skip[i, j]]
        self.add(points, faces, colour, uv=uv)
        if both:
            self.add(points - (0, 0, 0.004), [f[::-1] for f in faces], colour, uv=uv)

    def print(self, name, centre, size, back=None):
        """A painted sign in the plane of the frame. The board shows where the
        atlas is clear."""
        x, y, w, h = cell(name)
        s, t = np.array([-0.5, 0.5, 0.5, -0.5]), np.array([-0.5, -0.5, 0.5, 0.5])
        points = np.stack([centre[0] + s * size[0], centre[1] + t * size[1], np.full(4, centre[2])], 1)
        uv = np.stack([(x + 2 + (s + 0.5) * (w - 4)) / SHEET[0], 1 - (y + 2 + (0.5 - t) * (h - 4)) / SHEET[1]], 1)
        old = self.kind
        self.kind = PRINT
        self.add(points, [(0, 1, 2, 3)], CREAM if back is None else back, uv=uv)
        self.kind = old

    def surface(self, points):
        """UV in metres for each corner, laid along the grain of a board."""
        out, shift = [], np.random.default_rng(3).uniform(0, 1.7, (257, 2))
        given = np.vstack(self.uv)
        for face, grain, ready, part in zip(self.faces, self.grains, self.given, self.parts):
            p = points[list(face)]
            if ready:
                out.append(given[list(face)])
                continue
            n = np.cross(p[1] - p[0], p[2] - p[0])
            n /= max(1e-9, np.linalg.norm(n))
            if grain is not None and abs(grain @ n) < 0.9:
                u = grain - (grain @ n) * n
            else:
                u = np.cross(Y, n) if abs(n[1]) < 0.9 else X
            u = u / np.linalg.norm(u)
            out.append(np.stack([p @ u, p @ np.cross(n, u)], 1) + shift[part % 257])
        return np.vstack(out)

    def write(self, name):
        points = np.vstack(self.points)
        shade = np.vstack(self.colours)
        # Buried undersides would darken the edges that show.
        solid = [f for f, slot in zip(self.faces, self.slots) if slot == 0 and points[list(f), 1].max() > -0.03]
        shade[:, 3] = occlusion(points, solid, 24 if self.far else 48)
        # Drifts start inside the wall, where nothing sees the sky.
        sand = [i for f, mark in zip(self.faces, self.marks) if mark[0] == SAND for i in f]
        shade[sand, 3] = np.maximum(shade[sand, 3], 0.75)
        mesh = build(name, points, self.faces)
        for label in ("siding", "window", "drift"):
            mesh.materials.append(material(label))
        mesh.polygons.foreach_set("material_index", np.array(self.slots, "i4"))
        mesh.polygons.foreach_set("use_smooth", np.ones(len(self.faces), "?"))
        colour = mesh.color_attributes.new("Shade", "FLOAT_COLOR", "POINT")
        colour.data.foreach_set("color", shade.astype("f4").ravel())
        mesh.color_attributes.active_color = colour
        mesh.uv_layers.new(name="Metres").data.foreach_set("uv", self.surface(points).astype("f4").ravel())
        marks = np.repeat(np.array(self.marks, "f4"), [len(f) for f in self.faces], 0)
        # Blender counts V from the bottom of an image and glTF from the top.
        mesh.uv_layers.new(name="Marks").data.foreach_set("uv", np.stack([marks[:, 0], 1 - marks[:, 1]], 1).ravel())
        mesh.set_sharp_from_angle(angle=np.radians(38))
        bpy.context.collection.objects.link(bpy.data.objects.new(name, mesh))
        print(f"{name}: {sum(len(f) - 2 for f in self.faces)} triangles", flush=True)


def build(name, points, faces):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(np.stack([points[:, 0], -points[:, 2], points[:, 1]], 1), [], faces)
    return mesh


def occlusion(points, faces, samples):
    """Sky seen from each vertex over a floor, with Cycles. What reaches below
    the floor is judged at its surface. The floor itself is bright sand, so its
    half of the view counts for something."""
    mesh = build("bake", np.maximum(points, (-99, 0.03, -99)), faces)
    ob = bpy.data.objects.new("bake", mesh)
    floor = bpy.data.objects.new("floor", build("floor", np.array([(-60, 0, -60), (-60, 0, 60), (60, 0, 60), (60, 0, -60)], "f8"), [(0, 1, 2, 3)]))
    for item in (ob, floor):
        bpy.context.collection.objects.link(item)
    mesh.materials.append(material("bake"))
    layer = mesh.color_attributes.new("AO", "FLOAT_COLOR", "POINT")
    mesh.color_attributes.active_color = layer
    mesh.color_attributes.render_color_index = 0
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    scene.world = scene.world or bpy.data.worlds.new("sky")
    scene.world.light_settings.distance = 3.0
    scene.render.bake.target = "VERTEX_COLORS"
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.bake(type="AO")
    out = np.empty(4 * len(points), "f4")
    mesh.color_attributes["AO"].data.foreach_get("color", out)
    seen = np.zeros(len(points), "?")
    seen[np.unique(np.concatenate([np.array(f) for f in faces]))] = True
    for item in (ob, floor):
        bpy.data.objects.remove(item)
    return np.where(seen, np.clip(out.reshape(-1, 4)[:, 0], 0, 1) ** 0.6, 1)


# Walls ------------------------------------------------------------------

RIB = (0.30, 0.030, ((0, 0), (0.64, 0), (0.73, 1), (0.91, 1), (1, 0)))
WAVE = (0.125, 0.020, ((0, 0), (0.25, 0.5), (0.5, 1), (0.75, 0.5), (1, 0)))
HALF, FRONT = 4.8, 5.8


def walls(kit):
    """Frames of the front, right, back and left wall with their lengths."""
    return ((( FRONT, 0, HALF), -Z, 2 * HALF), ((FRONT, 0, -HALF), -X, 2 * FRONT),
            ((-FRONT, 0, -HALF), Z, 2 * HALF), ((-FRONT, 0, HALF), X, 2 * FRONT))


def cuts(low, high, extra, step):
    marks = [low, high, *[e for e in extra if low < e < high]]
    if step:
        marks += list(np.linspace(low, high, max(2, int(np.ceil((high - low) / step)) + 1)))
    marks = np.sort(np.array(marks))
    return marks[np.concatenate([[True], np.diff(marks) > 1e-4])]


def covered(columns, rows, holes):
    s, h = (columns[:-1] + columns[1:]) / 2, (rows[:-1] + rows[1:]) / 2
    skip = np.zeros((len(h), len(s)), "?")
    for a, b, low, high in holes:
        skip |= ((h > low) & (h < high))[:, None] & ((s > a) & (s < b))[None]
    return skip


def sheeting(kit, width, low, high, holes, colour, profile=RIB, age=0.3, lap=0.9, both=False, top=None, step=0.5):
    """Roll-formed sheets, each with its own fade, lapped over the last one.
    A gable passes its outline in top."""
    pitch, deep, shape = profile
    lap = round(lap / pitch) * pitch
    at, k = 0.0, 0
    kit.kind = IRON
    while at < width - 1e-3:
        end = min(width, at + lap)
        edges = [e for hole in holes for e in hole[:2]]
        if kit.far:
            columns = cuts(at, end, edges, 0)
            depth = np.full(len(columns), 0.4 * deep)
        else:
            ribs = [i * pitch + f * pitch for i in range(int(at / pitch) - 1, int(end / pitch) + 2) for f, _ in shape]
            columns = cuts(at, end, edges + ribs, 0)
            depth = deep * np.interp(columns / pitch % 1, *zip(*shape))
        rows = cuts(low, high, [e for hole in holes for e in hole[2:]], 1.3 if kit.far else step)
        level = np.broadcast_to(rows[:, None], (len(rows), len(columns))).copy()
        if top is not None:
            level = np.minimum(level, top(columns)[None])
        points = np.stack([np.broadcast_to(columns, level.shape), level, np.broadcast_to(depth + 0.004 * (k % 2), level.shape)], -1)
        kit.age = float(np.clip(age + kit.rng.uniform(-0.10, 0.10), 0.02, 1))
        kit.grid(points, colour * kit.rng.uniform(0.90, 1.06), points[..., :2] + (0.37 * kit.rng.integers(5), 0), covered(columns, rows, holes), both)
        at, k = end, k + 1
    kit.age = age


def clapboard(kit, width, low, high, holes, colour, age=0.35, pitch=0.152):
    kit.use(WOOD, age)
    count = int(np.ceil((high - low) / pitch))
    for i in range(count):
        a, b = low + i * pitch, min(high, low + (i + 1) * pitch + 0.012)
        inside = [(h[0], h[1]) for h in holes if h[2] < b - 0.02 and h[3] > a + 0.02]
        joint = kit.rng.uniform(1.5, width - 1.5)
        marks = cuts(0, width, [joint, *[e for h in inside for e in h]], 0 if kit.far else 1.0)
        shade = [colour * t for t in kit.rng.uniform(0.92, 1.05, 2)]
        shift = kit.rng.uniform(0, 3, 2)
        for s, t in zip(marks[:-1], marks[1:]):
            if any(p < (s + t) / 2 < q for p, q in inside):
                continue
            points = np.array([(s, a, 0.0), (t, a, 0.0), (s, a, 0.030), (t, a, 0.030), (s, b, 0.007), (t, b, 0.007)])
            kit.add(points, [(1, 0, 2, 3), (2, 3, 5, 4)], shade[int(s >= joint)], uv=points[:, :2] + shift)


def boarding(kit, width, low, high, holes, colour, age=0.6, pitch=0.27, top=None):
    """Upright boards with a batten over each joint."""
    kit.use(WOOD, age)
    count = round(width / pitch)
    for i in range(count):
        s, t = i * width / count, (i + 1) * width / count
        for x0, x1, d0, d1 in ((s, t, -0.02, 0.0), (t - 0.028, t + 0.028, 0.0, 0.022))[: 1 if kit.far else 2]:
            mid = (x0 + x1) / 2
            roof = high if top is None else float(top(np.array([mid]))[0])
            spans, at = [], low
            for h in sorted((h[2], h[3]) for h in holes if h[0] < mid < h[1]):
                spans.append((at, h[0]))
                at = h[1]
            spans.append((at, roof))
            tone = colour * kit.rng.uniform(0.74, 1.10)
            for a, b in spans:
                if b - a > 0.02:
                    kit.block((mid, (a + b) / 2, (d0 + d1) / 2), (x1 - x0 - (0.006 if d0 < 0 else 0), b - a, d1 - d0), tone, 0)


def plaster(kit, width, low, top, holes, colour, wave, age=0.35):
    """Hand-laid adobe. The face is never flat and the parapet is rounded."""
    kit.use(PLASTER, age)
    step = 0 if kit.far else 0.22
    columns = cuts(0, width, [e for h in holes for e in h[:2]], step or 2.0)
    rows = cuts(low, top - 0.16, [e for h in holes for e in h[2:]], step or 1.2)
    s, h = np.meshgrid(columns, rows)
    swell = 0.030 * np.sin(1.7 * s + wave) * np.sin(1.3 * h + 2 * wave) + 0.016 * np.sin(4.1 * s + 3.3 * h + wave)
    # Keep the plaster on the frames, and lean the wall in toward the top.
    near = np.ones_like(s)
    for a, b, c, d in holes:
        away = np.hypot(np.maximum(0, np.maximum(a - s, s - b)), np.maximum(0, np.maximum(c - h, h - d)))
        near = np.minimum(near, np.clip(away / 0.5, 0, 1))
    points = np.stack([s, h, swell * near - 0.045 * h / top * near], -1)
    kit.grid(points, colour, points[..., :2] + wave, covered(columns, rows, holes))
    turn = np.linspace(0, np.pi, 3 if kit.far else 7)
    level = points[-1][None] + np.stack([np.zeros(len(turn)), 0.16 * np.sin(turn), 0.17 * (np.cos(turn) - 1)], -1)[:, None]
    kit.grid(level, colour * 1.03, np.stack([level[..., 0], level[..., 1] - level[..., 2]], -1) + wave)
    for a, b, c, d in holes:
        for p, q in (((a, c), (a, d)), ((a, d), (b, d)), ((b, d), (b, c)), ((b, c), (a, c))):
            jamb = np.array([(*p, 0), (*q, 0), (*q, -0.30), (*p, -0.30)])
            kit.add(jamb, [(0, 1, 2, 3)], colour, uv=np.array([(0, 0), (1, 0), (1, 0.3), (0, 0.3)]))


# Openings ---------------------------------------------------------------

def pane(kit, a, b, low, high, d):
    kit.pane = 1
    points = np.array([(a, low, d), (b, low, d), (b, high, d), (a, high, d)])
    kit.add(points, [(0, 1, 2, 3)], WHITE, uv=points[:, :2])
    kit.pane = 0


def window(kit, a, b, low, high, colour, split=(2, 1), trim=0.0, blind=0.0, deep=0.09, room=False, kind=STEEL):
    """A sash set back in the wall, with something to see behind the glass."""
    old = kit.age
    w, h, s, t = b - a, high - low, (a + b) / 2, (low + high) / 2
    kit.use(kind, 0.35)
    for x in (a + 0.03, b - 0.03):
        kit.block((x, t, -deep / 2 + 0.005), (0.06, h, deep + 0.09), colour)
    for y in (low + 0.03, high - 0.03):
        kit.block((s, y, -deep / 2 + 0.005), (w - 0.12, 0.06, deep + 0.09), colour)
    if trim:
        for x in (a - trim / 2, b + trim / 2):
            kit.block((x, t, 0.028), (trim, h + 0.02, 0.05), colour)
        kit.block((s, high + trim / 2, 0.034), (w + 2 * trim + 0.06, trim, 0.066), colour)
    kit.block((s, low - 0.03, 0.055), (w + 0.18 + trim, 0.055, 0.15), colour)
    for i in range(1, split[0]):
        kit.block((a + w * i / split[0], t, -deep), (0.042, h - 0.12, 0.045), colour)
    for i in range(1, split[1]):
        kit.block((s, low + h * i / split[1], -deep), (w - 0.12, 0.036, 0.04), colour)
    pane(kit, a + 0.05, b - 0.05, low + 0.05, high - 0.05, -deep - 0.01)
    kit.use(INSIDE, 0)
    if blind and not kit.far:
        bottom = high - blind * h
        for y in np.arange(high - 0.05, bottom, -0.045):
            kit.add([(a + 0.06, y - 0.012, -deep - 0.045), (b - 0.06, y - 0.012, -deep - 0.045), (b - 0.06, y + 0.018, -deep - 0.075), (a + 0.06, y + 0.018, -deep - 0.075)], [(0, 1, 2, 3)], BONE)
        kit.block((s, bottom, -deep - 0.06), (w - 0.12, 0.03, 0.03), BONE * 0.8, 0)
    if not room:
        cave(kit, a, b, low, high, deep + 0.55, GREY * 0.5)
    kit.age = old


def cave(kit, a, b, low, high, back, colour, start=-0.05):
    """The inside of a room, seen from the front."""
    p = np.array([(x, y, z) for x in (a, b) for y in (low, high) for z in (-back, start)])
    kit.add(p, [(0, 4, 6, 2), (0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3)], colour)


def shelves(kit, s, width, height, d, tones, deep=0.42):
    kit.use(INSIDE, 0)
    for x in (s - width / 2, s + width / 2):
        kit.block((x, height / 2 + 0.2, d), (0.04, height, deep), TIMBER * 0.6, 0)
    for k in range(int(height / 0.42) + 1):
        y = 0.25 + 0.42 * k
        kit.block((s, y, d), (width, 0.03, deep), TIMBER * 0.8, 0)
        at = s - width / 2 + 0.08
        while at < s + width / 2 - 0.12:
            w, h = kit.rng.uniform(0.09, 0.26), kit.rng.uniform(0.12, 0.34)
            if kit.rng.random() < 0.8:
                kit.block((at + w / 2, y + 0.015 + h / 2, d + kit.rng.uniform(-0.05, 0.1)), (w * 0.9, h, 0.2), tones[kit.rng.integers(len(tones))] * kit.rng.uniform(0.5, 1), 0)
            at += w


GOODS = (RED, YELLOW, TEAL, WHITE, BLUE, BONE, DARK)


def shop(kit, width, low=0.16, high=3.0, back=3.2):
    """One room behind the whole front, so that every window looks into it."""
    kit.use(INSIDE, 0)
    cave(kit, 0.12, width - 0.12, low, high, back, BONE * 0.55, -0.02)
    if kit.far:
        return
    for s in np.arange(1.2, width - 0.6, 1.75):
        shelves(kit, s, 1.5, 1.9, 0.26 - back, GOODS)
    shelves(kit, width * 0.30, 1.6, 1.1, -1.7, GOODS)
    kit.block((width * 0.66, 0.65, -1.75), (2.1, 1.0, 0.6), TIMBER, 0)
    kit.block((width * 0.60, 1.30, -1.75), (0.34, 0.30, 0.34), DARK, 0)
    kit.use(LAMP, 0)
    for s in (width * 0.25, width * 0.72):
        kit.block((s, high - 0.08, -1.5), (1.3, 0.07, 0.16), WHITE, 0)


def door(kit, a, b, high, colour, low=0.18, deep=0.16, glass=True, kind=WOOD, trim=0.10):
    old = kit.age
    s = (a + b) / 2
    kit.use(kind, 0.45)
    for x in (a + 0.035, b - 0.035):
        kit.block((x, (low + high) / 2, -deep / 2 + 0.01), (0.07, high - low, deep + 0.10), colour * 0.9)
    kit.block((s, high - 0.035, -deep / 2 + 0.01), (b - a - 0.14, 0.07, deep + 0.10), colour * 0.9)
    if trim:
        for x in (a - trim / 2, b + trim / 2):
            kit.block((x, (low + high) / 2, 0.028), (trim, high - low, 0.05), colour * 0.95)
        kit.block((s, high + trim / 2, 0.034), (b - a + 2 * trim + 0.06, trim, 0.066), colour * 0.95)
    p, q, base, top = a + 0.075, b - 0.075, low + 0.02, high - 0.075
    split = low + (0.52 if glass else 0.48) * (high - low)
    for x in (p + 0.06, q - 0.06):
        kit.block((x, (base + top) / 2, -deep), (0.12, top - base, 0.045), colour)
    for y, h in ((base + 0.10, 0.20), (split, 0.13), (top - 0.06, 0.12)):
        kit.block((s, y, -deep), (q - p - 0.24, h, 0.045), colour)
    kit.block((s, (base + split) / 2, -deep - 0.008), (q - p - 0.24, split - base - 0.2, 0.02), colour * 0.86, 0)
    if glass:
        pane(kit, p + 0.12, q - 0.12, split + 0.06, top - 0.12, -deep)
    else:
        kit.block((s, (split + top) / 2, -deep - 0.008), (q - p - 0.24, top - split - 0.12, 0.02), colour * 0.86, 0)
    kit.use(ZINC, 0.3)
    kit.block((q - 0.06, split + 0.02, -deep + 0.03), (0.05, 0.20, 0.012), GALV)
    kit.tube((q - 0.06, split + 0.03, -deep + 0.03), (q - 0.06, split + 0.03, -deep + 0.09), 0.012, GALV, sides=6)
    kit.lathe((q - 0.06, split + 0.03, -deep + 0.09), ((0.0, 0.05), (0.03, 0.035), (0.034, 0.012), (0.012, 0)), GALV, 10, Z)
    kit.use(CEMENT, 0.4)
    kit.block((s, low - 0.03, 0.16), (b - a + 0.5, 0.18, 0.62), CONCRETE, 0.015)
    kit.age = old


def shutter(kit, a, b, high, colour, open=0.0, low=0.14, age=0.24):
    """A roll-up bay door in its tracks, with the drum housed above it."""
    old = kit.age
    s, w = (a + b) / 2, b - a
    bottom = low + open * (high - low - 0.3)
    kit.use(IRON, age)
    slats = max(2, int((high - bottom) / 0.105))
    rows = np.linspace(bottom, high, slats * (1 if kit.far else 4) + 1)
    depth = np.full(len(rows), -0.11) if kit.far else -0.13 + 0.028 * np.sin(np.pi * (np.arange(len(rows)) % 4) / 4)
    columns = np.linspace(a + 0.06, b - 0.06, 2 if kit.far else 7)
    points = np.stack([np.broadcast_to(columns, (len(rows), len(columns))), np.broadcast_to(rows[:, None], (len(rows), len(columns))), np.broadcast_to(depth[:, None], (len(rows), len(columns)))], -1)
    kit.grid(points, colour, points[..., :2] + 0.7, both=open > 0)
    kit.use(STEEL, 0.4)
    kit.block((s, bottom + 0.03, -0.12), (w - 0.14, 0.09, 0.06), DARK)
    for x in (a + 0.03, b - 0.03):
        kit.block((x, (low + high) / 2, -0.05), (0.09, high - low, 0.16), DARK * 1.4)
    kit.block((s, high + 0.17, 0.10), (w + 0.16, 0.38, 0.34), colour * 0.85, 0.03)
    for x in (a + 0.35, b - 0.35):
        kit.block((x, bottom + 0.16, -0.09), (0.16, 0.03, 0.05), GALV)
    # Steel guards, struck by a few bumpers.
    for x in (a - 0.16, b + 0.16):
        kit.use(STEEL, 0.55)
        kit.tube((x, -0.3, 0.32), (x, 0.92, 0.32), 0.075, YELLOW, sides=12)
        kit.tube((x, 0.92, 0.32), (x, 0.97, 0.32), 0.075, YELLOW, r1=0.03, sides=12)
        kit.tube((x, 0.55, 0.32), (x, 0.68, 0.32), 0.077, BLACK, sides=12)
    kit.age = old


def louvre(kit, a, b, low, high, colour):
    kit.use(ZINC, 0.4)
    s, t = (a + b) / 2, (low + high) / 2
    for x in (a, b):
        kit.block((x, t, 0.04), (0.05, high - low + 0.05, 0.09), colour)
    for y in (low, high):
        kit.block((s, y, 0.04), (b - a + 0.05, 0.05, 0.10), colour)
    kit.use(INSIDE, 0)
    kit.block((s, t, 0.004), (b - a, high - low, 0.008), BLACK, 0)
    kit.use(ZINC, 0.4)
    for y in np.arange(low + 0.05, high - 0.02, 0.085):
        kit.add([(a, y, 0.075), (b, y, 0.075), (b, y + 0.06, 0.012), (a, y + 0.06, 0.012)], [(0, 1, 2, 3), (3, 2, 1, 0)], colour)


# Roofs ------------------------------------------------------------------

def pent(kit, a, b, low, deep, drop, colour, profile=WAVE, age=0.4, start=0.0):
    """A lean-to of sheet iron hung on a wall, seen from above and below."""
    rise = np.array([0, drop, -deep]) / np.hypot(drop, deep)
    with kit.on((a, low, deep + start), X, rise):
        sheeting(kit, b - a, 0, np.hypot(drop, deep), (), colour, profile, age, both=True, step=1.7)


def flat_roof(kit, high, colour, over=0.0):
    kit.use(CEMENT, 0.5)
    kit.block((0, high, 0), (2 * FRONT - 0.1 + over, 0.10, 2 * HALF - 0.1 + over), colour, 0)


def gable(kit, eave, rise, colour, over=0.45, profile=WAVE, age=0.45, front=0.3):
    """The ridge runs from front to back. A false front hides the front edge."""
    x0, x1 = -FRONT - 0.3, FRONT + front
    half = HALF + over
    drop = rise / HALF * over
    length = np.hypot(half, rise + drop)
    for side in (-1, 1):
        slope = np.array([0, rise + drop, -side * half]) / length
        with kit.on((x0 if side > 0 else x1, eave - drop, side * half), X * side, slope):
            sheeting(kit, x1 - x0, 0, length, (), colour, profile, age, both=True, step=1.7)
        kit.use(WOOD, 0.4)
        # Barge boards at the ends and a gutter along the eave.
        for x in (x0 - 0.01, x1 + 0.01)[: 2 if front > 0 else 1]:
            steps = 6
            for i in range(steps):
                p, q = i / steps, (i + 1) / steps
                a = np.array([x, eave - drop + p * (rise + drop) - 0.07, side * half * (1 - p)])
                b = np.array([x, eave - drop + q * (rise + drop) - 0.07, side * half * (1 - q)])
                n = np.array([0, 0.09, 0])
                t = np.array([0.02, 0, 0])
                points = [a - n - t, b - n - t, b + n - t, a + n - t, a - n + t, b - n + t, b + n + t, a + n + t]
                faces = [(0, 1, 2, 3), (7, 6, 5, 4), (4, 5, 1, 0), (3, 2, 6, 7)]
                kit.add(points, faces if side < 0 else [f[::-1] for f in faces], WHITE * 0.8, grain=(b - a) / np.linalg.norm(b - a))
        kit.use(ZINC, 0.45)
        turn = np.linspace(0, np.pi, 5)
        rim = np.stack([np.zeros(5), -0.06 * np.sin(turn), 0.065 * np.cos(turn)], 1)
        points = np.stack([rim + (x, eave - drop - 0.01, side * (half + 0.05)) for x in (x0, x1)])
        for sheet in (points, points[::-1]):
            kit.grid(sheet, GALV * 0.9, sheet[..., [0, 1]])
    kit.use(ZINC, age)
    for side in (-1, 1):
        a, b = np.array([0, eave + rise + 0.05, 0]), np.array([0, eave + rise - 0.03, side * 0.24])
        points = [(x0, *a[1:]), (x1, *a[1:]), (x1, *b[1:]), (x0, *b[1:])]
        kit.add(points, [(0, 3, 2, 1) if side > 0 else (0, 1, 2, 3)], colour)


def turbine(kit, at):
    kit.use(ZINC, 0.4)
    kit.tube(at, np.add(at, (0, 0.34, 0)), 0.15, GALV, sides=12)
    kit.lathe(np.add(at, (0, 0.34, 0)), ((0.15, 0), (0.25, 0.10), (0.26, 0.20), (0.18, 0.32), (0.0, 0.36)), GALV * 0.9, 14)


# Services ---------------------------------------------------------------

def downpipe(kit, s, high, out=0.42):
    if kit.far:
        return
    kit.use(ZINC, 0.45)
    kit.pipe([(s, high, out), (s, high - 0.12, out), (s, high - 0.45, 0.09), (s, 0.24, 0.09), (s, 0.10, 0.26)], 0.042, GALV * 0.9, 9)
    for h in np.arange(0.7, high - 0.6, 1.1):
        kit.block((s, h, 0.06), (0.13, 0.035, 0.11), GALV * 0.8, 0)


def meter(kit, s, high):
    if kit.far:
        return
    kit.use(STEEL, 0.3)
    kit.block((s, 1.55, 0.09), (0.30, 0.44, 0.14), GREY)
    kit.block((s + 0.50, 1.45, 0.08), (0.40, 0.62, 0.12), GREY * 0.85)
    kit.block((s + 0.50, 1.45, 0.145), (0.36, 0.57, 0.012), GREY * 0.9, 0)
    kit.use(ZINC, 0.3)
    kit.lathe((s, 1.60, 0.16), ((0.095, 0), (0.095, 0.05), (0.08, 0.09), (0.0, 0.10)), GALV, 14, Z)
    kit.pipe([(s, 1.77, 0.09), (s, high, 0.09)], 0.026, GALV)
    kit.pipe([(s, 1.33, 0.09), (s, -0.1, 0.09)], 0.026, GALV)
    kit.pipe([(s + 0.15, 1.45, 0.09), (s + 0.30, 1.45, 0.09)], 0.022, GALV)
    kit.pipe([(s + 0.50, 1.14, 0.09), (s + 0.50, 0.42, 0.06), (s + 2.4, 0.42, 0.06)], 0.016, GALV)


def cooler(kit, at, size=(0.86, 0.82, 0.80)):
    """An evaporative cooler with a louvred pad on each side."""
    w, h, d = size
    with kit.on(at):
        kit.use(STEEL, 0.5)
        for x in (-w / 2 + 0.03, w / 2 - 0.03):
            for z in (-d / 2 + 0.03, d / 2 - 0.03):
                kit.block((x, h / 2, z), (0.06, h, 0.06), BONE, 0)
        kit.block((0, h, 0), (w + 0.05, 0.05, d + 0.05), BONE, 0.015)
        kit.block((0, 0.04, 0), (w + 0.02, 0.14, d + 0.02), BONE * 0.9, 0.01)
        if kit.far:
            kit.block((0, h / 2, 0), (w - 0.06, h - 0.1, d - 0.06), BONE * 0.7, 0)
            return
        kit.use(INSIDE, 0)
        kit.block((0, h / 2, 0), (w - 0.10, h - 0.1, d - 0.10), DARK * 0.6, 0)
        kit.use(STEEL, 0.5)
        for u, width, depth in ((X, w, d), (-X, w, d), (Z, d, w), (-Z, d, w)):
            with kit.on((0, 0, 0), u, Y):
                for y in np.arange(0.15, h - 0.08, 0.075):
                    x = width / 2 - 0.06
                    kit.add([(-x, y, depth / 2), (x, y, depth / 2), (x, y + 0.05, depth / 2 - 0.05), (-x, y + 0.05, depth / 2 - 0.05)], [(0, 1, 2, 3)], BONE)


def condenser(kit, at, turn=0.0):
    c, s = np.cos(turn), np.sin(turn)
    with kit.on(at, np.array([c, 0, -s]), Y):
        kit.use(CEMENT, 0.4)
        kit.block((0, -0.10, 0), (1.05, 0.30, 0.62), CONCRETE, 0.012)
        kit.use(STEEL, 0.45)
        kit.block((0, 0.46, 0), (0.86, 0.80, 0.36), BONE * 0.95, 0.014)
        if kit.far:
            return
        kit.use(INSIDE, 0)
        kit.lathe((-0.12, 0.46, 0.182), ((0.31, 0), (0.0, 0.002)), BLACK, 20, Z)
        kit.use(STEEL, 0.3)
        for r in (0.09, 0.16, 0.23, 0.30):
            turn = np.linspace(0, 2 * np.pi, 17)
            ring = np.stack([-0.12 + r * np.cos(turn), 0.46 + r * np.sin(turn), np.full(17, 0.20)], 1)
            for p, q in zip(ring[:-1], ring[1:]):
                kit.tube(p, q, 0.006, DARK, sides=4, caps=False)
        for a in np.arange(4) * np.pi / 4:
            kit.tube((-0.12 + 0.31 * np.cos(a), 0.46 + 0.31 * np.sin(a), 0.205), (-0.12 - 0.31 * np.cos(a), 0.46 - 0.31 * np.sin(a), 0.205), 0.005, DARK, sides=4, caps=False)
        for y in np.arange(0.16, 0.80, 0.05):
            kit.block((0.32, y, 0.184), (0.16, 0.022, 0.012), DARK, 0)
        kit.use(ZINC, 0.3)
        kit.pipe([(0.38, 0.30, -0.18), (0.38, 0.30, -0.34), (0.38, 1.3, -0.40)], 0.018, DARK)


# Things people leave outside -------------------------------------------

def tyre(kit, at, r=0.33, width=0.21, axis=Y):
    h = width / 2
    kit.use(RUBBER, 0.6)
    kit.lathe(at, ((0.55 * r, -0.7 * h), (0.62 * r, -h), (0.92 * r, -0.96 * h), (r, -0.72 * h), (r, -0.30 * h), (0.965 * r, -0.26 * h), (0.965 * r, -0.16 * h), (r, -0.12 * h), (r, 0.12 * h), (0.965 * r, 0.16 * h), (0.965 * r, 0.26 * h), (r, 0.30 * h), (r, 0.72 * h), (0.92 * r, 0.96 * h), (0.62 * r, h), (0.55 * r, 0.7 * h), (0.55 * r, -0.7 * h)), BLACK * 1.3, 20, axis)


def tyres(kit, at, count):
    for i in range(count):
        jog = kit.rng.uniform(-0.035, 0.035, 2)
        tyre(kit, (at[0] + jog[0], at[1] + 0.105 + 0.205 * i, at[2] + jog[1]), kit.rng.uniform(0.31, 0.35))


def drum(kit, at, colour, age=0.5):
    kit.use(STEEL, age)
    kit.lathe(at, ((0.0, 0.0), (0.285, 0.0), (0.285, 0.28), (0.300, 0.295), (0.285, 0.31), (0.285, 0.57), (0.300, 0.585), (0.285, 0.60), (0.285, 0.87), (0.292, 0.88), (0.275, 0.88), (0.272, 0.855), (0.0, 0.855)), colour, 20)
    if not kit.far:
        kit.tube(np.add(at, (0.17, 0.85, 0)), np.add(at, (0.17, 0.875, 0)), 0.035, DARK, sides=8)


def cylinder(kit, at, colour):
    kit.use(STEEL, 0.35)
    kit.lathe(at, ((0.0, 0), (0.105, 0), (0.115, 0.02), (0.115, 1.12), (0.09, 1.22), (0.04, 1.27), (0.035, 1.33), (0.05, 1.33), (0.05, 1.42), (0.0, 1.44)), colour, 14)


def pallet(kit, at, turn=0.0):
    c, s = np.cos(turn), np.sin(turn)
    with kit.on(at, np.array([c, 0, -s]), Y):
        kit.use(WOOD, 0.95)
        for x in (-0.5, 0, 0.5):
            kit.block((x, 0.07, 0), (0.09, 0.10, 1.0), TIMBER, 0)
        for z in np.linspace(-0.44, 0.44, 6):
            kit.block((0, 0.13, z), (1.15, 0.022, 0.10), TIMBER * kit.rng.uniform(0.8, 1.2), 0)


def bench(kit, s, width=1.6, d=0.42):
    kit.use(WOOD, 0.7)
    for k in range(3):
        kit.block((s, 0.62, d - 0.13 + 0.13 * k), (width, 0.04, 0.115), TIMBER * kit.rng.uniform(0.85, 1.15), 0.005)
    for k in range(2):
        kit.block((s, 0.85 + 0.15 * k, d - 0.24), (width, 0.12, 0.032), TIMBER * kit.rng.uniform(0.85, 1.15), 0.005)
    kit.use(STEEL, 0.4)
    for x in (s - width / 2 + 0.2, s + width / 2 - 0.2):
        kit.block((x, 0.38, d), (0.05, 0.44, 0.40), DARK)
        kit.block((x, 0.80, d - 0.215), (0.05, 0.44, 0.03), DARK, 0)


def icebox(kit, s, d):
    kit.use(STEEL, 0.3)
    kit.block((s, 0.85, d), (1.45, 1.30, 0.72), WHITE, 0.03)
    for x in (-0.35, 0.35):
        kit.block((s + x, 0.86, d + 0.37), (0.64, 1.06, 0.035), WHITE * 0.96, 0.01)
        kit.use(ZINC, 0.2)
        kit.block((s + x * 0.25, 0.92, d + 0.40), (0.035, 0.26, 0.04), GALV)
        kit.use(STEEL, 0.3)
    kit.block((s, 1.65, d + 0.10), (1.45, 0.34, 0.50), linear("2b6a86"), 0.02)
    kit.print("ice", (s, 1.65, d + 0.355), (0.56, 0.31))


def vending(kit, s, d):
    kit.use(STEEL, 0.3)
    kit.block((s, 1.09, d), (0.96, 1.86, 0.74), RED, 0.03)
    kit.print("cola", (s, 1.10, d + 0.374), (0.88, 1.76), RED)


def propane(kit, at, length=2.6, r=0.46):
    with kit.on(at):
        kit.use(STEEL, 0.4)
        end = length / 2
        kit.lathe((0, 0.95, 0), ((0, -end), (0.5 * r, -end + 0.04), (0.86 * r, -end + 0.16), (r, -end + 0.36), (r, end - 0.36), (0.86 * r, end - 0.16), (0.5 * r, end - 0.04), (0, end)), WHITE, 22, X)
        kit.use(CEMENT, 0.4)
        for x in (-0.75, 0.75):
            kit.block((x, 0.22, 0), (0.24, 0.72, 0.72), CONCRETE, 0.015)
        kit.use(STEEL, 0.4)
        kit.lathe((0.15, 0.95 + r - 0.03, 0), ((0.17, 0), (0.17, 0.14), (0.15, 0.19), (0.0, 0.21)), WHITE * 0.9, 14)
        kit.pipe([(-0.3, 0.95 + r, 0), (-0.3, 1.0 + r, 0), (-0.3, 1.0 + r, -r - 0.12), (-0.3, 0.1, -r - 0.12)], 0.016, DARK)
        kit.print("danger", (0.1, 0.95, r + 0.012), (0.44, 0.31))


def drift(kit, spans, reach, seed, top=0.34):
    """Sand banked on the walls by the wind. Spans run round the building, each
    a start, an end and the largest height along it."""
    rng = np.random.default_rng(seed)
    phase = rng.uniform(0, 6, 4)
    kit.use(SAND, 0)
    # Its thin edge blends into the ground up close.
    kit.pane = 0 if kit.far else 2
    for p, q, share in spans:
        p, q = np.array(p, "f8"), np.array(q, "f8")
        length = np.linalg.norm(q - p)
        along = (q - p) / length
        out = np.array([along[1], -along[0]])
        n = max(4, int(length / (1.4 if kit.far else 0.35)))
        t = np.linspace(0, 1, n + 1)
        heap = 0.45 + 0.30 * np.sin(length * t * 1.1 + phase[0]) + 0.25 * np.sin(length * t * 2.7 + phase[1])
        heap = top * share * np.clip(heap, 0.12, 1) * np.clip(np.minimum(t, 1 - t) * length / 0.8, 0, 1) ** 0.6
        r = np.linspace(0, 1, 4 if kit.far else 8)
        wide = reach * (0.45 + 0.55 * heap / top) + 0.10
        ground = p[None, None] + along * (length * t[None, :, None]) + out * (r[:, None] * wide[None] - 0.06)[..., None]
        y = heap[None] * (1 - r[:, None]) ** 1.9 * (1 + 0.10 * np.sin(9 * r[:, None] + 3 * t[None] * length)) - 0.10 * r[:, None] ** 2
        points = np.stack([ground[..., 0], y, ground[..., 1]], -1)
        kit.grid(points, DUST, points[..., [0, 2]])
    kit.pane = 0


def plinth(kit, high=0.16):
    kit.use(CEMENT, 0.45)
    kit.block((0, high - 0.45, 0), (2 * FRONT + 0.14, 0.9, 2 * HALF + 0.14), CONCRETE, 0.02)


def around(front=0.35, right=1.0, back=0.9, left=0.7, x=FRONT + 0.07, z=HALF + 0.07):
    return (((x, -z), (x, z), front), ((-x, -z), (x, -z), right), ((-x, z), (-x, -z), back), ((x, z), (-x, z), left))


# Shops ------------------------------------------------------------------

def parts(kit):
    """A steel shed with a stepped front, a bay door and a wide shop window."""
    eave, rise = 3.55, 0.95
    top = lambda s: eave + rise * (1 - np.abs(s - HALF) / HALF)  # noqa: E731
    plinth(kit)
    front, right, back, left = walls(kit)
    with kit.on(*front[:2]):
        holes = [(0.55, 3.55, 0, 2.95), (4.35, 5.35, 0, 2.45), (5.95, 9.05, 0.85, 2.45)]
        sheeting(kit, 9.6, 0.05, 4.95, holes, RUST, RIB, 0.34, both=True)
        shutter(kit, 0.55, 3.55, 2.95, BONE * 0.85, 0.0)
        shop(kit, 9.6, back=2.6)
        door(kit, 4.35, 5.35, 2.45, TEAL, trim=0.09, kind=STEEL)
        window(kit, 5.95, 9.05, 0.85, 2.45, WHITE, (3, 1), room=True)
        # The false front hides the gable and carries the sign.
        kit.use(STEEL, 0.4)
        kit.block((4.8, 4.98, -0.02), (9.76, 0.08, 0.26), DARK * 1.3)
        for s in (0, 9.6):
            kit.block((s, 2.52, 0.0), (0.10, 4.9, 0.12), DARK * 1.3)
        kit.block((4.8, 4.15, 0.09), (4.9, 1.24, 0.07), DARK)
        kit.print("parts", (4.8, 4.15, 0.128), (4.76, 1.16))
        for s in (3.2, 4.8, 6.4):
            goose(kit, s, 4.86)
        pent(kit, 3.95, 9.55, 2.72, 1.05, 0.42, GALV, start=0.06)
        kit.use(STEEL, 0.4)
        for s in (4.05, 6.75, 9.45):
            kit.tube((s, 2.70, 1.0), (s, 2.25, 0.05), 0.022, DARK, sides=6)
            kit.tube((s, 2.72, 1.05), (s, 3.10, 0.05), 0.022, DARK, sides=6)
        kit.tube((3.95, 2.70, 1.02), (9.55, 2.70, 1.02), 0.024, DARK, sides=6)
        if not kit.far:
            tyres(kit, (6.25, 0.0, 0.62), 4)
            tyres(kit, (6.96, 0.0, 0.58), 3)
            tyre(kit, (7.66, 0.42, 0.42), 0.40, 0.24, np.array([0, 0.28, 0.96]))
            kit.print("poster", (3.95, 1.75, 0.045), (0.34, 0.47))
            kit.print("open", (5.05, 1.62, -0.12), (0.44, 0.19))
        kit.kind = STEEL
    for wall, length in ((right, 11.6), (left, 11.6)):
        with kit.on(*wall[:2]):
            sheeting(kit, length, 0.05, eave + 0.02, (), RUST, RIB, 0.42)
            for s in (3.0, 5.6, 8.2):
                louvre(kit, s - 0.7, s + 0.7, 2.45, 3.05, GALV)
    with kit.on(*right[:2]):
        condenser(kit, (3.1, 0.12, 0.55))
        meter(kit, 6.4, eave)
        downpipe(kit, 0.35, eave - 0.05)
        kit.kind = WOOD
        if not kit.far:
            pallet(kit, (8.6, 0, 0.62), 0.06)
            pallet(kit, (8.62, 0.145, 0.60), -0.05)
            crate(kit, (8.45, 0.29, 0.55), (0.70, 0.52, 0.60), 0.15)
        drum(kit, (9.9, 0, 0.45), BLUE)
        drum(kit, (10.5, 0, 0.52), RUST, 0.85)
    with kit.on(*left[:2]):
        downpipe(kit, 11.2, eave - 0.05)
        if not kit.far:
            kit.use(STEEL, 0.5)
            kit.block((3.4, 1.5, 0.05), (2.7, 1.2, 0.03), linear("2b3a3d"))
            kit.print("tyres", (3.4, 1.5, 0.068), (2.6, 1.12), linear("2b3a3d"))
            tyres(kit, (6.6, 0, 0.50), 5)
            tyres(kit, (7.35, 0, 0.46), 4)
    with kit.on(*back[:2]):
        sheeting(kit, 9.6, 0.05, eave + rise, [(3.9, 4.9, 0, 2.35)], RUST, RIB, 0.45, top=top)
        door(kit, 3.9, 4.9, 2.35, GREY, glass=False, kind=STEEL, trim=0.06)
    gable(kit, eave, rise, GALV, 0.38, WAVE, 0.5, -0.06)
    for x in (-3.4, -0.4):
        turbine(kit, (x, eave + rise - 0.03, 0))
    drift(kit, around(0.25, 0.9, 1.0, 1.0), 0.95, 3)


def goose(kit, s, h):
    """A gooseneck lamp over a sign."""
    kit.use(STEEL, 0.3)
    turn = np.linspace(0, np.pi * 0.85, 5 if kit.far else 9)
    path = [(s, h, 0.10)] + [(s, h + 0.26 * np.sin(t), 0.10 + 0.27 * (1 - np.cos(t))) for t in turn[1:]]
    kit.pipe(path, 0.014, DARK, 6)
    end = np.array(path[-1])
    kit.lathe(end, ((0.0, -0.03), (0.145, -0.108), (0.155, -0.11), (0.05, 0.0), (0.03, 0.05), (0.0, 0.05)), DARK, 14)
    kit.use(LAMP, 0)
    kit.lathe(end + (0, -0.05, 0), ((0, -0.06), (0.04, -0.05), (0.05, 0)), WHITE, 8)


def garage(kit):
    """Two service bays, one of them open, beside a small office."""
    high = 4.25
    plinth(kit, 0.12)
    front, right, back, left = walls(kit)
    with kit.on(*front[:2]):
        holes = [(0.55, 3.35, 0, 3.0), (3.95, 6.75, 0, 3.0), (7.15, 8.05, 0, 2.4), (8.35, 9.25, 1.0, 2.3)]
        sheeting(kit, 9.6, 0.05, high, holes, BLUE, RIB, 0.30)
        shutter(kit, 0.55, 3.35, 3.0, BONE * 0.9, 0.80, age=0.22)
        shutter(kit, 3.95, 6.75, 3.0, BONE * 0.9, 0.0, age=0.28)
        bay(kit, 0.3, 3.7)
        kit.use(INSIDE, 0)
        cave(kit, 7.0, 9.45, 0.16, 2.8, 2.0, BONE * 0.55)
        if not kit.far:
            shelves(kit, 8.3, 1.8, 1.7, -1.75, GOODS)
        door(kit, 7.15, 8.05, 2.4, WHITE * 0.9, trim=0.08, kind=STEEL)
        window(kit, 8.35, 9.25, 1.0, 2.3, WHITE, (1, 2), blind=0.35, room=True)
        kit.use(STEEL, 0.4)
        kit.block((4.8, high + 0.02, 0.0), (9.76, 0.14, 0.30), DARK * 1.3)
        for s in (0, 9.6):
            kit.block((s, 2.1, 0.0), (0.11, 4.2, 0.13), WHITE * 0.8)
        kit.block((4.0, 3.86, 0.09), (3.4, 0.90, 0.07), DARK)
        kit.print("service", (4.0, 3.86, 0.128), (3.28, 0.82))
        for s in (2.9, 5.1):
            goose(kit, s, 4.30)
        pent(kit, 6.95, 9.55, 2.62, 0.85, 0.30, GALV, start=0.06)
        kit.use(STEEL, 0.4)
        for s in (7.05, 9.45):
            kit.tube((s, 2.62, 0.85), (s, 2.95, 0.05), 0.02, DARK, sides=6)
        if not kit.far:
            tyres(kit, (3.66, 0, 0.72), 3)
            cylinder(kit, (6.86, 0.0, 0.20), RED)
            cylinder(kit, (7.02, 0.0, 0.42), linear("3f5b45"))
            kit.print("open", (8.80, 1.24, -0.085), (0.40, 0.17))
    for wall in (right, left):
        with kit.on(*wall[:2]):
            holes = [(2.2, 3.6, 1.35, 2.45), (4.6, 6.0, 1.35, 2.45)] if wall is right else [(5.4, 6.8, 1.35, 2.45)]
            sheeting(kit, 11.6, 0.05, high, holes, BLUE, RIB, 0.38)
            for a, b, c, d in holes:
                window(kit, a, b, c, d, WHITE, (2, 2), blind=kit.rng.uniform(0.3, 1))
            kit.use(STEEL, 0.4)
            kit.block((5.8, high + 0.02, 0), (11.7, 0.12, 0.24), DARK * 1.3)
    with kit.on(*right[:2]):
        meter(kit, 8.0, high)
        downpipe(kit, 0.4, high - 0.05, 0.16)
        condenser(kit, (6.9, 0.12, 0.55))
        drum(kit, (1.0, 0, 0.45), RUST, 0.8)
        drum(kit, (1.62, 0, 0.42), YELLOW)
        if not kit.far:
            jerrycan(kit, (2.15, 0.0, 0.36), 0.2, linear("4d5434"))
            jerrycan(kit, (2.36, 0.0, 0.40), 0.35, RED)
    with kit.on(*left[:2]):
        downpipe(kit, 11.2, high - 0.05, 0.16)
        # Waste oil stands in a tank on a cradle.
        kit.use(STEEL, 0.65)
        kit.lathe((3.2, 1.35, 0.48), ((0, -1.05), (0.42, -1.05), (0.44, -1.0), (0.44, 1.0), (0.42, 1.05), (0, 1.05)), linear("5d655c"), 20, X)
        for s in (2.5, 3.9):
            for d in (0.15, 0.81):
                kit.tube((s, -0.2, d), (s, 1.12, 0.48 + 0.7 * (d - 0.48)), 0.035, DARK, sides=6)
            kit.tube((s, 0.5, 0.15), (s, 0.5, 0.81), 0.025, DARK, sides=6)
        kit.pipe([(4.15, 1.0, 0.48), (4.45, 1.0, 0.48), (4.45, 0.55, 0.48)], 0.028, DARK)
        tyres(kit, (8.2, 0, 0.45), 6)
        tyres(kit, (8.95, 0, 0.42), 4)
        tyres(kit, (8.62, 0, 0.84), 2)
    with kit.on(*back[:2]):
        sheeting(kit, 9.6, 0.05, high, (), BLUE, RIB, 0.45)
        for s in (2.4, 4.8, 7.2):
            louvre(kit, s - 0.6, s + 0.6, 2.7, 3.3, GALV)
    flat_roof(kit, high - 0.12, GREY * 0.8)
    cooler(kit, (-2.6, high - 0.07, -1.8), (1.1, 0.95, 1.1))
    turbine(kit, (1.4, high - 0.07, 2.2))
    turbine(kit, (-1.4, high - 0.07, 2.2))
    drift(kit, around(0.10, 1.0, 0.8, 0.6), 0.9, 8)


def bay(kit, a, b):
    """The open bay: a pit of shade with a bench, a lift and shelves of parts."""
    kit.use(INSIDE, 0)
    cave(kit, a, b, 0.13, 3.6, 5.2, GREY * 0.55, -0.2)
    if kit.far:
        return
    s = (a + b) / 2
    for x in (a + 0.35, b - 0.35):
        kit.block((x, 1.6, -2.6), (0.22, 2.9, 0.26), YELLOW * 0.8, 0)
        kit.block((x + 0.45 * np.sign(s - x), 1.45, -2.3), (0.8, 0.10, 0.14), YELLOW * 0.7, 0)
    kit.block((s, 0.62, -4.85), (3.0, 0.95, 0.60), TIMBER * 0.7, 0)
    kit.block((s, 1.95, -5.12), (2.9, 1.3, 0.05), DARK, 0)
    for i in range(16):
        x, y = kit.rng.uniform(-1.3, 1.3), kit.rng.uniform(1.45, 2.5)
        kit.block((s + x, y, -5.07), (0.04 + 0.05 * kit.rng.random(), 0.25, 0.03), GALV * kit.rng.uniform(0.5, 1), 0)
    kit.block((s - 0.9, 0.55, -3.5), (0.62, 0.86, 0.46), RED * 0.8, 0)
    for k in range(5):
        kit.block((s - 0.9, 0.28 + 0.15 * k, -3.265), (0.56, 0.02, 0.02), GALV * 0.6, 0)
    kit.use(LAMP, 0)
    for d in (-1.6, -3.9):
        kit.block((s, 3.5, d), (1.3, 0.07, 0.18), WHITE, 0)


def store(kit):
    """The fuel office: painted clapboard under a gable, with a deep porch."""
    eave, rise = 3.25, 1.35
    top = lambda s: eave + rise * (1 - np.abs(s - HALF) / HALF)  # noqa: E731
    paint = CREAM * 0.92
    plinth(kit)
    front, right, back, left = walls(kit)
    with kit.on(*front[:2]):
        holes = [(0.9, 3.1, 0.9, 2.35), (4.25, 5.35, 0, 2.4), (6.4, 8.6, 0.9, 2.35)]
        clapboard(kit, 9.6, 0.16, eave, holes, paint)
        gable_boards(kit, 9.6, eave, top, paint)
        shop(kit, 9.6)
        window(kit, 0.9, 3.1, 0.9, 2.35, WHITE, (2, 2), 0.11, blind=0.22, room=True, kind=WOOD)
        window(kit, 6.4, 8.6, 0.9, 2.35, WHITE, (2, 2), 0.11, room=True, kind=WOOD)
        door(kit, 4.25, 5.35, 2.4, TEAL)
        corner(kit, 9.6, eave, WHITE)
        pent(kit, 0.0, 9.6, 2.62, 0.62, 0.30, RED, RIB, 0.45, 0.05)
        kit.use(WOOD, 0.5)
        for s in (0.12, 3.6, 6.0, 9.48):
            kit.block((s, 1.40, 0.56), (0.11, 2.45, 0.11), WHITE * 0.92, 0.012)
            kit.block((s, 0.22, 0.56), (0.17, 0.16, 0.17), WHITE * 0.85, 0.012)
            kit.block((s, 2.52, 0.56), (0.17, 0.08, 0.17), WHITE * 0.85, 0.012)
        kit.block((4.8, 2.58, 0.56), (9.6, 0.13, 0.08), WHITE * 0.9, 0.012)
        kit.block((4.8, 3.55, 0.07), (2.55, 0.78, 0.06), DARK)
        kit.print("fuel", (4.8, 3.55, 0.105), (2.46, 0.70))
        goose(kit, 4.8, 4.02)
        kit.use(CEMENT, 0.4)
        kit.block((4.8, -0.02, 0.36), (9.7, 0.30, 0.72), CONCRETE, 0.02)
        if not kit.far:
            icebox(kit, 9.0 - 0.2, 0.40)
            vending(kit, 5.92, 0.40)
            bench(kit, 2.0, 1.7, 0.36)
            kit.print("open", (4.80, 1.62, -0.13), (0.42, 0.18))
            kit.print("poster", (3.75, 1.75, 0.045), (0.32, 0.45))
    for wall in (right, left):
        with kit.on(*wall[:2]):
            holes = [(2.0, 3.1, 1.0, 2.35), (5.2, 6.3, 1.0, 2.35), (8.4, 9.5, 1.0, 2.35)]
            clapboard(kit, 11.6, 0.16, eave, holes, paint, 0.45)
            for a, b, c, d in holes:
                window(kit, a, b, c, d, WHITE, (1, 2), 0.10, blind=kit.rng.uniform(0.2, 1), kind=WOOD)
            corner(kit, 11.6, eave, WHITE)
    with kit.on(*right[:2]):
        meter(kit, 6.9, eave)
        downpipe(kit, 0.4, eave - 0.08, 0.50)
        kit.use(WOOD, 0.8)
        if not kit.far:
            crate(kit, (4.1, 0, 0.45), (0.80, 0.50, 0.55), 0.08)
            crate(kit, (4.2, 0.51, 0.42), (0.55, 0.36, 0.42), -0.16)
    with kit.on(*left[:2]):
        downpipe(kit, 11.2, eave - 0.08, 0.50)
        propane(kit, (4.2, 0, 0.55 + 0.1), 2.4, 0.42)
        kit.use(ZINC, 0.3)
        kit.block((7.3, 1.75, 0.34), (0.66, 0.46, 0.56), GALV * 0.95, 0.02)
        if not kit.far:
            for s in np.arange(7.04, 7.58, 0.055):
                kit.block((s, 1.75, 0.625), (0.02, 0.38, 0.012), DARK, 0)
    with kit.on(*back[:2]):
        clapboard(kit, 9.6, 0.16, eave, [(6.8, 7.8, 0, 2.3)], paint, 0.5)
        gable_boards(kit, 9.6, eave, top, paint)
        door(kit, 6.8, 7.8, 2.3, TEAL, glass=False)
        corner(kit, 9.6, eave, WHITE)
    gable(kit, eave, rise, RED * 0.9, 0.40, RIB, 0.5)
    kit.use(CEMENT, 0.4)
    kit.block((-2.6, eave + rise + 0.05, 1.4), (0.5, 1.3, 0.5), linear("8a5a45"), 0.02)
    kit.use(ZINC, 0.4)
    kit.tube((-2.6, eave + rise + 0.68, 1.4), (-2.6, eave + rise + 0.95, 1.4), 0.10, DARK, sides=10)
    drift(kit, around(0.0, 0.9, 1.0, 0.8), 0.9, 12)


def gable_boards(kit, width, eave, top, colour, pitch=0.152):
    kit.use(WOOD, 0.4)
    for a in np.arange(eave, float(top(np.array([width / 2]))[0]) - 0.05, pitch):
        half = width / 2 * (1 - (a - eave) / (top(np.array([width / 2]))[0] - eave))
        points = np.array([(width / 2 - half, a, 0.030), (width / 2 + half, a, 0.030), (width / 2 + half, a + pitch, 0.007), (width / 2 - half, a + pitch, 0.007)])
        kit.add(points, [(0, 1, 2, 3)], colour * kit.rng.uniform(0.92, 1.05), uv=points[:, :2] + kit.rng.uniform(0, 3, 2))


def corner(kit, width, high, colour):
    kit.use(WOOD, 0.45)
    for s in (0.05, width - 0.05):
        kit.block((s, (high + 0.16) / 2, 0.022), (0.12, high - 0.16, 0.055), colour * 0.92, 0.008)


def cafe(kit):
    """Thick adobe with timber beams through the wall and a shaded terrace."""
    high = 3.75
    plinth(kit, 0.12)
    front, right, back, left = walls(kit)
    frames = linear("2f7f86")
    openings = {
        0: [(0.9, 2.9, 0.95, 2.3), (4.2, 5.3, 0, 2.4), (6.5, 8.6, 0.95, 2.3)],
        1: [(2.4, 3.6, 1.05, 2.25), (6.6, 7.8, 1.05, 2.25)], 2: [(4.2, 5.2, 0, 2.3)], 3: [(3.0, 4.4, 1.05, 2.25), (7.4, 8.8, 1.05, 2.25)],
    }
    for i, wall in enumerate((front, right, back, left)):
        with kit.on(*wall[:2]):
            plaster(kit, wall[2], 0.05, high + (0.75 if i == 0 else 0), openings[i], ADOBE, 1.3 * i + 0.4)
            # The parapet of the front needs a back.
            if i == 0:
                kit.block((4.8, high + 0.30, -0.33), (9.5, 0.75, 0.06), ADOBE, 0)
            kit.use(WOOD, 0.75)
            for s in np.arange(0.8, wall[2] - 0.4, 1.17 if not kit.far else 2.34):
                kit.tube((s, high - 0.52, -0.1), (s, high - 0.52, 0.34 + kit.rng.uniform(-0.05, 0.06)), 0.085, TIMBER * 0.75, sides=10)
    with kit.on(*front[:2]):
        shop(kit, 9.6, high=2.9)
        with kit.on((0, 0, -0.14)):
            window(kit, 0.9, 2.9, 0.95, 2.3, frames, (3, 1), room=True, kind=WOOD)
            window(kit, 6.5, 8.6, 0.95, 2.3, frames, (3, 1), blind=0.25, room=True, kind=WOOD)
            door(kit, 4.2, 5.3, 2.4, frames, trim=0)
        kit.use(WOOD, 0.7)
        for i in range(5):
            kit.block((4.8 + kit.rng.uniform(-0.05, 0.05), 3.40 + 0.235 * i, 0.09), (3.5, 0.225, 0.05), linear("c4ad80") * kit.rng.uniform(0.85, 1.1), 0.006)
        kit.print("cafe", (4.8, 3.87, 0.118), (2.95, 1.15), linear("c4ad80"))
        # A pole shelter with split sticks laid across it.
        kit.use(WOOD, 0.85)
        for s in (0.25, 3.45, 6.15, 9.35):
            kit.tube((s, -0.2, 0.58), (s, 2.75, 0.56), 0.075, TIMBER, r1=0.062, sides=10)
        kit.tube((0.0, 2.80, 0.57), (9.6, 2.82, 0.57), 0.075, TIMBER * 0.9, sides=10)
        for s in np.arange(0.05, 9.6, 0.42 if kit.far else 0.105):
            j = kit.rng.uniform(-0.05, 0.05, 2)
            kit.tube((s, 2.90, -0.05), (s + j[0], 2.87, 0.72 + j[1]), 0.026 if not kit.far else 0.05, TIMBER * kit.rng.uniform(0.75, 1.25), sides=5)
        if not kit.far:
            kit.block((5.85, 1.62, 0.05), (0.60, 0.91, 0.04), TIMBER)
            kit.print("menu", (5.85, 1.62, 0.073), (0.56, 0.87))
            bench(kit, 1.9, 1.8, 0.36)
            bench(kit, 7.6, 1.8, 0.36)
            kit.use(LAMP, 0)
            for i in range(24):
                s = 0.3 + 9.0 * i / 23
                kit.lathe((s, 2.62 - 0.12 * np.sin(np.pi * ((s - 0.25) % 3.05) / 3.05), 0.60), ((0, -0.045), (0.026, 0), (0, 0.03)), WHITE, 6)
            kit.use(RUBBER, 0.3)
            for a, b in ((0.25, 3.45), (3.45, 6.15), (6.15, 9.35)):
                kit.rope((a, 2.66, 0.60), (b, 2.66, 0.60), 0.12, 0.006, BLACK, 8)
    for wall, i in ((right, 1), (left, 3)):
        with kit.on(*wall[:2]):
            for a, b, c, d in openings[i]:
                with kit.on((0, 0, -0.14)):
                    window(kit, a, b, c, d, frames, (2, 1), blind=kit.rng.uniform(0.3, 0.9), kind=WOOD)
                kit.use(WOOD, 0.75)
                kit.block(((a + b) / 2, d + 0.09, 0.03), (b - a + 0.5, 0.18, 0.12), TIMBER * 0.8, 0.02)
    with kit.on(*right[:2]):
        meter(kit, 4.6, high - 0.7)
        condenser(kit, (9.6, 0.12, 0.55))
        drum(kit, (5.9, 0, 0.45), GREY, 0.7)
    with kit.on(*left[:2]):
        if not kit.far:
            kit.kind = WOOD
            crate(kit, (5.7, 0, 0.45), (0.74, 0.56, 0.52), -0.1)
            crate(kit, (6.4, 0, 0.42), (0.52, 0.40, 0.44), 0.2)
        kit.use(PLASTER, 0.4)
        # The oven flue.
        kit.block((10.2, 2.6, 0.16), (1.0, 5.2, 0.44), ADOBE * 0.97, 0.09)
        kit.use(CEMENT, 0.9)
        kit.block((10.2, 5.24, 0.16), (0.8, 0.10, 0.30), DARK, 0.03)
    with kit.on(*back[:2]):
        with kit.on((0, 0, -0.14)):
            door(kit, 4.2, 5.2, 2.3, frames, glass=False, trim=0)
    flat_roof(kit, high - 0.35, ADOBE * 0.8, -0.3)
    cooler(kit, (-1.5, high - 0.30, 0.8), (1.15, 1.0, 1.15))
    kit.use(ZINC, 0.4)
    kit.pipe([(-3.6, high - 0.3, -2.0), (-3.6, high + 0.9, -2.0)], 0.16, GALV, 12)
    kit.lathe((-3.6, high + 0.95, -2.0), ((0.24, 0), (0.24, 0.03), (0.0, 0.17)), GALV, 14)
    drift(kit, around(0.2, 0.9, 1.0, 0.9), 0.95, 21)


def trading(kit):
    """The oldest building in town: bare boards behind a square false front."""
    eave, rise = 3.35, 1.0
    top = lambda s: eave + rise * (1 - np.abs(s - HALF) / HALF)  # noqa: E731
    bare = linear("8d7a66")
    plinth(kit)
    front, right, back, left = walls(kit)
    with kit.on(*front[:2]):
        holes = [(0.85, 3.05, 0.85, 2.35), (4.2, 5.4, 0, 2.45), (6.55, 8.75, 0.85, 2.35)]
        clapboard(kit, 9.6, 0.16, 5.0, holes, bare, 0.72, 0.19)
        kit.block((4.8, 4.2, -0.04), (9.5, 1.6, 0.04), bare * 0.8, 0)
        shop(kit, 9.6)
        trim = linear("6d3b28")
        window(kit, 0.85, 3.05, 0.85, 2.35, trim, (3, 2), 0.12, room=True, kind=WOOD)
        window(kit, 6.55, 8.75, 0.85, 2.35, trim, (3, 2), 0.12, room=True, kind=WOOD)
        door(kit, 4.2, 5.4, 2.45, trim)
        kit.use(WOOD, 0.6)
        kit.block((4.8, 5.06, 0.05), (9.9, 0.14, 0.34), trim, 0.02)
        kit.block((4.8, 4.93, 0.06), (9.8, 0.10, 0.18), trim * 0.9, 0.015)
        for s in (0.05, 9.55):
            kit.block((s, 2.6, 0.03), (0.15, 4.9, 0.07), trim, 0.01)
        if not kit.far:
            for s in np.arange(0.5, 9.4, 0.7):
                kit.block((s, 4.80, 0.11), (0.09, 0.20, 0.14), trim, 0.012)
        kit.block((4.8, 4.05, 0.09), (4.0, 1.02, 0.06), DARK)
        kit.print("post", (4.8, 4.05, 0.125), (3.9, 1.0 * 3.9 / 3.16 * 0.80))
        # Boardwalk, posts and a sagging iron roof.
        kit.use(WOOD, 0.9)
        for s in np.arange(0.07, 9.6, 0.57 if kit.far else 0.19):
            kit.block((s, 0.16, 0.36), (0.18 if not kit.far else 0.56, 0.05, 0.74), bare * kit.rng.uniform(0.75, 1.15), 0.004)
        kit.block((4.8, 0.06, 0.70), (9.6, 0.20, 0.06), bare * 0.8, 0)
        for s in (0.15, 2.45, 4.0, 5.6, 7.15, 9.45):
            kit.block((s, 1.42, 0.60), (0.12, 2.50, 0.12), bare * 0.9, 0.012)
            if not kit.far:
                for side in (-1, 1):
                    kit.tube((s + 0.02 * side, 2.18, 0.60), (s + 0.42 * side, 2.62, 0.60), 0.032, bare * 0.85, sides=5)
        kit.block((4.8, 2.68, 0.60), (9.6, 0.14, 0.10), bare * 0.9, 0.01)
        pent(kit, -0.05, 9.65, 2.74, 0.78, 0.45, GALV * 0.95, WAVE, 0.72, 0.04)
        if not kit.far:
            bench(kit, 1.9, 1.7, 0.34)
            kit.use(WOOD, 0.7)
            for s, d in ((6.2, 0.34), (9.05, 0.36)):
                kit.lathe((s, 0.18, d), ((0, 0), (0.21, 0), (0.27, 0.22), (0.29, 0.42), (0.27, 0.62), (0.21, 0.84), (0.19, 0.84), (0.18, 0.80), (0, 0.80)), TIMBER, 16)
                kit.use(STEEL, 0.8)
                for y in (0.14, 0.27, 0.57, 0.70):
                    r = np.interp(y, (0, 0.22, 0.42, 0.62, 0.84), (0.21, 0.27, 0.29, 0.27, 0.21)) + 0.004
                    kit.lathe((s, 0.18 + y, d), ((r, -0.02), (r, 0.02)), DARK, 16)
                kit.use(WOOD, 0.7)
            kit.use(STEEL, 0.4)
            kit.block((3.65, 1.42, 0.16), (0.46, 0.60, 0.26), linear("24506e"), 0.02)
            kit.print("mail", (3.65, 1.52, 0.296), (0.40, 0.21))
            kit.print("poster", (5.85, 1.70, 0.05), (0.34, 0.47))
            kit.print("open", (4.80, 1.72, -0.13), (0.42, 0.18))
    for wall in (right, left):
        with kit.on(*wall[:2]):
            holes = [(3.2, 4.4, 1.05, 2.3), (7.4, 8.6, 1.05, 2.3)]
            boarding(kit, 11.6, 0.16, eave, holes, bare, 0.75)
            for a, b, c, d in holes:
                window(kit, a, b, c, d, linear("6d3b28"), (2, 2), 0.10, blind=kit.rng.uniform(0, 0.8), kind=WOOD)
    with kit.on(*right[:2]):
        downpipe(kit, 0.5, eave - 0.08, 0.42)
        cable(kit, (5.9, 0, 0.50))
        drum(kit, (9.6, 0, 0.42), RUST, 0.9)
    with kit.on(*left[:2]):
        meter(kit, 5.4, eave)
        if not kit.far:
            # Firewood under the eave, stacked between two stakes.
            kit.use(WOOD, 0.95)
            for row in range(6):
                for i in range(12 - row % 2):
                    s = 1.0 + 0.155 * i + 0.075 * (row % 2)
                    kit.tube((s, 0.09 + 0.135 * row, 0.10), (s + kit.rng.uniform(-0.02, 0.02), 0.09 + 0.135 * row, 0.52 + kit.rng.uniform(-0.05, 0.05)), kit.rng.uniform(0.055, 0.075), TIMBER * kit.rng.uniform(0.7, 1.4), sides=6)
    with kit.on(*back[:2]):
        boarding(kit, 9.6, 0.16, eave, [(3.8, 4.8, 0, 2.3)], bare, 0.8, top=top)
        door(kit, 3.8, 4.8, 2.3, linear("6d3b28"), glass=False)
    gable(kit, eave, rise, GALV * 0.9, 0.35, WAVE, 0.75, -0.08)
    kit.use(ZINC, 0.8)
    kit.pipe([(-3.0, eave + 0.3, -2.2), (-3.0, eave + rise + 1.0, -2.2)], 0.10, DARK, 10)
    kit.lathe((-3.0, eave + rise + 1.04, -2.2), ((0.19, 0), (0.19, 0.02), (0.0, 0.14)), DARK, 12)
    drift(kit, around(0.0, 1.0, 1.0, 0.9), 1.0, 30, 0.40)


def cable(kit, at):
    """An empty cable drum on its side."""
    kit.use(WOOD, 0.85)
    kit.lathe(at, ((0.0, 0.0), (0.52, 0.0), (0.52, 0.06), (0.24, 0.06), (0.24, 0.52), (0.52, 0.52), (0.52, 0.58), (0.0, 0.58)), TIMBER, 20)


# The forecourt ----------------------------------------------------------

def girder(kit, a, b, size, colour):
    """An I-beam between two points at the same height."""
    a, b = np.asarray(a, "f8"), np.asarray(b, "f8")
    w, h = size
    long = np.linalg.norm(b - a)
    with kit.on((a + b) / 2, (b - a) / long, Y):
        kit.block((0, 0, 0), (long, h, 0.02), colour, 0)
        for y in (-h / 2, h / 2):
            kit.block((0, y, 0), (long, 0.022, w), colour, 0)


def pump(kit, at):
    """A dispenser with a nozzle, a hose and a display on each side."""
    with kit.on(at):
        kit.use(CEMENT, 0.3)
        kit.block((0, 0.04, 0), (0.72, 0.10, 0.98), CONCRETE, 0.012)
        kit.use(STEEL, 0.22)
        kit.block((0, 0.52, 0), (0.50, 0.88, 0.80), WHITE, 0.025)
        kit.block((0, 1.40, 0), (0.44, 0.70, 0.76), RED, 0.035)
        kit.block((0, 0.985, 0), (0.54, 0.055, 0.84), DARK, 0.01)
        for z in (-0.36, 0.36):
            kit.block((0, 1.90, z), (0.09, 0.36, 0.05), DARK, 0.01)
        kit.block((0, 2.15, 0), (0.30, 0.30, 0.92), TEAL, 0.05)
        for side in (-1, 1):
            with kit.on((0, 0, 0), np.array([0, 0, -side]), Y):
                kit.print("pump", (-0.10, 1.42, 0.226), (0.42, 0.56), WHITE)
                kit.print("logo", (0, 2.15, 0.155), (0.22, 0.22), TEAL)
                kit.use(STEEL, 0.24)
                kit.block((0, 0.52, 0.254), (0.70, 0.76, 0.014), WHITE * 0.93, 0)
                if kit.far:
                    continue
                for y in np.arange(0.22, 0.42, 0.045):
                    kit.block((0, y, 0.263), (0.42, 0.016, 0.012), DARK, 0)
                # The nozzle hangs in a boot at the end of the cabinet.
                kit.use(RUBBER, 0.3)
                kit.block((0.31, 1.30, 0.235), (0.13, 0.34, 0.10), BLACK, 0.02)
                kit.block((0.31, 1.44, 0.30), (0.055, 0.20, 0.06), BLACK, 0.015, 0.0)
                kit.use(ZINC, 0.2)
                kit.tube((0.31, 1.50, 0.31), (0.31, 1.62, 0.275), 0.017, GALV, sides=7)
                kit.tube((0.31, 1.62, 0.275), (0.31, 1.66, 0.22), 0.015, GALV, sides=7)
                kit.use(RUBBER, 0.3)
                t = np.linspace(0, 1, 15)
                high = np.array([0.40, 1.98, 0.10])
                low = np.array([0.31, 1.34, 0.31])
                path = high + (low - high) * t[:, None]
                path[:, 1] -= 4 * t * (1 - t) * 0.92
                path[:, 2] += 4 * t * (1 - t) * 0.16
                path[:, 0] += 4 * t * (1 - t) * 0.10
                kit.pipe(list(path), 0.016, BLACK * 1.2, 7)
                kit.use(ZINC, 0.3)
                kit.tube((0.36, 1.98, 0.10), (0.42, 1.98, 0.10), 0.024, GALV, sides=8)


def canopy(kit):
    """The fuel canopy: columns, girders, purlins and an iron deck behind a
    panelled fascia. The pumps stand on four islands beneath it."""
    low, half = 5.28, 6.0
    for x in (-5, 5):
        for z in (-5, 5):
            kit.use(STEEL, 0.32)
            kit.block((x, 2.55, z), (0.26, 5.3, 0.26), WHITE, 0.025)
            kit.block((x, 0.20, z), (0.50, 0.035, 0.50), DARK, 0.006)
            for y, c in ((0.62, YELLOW), (0.86, BLACK), (1.10, YELLOW)):
                kit.block((x, y, z), (0.268, 0.24, 0.268), c, 0.025)
            if not kit.far:
                kit.use(ZINC, 0.3)
                for a in (-0.19, 0.19):
                    for b in (-0.19, 0.19):
                        kit.tube((x + a, 0.20, z + b), (x + a, 0.27, z + b), 0.018, GALV, sides=6)
                kit.use(STEEL, 0.4)
                for u in (X, Z):
                    for s in (-1, 1):
                        a = np.array([x, low - 0.42, z]) + 0.13 * s * u
                        kit.add([a - Y * 0.12, a + Y * 0.30, a + Y * 0.30 + 0.34 * s * u], [(0, 1, 2), (2, 1, 0)], WHITE)
        girder(kit, (x, low - 0.02, -half + 0.1), (x, low - 0.02, half - 0.1), (0.20, 0.34), WHITE * 0.92)
        # Downpipe on the rear column.
        kit.use(ZINC, 0.4)
        kit.pipe([(x + 0.19 * np.sign(x), low + 0.1, 5), (x + 0.19 * np.sign(x), 0.15, 5)], 0.045, WHITE * 0.85, 8)
    kit.use(STEEL, 0.35)
    for z in (-5, -1.7, 1.7, 5):
        girder(kit, (-half + 0.1, low + 0.27, z), (half - 0.1, low + 0.27, z), (0.16, 0.24), WHITE * 0.88)
    if not kit.far:
        kit.use(ZINC, 0.35)
        for x in np.arange(-5.4, 5.5, 1.35):
            kit.block((x, low + 0.44, 0), (0.06, 0.09, 2 * half - 0.2), GALV * 0.9, 0)
    # Deck: ribbed iron seen from below, a plain sheet above.
    with kit.on((-half, low + 0.49, -half), X, Z):
        sheeting(kit, 2 * half, 0, 2 * half, (), WHITE * 0.95, RIB, 0.22, 1.2)
    kit.use(ZINC, 0.5)
    kit.block((0, low + 0.60, 0), (2 * half - 0.05, 0.05, 2 * half - 0.05), GREY, 0)
    for i, (u, sign) in enumerate(((X, True), (-Z, False), (-X, True), (Z, False))):
        with kit.on(np.cross(u, Y) * half - u * half, u, Y):
            count = 8
            for k in range(count):
                s = (k + 0.5) * 2 * half / count
                kit.use(STEEL, float(np.clip(0.28 + kit.rng.uniform(-0.12, 0.16), 0, 1)))
                kit.block((s, low + 0.42, 0.03), (2 * half / count - 0.008, 0.80, 0.05), linear("2c6470") * kit.rng.uniform(0.93, 1.05), 0.006)
            kit.use(STEEL, 0.3)
            kit.block((half, low + 0.85, 0.0), (2 * half + 0.16, 0.07, 0.18), WHITE * 0.95, 0.012)
            kit.block((half, low + 0.00, 0.045), (2 * half + 0.12, 0.10, 0.09), YELLOW, 0.012)
            if sign:
                kit.print("canopy", (half, low + 0.44, 0.060), (9.9, 0.725), linear("2c6470"))
            else:
                kit.print("logo", (half, low + 0.44, 0.060), (0.62, 0.62), linear("2c6470"))
    for x in (-2.6, 2.6):
        for z in (-3.35, 0, 3.35):
            kit.use(STEEL, 0.25)
            kit.block((x, low + 0.10, z), (0.62, 0.12, 0.62), WHITE, 0.03)
            kit.use(LAMP, 0)
            kit.block((x, low + 0.035, z), (0.50, 0.03, 0.50), WHITE, 0)
        if not kit.far:
            kit.use(ZINC, 0.3)
            kit.pipe([(x, low + 0.20, -5), (x, low + 0.20, 5)], 0.017, GALV, 5)
    for x in (-5, 5):
        for z in (-3.85, 3.85):
            side = np.sign(z)
            kit.use(CEMENT, 0.35)
            kit.block((x, -0.10, z), (1.15, 0.52, 3.5), CONCRETE, 0.05)
            kit.use(STEEL, 0.45)
            for w in (-0.585, 0.585):
                kit.block((x + w, 0.09, z), (0.02, 0.16, 3.36), YELLOW, 0)
            pump(kit, (x, 0.16, z - 0.65 * side))
            kit.use(STEEL, 0.5)
            for a in (-0.36, 0.36):
                kit.pipe([(x + a, 0.05, z - 1.55 * side), (x + a, 0.98, z - 1.55 * side)], 0.055, YELLOW, 12)
            kit.pipe([(x - 0.36, 0.98, z - 1.55 * side), (x + 0.36, 0.98, z - 1.55 * side)], 0.055, YELLOW, 12)
            if kit.far:
                continue
            kit.use(STEEL, 0.5)
            kit.lathe((x + 0.12, 0.16, z + 0.45 * side), ((0, 0), (0.20, 0), (0.22, 0.04), (0.22, 0.70), (0.23, 0.72), (0.20, 0.72), (0.18, 0.55), (0, 0.55)), DARK * 1.6, 16)
            kit.use(RUBBER, 0.3)
            kit.block((x - 0.30, 0.30, z + 0.42 * side), (0.24, 0.26, 0.24), BLUE, 0.03)
            kit.use(WOOD, 0.5)
            kit.tube((x - 0.30, 0.30, z + 0.42 * side), (x - 0.42, 0.95, z + 0.46 * side), 0.012, TIMBER, sides=6)
    for x in (-5, 5):
        for z in (-3.85, 3.85):
            px, pz = 0.6, 1.78
            drift(kit, (((x + px, z - pz), (x + px, z + pz), 0.8), ((x - px, z + pz), (x - px, z - pz), 0.5), ((x - px, z - pz), (x + px, z - pz), 0.7)), 0.42, int(40 + x + z), 0.15)


def totem(kit):
    """The price board at the side of the street."""
    kit.use(CEMENT, 0.4)
    kit.block((0, 0.02, 0), (0.75, 0.55, 2.1), CONCRETE, 0.04)
    kit.use(STEEL, 0.4)
    for z in (-0.72, 0.72):
        kit.block((0, 2.75, z), (0.16, 5.2, 0.16), WHITE * 0.9, 0.02)
    kit.block((0, 3.45, 0), (0.24, 2.40, 1.52), DARK, 0.03)
    kit.block((0, 5.35, 0), (0.22, 1.30, 1.95), linear("2c6470"), 0.06)
    for side in (-1, 1):
        with kit.on((0, 0, 0), np.array([0, 0, -side]), Y):
            kit.print("prices", (0, 3.45, 0.126), (1.40, 2.28), WHITE)
            kit.print("logo", (0, 5.35, 0.116), (1.14, 1.14), linear("2c6470"))
    drift(kit, (((0.4, -1.05), (0.4, 1.05), 1), ((-0.4, 1.05), (-0.4, -1.05), 0.7)), 0.5, 77, 0.22)


def line(kit):
    """Power poles behind the west row, 27 m apart, and the wires they carry."""
    poles = (-27, 0, 27)
    for z in poles:
        kit.use(WOOD, 0.85)
        kit.tube((0, -0.5, z), (0, 8.4, z), 0.15, TIMBER * 0.72, r1=0.105, sides=12)
        kit.block((0.12, 7.75, z), (0.10, 0.12, 2.3), TIMBER * 0.8, 0.012)
        kit.use(STEEL, 0.4)
        for side in (-1, 1):
            kit.tube((0.13, 7.72, z + 0.75 * side), (0.05, 7.15, z), 0.012, GALV, sides=5)
        kit.use(RUBBER, 0.1)
        for w in (-1.0, -0.35, 1.0):
            kit.lathe((0.12, 7.81, z + w), ((0.018, 0), (0.018, 0.05), (0.05, 0.06), (0.035, 0.10), (0.05, 0.11), (0.03, 0.17), (0, 0.18)), WHITE * 0.7, 8)
        if not kit.far:
            for k in range(9):
                kit.use(ZINC, 0.5)
                kit.tube((0.10 * (-1) ** k, 2.4 + 0.45 * k, z), (0.27 * (-1) ** k, 2.42 + 0.45 * k, z), 0.011, GALV, sides=5)
    kit.use(STEEL, 0.45)
    kit.lathe((0.36, 6.05, 0), ((0, 0), (0.20, 0), (0.22, 0.03), (0.22, 0.85), (0.20, 0.90), (0, 0.94)), GREY, 16)
    kit.block((0.16, 6.5, 0), (0.14, 0.5, 0.12), DARK, 0)
    if kit.far:
        return
    kit.use(RUBBER, 0.3)
    for a, b in zip(poles[:-1], poles[1:]):
        for w in (-1.0, -0.35, 1.0):
            kit.rope((0.12, 7.98, a + w), (0.12, 7.98, b + w), 0.62, 0.017, DARK, 14)
        kit.rope((0.1, 6.7, a), (0.1, 6.7, b), 0.5, 0.020, DARK, 14)


# The ore yard -----------------------------------------------------------

def crusher(kit, height):
    """A hopper and bin on a braced tower, with a cabin on the top floor."""
    paint = linear("8f4a32")
    levels = range(0, height - 3, 4)
    for level in levels:
        for side in (-1, 1):
            for face in (-1, 1):
                kit.use(STEEL, 0.55)
                foot = np.array([3.0 * side, level, 3.0 * face])
                kit.block(foot + (0, 2.0 if level else 1.6, 0), (0.05, 4.0 if level else 4.8, 0.34), paint, 0)
                for x in (-0.17, 0.17):
                    kit.block(foot + (x, 2.0 if level else 1.6, 0), (0.03, 4.0 if level else 4.8, 0.36), paint, 0)
                if level == 0:
                    kit.use(CEMENT, 0.5)
                    kit.block(foot + (0, -0.05, 0), (0.95, 0.75, 0.95), CONCRETE, 0.05)
                kit.use(STEEL, 0.6)
                if not kit.far:
                    for y in (0.35, 3.72):
                        kit.block(foot + (0, y, -0.20 * face), (0.50, 0.44, 0.018), paint * 0.9, 0)
                        kit.block(foot + (-0.20 * side, y, 0), (0.018, 0.44, 0.50), paint * 0.9, 0)
        for u in (X, Z, -X, -Z):
            with kit.on((0, level, 0), u, Y):
                for s in (-1, 1):
                    kit.tube((-2.9 * s, 0.3, 3.0), (2.9 * s, 3.7, 3.0 + 0.04 * s), 0.055, GREY * 0.8, sides=6)
                kit.block((0, 3.86, 3.0), (6.1, 0.26, 0.05), paint, 0)
                for y in (3.74, 3.99):
                    kit.block((0, y, 3.0), (6.1, 0.025, 0.18), paint, 0)
                # Toe board and two rails round every floor.
                kit.use(STEEL, 0.5)
                kit.block((0, 4.11, 3.48), (6.96, 0.12, 0.012), YELLOW * 0.85, 0)
                for y in (4.55, 5.05):
                    kit.tube((-3.48, y, 3.48), (3.48, y, 3.48), 0.022, YELLOW, sides=6)
                for s in np.linspace(-3.48, 3.48, 3 if kit.far else 6):
                    kit.tube((s, 4.0, 3.48), (s, 5.05, 3.48), 0.022, YELLOW, sides=6)
        # Open grating.
        kit.use(ZINC, 0.55)
        floor(kit, level + 4.03, 3.5, 0.95 + 0.5 if level == 0 else 2.92)
    for side in (-1, 1):
        for face in (-1, 1):
            kit.block((3.0 * side, height - 0.6, 3.0 * face), (0.36, 1.2, 0.36), paint, 0)
    # A ladder in hoops up one side.
    kit.use(STEEL, 0.4)
    for z in (-0.22, 0.22):
        kit.tube((3.62, -0.1, 1.7 + z), (3.62, height + 0.9, 1.7 + z), 0.022, YELLOW, sides=6)
    if not kit.far:
        for y in np.arange(0.3, height + 0.8, 0.32):
            kit.tube((3.62, y, 1.48), (3.62, y, 1.92), 0.012, YELLOW, sides=5, caps=False)
        for y in np.arange(2.6, height + 0.9, 1.05):
            turn = np.linspace(-np.pi / 2, np.pi / 2, 7)
            hoop = [(3.62 + 0.62 * np.cos(t), y, 1.7 + 0.34 * np.sin(t)) for t in turn]
            kit.pipe(hoop, 0.012, YELLOW, 4)
    # Hopper, chute and ribbed bin.
    kit.use(STEEL, 0.75)
    kit.lathe((0, 0, 0), ((0.42, 2.7), (0.42, 3.5), (0.95, 4.0), (2.75, 7.8), (2.82, 8.0)), paint * 0.85, 24)
    kit.lathe((0, 0, 0), ((0.40, 3.5), (0.40, 2.7)), DARK, 24)
    if not kit.far:
        for i in range(12):
            a = 2 * np.pi * i / 12
            r = np.array([np.cos(a), 0, np.sin(a)])
            kit.tube(r * 0.98 + (0, 4.05, 0), r * 2.80 + (0, 7.85, 0), 0.05, paint * 0.8, sides=5)
    kit.use(ZINC, 0.55)
    rings = np.arange(8.0, height - 0.2, 0.8 if kit.far else 0.4)
    shell = [(2.80 + (0.035 if i % 2 else 0), y) for i, y in enumerate(np.linspace(8.0, height - 0.25, len(rings) * (1 if kit.far else 6)))]
    kit.lathe((0, 0, 0), shell, GALV * 0.92, 32)
    kit.use(STEEL, 0.6)
    for y in np.arange(9.2, height - 0.5, 2.4):
        kit.lathe((0, 0, 0), ((2.84, y - 0.07), (2.92, y - 0.06), (2.92, y + 0.06), (2.84, y + 0.07)), paint, 32)
    # The top floor and its cabin.
    kit.use(STEEL, 0.45)
    kit.block((0, height, 0), (7.3, 0.30, 7.3), YELLOW * 0.9, 0.03)
    base = height + 0.15
    for u, span in ((X, 1), (-Z, 1), (-X, 1), (Z, 1)):
        with kit.on(np.cross(u, Y) * 2.0 - u * 2.0 + Y * base, u, Y):
            hole = [(0.5, 3.5, 1.0, 2.0)]
            sheeting(kit, 4.0, 0, 2.7, hole, RUST * 0.95, RIB, 0.5, 1.0)
            window(kit, 0.5, 3.5, 1.0, 2.0, WHITE * 0.8, (3, 1))
    with kit.on((-2.35, base + 2.72, 2.35), X, np.array([0, 0.12, -1]) / np.hypot(1, 0.12)):
        sheeting(kit, 4.7, 0, 4.75, (), GALV, WAVE, 0.55, both=True)
    kit.use(STEEL, 0.4)
    for u in (X, Z, -X, -Z):
        with kit.on((0, base, 0), u, Y):
            for y in (0.5, 1.0):
                kit.tube((-3.6, y, 3.6), (3.6, y, 3.6), 0.022, YELLOW, sides=6)
            for s in np.linspace(-3.6, 3.6, 3 if kit.far else 6):
                kit.tube((s, 0, 3.6), (s, 1.0, 3.6), 0.022, YELLOW, sides=6)
    kit.use(LAMP, 0)
    for x in (-3.4, 3.4):
        kit.block((x, base + 1.12, -3.55), (0.30, 0.16, 0.12), WHITE, 0)
    if height < 15:
        with kit.on((0, 0, 0), -X, Y):
            kit.print("plate", (0, 4.75, 3.53), (2.2, 0.77), RED)


def floor(kit, y, half, hole):
    """Grating round an opening, seen from both sides."""
    bars = 6 if kit.far else 30
    for i in range(bars):
        s = -half + (i + 0.5) * 2 * half / bars
        inside = abs(s) < hole
        spans = ((-half, -np.sqrt(max(0, hole**2 - s * s))), (np.sqrt(max(0, hole**2 - s * s)), half)) if inside else ((-half, half),)
        for a, b in spans:
            if b - a > 0.05:
                kit.block((s, y, (a + b) / 2), (0.12 if not kit.far else 0.8, 0.035, b - a), GALV * 0.75, 0)


def conveyor(kit):
    """Two lattice bridges between the towers, with belts on idlers."""
    corner = np.array([-17.0, 13, 11])
    for a, b in ((np.array([-17.0, 20, -11]), corner), (corner, np.array([17.0, 13, 11]))):
        along = (b - a) / np.linalg.norm(b - a)
        across = np.cross(along, Y)
        across /= np.linalg.norm(across)
        up = np.cross(across, along)
        long = np.linalg.norm(b - a)
        with kit.on(a, along, up):
            bays = int(round(long / 1.7))
            for side in (-1, 1):
                kit.use(STEEL, 0.55)
                for y, r in ((0, 0.07), (1.15, 0.05)):
                    kit.block((long / 2, y, side), (long, 2 * r, 2 * r), RUST * 1.05, 0)
                for i in range(bays):
                    s, t = i * long / bays, (i + 1) * long / bays
                    kit.block((s, 0.57, side), (0.06, 1.1, 0.06), RUST, 0)
                    kit.tube((s, 0.05 if i % 2 else 1.1, side), (t, 1.1 if i % 2 else 0.05, side), 0.028, RUST, sides=5, caps=False)
                kit.use(STEEL, 0.4)
                kit.tube((0, 1.75, side * 1.12), (long, 1.75, side * 1.12), 0.02, YELLOW, sides=5)
            kit.use(ZINC, 0.5)
            for i in range(0, int(long / 0.85), 2 if kit.far else 1):
                kit.tube((i * 0.85, 0.42, -0.62), (i * 0.85, 0.42, 0.62), 0.055, GALV * 0.8, sides=7)
                kit.block((i * 0.85, 0.02, 0), (0.06, 0.06, 2.0), RUST, 0)
            # The belt sags into a trough and carries a ridge of ore.
            n = 5 if kit.far else 24
            s = np.linspace(0, long, n + 1)
            d = np.array([-0.62, -0.36, 0.0, 0.36, 0.62])
            lift = np.array([0.62, 0.52, 0.49, 0.52, 0.62])
            belt = np.stack([np.broadcast_to(s[:, None], (n + 1, 5)), np.broadcast_to(lift, (n + 1, 5)), np.broadcast_to(d, (n + 1, 5))], -1)
            kit.use(RUBBER, 0.5)
            kit.grid(belt, BLACK * 1.4, belt[..., [0, 2]], both=False)
            kit.grid(belt[::-1] - (0, 0.02, 0), BLACK * 1.4, belt[::-1][..., [0, 2]])
            ore = belt.copy()
            ore[..., 2] *= 0.72
            ore[..., 1] = 0.55 + np.array([-0.04, 0.10, 0.17, 0.10, -0.04]) * kit.rng.uniform(0.6, 1.3, (n + 1, 5))
            kit.use(SAND, 1)
            kit.grid(ore, linear("8a5a3c"), ore[..., [0, 2]])


# Roadside ---------------------------------------------------------------

def board(kit, words):
    """A place name over a length of crash barrier."""
    kit.use(WOOD, 0.8)
    for x in (-2.9, 0, 2.9):
        kit.block((x, 0.25, 0), (0.19, 2.62, 0.19), TIMBER * 0.85, 0.02)
    kit.block((0, 1.18, 0.0), (6.0, 0.70, 0.11), TIMBER * 0.7, 0.012)
    for side in (-1, 1):
        with kit.on((0, 0, 0), X * side, Y):
            kit.print(words, (0, 1.18, 0.06), (5.94, 0.638), linear("24383b"))
            kit.use(ZINC, 0.3)
            for x in (-2.75, 2.75):
                for y in (0.95, 1.41):
                    kit.tube((x, y, 0.055), (x, y, 0.08), 0.022, GALV, sides=6)
            # A pressed W section on blocks.
            h = np.array([0.31, 0.38, 0.45, 0.52, 0.59, 0.66, 0.73, 0.80, 0.84])
            d = 0.12 + np.array([0.0, 0.07, 0.07, 0.0, -0.02, 0.0, 0.07, 0.07, 0.0]) + 0.02
            s = np.linspace(-3.0, 3.0, 2 if kit.far else 9)
            rail = np.stack([np.broadcast_to(s, (9, len(s))), np.broadcast_to(h[:, None], (9, len(s))), np.broadcast_to(d[:, None], (9, len(s)))], -1)
            kit.use(ZINC, 0.5)
            kit.grid(rail, GALV, rail[..., :2], both=True)
    drift(kit, (((3.1, 0.1), (-3.1, 0.1), 1), ((-3.1, -0.1), (3.1, -0.1), 0.6)), 0.6, 5, 0.20)


def beacon(kit, index, colour):
    """A slalom flag. The rings count the jumps."""
    kit.use(STEEL, 0.35)
    kit.tube((0, -1.2, 0), (0, 5.4, 0), 0.050, WHITE * 0.8, r1=0.036, sides=9)
    kit.lathe((0, 5.4, 0), ((0.036, 0), (0.06, 0.03), (0.05, 0.10), (0, 0.13)), YELLOW, 9)
    for j in range(index + 1):
        kit.tube((0, 1.32 + 0.26 * j, 0), (0, 1.44 + 0.26 * j, 0), 0.062, YELLOW, sides=9)
    kit.use(RUBBER, 0.7)
    kit.tube((0, -0.1, 0), (0, 0.10, 0), 0.16, BLACK * 1.5, r1=0.13, sides=12)
    for j in range(3):
        top = 5.36 - 0.72 * j
        long = 1.53 - 0.19 * j
        s = np.linspace(0, 1, 3 if kit.far else 9)
        r = np.linspace(0, 1, 3)
        wave = 0.10 * np.sin(5.2 * s + 1.1 * j) * s
        x = s * long
        high = top - 0.04 * s - 0.13 * s**2
        low = top - 0.59 * (1 - s) - 0.24 * s - 0.02
        points = np.stack([np.broadcast_to(x, (3, len(s))), low + (high - low) * r[:, None], np.broadcast_to(wave + 0.31 * x, (3, len(s)))], -1)
        kit.use(RUBBER, 0.55)
        kit.grid(points, colour if j != 1 else BONE, points[..., :2], both=True)


def cache(kit):
    """A strongbox of salvaged parts, marked with a pennant."""
    kit.kind = STEEL
    kit.age = 0.55
    kit.block((0, 0.36, 0), (1.3, 0.80, 1.04), YELLOW, 0.03)
    kit.block((0, 0.80, 0), (1.36, 0.14, 1.10), YELLOW * 0.9, 0.03)
    for x in (-0.51, 0.51):
        kit.block((x, 0.42, 0), (0.09, 0.92, 1.13), DARK, 0.012)
    for z in (-0.53, 0.53):
        kit.block((0, 0.70, z), (0.16, 0.20, 0.05), DARK, 0.012)
        kit.block((0, 0.30, z), (0.70, 0.30, 0.02), YELLOW * 0.85, 0)
    for x in (-0.67, 0.67):
        kit.pipe([(x, 0.42, -0.18), (x * 1.10, 0.36, -0.18), (x * 1.10, 0.36, 0.18), (x, 0.42, 0.18)], 0.014, DARK, 6)
    kit.tube((0, 0.8, 0), (0, 3.8, 0), 0.028, DARK, sides=8)
    s = np.linspace(0, 1, 8)
    points = np.stack([np.broadcast_to(1.16 * s, (3, 8)), 3.45 + np.linspace(-0.35, 0.35, 3)[:, None] * (1 - 0.5 * s), np.broadcast_to(0.08 * np.sin(6 * s) * s, (3, 8))], -1)
    kit.use(RUBBER, 0.5)
    kit.grid(points, linear("296476"), points[..., :2], both=True)


MODELS = {
    "shop0": parts, "shop1": garage, "shop2": store, "shop3": cafe, "shop4": trading,
    "canopy": canopy, "totem": totem, "line": line, "conveyor": conveyor, "cache": cache,
    "crusher21": lambda kit: crusher(kit, 21), "crusher13": lambda kit: crusher(kit, 13),
    **{f"board{i}": lambda kit, words=words: board(kit, words) for i, words in enumerate(BOARDS)},
    **{f"beacon{j}{side}": lambda kit, j=j, side=side: beacon(kit, j, (linear("c9502a"), BONE)[side]) for j in range(6) for side in range(2)},
}


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for i, (name, make) in enumerate(MODELS.items()):
        for far in (False, True):
            if far and name in ("cache",):
                continue
            kit = Kit(far, 100 + i)
            make(kit)
            kit.write(name + "_far" * far)
    target = ROOT / "assets/ground/town.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(target),
        export_format="GLB",
        export_yup=True,
        export_animations=False,
        export_materials="EXPORT",
        export_vertex_color="ACTIVE",
    )
    print(target, target.stat().st_size)


if __name__ == "__main__":
    main()
