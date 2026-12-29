"""Slipcrest MX 450. Rebuild with Blender --background --factory-startup -P tools/mx450.py.

All dimensions are metres in the bike's rest pose, +Z towards the nose. Front
and rear suspension links use local -Y towards the live hub. Wheels use unit
radius and width, matching the contact and tire-deflection solver.
"""

from pathlib import Path
import sys
from math import sin, cos, tau, copysign

sys.path.insert(0, str(Path(__file__).resolve().parent))
from vehicle_mesh import (
    bpy,
    V,
    X,
    Y,
    Z,
    tube,
    pipe,
    box,
    rot,
    shell,
    ring_x,
    section,
    finish,
    materials,
)

SIDES = (-1, 1)


# Each name is a finish shared by all instances on this chassis. The printed
# parts use the same clearcoat but different sections of the vinyl sheet.
def finish_color(key, rgb, metal, rough):
    mat = materials["rib"].copy()
    mat.name = key
    bs = mat.node_tree.nodes.get("Principled BSDF").inputs
    bs["Base Color"].default_value = tuple(
        (int(rgb[i : i + 2], 16) / 255) ** 2.2 for i in (0, 2, 4)
    ) + (1,)
    bs["Metallic"].default_value = metal
    bs["Roughness"].default_value = rough
    materials[key] = mat


for key in ["Skins", "MXplate", "MXtank", "MXnose", "MXwing", "MXtail", "MXfork", "MXgrip"]:
    finish_color(key, "ff3c12", 0.035, 0.216)
finish_color("Titanium", "938780", 0.89, 0.28)
finish_color("Cast", "aaa49e", 0.7, 0.393)
finish_color("Anodized", "cc802d", 0.8, 0.233)
finish_color("Magnesium", "756153", 0.63, 0.376)
finish_color("Carbon", "202329", 0.25, 0.318)
finish_color("Baffle", "9a9ea2", 0.85, 0.26)
finish_color("Vinyl", "292936", 0.0, 0.72)
finish_color("Spoke", "a9adb2", 0.84, 0.26)
finish_color("Rim", "24252a", 0.7, 0.26)
finish_color("Dirt", "262321", 0.0, 0.8)
finish_color("Guide", "222532", 0.17, 0.319)


def bolt(p, n, r=0.005, metal="alloy"):
    p = V(p)
    tube(p - r * n * 0.43, p + n * r * 0.26, r * 1.46, "wire", 12)
    tube(p + n * r * 0.16, p + n * r * 0.96, r, metal, 6)
    tube(p + n * r * 0.95, p + n * r * 0.97, r * 0.5, "rib", 6)


def band(a, b, t, r, w, m):
    c = V(a).lerp(V(b), t)
    d = (V(b) - V(a)).normalized() * w * 0.5
    tube(c - d, c + d, r, m, 20)


def curve(points, steps=5):
    pts = list(map(V, points))
    out = []
    for i, (p, q) in enumerate(zip(pts, pts[1:])):
        a = (q - pts[max(i - 1, 0)]) * 0.5
        b = (pts[min(i + 2, len(pts) - 1)] - p) * 0.5
        for j in range(steps):
            t = j / steps
            out.append(p.lerp(q, t * t * (3 - 2 * t)) + t * (1 - t) * ((1 - t) * a - t * b))
    return out + [pts[-1]]


def hose(points, r, m="rubber", n=9):
    pipe(curve(points), r, m, n)
    for a, b in [(points[0], points[1]), (points[-1], points[-2])]:
        b = V(a) + (V(b) - V(a)).normalized() * (r * 2.4)
        tube(a, b, r * 1.35, "wire", 8)
        band(a, b, 0.85, r * 1.4, r * 0.63, "alloy")


def shape(value, power):
    return copysign(abs(value) ** power, value)


def casting(profiles, center, m, power=0.6, n=24):
    y, z = center
    shell(
        [
            [
                (x, y + ry * shape(cos(i * tau / n), power), z + rz * shape(sin(i * tau / n), power))
                for i in range(n)
            ]
            for x, ry, rz in profiles
        ],
        m,
    )


