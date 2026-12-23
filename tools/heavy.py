"""Build the two long-travel chassis and the small-vehicle lamp kit.

Run python3 tools/heavy_print.py for the livery, then
Blender --background --factory-startup -P tools/heavy.py for this mesh.
Metres, +X driver's left, +Y up, +Z forward. Cab, hood and cage sections
register to existing driver, suspension, hardware and camera anchors.
"""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from vehicle_mesh import (
    V,
    X,
    Y,
    Z,
    I,
    bpy,
    sin,
    cos,
    pi,
    tau,
    rot,
    tube,
    box,
    pipe,
    shell,
    solid,
    section,
    finish,
    beam,
    muffler,
    materials,
    face,
    loop,
)

sides = (-1, 1)


def material(name, color, metallic, roughness):
    m = materials["rib"].copy()
    m.name = name
    bs = m.node_tree.nodes.get("Principled BSDF").inputs
    bs["Base Color"].default_value = tuple(
        (int(color[i : i + 2], 16) / 255) ** 2.2 for i in (0, 2, 4)
    ) + (1,)
    bs["Metallic"].default_value = metallic
    bs["Roughness"].default_value = roughness
    materials[name] = m


material("heavy_print", "ffffff", 0.071, 0.293)
material("reflector", "bad1e1", 0.93, 0.091)
material("lens", "49070a", 0.33, 0.183)
material("carbon", "222a33", 0.34, 0.291)
material("anodized", "6d7881", 0.84, 0.407)
material("tint", "162133", 0.52, 0.17)

# Dedicated rig geometry owns wheel spin, driver and moving gauges. The new
# rigid shell lives in one mesh with one draw surface per shared finish.
uvs = {}
tile_x = 0
INK = "heavy_print"
DOOR = (0, 0, 1024, 640)
ROOF = (0, 640, 1024, 640)
LOGO = (0, 1280, 1024, 192)
PLATE = (0, 1472, 512, 256)
NUM = (512, 1472, 512, 256)
LABEL = (0, 1728, 512, 320)
ROAD = (512, 1728, 512, 320)


def chassis(name, ao):
    finish(name, ao=ao)
    mesh = bpy.data.objects[name].data
    # Blender's automatic shell winding has no inside/outside reference for
    # open panels. A positive UV Jacobian always follows right cross up.
    attr = mesh.color_attributes["Cavity"]
    for f in mesh.polygons:
        if f.vertices[0] in uvs:
            a, b, c = [V(uvs[k]) for k in f.vertices[:3]]
            if (b - a).cross(c - a) < 0:
                f.flip()
                for k in f.vertices:
                    attr.data[k].color = (0.9, 0.9, 0.9, 1.0)
    mesh.update()
    uv = mesh.uv_layers.new(name="Vinyl")
    for v in mesh.loops:
        if v.vertex_index in uvs:
            uv.data[v.index].uv = uvs[v.vertex_index]
        else:
            # Non-printed material surfaces use their own local-space shading.
            x, y, z = mesh.vertices[v.vertex_index].co
            uv.data[v.index].uv = ((x + y * 0.641) * 0.25 + 0.5, (z - y * 0.34) * 0.25)
    uvs.clear()


def vinyl(label, fn, nx=1, ny=1):
    # Lay the UV lattice directly on the pressed shell, not a flat rectangle
    # in front of it. Winding follows right x up, out of each body surface.
    x, y, w, h = label
    prev = None
    for j in range(ny + 1):
        v = j / ny
        row = loop([fn(i / nx, v) for i in range(nx + 1)])
        for i, idx in enumerate(row):
            uvs[idx] = (
                ((0 if label == ROAD else tile_x) + x + 6 + (w - 12) * i / nx) / 2048,
                1.0 - (y + h - 6 - (h - 12) * v) / 2048,
            )
            if i and prev:
                face((prev[i - 1], prev[i], row[i], row[i - 1]), INK, True)
        prev = row


def plaque(label, p, w, h, right=-X, up=Y):
    vinyl(label, lambda u, v: V(p) + w * (u - 0.5) * right + h * (v - 0.5) * up)


def curve(pts, steps=4):
    pts = list(map(V, pts))
    out = []
    for i, (a, b) in enumerate(zip(pts, pts[1:])):
        da = 0.5 * (b - pts[max(i - 1, 0)])
        db = 0.5 * (pts[min(i + 2, len(pts) - 1)] - a)
        for j in range(steps):
            u = j / steps
            out.append(a.lerp(b, u * u * (3 - 2 * u)) + u * (1 - u) * ((1 - u) * da - u * db))
    return out + [pts[-1]]


def hose(pts, r, col="rubber", n=8):
    pipe(curve(pts), r, col, n)


def pod(at, w, h, depth, r, col, m=I, steps=3):
    # ABS housing with a radiused seam and return along the edge.
    fillet = min(depth * 0.22, r * 0.4, 0.009)
    c = V(at)

    def profile(z, t):
        points = []
        for n in range(4):
            for j in range(steps + 1):
                a = (n + j / steps) * pi * 0.5
                x = (w * 0.5 - r) * (1 if n in (0, 3) else -1) + (r - t) * cos(a)
                y = (h * 0.5 - r) * (1 if n < 2 else -1) + (r - t) * sin(a)
                points.append(c + m @ V((x, y, z)))
        return points

    shell(
        [
            profile(-depth * 0.5, fillet),
            profile(-depth * 0.5 + fillet, 0),
            profile(depth * 0.5 - fillet, 0),
            profile(depth * 0.5, fillet),
        ],
        col,
    )


def bolt(p, n, r=0.006):
    p = V(p)
    tube(p - r * 0.36 * n, p + r * 0.22 * n, 1.54 * r, "wire", 10)
    tube(p + 0.19 * r * n, p + 0.94 * r * n, r, "alloy", 6)
    tube(p + 0.91 * r * n, p + r * n, 0.46 * r, "rib", 6)


def visor(s, x, y, z):
    # Injection-moulded back, flexible stalk, blue anti-dazzle mirror.
    base = V((x * s, y, z))
    end = base + V((0.143 * s, 0.052, -0.059))
    m = rot(0.367 * s, "Y") @ rot(-0.07)
    tube(base - 0.01 * X * s, end, 0.016, "rib")
    tube(base - 0.01 * X * s, base + 0.036 * s * X, 0.031, "wire")
    tube(end - 0.011 * s * X, end + 0.042 * s * X, 0.023, "carbon")
    pos = end + V((0.068 * s, 0.022, 0))
    pod(pos, 0.226, 0.133, 0.072, 0.028, "carbon", m)
    pod(pos - m @ Z * 0.032, 0.207, 0.117, 0.024, 0.023, "rib", m)
    pod(pos - m @ Z * 0.044, 0.191, 0.106, 0.014, 0.019, "reflector", m)
    pod(pos + m @ Z * 0.036, 0.177, 0.057, 0.015, 0.016, "wire", m)
    for j in range(3):
        box(pos + m @ V((s * (0.046 + j * 0.014), 0, 0.045)), (0.008, 0.034, 0.009), "amber", m)


def projector(p, r):
    # Machined surround, dark anti-glare cup, retaining lip and LED optic.
    p = V(p)
    for a, b, r1, r2, col in [
        (-0.96, -0.31, 0.82, 1.0, "wire"),
        (-0.32, -0.18, 1.0, 0.96, "anodized"),
        (-0.21, -0.14, 0.86, 0.81, "rib"),
        (-0.14, -0.07, 0.74, 0.72, "reflector"),
        (-0.09, -0.02, 0.57, 0.56, "tint"),
        (-0.04, 0.091, 0.42, 0.36, "led"),
    ]:
        tube(p + a * r * Z, p + b * r * Z, (r * r1, r * r2), col, 12)
    for side in sides:
        bolt(p + r * X * 1.02 * side - r * 0.39 * Z, Z, r * 0.1)


def race_bar(y, z, n, pitch=0.049):
    w = pitch * n
    pod((0, y, z), w + 0.039, 0.081, 0.083, 0.018, "rib")
    pod((0, y, z + 0.041), w + 0.016, 0.064, 0.015, 0.015, "carbon")
    for i in range(n):
        x = pitch * (i - (n - 1) * 0.5)
        tube((x, y, z + 0.047), (x, y, z + 0.057), pitch * 0.422, "anodized", 10)
        tube((x, y, z + 0.054), (x, y, z + 0.061), pitch * 0.351, "tint", 10)
        tube((x, y, z + 0.060), (x, y, z + 0.065), pitch * 0.233, "led", 8)
    for j in range(4):
        box((0, y - 0.026 + 0.017 * j, z - 0.045), (w, 0.007, 0.021), "wire")
    for s in sides:
        x = s * (w * 0.5 + 0.021)
        box((x, y - 0.027, z), (0.018, 0.123, 0.065), "wire")
        bolt((x + 0.01 * s, y, z), s * X, 0.012)


def vents(x, y, z, w, h, cols, rows):
    # Folded diamond mesh inside the grille. Clip the edges to the frame.
    for sign in sides:
        for n in range(-rows, cols + 1):
            start = max(0, -n)
            end = min(rows, cols - n)
            if start == end:
                continue
            a = V(
                (x + (n + start - cols * 0.5) * w / cols, y + sign * (start - rows * 0.5) * h / rows, z)
            )
            b = V((x + (n + end - cols * 0.5) * w / cols, y + sign * (end - rows * 0.5) * h / rows, z))
            tube(a, b, 0.0033, "wire", 5)


def side(s, x, points, col, depth=0.006):
    solid([(s * x, y, z) for z, y in points], (-s * depth, 0, 0), col)


def lightbar(y, z, n, pitch=0.049):
    width = pitch * n
    box((0, y, z), (width + 0.038, 0.078, 0.083), "rib")
    for i in range(n):
        beam(pitch * (i - (n - 1) * 0.5), y, z + 0.002, pitch * 0.466)
    for s in sides:
        x = s * (width * 0.5 + 0.029)
        box((x, y - 0.025, z), (0.018, 0.12, 0.065), "wire")
        tube((x, y, z), (x + 0.016 * s, y, z), 0.016, "alloy", 6)


