"""Tailor the Slipcrest rider in Blender, in the bike's attachment space.

Run python3 tools/racing_kit.py for the masks, then run
Blender --background --factory-startup -P tools/rider.py
All lengths in metres. +Z ahead, +X to rider's left, +Y up.
"""

from math import pi, sin, cos, exp, copysign, sqrt
from pathlib import Path

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

bpy.ops.wm.read_factory_settings(use_empty=True)
TAU = 2 * pi
ROOT = Path(__file__).resolve().parents[1]
materials = {}


def material(name, color, rough=0.58, metal=0):
    m = bpy.data.materials.new(name)
    if not m.use_nodes:
        m.use_nodes = True
    p = m.node_tree.nodes.get("Principled BSDF").inputs
    p["Base Color"].default_value = tuple((int(color[i : i + 2], 16) / 255) ** 2.2 for i in [0, 2, 4]) + (
        1,
    )
    p["Metallic"].default_value = metal
    p["Roughness"].default_value = rough
    materials[name] = m


for entry in [
    ("weave", "20232c"),
    ("sole", "15161b", 0.81),
    ("mold", "393b40", 0.47),
    ("team", "ee4318"),
    ("milk", "ebe6dd"),
    ("shell", "ece9df", 0.28),
    ("carbon", "10121b", 0.32),
    ("stripe", "ff420f", 0.26),
    ("iridium", "c88838", 0.078, 0.955),
    ("webbing", "252837", 0.83),
    ("leather", "342f30", 0.56),
    ("ceramic", "b8c4c7", 0.27, 0.66),
    ("hydration", "31566a", 0.49),
    ("thread", "ae9875", 0.69),
    ("amber", "ffbe37", 0.32),
    ("trim", "939494", 0.33, 0.67),
    ("kit", "272732", 0.81),
    ("decal", "eeeeee", 0.26),
    ("knit", "242126", 0.87),
]:
    material(*entry)


def occlusion(mesh):
    # Bake part-local occlusion only. Steering, wrist and knee motion retain
    # their range without leaving stale shadows behind on neighbouring parts.
    tree = BVHTree.FromPolygons([v.co for v in mesh.vertices], [f.vertices[:] for f in mesh.polygons])
    attr = mesh.color_attributes.new(name="Occlusion", type="BYTE_COLOR", domain="POINT")
    rays = []
    for i in range(48):
        z = (i + 0.5) / 48
        r = sqrt(1 - z * z)
        rays.append(Vector((r * cos(i * 2.39996), r * sin(i * 2.39996), z)))
    for v in mesh.vertices:
        q = Vector((0, 0, 1)).rotation_difference(v.normal)
        score = 0.0
        start = v.co + v.normal * 0.00046
        for d in rays:
            hit = tree.ray_cast(start, q @ d, 0.079)[3]
            if hit is not None:
                score += (1 - hit / 0.079) * d.z
        tint = max(0.18, 1 - score / 24)
        attr.data[v.index].color = (tint, tint, tint, 1)


def begin():
    global vs, fs, ids, seams
    vs = []
    fs = []
    ids = []
    seams = []


def vertex(p):
    x, y, z = p
    vs.append((x, -z, y))


def face(f, colour, uv=None):
    fs.append(f)
    ids.append(colour)
    if uv:
        seams.append((len(fs) - 1, uv))


def end(name):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vs, [], fs)
    slots = list(dict.fromkeys(ids))
    for m in slots:
        mesh.materials.append(materials[m])
    for f, c in zip(mesh.polygons, ids):
        f.material_index = slots.index(c)
        f.use_smooth = len(f.vertices) <= 4
    if seams:
        uv = mesh.uv_layers.new(name="Cut")
        for idx, points in seams:
            for i, pt in zip(mesh.polygons[idx].loop_indices, points):
                uv.data[i].uv = (pt[0] / 2048, 1 - pt[1] / 2048)
    mesh.update()
    entity = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(entity)
    bpy.context.view_layer.objects.active = entity
    entity.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    entity.select_set(False)
    mesh.update()
    occlusion(mesh)
    print(name, len(vs), "verts", len(fs), "faces")


def ring(rows, n, colour, section, uv=None, cap="sole", phase=-pi * 0.5):
    """Closed underarm seam, split UV loops. The surface normals stay shared."""
    start = len(vs)
    for j, row in enumerate(rows):
        for i in range(n):
            vertex(section(row, phase + i * TAU / n))
            if j:
                a = start + j * n + i
                b = start + j * n + (i + 1) % n
                c = colour if isinstance(colour, str) else colour[j - 1]
                boundary = None
                if uv:
                    boundary = (
                        uv(row, i / n),
                        uv(row, (i + 1) / n),
                        uv(rows[j - 1], (i + 1) / n),
                        uv(rows[j - 1], i / n),
                    )
                face((a, b, b - n, a - n), c, boundary)
    face(tuple(start + i for i in range(n)), cap)
    face(tuple(start + n * (len(rows) - 1) + i for i in reversed(range(n))), cap)


def sh(u, p):
    return copysign(abs(u) ** p, u)


def lerp(a, b, x):
    return a + (b - a) * x


def bell(t):
    return exp(-t * t)


def limit(k):
    return max(0.0, min(1.0, k))


def loft(rows, c, at=(0, 0, 0), n=32, p=1, warp=None, phase=-pi * 0.5):
    def sample(row, a):
        y, rx, rz = row[:3]
        x = rx * sh(sin(a), p)
        z = rz * sh(cos(a), p) + (row[3] if len(row) > 3 else 0)
        pos = warp(x, y, z, a) if warp else (x, y, z)
        return tuple(b + c for b, c in zip(at, pos))

    ring(rows, n, c, sample, cap=c if isinstance(c, str) else c[-1], phase=phase)


def oval(p, r, col, n=16):
    loft(
        [(r[1] * sin(i * pi / 10), r[0] * cos(i * pi / 10), r[2] * cos(i * pi / 10)) for i in range(-4, 5)],
        col,
        p,
        n,
    )


def pad(p, size, c, power=0.36):
    rx, ry, rz = [v * 0.5 for v in size]
    loft(
        [
            (ry * y, rx * k, rz * k)
            for y, k in [(-1, 0.83), (-0.82, 0.96), (-0.58, 1), (0.58, 1), (0.82, 0.96), (1, 0.83)]
        ],
        c,
        p,
        12,
        power,
    )


def hose(points, r, c, n=8, normal=None, p=1.0):
    # Project the previous tangent frame onto the next segment to avoid a
    # jump as a finger curls back under the grip or a trim strip turns.
    pts = list(map(Vector, points))
    lat = Vector(normal) if normal else None
    frames = []
    for i, v in enumerate(pts):
        d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        lat = (lat - lat.dot(d) * d).normalized() if lat else d.orthogonal().normalized()
        scale = r[i] if isinstance(r, list) else r
        width, depth = scale if isinstance(scale, tuple) else (scale, scale)
        frames.append((v, lat * width, d.cross(lat) * depth))
    ring(frames, n, c, lambda f, a: f[0] + f[1] * sh(cos(a), p) + f[2] * sh(sin(a), p), cap=c)


def bolt(x, y, z):
    s = copysign(1, x)
    hose([(x, y, z), (x + s * 0.003, y, z)], 0.008, "trim", 12)
    hose([(x + s * 0.003, y, z), (x + s * 0.004, y, z)], 0.003, "carbon", 6)