def spine():
    for s in SIDES:
        # Hydroformed spars taper around the cylinder and end at the pivot.
        section(
            [
                (-0.257, 0.472, 0.019, 0.039, s * 0.114),
                (-0.215, 0.489, 0.029, 0.072, s * 0.115),
                (-0.15, 0.567, 0.027, 0.075, s * 0.112),
                (-0.068, 0.659, 0.022, 0.066, s * 0.1),
                (0.018, 0.766, 0.024, 0.083, s * 0.096),
                (0.134, 0.879, 0.025, 0.074, s * 0.09),
                (0.259, 0.946, 0.026, 0.058, s * 0.065),
                (0.337, 0.978, 0.016, 0.04, s * 0.034),
            ],
            "Cast",
            0.34,
        )
        pipe(
            curve(
                [
                    (s * 0.107, 0.439, -0.215),
                    (s * 0.109, 0.324, -0.146),
                    (s * 0.109, 0.296, 0.123),
                    (s * 0.114, 0.338, 0.224),
                    (s * 0.107, 0.6, 0.268),
                    (s * 0.042, 0.886, 0.34),
                ]
            ),
            0.018,
            "Cast",
        )
        tube((s * 0.078, 0.454, -0.202), (s * 0.15, 0.454, -0.202), 0.049, "Cast", 24)
        bolt((s * 0.15, 0.454, -0.202), s * X, 0.019, "Titanium")
        tube((s * 0.097, 0.85, -0.002), (s * 0.104, 0.978, -0.672), 0.019, "wire")
        tube((s * 0.107, 0.527, -0.193), (s * 0.107, 0.962, -0.696), 0.016, "wire")
        # Welds around both sides of the pivot. A stamped heel deflector
        # sits outside the cast spar and just inboard of the rider's boot.
        for z, y, x in [(-0.158, 0.552, 0.139), (-0.112, 0.606, 0.133)]:
            a = V((s * x, y - 0.036, z + 0.034))
            b = V((s * x, y + 0.036, z - 0.034))
            pipe(
                [
                    a.lerp(b, i / 32) + V((s * 0.0008 * sin(tau * i / 4), 0.0006 * cos(tau * i / 4), 0))
                    for i in range(33)
                ],
                0.0029,
                "Titanium",
                6,
            )
        section(
            [
                (-0.252, 0.492, 0.009, 0.008, s * 0.135),
                (-0.215, 0.522, 0.013, 0.038, s * 0.139),
                (-0.143, 0.588, 0.011, 0.053, s * 0.135),
                (-0.104, 0.642, 0.008, 0.037, s * 0.132),
                (-0.072, 0.675, 0.005, 0.011, s * 0.129),
            ],
            "Carbon",
            0.49,
        )
        for i in range(4):
            a = V((s * (0.151 - i * 0.002), 0.505 + 0.026 * i, -0.203 + 0.021 * i))
            tube(a + V((0, 0.019, -0.014)), a + V((0, -0.013, 0.019)), 0.0035, "rib", 7)
        bolt((s * 0.145, 0.599, -0.131), X * s, 0.006)
        # Footrests with serrated rail, pivot, toe lever and rubber tip.
        # The ankle pivot sits 76 mm above the bottom of the rider's tread.
        tube((s * 0.114, 0.392, -0.173), (s * 0.145, 0.332, -0.154), 0.017, "Cast")
        tube((s * 0.139, 0.363, -0.188), (s * 0.139, 0.326, -0.149), 0.009, "wire")
        tube((s * 0.128, 0.329, -0.155), (s * 0.242, 0.329, -0.155), 0.012, "wire", 8)
        for j in SIDES:
            box((s * 0.185, 0.328, -0.155 + j * 0.024), (0.109, 0.011, 0.009), "Cast")
            for i in range(8):
                box(
                    (s * (0.135 + i * 0.014), 0.334, -0.155 + j * 0.024),
                    (0.006, 0.006, 0.008),
                    "alloy",
                    rot(0.76, "Z"),
                )
        bolt((s * 0.242, 0.329, -0.155), s * X, 0.01)
        hose(
            [
                (s * 0.145, 0.392, -0.13),
                (s * 0.169, 0.308, -0.09),
                (s * 0.176, 0.314, 0.014),
                (s * 0.178, 0.337, 0.045),
            ],
            0.008,
            "Cast",
        )
        tube((s * 0.174, 0.337, 0.045), (s * 0.228, 0.337, 0.045), 0.013, "rubber")
        for k in range(7):
            x = s * (0.18 + k * 0.006)
            tube((x, 0.337, 0.045), (x + s * 0.002, 0.337, 0.045), 0.0137, "rib", 10)
        # Twin radiator tanks and open louvers.
        a, b = V((s * 0.116, 0.602, 0.305)), V((s * 0.116, 0.865, 0.332))
        box(a.lerp(b, 0.5), (0.099, 0.261, 0.067), "rib", rot(0.096))
        for i in range(31):
            box(a.lerp(b, 0.027 + i * 0.031) + Z * 0.037, (0.094, 0.002, 0.013), "Titanium", rot(0.187))
        for j in range(5):
            d = X * (j - 2) * 0.022 + Z * 0.055
            tube(a + d, b + d, 0.004, "rib", 8)
        for i in (-1, 1):
            pipe([a + X * i * 0.054 + Z * 0.045, b + X * i * 0.054 + Z * 0.045], 0.005, "Cast", 8)
        for t in (0.0, 1.0):
            box(a.lerp(b, t), (0.108, 0.029, 0.102), "Cast", rot(0.097))
        hose(
            [a, (s * 0.132, 0.575, 0.285), (s * 0.142, 0.561, 0.151), (s * 0.113, 0.518, 0.104)], 0.014
        )
        hose([b, (s * 0.117, 0.882, 0.214), (s * 0.065, 0.746, 0.12), (s * 0.089, 0.662, 0.106)], 0.012)
    tube((0, 0.845, 0.392), (0, 1.076, 0.281), 0.048, "wire", 24)
    section(
        [
            (-0.184, 0.298, 0.084, 0.009, 0),
            (-0.136, 0.281, 0.138, 0.016, 0),
            (0.17, 0.283, 0.136, 0.013, 0),
            (0.234, 0.311, 0.125, 0.012, 0),
            (0.272, 0.396, 0.093, 0.009, 0),
        ],
        "Carbon",
        0.24,
    )
    # Air box, tank with recessed filler neck and breather.
    section(
        [
            (-0.518, 0.834, 0.068, 0.048, 0),
            (-0.395, 0.778, 0.108, 0.111, 0),
            (-0.232, 0.724, 0.128, 0.164, 0),
            (-0.174, 0.729, 0.116, 0.139, 0),
            (-0.122, 0.822, 0.091, 0.083, 0),
        ],
        "rib",
        0.52,
    )
    section(
        [
            (-0.138, 0.861, 0.077, 0.057, 0),
            (0.005, 0.858, 0.128, 0.116, 0),
            (0.155, 0.89, 0.135, 0.128, 0),
            (0.225, 0.958, 0.071, 0.072, 0),
            (0.263, 0.974, 0.032, 0.035, 0),
        ],
        "rib",
        0.47,
    )
    tube((0, 0.991, 0.202), (0, 1.044, 0.202), 0.04, "wire", 24)
    tube((0, 1.037, 0.202), (0, 1.056, 0.202), 0.042, "Carbon", 16)
    for i in range(12):
        a = i * tau / 12
        box((0.039 * cos(a), 1.047, 0.202 + 0.039 * sin(a)), (0.008, 0.021, 0.005), "rib", rot(-a, "Y"))
    hose([(0, 1.057, 0.202), (0.004, 1.092, 0.193), (0.02, 1.114, 0.221), (0.013, 1.103, 0.3)], 0.006)
    # Fabricated four-stroke crankcase, separate clutch and generator covers.
    casting(
        [
            (x, r * 0.71, r)
            for x, r in [
                (-0.127, 0.137),
                (-0.109, 0.165),
                (-0.044, 0.181),
                (0.079, 0.179),
                (0.121, 0.166),
                (0.143, 0.149),
            ]
        ],
        (0.422, 0.016),
        "Cast",
    )
    for s in SIDES:
        y, z = 0.417, -0.018 if s < 0 else 0.059
        r = 0.109 if s < 0 else 0.087
        casting(
            [
                (x * s, r * k, r * k)
                for x, k in [
                    (0.101, 0.91),
                    (0.138, 1.07),
                    (0.148, 1.066),
                    (0.156, 0.97),
                    (0.164, 0.933),
                    (0.17, 0.82),
                    (0.173, 0.72),
                ]
            ],
            (y, z),
            "Magnesium",
            1.0,
            44,
        )
        for i in range(10):
            a = i * tau / 10
            p = V((s * 0.15, y + cos(a) * r, z + sin(a) * r))
            tube(p - s * X * 0.027, p + s * X * 0.009, 0.011, "Magnesium")
            bolt(p + s * X * 0.009, s * X, 0.006)
        for j in range(3):
            p = V((s * 0.172, y + (0.51 + j * 0.062) * r, z))
            tube(p - Z * 0.024, p + Z * 0.024, 0.0019, "Titanium", 8)
        # Stepped inspection plate, embossed radial webs, spring
        # retainers and an amber oil-level window on the clutch side.
        for rad, mat, thick in [
            (0.745, "Titanium", 0.0023),
            (0.693, "wire", 0.0018),
            (0.337, "Cast", 0.0025),
        ]:
            pipe(
                [
                    (s * 0.173, y + cos(tau * k / 52) * r * rad, z + sin(tau * k / 52) * r * rad)
                    for k in range(53)
                ],
                thick,
                mat,
                7,
            )
        for i in range(12):
            angle = tau * i / 12
            if i == 0:
                continue
            pipe(
                [
                    (s * 0.172, y + cos(angle + t * 0.34) * t * r, z + sin(angle + t * 0.34) * t * r)
                    for t in [0.34, 0.51, 0.669]
                ],
                0.0028,
                "Titanium",
                7,
            )
        tube((s * 0.169, y, z), (s * 0.177, y, z), r * 0.33, "wire", 24)
        tube((s * 0.177, y, z), (s * 0.18, y, z), r * 0.278, "Magnesium", 24)
        bolt((s * 0.18, y, z), s * X, 0.012, "Titanium")
        if s < 0:
            p = V((s * 0.156, 0.376, 0.123))
            tube(p - X * s * 0.023, p, 0.015, "wire", 20)
            tube(p, p + X * s * 0.003, 0.011, "Anodized", 18)
            tube(p + X * s * 0.003, p + X * s * 0.0035, 0.008, "rib", 16)
            hose(
                [
                    (-0.146, 0.404, 0.153),
                    (-0.155, 0.459, 0.177),
                    (-0.153, 0.52, 0.175),
                    (-0.118, 0.557, 0.175),
                ],
                0.008,
            )
        else:
            # Braided generator lead to the stator grommet.
            hose(
                [
                    (0.107, 0.684, 0.102),
                    (0.158, 0.568, 0.172),
                    (0.155, 0.528, 0.127),
                    (0.15, 0.497, 0.065),
                ],
                0.009,
            )
            tube((s * 0.123, 0.518, 0.062), (s * 0.163, 0.518, 0.062), 0.012, "rubber", 14)
        for d in (0.088, 0.135, 0.185):
            p = V((s * 0.124, 0.298 + (d - 0.125) * 0.029, d))
            bolt(p, X * s, 0.006)
        tube((s * 0.106, 0.383, 0.152), (s * 0.145, 0.383, 0.152), 0.036, "Cast", 24)
        for i in range(3):
            a = i * tau / 3
            bolt((s * 0.144, 0.383 + 0.032 * sin(a), 0.152 + 0.032 * cos(a)), s * X, 0.006)
        hose(
            [
                (s * 0.122, 0.552, 0.012),
                (s * 0.149, 0.519, -0.034),
                (s * 0.128, 0.479, -0.086),
                (s * 0.112, 0.424, -0.14),
            ],
            0.007,
        )
    # Water jacket, valve cover, cam ends, oil and ignition leads.
    for y, w, h, d, m in [
        (0.538, 0.206, 0.102, 0.179, "Cast"),
        (0.581, 0.216, 0.016, 0.185, "wire"),
        (0.626, 0.24, 0.091, 0.184, "Cast"),
        (0.678, 0.242, 0.037, 0.189, "Magnesium"),
    ]:
        box((0, y, 0.083 + 0.156 * (y - 0.54)), (w, h, d), m, rot(0.156))
    for s in SIDES:
        for j in range(7):
            box(
                (s * 0.104, 0.497 + j * 0.012, 0.069 + j * 0.002),
                (0.02, 0.004, 0.157),
                "Titanium",
                rot(0.16),
            )
        for j in SIDES:
            tube(
                (s * 0.114, 0.666, 0.107 + 0.045 * j),
                (s * 0.136, 0.666, 0.107 + 0.045 * j),
                0.031,
                "Magnesium",
                24,
            )
            bolt((s * 0.136, 0.666, 0.107 + 0.045 * j), s * X, 0.012)
            tube(
                (s * 0.116, 0.498, 0.074 + j * 0.059),
                (s * 0.12, 0.634, 0.093 + j * 0.059),
                0.005,
                "alloy",
            )
        hose(
            [
                (s * 0.11, 0.618, 0.071),
                (s * 0.146, 0.656, -0.035),
                (s * 0.091, 0.703, -0.096),
                (s * 0.07, 0.765, -0.065),
            ],
            0.006,
        )
    hose([(0, 0.596, -0.006), (0, 0.612, -0.079), (0, 0.664, -0.127), (0, 0.694, -0.21)], 0.04, n=16)
    # Formed header and heat-stained expansion chamber.
    header = curve(
        [
            (-0.067, 0.602, 0.189),
            (-0.101, 0.574, 0.26),
            (-0.157, 0.516, 0.226),
            (-0.172, 0.511, 0.134),
            (-0.172, 0.541, 0.003),
            (-0.136, 0.589, -0.17),
            (-0.126, 0.64, -0.341),
            (-0.139, 0.722, -0.472),
        ],
        6,
    )
    pipe(header, 0.024, "Titanium", 20)
    for j in [6, 10, 13, 16, 18, 25, 26, 33, 37]:
        band(header[j - 1], header[j + 1], 0.5, 0.025, 0.004, "Anodized")
    a, b = header[18], header[27]
    pipe(
        [a.lerp(b, t) for t in [0, 0.11, 0.79, 0.93, 1]],
        [0.025, 0.036, 0.034, 0.028, 0.024],
        "Titanium",
        20,
    )
    # Rolling ribs and a protective carbon half shell over the header.
    for i in range(5):
        band(a, b, 0.17 + 0.14 * i, 0.0365 - 0.00032 * i, 0.005, "Titanium")
    rings = []
    for t, r in [
        (0.041, 0.031),
        (0.127, 0.04),
        (0.22, 0.041),
        (0.56, 0.041),
        (0.752, 0.04),
        (0.84, 0.038),
        (0.914, 0.035),
    ]:
        ctr = a.lerp(b, t)
        u = (b - a).normalized()
        v = u.cross(-X).normalized()
        n = v.cross(u)
        angles = [-0.881 + i * 0.206 for i in range(10)]
        rings.append(
            [
                ctr + (n * cos(h) + v * sin(h)) * radius
                for radius, pts in [(r, angles), (r - 0.004, angles[::-1])]
                for h in pts
            ]
        )
    shell(rings, "Carbon")
    for t in (0.191, 0.774):
        bolt(a.lerp(b, t) + n * 0.041, n, 0.004)
    for i in range(4):
        m = a.lerp(b, 0.292 + i * 0.106)
        pipe(
            [
                m + 0.041 * (n * cos(h) + v * sin(h)) + u * h * 0.006
                for h in [-0.52, -0.26, 0, 0.26, 0.52]
            ],
            0.0036,
            "rib",
            6,
        )

    # Elliptical can with carbon end cap, riveted rings and a recessed bore.
    def muff(z):
        return -0.134, 0.721 + (-z - 0.466) * 0.273, z

    def can(parts, m):
        section([(z, muff(z)[1], r, r * 1.26, muff(z)[0]) for z, r in parts], m, 0.77, 32)

    can([(-0.432, 0.025), (-0.463, 0.046), (-0.505, 0.058), (-0.87, 0.054), (-0.895, 0.052)], "Baffle")
    can([(-0.871, 0.055), (-0.899, 0.054), (-0.943, 0.04), (-0.951, 0.036)], "Carbon")
    for z, r in [(-0.507, 0.059), (-0.539, 0.059), (-0.731, 0.057), (-0.861, 0.056), (-0.885, 0.056)]:
        can([(z + 0.007, r), (z - 0.006, r)], "Titanium" if z != -0.731 else "Carbon")
        for i in range(9):
            a = i * tau / 9
            n = V((shape(cos(a), 0.77), shape(sin(a), 0.77) * 1.26, 0))
            bolt(V(muff(z)) + n * r, n.normalized(), 0.003)
    tube(muff(-0.938), muff(-0.979), (0.031, 0.029), "Titanium", 36)
    tube(muff(-0.979), muff(-0.981), 0.025, "rib", 36)
    for z in (-0.918, -0.936, -0.963, -0.974):
        band(muff(z - 0.003), muff(z + 0.003), 0.5, 0.031 if z < -0.94 else 0.042, 0.004, "Titanium")
    for i in range(6):
        a = tau * i / 6
        p = V(muff(-0.956)) + V((0.031 * cos(a), 0.038 * sin(a), 0))
        bolt(p, -Z, 0.003)
    hose([(-0.106, 0.931, -0.698), (-0.145, 0.914, -0.724), (-0.17, 0.894, -0.73)], 0.01, "Titanium")
    bolt((-0.164, 0.917, -0.717), -X, 0.007)
    # Crankcase underside and a wraparound skid plate with vent ribs.
    for s in SIDES:
        section(
            [
                (-0.179, 0.303, 0.027, 0.008, s * 0.075),
                (-0.142, 0.305, 0.014, 0.031, s * 0.114),
                (0.151, 0.302, 0.011, 0.026, s * 0.131),
                (0.189, 0.329, 0.01, 0.038, s * 0.119),
                (0.246, 0.375, 0.009, 0.029, s * 0.103),
                (0.271, 0.414, 0.008, 0.011, s * 0.084),
            ],
            "Carbon",
            0.46,
        )
        for k in range(5):
            p = V((s * 0.137, 0.303, 0.042 + k * 0.018))
            tube(p + V((0, 0.01, 0.007)), p - V((0, 0.01, 0.007)), 0.0036, "rib", 7)
        for z in (-0.087, 0.017, 0.132):
            bolt((s * (0.13 + z * 0.065), 0.3, z), X * s, 0.005)
    for i in range(4):
        d = i * 0.021
        box((0, 0.33 + d, 0.257 + d * 0.326), (0.128, 0.011, 0.021), "Carbon", rot(0.4))
    # Reservoir on the sprung frame, the coil itself follows the suspension.
    a = V((0.078, 0.672, -0.206))
    b = V((0.078, 0.821, -0.113))
    tube(a, b, 0.03, "Anodized", 20)
    for t in (0.1, 0.9):
        band(a, b, t, 0.032, 0.014, "wire")
    # Replace the smooth radiator face with folded matrix fins. Hoses carry
    # crimped collars and braided runs, all on the sprung chassis.
    for s in SIDES:
        a, b = V((s*.116,.602,.305)), V((s*.116,.865,.332))
        for i in range(12):
            d = X*(i-5.5)*.00785 + Z*.039
            pipe([a.lerp(b,.054+j*.0144)+d+X*(.0024 if j%2 else -.0024) for j in range(63)],
                 .00078, "wire", 5)
        for y,z in [(.609,.305),(.866,.332)]:
            bolt((s*.17,y,z), X*s,.0065)
        a,b=V((s*.132,.575,.285)),V((s*.142,.561,.151))
        for j in range(28):
            band(a,b,(j+.5)/28,.01465,.0016,"rib")
        for j in (.09,.88):
            band(a,b,j,.0156,.0105,"Titanium")
            bolt(a.lerp(b,j)+s*X*.014,s*X,.0039)
        # Threaded service caps and plugged gallery along the cylinder.
        a=V((s*.124,.626,.125))
        b=a+X*s*.013
        tube(a,b,.019,"wire",24)
        band(a,b,.9,.017,.008,"Titanium")
        bolt(b+X*s*.002,X*s,.009,"Anodized")
        for j in range(4):
            y=.521+j*.013
            tube((s*.116,y,.014),(s*.116,y+.019,.139),.0014,"Cast",8)
        hose([(s*.109,.639,.06),(s*.136,.607,.026),(s*.135,.571,.01),
              (s*.145,.498,-.008),(s*.132,.475,-.08)],.0054,"wire",12)
        for j in range(2):
            bolt((s*.136,.602-.066*j,.023-.021*j),s*X,.004)
        # Anodized end plugs and a castellated preload ring.
        if s == 1:
            a=V((.078,.672,-.206))
            b=V((.078,.821,-.113))
            for j in range(6):
                band(a,b,.68+.024*j,.032,.0017,"Cast")
            bolt(b,(b-a).normalized(),.012)
    # Heat shield with four slotted stand-offs at the rear can.
    for z in (-.556,-.797):
        x,y,_ = muff(z)
        for j in range(6):
            q=tau*j/6
            n=V((cos(q),sin(q),0))
            p=V((x+.057*cos(q),y+.072*sin(q),z))
            bolt(p,n,.0032)
    for j in range(9):
        z=-.81-j*.004
        can([(z,.055),(z-.0014,.055)],"wire")
    finish("MxPower", bevel=.00062, ao=0.158, bevel_clearance=.006)


