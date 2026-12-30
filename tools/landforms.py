"""Sculpt the sandstone landmarks. Run blender --background --factory-startup -P tools/landforms.py.

Every rock is a solid distance field in metres, in the game frame (+Y up). It
starts from the spheres that DesertMap uses for contact, so the drawn stone and
the stone a machine hits are the same shape. Beds of hard and soft rock, joints,
fallen blocks and wind then carve the field before it becomes a mesh.
"""

import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
import openvdb as vdb

ROOT = Path(__file__).resolve().parents[1]


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def scramble(*cells):
    """One uniform value per integer cell."""
    h = np.zeros(np.broadcast(*cells).shape, "u4")
    with np.errstate(over="ignore"):
        for cell, prime in zip(cells, (0x9E3779B1, 0x85EBCA77, 0xC2B2AE3D, 0x27D4EB2F)):
            h = (h ^ (cell.astype("i8") & 0xFFFFFFFF).astype("u4")) * np.uint32(prime)
            h ^= h >> np.uint32(15)
        h = (h ^ (h >> np.uint32(13))) * np.uint32(0x5BD1E995)
        h ^= h >> np.uint32(16)
    return h.astype("f4") / 4294967296


def noise(x, y, z, seed=0):
    """Value noise in the range -1 to 1."""
    i, j, k = (np.floor(a).astype("i4") for a in (x, y, z))
    u, v, w = (a - b for a, b in zip((x, y, z), (i, j, k)))
    u, v, w = (a * a * a * (a * (6 * a - 15) + 10) for a in (u, v, w))
    total = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                weight = (u if dx else 1 - u) * (v if dy else 1 - v) * (w if dz else 1 - w)
                total = total + weight * scramble(i + dx, j + dy, k + dz, np.full_like(i, seed))
    return 2 * total - 1


def fractal(x, y, z, octaves, seed=0):
    total, gain = 0, 1.0
    for octave in range(octaves):
        f = 2.03**octave
        total = total + gain * noise(x * f, y * f, z * f, seed + octave)
        gain *= 0.5
    return total


def merge(a, b, reach):
    """Union with a fillet of the given width."""
    h = np.clip(0.5 + 0.5 * (b - a) / reach, 0, 1)
    return b * (1 - h) + a * h - reach * h * (1 - h)


def pillar(p, low, high, r0, r1):
    """A round cone between two points."""
    a, b = np.array(low, "f4"), np.array(high, "f4")
    axis = b - a
    d = [c - o for c, o in zip(p, a)]
    t = np.clip(sum(c * n for c, n in zip(d, axis)) / axis.dot(axis), 0, 1)
    off = [c - n * t for c, n in zip(d, axis)]
    return np.sqrt(sum(c * c for c in off)) - (r0 + (r1 - r0) * t)


def beds(level, thickness, seed):
    """Cut the height into beds. Returns the bed number, the place within it
    from 0 to 1 and how hard it is."""
    rng = np.random.default_rng(seed)
    steps, soft = [], []
    total = -14.0
    weak = False
    while total < 40:
        thick = thickness * (rng.uniform(0.12, 0.30) if weak else rng.uniform(0.55, 1.75))
        steps.append(total)
        soft.append(rng.uniform(0.0, 0.25) if weak else rng.uniform(0.55, 1.0))
        total += thick
        weak = not weak and rng.random() < 0.72
    steps, soft = np.array(steps, "f4"), np.array(soft, "f4")
    bed = np.clip(np.searchsorted(steps, level.ravel(), "right") - 1, 0, len(steps) - 2).reshape(level.shape)
    place = (level - steps[bed]) / (steps[bed + 1] - steps[bed])
    return bed, place, soft[bed], (steps[bed + 1] - steps[bed])