def smooth(rows, step):
    # Cubic anatomical sections, with centred finite differences at each measurement.
    result = [rows[0]]
    for i in range(len(rows) - 1):
        a, b = rows[i : i + 2]
        previous = rows[max(0, i - 1)]
        r = rows[min(i + 2, len(rows) - 1)]
        h = b[0] - a[0]
        count = max(1, round(h / step))
        for j in range(1, count + 1):
            t = j / count
            row = [lerp(a[0], b[0], t)]
            for k in range(1, len(a)):
                m = h * (b[k] - previous[k]) / (b[0] - previous[0])
                n = h * (r[k] - a[k]) / (r[0] - a[0])
                row.append(lerp(a[k], b[k], t * t * (3 - 2 * t)) + t * (1 - t) * (m * (1 - t) - n * t))
            result.append(row)
    return result


def crease(z):
    """A raised roll, its compressed trough, then a smaller trailing ridge."""
    return bell(z) - 0.55 * bell((z - 1.26) * 1.33) + 0.18 * bell((z - 2.5) * 1.9)


def jersey(row, a):
    y, rx, rz, center = row
    c = cos(a)
    s = sin(a)
    # Protective vest under a loose race jersey. Slightly squared top section,
    # lumbar hollow, deltoid clearance, spine channel and trapezius slope.
    back = limit(-c * 4)
    high = limit((y - 0.17) * 7)
    arch = 0.014 * back * bell(s * 5.2) * bell((y - 0.394) * 9)
    x = rx * sh(s, 0.9)
    z = center + rz * sh(c, 0.86) + arch
    yoke = bell((y - 0.412) / 0.135) * abs(s)
    fold = 0.012 * crease((y - 0.151 - 0.041 * sin(a - 0.4) - 0.023 * sin(2 * a)) / 0.018)
    fold += 0.012 * crease((y - 0.098 + 0.028 * cos(2 * a) - 0.007 * sin(4 * a)) / 0.013)
    fold += 0.009 * crease((y - 0.219 + 0.054 * sin(a * 1.0 + 1.1)) / 0.017) * (0.75 + 0.25 * sin(a * 3))
    fold += 0.006 * crease((y - 0.307 + 0.106 * sin(a + 0.27)) / 0.019) * (0.64 + 0.36 * cos(4 * a - 0.1))
    fold += 0.011 * crease((y - 0.366 + 0.16 * c - 0.037 * s) / 0.019) * yoke
    fold += 0.008 * crease((y - 0.433 + 0.135 * c) / 0.015) * yoke
    fold += 0.005 * crease((y - 0.372 - 0.10 * sin(a - 0.34)) / 0.023) * (0.45 + 0.55 * abs(s))
    fold += 0.004 * crease((y - 0.406 + 0.12 * sin(a + 0.74)) / 0.014) * (0.5 + 0.5 * abs(s))
    fold += 0.004 * (sin(a * 15 + y * 16) + 0.55 * sin(29 * a - y * 28)) * (0.34 + 0.66 * abs(s))
    # Short compression folds split outwards at the edge of the chest shield.
    for j in range(4):
        weight = bell((abs(s) - .76) * 4.2)
        fold += weight * .0069 * crease((y - .138 - .036*j - .064*cos(a*2+.4*j) - .012*sin(5*a+j))/ .0095)
    fold += .0052*crease((y-.46+.062*cos(3*a)-.055*s)/.011)*yoke
    fold *= limit((y - 0.062) * 45) * limit((0.538 - y) * 29)
    # Draw tighter diagonally toward the neck.
    seam = 0.0037 * bell((abs(x) + y * 0.94 - 0.587) / 0.007) * high
    return (x + (fold + seam) * s, y - 0.015 * s * s + (0.006 * cos(3 * a + y * 10)), z + (fold + seam) * c)