def fender(stations, m):
    # Wing section. Each station specifies longitudinal position, crown
    # height, half width, fall to the edge and depth of the turned-down lip.
    arc = [
        (0, 0, 0),
        (0.29, 0.046, 0),
        (0.51, 0.14, 0),
        (0.56, 0.156, 0),
        (0.61, 0.295, 0),
        (0.685, 0.39, 0),
        (0.952, 0.64, 0),
        (0.984, 0.693, 0),
        (1, 0.777, 0.22),
        (0.987, 1, 0.97),
        (0.952, 1, 1),
        (0.921, 0.854, 0.23),
        (0.65, 0.53, 0),
        (0.55, 0.45, 0),
        (0.478, 0.373, 0),
        (0.22, 0.295, 0),
        (0, 0.272, 0),
    ]

    def strip(z, y, w, h, lip):
        path = [(x * w, y - h * t - lip * drop, z) for x, t, drop in arc]
        return path + [(-x, y, z) for x, y, z in path[-2:0:-1]]

    shell([strip(*args) for args in stations], m)


def panel(side, stations, m):
    # The outside wraps over the airbox. The crease between the vent and
    # shoulder travels diagonally across successive sections.
    def strip(z, x, lo, hi, mid, depth):
        return [
            (side * (x + dx * depth), lo + (hi - lo) * h, z)
            for dx, h in [
                (-0.64, 0),
                (-0.49, 0.015),
                (-0.31, 0.09),
                (-0.058, mid - 0.044),
                (0, mid),
                (-0.018, mid + 0.076),
                (-0.266, 0.894),
                (-0.392, 0.95),
                (-0.656, 0.985),
                (-1.009, 1),
                (-1.38, 0.96),
                (-1.44, 0.72),
                (-1.4, 0.39),
                (-0.882, 0.054),
                (-0.727, 0.007),
            ]
        ]

    shell([strip(*s) for s in stations], m)