def roller(y, z, facing):
    # Recovery loop, welded backing plate and fairlead.
    box((0, y, z - 0.073 * facing), (0.239, 0.122, 0.111), "rib")
    for s in sides:
        tube(
            (-0.112, y + s * 0.036, z - 0.014 * facing),
            (0.112, y + s * 0.036, z - 0.014 * facing),
            0.012,
            "alloy",
        )
        tube((s * 0.102, y - 0.045, z), (s * 0.102, y + 0.045, z), 0.014, "alloy")
    pipe(
        [
            (-0.037, y, z - 0.02 * facing),
            (-0.029, y, z + 0.015 * facing),
            (0, y - 0.018, z + 0.034 * facing),
            (0.029, y, z + 0.015 * facing),
            (0.037, y, z - 0.02 * facing),
        ],
        0.012,
        "cherry",
    )


def cabin(x0, y0, z0):
    # Add two moulded buckets. Follow the steering column and pedal centres
    # used for the driver's hands and feet, including the offset in the truck.
    def p(x, y, z):
        return V((x + x0, y + y0, z + z0))

    tube(p(0, 0.949, 0.232), p(0, 0.91, 0.511), 0.038, "wire")
    tube(p(0, 0.944, 0.261), p(0, 0.941, 0.308), 0.054, "alloy")
    pod(p(0, 0.958, 0.539), 0.473, 0.219, 0.216, 0.058, "rib")
    for s in sides:
        x = x0 * s
        pod((x, y0 + 0.551, z0 - 0.087), 0.427, 0.114, 0.408, 0.049, "woven", rot(-0.042))
        pod((x, y0 + 0.849, z0 - 0.32), 0.422, 0.688, 0.116, 0.071, "woven", rot(-0.143))
        pod((x, y0 + 1.216, z0 - 0.364), 0.329, 0.249, 0.118, 0.065, "rib", rot(-0.117))
        plaque(LOGO, (x, y0 + 1.246, z0 - 0.297), 0.22, 0.044, X)
        for j in range(6):
            pod(
                (x, y0 + 0.633 + 0.065 * j, z0 - 0.206 - 0.009 * j),
                0.279,
                0.06,
                0.091,
                0.021,
                "woven",
                rot(-0.128),
                2,
            )
        for k in sides:
            xx = x + 0.114 * k
            box((xx, y0 + 0.42, z0 + 0.524), (0.105, 0.198, 0.04), "anodized", rot(0.29))
            for n in range(4):
                box(
                    (xx, y0 + 0.458 + n * 0.022, z0 + 0.503 + n * 0.006),
                    (0.079, 0.008, 0.01),
                    "rubber",
                    rot(0.29),
                )
            pod((x + 0.193 * k, y0 + 0.591, z0 - 0.073), 0.077, 0.139, 0.44, 0.035, "rib", rot(-0.053))
            pod((x + 0.197 * k, y0 + 0.872, z0 - 0.234), 0.093, 0.638, 0.209, 0.045, "rib", rot(-0.153))
            pod((xx, y0 + 1.077, z0 - 0.272), 0.084, 0.06, 0.078, 0.021, "carbon")
            pod((xx, y0 + 1.08, z0 - 0.232), 0.064, 0.031, 0.012, 0.009, "rib")
            pod((xx, y0 + 0.817, z0 - 0.176), 0.054, 0.507, 0.024, 0.011, "cherry", rot(-0.172))
            pod((xx, y0 + 0.793, z0 - 0.158), 0.068, 0.071, 0.026, 0.012, "alloy", rot(-0.172))
            box((xx, y0 + 0.783, z0 - 0.143), (0.047, 0.012, 0.011), "rib")
            tube((xx, y0 + 0.538, z0 - 0.296), (xx, y0 + 0.239, z0 - 0.287), 0.025, "wire")
    pod((0, y0 + 0.595, z0 + 0.101), 0.176, 0.313, 0.598, 0.034, "rib", rot(-0.157))
    tube((0, y0 + 0.702, z0 + 0.113), (0, y0 + 0.903, z0 + 0.045), 0.016, "wire")
    pipe([(0, y0 + 0.879, z0 + 0.051), (0, y0 + 0.935, z0 + 0.039)], (0.034, 0.029), "rib")
    pod((0, y0 + 0.928, z0 + 0.606), 1.5, 0.286, 0.237, 0.056, "rib")
    pod((0, y0 + 1.043, z0 + 0.591), 1.482, 0.081, 0.233, 0.037, "carbon")
    for k in sides:
        x = k * 0.654
        for r, z, m in [(0.071, 0.489, "anodized"), (0.061, 0.478, "carbon"), (0.052, 0.471, "rib")]:
            tube((x, y0 + 0.974, z0 + 0.521), (x, y0 + 0.974, z0 + z), r, m, 20)
        for j in range(6):
            box((x, y0 + 0.941 + 0.013 * j, z0 + 0.468), (0.083, 0.005, 0.011), "wire", rot(0.22))
        for j in range(2):
            bolt((k * 0.572, y0 + 0.852 + 0.174 * j, z0 + 0.483), -Z, 0.007)
    # Switch panel and a co-driver route card. All switch labels are physical.
    pod((0, y0 + 0.931, z0 + 0.465), 0.256, 0.23, 0.077, 0.022, "anodized")
    pod((0, y0 + 0.931, z0 + 0.426), 0.242, 0.219, 0.023, 0.014, "rib")
    plaque(LABEL, (0, y0 + 0.931, z0 + 0.411), 0.22, 0.166)
    for i in range(5):
        x = (2 - i) * 0.043
        tube((x, y0 + 0.931, z0 + 0.414), (x, y0 + 0.931, z0 + 0.396), 0.014, "anodized", 10)
        tube((x, y0 + 0.931, z0 + 0.395), (x, y0 + 0.941, z0 + 0.369), 0.005, "wire")
        tube(
            (x, y0 + 0.937, z0 + 0.379),
            (x, y0 + 0.942, z0 + 0.363),
            0.008,
            "cherry" if i == 2 else "carbon",
        )
    for s in sides:
        for j in sides:
            bolt((s * 0.109, y0 + 0.931 + j * 0.101, z0 + 0.418), -Z, 0.005)
    pod((-x0, y0 + 0.956, z0 + 0.466), 0.348, 0.214, 0.049, 0.022, "carbon")
    pod((-x0, y0 + 0.956, z0 + 0.444), 0.328, 0.189, 0.018, 0.017, "rib")
    plaque(ROAD, (-x0, y0 + 0.956, z0 + 0.433), 0.312, 0.173)
    for k in sides:
        hose(
            [
                (-x0 + k * 0.215, y0 + 0.832, z0 + 0.526),
                (-x0 + k * 0.182, y0 + 0.827, z0 + 0.389),
                (-x0, y0 + 0.827, z0 + 0.389),
            ],
            0.014,
            "wire",
        )
        tube(
            (-x0 + k * 0.128, y0 + 0.827, z0 + 0.389),
            (-x0 + k * 0.007, y0 + 0.827, z0 + 0.389),
            0.02,
            "rubber",
        )
    for k in range(8):
        x = (k - 3.5) * 0.025
        box((x, y0 + 1.064, z0 + 0.462), (0.017, 0.012, 0.021), "amber" if k > 5 else "lagoon")
    # Add an anti-glare lip around the separate animated gauge pod.
    for side_x in sides:
        at = p(side_x * 0.092, 1.075, 0.394)
        for z, r, col in [(0.024, 0.108, "carbon"), (0.01, 0.1, "wire")]:
            m = rot(0.51)
            tube(at + m @ Z * 0.094, at + m @ Z * z, r, col, 32)


def suspension(s, x, y, z, inside, base, axle, span, paint):
    # Fixed gussets, damper reservoir, subframe and control-arm pivots.
    def p(x, y, z):
        return V((s * x, y, z))

    for k in sides:
        foot = p(inside, base, axle + span * k)
        tube(foot, p(x, y, z), 0.029, "wire")
        tube(foot - 0.042 * Z, foot + 0.042 * Z, 0.036, "alloy")
        tube(foot, p(inside, base + 0.195, axle), 0.023, "wire")
    tube(p(x, y, z - 0.093), p(x, y, z + 0.093), 0.046, paint)
    tube(p(x, y, z - 0.097), p(x, y, z + 0.097), 0.022, "alloy", 6)
    tube(p(x, y, z), p(0.249, y + 0.058, z - 0.042), 0.027, "wire")
    tube(p(x + 0.006, y - 0.223, z - 0.092), p(x + 0.008, y, z - 0.092), 0.038, "gold")
    for a in (0.034, 0.184):
        tube(p(x + 0.006, y - a, z - 0.092), p(x + 0.008, y - a + 0.018, z - 0.092), 0.04, "rib")


def cooling(y, z, width, height):
    box((0, y, z), (width + 0.058, height + 0.068, 0.082), "rib")
    for k in range(16):
        box((0, y + (k - 7.5) * height / 16, z - 0.045), (width, 0.009, 0.013), "wire")
    for s in sides:
        tube(
            (s * width * 0.47, y - height * 0.49, z - 0.057),
            (s * width * 0.47, y + height * 0.49, z - 0.057),
            0.009,
            "alloy",
        )
        x = s * width * 0.244
        r = min(width * 0.216, height * 0.409)
        tube((x, y, z - 0.044), (x, y, z - 0.062), r, "rib", 36)
        for k in range(9):
            m = rot(k * tau / 9, "Z")
            box(
                V((x, y, z - 0.065)) + m @ (Y * r * 0.5),
                (r * 0.237, r * 0.85, 0.018),
                "wire",
                m @ rot(0.328, "Z"),
            )
        tube((x, y, z - 0.059), (x, y, z - 0.088), r * 0.21, "alloy", 12)
        for k in range(5):
            h = (k - 2) * r * 0.344
            span = (r * r - h * h) ** 0.5
            tube((x - span, y + h, z - 0.081), (x + span, y + h, z - 0.081), 0.0036, "rib", 6)


# Projectors on the smaller bikes. Filled lenses and trim replace decorative LEDs.
for s in sides:
    tube((s * 0.096, 1.13, 0.462), (s * 0.118, 1.178, 0.446), 0.012, "wire")
    beam(s * 0.118, 1.178, 0.448, 0.035)
finish("MxLamps", ao=0.06)
box((0, 0.983, -1.014), (0.145, 0.044, 0.066), "rib", rot(0.069))
for i in range(5):
    box(((i - 2) * 0.024, 0.982, -1.049), (0.021, 0.019, 0.008), "stop")
finish("MxTail", ao=0.06)
lightbar(0.831, 1.008, 9, 0.045)
for s in sides:
    for j in range(6):
        box((s * (0.31 + j * 0.02), 0.728, -0.994), (0.011, 0.05, 0.007), "stop")