def weather(p, solid, scale, seed, thickness=1.6, ledge=0.62, block=3.2):
    """Carve beds, joints and wind polish into a smooth solid."""
    x, y, z = p
    s = 1 / scale
    warp = 0.75 * scale * noise(x * 0.09 * s, y * 0.05 * s, z * 0.09 * s, seed + 40)
    bed, place, hard, thick = beds(y + warp + 0.035 * x, thickness * scale, seed)
    # Upper lips are rounded by rain. The foot of a bed is undercut.
    lip = np.minimum(1, np.minimum(place * thick / (0.16 * scale), (1 - place) * thick / (0.34 * scale)))
    stand = ledge * scale * ((hard - 0.62) * smooth(0, 1, lip) - 0.22 * (1 - smooth(0, 1, lip)))
    # Two sets of upright joints divide each hard bed into blocks. The joints
    # shift from bed to bed, and a few blocks at the surface have fallen out.
    pitch = block * scale
    bend = 0.55 * scale
    a = (0.82 * x + 0.57 * z + bend * noise(x * 0.21 * s, y * 0.08 * s, z * 0.21 * s, seed + 50)) / pitch
    b = (-0.57 * x + 0.82 * z + bend * noise(x * 0.21 * s, y * 0.08 * s, z * 0.21 * s, seed + 51)) / pitch
    group = (bed + 1) // 2
    a = a + 0.6 * scramble(group, np.full_like(group, seed), np.full_like(group, 3))
    b = b + 0.6 * scramble(group, np.full_like(group, seed), np.full_like(group, 5))
    i, j = np.floor(a).astype("i4"), np.floor(b).astype("i4")
    edge = np.minimum(0.5 - np.abs(a - i - 0.5), 0.5 - np.abs(b - j - 0.5)) * pitch
    luck = scramble(i, j, group, np.full_like(i, seed + 9))
    slip = 0.17 * scale * (luck - 0.5) - np.where(luck < 0.13, 0.62 * scale, 0) * (hard > 0.5)
    open_joint = 0.26 * scale * (0.35 + 0.65 * scramble(i, j, np.full_like(i, 2), np.full_like(i, seed))) * (1 - smooth(0.02 * scale, 0.20 * scale, edge))
    # Broad alcoves, then honeycomb hollows where salt eats soft stone.
    broad = 0.95 * scale * fractal(x * 0.13 * s, y * 0.17 * s, z * 0.13 * s, 2, seed + 60)
    grain = 0.20 * scale * fractal(x * 0.62 * s, y * 0.95 * s, z * 0.62 * s, 3, seed + 70)
    cells = noise(x * 1.25 * s, y * 1.7 * s, z * 1.25 * s, seed + 80)
    pits = 0.34 * scale * smooth(0.30, 0.78, cells) * smooth(0.10, 0.45, noise(x * 0.23 * s, y * 0.3 * s, z * 0.23 * s, seed + 81))
    return solid - (stand + slip + broad + grain - open_joint - pits)


def spread(field, reach):
    """Average the field over a cube of cells, one axis at a time."""
    for axis in range(3):
        wide = np.pad(field, [(reach + 1, reach) if i == axis else (0, 0) for i in range(3)], "edge")
        total = np.cumsum(wide, axis, dtype="f8")
        n = total.shape[axis]
        field = (np.take(total, np.arange(2 * reach + 1, n), axis) - np.take(total, np.arange(0, n - 2 * reach - 1), axis)) / (2 * reach + 1)
    return field.astype("f4")


def arch(p):
    solid = None
    for side in (-1, 1):
        leg = pillar(p, (14.0 * side, -6, 0), (12.6 * side, 15.0, 0), 7.3, 4.6)
        leg = merge(leg, pillar(p, (19.0 * side, -6, 1), (17.2 * side, 9.0, 1), 6.3, 4.1), 1.6)
        leg = merge(leg, pillar(p, (22.2 * side, -6, -1), (21.4 * side, 3.4, -1), 5.0, 3.6), 1.4)
        solid = leg if solid is None else np.minimum(solid, leg)
    last = None
    for i in range(13):
        a = np.pi * i / 12
        at = (np.cos(a) * 12, np.sin(a) * 12 + 5, np.sin(4 * a) * 0.6)
        if last is not None:
            solid = merge(solid, pillar(p, last, at, 3.3, 3.3), 1.5)
        last = at
    # Broken stubs above the shoulders, where taller beds once stood.
    for side, top, r in ((-1, 20.2, 3.7), (1, 18.3, 4.4)):
        solid = merge(solid, pillar(p, (12.6 * side, 12, 0), (14.4 * side, top - r, 0.4), 4.6, r), 1.2)
    solid = weather(p, solid, 1.0, 31, 1.75, 0.80, 3.6)
    # The caps finish on a bedding plane.
    solid = np.maximum(solid, p[1] - 19.2 - 0.05 * p[0] - 0.5 * noise(p[0] * 0.2, p[1] * 0, p[2] * 0.2, 7))
    return solid