def plastics():
    # Molded bucket saddle, anti-slip welting and rubber grip ribs.
    saddle = [
        (-0.649, 1.023, 0.056, 0.009, 0),
        (-0.617, 1.022, 0.085, 0.021, 0),
        (-0.52, 0.999, 0.094, 0.036, 0),
        (-0.416, 0.974, 0.101, 0.043, 0),
        (-0.316, 0.955, 0.103, 0.045, 0),
        (-0.211, 0.941, 0.096, 0.047, 0),
        (-0.078, 0.944, 0.083, 0.049, 0),
        (0.041, 0.962, 0.08, 0.052, 0),
        (0.113, 0.986, 0.074, 0.041, 0),
        (0.17, 1.014, 0.051, 0.02, 0),
        (0.184, 1.023, 0.029, 0.008, 0),
    ]
    section(saddle, "Vinyl", 0.53, 32)
    for s in SIDES:
        pipe([(s * w * 0.84, y + 0.741 * h, z) for z, y, w, h, _ in saddle], 0.0031, "Skins", 7)
    for z, y, w, h, _ in saddle[1:7]:
        cross = [
            (x * w, y + h * (1 - 0.262 * abs(x) ** 3), z + 0.019 * x * x)
            for x in [-0.94, -0.8, -0.63, -0.4, 0, 0.4, 0.63, 0.8, 0.94]
        ]
        pipe(cross, 0.005, "Skins", 8)
    # Tail plate curves up on the end and wraps into the undertray.
    fender(
        [
            (-0.445, 0.968, 0.113, 0.032, 0.015),
            (-0.578, 1.017, 0.127, 0.047, 0.016),
            (-0.676, 1.043, 0.122, 0.056, 0.014),
            (-0.775, 1.06, 0.111, 0.049, 0.017),
            (-0.898, 1.073, 0.104, 0.041, 0.026),
            (-0.953, 1.082, 0.101, 0.039, 0.031),
            (-1.028, 1.096, 0.093, 0.033, 0.031),
            (-1.082, 1.102, 0.083, 0.022, 0.024),
            (-1.099, 1.102, 0.069, 0.013, 0.019),
            (-1.104, 1.099, 0.051, 0.006, 0.012),
        ],
        "MXtail",
    )
    section(
        [
            (-0.642, 0.963, 0.11, 0.025, 0),
            (-0.857, 1.0, 0.098, 0.031, 0),
            (-1.032, 1.033, 0.087, 0.033, 0),
            (-1.071, 1.035, 0.075, 0.027, 0),
        ],
        "rib",
        0.41,
    )
    for s in SIDES:
        panel(
            s,
            [
                (-0.956, 0.098, 1.008, 1.027, 0.59, 0.016),
                (-0.914, 0.109, 0.983, 1.029, 0.51, 0.024),
                (-0.796, 0.146, 0.916, 1.017, 0.49, 0.037),
                (-0.687, 0.168, 0.849, 0.999, 0.49, 0.049),
                (-0.556, 0.18, 0.757, 0.966, 0.546, 0.057),
                (-0.418, 0.174, 0.682, 0.944, 0.556, 0.055),
                (-0.361, 0.167, 0.667, 0.939, 0.56, 0.055),
                (-0.312, 0.157, 0.668, 0.923, 0.591, 0.049),
                (-0.262, 0.146, 0.71, 0.914, 0.556, 0.046),
                (-0.198, 0.14, 0.802, 0.906, 0.461, 0.037),
                (-0.132, 0.138, 0.873, 0.902, 0.492, 0.027),
            ],
            "MXplate",
        )
        # Shark fin on lower edge, separate slotted intake with a kicked out
        # leading lip. The two voids look into the radiator instead of paint.
        panel(
            s,
            [
                (-0.171, 0.144, 0.792, 0.885, 0.38, 0.023),
                (-0.082, 0.152, 0.676, 0.922, 0.35, 0.035),
                (-0.032, 0.162, 0.636, 0.943, 0.43, 0.044),
                (0.084, 0.176, 0.622, 0.964, 0.62, 0.054),
                (0.232, 0.191, 0.711, 0.989, 0.609, 0.06),
                (0.328, 0.195, 0.82, 0.985, 0.612, 0.058),
                (0.384, 0.194, 0.917, 0.969, 0.436, 0.045),
                (0.393, 0.194, 0.95, 0.964, 0.46, 0.032),
            ],
            "MXtank",
        )
        panel(
            s,
            [
                (0.018, 0.163, 0.643, 0.667, 0.46, 0.021),
                (0.074, 0.174, 0.591, 0.692, 0.5, 0.031),
                (0.152, 0.187, 0.548, 0.66, 0.53, 0.043),
                (0.239, 0.193, 0.587, 0.701, 0.54, 0.043),
                (0.332, 0.196, 0.696, 0.818, 0.5, 0.042),
                (0.369, 0.198, 0.824, 0.865, 0.53, 0.03),
            ],
            "Skins",
        )
        for k in range(3):
            top = V((0.149 * s, 0.719 + 0.046 * k, 0.328 + 0.002 * k))
            pipe(
                [top - X * (s * 0.03), top + Z * 0.031, top + Z * 0.017 + X * (s * 0.031)],
                0.005,
                "rib",
                8,
            )
        for x, y, z in [
            (0.173, 0.828, -0.322),
            (0.149, 0.944, -0.776),
            (0.183, 0.786, 0.142),
            (0.192, 0.923, 0.323),
            (0.188, 0.609, 0.174),
        ]:
            p = V((x * s, y, z))
            tube(p - X * (s * 0.039), p, 0.009, "rib")
            bolt(p, X * s, 0.0056)
        tube((0.072 * s, 0.962, -0.637), (0.068 * s, 1.011, -0.996), 0.012, "wire")
        # LED brake lens follows the sweep of the fender edge.
        for i in range(8):
            p = V((s * (0.005 + i * 0.008), 1.036 - 0.00027 * i * i, -1.073 + 0.000113 * i * i))
            box(p, (0.007, 0.025, 0.009), "stop", rot(-0.05 * i * s, "Z"))
    # Forward splash protector and ribbed flexible rear wheel flap.
    section(
        [
            (-0.421, 0.831, 0.086, 0.021, 0),
            (-0.412, 0.712, 0.085, 0.017, 0),
            (-0.398, 0.612, 0.088, 0.012, 0),
            (-0.389, 0.518, 0.079, 0.01, 0),
            (-0.38, 0.444, 0.068, 0.006, 0),
        ],
        "rib",
        0.5,
    )
    for j in range(-3, 4):
        tube((j * 0.017, 0.452, -0.391), (j * 0.017, 0.714, -0.43), 0.0035, "rubber", 7)
    for s in SIDES:
        # Two-piece seat cover with a real welt and cross-stitches.
        edge=[V((s*w*.84,y+h*.741,z)) for z,y,w,h,_ in saddle]
        for a,b in zip(edge,edge[1:]):
            count=max(2,round((a-b).length/.011))
            for i in range(count):
                p=a.lerp(b,(i+.25)/count)
                tube(p+X*s*.002+Y*.002,p+X*s*.003+Y*.002+Z*.005,.00086,"cowl",5)
        # Dzus fasteners on quarter panels, with a recessed six-sided socket.
        for z,y,x in [(-.399,.761,.175),(-.329,.87,.161)]:
            bolt((s*x,y,z),s*X,.0078,"wire")
    # A compact roll of trail tools on the rear fender. Rounded gussets,
    # pinched webbing, zipper teeth and twin cambuckles share the existing
    # seats and hardware materials, so there are no new texture maps.
    section([(-1.026,1.134,.067,.015,0),(-1.019,1.136,.085,.027,0),
             (-.999,1.142,.091,.038,0),(-.964,1.142,.094,.041,0),
             (-.932,1.14,.09,.04,0),(-.886,1.137,.093,.043,0),
             (-.838,1.135,.094,.043,0),(-.802,1.131,.089,.04,0),
             (-.762,1.126,.089,.029,0),(-.747,1.126,.065,.021,0)],"Vinyl",.44)
    for s in SIDES:
        side=[(s*.088,1.133,-.757),(s*.092,1.137,-.831),
              (s*.094,1.141,-.897),(s*.091,1.144,-.946),
              (s*.094,1.147,-.987),(s*.082,1.144,-1.016),(0.,1.143,-1.027)]
        pipe(side,.0034,"wire",9)
        pipe([(x,y+.006,z) for x,y,z in side],.0017,"Anodized",8)
        for i in range(24):
            z=-.78-i*.009
            tube((s*.092,1.132+(.78+z)*(-.065),z),(s*.096,1.132+(.78+z)*(-.065),z),.0014,"Cast",5)
        for z,y in [(-.97,1.185),(-.808,1.176)]:
            box((s*.079,y-.007,z),(.05,.008,.023),"rubber",rot(-s*.25,"Z"))
            box((s*.097,y-.052,z),(.009,.083,.023),"rubber",rot(s*.06,"Z"))
            bolt((s*.098,y-.095,z),Y,.005)
        box((s*.036,1.183,-.89),(.014,.006,.063),"Carbon")
    for z,y in [(-.97,1.185),(-.808,1.176)]:
        box((0.,y,z),(.144,.006,.023),"rib")
        box((.02,y+.006,z),(.038,.009,.03),"Cast")
        box((.021,y+.01,z),(.031,.006,.023),"Guide")
        tube((.032,y+.015,z-.015),(.032,y+.015,z+.015),.0038,"Spoke",9)
    finish("Bodywork", ao=0.098)


