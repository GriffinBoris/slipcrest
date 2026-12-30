"""Conifer and alder boughs for the tree crowns, modelled leaf by leaf.

Each bough is real geometry, lit by an even sky with a soft sun above it, so
the inner twigs fall into shade and the leaf tips catch light. The render fills
the first four squares of assets/ground/sprigs.png. tools/branches.py draws the
other four (sedge, reeds, cattail and fern).

    Blender --background --factory-startup -P tools/boughs.py [-- preview.png]

Red is relative reflectance, green a transmission mask, blue the share of wood
and alpha the coverage. Afterwards run tools/stand_bake.gd to redraw the
distant trees from the new crowns.
"""
import sys
from math import cos, pi, sin
from pathlib import Path
from random import Random

import bpy
import numpy as np
from mathutils import Matrix, Vector

SIDE = 768
ATLAS = Path(__file__).resolve().parents[1] / 'assets/ground/sprigs.png'
rng = Random()
u = rng.uniform


class Shape:
    """One mesh with a colour per corner: transmission and wood."""

    def __init__(self):
        self.points, self.faces, self.marks = [], [], []

    def add(self, points, faces, mark):
        first = len(self.points)
        self.points += points
        self.faces += [tuple(first + i for i in face) for face in faces]
        self.marks += [mark] * len(points)

    def tube(self, path, start, end, sides=5):
        rings, faces = [], []
        for i, p in enumerate(path):
            along = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
            a = along.orthogonal().normalized()
            b = along.cross(a)
            r = start + (end - start) * i / (len(path) - 1)
            rings += [p + (a * cos(k * 2 * pi / sides) + b * sin(k * 2 * pi / sides)) * r for k in range(sides)]
            if i:
                faces += [((i - 1) * sides + k, (i - 1) * sides + (k + 1) % sides, i * sides + (k + 1) % sides, i * sides + k) for k in range(sides)]
        self.add(rings, faces, (0.06, 1.0))

    def needle(self, at, tip, width, face):
        side = (tip - at).cross(face)
        if side.length < 1e-7:
            return
        side = side.normalized() * width
        mid = at.lerp(tip, 0.55)
        self.add([at - side * 0.5, at + side * 0.5, mid + side, tip, mid - side], [(0, 1, 2, 4), (4, 2, 3)], (0.30, 0.0))

    def leaf(self, at, axis, up, length):
        """An oval alder leaf, folded along its midrib and drooping at the tip."""
        side = axis.cross(up).normalized()
        up = side.cross(axis).normalized()
        fold, droop, width = u(0.10, 0.42), u(0.02, 0.28), length * u(0.29, 0.37)
        rows, points, faces = 6, [], []
        for i in range(rows + 1):
            t = i / rows
            half = width * sin(pi * min(1, t * 0.96 + 0.035) ** 0.86) ** 0.72
            # Shallow teeth, alternating along the edge.
            half *= 1 + (0.07 if i % 2 else -0.04)
            spine = at + axis * (length * t) - up * (droop * length * t * t)
            points += [spine - side * half + up * (fold * half), spine, spine + side * half + up * (fold * half)]
            if i:
                a = i * 3
                faces += [(a - 3, a - 2, a + 1, a), (a - 2, a - 1, a + 2, a + 1)]
        self.add(points, faces, (u(0.42, 0.72), 0.0))

    def build(self, name):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([tuple(p) for p in self.points], [], self.faces)
        layer = mesh.color_attributes.new('mark', 'FLOAT_COLOR', 'POINT')
        marks = np.ones((len(self.marks), 4), np.float32)
        marks[:, :2] = self.marks
        layer.data.foreach_set('color', marks.ravel())
        body = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(body)
        return body


def bent(a, b, sag, steps=5):
    return [a.lerp(b, i / steps) + Vector((0, 0, 1)) * (sag * 4 * (i / steps) * (1 - i / steps)) for i in range(steps + 1)]


def along(path, t):
    f = min(0.99999, max(0, t)) * (len(path) - 1)
    return path[int(f)].lerp(path[int(f) + 1], f % 1), (path[int(f) + 1] - path[int(f)]).normalized()


def shoot(shape, path, density, needle):
    """Needles stand all round a twig and lean towards its tip."""
    length = sum((b - a).length for a, b in zip(path, path[1:]))
    shape.tube(path, 0.0030, 0.0012, 4)
    count = int(length * density)
    for i in range(count):
        t = (i + u(0, 1)) / count
        at, axis = along(path, t)
        around = axis.orthogonal().normalized()
        around.rotate(Matrix.Rotation(i * 2.39996 + u(-0.3, 0.3), 3, axis))
        # Fewer grow straight down, and the rest comb upwards.
        around = (around + Vector((0, 0, 0.35))).normalized()
        lean = u(0.55, 1.05) + 0.7 * max(0, t - 0.8) * 5
        tip = at + (around + axis * lean).normalized() * needle * u(0.72, 1.12) * (1 - 0.25 * t)
        shape.needle(at, tip, needle * 0.040, Vector((u(-1, 1), u(-1, 1), 1)))