finish("QuadLamps", ao=0.06)


def roof(y, z, w, d):
    # Camber the sandwich panel between gutter rails and clamp to the cage.
    def crown(x, dz):
        return y - 0.025 * (2 * x / w) ** 2 - 0.039 * dz

    rings = []
    for k in range(15):
        x = w * (k / 14 - 0.5)
        e = d * 0.5

        def q(dz, dh):
            return (x, crown(x, dz) + dh, z + dz)

        rings.append(
            [
                q(-e, -0.045),
                q(-e, 0.0),
                q(-e + 0.013, 0.005),
                q(e - 0.013, 0.005),
                q(e, 0.0),
                q(e, -0.045),
            ]
        )
    shell(rings, "carbon")
    vinyl(
        ROOF,
        lambda u, v: (
            (0.5 - u) * w * 0.936,
            crown((0.5 - u) * w * 0.936, d * (v - 0.5) * 0.96) + 0.008,
            z + (v - 0.5) * d * 0.96,
        ),
        18,
        3,
    )
    for s in sides:
        x = (w * 0.5 - 0.011) * s
        tube(
            (x, crown(x, -d * 0.49), z - d * 0.49), (x, crown(x, d * 0.49), z + d * 0.49), 0.012, "wire"
        )
        for j in range(5):
            dz = (-0.425 + 0.2125 * j) * d
            bolt((x, crown(x, dz) + 0.012, z + dz), Y, 0.006)
    # Shield the race lights from the driver's view with a lower visor.
    box((0, y - 0.086, z + d * 0.54), (w, 0.032, 0.107), "rib", rot(0.015))


def scoop(s, x, y, z, mat):
    # Remote inertia separator, twin inlet screens and lathed collars.
    points = [
        V((s * (x - 0.062), y - 0.31, z + 0.109)),
        V((s * x, y - 0.206, z + 0.053)),
        V((s * x, y - 0.126, z + 0.023)),
        V((s * x, y - 0.095, z)),
        V((s * x, y - 0.055, z - 0.103)),
    ]
    hose(points, 0.055, "rubber", 14)
    for i in range(6):
        a = points[1].lerp(points[2], i / 6)
        tube(a, a + 0.006 * Y, 0.058, "wire", 12)
    pod((x * s, y - 0.03, z - 0.072), 0.148, 0.122, 0.187, 0.039, mat, rot(-0.168))
    pod((x * s, y - 0.037, z - 0.161), 0.134, 0.104, 0.023, 0.026, "carbon", rot(-0.168))
    for j in range(4):
        box(
            (s * x, y - 0.068 + 0.018 * j, z - 0.176 + 0.003 * j),
            (0.103, 0.008, 0.014),
            "wire",
            rot(-0.134),
        )


def nose_tow(y, z, w):
    # Angled aluminium belly pan and steel recovery frame.
    shell(
        [
            [
                (-w * b, h, z + offset),
                (-w * b, h - 0.024, z + offset),
                (w * b, h - 0.024, z + offset),
                (w * b, h, z + offset),
            ]
            for offset, h, b in [
                (-0.52, y - 0.179, 1.12),
                (-0.215, y - 0.113, 1.05),
                (0.015, y - 0.029, 0.89),
                (0.033, y + 0.064, 0.91),
            ]
        ],
        "anodized",
    )
    for s in sides:
        pipe(
            [
                (s * w * 0.98, y - 0.102, z - 0.18),
                (s * w * 0.855, y + 0.031, z + 0.038),
                (s * w * 1.11, y + 0.232, z + 0.023),
                (s * w * 1.42, y + 0.282, z - 0.083),
            ],
            0.026,
            "wire",
        )
        for j in range(3):
            x = s * w * (0.5 + 0.124 * j)
            box((x, y + 0.006, z + 0.026), (0.023, 0.086, 0.011), "carbon", rot(0.19))
            bolt((x, y + 0.047, z + 0.033), Z, 0.006)


def utv_fender(s, front):
    # Two-piece flares. The outer rail rolls underneath to a reinforced
    # leading edge; the inner return ends at the steel hinge spar.
    k = 1 if front else -1
    stations = (
        [
            (0.625, 0.962, 0.788, 0.738),
            (0.71, 1.169, 0.904, 0.787),
            (0.786, 1.226, 0.973, 0.824),
            (0.938, 1.245, 1.021, 0.911),
            (1.017, 1.235, 1.023, 0.937),
            (1.205, 1.188, 1.009, 0.979),
            (1.381, 1.144, 0.982, 0.944),
            (1.429, 1.133, 0.954, 0.932),
            (1.509, 1.089, 0.924, 0.881),
            (1.554, 1.052, 0.914, 0.763),
        ]
        if front
        else [
            (0.52, 1.098, 0.92, 0.742),
            (0.661, 1.238, 0.932, 0.791),
            (0.793, 1.282, 1.009, 0.849),
            (0.963, 1.298, 1.035, 0.953),
            (1.032, 1.288, 1.032, 0.968),
            (1.235, 1.264, 0.985, 0.973),
            (1.402, 1.246, 0.938, 0.925),
            (1.458, 1.212, 0.951, 0.891),
            (1.492, 1.194, 1.009, 0.816),
        ]
    )
    skin, lip, edge, blade = [], [], [], []
    for z, t, b, w in stations:
        u = 0.386 if front else 0.403
        width = w - u

        def q(x, y):
            return (x * s, y, k * z)

        skin.append(
            [
                q(u, t - 0.114),
                q(u, t - 0.019),
                q(u + 0.129 * width, t + 0.006),
                q(u + 0.43 * width, t + 0.012),
                q(u + 0.526 * width, t - 0.011),
                q(u + 0.808 * width, t - 0.038),
                q(w - 0.036, t - 0.052),
                q(w - 0.016, t - 0.069),
                q(w - 0.024, b + 0.031),
                q(w - 0.079, b + 0.029),
                q(u, b + 0.009),
            ]
        )
        lip.append(
            [
                q(w - 0.113, t - 0.051),
                q(w - 0.027, t - 0.041),
                q(w + 0.005, t - 0.06),
                q(w + 0.014, t - 0.09),
                q(w + 0.01, b + 0.012),
                q(w - 0.019, b - 0.006),
                q(w - 0.106, b + 0.008),
                q(w - 0.132, b + 0.024),
            ]
        )
        edge.append(
            [
                q(w - 0.072, t - 0.034),
                q(w - 0.042, t - 0.03),
                q(w - 0.027, t - 0.036),
                q(w - 0.049, t - 0.047),
            ]
        )
        blade.append(
            [
                q(u + 0.178 * width, t - 0.003),
                q(u + 0.167 * width, t + 0.009),
                q(u + 0.481 * width, t + 0.016),
                q(u + 0.504 * width, t),
                q(u + 0.478 * width, t - 0.008),
            ]
        )
    shell(skin, "scarlet")
    shell(lip, "rib")
    shell(edge, "cowl")
    shell(blade, "carbon")
    for z, t, b, w in stations[1:-1]:
        bolt(q(w + 0.016, (b + t - 0.039) * 0.5), s * X, 0.007)
    for j in range(4):
        z = 1.143 + 0.057 * j
        h = 1.214 - 0.014 * j if front else 1.293 - j * 0.007
        pod((s * 0.575, h, k * z), 0.181 - 0.015 * j, 0.034, 0.038, 0.013, "wire", rot(0.23 * k))


def utv_mask():
    # Split high beam pods, DRL blade and a lower open radiator guard.
    for s in sides:

        def p(x, y, z):
            return (x * s, y, z)

        def q(x, y, d=0):
            return p(x, y, 1.738 - 0.194 * x + d)

        shell(
            [
                [
                    q(x, b, -0.143),
                    q(x, t, -0.136),
                    q(x, t - 0.011, -0.024),
                    q(x, t - 0.022),
                    q(x, b + 0.021),
                    q(x, b + 0.005, -0.018),
                ]
                for x, t, b in [
                    (0.282, 1.042, 0.863),
                    (0.329, 1.055, 0.848),
                    (0.557, 1.091, 0.894),
                    (0.724, 1.097, 0.933),
                    (0.831, 1.106, 1.014),
                ]
            ],
            "rib",
        )
        for i in range(3):
            projector(q(0.387 + 0.115 * i, 0.948 + i * 0.022, 0.008), 0.054 - i * 0.004)
        pipe(
            [
                q(0.299, 0.932, 0.01),
                q(0.311, 1.009, 0.011),
                q(0.335, 1.022, 0.01),
                q(0.614, 1.066, 0.01),
                q(0.785, 1.075, 0.009),
                q(0.807, 1.066, 0.005),
                q(0.706, 0.969, 0.009),
            ],
            0.011,
            "led",
            8,
        )
        pipe([q(0.333, 0.879, 0.005), q(0.536, 0.911, 0.01), q(0.695, 0.949, 0.01)], 0.008, "reflector")
        for k in range(3):
            box(
                q(0.689 + 0.015 * k, 0.995 + 0.011 * k, 0.004),
                (0.009, 0.034, 0.012),
                "amber",
                rot(0.236 * s, "Y"),
            )
        pipe([q(0.349, 0.677), q(0.441, 0.844), q(0.666, 0.916), q(0.697, 0.928)], 0.028, "carbon")
        pipe([q(0.382, 0.698), q(0.465, 0.812), q(0.638, 0.879)], 0.014, "scarlet")
        for j in range(4):
            x = 0.421 + j * 0.045
            box(q(x, 0.851 + j * 0.014, -0.052), (0.028, 0.089, 0.07), "wire", rot(-0.18 * s, "Z"))
        solid(
            [
                q(0.356, 0.664, -0.016),
                q(0.392, 0.884, -0.013),
                q(0.656, 0.91, -0.012),
                q(0.587, 0.796, -0.019),
            ],
            (0, 0.002, -0.134),
            "rib",
        )
        pipe(
            [
                p(0.354, 0.639, 1.586),
                p(0.426, 0.724, 1.561),
                p(0.64, 0.904, 1.483),
                p(0.76, 0.958, 1.418),
            ],
            0.021,
            "wire",
        )
        hose(
            [
                p(0.472, 0.512, 1.222),
                p(0.453, 0.716, 1.494),
                p(0.449, 0.805, 1.534),
                p(0.639, 0.955, 1.416),
            ],
            0.022,
            "wire",
        )
    pod((0, 0.816, 1.58), 0.713, 0.364, 0.158, 0.098, "carbon")
    pod((0, 0.816, 1.66), 0.659, 0.332, 0.032, 0.077, "anodized")
    pod((0, 0.816, 1.679), 0.627, 0.307, 0.025, 0.069, "rib")
    vents(0, 0.818, 1.693, 0.561, 0.229, 17, 6)
    pod((0, 0.813, 1.707), 0.383, 0.081, 0.02, 0.017, "rib")
    plaque(LOGO, (0, 0.813, 1.718), 0.36, 0.07, X)
    for x in (-0.239, 0.239):
        for y in (0.68, 0.95):
            bolt((x, y, 1.688), Z, 0.007)
    pod((0, 1.026, 1.64), 0.312, 0.059, 0.041, 0.017, "carbon")
    for k in range(3):
        box(
            ((k - 1) * 0.044, 1.028, 1.662),
            (0.026, 0.038, 0.01),
            "alloy" if k else "amber",
            rot(-0.41, "Z"),
        )
    nose_tow(0.524, 1.616, 0.294)
    roller(0.534, 1.73, 1)
    roller(0.49, -1.685, -1)