def bars():
    fender(
        [
            (0.218, 0.774, 0.087, 0.025, 0.023),
            (0.32, 0.847, 0.096, 0.032, 0.018),
            (0.439, 0.901, 0.104, 0.037, 0.035),
            (0.524, 0.932, 0.112, 0.043, 0.038),
            (0.677, 0.96, 0.119, 0.041, 0.048),
            (0.761, 0.965, 0.121, 0.038, 0.054),
            (0.866, 0.956, 0.109, 0.043, 0.039),
            (0.951, 0.934, 0.101, 0.038, 0.023),
            (1.036, 0.905, 0.094, 0.033, 0.023),
            (1.093, 0.886, 0.089, 0.029, 0.025),
            (1.136, 0.875, 0.069, 0.019, 0.021),
            (1.158, 0.872, 0.047, 0.016, 0.014),
            (1.163, 0.871, 0.019, 0.014, 0.006),
        ],
        "MXwing",
    )
    # Convex number board and inset LED projector beneath its chin.
    mask = []
    for y, w, r, z in [
        (0.928, 0.081, 0.013, 0.547),
        (0.955, 0.105, 0.018, 0.544),
        (0.991, 0.117, 0.022, 0.539),
        (1.102, 0.125, 0.026, 0.496),
        (1.189, 0.142, 0.021, 0.458),
        (1.21, 0.138, 0.019, 0.446),
        (1.226, 0.128, 0.016, 0.437),
        (1.232, 0.117, 0.012, 0.434),
    ]:
        mask.append(
            [
                (w * shape(cos(i * tau / 32), 0.64), y, z + r * shape(sin(i * tau / 32), 0.71))
                for i in range(32)
            ]
        )
    shell(mask, "MXnose")
    for s in SIDES:
        for y, z in [(1.162, 0.484), (0.998, 0.546)]:
            p = V((0.107 * s, y, z))
            tube(p - Z * 0.117, p, 0.008, "wire")
            bolt(p, Z, 0.005)
        # Sculpted hand protection, alloy backbone, folding lever and reservoir.
        hose(
            [
                (0.234 * s, 1.191, 0.285),
                (0.262 * s, 1.175, 0.345),
                (0.399 * s, 1.191, 0.342),
                (0.455 * s, 1.201, 0.293),
                (0.421 * s, 1.207, 0.266),
            ],
            0.008,
            "Titanium",
        )
        guard = []
        for x, y, z, h in [
            (0.219, 1.194, 0.337, 0.018),
            (0.236, 1.201, 0.349, 0.039),
            (0.291, 1.21, 0.362, 0.049),
            (0.358, 1.207, 0.364, 0.048),
            (0.423, 1.199, 0.342, 0.043),
            (0.461, 1.192, 0.313, 0.027),
            (0.474, 1.197, 0.284, 0.014),
        ]:
            guard.append(
                [
                    (s * x, y + h * dy, z + dz * h)
                    for dy, dz in [
                        (-1, -0.06),
                        (-0.974, 0.13),
                        (-0.383, 0.384),
                        (-0.214, 0.422),
                        (0.851, 0.156),
                        (1, -0.029),
                        (0.976, -0.14),
                        (0.024, -0.176),
                        (-0.709, -0.214),
                    ]
                ]
            )
        shell(guard, "MXgrip")
        hose(
            [
                (0.243 * s, 1.208, 0.283),
                (0.281 * s, 1.2, 0.33),
                (0.361 * s, 1.185, 0.311),
                (0.396 * s, 1.181, 0.307),
            ],
            0.006,
            "alloy",
        )
        box((s * 0.243, 1.213, 0.28), (0.047, 0.046, 0.047), "wire")
        box((s * 0.243, 1.238, 0.28), (0.051, 0.006, 0.051), "rib")
        bolt((s * 0.25, 1.24, 0.275), Y, 0.004)
        hose(
            [
                (0.243 * s, 1.21, 0.296),
                (0.185 * s, 1.258, 0.311),
                (0.119 * s, 1.252, 0.379),
                (0.066 * s, 1.138, 0.399),
                (0.069 * s, 1.026, 0.414),
                (0.041 * s, 0.886, 0.368),
            ],
            0.005,
        )
        # Grip and knurled stops. The center pivots coincide with hand targets.
        tube((0.302 * s, 1.208, 0.266), (0.427 * s, 1.208, 0.266), 0.019, "rubber", 16)
        for i in range(13):
            x = 0.31 + 0.009 * i
            tube((s * x, 1.208, 0.266), (s * (x + 0.003), 1.208, 0.266), 0.0205, "rib", 12)
        for x in (0.302, 0.421):
            tube((x * s, 1.208, 0.266), ((x + 0.007) * s, 1.208, 0.266), 0.029, "Skins", 16)
        bolt((0.43 * s, 1.208, 0.266), s * X, 0.011)
        tube((s * 0.068, 1.064, 0.337), (s * 0.068, 1.153, 0.305), 0.019, "wire", 12)
        box((s * 0.068, 1.149, 0.31), (0.046, 0.05, 0.072), "Cast", rot(-0.29))
        for z in (0.284, 0.335):
            bolt((s * 0.068, 1.171, z), Y, 0.006)
        # Upper and lower triples clamp to the fixed steering tube.
        for y, z in [(1.083, 0.328), (0.917, 0.414)]:
            tube((s * 0.097, y, z), (0, y, z - 0.041), 0.029, "Titanium", 12)
            bolt((s * 0.123, y, z), X * s, 0.007)
    pipe(
        curve(
            [
                (x * s, y, z)
                for s in SIDES
                for x, y, z in (
                    [
                        (0.421, 1.208, 0.266),
                        (0.295, 1.208, 0.266),
                        (0.197, 1.2, 0.289),
                        (0.134, 1.157, 0.311),
                        (0.1, 1.151, 0.312),
                    ]
                    if s < 0
                    else [
                        (0.1, 1.151, 0.312),
                        (0.134, 1.157, 0.311),
                        (0.197, 1.2, 0.289),
                        (0.295, 1.208, 0.266),
                        (0.421, 1.208, 0.266),
                    ]
                )
            ]
        ),
        0.014,
        "Titanium",
    )
    tube((-0.186, 1.199, 0.298), (0.186, 1.199, 0.298), 0.009, "wire")
    tube((-0.109, 1.2, 0.298), (0.109, 1.2, 0.298), 0.038, "Vinyl", 24)
    for s in SIDES:
        tube((s * 0.087, 1.2, 0.298), (s * 0.099, 1.2, 0.298), 0.039, "Skins", 20)
    box((0, 0.972, 0.556), (0.153, 0.041, 0.029), "rib", rot(-0.223))
    for n in range(-3, 4):
        x = n * 0.019
        tube((x, 0.972, 0.568), (x, 0.972, 0.575), 0.0094, "Spoke", 12)
        tube((x, 0.972, 0.574), (x, 0.972, 0.577), 0.0078, "led", 12)
    # Front brake line snakes behind the mask to a guide immediately
    # above the telescopic fork. The moving end is on the slider guard.
    hose(
        [
            (-0.234, 1.217, 0.31),
            (-0.167, 1.278, 0.324),
            (-0.096, 1.266, 0.374),
            (-0.079, 1.157, 0.453),
            (-0.122, 1.002, 0.461),
            (-0.147, 0.841, 0.457),
            (-0.129, 0.685, 0.548),
        ],
        0.005,
    )
    finish("Steering", ao=0.062)