def torso():
    begin()
    # Hip seam at neutral seat, waist rising into a flexible kidney belt.
    loft(
        [
            (-0.094, 0.108, 0.097, -0.012),
            (-0.064, 0.144, 0.116, -0.014),
            (-0.025, 0.165, 0.126, -0.015),
            (0.025, 0.166, 0.121, -0.017),
            (0.071, 0.153, 0.112, -0.019),
            (0.092, 0.149, 0.11, -0.018),
        ],
        "weave",
        n=44,
        p=0.88,
    )
    loft(
        [
            (0.029, 0.163, 0.125, -0.015),
            (0.036, 0.168, 0.13, -0.014),
            (0.077, 0.162, 0.125, -0.017),
            (0.081, 0.159, 0.121, -0.017),
        ],
        ["mold", "knit", "carbon"],
        n=48,
        p=0.9,
    )
    for i in range(4):
        y = 0.039 + i * 0.011
        hose(
            [(x, y, -0.146 + 0.019 * abs(x / 0.121) ** 2) for x in (-0.107, -0.063, 0, 0.063, 0.107)],
            (0.004, 0.003),
            "mold",
            6,
            (0, 1, 0),
        )
    for s in (-1, 1):
        pad((s * 0.064, 0.061, -0.146), (0.023, 0.051, 0.009), "carbon")

        # Stretch panels, piped seams and abrasion reinforcement at the seat.
        def track(y):
            return [
                (s * x, y + dy, z)
                for x, dy, z in (
                    (0.005, 0, -0.141),
                    (0.061, 0.005, -0.137),
                    (0.096, 0.011, -0.122),
                    (0.128, 0.021, -0.098),
                    (0.158, 0.024, -0.053),
                )
            ]

        for j in range(6):
            y = 0.017 - 0.009 * j
            hose(track(y), (0.003, 0.003), "knit", 6, (0, 1, 0))
        hose(track(0.025), (0.0026, 0.002), "mold", 8, (0, 1, 0))
        hose(track(-0.034), (0.002, 0.002), "team", 8, (0, 1, 0))
        hose(
            [
                (s * x, y, z)
                for x, y, z in (
                    (0.058, -0.066, -0.122),
                    (0.094, -0.032, -0.125),
                    (0.116, 0.004, -0.11),
                    (0.148, 0.044, -0.071),
                )
            ],
            (0.002, 0.002),
            "mold",
            6,
        )
        pad((s * 0.068, 0.059, -0.152), (0.015, 0.019, 0.006), "stripe")
        pad((s * 0.068, 0.059, -0.156), (0.014, 0.009, 0.002), "carbon")
    pad((0, 0.056, 0.118), (0.084, 0.046, 0.012), "mold")
    pad((0, 0.056, 0.126), (0.051, 0.026, 0.006), "carbon")
    rows = smooth(
        [
            (0.058, 0.146, 0.116, -0.018),
            (0.084, 0.159, 0.12, -0.019),
            (0.144, 0.161, 0.119, -0.025),
            (0.196, 0.154, 0.119, -0.025),
            (0.246, 0.153, 0.12, -0.025),
            (0.31, 0.173, 0.128, -0.017),
            (0.389, 0.189, 0.133, -0.008),
            (0.451, 0.199, 0.121, -0.001),
            (0.474, 0.198, 0.111, 0.000),
            (0.502, 0.171, 0.092, 0.002),
            (0.533, 0.096, 0.074, 0.012),
            (0.539, 0.083, 0.066, 0.016),
        ],
        0.0038,
    )
    ring(rows, 120, "kit", jersey, lambda r, u: (7 + u * 2034, 14 + (0.539 - r[0]) * 812 / 0.481))
    # Deep padded collar, diagonal binding and balaclava under the helmet.
    loft(
        [
            (0.455, 0.071, 0.069, 0.023),
            (0.522, 0.072, 0.069, 0.018),
            (0.556, 0.069, 0.073, 0.009),
            (0.617, 0.063, 0.067, -0.021),
            (0.664, 0.052, 0.056, -0.034),
        ],
        "knit",
        warp=lambda x, y, z, a: (x + 0.002 * sin(a * 9 + y * 79), y, z + 0.003 * sin(y * 193 + a * 4)),
    )
    loft(
        [
            (0.495, 0.113, 0.112),
            (0.51, 0.114, 0.105),
            (0.526, 0.103, 0.099),
            (0.533, 0.091, 0.09),
            (0.538, 0.078, 0.079),
        ],
        ["carbon", "knit", "team", "knit"],
        n=56,
        warp=lambda x, y, z, a: (x, y - 0.018 * max(0, cos(a)) - 0.014 * sin(a) ** 2, z + 0.009),
    )
    # Low-profile rally hydration harness. Each strap follows the
    # garment on the same pivot. A bound edge rolls over each shoulder.
    for s in (-1,1):
        course = [(s*x,y,z) for x,y,z in [
            (.141,.194,.049),(.138,.24,.053),(.130,.281,.076),(.126,.328,.105),
            (.117,.368,.120),(.115,.402,.123),(.118,.459,.11),(.118,.498,.079),
            (.116,.518,.046),(.112,.525,.007),(.111,.514,-.061),
            (.116,.47,-.114),(.106,.405,-.146),(.11,.334,-.152),
            (.128,.265,-.121),(.127,.207,-.067),(.148,.186,-.017),(.141,.194,.037)]]
        hose(course,(.023,.005),"webbing",12,(1,0,0),.36)
        for side in (-1,1):
            seam=[(x+side*.021,y,z) for x,y,z in course]
            hose(seam,.0023,"leather",7)
        pad((s*.119,.399,.126),(.056,.052,.017),"carbon")
        for y in (.379,.416):
            pad((s*.119,y,.136),(.049,.005,.006),"mold")
        pad((s*.119,.399,.139),(.036,.025,.005),"webbing")
        pad((s*.117,.454,.109),(.037,.008,.006),"thread")
        hose([(s*.128,.24,.066),(s*.16,.232,.04),(s*.163,.227,-.049),
              (s*.131,.234,-.106)],(.018,.005),"webbing",10,(0,1,0),.4)
        # Centre the load at the sternum. A short buckle bridges the two
        # straps, covering the compressed fold across the chest.
        hose([(s*.136,.284,.068),(s*.106,.285,.097),(s*.081,.285,.112),
              (s*.034,.284,.121),(s*.01,.284,.121)], (.012,.003),"webbing",10,(0,1,0),.38)
        pad((s*.014,.285,.123),(.035,.031,.012),"carbon")
        pad((s*.021,.285,.129),(.005,.019,.005),"mold")
        # Reflective bartacks at the strap join.
        for j in range(5):
            x=s*(.101+j*.008)
            hose([(x,.397,.142),(x+s*.005,.402,.142)],.00087,"thread",6)
    # Roll-top bladder and a curved top welt, moved by the jacket bone.
    pad((0.,.345,-.156),(.215,.304,.067),"webbing",.52)
    pad((0.,.353,-.186),(.193,.258,.032),"leather",.49)
    for side in (-1,1):
        hose([(side*x,y,z) for x,y,z in [(0,.474,-.191),(.067,.466,-.192),
             (.089,.442,-.195),(.094,.375,-.198),(.087,.258,-.19),(.054,.22,-.182)]],
             .003,"carbon",9)
        for j in range(3):
            y=.278+.045*j
            pad((side*.071,y,-.203),(.044,.022,.006),"webbing")
        hose([(side*.081,.433,-.204),(side*.027,.409,-.207)],.004,"thread",7)
    hose([(.104,.456,-.139),(.123,.514,-.067),(.133,.531,.025),(.14,.504,.081),
          (.148,.461,.125),(.154,.401,.139),(.151,.367,.145),(.128,.339,.148),
          (.093,.333,.15),(.062,.342,.15),(.046,.357,.148)],.0062,"hydration",12)
    hose([(.063,.341,.15),(.047,.357,.148),(.043,.366,.148)],.009,"mold",12)
    pad((.044,.369,.148),(.024,.018,.012),"stripe")
    for j in range(3):
        def neck(a):
            return (.073*sin(a),.527+.009*j+.008*cos(3*a+j*.3),.011+.078*cos(a))
        hose([neck(i*TAU/52) for i in range(53)],.004,"knit",9)
    # Pack bellows, compression loops and a physical slip pocket for the
    # number panel. The front zipper terminates just below the rolled rim.
    for s in (-1,1):
        cord=[(s*x,y,z) for x,y,z in (
            (.058,.216,-.183),(.085,.235,-.191),(.099,.302,-.190),
            (.101,.388,-.186),(.088,.45,-.193),(.062,.465,-.196))]
        hose(cord,.0055,"stripe",9)
        for y in (.274,.372):
            strap=[(s*.108,y,-.148),(s*.109,y,-.177),
                   (s*.101,y,-.201),(s*.082,y,-.211),(s*.061,y,-.211)]
            hose(strap,(.0105,.0026),"webbing",8,(0,1,0),.28)
            pad((s*.083,y,-.211),(.027,.029,.008),"mold")
            pad((s*.083,y,-.217),(.014,.018,.005),"trim")
            pad((s*.081,y,-.22),(.009,.016,.003),"webbing")
        hose([(s*.082,.273,-.215),(s*.061,.30,-.212),
              (s*.064,.348,-.21),(s*.082,.372,-.215)],.0021,"amber",7)
        for k in range(10):
            y=.279+.0104*k
            hose([(s*.052,y,-.206),(s*.052,y+.0056,-.206)],.00078,"thread",5)
        # Retroreflective bars are split at the access zipper.
        hose([(s*.077,.259,-.205),(s*.057,.25,-.208),(s*.009,.25,-.207)],
             (.005,.002),"shell",9,(0,1,0),.5)
        hose([(s*.075,.24,-.201),(s*.056,.232,-.205),(s*.009,.232,-.204)],
             (.003,.002),"stripe",8,(0,1,0),.5)
    pad((0.,.317,-.204),(.119,.101,.007),"leather")
    hose([(-.067,.401,-.204),(0.,.398,-.208),(.067,.401,-.204)],.0036,"mold",9)
    pad((.041,.399,-.211),(.018,.009,.008),"trim")
    hose([(.041,.399,-.213),(.037,.37,-.217),(.046,.37,-.217),(.043,.399,-.213)],
         .0017,"stripe",7)
    end("Jacket")