def utv_door(s):
    # Bow the door around the harness hoop. Bend the graphics with the crease.
    def p(x, y, z):
        return (x * s, y, z)

    def pt(u, v):
        z = 0.043 + (u - 0.5) * 1.056
        h = 0.544 + 0.06 * u + (0.521 - 0.05 * u + 0.091 * max(0, 1 - 1.8 * u)) * v
        x = (
            0.78
            + 0.034 * (1 - (2 * u - 1) ** 2)
            + 0.016 * sin(v * pi)
            + 0.011 * max(0, 1 - abs(v - 0.3333) * 5)
        )
        return V(p(x, h, z))

    rings = []
    for j in range(13):
        t = j / 12
        a, b = pt(t, 0), pt(t, 1)
        rings.append(
            [
                a - s * X * 0.12 - Y * 0.079,
                a - s * X * 0.035 - Y * 0.058,
                a - s * X * 0.009 - Y * 0.041,
                a + s * X * 0.001 - Y * 0.012,
                a - 0.004 * s * X,
            ]
            + [pt(t, k / 9) - s * X * 0.005 for k in range(1, 9)]
            + [
                b - s * X * 0.004,
                b + s * X * 0.002 + Y * 0.028,
                b - s * X * 0.011 + Y * 0.05,
                b - s * X * 0.09 + Y * 0.055,
                b - s * X * 0.131 + Y * 0.03,
            ]
        )
    shell(rings, "scarlet")
    vinyl(DOOR, lambda u, v: pt(u if s < 0 else 1.0 - u, v), 12, 9)
    for v in (0, 1):
        pipe(
            [pt(j / 12, v) + Y * (0.043 if v else -0.041) - s * X * 0.017 for j in range(13)],
            0.023 if v else 0.014,
            "carbon",
        )
    side(
        s,
        0.746,
        [
            (-0.584, 0.43),
            (-0.625, 1.14),
            (-0.516, 1.274),
            (0.076, 1.12),
            (0.62, 1.197),
            (0.682, 0.784),
            (0.52, 0.44),
        ],
        "rib",
        0.085,
    )
    side(s, 0.761, [(-0.575, 0.528), (-0.588, 1.211), (-0.501, 1.242), (-0.479, 0.508)], "carbon", 0.047)
    for v in (0.039, 0.945):
        for u in (0.024, 0.975):
            bolt(pt(u, v), s * X, 0.006)
    m = rot(s * pi / 2, "Y")
    pod(p(0.784, 1.179, -0.357), 0.194, 0.061, 0.034, 0.023, "carbon", m)
    pod(p(0.804, 1.181, -0.357), 0.144, 0.017, 0.024, 0.008, "wire", m)
    # Grilles over the intercooler air inlet.
    side(s, 0.763, [(-0.943, 1.232), (-0.562, 1.293), (-0.561, 0.51), (-0.692, 0.716)], "carbon", 0.214)
    side(s, 0.772, [(-0.921, 1.214), (-0.581, 1.25), (-0.574, 0.693), (-0.647, 0.821)], "scarlet", 0.045)
    side(s, 0.785, [(-0.864, 1.187), (-0.6, 1.218), (-0.612, 0.817), (-0.635, 0.858)], "rib", 0.048)
    for j in range(6):
        box(
            p(0.789, 1.165 - 0.051 * j, -0.724 + j * 0.015),
            (0.033, 0.014, 0.218 - 0.03 * j),
            "wire",
            rot(0.173),
        )
    for k in range(4):
        y = 0.938 + k * 0.047
        tube(p(0.404, y, 1.414), p(0.515, y + 0.038, 1.278), 0.013, "wire")
    # Open webbing on the rear half of the side window.
    for j in range(4):
        z = -0.424 + j * 0.084
        pipe([p(0.716, 1.19, z), p(0.602, 1.75, z + 0.053)], 0.008, "woven", 6)
    for j in range(4):
        x = 0.693 - j * 0.019
        tube(
            p(x, 1.298 + j * 0.101, -0.451),
            p(x, 1.298 + j * 0.101, -0.131 + 0.012 * j),
            0.007,
            "woven",
            6,
        )
    hose([p(0.754, 1.149, -0.161), p(0.691, 1.384, -0.113), p(0.59, 1.744, -0.081)], 0.012, "cherry")
    for j in range(4):
        pod(p(0.802, 0.481, -0.284 + j * 0.191), 0.13, 0.046, 0.032, 0.012, "anodized", m)
    scoop(s, 0.726, 1.542, -0.615, "scarlet")


def utv_tail():
    # Exhaust housing clamps and a triangular turbo cradle tie the exposed
    # pipework into the rear subframe.
    for j in range(12):
        t = j * tau / 12
        bolt((0.099 * cos(t), 0.817 + 0.099 * sin(t), -1.53), -Z, 0.006)
    for s in sides:
        tube((s * 0.119, 0.858, -1.478), (s * 0.233, 0.65, -1.424), 0.021, "wire")
        hose(
            [
                (s * 0.059, 0.861, -1.471),
                (s * 0.187, 0.886, -1.558),
                (s * 0.266, 0.808, -1.583),
                (s * 0.261, 0.762, -1.449),
            ],
            0.013,
            "wire",
        )
    pod((0, 0.65, -1.494), 0.472, 0.178, 0.23, 0.064, "wire")
    pod((0, 0.65, -1.61), 0.397, 0.155, 0.061, 0.044, "rib")
    pod((0, 0.637, -1.647), 0.288, 0.141, 0.021, 0.014, "anodized")
    plaque(PLATE, (0, 0.637, -1.659), 0.269, 0.127)
    pod((0, 1.338, -1.439), 0.677, 0.112, 0.102, 0.023, "rib")
    plaque(LOGO, (0, 1.338, -1.493), 0.524, 0.097)
    for s in sides:

        def p(x, y, z):
            return (x * s, y, z)

        def q(x, y, a=0):
            return p(x, y, -1.625 + 0.22 * (x - 0.431) - a)

        shell(
            [
                [
                    q(x, t, -0.162),
                    q(x, t - 0.006, -0.038),
                    q(x, t - 0.031),
                    q(x, b + 0.031),
                    q(x, b + 0.012, -0.035),
                    q(x, b + 0.004, -0.17),
                ]
                for x, t, b in [
                    (0.429, 1.193, 0.95),
                    (0.471, 1.213, 0.948),
                    (0.696, 1.208, 1.017),
                    (0.827, 1.216, 1.067),
                    (0.899, 1.192, 1.129),
                ]
            ],
            "carbon",
        )
        shell(
            [
                [q(x, t, -0.027), q(x, t - 0.012, 0.012), q(x, b + 0.006, 0.012), q(x, b, -0.021)]
                for x, t, b in [
                    (0.461, 1.159, 0.982),
                    (0.531, 1.164, 1.0),
                    (0.768, 1.166, 1.092),
                    (0.818, 1.168, 1.122),
                ]
            ],
            "lens",
        )
        pipe(
            [
                q(0.475, 1.016, 0.016),
                q(0.481, 1.111, 0.019),
                q(0.496, 1.13, 0.019),
                q(0.786, 1.144, 0.018),
            ],
            0.012,
            "stop",
            8,
        )
        pipe([q(0.521, 1.031, 0.015), q(0.646, 1.074, 0.017), q(0.712, 1.105, 0.015)], 0.009, "stop", 8)
        for j in range(5):
            box(
                q(0.515 + 0.024 * j, 1.08 + 0.005 * j, 0.017),
                (0.011, 0.02, 0.021),
                "stop",
                rot(-s * 0.31, "Y"),
            )
        pipe(
            [
                p(0.461, 1.134, -1.423),
                p(0.577, 1.338, -1.282),
                p(0.622, 1.437, -0.816),
                p(0.616, 1.684, -0.489),
            ],
            0.016,
            "carbon",
        )
        # Tail guard over the rear muffler, below the chevron combination light.
        pipe(
            [
                p(0.362, 0.794, -1.538),
                p(0.427, 0.908, -1.499),
                p(0.696, 0.989, -1.455),
                p(0.831, 1.133, -1.388),
            ],
            0.021,
            "wire",
        )
        pipe(
            [p(0.423, 0.964, -1.563), p(0.626, 1.018, -1.52), p(0.756, 1.064, -1.446)], 0.014, "scarlet"
        )
        # Reinforce the rear sail with an inset race number.
        side(s, 0.632, [(-1.123, 1.298), (-0.489, 1.683), (-0.482, 1.292)], "rib", 0.038)
        side(s, 0.647, [(-1.027, 1.31), (-0.531, 1.611), (-0.517, 1.302)], "scarlet", 0.031)
        plaque(NUM, p(0.652, 1.387, -0.807), 0.181, 0.096, -s * Z)
        for j in range(6):
            bolt(p(0.565, 1.288, -0.818 - 0.066 * j), Y, 0.006)
        hose(
            [
                p(0.153, 0.803, -1.384),
                p(0.196, 0.861, -1.536),
                p(0.298, 0.862, -1.568),
                p(0.337, 0.838, -1.508),
                p(0.343, 0.724, -1.378),
            ],
            0.023,
            "copper",
            10,
        )
        for j in range(5):
            x = 0.124 + 0.023 * j
            bolt(p(x, 0.738, -1.588), -Z, 0.006)
        # Functional locations of retained hardware heat shields and tow eyes.
        muffler(p(0.331, 0.647, -0.991), p(0.331, 0.711, -1.64), 0.078)
        pipe(
            [
                p(0.324, 0.538, -1.228),
                p(0.383, 0.556, -1.573),
                p(0.296, 0.491, -1.647),
                p(0, 0.491, -1.647),
            ],
            0.027,
            "wire",
        )
        pipe([p(0.393, 0.771, -1.459), p(0.457, 1.104, -1.511), p(0.529, 1.201, -1.367)], 0.021, "wire")
        pod(p(0.479, 1.298, -1.197), 0.129, 0.061, 0.281, 0.018, "scarlet", rot(-0.074))
        for j in range(4):
            box(p(0.476, 1.325, -1.121 - 0.044 * j), (0.092, 0.024, 0.019), "carbon", rot(-0.23))
        hose([p(0.336, 1.381, -1.437), p(0.393, 1.331, -1.422), p(0.429, 1.217, -1.41)], 0.014, "wire")