def suspension():
    # Upper sleeves keep their full length. A separate lower assembly
    # follows the hub and telescopes inside the black seal at the bottom.
    for s in SIDES:
        x = s * 0.104
        a, b = V((x, 0.011, -0.023)), V((x, -0.53, -0.023))
        tube(a, b, 0.029, "Anodized", 28)
        for t, r, width, m in [
            (0.031, 0.031, 0.023, "alloy"),
            (0.096, 0.036, 0.045, "wire"),
            (0.284, 0.031, 0.042, "Titanium"),
            (0.405, 0.036, 0.043, "wire"),
            (0.54, 0.0296, 0.019, "rib"),
            (0.801, 0.03, 0.043, "rib"),
            (0.98, 0.033, 0.036, "wire"),
            (0.997, 0.032, 0.008, "rubber"),
        ]:
            band(a, b, t, r, width, m)
        for t in (0.092, 0.403):
            bolt(a.lerp(b, t) + X * s * 0.036, s * X, 0.009)
        bolt(a, Y, 0.014, "Anodized")
        # Machining grooves, dust wipers and preload marks.
        for i in range(15):
            band(a,b,.445+i*.0048,.02965,.0011,"Titanium")
        for i in range(5):
            band(a,b,.733+i*.011,.0295,.003,"rib")
        for j in (.062,.14,.366,.451):
            band(a,b,j,.0305,.0036,"Magnesium")
        for j in range(8):
            u=V((cos(j*tau/8),0,sin(j*tau/8)))
            bolt(a+u*.024+Y*.002,Y,.0031,"wire")
    finish("Clamp", ao=0.049)
    for s in SIDES:
        x = s * 0.104
        a, b = V((x, -0.005, -0.023)), V((x, 0.497, -0.023))
        tube(a, b, 0.023, "Spoke", 28)
        tube(a, b.lerp(a, 0.883), 0.03, "Cast", 20)
        tube((0.078 * s, 0, 0), (0.132 * s, 0, 0), 0.031, "Cast", 20)
        bolt((0.13 * s, 0, 0), X * s, 0.017)
        bolt((0.133 * s, 0.052, -0.023), X * s, 0.006)
        # Slider guards wrap around three sides of the fork channels.
        profile = [
            (-0.018, -0.061),
            (0.024, -0.061),
            (0.037, -0.046),
            (0.041, -0.01),
            (0.038, 0.014),
            (0.028, 0.021),
            (-0.009, 0.024),
            (-0.027, 0.013),
            (-0.026, 0.009),
            (0.022, 0.008),
            (0.026, -0.016),
            (0.024, -0.035),
            (0.014, -0.045),
            (-0.016, -0.055),
        ]
        shell(
            [
                [(x + s * dx * k, h, dz * k) for dx, dz in profile]
                for h, k in [
                    (0, 0.62),
                    (0.021, 0.855),
                    (0.055, 1),
                    (0.117, 1),
                    (0.207, 0.925),
                    (0.251, 0.807),
                    (0.264, 0.74),
                ]
            ],
            "MXfork",
        )
        for y in (0.053, 0.085):
            bolt((s * 0.143, y, -0.018), s * X, 0.005)
    tube((-0.124, 0, 0), (0.124, 0, 0), 0.014, "Cast")
    hose(
        [
            (-0.086, 0.079, -0.08),
            (-0.134, 0.117, -0.047),
            (-0.134, 0.162, 0.02),
            (-0.114, 0.227, 0.012),
            (-0.1, 0.239, -0.018),
        ],
        0.005,
        "rib",
    )
    finish("Sliders", ao=0.053)
    # Extruded twin swingarm with recessed insert, pivot bosses and
    # slotted adjusters. Its local length is the .533 m solver rest span.
    for s in SIDES:
        arm = [
            (0.0, 0.117, 0.022, 0.044),
            (0.048, 0.123, 0.027, 0.063),
            (0.125, 0.13, 0.024, 0.068),
            (0.226, 0.135, 0.021, 0.052),
            (0.408, 0.134, 0.017, 0.039),
            (0.493, 0.132, 0.019, 0.034),
            (0.552, 0.13, 0.02, 0.032),
        ]
        shell(
            [
                [
                    (
                        s * (x + w * shape(cos(i * tau / 16), 0.42)),
                        -y,
                        h * shape(sin(i * tau / 16), 0.42),
                    )
                    for i in range(16)
                ]
                for y, x, w, h in arm
            ],
            "Cast",
        )
        shell(
            [
                [
                    (
                        s * (x + w + 0.002 * shape(cos(i * tau / 16), 0.63)),
                        -y,
                        h * 0.64 * shape(sin(i * tau / 16), 0.63),
                    )
                    for i in range(16)
                ]
                for y, x, w, h in arm[1:-1]
            ],
            "Guide",
        )
        tube((0.093 * s, -0.533, 0), (0.15 * s, -0.533, 0), 0.031, "Titanium", 20)
        bolt((s * 0.151, -0.533, 0), s * X, 0.019)
        for t in (0.158, 0.414):
            bolt((s * 0.155, -t, -0.01), s * X, 0.005)
        for k in range(7):
            box((s * 0.152, -0.457 - 0.006 * k, 0), (0.003, 0.002, 0.026 if k % 2 else 0.016), "wire")
        tube((s * 0.13, -0.506, 0.021), (s * 0.13, -0.575, 0.021), 0.007, "wire", 6)
        bolt((s * 0.13, -0.572, 0.021), -Y, 0.008)
    # Lower rocker bell and reaction arms, winged guide around the
    # lower run of the drive chain, slotted axle adjuster plates.
    for s in SIDES:
        a = V((s * 0.044, -0.152, -0.037))
        b = V((s * 0.066, -0.036, 0.069))
        tube(a, b, 0.012, "Titanium")
        for p in (a, b):
            tube(p - X * 0.024, p + X * 0.024, 0.021, "wire")
            bolt(p + X * (0.024 * s), X * s, 0.012)
        x = s * 0.152
        for j in SIDES:
            y = -0.496 + j * 0.022
            box((x, y, 0), (0.007, 0.006, 0.05), "Titanium")
        tube((s * 0.139, -0.472, -0.02), (s * 0.139, -0.578, -0.02), 0.006, "wire", 6)
        bolt((s * 0.139, -0.573, -0.02), -Y, 0.007)
    box((0, -0.117, 0), (0.26, 0.061, 0.06), "Cast")
    tube((-0.142, 0, 0), (0.142, 0, 0), 0.031, "Titanium", 18)
    hose(
        [
            (-0.125, -0.004, -0.046),
            (-0.121, -0.134, -0.073),
            (-0.122, -0.324, -0.053),
            (-0.128, -0.455, -0.038),
            (-0.094, -0.477, -0.087),
        ],
        0.004,
    )
    finish("Arm", ao=0.075)
    tube((0, 0, 0), (0, -1, 0), 0.012, "Spoke")
    tube((0, -0.09, 0), (0, -0.634, 0), 0.026, "Anodized", 18)
    for d in (0.163, 0.204, 0.784):
        tube((0, -d, 0), (0, -d - 0.029, 0), 0.047, "wire", 24)
    pipe(
        [
            (0.041 * sin(tau * i / 18), -0.232 - 0.549 * i / 153, 0.041 * cos(tau * i / 18))
            for i in range(154)
        ],
        0.007,
        "cherry",
        9,
    )
    for d in (0.017, 0.97):
        tube((-0.064, -d, 0), (0.064, -d, 0), 0.02, "Cast", 18)
        for s in SIDES:
            bolt((0.064 * s, -d, 0), s * X, 0.012)
    finish("Monoshock", ao=0.062)