def conifer(shape, turn):
    top = Vector((turn * 0.55, 0.80, 0.03))
    trunk = bent(Vector((0, -0.01, 0)), top, 0.03, 9)
    shape.tube(trunk, 0.0125, 0.003, 7)
    for n in range(1, 17):
        t = n / 17 + u(-0.018, 0.018)
        root, axis = along(trunk, t)
        side = 1 if n % 2 else -1
        reach = (0.42 * (1 - t) ** 0.72 + 0.05) * u(0.84, 1.12) * min(1, 0.45 + 3.2 * t)
        heading = Vector((side * u(0.80, 0.98), u(0.46, 0.80) + 0.35 * t, u(-0.20, 0.14)))
        limb = bent(root, root + heading.normalized() * reach, u(-0.018, 0.02), 6)
        shoot(shape, limb, 720, 0.030)
        twigs = int(reach / 0.030)
        for i in range(1, twigs):
            f = (i + u(-0.25, 0.25)) / twigs
            at, along_limb = along(limb, f)
            way = 1 if i % 2 else -1
            turned = Matrix.Rotation(way * u(0.65, 1.0), 3, 'Z') @ along_limb
            turned.z += u(-0.35, 0.22)
            size = (0.135 * (1 - f) + 0.034) * u(0.75, 1.15) * min(1, reach / 0.22)
            shoot(shape, bent(at, at + turned.normalized() * size, u(-0.01, 0.006), 3), 830, 0.027)
    shoot(shape, trunk[-4:], 900, 0.032)


def alder(shape, turn):
    top = Vector((turn * 0.6, 0.78, 0.02))
    trunk = bent(Vector((0, -0.01, 0)), top, 0.02, 9)
    shape.tube(trunk, 0.0105, 0.0022, 7)

    def leaves(path, spacing, first):
        length = sum((b - a).length for a, b in zip(path, path[1:]))
        count = max(3, int(length / spacing))
        for i in range(count):
            t = first + (1 - first) * (i + 0.5) / count
            at, axis = along(path, t)
            way = 1 if i % 2 else -1
            out = Matrix.Rotation(way * u(0.55, 1.25), 3, 'Z') @ axis
            out.z += u(-0.55, 0.30)
            face = Vector((u(-0.55, 0.55), u(-0.45, 0.45), 1)).normalized()
            stem = at + out.normalized() * u(0.008, 0.016)
            shape.tube([at, stem], 0.0010, 0.0008, 3)
            shape.leaf(stem, out.normalized(), face, u(0.030, 0.047) * (0.78 + 0.35 * sin(pi * t)))
        at, axis = along(path, 1)
        shape.leaf(at, axis, Vector((u(-0.4, 0.4), 0, 1)), u(0.030, 0.044))

    for n in range(1, 13):
        t = n / 13 + u(-0.026, 0.026)
        root, axis = along(trunk, t)
        side = 1 if n % 2 else -1
        reach = (0.36 * (1 - t) ** 0.6 + 0.07) * u(0.72, 1.2) * min(1, 0.55 + 2.2 * t)
        heading = Vector((side * u(0.62, 0.95), u(0.60, 0.95), u(-0.30, 0.30)))
        limb = bent(root, root + heading.normalized() * reach, u(-0.02, 0.03), 5)
        shape.tube(limb, 0.0048, 0.0014, 5)
        leaves(limb, 0.019, 0.20)
        for i in range(1, int(reach / 0.060) + 1):
            at, along_limb = along(limb, i / (reach / 0.060 + 1))
            way = 1 if i % 2 else -1
            turned = Matrix.Rotation(way * u(0.5, 1.0), 3, 'Z') @ along_limb
            turned.z += u(-0.5, 0.4)
            twig = bent(at, at + turned.normalized() * u(0.050, 0.130), u(-0.01, 0.01), 3)
            shape.tube(twig, 0.0022, 0.0009, 4)
            leaves(twig, 0.0155, 0.2)
    leaves(trunk[5:], 0.018, 0.0)