# Turbo UTV. Angular door skins and the open lattice over the high tail struts
# give the side-by-side a different profile from the low, single-seat rail.
cabin(0.342, 0.23, 0)
section(
    [
        (-1.65, 0.542, 0.274, 0.058, 0),
        (-1.256, 0.483, 0.352, 0.105, 0),
        (-0.675, 0.421, 0.593, 0.123, 0),
        (0.604, 0.402, 0.598, 0.095, 0),
        (1.13, 0.444, 0.331, 0.116, 0),
        (1.657, 0.551, 0.256, 0.052, 0),
    ],
    "rib",
)
section(
    [
        (0.45, 1.032, 0.619, 0.188, 0),
        (0.692, 1.084, 0.754, 0.18, 0),
        (0.781, 1.108, 0.724, 0.153, 0),
        (1.07, 1.068, 0.488, 0.129, 0),
        (1.385, 0.989, 0.45, 0.109, 0),
        (1.608, 0.931, 0.418, 0.113, 0),
        (1.626, 0.923, 0.398, 0.099, 0),
    ],
    "scarlet",
    0.293,
)
section(
    [
        (0.719, 1.225, 0.37, 0.061, 0),
        (0.875, 1.226, 0.365, 0.065, 0),
        (1.286, 1.115, 0.269, 0.047, 0),
        (1.577, 1.028, 0.207, 0.037, 0),
        (1.611, 1.014, 0.166, 0.029, 0),
    ],
    "rib",
    0.42,
)
for i in range(5):
    box((0, 1.285 - 0.022 * i, 0.908 + i * 0.082), (0.354 - i * 0.034, 0.035, 0.057), "wire", rot(0.305))
# Roof visor, inset dark center and longitudinal ribs.
section(
    [
        (-0.625, 1.759, 0.631, 0.022, 0),
        (-0.593, 1.781, 0.665, 0.036, 0),
        (-0.354, 1.799, 0.677, 0.032, 0),
        (0.225, 1.782, 0.678, 0.031, 0),
        (0.339, 1.759, 0.675, 0.024, 0),
        (0.396, 1.735, 0.643, 0.016, 0),
    ],
    "scarlet",
    0.218,
)


roof(1.832, -0.118, 1.019, 0.783)
race_bar(1.736, 0.39, 20)
utv_mask()
# Rear plenum, charge cooler, turbo shell and wastegate.
box((0, 0.929, -0.506), (1.269, 0.883, 0.108), "rib")
section(
    [
        (-1.422, 0.744, 0.32, 0.123, 0),
        (-1.29, 0.759, 0.381, 0.218, 0),
        (-0.817, 0.886, 0.451, 0.327, 0),
        (-0.581, 0.891, 0.422, 0.344, 0),
    ],
    "wire",
)
cooling(1.154, -1.397, 0.731, 0.267)
for k in range(7):
    box((0, 1.285, -0.672 - k * 0.09), (0.798, 0.065, 0.053), "rib", rot(0.547))
tube((0, 0.817, -1.316), (0, 0.817, -1.525), 0.122, "alloy", 28)
tube((0, 0.817, -1.507), (0, 0.817, -1.552), 0.079, "copper", 22)
pipe(
    [
        (0, 0.817, -1.552),
        (0.163, 0.812, -1.555),
        (0.217, 0.769, -1.495),
        (0.22, 0.693, -1.359),
        (0.203, 0.693, -1.259),
    ],
    0.047,
    "wire",
)
for s in sides:

    def p(x, y, z):
        return (x * s, y, z)

    def arc(points, r=0.03, col="scarlet"):
        pipe([p(*pt) for pt in points], r, col)

    suspension(s, 0.414, 0.966, 1.214, 0.249, 0.433, 1.27, 0.286, "scarlet")
    suspension(s, 0.468, 1.093, -1.015, 0.249, 0.433, -1.22, 0.286, "scarlet")
    # A and B pillars, crash bows, diagonal load paths and rock sliders.
    arc(
        [
            (0.688, 0.413, 0.627),
            (0.708, 1.122, 0.636),
            (0.609, 1.674, 0.229),
            (0.594, 1.751, 0.153),
            (0.588, 1.773, -0.403),
            (0.609, 1.699, -0.47),
            (0.705, 1.146, -0.501),
            (0.684, 0.478, -0.537),
        ],
        0.033,
    )
    arc(
        [
            (0.606, 1.692, -0.468),
            (0.623, 1.435, -0.816),
            (0.534, 1.265, -1.355),
            (0.394, 1.196, -1.516),
            (0.273, 0.538, -1.582),
        ],
        0.036,
    )
    arc(
        [(0.699, 1.141, -0.531), (0.548, 1.234, -1.363), (0.471, 1.104, -1.031), (0.343, 0.468, -1.323)],
        0.024,
        "wire",
    )
    arc([(0.609, 1.681, -0.473), (-0.512, 1.011, -0.542)], 0.022, "wire")
    arc(
        [
            (0.219, 0.408, -1.436),
            (0.641, 0.37, -0.57),
            (0.759, 0.398, -0.426),
            (0.769, 0.408, 0.448),
            (0.612, 0.406, 0.684),
            (0.237, 0.431, 1.477),
        ],
        0.036,
        "wire",
    )
    arc(
        [(0.408, 0.458, -1.497), (0.733, 1.137, -0.544), (0.735, 1.096, 0.53), (0.408, 0.815, 1.431)],
        0.032,
        "wire",
    )
    arc(
        [(0.651, 0.54, -0.581), (0.813, 0.459, -0.371), (0.813, 0.46, 0.418), (0.641, 0.522, 0.651)],
        0.024,
    )
    arc(
        [
            (0.358, 0.448, 1.197),
            (0.286, 0.567, 1.637),
            (0.382, 0.703, 1.625),
            (0.466, 0.878, 1.476),
            (0.431, 1.035, 0.93),
        ],
        0.026,
        "wire",
    )
    visor(s, 0.688, 1.328, 0.484)

    utv_fender(s, True)
    utv_fender(s, False)
    utv_door(s)
    # A heel guard under the two footwells.
    side(s, 0.716, [(0.465, 0.478), (0.685, 0.407), (0.79, 0.787), (0.64, 1.07)], "wire", 0.158)
    side(s, 0.724, [(0.531, 0.492), (0.664, 0.467), (0.744, 0.802), (0.661, 0.938)], "rib")
    for k in range(5):
        box(p(0.729, 0.523 + 0.061 * k, 0.638 + 0.012 * k), (0.019, 0.027, 0.096), "wire", rot(-0.17))

utv_tail()
tube((-0.585, 1.724, -0.438), (0.585, 1.724, -0.438), 0.029, "wire")
tube((-0.303, 0.674, 1.653), (0.303, 0.674, 1.653), 0.027, "wire")
tube((-0.444, 0.946, -1.547), (0.444, 0.946, -1.547), 0.022, "scarlet")

chassis("UTV", ao=0.241)
tile_x = 1024