def wheels():
    # Shoulders sweep inwards towards the bead. A narrow band remains
    # available at 0.65–0.785 for the raised casing stamp. Knobs stop
    # at the physics radius and are beveled at the contact edge.
    arc = [
        (0, 0.942),
        (0.131, 0.936),
        (0.229, 0.923),
        (0.319, 0.896),
        (0.41, 0.862),
        (0.461, 0.827),
        (0.489, 0.782),
        (0.494, 0.728),
        (0.488, 0.669),
        (0.458, 0.651),
        (0.431, 0.633),
        (0.385, 0.627),
    ]
    ring_x(arc + [(-x, r) for x, r in reversed(arc[1:])], "Dirt", 144)
    for s in SIDES:
        for r in (0.646, 0.779, 0.791, 0.803):
            x = 0.484 if r > 0.78 else 0.493 if r > 0.65 else 0.457
            ring_x(
                [
                    (s * (x + dx), r + h)
                    for dx, h in [(-0.014, -0.005), (0.003, -0.003), (0.004, 0.001), (-0.014, 0.006)]
                ],
                "rubber",
                80,
            )
        for i in range(72):
            m = rot(tau * i / 72)
            tube(m @ V((s * 0.486, 0.801, -0.014)), m @ V((s * 0.444, 0.85, 0.025)), 0.006, "Dirt", 6)
    for s in SIDES:
        # Fine mould ribs on sidewalls, below the usable knobby tread.
        for j in range(122):
            m=rot(tau*j/122)
            a=m @ V((s*.497,.739,-.014))
            b=m @ V((s*.492,.774,.011))
            tube(a,b,.0027,"Dirt",5)
    finish("MXcasing", ao=0.136)
    # Machined channel, stepped hub, spoke flanges, crossed wire spokes,
    # brass nipples and valve stem. The brake and sprocket are separate.
    ring_x(
        [
            (-0.39, 0.65),
            (0.39, 0.65),
            (0.409, 0.64),
            (0.395, 0.623),
            (0.265, 0.616),
            (0.139, 0.591),
            (-0.139, 0.591),
            (-0.265, 0.616),
            (-0.395, 0.623),
            (-0.409, 0.64),
        ],
        "Rim",
        80,
    )
    tube((-0.395, 0, 0), (0.395, 0, 0), 0.084, "Anodized", 28)
    for s in SIDES:
        ring_x(
            [(s * x, r) for x, r in [(0.387, 0.645), (0.427, 0.644), (0.431, 0.632), (0.386, 0.624)]],
            "Rim",
            80,
        )
        ring_x(
            [(s * x, r) for x, r in [(0.398, 0.63), (0.419, 0.628), (0.417, 0.622), (0.389, 0.619)]],
            "Anodized",
            80,
        )
        tube((0.253 * s, 0, 0), (0.302 * s, 0, 0), 0.155, "Anodized", 40)
        tube((0.3 * s, 0, 0), (0.449 * s, 0, 0), (0.108, 0.079), "wire", 24)
        tube((0.435 * s, 0, 0), (0.599 * s, 0, 0), 0.071, "Spoke", 24)
        for i in range(18):
            m = rot(tau * (i + 0.33 * s) / 18)
            start = m @ V((s * 0.299, 0.133, 0))
            dest = rot((1 if i % 2 else -1) * 0.459) @ m @ V((s * 0.087, 0.597, 0))
            tube(start, dest, 0.0055, "Spoke", 7)
            tube(dest, dest.lerp(start, 0.118), 0.0103, "Titanium", 7)
            tube(start - X * s * 0.014, start + X * s * 0.023, 0.0095, "Spoke", 8)
        m = rot(s * 0.33)
        tube(m @ V((s * 0.022, 0.539, 0)), m @ V((s * 0.022, 0.593, 0)), 0.01, "wire")
    finish("MXspokes", ao=0.123)
    for name, count in [("Enduro", 29), ("Packed", 39)]:
        for i in range(count):
            hard = name == "Packed"
            for s in SIDES:
                for j, (x, y, w, h) in enumerate(
                    [
                        (0.102, 0.998, 0.178, 0.0),
                        (0.284, 0.963, 0.157, 0.376),
                        (0.43, 0.909, 0.135, 0.676),
                    ]
                ):
                    if j == 1 and i % 2 == 0 and not hard:
                        continue
                    m = rot(tau * (i + (0.42 if j == 1 else 0.18 * s)) / count)
                    p = m @ V((s * x, y, 0))
                    q = m @ rot(-s * h, "Z") @ rot(s * (0.286 if j == 2 else -0.192), "Y")
                    d = 0.034 if hard else 0.047
                    shell(
                        [
                            [
                                p + q @ V((dx * w * k, dy, dz * d * k))
                                for dx, dz in [
                                    (-0.5, -0.67),
                                    (-0.36, -1),
                                    (0.32, -1),
                                    (0.5, -0.7),
                                    (0.5, 0.69),
                                    (0.33, 1),
                                    (-0.36, 1),
                                    (-0.5, 0.69),
                                ]
                            ]
                            for dy, k in [(-0.099, 1.166), (-0.071, 1.099), (-0.014, 1), (-0.003, 0.8)]
                        ],
                        "Dirt",
                        False,
                    )
                    if i % 2 == 1:
                        box(p + q @ V((0, -0.002, 0)), (w * 0.48, 0.001, d * 0.128), "rubber", q)
        finish(name, ao=0.128)


spine()
plastics()
bars()
suspension()
wheels()
target = Path(__file__).resolve().parents[1] / "assets/rides/mx450.glb"
bpy.ops.export_scene.gltf(
    filepath=str(target),
    export_format="GLB",
    export_yup=True,
    export_animations=False,
    export_vertex_color="ACTIVE",
)