def garment(rows, n, side, piece, phase):
    # Broad travelling folds with shorter, denser ones towards each flexion
    # point. The rear elbow cup is attached to the forearm, not the biceps.
    rows = smooth(rows, 0.0058)
    left, width = [(4, 712), (728, 621), (1364, 677)][piece]
    floor = rows[0][0]
    height = rows[-1][0] - floor

    def point(r, a):
        y, rx, rz, zoff = r
        s = sin(a)
        c = cos(a)
        t = (y - floor) / height
        f = 0.55 + 0.23 * cos(a * 2 - 0.4) + 0.16 * sin(a * 5 + y * 15)
        if piece == 0:
            # Bicep, tricep and deltoid.
            zoff += 0.008 * bell((y + 0.14) * 19) * max(0, c)
            rx += 0.004 * bell((y + 0.07) * 14) * side * s
            fold = 0.01 * crease((y + 0.26 + 0.044 * c + 0.017 * s) / 0.013)
            fold += 0.008 * crease((y + 0.221 + 0.043 * s - 0.017 * c) / 0.012)
            fold += 0.009 * crease((y + 0.157 + 0.048 * sin(a + 0.32)) / 0.015)
            fold += 0.01 * crease((y + 0.088 + 0.049 * sin(a - 0.83)) / 0.016)
            fold += 0.007 * crease((y + 0.014 - 0.047 * s) / 0.017)
        elif piece == 1:
            rx += 0.005 * bell((y + 0.087) * 16) * side * s
            fold = 0.009 * crease((y + 0.18 + 0.025 * s) / 0.013)
            fold += 0.007 * crease((y + 0.139 - 0.035 * c) / 0.013)
            fold += 0.009 * crease((y + 0.073 + 0.04 * c + 0.012 * s) / 0.013)
            fold += 0.006 * crease((y + 0.029 - 0.024 * s) / 0.012)
        else:
            zoff += 0.011 * bell((y + 0.181) * 12) * c
            rx += 0.009 * bell((y + 0.213) * 9) * side * s
            fold = 0.011 * crease((y + 0.318 + 0.038 * s) / 0.013)
            fold += 0.009 * crease((y + 0.287 - 0.047 * c) / 0.016)
            fold += 0.006 * crease((y + 0.187 + 0.064 * c) / 0.015)
            fold += 0.01 * crease((y + 0.09 - 0.059 * s) / 0.018)
            fold += 0.009 * crease((y + 0.058 + 0.032 * c) / 0.013)
        fold = (
            (1.28 * fold * f + 0.002 * sin(a * 9 + y * 17) + 0.0013 * sin(a * 14 - y * 37))
            * limit(t * 15)
            * limit((1 - t) * 10)
        )
        # Double needle seam over the inside of the sleeve and knee.
        fold += 0.0022 * bell((s * side + 0.79) * 29)
        return (s * (rx + fold), y + 0.0035 * sin(3 * a + y * 17), zoff + c * (rz + fold))

    ring(
        rows,
        n,
        "kit",
        point,
        lambda r, u: (left + u * width, 1541 + 494 * (1 - (r[0] - floor) / height)),
        phase=phase - pi,
    )


def limb(side, suffix):
    begin()
    garment(
        [
            (-0.335, 0.042, 0.045, 0),
            (-0.307, 0.059, 0.061, 0),
            (-0.264, 0.063, 0.061, -0.005),
            (-0.2, 0.066, 0.068, -0.002),
            (-0.128, 0.071, 0.076, 0.002),
            (-0.081, 0.077, 0.083, 0.003),
            (-0.037, 0.081, 0.083, 0.003),
            (0.012, 0.081, 0.082, 0),
            (0.044, 0.069, 0.066, 0),
            (0.066, 0.048, 0.046, 0),
            (0.077, 0.018, 0.016, 0),
        ],
        44,
        side,
        0,
        side * pi / 2,
    )
    end("Sleeve" + suffix)
    begin()
    garment(
        [
            (-0.249, 0.033, 0.038, 0),
            (-0.227, 0.04, 0.042, 0),
            (-0.168, 0.047, 0.05, 0.001),
            (-0.107, 0.056, 0.06, 0.002),
            (-0.063, 0.059, 0.061, 0.003),
            (-0.025, 0.061, 0.06, 0),
            (0.016, 0.057, 0.056, 0),
            (0.045, 0.041, 0.039, 0),
            (0.056, 0.012, 0.011, 0),
        ],
        40,
        side,
        1,
        pi,
    )
    # Sewn elbow reinforcement. A low-profile flex panel curls over the joint.
    loft(
        [
            (-0.119, 0.011, 0.005, 0.005),
            (-0.089, 0.037, 0.013, 0.002),
            (-0.023, 0.055, 0.022, 0),
            (0.008, 0.053, 0.021, 0.004),
            (0.032, 0.036, 0.015, 0.013),
            (0.043, 0.014, 0.008, 0.022),
        ],
        "knit",
        (0, 0, -0.046),
        28,
        0.88,
    )
    for i in range(3):
        y = -0.019 - i * 0.018
        hose(
            [
                (-0.034, y + 0.009, -0.062 + i * 0.001),
                (0, y, -0.069 + i * 0.002),
                (0.034, y + 0.009, -0.062 + i * 0.001),
            ],
            (0.003, 0.002),
            "mold",
        )
    loft(
        [(-0.259, 0.036, 0.036), (-0.249, 0.041, 0.039), (-0.217, 0.044, 0.047), (-0.212, 0.044, 0.046)],
        ["sole", "knit", "team"],
    )
    end("GloveSleeve" + suffix)
    hand(side, suffix)
    begin()
    garment(
        [
            (-0.438, 0.043, 0.043, 0),
            (-0.402, 0.066, 0.066, 0.002),
            (-0.35, 0.075, 0.076, 0.004),
            (-0.314, 0.073, 0.077, 0.003),
            (-0.213, 0.082, 0.088, 0.001),
            (-0.108, 0.092, 0.101, -0.005),
            (-0.043, 0.095, 0.118, -0.009),
            (0.019, 0.083, 0.109, -0.004),
            (0.067, 0.054, 0.064, 0.003),
        ],
        44,
        side,
        2,
        side * pi / 2,
    )
    loft(
        [
            (-0.454, 0.034, 0.026, 0.001),
            (-0.418, 0.063, 0.051, 0.012),
            (-0.382, 0.07, 0.055, 0.016),
            (-0.351, 0.068, 0.05, 0.011),
            (-0.317, 0.054, 0.036, 0),
            (-0.299, 0.032, 0.015, -0.01),
        ],
        "knit",
        (side * 0.018, 0, 0.026),
        28,
        0.77,
    )
    for i in range(7):
        y = -0.348 + i * 0.008
        hose([(-0.045, y, 0.069), (0, y - 0.003, 0.087), (0.045, y, 0.07)], (0.0035, 0.004), "mold", 6)
    oval((side * 0.05, -0.39, 0.013), (0.033, 0.069, 0.057), "knit")
    for i in range(4):
        z = -0.033 + i * 0.023
        hose(
            [
                (side * 0.059, -0.365, z + 0.016),
                (side * 0.074, -0.379, z + 0.021),
                (side * 0.079, -0.39, z + 0.028),
                (side * 0.054, -0.416, z + 0.05),
            ],
            (0.005, 0.003),
            "mold",
            6,
            (0, 0, 1),
        )
    end("Pants" + suffix)
    boot(side, suffix)