def fender(s, front):
    # Composite outer clam over the full-bump tire envelope. Rolled leading
    # shoulder, vertical crease in the skin, stepped rim and black inner tub.
    k = 1 if front else -1
    axle = 1.53 if front else 1.6
    start = 0.74 if front else 0.816
    end = 2.306 if front else 2.314

    def contour(u):
        z = axle + (end - axle if u > 0 else axle - start) * u
        h = 0.505 + (0.687 if front else 0.67) * max(0.0, 1.0 - (u / 0.91) ** 2) ** 0.55
        height = (1.406 if front else 1.396) - (0.058 if front else 0.046) * u**2
        height += (0.012 if front else -0.044) * u - (0.169 if front else 0.042) * max(0, u) ** 4
        width = 1.202 - (0.224 if u < 0 else 0.113) * u**4
        return z * k, h, height, width

    stations = [-1, -0.957, -0.928] + [-0.91 * cos(pi * i / 36) for i in range(37)] + [0.939, 0.965, 1]
    skin, lip, liner, crease = [], [], [], []
    for t in stations:
        z, h, top, w = contour(t)
        inner = 0.614 if front else 0.652

        def q(x, y):
            return (x * s, y, z)

        skin.append(
            [
                q(inner, top - 0.076),
                q(inner, top - 0.036),
                q(inner + 0.059, top - 0.014),
                q(0.48 * (w + inner), top + 0.007),
                q(w - 0.197, top + 0.016),
                q(w - 0.119, top + 0.011),
                q(w - 0.083, top - 0.003),
                q(w - 0.067, top - 0.013),
                q(w - 0.061, top - 0.031),
                q(w - 0.034, top - 0.046),
                q(w - 0.024, top - 0.074),
                q(w - 0.029, top - 0.093),
                q(w - 0.017, h + 0.063),
                q(w - 0.004, h + 0.054),
                q(w + 0.009, h + 0.032),
                q(w, h + 0.008),
                q(w - 0.072, h + 0.022),
                q(w - 0.104, h + 0.053),
                q(inner, h + 0.073),
            ]
        )
        lip.append(
            [
                q(w - 0.112, h - 0.008),
                q(w - 0.009, h - 0.018),
                q(w + 0.018, h),
                q(w + 0.017, h + 0.026),
                q(w + 0.009, h + 0.032),
                q(w - 0.102, h + 0.024),
            ]
        )
        liner.append(
            [
                q(inner + 0.01, h - 0.016),
                q(w - 0.037, h - 0.022),
                q(w - 0.028, h + 0.014),
                q(inner + 0.012, h + 0.055),
            ]
        )
        crease.append(
            [
                q(w - 0.036, top - 0.071),
                q(w - 0.023, top - 0.078),
                q(w - 0.023, top - 0.089),
                q(w - 0.041, top - 0.091),
            ]
        )
    shell(skin, "cobalt")
    shell(lip, "carbon")
    shell(liner, "rib")
    shell(crease, "ink")
    for j in range(13):
        z, h, top, w = contour(-0.907 * cos(pi * (j + 0.5) / 13))
        bolt((s * (w + 0.016), h + 0.024, z), s * X, 0.008)
    # Inner panels carry a separate rubber liner. Set their inboard wall
    # behind the tire at the front wheel's steering and suspension stops.
    edge = 0.573 if front else 0.761
    side(
        s,
        edge,
        [
            (k * (axle + a), h)
            for a, h in [
                (-0.624, 0.579),
                (-0.461, 1.077),
                (-0.282, 1.202),
                (0.224, 1.211),
                (0.45, 1.074),
                (0.576, 0.71),
                (0.41, 0.672),
                (0.227, 0.705),
                (-0.276, 0.722),
            ]
        ],
        "rib",
        0.043,
    )
    for n in range(7):
        a = 0.374 + 0.4 * n
        z = k * (axle + 0.59 * cos(a))
        y = 0.592 + 0.562 * sin(a)
        box((s * (edge + 0.012), y, z), (0.042, 0.042, 0.012), "wire", rot(-a * k))
    # Seal the return at the cab. This also shields the fresh-air opening
    # behind the wheel from spray when the door is painted a light color.
    bulk = 0.863 if front else 0.933
    shell(
        [
            [
                (s * x, h, k * z)
                for x, h in [
                    (0.588, 0.459),
                    (0.889, 0.473),
                    (0.934, 0.516),
                    (0.931, 0.674),
                    (0.587, 0.684),
                ]
            ]
            for z in (bulk - 0.022, bulk + 0.011)
        ],
        "rib",
    )
    for j in range(4):
        x = 0.69 + j * 0.064
        box((x * s, 0.561, k * (bulk + 0.012)), (0.022, 0.152, 0.014), "carbon")
    # Recessed NACA-style air outlets and removable corner latches.
    for j in range(5):
        z, h, t, w = contour(-0.754 + 0.071 * j)
        pod(
            (s * (w - 0.242), t + 0.019, z),
            0.195 + 0.009 * j,
            0.025,
            0.042,
            0.009,
            "carbon",
            rot(-0.24 * k),
        )
    for j in (0.596, -0.696):
        z, h, top, w = contour(j)
        x = s * (w - 0.131)
        pod((x, top + 0.014, z), 0.056, 0.019, 0.102, 0.009, "rib")
        bolt((x, top + 0.024, z), Y, 0.011)
        pipe(
            [
                (x, top + 0.028, z),
                (x + s * 0.015, top + 0.04, z + 0.027),
                (x, top + 0.042, z + 0.049),
                (x - s * 0.015, top + 0.038, z + 0.027),
                (x, top + 0.028, z),
            ],
            0.003,
            "anodized",
            7,
        )
    # Two bands follow the fender knee, with narrowed tails at the cab.
    for a, r, col in [(0.137, 0.008, "cowl"), (0.187, 0.024, "amber")]:
        strip = []
        for t in stations:
            z, h, top, w = contour(t)
            x = w - a
            w1 = r * (1.0 - max(-t, 0.0) ** 3 * 0.89)
            y = top + 0.018
            strip.append(
                [
                    (s * (x + dx), y + dy, z)
                    for dx, dy in [(-w1, -0.021), (-w1, 0), (w1, 0), (w1, -0.018)]
                ]
            )
        shell(strip, col)

    # Upper shoulder logo curves along the arch.
    def badge(u, v):
        z, h, top, w = contour((u - 0.5) * 0.927 * (-s * k))
        return (s * (w - 0.021), top - 0.158 + 0.074 * v, z)

    vinyl((512, 1728 if front else 1888, 512, 160), badge, 18, 2)


def truck_hood():
    # Tapered bonnet and pressed centre scoop. Latch pins and their tethers
    # sit on the raised flanges either side of the removable carbon centre.
    zt = [
        (0.713, 1.365, 0.652),
        (0.816, 1.404, 0.665),
        (1.107, 1.445, 0.627),
        (1.325, 1.452, 0.612),
        (1.654, 1.42, 0.579),
        (1.872, 1.383, 0.525),
        (2.082, 1.318, 0.463),
        (2.213, 1.247, 0.427),
        (2.295, 1.207, 0.421),
        (2.321, 1.204, 0.41),
    ]
    rings = []
    for z, y, w in zt:
        profile = [
            (0.744, -0.111),
            (0.733, -0.073),
            (w + 0.052, -0.059),
            (w + 0.028, -0.052),
            (w + 0.015, -0.028),
            (w, -0.021),
            (w * 0.93, -0.019),
            (w * 0.77, -0.006),
            (w * 0.72, 0),
            (w * 0.41, 0.001),
        ]
        rings.append([(x, y + h, z) for x, h in profile] + [(-x, y + h, z) for x, h in profile[::-1]])
    shell(rings, "cobalt")
    carbon = []
    for z, y, w in zt[1:-1]:
        h = w * 0.74
        carbon.append(
            [
                (x * h, y + dy, z)
                for x, dy in [
                    (-1, -0.039),
                    (-1, 0.001),
                    (-0.912, 0.017),
                    (-0.716, 0.025),
                    (0.716, 0.025),
                    (0.912, 0.017),
                    (1, 0.001),
                    (1, -0.039),
                ]
            ]
        )
    shell(carbon, "carbon")
    section(
        [
            (0.949, 1.427, 0.296, 0.027, 0),
            (1.177, 1.463, 0.312, 0.037, 0),
            (1.419, 1.487, 0.331, 0.058, 0),
            (1.537, 1.483, 0.32, 0.07, 0),
            (1.599, 1.473, 0.318, 0.072, 0),
        ],
        "cobalt",
        0.244,
        32,
    )
    pod((0, 1.5, 1.599), 0.577, 0.092, 0.036, 0.026, "rib")
    vents(0, 1.501, 1.618, 0.516, 0.072, 21, 3)
    for j in range(6):
        z = 1.77 + j * 0.058
        h = 1.428 - j * 0.017
        pod((0, h, z), 0.532 - j * 0.046, 0.031, 0.047, 0.014, "wire", rot(0.23))
    for s in sides:
        hose(
            [
                (s * 0.574, 1.403, 1.015),
                (s * 0.549, 1.429, 1.324),
                (s * 0.516, 1.411, 1.635),
                (s * 0.446, 1.356, 1.91),
                (s * 0.381, 1.25, 2.156),
            ],
            0.009,
            "rib",
        )
        for z, y, x in [(1.381, 1.439, 0.498), (1.831, 1.38, 0.466)]:
            tube((x * s, y - 0.011, z), (x * s, y + 0.011, z), 0.042, "wire", 16)
            bolt((x * s, y + 0.01, z), Y, 0.013)
            hose(
                [
                    (x * s, y + 0.022, z),
                    ((x + 0.057) * s, y + 0.034, z - 0.017),
                    ((x + 0.104) * s, y - 0.014, z + 0.027),
                    ((x + 0.142) * s, y - 0.031, z + 0.059),
                ],
                0.003,
                "anodized",
                7,
            )


def truck_face():
    # Machined surround, stone screen, replaceable skid shoe, outboard
    # brake ducts. Central guard reads as a grille at gameplay distance.
    pod((0, 0.982, 2.256), 1.359, 0.478, 0.164, 0.098, "carbon")
    pod((0, 0.977, 2.333), 1.221, 0.433, 0.051, 0.067, "anodized")
    pod((0, 0.979, 2.349), 1.175, 0.403, 0.047, 0.049, "rib")
    vents(0, 0.981, 2.377, 1.111, 0.364, 28, 10)
    pod((0, 0.986, 2.381), 1.112, 0.148, 0.023, 0.022, "carbon")
    plaque(LOGO, (0, 0.989, 2.395), 0.885, 0.132, X)
    for i in range(3):
        pod(((i - 1) * 0.158, 1.156, 2.38), 0.076, 0.026, 0.035, 0.011, "amber")
    for s in sides:

        def p(x, y, z):
            return (x * s, y, z)

        m = rot(0.126 * s, "Y")

        def q(x, y, d=0):
            return p(x, y, 2.38 - 0.126 * (x - 0.594) + d)

        pod(q(0.824, 0.987, -0.087), 0.501, 0.371, 0.157, 0.053, "carbon", m)
        pod(q(0.824, 0.99, -0.017), 0.474, 0.333, 0.041, 0.042, "tint", m)
        for j in range(2):
            projector(q(0.711 + 0.165 * j, 0.994, 0.039), 0.078)
        # Continuous light pipe wraps around its marker lens.
        path = [
            (0.615, 1.123),
            (0.98, 1.123),
            (1.009, 1.103),
            (1.009, 0.908),
            (0.985, 0.88),
            (0.626, 0.88),
        ]
        pipe([q(x, y, 0.014) for x, y in path], 0.016, "reflector", 10)
        pipe([q(x, y, 0.02) for x, y in path], 0.012, "led", 10)
        for j in range(6):
            box(q(1.036, 0.922 + 0.031 * j, 0.004), (0.021, 0.024, 0.014), "amber", m)
        for j in range(4):
            box(q(0.969, 0.941 + 0.036 * j, 0.011), (0.029, 0.014, 0.009), "wire", m)
        pod(q(0.83, 0.71, -0.049), 0.435, 0.15, 0.093, 0.049, "carbon", m)
        pod(q(0.83, 0.71, -0.003), 0.391, 0.122, 0.021, 0.041, "rib", m)
        for j in range(4):
            box(q(0.83, 0.673 + j * 0.023, 0.011), (0.329, 0.012, 0.015), "wire", m @ rot(0.269))
        for j in range(3):
            bolt(q(0.641 + j * 0.182, 0.611, -0.025), Z, 0.009)
        pipe(
            [
                p(0.379, 0.548, 2.322),
                p(0.493, 0.628, 2.361),
                p(0.857, 0.606, 2.334),
                p(1.041, 0.62, 2.271),
                p(1.055, 0.654, 2.179),
            ],
            0.031,
            "wire",
        )
        hose(
            [
                q(0.569, 1.182, 0.008),
                q(0.954, 1.174, 0.015),
                q(1.057, 1.156, -0.024),
                q(1.083, 1.13, -0.132),
            ],
            0.017,
            "cobalt",
        )
        for v in (0.842, 1.109):
            bolt(q(0.555, v, 0.002), Z, 0.008)
    race_bar(0.721, 2.301, 18, 0.048)
    nose_tow(0.566, 2.29, 0.424)
    roller(0.584, 2.389, 1)