def column(p, foot, radii, turn, seed, lean=(0.0, 0.0)):
    """A stack of joint blocks. Each course steps in or out from the last."""
    x, y, z = p
    x = x - foot[0] - lean[0] * y
    z = z - foot[1] - lean[1] * y
    level = y + 0.55 * noise(x * 0.16, y * 0, z * 0.16, seed)
    radius = np.full_like(y, radii[0][1])
    twist = np.full_like(y, turn)
    for i, (at, r) in enumerate(radii[1:]):
        step = smooth(at - 0.22, at + 0.22, level)
        radius = radius + (r - radii[i][1]) * step
        twist = twist + (0.34 * (scramble(np.array([i]), np.array([seed]))[0] - 0.5)) * step
    c, s = np.cos(twist), np.sin(twist)
    u, v = np.abs(c * x - s * z), np.abs(s * x + c * z) * 1.10
    # Between a square and a circle, as weather leaves a jointed block.
    return (u**3.4 + v**3.4) ** (1 / 3.4) - radius


def spire(p):
    main = column(p, (0, 0), [(-6, 6.3), (1.3, 5.7), (4.6, 5.1), (8.9, 4.5), (11.2, 4.1), (13.4, 2.9), (15.0, 4.0)], 0.35, 72, (0.066, 0.0))
    wing = column(p, (-1.5, 2.3), [(-6, 4.9), (2.2, 4.4), (5.6, 3.6)], 0.62, 75, (-0.03, 0.05))
    wing = np.maximum(wing, p[1] - 8.3 - 0.12 * p[2])
    solid = weather(p, merge(main, wing, 0.6), 0.8, 72, 1.7, 0.62, 3.6)
    # The cap is one hard slab, split on a bedding plane.
    return np.maximum(solid, p[1] - 17.9 + 0.09 * p[0] - 0.5 * noise(p[0] * 0.3, p[1] * 0, p[2] * 0.3, 8))


def boulder(p, at, size, seed, cuts=13, bedded=1.0):
    """A joint block after a long fall: flat fractures, worn corners."""
    rng = np.random.default_rng(seed)
    stretch = np.array([rng.uniform(0.95, 1.3), rng.uniform(0.68, 0.9), rng.uniform(0.8, 1.08)])
    turn = rng.uniform(0, 2 * np.pi)
    c, s = np.cos(turn), np.sin(turn)
    q = [(a - o) / size for a, o in zip(p, at)]
    # The lower half runs on down into the sand, as a settled block does.
    q = [(c * q[0] - s * q[2]) / stretch[0], np.where(q[1] < 0, 0.45, 1) * q[1] / stretch[1], (s * q[0] + c * q[2]) / stretch[2]]
    solid = np.sqrt(sum(a * a for a in q)) - 1.0
    for _ in range(cuts):
        # Blocks come to rest on a broad face, so none is undercut far.
        n = rng.normal(size=3) * (1, 0.8, 1)
        n[1] = max(n[1], -0.12 * np.linalg.norm(n))
        n /= np.linalg.norm(n)
        # Two planes of a joint set are often parallel, as in a real block.
        plane = sum(a * b for a, b in zip(q, n)) - rng.uniform(0.56, 0.86)
        k = 0.028
        h = np.clip(0.5 - 0.5 * (plane - solid) / k, 0, 1)
        solid = plane * (1 - h) + solid * h + k * h * (1 - h)
    # The old bedding still shows as a few recessed seams at a tilt.
    tilt = q[1] + 0.33 * q[0] - 0.21 * q[2] + 0.07 * noise(q[0] * 1.4, q[1] * 1.4, q[2] * 1.4, seed)
    seam = np.abs((tilt * 2.6 + 0.37 * seed) % 1 - 0.5)
    solid = solid + 0.030 * bedded * (1 - smooth(0.02, 0.17, seam)) * smooth(-0.5, 0.3, noise(q[0] * 1.1, q[1] * 1.1, q[2] * 1.1, seed + 3))
    solid = solid - 0.040 * fractal(q[0] * 1.6, q[1] * 1.6, q[2] * 1.6, 2, seed) - 0.021 * fractal(q[0] * 5.1, q[1] * 5.1, q[2] * 5.1, 3, seed + 5)
    chips = noise(q[0] * 3.3, q[1] * 3.3, q[2] * 3.3, seed + 11)
    solid = solid + 0.050 * bedded * smooth(0.40, 0.75, chips)
    return solid * size * float(stretch.min())