def material(kind):
    mat = bpy.data.materials.new(kind)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    nodes.clear()
    out = nodes.new('ShaderNodeOutputMaterial')
    if kind == 'mark':
        mark = nodes.new('ShaderNodeAttribute')
        mark.attribute_name = 'mark'
        glow = nodes.new('ShaderNodeEmission')
        links.new(mark.outputs['Color'], glow.inputs['Color'])
        links.new(glow.outputs[0], out.inputs['Surface'])
    else:
        front, back, add = nodes.new('ShaderNodeBsdfDiffuse'), nodes.new('ShaderNodeBsdfTranslucent'), nodes.new('ShaderNodeAddShader')
        front.inputs['Color'].default_value = (0.42, 0.42, 0.42, 1)
        back.inputs['Color'].default_value = (0.22, 0.22, 0.22, 1)
        links.new(front.outputs[0], add.inputs[0])
        links.new(back.outputs[0], add.inputs[1])
        links.new(add.outputs[0], out.inputs['Surface'])
    return mat


def pixels(scene, mat, samples):
    scene.cycles.samples = samples
    bpy.context.view_layer.material_override = mat
    path = Path(bpy.app.tempdir) / f'{mat.name}.exr'
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    image = bpy.data.images.load(str(path), check_existing=False)
    out = np.empty(SIDE * SIDE * 4, np.float32)
    image.pixels.foreach_get(out)
    bpy.data.images.remove(image)
    return out.reshape(SIDE, SIDE, 4)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    prefs = bpy.context.preferences.addons['cycles'].preferences
    try:
        prefs.compute_device_type = 'METAL'
        prefs.get_devices()
        for device in prefs.devices:
            device.use = True
        scene.cycles.device = 'GPU'
    except TypeError:
        pass
    scene.cycles.use_denoising = False
    scene.cycles.max_bounces = 3
    scene.render.resolution_x = scene.render.resolution_y = SIDE
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = 'OPEN_EXR'
    scene.render.image_settings.color_mode = 'RGBA'
    scene.view_settings.view_transform = 'Raw'
    scene.world = bpy.data.worlds.new('sky')
    scene.world.use_nodes = True
    scene.world.node_tree.nodes['Background'].inputs[0].default_value = (0.62, 0.62, 0.62, 1)
    lamp = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
    lamp.data.energy, lamp.data.angle = 2.6, 0.5
    # The crown stands in daylight from above, which is towards the tip.
    lamp.rotation_euler = Vector((0.1, 0.62, 0.78)).to_track_quat('Z', 'Y').to_euler()
    bpy.context.collection.objects.link(lamp)
    eye = bpy.data.objects.new('eye', bpy.data.cameras.new('eye'))
    eye.data.type, eye.data.ortho_scale = 'ORTHO', 1.0
    eye.location = (0, 0.5, 4)
    bpy.context.collection.objects.link(eye)
    scene.camera = eye
    lit, mark = material('lit'), material('mark')

    image = bpy.data.images.load(str(ATLAS), check_existing=False)
    image.colorspace_settings.name = 'Non-Color'
    image.alpha_mode = 'CHANNEL_PACKED'
    wide, high = image.size
    atlas = np.empty(wide * high * 4, np.float32)
    image.pixels.foreach_get(atlas)
    atlas = atlas.reshape(high, wide, 4)
    for index in range(4):
        rng.seed(51203 + 77 * index)
        shape = Shape()
        (conifer if index < 2 else alder)(shape, u(-0.09, -0.02) if index % 2 else u(0.02, 0.09))
        body = shape.build(f'bough{index}')
        # Several twigs reach past the square. Draw them in, never cut them.
        xs = [abs(p.x) for p in shape.points]
        ys = [p.y for p in shape.points]
        body.scale = (min(1, 0.485 / max(xs)), min(1, 0.985 / max(ys)), 1)
        light, marks = pixels(scene, lit, 48), pixels(scene, mark, 16)
        bpy.data.objects.remove(body)
        cover = np.clip(light[..., 3:], 0, 1)
        shade = light[..., :3].mean(-1, keepdims=True) / np.maximum(cover, 1e-4)
        note = marks[..., :3] / np.maximum(marks[..., 3:], 1e-4)
        inside = cover[..., 0] > 0.5
        low, top = np.percentile(shade[inside], (3, 98))
        red = 0.16 + 0.80 * np.clip((shade - low) / (top - low), 0, 1.05)
        tile = np.concatenate([red, note[..., :1], note[..., 1:2], cover], -1)
        # Bleed the mean colour outwards so the mips keep no dark fringe.
        empty = cover[..., 0] < 0.02
        tile[empty, :3] = tile[inside, :3].mean(0)
        print('BOUGH', index, 'faces', len(shape.faces), 'cover', round(float(inside.mean()), 3), 'red', round(float(red[inside].mean()), 3))
        x, y = index % 2 * SIDE, high - (index // 2 + 1) * SIDE
        atlas[y : y + SIDE, x : x + SIDE] = np.clip(tile, 0, 1)
    target = sys.argv[sys.argv.index('--') + 1] if '--' in sys.argv else str(ATLAS)
    image.pixels.foreach_set(atlas.ravel())
    image.filepath_raw = target
    image.file_format = 'PNG'
    image.save()


main()