def truck_bed():
    # A rolled bar over the fuel cell, twin oil coolers and race plate.
    # Leave the spare, tire tread and beadlock to the active rig.
    pod((0, 0.921, -2.019), 1.387, 0.351, 0.463, 0.071, "carbon")
    pod((0, 0.91, -2.241), 1.202, 0.298, 0.077, 0.052, "anodized")
    pod((0, 0.912, -2.279), 1.147, 0.26, 0.034, 0.038, "rib")
    vents(0, 0.91, -2.299, 1.037, 0.222, 28, 5)
    pod((0, 0.939, -2.324), 0.391, 0.203, 0.058, 0.019, "carbon")
    plaque(PLATE, (0, 0.939, -2.356), 0.363, 0.183)
    for s in sides:
        for x in (0.231, 0.383, 0.541):
            bolt((x * s, 0.795, -2.299), -Z, 0.008)
        pipe(
            [
                (s * 0.561, 0.79, -2.204),
                (s * 0.481, 1.143, -2.265),
                (s * 0.379, 1.182, -2.269),
                (0, 1.182, -2.269),
            ],
            0.034,
            "wire",
        )
        for j in range(5):
            x = 0.247 + j * 0.028
            box((x * s, 1.016, -2.322), (0.019, 0.101, 0.023), "anodized", rot(-0.117 * s, "Z"))
    pod((0, 1.151, -2.284), 0.728, 0.119, 0.059, 0.032, "rib")
    plaque(LOGO, (0, 1.151, -2.316), 0.626, 0.101)
    # Antenna base, braided cab loom and service plugs.
    for s in sides:
        a = V((s * 0.62, 1.405, -0.98))
        hose(
            [a, a + Y * 0.133 - Z * 0.014, (s * 0.646, 1.736, -0.795), (s * 0.656, 1.805, -0.734)],
            0.014,
            "rubber",
        )
        tube(a, a + Y * 0.065, 0.031, "wire")
        tube(a + Y * 0.063, a + Y * 0.081, 0.027, "anodized")
        for j in range(5):
            y = 1.595 + j * 0.054
            z = -0.944 + 0.033 * j
            box((s * 0.631, y, z), (0.063, 0.022, 0.086), "carbon", rot(0.542))
    # Louvre strip on the leading face of the cooling duct.
    for j in range(6):
        z = -0.778 - 0.029 * j
        box((0, 1.556 - j * 0.003, z), (0.839, 0.019, 0.022), "carbon", rot(0.266))


def truck_tail(s):
    # Smoke-tinted lens, molded perimeter light guide and separate reverse
    # optics. The stop material remains driven by the brake channel in VehicleRig.cs.
    def p(x, y, z):
        return (s * x, y, z)

    def q(x, y, d=0):
        return p(x, y, -2.385 + 0.096 * (x - 0.867) - d)

    m = rot(-0.096 * s, "Y")
    pod(q(0.868, 1.032, -0.071), 0.382, 0.422, 0.132, 0.049, "carbon", m)
    pod(q(0.867, 1.037, -0.008), 0.345, 0.385, 0.033, 0.043, "lens", m)
    for x in (0.748, 0.981):
        for j in range(7):
            box(q(x, 0.952 + 0.032 * j, 0.017), (0.041, 0.013, 0.017), "stop", m)
    pipe(
        [
            q(0.82, 0.927, 0.016),
            q(0.752, 0.927, 0.016),
            q(0.726, 0.952, 0.016),
            q(0.726, 1.149, 0.016),
            q(0.754, 1.177, 0.016),
            q(0.984, 1.177, 0.016),
            q(1.003, 1.163, 0.016),
            q(1.003, 0.948, 0.016),
            q(0.981, 0.927, 0.016),
            q(0.922, 0.927, 0.016),
        ],
        0.012,
        "stop",
        9,
    )
    pod(q(0.867, 1.05, 0.011), 0.147, 0.206, 0.017, 0.018, "carbon", m)
    for j in range(4):
        box(q(0.867, 1.0 + 0.037 * j, 0.022), (0.129, 0.022, 0.014), "lens", m)
    for j in range(6):
        box(q(0.759 + 0.043 * j, 0.876, 0.013), (0.036, 0.028, 0.019), "reflector", m)
    tube(q(0.873, 1.204, 0.015), q(0.978, 1.204, 0.015), 0.007, "amber")
    pod(q(0.869, 0.699, -0.057), 0.345, 0.099, 0.059, 0.027, "rib", m)
    for j in range(5):
        box(q(0.747 + 0.058 * j, 0.701, -0.025), (0.024, 0.061, 0.014), "wire", m @ rot(-0.301 * s, "Z"))
    pod(q(0.869, 0.569, -0.049), 0.364, 0.083, 0.062, 0.029, "carbon", m)
    for j in range(4):
        bolt(q(0.754 + 0.077 * j, 0.577, -0.017), -Z, 0.008)
    # Amber marker and four individual plate screws.
    for j in range(4):
        bolt(q(0.755 + 0.071 * j, 0.825, 0.009), -Z, 0.005)
    # Curled mud guards behind the tires and anodized retaining clips.
    shell(
        [
            [
                p(x, y, z)
                for x, y in [
                    (0.789, h),
                    (0.8, h + 0.008),
                    (1.133, h + 0.008),
                    (1.149, h),
                    (1.145, h - 0.012),
                    (0.81, h - 0.012),
                ]
            ]
            for z, h in [(-2.259, 0.617), (-2.281, 0.467), (-2.343, 0.311), (-2.402, 0.263)]
        ],
        "woven",
    )
    for k in range(3):
        box(
            p(0.897 + 0.062 * k, 0.391, -2.319),
            (0.038, 0.077, 0.014),
            ("cobalt", "amber", "cowl")[k],
            rot(0.382) @ rot(0.318, "Z"),
        )
    for j in range(5):
        bolt(p(0.83 + 0.065 * j, 0.475, -2.286), -Z, 0.007)


def cab_frame(s):
    # The roof carries a continuous gutter onto a pressed A pillar. Cut the
    # windscreen opening inside the existing rollover protection tubes.
    def p(x, y, z):
        return (s * x, y, z)

    post = []
    for x, y, z in [
        (0.862, 1.316, 0.795),
        (0.859, 1.372, 0.763),
        (0.825, 1.543, 0.612),
        (0.796, 1.726, 0.452),
        (0.782, 1.9, 0.281),
        (0.767, 1.953, 0.227),
    ]:
        post.append(
            [
                p(x + dx, y, z + dz)
                for dx, dz in [
                    (-0.101, 0.016),
                    (-0.061, 0.053),
                    (-0.023, 0.056),
                    (0.019, 0.036),
                    (0.026, -0.039),
                    (0.011, -0.101),
                    (-0.02, -0.104),
                    (-0.076, -0.06),
                ]
            ]
        )
    shell(post, "cobalt")
    hose(
        [
            p(0.786, 1.311, 0.835),
            p(0.764, 1.51, 0.651),
            p(0.706, 1.884, 0.318),
            p(0.661, 1.916, 0.287),
            p(0.603, 1.927, 0.269),
            p(0.014, 1.922, 0.269),
        ],
        0.021,
        "rib",
    )
    hose(
        [
            p(0.897, 1.329, 0.693),
            p(0.874, 1.433, 0.625),
            p(0.795, 1.834, 0.278),
            p(0.778, 1.887, 0.19),
            p(0.78, 1.896, -0.524),
            p(0.802, 1.843, -0.578),
            p(0.847, 1.381, -0.56),
        ],
        0.019,
        "rib",
    )
    # Reinforced sail behind the window net and its bolted class number plate.
    side(
        s,
        0.809,
        [(-1.041, 1.324), (-0.786, 1.911), (-0.692, 1.968), (-0.553, 1.956), (-0.52, 1.348)],
        "cobalt",
        0.168,
    )
    side(s, 0.819, [(-1.246, 1.347), (-0.765, 1.887), (-0.633, 1.896), (-0.601, 1.351)], "carbon", 0.026)
    side(s, 0.829, [(-1.156, 1.354), (-0.738, 1.811), (-0.657, 1.813), (-0.646, 1.358)], "ink", 0.018)
    pod(p(0.843, 1.532, -0.858), 0.434, 0.243, 0.037, 0.026, "carbon", rot(pi * 0.5 * s, "Y"))
    plaque(NUM, p(0.866, 1.532, -0.858), 0.411, 0.229, -s * Z)
    for dx in sides:
        for dy in sides:
            bolt(p(0.866, 1.532 + 0.101 * dy, -0.858 + 0.189 * dx), X * s, 0.005)
    visor(s, 0.857, 1.404, 0.687)
    # Flat woven seat restraint strips with a soft sag between the captures.
    for j in range(8):
        z = -0.476 + j * 0.098
        shell(
            [
                [
                    p(x + h, y, z + v)
                    for h, v in [(-0.004, -0.012), (0.004, -0.012), (0.004, 0.012), (-0.004, 0.012)]
                ]
                for x, y in [(0.881, 1.334), (0.861, 1.423), (0.808, 1.731), (0.799, 1.862)]
            ],
            "woven",
        )
    for j in range(5):
        y = 1.379 + j * 0.103
        x = 0.87 - j * 0.018
        shell(
            [
                [
                    p(x + h, y + v, z)
                    for h, v in [(-0.005, -0.011), (0.005, -0.011), (0.005, 0.011), (-0.005, 0.011)]
                ]
                for z in [-0.572, 0.265]
            ],
            "woven",
        )
    tube(p(0.791, 1.856, -0.54), p(0.791, 1.856, 0.251), 0.016, "anodized")
    tube(p(0.798, 1.854, -0.435), p(0.798, 1.854, -0.152), 0.019, "cherry")
    hose(
        [
            p(0.811, 1.856, -0.153),
            p(0.864, 1.722, -0.194),
            p(0.829, 1.679, -0.172),
            p(0.805, 1.848, -0.102),
        ],
        0.009,
        "cherry",
    )