def stones(p):
    solid = None
    # Positions and sizes that DesertMap expects for one fallen group.
    group = [((0, 0.42, 0), 1.26), ((1.62, 0.16, 0.42), 0.76), ((-1.12, 0.06, 1.05), 0.50), ((0.62, 0.02, -1.42), 0.40), ((2.1, 0.0, -0.52), 0.29), ((-0.95, -0.02, -0.98), 0.24), ((0.95, -0.02, 1.32), 0.21)]
    for i, (at, size) in enumerate(group):
        one = boulder(p, at, size, 70 + i, 13 if i < 2 else 9, 1.0 if i == 0 else 0.4)
        solid = one if solid is None else np.minimum(solid, one)
    return solid


def sample(field, low, pitch, at):
    f = (at - low) / pitch
    f = np.clip(f, 0, np.array(field.shape) - 1.001)
    i = f.astype("i4")
    t = f - i
    total = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = np.abs(1 - dx - t[:, 0]) * np.abs(1 - dy - t[:, 1]) * np.abs(1 - dz - t[:, 2])
                total = total + w * field[i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz]
    return total


def keep_largest(mesh):
    """Joints can cut a sliver free. Remove everything but the main body."""
    model = bmesh.new()
    model.from_mesh(mesh)
    model.verts.ensure_lookup_table()
    seen, bodies = set(), []
    for start in model.verts:
        if start.index in seen:
            continue
        seen.add(start.index)
        body, edge = [start], [start]
        while edge:
            for link in edge.pop().link_edges:
                for v in link.verts:
                    if v.index not in seen:
                        seen.add(v.index)
                        body.append(v)
                        edge.append(v)
        bodies.append(body)
    bodies.sort(key=len)
    bmesh.ops.delete(model, geom=[v for body in bodies[:-1] for v in body], context="VERTS")
    model.to_mesh(mesh)
    model.free()


def light(ob, field, low, high, pitch):
    """Give each vertex the normal and the open sky of the full sculpture."""
    mesh = ob.data
    mesh.validate()
    n = len(mesh.vertices)
    at = np.empty(3 * n, "f4")
    mesh.vertices.foreach_get("co", at)
    at = at.reshape(-1, 3)
    at = np.stack([at[:, 0], at[:, 2], -at[:, 1]], 1)
    # Normals come from the full field, so the slimmed mesh keeps its shading.
    e = 1.1 * pitch
    grad = np.stack([sample(field, low, pitch, at + e * d) - sample(field, low, pitch, at - e * d) for d in np.eye(3, dtype="f4")], 1)
    grad /= np.maximum(1e-6, np.linalg.norm(grad, axis=1))[:, None]
    # Light that reaches each point: walk out through the field and compare the
    # clearance with the distance walked.
    shade = np.zeros(n, "f4")
    weight = 0
    for step in (0.35, 0.8, 1.7, 3.4):
        d = step * (high[1] - max(low[1], 0)) / 20
        clear = np.clip(sample(field, low, pitch, at + grad * d) / d, 0, 1)
        shade += clear / step**0.35
        weight += 1 / step**0.35
    shade = 0.30 + 0.70 * smooth(0.10, 0.95, shade / weight)
    colour = mesh.color_attributes.new("Shade", "FLOAT_COLOR", "POINT")
    colour.data.foreach_set("color", np.stack([shade, shade, shade, np.ones(n)], 1).astype("f4").ravel())
    mesh.color_attributes.active_color = colour
    mesh.polygons.foreach_set("use_smooth", np.ones(len(mesh.polygons), "?"))
    mesh.normals_split_custom_set_from_vertices(np.stack([grad[:, 0], -grad[:, 2], grad[:, 1]], 1))
    print(f"{ob.name}: {len(mesh.polygons)} triangles, {at.min(0).round(1)} to {at.max(0).round(1)}, shade {shade.mean():.2f}")