def hand(s, suffix):
    # The grip pivot is the centre of the rubber grip. Curl each finger back
    # underneath instead of terminating the forearm in a clenched ball.
    begin()
    oval((0, 0.014, -0.016), (0.049, 0.024, 0.043), "knit", 24)
    oval((0, 0.022, -0.014), (0.046, 0.022, 0.034), "team", 24)
    hose(
        [(-0.037, 0.034, -0.022), (-0.023, 0.047, -0.017), (0.023, 0.047, -0.017), (0.037, 0.034, -0.022)],
        (0.008, 0.004),
        "carbon",
        10,
        (0, 0, 1),
    )
    hose(
        [(0, 0.033, -0.049), (0, 0.037, -0.035), (0, 0.039, -0.02), (0, 0.033, -0.007)],
        [(0.035, 0.004), (0.041, 0.006), (0.039, 0.006), (0.034, 0.004)],
        "knit",
        12,
        (1, 0, 0),
        0.58,
    )
    for j in range(4):
        x = (j - 1.5) * s * 0.0217
        z = 0.004 * sin(j * 1.29) - 0.003
        y = -0.002 * abs(j - 1)
        hose(
            [
                (x, 0.026 + y, -0.023),
                (x, 0.029 + y, 0.007 + z),
                (x, 0.021, 0.023 + z),
                (x, 0.003, 0.028 + z),
                (x, -0.014, 0.019 + z),
                (x, -0.022, 0.006 + z),
                (x, -0.023, -0.004 + z),
            ],
            [0.0115, 0.0127, 0.0118, 0.0111, 0.01, 0.0095, 0.0076],
            "sole",
            10,
            (1, 0, 0),
        )
        hose(
            [
                (x, 0.035 + y, -0.022),
                (x, 0.038 + y, 0.007 + z),
                (x, 0.03, 0.028 + z),
                (x, 0.015, 0.036 + z),
            ],
            [(0.009, 0.003), (0.0107, 0.004), (0.0098, 0.004), (0.0088, 0.003)],
            "team",
            8,
            (1, 0, 0),
        )
        hose(
            [(x, 0.04 + y, 0.0 + z), (x, 0.042 + y, 0.009 + z), (x, 0.04 + y, 0.016 + z)],
            (0.0085, 0.002),
            "milk",
            8,
            (1, 0, 0),
            0.49,
        )
        for k in range(3):
            hose(
                [
                    (x - 0.008, 0.029 - k * 0.004, 0.031 + z + k * 0.002),
                    (x + 0.008, 0.029 - k * 0.004, 0.031 + z + k * 0.002),
                ],
                0.0016,
                "knit",
                6,
            )
    hose(
        [
            (-s * 0.034, 0.019, -0.037),
            (-s * 0.042, 0.001, -0.033),
            (-s * 0.047, -0.018, -0.022),
            (-s * 0.041, -0.027, -0.009),
            (-s * 0.028, -0.031, 0.005),
        ],
        [0.018, 0.017, 0.015, 0.013, 0.01],
        "team",
        12,
    )
    for i in range(3):
        x = -0.019 + i * 0.013
        hose([(x, 0.051, -0.013), (x + 0.008, 0.046, -0.028)], (0.003, 0.0018), "milk", 6, (1, 0, 0))
    end("Grip" + suffix)