def truck_door(s):
    # Continuous cab shoulder with a negative reveal at the shut line.
    def p(x, y, z):
        return V((s * x, y, z))

    section(
        [
            (-0.922, 0.944, 0.131, 0.413, 0.833 * s),
            (-0.805, 0.913, 0.141, 0.434, 0.824 * s),
            (-0.622, 0.907, 0.102, 0.437, 0.807 * s),
            (0.482, 0.913, 0.118, 0.423, 0.789 * s),
            (0.701, 0.93, 0.133, 0.42, 0.812 * s),
            (0.851, 0.956, 0.164, 0.416, 0.823 * s),
        ],
        "cobalt",
        0.173,
        32,
    )

    def pt(u, v):
        z = (u - 0.498) * 1.274
        h = 0.562 + 0.653 * v + 0.041 * u
        x = 0.947 + 0.027 * sin(pi * v) + 0.011 * sin(u * pi) - 0.015 * max(0, 1.0 - abs(v - 0.2) * 6.0)
        return p(x, h, z)

    rings = []
    for i in range(15):
        u = i / 14
        a, b = pt(u, 0), pt(u, 1)
        rings.append(
            [a - X * s * 0.11 - Y * 0.061, a - X * s * 0.018 - Y * 0.051, a - X * s * 0.006 - Y * 0.019]
            + [pt(u, j / 12) - X * s * 0.005 for j in range(13)]
            + [b + Y * 0.061, b + Y * 0.081 - X * s * 0.012, b + Y * 0.089 - X * s * 0.087]
        )
    shell(rings, "cobalt")
    vinyl(DOOR, lambda u, v: pt(u if s < 0 else 1 - u, v), 14, 12)
    for u in (0, 1):
        pipe([pt(u, j / 12) for j in range(13)], 0.009, "carbon", 8)
    for y in (0.544, 1.301):
        pipe([p(0.949, y + 0.042 * j / 10, -0.627 + 1.274 * j / 10) for j in range(11)], 0.011, "rib")
    m = rot(pi * 0.5 * s, "Y")
    pod(p(0.949, 1.258, -0.438), 0.189, 0.063, 0.031, 0.026, "rib", m)
    pod(p(0.965, 1.258, -0.438), 0.163, 0.024, 0.027, 0.011, "anodized", m)
    bolt(p(0.982, 1.259, -0.5), s * X, 0.006)
    side(s, 0.973, [(-0.829, 0.52), (-0.785, 1.171), (-0.681, 1.224), (-0.68, 0.518)], "rib", 0.037)
    for k in range(8):
        box(p(0.978, 0.616 + 0.069 * k, -0.74), (0.033, 0.021, 0.108), "wire", rot(-0.173))
    for k in range(5):
        pod(p(0.949, 0.466, -0.472 + 0.221 * k), 0.155, 0.06, 0.034, 0.016, "wire", m)
    pipe(
        [
            p(0.735, 0.451, -0.818),
            p(0.935, 0.442, -0.727),
            p(0.968, 0.441, -0.571),
            p(0.97, 0.444, 0.573),
            p(0.908, 0.459, 0.704),
            p(0.706, 0.474, 0.771),
        ],
        0.029,
        "carbon",
    )
    pipe(
        [
            p(0.886, 1.332, -0.784),
            p(0.886, 1.347, -0.61),
            p(0.878, 1.352, 0.556),
            p(0.867, 1.366, 0.707),
        ],
        0.021,
        "wire",
    )


cabin(0.38, 0.375, 0.09)
section(
    [
        (-2.228, 0.614, 0.426, 0.088, 0),
        (-1.653, 0.52, 0.458, 0.103, 0),
        (-0.703, 0.477, 0.741, 0.127, 0),
        (0.71, 0.47, 0.762, 0.12, 0),
        (1.145, 0.506, 0.444, 0.126, 0),
        (2.006, 0.56, 0.405, 0.127, 0),
        (2.23, 0.658, 0.435, 0.087, 0),
    ],
    "rib",
)
# Front and rear bulkheads. The window net, roof and roll cage remain visible
# from outside without a translucent windscreen or a screen-space decal pass.

section(
    [
        (0.687, 1.019, 0.719, 0.302, 0),
        (0.798, 1.021, 0.693, 0.334, 0),
        (1.143, 1.09, 0.539, 0.288, 0),
        (1.387, 1.096, 0.528, 0.292, 0),
        (1.879, 1.061, 0.53, 0.236, 0),
        (2.15, 1.022, 0.608, 0.222, 0),
        (2.283, 1.007, 0.687, 0.194, 0),
    ],
    "rib",
    0.28,
)
truck_hood()
truck_face()
truck_bed()
roller(0.561, -2.346, -1)
for end in sides:
    for level in [0, 0.141]:
        pipe(
            [
                (-1.011, 0.597 + level, 2.151 * end),
                (-0.817, 0.607 + level, 2.217 * end),
                (-0.418, 0.592 + level, 2.287 * end),
                (0.418, 0.592 + level, 2.287 * end),
                (0.817, 0.607 + level, 2.217 * end),
                (1.011, 0.597 + level, 2.151 * end),
            ],
            0.034,
            "wire",
        )
    for i in range(6):
        x = (i - 2.5) * 0.279
        tube((x, 0.771, 2.196 * end), (x, 0.59, 2.238 * end), 0.036, "rib")
# Pressed roof crown, race number and roof light pods.
section(
    [
        (-0.737, 1.923, 0.704, 0.043, 0),
        (-0.681, 1.948, 0.752, 0.049, 0),
        (-0.589, 1.959, 0.771, 0.049, 0),
        (0.197, 1.954, 0.762, 0.051, 0),
        (0.281, 1.931, 0.761, 0.053, 0),
        (0.358, 1.893, 0.741, 0.037, 0),
    ],
    "cobalt",
    0.24,
    32,
)

roof(2.026, -0.211, 1.219, 0.802)
race_bar(1.924, 0.369, 21, 0.057)
box((0, 1.899, -0.731), (1.395, 0.086, 0.063), "rib")
for x in [-0.553, -0.429, 0, 0.429, 0.553]:
    box((x, 1.901, -0.766), (0.093 if x else 0.258, 0.039, 0.024), "amber" if x else "stop")
# Rear bulkhead, spare bed tray, fuel tank, exhaust collector and exposed
# rear cooling pack. Tire and beadlock are real copies of the selected tire.
box((0, 0.937, -0.715), (1.768, 0.839, 0.146), "wire")
box((0, 1.172, -0.813), (1.3, 0.271, 0.14), "rib", rot(-0.195))
cooling(1.354, -0.958, 0.968, 0.328)
box((0, 0.833, -1.568), (1.152, 0.284, 1.263), "rib")

tube((0, 0.991, -1.674), (0, 1.478, -1.674), 0.043, "wire")
tube((0, 1.453, -1.674), (0, 1.498, -1.674), 0.086, "alloy", 6)
for s in sides:

    def p(x, y, z):
        return (s * x, y, z)

    def arc(pts, r=0.031, c="wire"):
        pipe([p(*pt) for pt in pts], r, c)

    suspension(s, 0.529, 1.196, 1.456, 0.343, 0.53, 1.53, 0.322, "cobalt")
    suspension(s, 0.568, 1.326, -1.383, 0.343, 0.53, -1.60, 0.322, "cobalt")
    fender(s, True)
    fender(s, False)

    # Secondary stays, lower sill impact tubes, seat protection and dampers.
    arc(
        [
            (0.328, 0.608, -2.223),
            (0.376, 0.526, -1.691),
            (0.741, 0.398, -0.736),
            (0.761, 0.398, 0.693),
            (0.336, 0.527, 1.603),
            (0.338, 0.581, 2.217),
        ],
        0.042,
    )
    arc(
        [(0.643, 0.428, -0.743), (0.893, 0.407, -0.572), (0.915, 0.408, 0.594), (0.637, 0.421, 0.719)],
        0.039,
    )
    arc(
        [
            (0.787, 0.54, 0.75),
            (0.786, 1.29, 0.763),
            (0.686, 1.834, 0.207),
            (0.688, 1.91, 0.135),
            (0.674, 1.923, -0.598),
            (0.726, 1.507, -0.674),
            (0.796, 0.44, -0.657),
        ],
        0.034,
    )
    arc([(0.697, 1.807, -0.646), (-0.641, 1.251, -0.702)], 0.035)
    arc([(0.782, 1.204, 0.694), (0.758, 0.479, -0.654)], 0.031)
    arc([(0.699, 1.269, -0.644), (0.76, 0.521, 0.718)], 0.031)
    arc([(0.768, 0.607, 0.71), (0.828, 1.276, 0.737), (0.719, 1.922, 0.243)], 0.046, "cobalt")
    arc(
        [(0.671, 1.918, -0.574), (0.616, 1.529, -1.109), (0.572, 1.324, -1.396), (0.496, 0.97, -2.164)],
        0.046,
        "cobalt",
    )
    arc([(0.439, 1.266, -0.858), (0.426, 1.126, -1.249), (0.366, 0.896, -1.726)], 0.032)

    cab_frame(s)
    truck_door(s)
    truck_tail(s)
    # Twin trailing exhausts, bypass plumbing, spare retention and skid braces.
    muffler(p(0.529, 0.71, -1.448), p(0.534, 0.816, -2.337), 0.093)
    arc(
        [
            (0.333, 0.484, -1.854),
            (0.435, 0.579, -2.237),
            (0.497, 1.012, -2.238),
            (0.575, 1.227, -2.121),
            (0.571, 1.322, -1.386),
        ],
        0.028,
        "wire",
    )

    for k in range(2):
        z = -1.67 + 0.196 * k
        tube(p(0.573, 1.055, z), p(0.573, 1.311, z), 0.057, "wire")
        tube(p(0.573, 1.298, z), p(0.573, 1.355, z), 0.061, "alloy", 10)

    tube(p(0.582, 1.201, -2.144), p(0.582, 1.201, -1.719), 0.067, "cherry", 20)
    for z in [-2.059, -1.835]:
        tube(p(0.582, 1.201, z - 0.017), p(0.582, 1.201, z + 0.017), 0.071, "wire", 20)
tube((-0.697, 1.881, -0.661), (0.697, 1.881, -0.661), 0.031, "wire")
tube((-0.481, 1.167, -2.197), (0.481, 1.167, -2.197), 0.032, "wire")
tube((-0.619, 0.596, -2.267), (0.619, 0.596, -2.267), 0.031, "wire")

chassis("Truck", ao=0.243)
target = Path(__file__).resolve().parents[1] / "assets/rides/heavy.glb"
bpy.ops.export_scene.gltf(
    filepath=str(target),
    export_format="GLB",
    export_yup=True,
    export_animations=False,
    export_vertex_color="ACTIVE",
)