def carve(name, build, low, high, pitch, faces, floor, far=0, whole=True):
    low, high = np.array(low, "f4"), np.array(high, "f4")
    count = np.ceil((high - low) / pitch).astype("i") + 1
    axes = [low[i] + pitch * np.arange(count[i], dtype="f4") for i in range(3)]
    p = np.meshgrid(*axes, indexing="ij")
    field = build(p).astype("f4")
    if whole:
        # Joints leave fins that no real rock could hold up. Wear them away.
        depth = 9 * pitch
        field = np.maximum(field, 1.6 * (spread(np.clip(field, -depth, depth), 6) - 0.24 * depth))
    # Nothing below the sand is ever seen. Close the solid with a flat base.
    field = np.maximum(field, floor - p[1])
    for axis in range(3):
        for end in (0, -1):
            np.moveaxis(field, axis, 0)[end] = np.maximum(np.moveaxis(field, axis, 0)[end], pitch)
    grid = vdb.FloatGrid(background=3 * pitch)
    grid.copyFromArray(np.clip(field, -3 * pitch, 3 * pitch))
    points, tris, quads = grid.convertToPolygons(isovalue=0.0, adaptivity=0.0)
    mesh = bpy.data.meshes.new(name)
    # Blender is Z up. The exporter turns it back.
    at = points * pitch + low
    mesh.from_pydata(np.stack([at[:, 0], -at[:, 2], at[:, 1]], 1), [], [list(map(int, q)) for q in np.vstack([quads])] + [list(map(int, t)) for t in tris])
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    # Drop loose chips and the bottom, then spend the triangles on the shape.
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    if whole:
        keep_largest(mesh)
    slim = ob.modifiers.new("slim", "DECIMATE")
    slim.ratio = faces / max(1, sum(len(f.vertices) - 2 for f in mesh.polygons))
    slim.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=slim.name)
    distant = None
    if far:
        distant = ob.copy()
        distant.data = ob.data.copy()
        distant.name = distant.data.name = name + "_far"
        bpy.context.collection.objects.link(distant)
        bpy.context.view_layer.objects.active = distant
        slim = distant.modifiers.new("slim", "DECIMATE")
        slim.ratio = far
        bpy.ops.object.modifier_apply(modifier=slim.name)
        light(distant, field, low, high, pitch)
    light(ob, field, low, high, pitch)


def rubble(kind):
    def build(p):
        return boulder(p, (0, 0.22, 0), 0.92, 90 + 3 * kind, 12, 0.35)

    return build


def fallen(kind):
    """A block as large as a machine, for the garden on Whetstone Mesa."""

    def build(p):
        return boulder(p, (0, 0.10, 0), 0.95, 140 + 7 * kind, 10, 0.8)

    return build


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    only = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parts = [
        ("arch", arch, (-30, -4, -10), (30, 23, 11), 0.20, 30000, -3.4, 0.22),
        ("spire", spire, (-9, -4, -9), (9, 21, 10), 0.16, 9000, -3.4, 0.25),
        ("stone", stones, (-2.3, -1.3, -2.2), (2.9, 1.9, 2.2), 0.036, 5000, -1.15, 0.18, False),
        ("blockA", rubble(0), (-1.5, -0.8, -1.5), (1.5, 1.5, 1.5), 0.026, 460, -0.6),
        ("blockB", rubble(1), (-1.5, -0.8, -1.5), (1.5, 1.5, 1.5), 0.026, 460, -0.6),
        ("blockC", rubble(2), (-1.5, -0.8, -1.5), (1.5, 1.5, 1.5), 0.026, 460, -0.6),
        *((f"boulder{k}", fallen(k), (-1.5, -1.2, -1.5), (1.5, 1.4, 1.5), 0.022, 2600, -1.1) for k in range(4)),
    ]
    for part in parts:
        if not only or part[0] in only:
            carve(*part)
    target = ROOT / "assets/ground/landforms.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(target),
        export_format="GLB",
        export_yup=True,
        export_animations=False,
        export_materials="NONE",
        export_vertex_color="ACTIVE",
    )
    print(target, target.stat().st_size)


main()