def boot(s, suffix):
    # The shin shell overhangs the bootie. The two shells rotate separately at
    # the ankle pin so the arch and sole can stay on the foot peg.
    begin()
    loft(
        [
            (-0.412, 0.044, 0.052),
            (-0.359, 0.052, 0.056),
            (-0.328, 0.054, 0.061),
            (-0.274, 0.055, 0.065),
            (-0.216, 0.061, 0.073),
            (-0.159, 0.071, 0.076),
            (-0.133, 0.073, 0.077),
            (-0.093, 0.075, 0.079),
            (-0.078, 0.074, 0.08),
            (-0.049, 0.071, 0.077),
            (-0.018, 0.064, 0.071),
            (0.022, 0.055, 0.062),
        ],
        ["sole", "carbon", "mold", "sole", "knit", "mold", "knit", "sole", "knit", "sole", "knit"],
        n=36,
        p=0.92,
    )
    # Overlapping front shield with sweeping shin ridge and rubber lip.
    loft(
        [
            (-0.289, 0.021, 0.017, -0.023),
            (-0.246, 0.052, 0.034, -0.017),
            (-0.203, 0.056, 0.035, -0.007),
            (-0.118, 0.066, 0.038, 0.004),
            (-0.078, 0.075, 0.046, 0.003),
            (-0.057, 0.072, 0.047, 0.005),
            (-0.052, 0.071, 0.047, 0.005),
        ],
        ["mold", "shell", "shell", "stripe", "shell", "carbon"],
        (0, 0, 0.044),
        36,
        0.73,
        warp=lambda x, y, z, a: (x, y - 0.021 * abs(x / 0.076), z + 0.008 * max(0, cos(a)) ** 19),
    )
    for sign in (-1, 1):
        hose(
            [
                (sign * x, y, z)
                for x, y, z in (
                    (0.025, -0.246, 0.058),
                    (0.04, -0.197, 0.071),
                    (0.053, -0.131, 0.074),
                    (0.064, -0.105, 0.072),
                )
            ],
            (0.004, 0.003),
            "mold",
        )
    for i in range(4):
        x = -0.026 + i * 0.014
        hose([(x, -0.135, 0.086), (x + 0.009, -0.108, 0.095)], (0.004, 0.003), "carbon", 6, (1, 0, 0))
    loft(
        [
            (-0.357, 0.014, 0.028),
            (-0.334, 0.016, 0.049),
            (-0.283, 0.015, 0.054),
            (-0.217, 0.015, 0.05),
            (-0.16, 0.012, 0.058),
            (-0.12, 0.01, 0.055),
            (-0.098, 0.007, 0.048),
        ],
        "shell",
        (s * 0.059, 0, -0.008),
        24,
        0.8,
        warp=lambda x, y, z, a: (x + s * 0.08 * (y + 0.24), y, z),
    )
    hose(
        [
            (s * x, y, z)
            for x, y, z in (
                (0.064, -0.34, -0.042),
                (0.069, -0.283, -0.058),
                (0.075, -0.214, -0.049),
                (0.084, -0.138, -0.055),
            )
        ],
        0.005,
        "stripe",
        8,
    )
    # Forged buckles, latch pins, strap tails and miniature ratchet teeth.
    for j, (y, rx, rz) in enumerate(
        ((-0.125, 0.077, 0.087), (-0.183, 0.071, 0.083), (-0.247, 0.064, 0.074), (-0.318, 0.057, 0.068))
    ):
        loft(
            [
                (-0.012, rx * 0.99, rz * 0.99),
                (-0.01, rx, rz),
                (0.011, rx, rz),
                (0.012, rx * 0.99, rz * 0.99),
            ],
            ["mold", "sole", "mold"],
            (0, y, 0),
            32,
            0.9,
            warp=lambda x, y, z, a: (x, y - 0.127 * z, z),
        )
        x = s * (rx + 0.01)
        pad((x, y, 0.009), (0.016, 0.031, 0.068), "carbon")
        pad((x + s * 0.006, y, 0.021), (0.013, 0.021, 0.057), "trim")
        hose(
            [
                (x + s * 0.011, y, 0.044),
                (x + s * 0.018, y, 0.029),
                (x + s * 0.018, y, -0.002),
                (x + s * 0.011, y, -0.015),
            ],
            (0.007, 0.003),
            "mold",
            8,
            (0, 1, 0),
            0.55,
        )
        pad((x + s * 0.016, y, -0.014), (0.009, 0.016, 0.018), "stripe")
        for k in range(5):
            z = -0.022 - 0.006 * k
            hose(
                [(x + s * (0.006 - 0.001 * k), y - 0.008, z), (x + s * (0.006 - 0.001 * k), y + 0.008, z)],
                0.0016,
                "mold",
                6,
            )
        hose([(x + s * 0.013, y - 0.01, 0.03), (x + s * 0.013, y + 0.01, 0.03)], 0.0024, "trim", 8)
    # Rear leather gaiter, fluted stretch ribs and welt. The smaller
    # stitched gusset wraps the shin instead of leaving an exposed cylinder.
    for j in range(5):
        y = -0.073 - j * 0.01
        hose(
            [
                (s * 0.036, y - 0.007, -0.063),
                (s * 0.069, y, -0.033),
                (s * 0.076, y + 0.004, 0.007),
                (s * 0.065, y, 0.04),
            ],
            (0.0034, 0.0031),
            "mold",
            6,
            (0, 1, 0),
        )
    for j in range(5):
        y = -0.268 - j * 0.015
        hose(
            [(-0.041, y, -0.047), (0, y - 0.005, -0.067), (0.041, y, -0.047)],
            (0.006, 0.004),
            "mold",
            8,
            (0, 1, 0),
        )
    for i in range(3):
        z = -0.017 + i * 0.015
        hose(
            [(s * 0.073, -0.284, z), (s * 0.079, -0.254, z + 0.013)], (0.005, 0.003), "carbon", 8, (0, 0, 1)
        )
    hose([(s * 0.04, -0.353, 0.002), (s * 0.066, -0.353, 0.002)], 0.029, "carbon", 24)
    hose([(s * 0.067, -0.353, 0.002), (s * 0.07, -0.353, 0.002)], 0.02, "mold", 24)
    bolt(s * 0.07, -0.353, 0.002)
    end("Boot" + suffix)
    begin()

    # Slightly upturned toe last, pronounced heel block and a flexible arch.
    def toe(x, y, z, a):
        return (x * (0.87 + 0.14 * limit((z + 0.04) * 10)), y + 0.015 * limit((z - 0.119) * 13) ** 2, z)

    loft(
        [
            (-0.071, 0.058, 0.133, 0.052),
            (-0.065, 0.066, 0.146, 0.052),
            (-0.046, 0.066, 0.149, 0.052),
            (-0.04, 0.066, 0.148, 0.052),
            (-0.036, 0.064, 0.147, 0.052),
            (-0.019, 0.063, 0.145, 0.052),
            (0.005, 0.06, 0.127, 0.038),
            (0.024, 0.058, 0.092, 0.02),
            (0.053, 0.055, 0.066, 0.0),
            (0.068, 0.05, 0.057, 0.0),
        ],
        ["sole", "sole", "mold", "shell", "mold", "shell", "shell", "knit", "sole"],
        n=44,
        p=0.74,
        warp=toe,
    )
    # Abrasion strip, stitched heel cup and inset on the upper. Tapered
    # toe lets the rider slide under the shifter on the left.
    hose(
        [
            (s * x, y, z)
            for x, y, z in (
                (0.041, -0.042, 0.178),
                (0.059, -0.037, 0.149),
                (0.065, -0.036, 0.108),
                (0.066, -0.024, 0.069),
                (0.06, -0.021, 0.034),
            )
        ],
        [(0.003, 0.004), (0.008, 0.003), (0.01, 0.003), (0.012, 0.003), (0.009, 0.003)],
        "mold",
        8,
        (0, 1, 0),
        0.56,
    )
    hose(
        [
            (s * x, y, z)
            for x, y, z in (
                (0.025, -0.03, -0.089),
                (0.049, -0.02, -0.044),
                (0.056, -0.007, -0.019),
                (0.058, 0.019, -0.002),
            )
        ],
        [(0.009, 0.005), (0.012, 0.004), (0.009, 0.004), (0.004, 0.002)],
        "stripe",
        8,
        (0, 1, 0),
    )
    for k in range(10):
        z = 0.063 + 0.01 * k
        x = 0.066 - max(z - 0.111, 0) * 0.2
        hose([(s * x, -0.035, z), (s * x, -0.035, z + 0.006)], 0.0013, "shell", 5)
    for i in range(11):
        if i in (3, 4):
            continue
        z = -0.071 + i * 0.0239
        w = 0.051 if 1 <= i <= 8 else 0.039
        y = -0.069 + 0.015 * limit((z - 0.119) * 13) ** 2
        hose([(-w, y, z), (0, y, z + 0.012), (w, y, z)], (0.0085, 0.007), "sole", 8, (0, 0, 1), 0.41)
    hose(
        [
            (-0.05, -0.031, 0.172),
            (-0.029, -0.027, 0.192),
            (0, -0.027, 0.201),
            (0.029, -0.027, 0.192),
            (0.05, -0.031, 0.172),
        ],
        (0.009, 0.003),
        "trim",
        10,
        (0, 1, 0),
        0.53,
    )
    hose(
        [
            (s * 0.05, -0.036, -0.065),
            (s * 0.056, 0.006, -0.043),
            (s * 0.057, 0.031, -0.019),
            (s * 0.056, -0.008, 0.051),
            (s * 0.06, -0.025, 0.097),
        ],
        (0.013, 0.004),
        "carbon",
        10,
        (0, 1, 0),
    )
    for j in range(4):
        z = 0.072 + j * 0.013
        y = 0.031 - j * 0.0065
        hose(
            [(-0.044, y - 0.022, z), (0, y, z), (0.044, y - 0.022, z)], (0.006, 0.004), "mold", 8, (0, 0, 1)
        )
    hose(
        [
            (-0.06, -0.023, 0.067),
            (-0.046, 0.014, 0.052),
            (0, 0.038, 0.048),
            (0.046, 0.014, 0.052),
            (0.06, -0.023, 0.067),
        ],
        (0.011, 0.005),
        "carbon",
        10,
        (0, 0, 1),
    )
    pad((s * 0.053, 0.014, 0.051), (0.014, 0.018, 0.029), "trim")
    end("Sole" + suffix)


