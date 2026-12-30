"""Build the camp tents, radio masts and wind pumps. Run blender --background --factory-startup -P tools/camp.py.

The canvas is a real cloth simulation. It hangs from the ridge, the rafters and
a row of grommets along each eave, so its creases follow the load. Coordinates
are in the game frame (+Y up, metres) until the mesh is written.

Canvas vertices store the accent stripe in red, wear in green and how freely the
cloth moves in blue. Hardware stores its colour, with bare metal in alpha.
"""

from pathlib import Path

import bpy
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
STRIPS, WIDTH = 10, 0.874


def linear(code):
    c = np.array([int(code[i : i + 2], 16) / 255 for i in (0, 2, 4)])
    return np.where(c < 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


STEEL, IRON, RED, WHITE = linear("8d8f8c"), linear("33363a"), linear("b8371d"), linear("d9d4c6")
ROPE, WOOD, OLIVE, CEMENT = linear("8a7a5c"), linear("8b6a43"), linear("4d5434"), linear("8f877a")


class Model:
    def __init__(self):
        self.points, self.faces, self.slots, self.colours, self.uv = [], [], [], [], []
        self.count = 0

    def add(self, points, faces, colours, slot, uv=None):
        points = np.asarray(points, "f8").reshape(-1, 3)
        colours = np.asarray(colours, "f8")
        if colours.ndim == 1:
            colours = np.tile(colours, (len(points), 1))
        self.points.append(points)
        self.colours.append(colours)
        self.uv.append(np.zeros((len(points), 2)) if uv is None else np.asarray(uv, "f8").reshape(-1, 2))
        self.faces += [tuple(self.count + int(i) for i in f) for f in faces]
        self.slots += [slot] * len(faces)
        self.count += len(points)

    def tube(self, a, b, r0, colour, metal=1.0, r1=None, sides=8, caps=True):
        a, b = np.asarray(a, "f8"), np.asarray(b, "f8")
        up = (b - a) / np.linalg.norm(b - a)
        side = np.cross(up, (0, 1, 0) if abs(up[1]) < 0.95 else (1, 0, 0))
        side /= np.linalg.norm(side)
        ahead = np.cross(up, side)
        turn = np.arange(sides) * 2 * np.pi / sides
        ring = np.cos(turn)[:, None] * side + np.sin(turn)[:, None] * ahead
        points = np.vstack([a + ring * r0, b + ring * (r0 if r1 is None else r1)])
        faces = [(i, (i + 1) % sides, sides + (i + 1) % sides, sides + i) for i in range(sides)]
        if caps:
            faces += [tuple(range(sides))[::-1], tuple(range(sides, 2 * sides))]
        self.add(points, faces, (*colour, metal), 1)

    def rope(self, a, b, dip, radius, colour, steps=8):
        a, b = np.asarray(a, "f8"), np.asarray(b, "f8")
        t = np.linspace(0, 1, steps + 1)
        path = a + (b - a) * t[:, None] - np.array([0, 1, 0]) * (dip * 4 * t * (1 - t))[:, None]
        for p, q in zip(path[:-1], path[1:]):
            self.tube(p, q, radius, colour, 0, sides=5, caps=False)

    def box(self, centre, size, colour, metal=0.0, turn=0.0, bevel=0.012):
        # A chamfered box: every corner becomes three points, so its edges
        # catch the light.
        c, s = np.cos(turn), np.sin(turn)
        half = np.asarray(size, "f8") / 2
        bevel = min(bevel, 0.4 * half.min())
        points, where = [], {}
        for x in (-1, 1):
            for y in (-1, 1):
                for z in (-1, 1):
                    for axis in range(3):
                        p = np.array([x, y, z]) * (half - bevel)
                        p[axis] += (x, y, z)[axis] * bevel
                        where[(x, y, z, axis)] = len(points)
                        points.append((c * p[0] + s * p[2], p[1], -s * p[0] + c * p[2]))
        faces = []
        loop = ((-1, -1), (1, -1), (1, 1), (-1, 1))
        for axis in range(3):
            u, v = [i for i in range(3) if i != axis]
            for end in (-1, 1):
                face = []
                for a, b in loop:
                    corner = [0, 0, 0]
                    corner[axis], corner[u], corner[v] = end, a, b
                    face.append(where[(*corner, axis)])
                faces.append(face)
            for a, b in loop:
                edge = []
                for end, first, second in ((-1, u, v), (1, u, v)):
                    corner = [0, 0, 0]
                    corner[axis], corner[u], corner[v] = end, a, b
                    edge.append((where[(*corner, first)], where[(*corner, second)]))
                faces.append((edge[0][0], edge[1][0], edge[1][1], edge[0][1]))
        for x in (-1, 1):
            for y in (-1, 1):
                for z in (-1, 1):
                    faces.append([where[(x, y, z, axis)] for axis in range(3)])
        # Wind every face outward.
        points = np.array(points)
        faces = [f if np.dot(np.cross(points[f[1]] - points[f[0]], points[f[2]] - points[f[0]]), points[list(f)].mean(0)) > 0 else f[::-1] for f in map(list, faces)]
        self.add(points + np.asarray(centre), faces, (*colour, metal), 1)

    def sheet(self, grid, colours, uv, holes=None):
        rows, cols = grid.shape[:2]
        faces = [(i * cols + j, i * cols + j + 1, (i + 1) * cols + j + 1, (i + 1) * cols + j) for i in range(rows - 1) for j in range(cols - 1)]
        self.add(grid, faces, colours.reshape(-1, 4), 0, uv)

    def write(self, name, far):
        points = np.vstack(self.points)
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(np.stack([points[:, 0], -points[:, 2], points[:, 1]], 1), [], self.faces)
        mesh.materials.append(material("canvas"))
        mesh.materials.append(material("gear"))
        mesh.polygons.foreach_set("material_index", np.array(self.slots, "i4"))
        mesh.polygons.foreach_set("use_smooth", np.ones(len(self.faces), "?"))
        shade = mesh.color_attributes.new("Shade", "FLOAT_COLOR", "POINT")
        shade.data.foreach_set("color", np.vstack(self.colours).astype("f4").ravel())
        mesh.color_attributes.active_color = shade
        layer = mesh.uv_layers.new(name="Weave")
        corner = np.empty(len(mesh.loops), "i4")
        mesh.loops.foreach_get("vertex_index", corner)
        layer.data.foreach_set("uv", np.vstack(self.uv)[corner].astype("f4").ravel())
        mesh.set_sharp_from_angle(angle=np.radians(42))
        ob = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(ob)
        distant = ob.copy()
        distant.data = mesh.copy()
        distant.name = distant.data.name = name + "_far"
        bpy.context.collection.objects.link(distant)
        bpy.context.view_layer.objects.active = distant
        slim = distant.modifiers.new("slim", "DECIMATE")
        slim.ratio = far
        bpy.ops.object.modifier_apply(modifier=slim.name)
        distant.data.validate()
        for item in (ob, distant):
            print(f"{item.name}: {sum(len(f.vertices) - 2 for f in item.data.polygons)} triangles")


def material(name):
    return bpy.data.materials.get(name) or bpy.data.materials.new(name)


def drape(grid, pins, slack, frames=45, seed=1):
    """Hang a sheet from its pinned points and return its settled shape."""
    rows, cols = grid.shape[:2]
    rng = np.random.default_rng(seed)
    rough = grid + rng.normal(size=grid.shape) * 0.006 * (1 - pins)[..., None]
    flat = rough.reshape(-1, 3)
    mesh = bpy.data.meshes.new("cloth")
    faces = [(i * cols + j, i * cols + j + 1, (i + 1) * cols + j + 1, (i + 1) * cols + j) for i in range(rows - 1) for j in range(cols - 1)]
    mesh.from_pydata(np.stack([flat[:, 0], -flat[:, 2], flat[:, 1]], 1), [], faces)
    ob = bpy.data.objects.new("cloth", mesh)
    bpy.context.collection.objects.link(ob)
    group = ob.vertex_groups.new(name="pin")
    for i, w in enumerate(pins.ravel()):
        if w > 0:
            group.add([i], float(w), "REPLACE")
    cloth = ob.modifiers.new("cloth", "CLOTH").settings
    cloth.quality = 7
    cloth.mass = 0.32
    cloth.tension_stiffness = cloth.compression_stiffness = 30
    cloth.shear_stiffness = 14
    cloth.bending_stiffness = 0.55
    cloth.air_damping = 3
    cloth.vertex_group_mass = "pin"
    cloth.shrink_min = -slack
    ob.modifiers["cloth"].collision_settings.use_collision = False
    scene = bpy.context.scene
    ob.modifiers["cloth"].point_cache.frame_end = frames
    for frame in range(1, frames + 1):
        scene.frame_set(frame)
    settled = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    out = np.empty(3 * rows * cols, "f4")
    settled.vertices.foreach_get("co", out)
    out = out.reshape(-1, 3)
    bpy.data.objects.remove(ob)
    return np.stack([out[:, 0], out[:, 2], -out[:, 1]], 1).reshape(rows, cols, 3)


def canopy(model):
    cells = 7
    slope, skirt = 24, 3
    along = np.linspace(-0.5, 0.5, STRIPS * cells + 1) * STRIPS * WIDTH
    # Across the tent: skirt, slope, ridge, slope, skirt.
    across, rise, run = [], [], []
    for k in range(-(slope + skirt), slope + skirt + 1):
        side, t = np.sign(k), min(1, abs(k) / slope)
        drop = max(0, abs(k) - slope) / skirt
        across.append(side * (3.42 * t + 0.015 * drop))
        rise.append(4.27 - 1.94 * t - 0.33 * drop)
        run.append(side * (3.93 * t + 0.33 * drop))
    grid = np.stack(np.meshgrid(across, along, indexing="ij") + [np.zeros((len(across), len(along)))], -1)[..., [0, 2, 1]]
    grid[..., 1] = np.array(rise)[:, None]
    pins = np.zeros(grid.shape[:2])
    ridge = slope + skirt
    pins[ridge] = 1
    for eave in (skirt, len(across) - 1 - skirt):
        pins[eave, ::cells] = 1
    for rafter in (3, len(along) - 4):
        pins[skirt : len(across) - skirt, rafter] = 0.96
    shape = drape(grid, pins, 0.022, seed=3)
    strip = np.minimum(np.arange(len(along)) // cells, STRIPS - 1)
    accent = np.isin(strip, (0, 2, 7, 9)).astype("f8")
    colours = np.ones((*pins.shape, 4))
    colours[..., 0] = accent[None, :]
    loose = np.abs(np.arange(-ridge, ridge + 1)) - slope
    colours[..., 2] = (np.clip(loose, 0, skirt) / skirt)[:, None]
    uv = np.stack(np.meshgrid(run, along, indexing="ij"), -1)
    # A stripe changes at a seam, so each strip owns its edge vertices.
    for i in range(STRIPS):
        part = slice(i * cells, (i + 1) * cells + 1)
        tint = colours[:, part].copy()
        tint[..., 0] = accent[i * cells]
        model.sheet(shape[:, part], tint, uv[:, part])


def back_wall(model):
    along, up = np.linspace(-4, 4, 57), np.linspace(2.44, -0.34, 19)
    grid = np.stack(np.meshgrid(up, along, indexing="ij") + [np.full((19, 57), 3.03)], -1)[..., [2, 0, 1]]
    pins = np.zeros((19, 57))
    pins[0, ::4] = 1
    pins[::3, 0] = pins[::3, -1] = 1
    pins[-1, ::8] = 1
    shape = drape(grid, pins, 0.030, seed=8)
    colours = np.ones((19, 57, 4))
    colours[..., 0] = 0
    colours[..., 2] = 0.25 * np.sin(np.linspace(0, np.pi, 19))[:, None]
    model.sheet(shape, colours, np.stack(np.meshgrid(up, along, indexing="ij"), -1))


def curtain(model, side):
    """A door flap gathered to its post by a cord."""
    rows, cols, tie = 20, 49, 1.12
    level, across = np.linspace(2.46, -0.12, rows), np.linspace(0, 1, cols)
    grid, colours, uv = np.zeros((rows, cols, 3)), np.ones((rows, cols, 4)), np.zeros((rows, cols, 2))
    for i, y in enumerate(level):
        above = max(0, (y - tie) / (2.46 - tie))
        below = max(0, (tie - y) / tie)
        width = 0.16 + 1.95 * above**1.5 + 0.42 * min(1, below) ** 0.6
        depth = 0.018 + 0.055 * (1 - above) ** 1.4 * (0.55 + 0.6 * min(1, below))
        fold = 2 * np.pi * 6.5 * across + 0.5 * np.sin(3 * y) + 0.7 * np.sin(across * 9 + 1.3 * y)
        grid[i, :, 0] = -3.06 + depth * np.sin(fold)
        grid[i, :, 1] = y - 0.10 * above * (1 - above) * 4 * across
        grid[i, :, 2] = side * (4.02 - width * across - 0.3 * depth * np.cos(2 * fold))
        colours[i, :, 1] = 0.62 + 0.38 * (0.5 - 0.5 * np.sin(fold)) if above < 0.8 else 0.9
        colours[i, :, 2] = 0.5 * min(1, below)
        uv[i, :, 0], uv[i, :, 1] = y, 2.1 * across
    model.sheet(grid if side < 0 else grid[:, ::-1], colours if side < 0 else colours[:, ::-1], uv if side < 0 else uv[:, ::-1])
    turn = np.linspace(0, 2 * np.pi, 11)
    loop = np.stack([-3.05 + 0.10 * np.cos(turn), np.full(11, tie), side * (3.95 + 0.13 * np.sin(turn))], 1)
    for a, b in zip(loop[:-1], loop[1:]):
        model.tube(a, b, 0.014, ROPE, 0, sides=5, caps=False)


def frame(model):
    model.tube((0, 4.21, -4.56), (0, 4.21, 4.56), 0.042, STEEL, sides=10)
    for z in (-3.995, 3.995):
        for x in (-1, 1):
            foot = np.array([3.0 * x, 0, z])
            model.tube(foot - (0, 0.7, 0), foot + (0, 2.50, 0), 0.038, STEEL, sides=10)
            model.tube(foot + (0, 1.18, 0), foot + (0, 1.33, 0), 0.047, IRON, sides=10)
            model.tube(foot + (0.05 * x, 1.255, 0), foot + (0.075 * x, 1.255, 0), 0.016, IRON, sides=6)
            model.box(foot + (0, 0.015, 0), (0.24, 0.022, 0.24), IRON, 0.8)
            # Rafters run through to the eave, just under the cloth.
            model.tube((0, 4.16, z), (3.44 * x, 2.215, z), 0.030, STEEL, sides=8)
            model.tube(foot + (0, 1.86, 0), (1.9 * x, 3.03, z), 0.018, IRON, sides=6)
            model.tube(foot + (0, 2.41, 0), foot + (0, 2.52, 0), 0.052, IRON, sides=10)
            # Guy lines, their runners and their stakes.
            end = np.array([4.36 * x, -0.06, 1.33 * z])
            tip = np.array([3.44 * x, 2.25, z * 1.02])
            model.rope(tip, end, 0.035, 0.0075, ROPE, 6)
            model.tube(tip + 0.62 * (end - tip) - (0, 0.03, 0), tip + 0.66 * (end - tip) - (0, 0.03, 0), 0.017, WOOD, 0, sides=6)
            model.tube(end + np.array([0.10 * x, -0.42, 0.03 * np.sign(z)]), end + np.array([-0.045 * x, 0.12, -0.02 * np.sign(z)]), 0.016, IRON, sides=6)
    for x in (-1, 1):
        model.tube((3.385 * x, 2.225, -4.36), (3.385 * x, 2.225, 4.36), 0.019, STEEL, sides=6)
    model.tube((3.0, 2.46, -4), (3.0, 2.46, 4), 0.022, STEEL, sides=6)
    model.tube((-3.0, 2.46, -4), (-3.0, 2.46, 4), 0.020, STEEL, sides=6)


def crate(model, at, size, turn):
    c, s = np.cos(turn), np.sin(turn)

    def place(x, y, z):
        return at[0] + c * x + s * z, at[1] + y, at[2] - s * x + c * z

    w, h, d = size
    rng = np.random.default_rng(int(1000 * w))
    model.box(place(0, h / 2, 0), (w - 0.05, h - 0.03, d - 0.05), WOOD * 0.28, 0, turn, 0.004)
    slats = 4
    for i in range(slats):
        y = (i + 0.5) * h / slats
        for face in (-1, 1):
            tone = WOOD * rng.uniform(0.72, 1.12)
            model.box(place(0, y, face * (d / 2 - 0.012)), (w, h / slats - 0.014, 0.022), tone, 0, turn, 0.004)
            model.box(place(face * (w / 2 - 0.012), y, 0), (0.022, h / slats - 0.014, d - 0.05), tone * 0.94, 0, turn, 0.004)
        z = (i + 0.5 - slats / 2) * d / slats
        model.box(place(0, h + 0.004, z), (w, 0.022, d / slats - 0.012), WOOD * rng.uniform(0.78, 1.15), 0, turn, 0.004)
    for x in (-1, 1):
        for z in (-1, 1):
            model.box(place(x * (w / 2 - 0.05), h / 2, z * (d / 2 + 0.010)), (0.07, h, 0.022), WOOD * 0.86, 0, turn, 0.004)


def jerrycan(model, at, turn, colour):
    c, s = np.cos(turn), np.sin(turn)

    def place(x, y, z):
        return at[0] + c * x + s * z, at[1] + y, at[2] - s * x + c * z

    model.box(place(0, 0.22, 0), (0.34, 0.42, 0.155), colour, 0.35, turn, 0.034)
    for face in (-1, 1):
        for lean in (-1, 1):
            model.tube(place(-0.11 * lean, 0.08, face * 0.078), place(0.11 * lean, 0.35, face * 0.078), 0.009, colour, 0.35, sides=5)
    for z in (-0.045, 0, 0.045):
        model.tube(place(-0.06, 0.475, z), place(0.09, 0.475, z), 0.011, colour, 0.35, sides=6)
        model.tube(place(-0.06, 0.41, z), place(-0.06, 0.475, z), 0.010, colour, 0.35, sides=5)
        model.tube(place(0.09, 0.41, z), place(0.09, 0.475, z), 0.010, colour, 0.35, sides=5)
    model.tube(place(-0.125, 0.40, 0), place(-0.155, 0.475, 0), 0.032, IRON, 0.8, sides=8)


def tent():
    model = Model()
    canopy(model)
    back_wall(model)
    for side in (-1, 1):
        curtain(model, side)
    frame(model)
    crate(model, (2.30, -0.06, 2.55), (0.92, 0.58, 0.62), 0.10)
    crate(model, (2.42, 0.53, 2.62), (0.60, 0.36, 0.46), -0.24)
    crate(model, (2.36, -0.06, 1.55), (0.66, 0.44, 0.56), -0.13)
    jerrycan(model, (2.55, -0.03, 0.82), 0.3, OLIVE)
    jerrycan(model, (2.52, -0.03, 0.52), 0.12, OLIVE * 0.8)
    jerrycan(model, (2.44, 0.39, 1.52), 1.4, RED * 0.7)
    for i, (x, y, r) in enumerate(((2.45, 0.10, 0.15), (2.13, 0.08, 0.13), (2.30, 0.33, 0.135))):
        model.tube((x, y, -3.3 + 0.1 * i), (x + 0.05, y, -1.75 - 0.07 * i), r, (OLIVE, WHITE * 0.62, linear("7b4b33"))[i], 0, sides=14)
        for z in (-2.9, -2.1):
            model.tube((x, y, z), (x, y, z + 0.035), r + 0.008, ROPE * 0.7, 0, sides=14)
    model.write("tent", 0.17)


def mast(name, extent):
    model = Model()

    def leg(side, level):
        turn = 2 * np.pi * side / 3
        r = 1.25 - 0.078 * level
        return np.array([r * np.cos(turn), level, -r * np.sin(turn)])

    for side in range(3):
        model.box(leg(side, 0) + (0, -0.24, 0), (0.62, 0.68, 0.62), CEMENT, 0, -2 * np.pi * side / 3, 0.03)
        for bolt in range(4):
            turn = np.pi * (0.25 + 0.5 * bolt)
            model.tube(leg(side, 0) + (0.12 * np.cos(turn), 0.09, 0.12 * np.sin(turn)), leg(side, 0) + (0.12 * np.cos(turn), 0.17, 0.12 * np.sin(turn)), 0.016, STEEL, sides=6)
        model.tube(leg(side, 0) + (0, 0.10, 0), leg(side, 0) + (0, 0.125, 0), 0.19, STEEL, sides=8)
        for level in range(0, extent, 2):
            top = min(extent, level + 2)
            paint = (RED, WHITE)[level // 2 % 2]
            model.tube(leg(side, level), leg(side, top), 0.050, paint, 0.25, sides=9, caps=False)
            if level:
                for y in (-0.024, 0.004):
                    model.tube(leg(side, level) + (0, y, 0), leg(side, level) + (0, y + 0.02, 0), 0.094, STEEL, sides=9)
        for level in range(extent):
            other = (side + 1) % 3
            paint = (RED, WHITE)[level // 2 % 2]
            a, b, c, d = leg(side, level), leg(other, level), leg(side, level + 1), leg(other, level + 1)
            model.tube(a, b, 0.021, STEEL, sides=6, caps=False)
            model.tube(a, d, 0.015, paint, 0.25, sides=5, caps=False)
            model.tube(b, c, 0.015, paint, 0.25, sides=5, caps=False)
            middle = 0.25 * (a + b + c + d)
            model.box(middle, (0.09, 0.09, 0.02), STEEL, 1, 2 * np.pi * (side + 0.5) / 3 + np.pi / 2, 0.004)
    # A climbing ladder on one face, with the feeder cables beside it.
    for level in range(extent):
        a, b = leg(0, level), leg(1, level)
        c, d = leg(0, level + 1), leg(1, level + 1)
        out = np.cross(d - a, c - b)
        out *= 0.10 / np.linalg.norm(out) * np.sign(np.dot(out, a + b))
        rails = []
        for t in (-1, 1):
            low = 0.5 * (a + b) + t * 0.17 * (b - a) / np.linalg.norm(b - a) + out
            high = 0.5 * (c + d) + t * 0.17 * (d - c) / np.linalg.norm(d - c) + out
            model.tube(low, high, 0.015, STEEL, sides=5, caps=False)
            rails.append((low, high))
        for rung in range(3):
            t = (rung + 0.5) / 3
            model.tube(rails[0][0] * (1 - t) + rails[0][1] * t, rails[1][0] * (1 - t) + rails[1][1] * t, 0.010, STEEL, sides=5, caps=False)
        for k in range(3):
            shift = np.array([0.035 * k - 0.16, 0, 0.02 * k])
            model.tube(0.9 * leg(2, level) + shift, 0.9 * leg(2, level + 1) + shift, 0.014, IRON * 0.4, 0, sides=5, caps=False)
    tip = np.array([0, extent, 0], "f8")
    for side in range(3):
        model.tube(leg(side, extent), tip + (0, 0.02, 0), 0.030, STEEL, sides=6)
    model.tube(tip - (0, 1, 0), tip + (0, 3, 0), 0.055, STEEL, sides=10)
    for y in (0.06, 0.9):
        model.tube(tip + (0, y, 0), tip + (0, y + 0.09, 0), 0.075, IRON, sides=10)
    model.tube(tip + (-1.3, 0.1, 0), tip + (1.3, 0.1, 0), 0.034, STEEL, sides=8)
    for x in (-1.2, 1.2):
        model.tube(tip + (x, 0.02, 0), tip + (x, 0.26, 0), 0.034, IRON, sides=8)
        model.tube(tip + (x, 0.2, 0), tip + (x, 1.62, 0), 0.019, WHITE, 0, r1=0.012, sides=7)
        model.tube(tip + (0.62 * x, 0.1, 0), tip + (0, 0.72, 0), 0.016, STEEL, sides=5)
    for side in range(3):
        turn = 2 * np.pi * (side + 0.5) / 3
        out = np.array([np.cos(turn), 0, -np.sin(turn)])
        model.box(tip + 0.34 * out + (0, 1.75, 0), (0.09, 1.15, 0.24), WHITE * 0.9, 0, turn, 0.02)
        for y in (1.35, 2.15):
            model.tube(tip + (0, y, 0), tip + 0.32 * out + (0, y, 0), 0.020, STEEL, sides=6)
    # A microwave dish on the pole, aimed at the horizon.
    turns, rings = 20, 5
    centre = tip + np.array([0.0, 1.05, 0.44])
    points = [centre + (0, 0, 0)]
    for i in range(1, rings + 1):
        r = 0.46 * i / rings
        for j in range(turns):
            a = 2 * np.pi * j / turns
            points.append(centre + (r * np.cos(a), r * np.sin(a), 0.62 * r * r))
    faces = [(0, 1 + j, 1 + (j + 1) % turns) for j in range(turns)]
    for i in range(rings - 1):
        for j in range(turns):
            k = (j + 1) % turns
            faces.append((1 + i * turns + j, 1 + (i + 1) * turns + j, 1 + (i + 1) * turns + k, 1 + i * turns + k))
    model.add(points, faces, (*(WHITE * 0.92), 0.1), 1)
    model.tube(centre - (0, 0, 0.44), centre, 0.045, IRON, sides=8)
    model.tube(centre, centre + (0, 0, 0.30), 0.014, STEEL, sides=6)
    model.tube(centre + (0, 0, 0.28), centre + (0, 0, 0.35), 0.045, IRON, sides=8)
    # The equipment cabinet.
    model.box((-1.05, 0.54, 0.95), (0.62, 1.12, 0.46), linear("85897f"), 0.3, 0.42, 0.018)
    model.box((-1.05, 1.12, 0.95), (0.70, 0.05, 0.56), linear("777b75"), 0.3, 0.42, 0.012)
    model.box((-0.955, 0.58, 1.165), (0.50, 0.92, 0.02), linear("7c8076"), 0.3, 0.42, 0.006)
    model.tube((-0.90, 0.04, 0.70), 0.9 * leg(2, 0) + (0, 0.05, 0), 0.03, IRON * 0.4, 0, sides=6)
    model.write(name, 0.34)


def mill():
    """The tower, gearbox and vane of a wind pump. The wheel turns, so it is
    a separate mesh about its own axle."""
    model = Model()
    foot, top = -2.4, 10.5

    def leg(i, y, inset=1.0):
        turn = np.pi / 2 * i
        r = (1.88 + (0.39 - 1.88) * (y - foot) / (top - foot)) * inset
        c, s = np.cos(turn), np.sin(turn)
        return np.array([r * (c + s), y, r * (c - s)])

    levels = np.array([-0.2, 2.1, 4.2, 6.1, 7.8, 9.3, 10.5])
    for i in range(4):
        model.tube(leg(i, foot), leg(i, top), 0.047, STEEL, sides=6)
        # Piers, ladder and well run deep, because a tower can stand on a slope.
        model.box(leg(i, -1.12), (0.42, 2.2, 0.42), CEMENT, 0, np.pi / 4, 0.03)
        for low, high in zip(levels[:-1], levels[1:]):
            a, b, c, d = leg(i, low), leg(i + 1, low), leg(i, high), leg(i + 1, high)
            if low > 0:
                model.tube(a, b, 0.026, STEEL, sides=5, caps=False)
                model.tube(a - (0, 0.05, 0), a + (0, 0.05, 0), 0.066, IRON, sides=6)
            model.tube(a, d, 0.0095, IRON, sides=5, caps=False)
            model.tube(b, c, 0.0095, IRON, sides=5, caps=False)
    # A plank deck below the gearbox, a ladder up to it and the pump rod.
    rng = np.random.default_rng(4)
    for k in range(-4, 5):
        if k:
            model.box((0.17 * k, 9.36, 0), (0.15, 0.045, 1.66 + rng.uniform(-0.05, 0.05)), WOOD * rng.uniform(0.6, 0.95), 0, 0, 0.006)
    for z in (-0.6, 0.6):
        model.box((0, 9.31, z), (1.56, 0.07, 0.07), WOOD * 0.7, 0, 0, 0.006)
    for side in (-0.17, 0.17):
        low, high = 0.5 * (leg(0, -1.1) + leg(1, -1.1)), 0.5 * (leg(0, 9.4) + leg(1, 9.4))
        along = (leg(1, 0) - leg(0, 0)) / np.linalg.norm(leg(1, 0) - leg(0, 0))
        out = 0.05 * low / np.linalg.norm(low)
        model.tube(low + side * along + out, high + side * along + out, 0.016, STEEL, sides=5)
        if side > 0:
            for rung in range(33):
                t = (rung + 0.5) / 33
                at = low + (high - low) * t + out
                model.tube(at - side * along, at + side * along, 0.010, STEEL, sides=5, caps=False)
    model.tube((0, -0.4, 0), (0, 10.9, 0), 0.017, STEEL, sides=6)
    model.tube((0, -1.8, 0), (0, 0.62, 0), 0.075, IRON, sides=10)
    model.tube((0, 0.62, 0), (0, 0.70, 0), 0.115, IRON, sides=10)
    model.tube((0, 0.42, 0), (0.55, 0.42, 0), 0.045, IRON, sides=8)
    model.tube((0.55, 0.42, 0), (0.55, 0.26, 0), 0.045, IRON, sides=8)
    hub = np.array([0, 11.15, 0])
    for i in range(4):
        model.tube(leg(i, top), hub - (0, 0.42, 0), 0.034, STEEL, sides=6)
    model.tube(hub - (0, 0.75, 0), hub - (0, 0.18, 0), 0.085, IRON, sides=10)
    model.box(hub + (0, 0.02, 0.10), (0.36, 0.44, 0.82), linear("5a5f5a"), 0.5, 0, 0.05)
    model.box(hub + (0, 0.27, 0.10), (0.42, 0.07, 0.90), RED * 0.55, 0.3, 0, 0.02)
    model.tube(hub - (0, 0, 1.0), hub - (0, 0, 0.2), 0.052, STEEL, sides=10)
    # The tail boom is trussed. Its vane is ribbed sheet.
    model.tube(hub + (0, 0.02, 0.4), hub + (0, 0.02, 4.55), 0.034, STEEL, sides=6)
    model.tube(hub + (0, 0.27, 0.5), hub + (0, 0.05, 2.7), 0.016, STEEL, sides=5)
    outline = np.array([(2.55, -0.16), (4.66, -0.70), (4.50, 0.0), (4.68, 1.12), (3.55, 0.62), (2.55, 0.20)])
    for face in (-1, 1):
        points = [hub + (0.008 * face, y, z) for z, y in outline]
        order = tuple(range(len(outline)))
        model.add(points, [order if face < 0 else order[::-1]], (*(RED * 0.62), 0.4), 1)
    for z, low, high in ((2.95, -0.24, 0.36), (3.55, -0.40, 0.60), (4.15, -0.55, 0.86)):
        for face in (-1, 1):
            model.box(hub + (0.016 * face, (low + high) / 2, z), (0.018, high - low, 0.045), WHITE * 0.7, 0.4, 0, 0.004)
    model.write("mill", 0.3)

    wheel = Model()
    blades = 18
    for i in range(blades):
        turn = 2 * np.pi * i / blades
        colour = RED if i % 6 == 0 else STEEL
        # Each sheet is cambered and pitched, wider toward the rim.
        rows, cols = 4, 5
        for face in (-1, 1):
            points = []
            for a in range(rows):
                radius = 1.08 + 1.80 * a / (rows - 1)
                chord = 0.27 + 0.36 * a / (rows - 1)
                for b in range(cols):
                    u = b / (cols - 1) - 0.5
                    camber = 0.10 * (1 - 4 * u * u) * chord
                    x = u * chord * 0.86 + camber * 0.5
                    z = -u * chord * 0.52 + camber * 0.86 + 0.0045 * face
                    points.append((np.sin(turn) * radius + np.cos(turn) * x, np.cos(turn) * radius - np.sin(turn) * x, z))
            faces = [(a * cols + b, a * cols + b + 1, (a + 1) * cols + b + 1, (a + 1) * cols + b) for a in range(rows - 1) for b in range(cols - 1)]
            wheel.add(points, faces if face < 0 else [f[::-1] for f in faces], (*(colour * rng.uniform(0.8, 1.05)), 0.9 if i % 6 else 0.4), 1)
    for radius, z in ((1.30, 0.07), (2.30, 0.09)):
        for i in range(36):
            a, b = 2 * np.pi * i / 36, 2 * np.pi * (i + 1) / 36
            wheel.tube((np.sin(a) * radius, np.cos(a) * radius, z), (np.sin(b) * radius, np.cos(b) * radius, z), 0.016, STEEL, sides=5, caps=False)
    for i in range(6):
        a = 2 * np.pi * i / 6
        out = np.array([np.sin(a), np.cos(a), 0])
        for z in (-0.13, 0.22):
            wheel.tube(out * 0.10 + (0, 0, z), out * 2.30 + (0, 0, 0.09), 0.015, STEEL, sides=5, caps=False)
    wheel.tube((0, 0, -0.20), (0, 0, 0.30), 0.145, IRON, sides=14)
    wheel.tube((0, 0, -0.27), (0, 0, -0.20), 0.075, RED * 0.6, 0.4, sides=12)
    wheel.write("mill_rotor", 0.4)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.frame_end = 60
    tent()
    mast("mast", 8)
    mast("tall_mast", 13)
    mill()
    target = ROOT / "assets/ground/camp.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(target),
        export_format="GLB",
        export_yup=True,
        export_animations=False,
        export_materials="PLACEHOLDER",
        export_vertex_color="ACTIVE",
    )
    print(target, target.stat().st_size)


if __name__ == "__main__":
    main()