def helmet():
    begin()
    # Ring measurement: elevation, half breadth, rear depth and front reach.
    # The shell rises around the nape and sweeps down into the chin bar.
    outline = [
        (-0.145, 0.053, 0.059, 0.169),
        (-0.138, 0.081, 0.081, 0.2),
        (-0.132, 0.093, 0.095, 0.217),
        (-0.124, 0.101, 0.104, 0.221),
        (-0.11, 0.106, 0.115, 0.224),
        (-0.083, 0.112, 0.128, 0.222),
        (-0.073, 0.116, 0.137, 0.215),
        (-0.066, 0.117, 0.14, 0.207),
        (-0.057, 0.119, 0.143, 0.191),
        (-0.048, 0.12, 0.146, 0.142),
        (-0.028, 0.122, 0.152, 0.116),
        (0.012, 0.124, 0.156, 0.118),
        (0.04, 0.123, 0.154, 0.125),
        (0.056, 0.119, 0.151, 0.147),
        (0.065, 0.117, 0.147, 0.15),
        (0.08, 0.113, 0.14, 0.146),
        (0.104, 0.101, 0.128, 0.134),
        (0.124, 0.084, 0.11, 0.113),
        (0.138, 0.061, 0.083, 0.087),
        (0.146, 0.039, 0.054, 0.058),
        (0.151, 0.01, 0.014, 0.017),
    ]

    def shape(r, a):
        y, rx, rear, reach = r
        c = cos(a)
        s = sin(a)
        # Side channels run back to the exhaust ports and a rubber lower edge.
        jaw = limit((-y - 0.039) * 18)
        x = rx * sh(s, 0.91) * (1 - 0.21 * jaw * max(c, 0) ** 1.74)
        z = (reach if c > 0 else rear) * sh(c, 0.91)
        y += jaw * (0.025 - 0.026 * c) + 0.012 * jaw * abs(s)
        y -= 0.009 * limit((y - 0.02) * 16) * bell((abs(s) - 0.62) * 13)
        return x, y, z

    rows = smooth(outline, 0.0068)
    n = 80
    ring(rows, n, "decal", shape, lambda r, u: (9 + 2030 * u, 851 + (0.151 - r[0]) * 553 / 0.296))
    # Recessed eye opening and raised lower gasket. Leave the crown and
    # moulded chinbar on the continuous painted shell.
    for j, r in enumerate(rows[1:]):
        for i in range(n):
            c = cos(-pi * 0.5 + TAU * (i + 0.5) / n)
            if r[0] <= -0.135:
                ids[j * n + i] = "carbon"
            elif -0.059 < r[0] <= 0.054 and c > 0.18:
                ids[j * n + i] = "knit"

    # Goggle strap and double binding with a woven graphic.
    def band(row, a):
        t, offset = row
        c = cos(a)
        return (
            (0.128 + offset) * sh(sin(a), 0.94),
            0.007 + 0.045 * t + 0.007 * c,
            (0.16 + offset) * sh(c, 0.94),
        )

    ring(
        [(-0.5, 0.0), (-0.45, 0.002), (0.45, 0.002), (0.5, 0)],
        68,
        "decal",
        band,
        lambda r, u: (6 + 2036 * u, 1475 - 98 * r[0]),
        phase=0.0,
    )
    for t in (-0.5, 0.5):
        hose([band((t, 0.002), TAU * i / 64) for i in range(65)], 0.0016, "knit", 6)

    # Goggle perimeter in cylindrical wrap space. A lifted lower edge follows
    # the bridge of the nose. Each successive ring rolls across the seal and
    # lens. The visor is a singly curved, mirrored sheet clear of the jaw.
    def goggles(row, a):
        radius, depth = row
        theta = sh(sin(a), 0.71) * radius * 1.13
        h = sh(cos(a), 0.56) * radius
        notch = 0.021 * bell(theta * 5.6) * limit(-h * 2)
        return (
            (0.123 + depth) * sin(theta),
            0.005 + h * 0.046 + notch - 0.005 * abs(theta) ** 3,
            0.044 + (0.122 + depth) * cos(theta) + 0.002 * h + .0065*(1.-min(1.,h*h)),
        )

    layers = [
        (1.03, -0.027),
        (1.09, -0.018),
        (1.1, -0.009),
        (1.06, -0.004),
        (1.03, 0.002),
        (0.98, 0.006),
        (0.93, 0.005),
        (0.89, 0.002),
        (0.87, 0.004),
        (0.846, 0.006),
        (0.79, 0.006),
        (0.71, 0.006),
        (0.62, 0.006),
        (0.55, 0.006),
        (0.48, 0.006),
        (0.39, 0.006),
        (0.31, 0.006),
        (0.24, 0.006),
        (0.17, 0.006),
        (0.095, 0.006),
        (0.025, 0.006),
    ]
    ring(
        layers,
        112,
        ["knit", "carbon", "stripe", "stripe", "stripe", "amber", "carbon", "carbon", "carbon"]
        + ["iridium"] * (len(layers) - 10),
        goggles,
        cap="iridium",
    )
    for s in (-1, 1):
        # Tear-off studs and an outrigger anchored to the lens frame.
        oval((s * 0.13 * sin(0.85), 0.011, 0.044 + 0.13 * cos(0.85)), (0.0034, 0.0034, 0.0035), "trim", 10)
        hose(
            [(s * 0.119, 0.01, 0.104), (s * 0.128, 0.01, 0.075), (s * 0.124, 0.008, 0.032)],
            [(0.026, 0.006), (0.026, 0.007), (0.022, 0.006)],
            "carbon",
            10,
            (0, 1, 0),
            0.5,
        )
        for i in range(3):
            z = 0.043 + i * 0.014
            hose(
                [(s * 0.132, -0.004, z), (s * 0.132, 0.023, z + 0.009)],
                (0.004, 0.002),
                "stripe",
                6,
                (0, 0, 1),
            )
        # Ribbed elastomer trim and a side hinge on the outriggers.
        for j in range(2):
            y = -0.011 + j * 0.038
            hose([(s * 0.124, y, 0.049), (s * 0.133, y, 0.069), (s * 0.124, y, 0.091)], 0.0016, "mold", 6)
        hose(
            [(s * 0.106, -0.013, 0.062), (s * 0.112, -0.033, 0.086), (s * 0.105, -0.048, 0.101)],
            0.003,
            "carbon",
        )
    # A vented peak lifted at the nose, with thin injection-moulded edges.
    # Sections are horizontal spans across the peak from left to right.
    peak = [
        (-0.015, 0.103, 0.082, 0.009),
        (0.031, 0.121, 0.086, 0.011),
        (0.066, 0.128, 0.089, 0.011),
        (0.107, 0.136, 0.092, 0.01),
        (0.147, 0.139, 0.099, 0.009),
        (0.182, 0.13, 0.108, 0.008),
        (0.211, 0.115, 0.117, 0.007),
        (0.24, 0.101, 0.125, 0.006),
        (0.258, 0.079, 0.129, 0.005),
        (0.261, 0.078, 0.13, 0.003),
    ]

    def visor(row, a):
        z, rx, y, thickness = row
        s = sh(sin(a), 0.74)
        v = limit((z - 0.058) * 6)
        y -= abs(s) ** 2.6 * (0.037 + 0.006 * v)
        y += 0.009 * bell((abs(s) - 0.59) * 11) * v
        return rx * s, y + thickness * sh(cos(a), 0.18) * 0.5, z - 0.026 * s * s * v

    start = len(ids)
    ring(peak, 64, "carbon", visor, phase=0)
    for j, r in enumerate(peak[1:]):
        for i in range(64):
            a = TAU * (i + 0.5) / 64
            x = abs(sh(sin(a), 0.74))
            c = "carbon"
            if cos(a) > 0:
                c = "shell"
                if x > 0.86 or x < 0.23:
                    c = "stripe"
                elif 0.5 < x < 0.82:
                    c = "carbon"
                if 0.52 < x < 0.66 and j in (4, 5, 6):
                    c = "stripe"
                if 0.16 < x < 0.49 and j in (2, 3, 4):
                    c = "carbon"
            ids[start + j * 64 + i] = c
    # The strap buckle sits over the strap join. The rear outlet has two ducts.
    for pos in (-0.014, 0.014):
        hose([(pos, -0.014, -0.162), (pos, 0.024, -0.162)], (0.003, 0.003), "mold", 8, (1, 0, 0))
    for pos in (-0.016, 0.026):
        hose([(-0.016, pos, -0.162), (0.016, pos, -0.162)], 0.003, "mold", 8)
    for s in (-1, 1):
        # Shape of the exhaust follows the transverse curvature of the shell.
        shell = [
            (0.011, 0.083, -0.139),
            (0.037, 0.081, -0.137),
            (0.062, 0.076, -0.127),
            (0.083, 0.071, -0.11),
            (0.103, 0.056, -0.078),
        ]
        for j, (dy, dz, rad, col) in enumerate(
            (
                (0, 0, 0.013, "carbon"),
                (0.012, 0.002, 0.006, "shell"),
                (-0.012, -0.003, 0.004, "stripe"),
                (-0.001, -0.006, 0.002, "mold"),
            )
        ):
            hose(
                [(s * x, y + dy, z + dz) for x, y, z in shell],
                (rad, 0.011 if j == 0 else 0.006),
                col,
                8,
                (0, 1, 0),
                0.55,
            )
        # Taper the rectangular exhausts into the shell and divide the
        # opening into louvres. Bevel the painted surround above the filter.
        for x, y, z in shell:
            hose(
                [(s * x, y - 0.012, z - 0.009), (s * (x - 0.003), y + 0.014, z - 0.011)],
                (0.0025, 0.003),
                "mold",
                6,
                (1, 0, 0),
            )
        hose([(s * x, y + 0.007, z) for x, y, z in shell], (0.006, 0.016), "carbon", 10, (0, 1, 0))
        hose([(s * x, y + 0.013, z - 0.003) for x, y, z in shell], (0.004, 0.013), "shell", 10, (0, 1, 0))
        hose(
            [
                (s * x, y, z)
                for x, y, z in (
                    (0.042, 0.137, 0.054),
                    (0.052, 0.126, 0.082),
                    (0.067, 0.105, 0.101),
                    (0.077, 0.091, 0.109),
                )
            ],
            (0.011, 0.007),
            "carbon",
            8,
            (1, 0, 0),
            0.6,
        )
        hose(
            [
                (s * x, y, z)
                for x, y, z in (
                    (0.024, 0.113, -0.085),
                    (0.035, 0.142, -0.024),
                    (0.04, 0.141, 0.038),
                    (0.054, 0.123, 0.081),
                    (0.066, 0.104, 0.097),
                )
            ],
            [(0.003, 0.002), (0.006, 0.003), (0.006, 0.003), (0.009, 0.004), (0.01, 0.005)],
            "carbon",
            8,
            (1, 0, 0),
            0.68,
        )
        # Jaw intake, bridge gasket, peak suspension and visor screw.
        hose(
            [
                (s * x, y, z)
                for x, y, z in (
                    (0.112, -0.037, 0.028),
                    (0.114, -0.046, 0.065),
                    (0.099, -0.057, 0.117),
                    (0.072, -0.066, 0.163),
                    (0.031, -0.078, 0.202),
                )
            ],
            [(0.004, 0.003), (0.014, 0.005), (0.019, 0.006), (0.013, 0.005), (0.005, 0.005)],
            "carbon",
            8,
            (0, 1, 0),
            0.68,
        )
        for i in range(3):
            x = 0.113 - i * 0.0065
            hose(
                [
                    (s * (x - 0.016), -0.065, 0.087 + i * 0.014),
                    (s * x, -0.057, 0.091 + i * 0.014),
                    (s * (x - 0.009), -0.047, 0.103 + i * 0.014),
                ],
                0.0023,
                "mold",
                6,
            )
        hose(
            [
                (s * x, y, z)
                for x, y, z in (
                    (0.11, -0.05, 0.023),
                    (0.103, -0.071, 0.097),
                    (0.076, -0.088, 0.159),
                    (0.028, -0.104, 0.213),
                )
            ],
            (0.004, 0.004),
            "shell",
            8,
        )
        hose(
            [
                (s * 0.114, 0.05, 0.006),
                (s * 0.12, 0.051, 0.055),
                (s * 0.134, 0.059, 0.117),
                (s * 0.14, 0.065, 0.146),
                (s * 0.108, 0.081, 0.196),
            ],
            [(0.012, 0.004), (0.016, 0.006), (0.012, 0.005), (0.007, 0.004), (0.003, 0.002)],
            "stripe",
            8,
            (0, 1, 0),
            0.58,
        )
        hose([(s * 0.11, 0.052, 0.035), (s * 0.131, 0.052, 0.035)], 0.014, "carbon", 20)
        bolt(s * 0.132, 0.052, 0.035)
    # Bound, tapered edge of the peak.
    tip = peak[-1]
    hose([visor(tip, a * pi / 32) for a in range(-16, 17)], 0.002, "carbon", 6)
    for sign in (-1, 1):
        hose([visor(r, sign * pi * 0.5) for r in peak[2:]], 0.0027, "carbon", 6)
        hose([visor(r, sign * 0.4) for r in peak[3:-1]], 0.002, "stripe", 6)
    # Filter grille and ribbed breather over the chin bridge.
    for i in range(5):
        y = -0.047 - i * 0.005
        w = 0.01 + i * 0.0038
        z = 0.178 + i * 0.007
        hose([(-w, y, z), (0, y + 0.003, z + 0.005), (w, y, z)], 0.0017, "mold", 6)
    pad((0, -0.098, 0.218), (0.084, 0.061, 0.018), "carbon", 0.63)
    for x in (-0.022, 0.022):
        hose([(x, -0.12, 0.225), (x, -0.078, 0.225)], (0.002, 0.002), "mold", 6)
    for i in range(5):
        y = -0.117 + i * 0.009
        hose(
            [(-0.035, y + 0.008, 0.224), (0, y, 0.229), (0.035, y + 0.008, 0.224)],
            (0.0021, 0.0024),
            "mold",
            6,
            (0, 1, 0),
        )
    for s in (-1, 1):
        hose(
            [
                (s * 0.009, -0.021, 0.173),
                (s * 0.028, -0.042, 0.184),
                (s * 0.036, -0.067, 0.211),
                (s * 0.036, -0.088, 0.222),
            ],
            [0.003, 0.005, 0.005, 0.003],
            "carbon",
        )
    # Recessed intakes on the wrapped cheek rather than a flat
    # painted dark stripe. Wrist, bar and neck attachements stay intact.
    for side in (-1,1):
        def cheek(t,v):
            a=side*(.49+t*.79)
            r=(-.121+.048*t+.027*v,.104+.010*t,.124,.224-.011*t)
            x,y,z=shape(r,a)
            return Vector((x+side*.005, y+.002*sin(t*pi), z+.005))
        # Individual fins with contrasting lips spanning the dark recess.
        for k in range(12):
            u=k/12
            hose([cheek(u,v) for v in (0.,.5,1.)],(.006,.0035),"carbon",7,(0,0,1),.32)
        for v in (-.09,1.065):
            hose([cheek(j/16,v) for j in range(17)],.0035,"mold",7)
        for j in range(6):
            u=j*.16+.03
            hose([cheek(u+.045*v,v)+Vector((side*.004,0,.003)) for v in (0.,.4,1.)],.00145,"mold",6)
        # Tear-off film cartridges, protective tabs and axle pins
        # sit outside the goggle frame between the lens and the elastic.
        x=side*.124
        hose([(x,-.025,.112),(x,-.021,.112),(x,.033,.108),(x,.039,.108)],
             [.009,.013,.013,.009],"mold",16)
        for y in (-.022,.029):
            pad((x,y,.112),(.026,.009,.026),"carbon",.73)
        for j in range(4):
            pad((side*.136,.009-j*.006,.111),(.004,.003,.018),"leather")
        for v in (-.36,.36):
            hose([band((v,.0032), side*(1.25+i*.025)) for i in range(72)],.0008,"thread",5)
        for j in range(3):
            q=1.47+j*.052
            hose([band((v,.005),side*q) for v in (-.46,.0,.46)],.0024,"mold",6)
        hose([goggles((.91,.0074),side*i*pi/49) for i in range(50)],.0016,"leather",7)
    end("Helmet")


torso()
helmet()
for side, suffix in ((1, "L"), (-1, "R")):
    limb(side, suffix)
bpy.ops.export_scene.gltf(
    filepath=str(ROOT / "assets/rides/pilot.glb"),
    export_format="GLB",
    export_yup=True,
    export_animations=False,
    export_vertex_color="ACTIVE",
)
