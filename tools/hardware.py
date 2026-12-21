"""Slipcrest detail kit. Run blender --background --factory-startup -P tools/hardware.py.

Chassis parts use metres in the game frame (+Z forward, +X left). The axles
and running gear share meshes in local joint space. No external models or maps.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from vehicle_mesh import (
    V,
    X,
    Y,
    Z,
    bpy,
    cos,
    sin,
    tau,
    rot,
    box,
    tube,
    pipe,
    shell,
    solid,
    ring_x,
    ring_z,
    finish,
)

SIDES = (-1, 1)


def stud(at, normal, r=0.006):
    p = V(at)
    u = normal * r
    tube(p - 0.32 * u, p + 0.35 * u, 1.45 * r, "wire", 12)
    tube(p + 0.32 * u, p + 0.99 * u, r, "alloy", 6)
    tube(p + 0.98 * u, p + u, r * 0.47, "rib", 6)


def line(pts, r, mat="rubber", n=8):
    # Smooth hose with a parallel-transport section and compression fittings.
    pts = list(map(V, pts))
    curve = []
    for i, (a, b) in enumerate(zip(pts, pts[1:])):
        v = 0.5 * (b - pts[max(0, i - 1)])
        w = 0.5 * (pts[min(i + 2, len(pts) - 1)] - a)
        for j in range(4):
            t = j / 4
            curve.append(a + (b - a) * (t * t * (3 - 2 * t)) + (v * (1 - t) - w * t) * (t * (1 - t)))
    pipe(curve + [pts[-1]], r, mat, n)
    for a, b in [(pts[0], pts[1]), (pts[-1], pts[-2])]:
        d = (b - a).normalized() * min(r, (b - a).length * 0.25)
        tube(a, a + d * 1.36, r * 1.46, "wire", 6)
        tube(a + d * 1.34, a + d * 2.1, r * 1.23, "alloy", n)


def band(a, b, t, radius, metal="wire", width=0.011):
    m = V(a).lerp(V(b), t)
    d = (V(b) - V(a)).normalized() * width * 0.5
    tube(m - d, m + d, radius, metal, 24)


def weld(a, b, t, r):
    m = V(a).lerp(V(b), t)
    d = (V(b) - V(a)).normalized()
    u = d.orthogonal().normalized()
    v = d.cross(u)
    # A low, slightly scalloped cap along the circumferential seam.
    rings = []
    for k in range(48):
        q = k * tau / 48
        p = r * (u * cos(q) + v * sin(q))
        rings.append(
            [
                m + (1 + dr) * p + (0.0008 * cos(q * 16) + dz) * d
                for dr, dz in [(-0.04, -0.004), (0.036, -0.002), (0.046, 0.001), (-0.04, 0.004)]
            ]
        )
    shell(rings, "alloy", True, True)


def mx():
    # Clutch housing, sight glass, cam covers, coolant tubes, ignition and
    # ribbed head casting. Stand proud of the original castings on the MX.
    for s in SIDES:

        def p(x, y, z):
            return V((s * x, y, z))

        y, z = 0.392, -0.02
        tube(p(0.154, y, z), p(0.163, y, z), (0.082, 0.073), "wire", 36)
        tube(p(0.162, y, z), p(0.165, y, z), 0.065, "copper", 36)
        tube(p(0.165, y, z), p(0.17, y, z), (0.033, 0.026), "wire", 24)
        stud(p(0.17, y, z), X * s, 0.013)
        for k in range(12):
            a = tau * k / 12
            tube(
                p(0.165, y + 0.034 * cos(a), z + 0.034 * sin(a)),
                p(0.165, y + 0.063 * cos(a + 0.19), z + 0.063 * sin(a + 0.19)),
                0.0026,
                "wire",
                8,
            )
        tube(p(0.141, 0.37, 0.113), p(0.168, 0.37, 0.113), 0.027, "wire", 18)
        tube(p(0.168, 0.37, 0.113), p(0.17, 0.37, 0.113), 0.021, "alloy", 18)
        tube(p(0.17, 0.37, 0.113), p(0.172, 0.37, 0.113), 0.016, "rib", 18)
        tube(p(0.17, 0.37, 0.113), p(0.173, 0.37, 0.113), 0.008, "gold", 12)
        box(p(0.127, 0.561, 0.076), (0.06, 0.153, 0.158), "wire", rot(0.115))
        box(p(0.139, 0.635, 0.089), (0.067, 0.044, 0.174), "copper", rot(0.115))
        for k in range(2):
            h = 0.039 + k * 0.094
            tube(p(0.115, 0.634, h), p(0.175, 0.634, h), 0.026, "wire", 20)
            stud(p(0.175, 0.634, h), X * s, 0.012)
        for j in (-1, 1):
            a, b = p(0.166, 0.49, 0.07 + 0.056 * j), p(0.166, 0.621, 0.086 + 0.056 * j)
            tube(a, b, 0.006, "alloy")
            band(a, b, 0.8, 0.008)
        line(
            [
                p(0.174, 0.594, 0.057),
                p(0.184, 0.541, 0.047),
                p(0.177, 0.517, -0.023),
                p(0.13, 0.592, -0.125),
            ],
            0.006,
        )
        line(
            [
                p(0.14, 0.34, 0.116),
                p(0.177, 0.428, 0.119),
                p(0.179, 0.504, 0.181),
                p(0.122, 0.626, 0.238),
                p(0.106, 0.737, 0.354),
            ],
            0.014,
            n=12,
        )
        # Skid plate return, machined brake pedal and serrated footrests.
        solid(
            [
                p(0.147, 0.249, -0.186),
                p(0.147, 0.284, 0.127),
                p(0.147, 0.32, 0.243),
                p(0.147, 0.26, 0.179),
                p(0.147, 0.223, -0.13),
            ],
            -X * s * 0.028,
            "wire",
        )
        for h in (-0.082, 0.056, 0.161):
            stud(p(0.148, 0.257 + 0.126 * h, h), X * s, 0.006)
        a, b = p(0.118, 0.25, -0.172), p(0.131, 0.325, 0.252)
        for t in (0.082, 0.81, 0.917):
            weld(a, b, t, 0.021)
        box(p(0.188, 0.393, -0.156), (0.071, 0.013, 0.059), "wire")
        for k in range(5):
            box(p(0.159 + k * 0.015, 0.399, -0.156), (0.006, 0.015, 0.058), "alloy")
        tube(p(0.193, 0.369, -0.15), p(0.193, 0.33, 0.028), 0.008, "wire")
        tube(p(0.188, 0.335, 0.026), p(0.233, 0.335, 0.026), 0.013, "rib", 10)
        # Louvered radiator cores behind the shrouds and braided feed lines.
        box(p(0.117, 0.733, 0.325), (0.093, 0.235, 0.038), "rib", rot(0.19))
        for k in range(14):
            box(
                p(0.117, 0.637 + 0.014 * k, 0.327 + 0.00266 * k),
                (0.095, 0.004, 0.016),
                "wire",
                rot(0.19),
            )
        for dx in (0.083, 0.154):
            tube(p(dx, 0.622, 0.32), p(dx, 0.852, 0.364), 0.006, "alloy")
        line(
            [
                p(0.129, 0.629, 0.328),
                p(0.126, 0.586, 0.32),
                p(0.129, 0.554, 0.255),
                p(0.162, 0.576, 0.189),
            ],
            0.011,
            "rubber",
            10,
        )
        # Side-panel grommets, backstay and a rear mudguard lip.
        for h, fore in [(0.922, -0.542), (0.895, -0.356), (0.722, 0.233), (0.928, 0.333)]:
            stud(p(0.165 if fore < 0 else 0.184, h, fore), X * s)
        tube(p(0.094, 0.788, -0.33), p(0.108, 0.947, -0.813), 0.012, "wire")
        tube(p(0.096, 0.95, -0.776), p(0.058, 0.988, -1.019), 0.01, "wire")
        for h, fore in [(0.939, -0.808), (0.975, -0.965)]:
            stud(p(0.088, h, fore), X * s)
    # A formed header, slip joint and clamped, vented silencer heat shield.
    line(
        [
            (-0.096, 0.573, 0.187),
            (-0.124, 0.517, 0.286),
            (-0.181, 0.501, 0.24),
            (-0.19, 0.482, 0.091),
            (-0.178, 0.51, -0.083),
            (-0.128, 0.582, -0.236),
            (-0.12, 0.66, -0.382),
        ],
        0.023,
        "copper",
        16,
    )
    # Tension rings on the bend track the header centreline.
    for point, tangent in [
        ((-0.178, 0.51, -0.083), (-0.062, -0.100, 0.327)),
        ((-0.19, 0.482, 0.091), (-0.003, -0.009, 0.323)),
        ((-0.181, 0.501, 0.24), (0.066, 0.035, 0.195)),
    ]:
        d = V(tangent).normalized() * 0.005
        tube(V(point) - d, V(point) + d, 0.025, "wire", 28)
    a, b = V((-0.12, 0.659, -0.378)), V((-0.12, 0.78, -0.899))
    # Rolled sleeve and tapered diffuser hide the flat-sided backing
    # mesh. End rings, fastening bands and welds are separate profiles.
    spine = b - a
    tube(a, a + spine * 1.026, (0.063, 0.055), "alloy", 44)
    tube(a + spine * 0.994, a + spine * 1.083, (0.058, 0.037), "wire", 36)
    tube(a + spine * 1.07, a + spine * 1.127, (0.036, 0.035), "alloy", 32)
    tube(a + spine * 1.126, a + spine * 1.128, 0.029, "rib", 32)
    for t in (0.069, 0.31, 0.77, 0.956):
        band(a, b, t, 0.0655 - 0.008 * t, "wire", 0.018)
    for t in (0.12, 0.33, 0.8, 0.923):
        band(a, b, t, 0.0645 - 0.008 * t, "alloy", 0.009)
        weld(a, b, t + 0.015, 0.063 - 0.008 * t)
    for i in range(6):
        angle = tau * i / 6
        stud(b + V((0.039 * cos(angle), 0.039 * sin(angle), -0.014)), -Z, 0.0036)
    # Each bridge on this guard stands clear of the hot metal.
    for k in range(7):
        t = 0.32 + k * 0.066
        c = a.lerp(b, t)
        tube(c + V((-0.048, 0.046, 0.01)), c + V((-0.073, 0, -0.008)), 0.006, "wire")
        tube(c + V((-0.073, 0, -0.008)), c + V((-0.048, -0.045, -0.028)), 0.006, "wire")
    for dy in (-0.045, 0.045):
        tube(a.lerp(b, 0.3) + V((-0.048, dy, 0)), a.lerp(b, 0.78) + V((-0.048, dy, 0)), 0.006, "alloy")
    # Side access panel and slotted airbox in the triangular subframe.
    solid(
        [
            (0.117, 0.556, -0.32),
            (0.117, 0.613, -0.283),
            (0.122, 0.681, -0.391),
            (0.123, 0.687, -0.48),
            (0.112, 0.61, -0.438),
        ],
        (-0.047, 0, 0),
        "wire",
    )
    for k in range(5):
        box((0.124, 0.597 + k * 0.016, -0.338 - k * 0.02), (0.009, 0.014, 0.058), "rib", rot(0.5))
    for y, z in [(0.573, -0.325), (0.675, -0.449)]:
        stud((0.126, y, z), X, 0.006)
    # Curved rear fender flares around the plate lamp, open underneath.
    for s in SIDES:
        solid(
            [
                (s * 0.11, 0.973, -0.702),
                (s * 0.098, 1.002, -0.861),
                (s * 0.062, 1.016, -1.042),
                (s * 0.086, 0.99, -1.026),
                (s * 0.115, 0.937, -0.791),
            ],
            (-s * 0.024, 0, 0),
            "rib",
        )
    finish("MxPower", ao=0.074)

    # Steering yoke, reservoirs, clamp studs, controls and front fairing.
    for s in SIDES:

        def f(x, y, z):
            return V((x * s, y, z))

        a, b = f(0.0853, 0.626, 0.58), f(0.0853, 1.104, 0.34)
        for t in (0.31, 0.46, 0.836, 0.97):
            band(a, b, t, 0.037, "wire", 0.033)
            stud(a.lerp(b, t) + X * (s * 0.036), X * s, 0.007)
            band(a, b, t + 0.034, 0.036, "alloy", 0.006)
        for t in (0.21, 0.244):
            band(a, b, t, 0.036, "gold", 0.012)
        pipe(
            [
                f(0.243, 1.198, 0.285),
                f(0.249, 1.21, 0.318),
                f(0.341, 1.205, 0.311),
                f(0.392, 1.191, 0.278),
            ],
            0.007,
            "alloy",
            10,
        )
        box(f(0.235, 1.206, 0.286), (0.047, 0.039, 0.046), "wire")
        box(f(0.235, 1.228, 0.286), (0.051, 0.007, 0.049), "rib")
        for dx in (0.22, 0.249):
            stud(f(dx, 1.231, 0.284), Y, 0.004)
        line(
            [
                f(0.23, 1.197, 0.306),
                f(0.145, 1.263, 0.383),
                f(0.032, 1.257, 0.409),
                f(0.028, 1.104, 0.387),
                f(0.084, 0.907, 0.435),
            ],
            0.005,
        )
        line(
            [
                f(0.211, 1.191, 0.292),
                f(0.172, 1.161, 0.275),
                f(0.097, 1.112, 0.273),
                f(0.046, 1.063, 0.326),
            ],
            0.004,
        )
        for t in (0.163, 0.264):
            band(f(0.126, 1.178, 0.312), f(0.413, 1.211, 0.254), t, 0.019, "wire")
        tube(f(0.042, 1.067, 0.325), f(0.074, 1.179, 0.321), 0.021, "wire")
        tube(f(0.079, 1.184, 0.288), f(0.079, 1.199, 0.342), 0.021, "alloy")
        stud(f(0.077, 1.201, 0.31), Y, 0.008)
    box((0, 1.229, 0.31), (0.167, 0.05, 0.071), "rib")
    for i in (-1, 1):
        box((i * 0.062, 1.229, 0.31), (0.014, 0.051, 0.073), "cherry", rot(0.131, "Z"))
    finish("MxControls", 0.0016, ao=0.054)

    # Lower fork guards and brake hose. One metre between yoke and hub.
    for s in SIDES:
        x = s * 0.092
        tube((x, -1, 0), (x, -0.23, 0), 0.018, "alloy", 18)
        for j in (0.35, 0.388):
            tube((x, -j, 0), (x, -j - 0.018, 0), 0.026, "wire", 20)
        # Open fork guard wraps only the leading and outside edge of the leg.
        loop = [
            (x - 0.017, -0.95, -0.018),
            (x + 0.015, -0.95, -0.026),
            (x + 0.018, -0.454, -0.026),
            (x - 0.009, -0.372, -0.019),
        ]
        solid(loop, (0, 0, 0.008), "cowl")
        tube((x, -0.99, 0), (x, -0.933, 0), 0.027, "wire", 16)
        stud((x * 1.2, -0.975, 0.002), X * s, 0.009)
    # The local right vector is mirrored by the front-facing fork transform.
    line(
        [
            (0.094, 0, 0),
            (0.126, -0.17, -0.014),
            (0.123, -0.55, -0.018),
            (0.126, -0.733, 0.035),
            (0.113, -0.837, 0.084),
            (0.085, -0.903, 0.092),
        ],
        0.005,
        n=10,
    )
    for y in (0.18, 0.54):
        tube((0.121, -y, -0.019), (0.091, -y, 0), 0.008, "wire")
    finish("ForkGuard", ao=0.047)

    # Hollow forged swingarm overlays and a brake pipe carried with the hub.
    # -Y is along the arm, -Z up. Actual length follows the suspension.
    for s in SIDES:
        x = 0.148 * s
        points = [
            (x, -0.018, -0.043),
            (x, -0.167, -0.057),
            (x, -0.495, -0.027),
            (x, -0.542, -0.019),
            (x, -0.535, 0.017),
            (x, -0.108, 0.039),
            (x, -0.025, 0.022),
        ]
        solid(points, (-s * 0.028, 0, 0), "wire")
        for h in (-0.021, 0.017):
            pipe([(x, -0.013, h), (x, -0.215, h * 1.28), (x, -0.44, h * 0.62)], 0.006, "alloy")
        tube((x, -0.076, -0.006), (x, -0.387, -0.006), 0.007, "rib")
        for span in (0.029, 0.514):
            stud((x, -span, 0), X * s, 0.017)
        box((x, -0.465, 0.0), (0.009, 0.092, 0.038), "alloy")
        for j in range(6):
            box((x * 1.04, -0.434 - j * 0.008, 0.0), (0.004, 0.002, 0.022), "wire")
    line(
        [
            (-0.08, 0, -0.043),
            (-0.15, -0.123, -0.076),
            (-0.149, -0.321, -0.055),
            (-0.11, -0.429, -0.093),
            (-0.097, -0.459, -0.102),
        ],
        0.005,
    )
    for span in (0.141, 0.29):
        tube((-0.149, -span, -0.04), (-0.149, -span, -0.069), 0.009, "wire")
    finish("ArmGuard", 0.0017, ao=0.064)


# Hand-drawn condensed block lettering. Wrap each glyph onto the outer
# sidewall so even a shallow chase angle shows relief on the casing.
GLYPHS = {
    "S": [
        (0, 1),
        (0, 3.6),
        (0.6, 4.2),
        (3.8, 4.2),
        (3.8, 5.9),
        (0, 5.9),
        (0, 7),
        (4.3, 7),
        (5, 6.3),
        (5, 3.8),
        (4.3, 3.1),
        (1.2, 3.1),
        (1.2, 1.1),
        (5, 1.1),
        (5, 0),
        (0.7, 0),
    ],
    "L": [(0, 0), (0, 7), (1.4, 7), (1.4, 1.2), (5, 1.2), (5, 0)],
    "I": [
        (0, 0),
        (0, 1.1),
        (1.8, 1.1),
        (1.8, 5.9),
        (0, 5.9),
        (0, 7),
        (5, 7),
        (5, 5.9),
        (3.2, 5.9),
        (3.2, 1.1),
        (5, 1.1),
        (5, 0),
    ],
    "P": [
        (0, 0),
        (0, 7),
        (4.1, 7),
        (5, 6.1),
        (5, 3.4),
        (4.1, 2.6),
        (1.9, 2.6),
        (1.9, 3.8),
        (3.7, 3.8),
        (3.7, 5.8),
        (1.3, 5.8),
        (1.3, 0),
    ],
    "C": [
        (0, 0.7),
        (0, 6.3),
        (0.7, 7),
        (5, 7),
        (5, 5.8),
        (1.4, 5.8),
        (1.4, 1.2),
        (5, 1.2),
        (5, 0),
        (0.7, 0),
    ],
    "R": [
        (0, 0),
        (0, 7),
        (4.2, 7),
        (5, 6.2),
        (5, 4),
        (4, 3.1),
        (5, 0),
        (3.6, 0),
        (2.3, 3.2),
        (1.9, 3.2),
        (1.9, 4.2),
        (3.7, 4.2),
        (3.7, 5.8),
        (1.3, 5.8),
        (1.3, 0),
    ],
    "E": [
        (0, 0),
        (0, 7),
        (5, 7),
        (5, 5.8),
        (1.3, 5.8),
        (1.3, 4.2),
        (4.6, 4.2),
        (4.6, 3.1),
        (1.3, 3.1),
        (1.3, 1.2),
        (5, 1.2),
        (5, 0),
    ],
    "T": [(1.8, 0), (1.8, 5.8), (0, 5.8), (0, 7), (5, 7), (5, 5.8), (3.2, 5.8), (3.2, 0)],
}


def wheels():
    for side in SIDES:
        for j in range(4):
            center = (j + 0.5) * tau / 4
            if j % 2:
                for k in range(5):
                    a = center + (k - 2) * 0.126
                    outline = []
                    for dx, dy in [
                        (-0.036, 0.672),
                        (0.016, 0.721),
                        (-0.036, 0.778),
                        (0.012, 0.778),
                        (0.071, 0.721),
                        (0.012, 0.672),
                    ]:
                        outline.append(rot(a + side * dx) @ V((side * 0.50, dy, 0)))
                    solid(outline, -X * side * 0.026, "rib")
            else:
                for k, letter in enumerate("SLIPCREST"):
                    face = []
                    for dx, dy in GLYPHS[letter]:
                        if letter == "S":
                            dx = 5 - dx
                        theta = center - side * (6 * k + dx + 0.15 * (dy - 3.5) - 26.5) * 0.0163
                        face.append(rot(theta) @ V((side * 0.501, 0.671 + 0.0127 * dy, 0)))
                    solid(face, -X * side * 0.024, "woven")
        ring_x(
            [(side * x, r) for x, r in [(0.475, 0.649), (0.495, 0.654), (0.496, 0.662), (0.47, 0.666)]],
            "rib",
            72,
        )
        # Molded serrations from the shoulder towards the sidewall.
        for k in range(28):
            a = k * tau / 28
            outline = [
                rot(a + 0.015 * offset) @ V((side * x, r, 0))
                for offset, x, r in [
                    (-2, 0.488, 0.775),
                    (1, 0.49, 0.775),
                    (5, 0.442, 0.849),
                    (2, 0.44, 0.849),
                ]
            ]
            solid(outline, -X * side * 0.029, "rubber")
    finish("CasingStamp", ao=0.022)
    # Vented brake bell sits just inside the spoke basket. Brake pads and
    # hose bosses follow the upright, not the rotation of the ventilated disc.
    ring_x([(-0.046, 0.35), (0.046, 0.35), (0.046, 0.193), (-0.046, 0.193)], "wire", 40)
    for side in SIDES:
        ring_x(
            [(side * x, r) for x, r in [(0.028, 0.363), (0.049, 0.363), (0.052, 0.246), (0.027, 0.246)]],
            "alloy",
            48,
        )
        for k in range(27):
            m = rot(k * tau / 27)
            r = 0.285 + (k % 3) * 0.026
            tube(m @ V((side * 0.048, r, 0)), m @ V((side * 0.054, r, 0)), 0.015, "rib", 6)
        for k in range(8):
            m = rot(k * tau / 8)
            tube(m @ V((side * 0.021, 0.131, 0)), m @ V((side * 0.022, 0.224, 0.052)), 0.036, "wire", 8)
            tube(m @ V((side * 0.033, 0.224, 0)), m @ V((side * 0.055, 0.224, 0)), 0.018, "gold", 6)
    finish("VentedRotor", ao=0.11)
    m = rot(0.93)
    for s in SIDES:
        box(m @ V((s * 0.093, 0.303, 0)), (0.066, 0.099, 0.203), "cherry", m)
        for k in SIDES:
            tube(
                m @ V((s * 0.104, 0.316, k * 0.057)),
                m @ V((s * 0.135, 0.316, k * 0.057)),
                0.034,
                "wire",
                10,
            )
    box(m @ V((0, 0.367, 0)), (0.205, 0.025, 0.169), "wire", m)
    finish("BrakeSaddle", 0.007, ao=0.07)

    # Telescoping half-shafts. Cuff, ridged CV gaiter and two crimp bands.
    tube((0, 0, 0), (0, -1, 0), 0.018, "wire", 12)
    for y, sign in [(0, -1), (-0.9, 1)]:
        for k in range(5):
            u = y + (0.006 + 0.039 * k) * sign
            r = 0.046 - 0.004 * k
            tube((0, u, 0), (0, u + 0.021 * sign, 0), (r * 0.81, r), "rubber", 12)
            tube((0, u + 0.021 * sign, 0), (0, u + 0.039 * sign, 0), (r, r * 0.81), "rubber", 12)
        for k, r in [(0, 0.04), (0.198, 0.026)]:
            tube((0, y + k * sign, 0), (0, y + (k + 0.021) * sign, 0), r, "alloy", 14)
    finish("HalfShaft", ao=0.052)

    # Twin-rate collar, bump stop, oil bypass and braided reservoir hose
    # share the local frame of the moving spring so replay records one joint.
    for y in (0.082, 0.104, 0.129):
        tube((0, -y, 0), (0, -y - 0.012, 0), 0.033, "wire", 16)
    for y in (0.81, 0.835, 0.86):
        tube((0, -y, 0), (0, -y - 0.018, 0), 0.026, "rubber", 16)
    tube((0.081, -0.066, 0), (0.081, -0.366, 0), 0.03, "gold", 16)
    for y in (0.056, 0.108, 0.227, 0.341):
        tube((0.081, -y, 0), (0.081, -y - 0.024, 0), 0.032, "wire", 16)
    for y in (0.109, 0.224):
        tube((0.017, -y, 0), (0.076, -y, 0), 0.012, "wire", 8)
    line(
        [
            (0.081, -0.363, 0),
            (0.078, -0.412, 0.052),
            (0.051, -0.341, 0.073),
            (0.042, -0.139, 0.071),
            (0.025, -0.069, 0.035),
            (0, -0.08, 0.011),
        ],
        0.006,
    )
    finish("Damper", ao=0.043)


def guard(x, y, z, r, with_blades=False):
    ring_z(x, y, z, r, r * 0.057, "wire", 32)
    c = V((x, y, z))
    for k in range(6):
        m = rot(tau * k / 6, "Z")
        tube(c - m @ V((0, 0, 0.021)), c + m @ (Y * r), r * 0.026, "alloy", 7)
        if with_blades:
            m = m @ rot(0.19, "Z")
            box(c + m @ V((0, r * 0.51, 0.014)), (r * 0.29, r * 0.84, 0.008), "wire", m @ rot(0.32, "Y"))
    for k in range(1, 4):
        ring_z(x, y, z - 0.003, r * 0.238 * k, 0.0028, "rib", 24)
    tube(c + Z * 0.023, c - Z * 0.021, r * 0.185, "wire", 16)
    stud(c - Z * 0.021, -Z, r * 0.097)


def shield(x, y, z, r):
    # Rolled perforated sleeve. A black liner is visible through the slots.
    section = [(0, -0.018), (0.18, -0.024), (0.224, 0.018), (-0.038, 0.011)]
    for k in range(16):
        q = tau * k / 16
        pts = [(x + r * cos(q + t), y + r * sin(q + t), z + u) for t, u in section]
        solid(pts, (-0.003 * cos(q), -0.003 * sin(q), 0), "alloy")
    for dz in (-0.027, 0.024):
        ring_z(x, y, z + dz, r, 0.004, "wire", 32)


def d_link(x, y, z, size):
    a = V((x, y, z))

    def p(u, v, w):
        return a + size * V((u, v, w))

    box(a + Z * size * 0.5, (size * 0.89, size * 1.4, size * 2.3), "wire")
    tube(p(-0.99, 0, 0), p(1, 0, 0), size * 0.195, "alloy", 10)
    pipe(
        [
            p(-0.62, 0, 0),
            p(-0.64, -0.94, -0.22),
            p(-0.43, -1.31, -0.35),
            p(0, -1.48, -0.46),
            p(0.43, -1.31, -0.35),
            p(0.64, -0.94, -0.22),
            p(0.62, 0, 0),
        ],
        size * 0.177,
        "cherry",
        10,
    )
    stud(p(0, 0.41, -0.662), -Z, size * 0.185)


def canister(a, b, r):
    a, b = V(a), V(b)
    tube(a, b, r, "wire", 24)
    for t in (0.04, 0.91):
        band(a, b, t, r * 1.035, "alloy", 0.021)
    for t in (0.27, 0.7):
        band(a, b, t, r * 1.046, "rib", 0.029)
    tube(b, b + (b - a) * 0.06, (r, 0.66 * r), "alloy", 20)
    tube(b + (b - a) * 0.06, b + (b - a) * 0.08, 0.49 * r, "gold", 10)


def utility():
    for s in SIDES:

        def p(x, y, z):
            return V((x * s, y, z))

        # Reinforced roll straps, corner crown, eyelets and tail tube rack.
        for v in (0.163, 0.285):
            band(p(0, 1.051, -0.66), p(0.354, 1.051, -0.66), v / 0.354, 0.116, "woven", 0.019)
        a, b = p(0.361, 1.051, -0.66), p(0.375, 1.051, -0.66)
        tube(a, b, 0.061, "wire", 18)
        stud(b, X * s, 0.019)
        pipe(
            [p(0.493, 0.81, -0.798), p(0.493, 0.911, -0.88), p(0.329, 0.937, -0.9), p(0.0, 0.937, -0.9)],
            0.014,
            "wire",
            12,
        )
        for x in (0.147, 0.304, 0.443):
            tube(p(x, 0.94, -0.89), p(x, 0.914, -0.656), 0.013, "alloy")
        line(
            [
                p(0.141, 1.159, -0.677),
                p(0.166, 1.116, -0.778),
                p(0.227, 0.953, -0.887),
                p(0.327, 0.904, -0.837),
            ],
            0.009,
            "cherry",
        )
        for dx in (0.352, 0.45, 0.544):
            stud(p(dx, 0.584, -0.935), -Z, 0.009)
        for dx in (0.277, 0.44):
            stud(p(dx, 0.722, -0.978), -Z, 0.006)
        d_link(0.161 * s, 0.495, -1.043, 0.046)
        # Transaxle output cooling, stamped half-moon guard, routed oil feed.
        line(
            [
                p(0.136, 0.376, -0.547),
                p(0.197, 0.436, -0.721),
                p(0.206, 0.473, -0.843),
                p(0.207, 0.592, -0.858),
                p(0.147, 0.586, -0.961),
            ],
            0.015,
        )
        tube(p(0.188, 0.365, -0.552), p(0.178, 0.508, -0.973), 0.019, "wire")
        tube(p(0.128, 0.32, -0.521), p(0.109, 0.315, -0.795), 0.021, "alloy")
        for dx in (0.218, 0.269):
            tube(p(dx, 0.342, -0.811), p(dx, 0.714, -0.734), 0.016, "wire")
    a, b = (-0.214, 0.619, -0.579), (-0.228, 0.653, -1.031)
    tube(a, b, 0.059, "wire", 24)
    shield(-0.226, 0.651, -0.983, 0.061)
    tube(b, (-0.228, 0.653, -1.074), 0.039, "alloy", 20)
    tube(b, (-0.228, 0.653, -1.075), 0.033, "rib", 20)
    # Loop the winch cable across the rollers on the nose.
    pipe(
        [
            (-0.117, 0.529, 1.115),
            (-0.083, 0.494, 1.146),
            (0, 0.47, 1.158),
            (0.083, 0.494, 1.146),
            (0.117, 0.529, 1.115),
        ],
        0.011,
        "cherry",
    )
    finish("AtvKit", ao=0.081)


def twin():
    for s in SIDES:

        def p(x, y, z):
            return V((x * s, y, z))

        pipe(
            [
                p(0.105, 0.485, -0.55),
                p(0.188, 0.531, -0.814),
                p(0.253, 0.638, -0.909),
                p(0.283, 0.646, -0.911),
            ],
            0.016,
            "wire",
        )
        tube(p(0.117, 0.317, -0.61), p(0.106, 0.492, -0.729), 0.018, "wire")
        for k in range(4):
            t = 0.327 + 0.051 * k
            tube(p(0.081, t, -0.644), p(0.123, t, -0.646), 0.018, "gold", 8)
        line(
            [
                p(0.225, 0.55, -0.741),
                p(0.28, 0.552, -0.612),
                p(0.271, 0.587, -0.497),
                p(0.208, 0.557, -0.467),
            ],
            0.009,
        )
        shield(s * 0.184, 0.692, -0.89, 0.057)
        stud(p(0.185, 0.626, -1.021), -Z, 0.009)
        # Rear number plates on alloy brackets, reinforcing forward bash rails.
        box(p(0.319, 0.768, -0.845), (0.154, 0.067, 0.013), "rib", rot(0.085))
        for i in range(4):
            box(p(0.27 + i * 0.032, 0.769, -0.855), (0.018, 0.038, 0.007), "lagoon", rot(0.28, "Z"))
        for dx in (0.269, 0.375):
            stud(p(dx, 0.778, -0.858), -Z, 0.006)
        tube(p(0.181, 0.39, 0.774), p(0.179, 0.546, 0.905), 0.013, "wire")
        stud(p(0.202, 0.557, 0.911), Z, 0.011)
    d_link(0, 0.409, -0.752, 0.043)
    finish("TwinKit", ao=0.077)


def rail():
    for s in SIDES:

        def p(x, y, z):
            return V((x * s, y, z))

        # Intake stacks, polished velocity rings and heat sleeving.
        for j in range(3):
            z = -0.971 - 0.117 * j
            a, b = p(0.122, 0.856, z), p(0.149, 0.957, z - 0.016)
            tube(a, b, (0.045, 0.032), "wire", 20)
            tube(b, p(0.157, 0.987, z - 0.02), (0.031, 0.053), "copper", 24)
            tube(p(0.157, 0.987, z - 0.02), p(0.159, 0.994, z - 0.021), 0.053, "alloy", 24)
            tube(p(0.157, 0.987, z - 0.02), p(0.16, 0.996, z - 0.021), 0.043, "rib", 24)
        for j in range(4):
            z = -0.917 - 0.108 * j
            line(
                [
                    p(0.13, 0.688, z),
                    p(0.186, 0.747, z),
                    p(0.209, 0.744, z - 0.029),
                    p(0.21, 0.679, z - 0.034),
                ],
                0.006,
                "cherry",
            )
        shield(0.248 * s, 0.876, -1.452, 0.059)
        # Curved high-pressure cooler circuit and remote canisters.
        canister(p(0.342, 0.543, -1.21), p(0.35, 0.872, -1.282), 0.045)
        line(
            [
                p(0.35, 0.892, -1.28),
                p(0.331, 0.97, -1.219),
                p(0.344, 0.96, -0.923),
                p(0.308, 0.962, -0.728),
                p(0.245, 0.977, -0.662),
            ],
            0.012,
        )
        line(
            [
                p(0.346, 0.59, -1.283),
                p(0.256, 0.538, -1.397),
                p(0.212, 0.551, -1.398),
                p(0.107, 0.604, -1.309),
            ],
            0.011,
            "copper",
        )
        pipe(
            [
                p(0.305, 0.42, -1.473),
                p(0.397, 0.643, -1.397),
                p(0.381, 0.79, -1.371),
                p(0.269, 0.796, -1.368),
            ],
            0.018,
            "wire",
        )
        guard(0.132 * s, 0.961, -0.77, 0.116, True)
        for j in range(4):
            stud(p(0.072 + 0.083 * j, 0.419, -1.482), -Z, 0.01)
        # Roof support gussets and a cargo net behind the bucket.
        for k in range(4):
            tube(p(0.318, 1.304 + 0.058 * k, -0.388), p(0, 1.308 + 0.06 * k, -0.418), 0.006, "woven", 8)
        for k in range(3):
            tube(
                p(0.059 + k * 0.093, 1.305, -0.391),
                p(0.063 + k * 0.093, 1.551, -0.401),
                0.007,
                "wire",
                8,
            )
    # Machined differential cover, retaining lip and drain
    ring_z(0, 0.557, -1.426, 0.115, 0.012, "wire")
    tube((0, 0.557, -1.41), (0, 0.557, -1.438), 0.066, "alloy", 24)
    stud((0, 0.557, -1.438), -Z, 0.024)
    finish("RailKit", ao=0.1)


def utv():
    # Spiral compressor housing with a neck, wastegate actuator, intercooler
    # pipes and stepped coupling bands. Centered inside the rear crash cage.
    c = V((0, 0.817, -1.536))
    centers = []
    for k in range(24):
        a = k * 0.244
        r = 0.067 + k * 0.0015
        centers.append(c + V((sin(a) * r, cos(a) * r, 0)))
    pipe(centers, [0.019 + 0.00088 * k for k in range(24)], "alloy", 16)
    line(
        [
            centers[-1],
            V((-0.174, 0.942, -1.489)),
            V((-0.234, 0.963, -1.438)),
            V((-0.235, 1.035, -1.375)),
        ],
        0.036,
        "wire",
        14,
    )
    canister((-0.172, 0.792, -1.386), (-0.19, 0.886, -1.507), 0.041)
    line(
        [
            (-0.185, 0.883, -1.507),
            (-0.207, 0.887, -1.53),
            (-0.196, 0.798, -1.561),
            (-0.11, 0.754, -1.548),
        ],
        0.009,
        "copper",
    )
    for s in SIDES:

        def p(x, y, z):
            return V((x * s, y, z))

        guard(s * 0.178, 1.154, -1.49, 0.116)
        line(
            [
                p(0.287, 0.795, -1.15),
                p(0.263, 0.918, -1.348),
                p(0.287, 0.964, -1.406),
                p(0.367, 0.981, -1.427),
                p(0.396, 1.129, -1.403),
            ],
            0.024,
            "rubber",
            12,
        )
        a, b = p(0.444, 0.702, -1.204), p(0.426, 0.98, -1.365)
        canister(a, b, 0.041)
        line(
            [b, p(0.391, 1.104, -1.169), p(0.423, 1.128, -1.015), p(0.471, 1.066, -1.012)],
            0.009,
            "copper",
        )
        shield(s * 0.331, 0.704, -1.568, 0.072)
        for i in range(4):
            stud(p(0.461 + 0.056 * i, 1.19, -1.462 + i * 0.015), -Z, 0.009)
        # Vented quarter-panel mesh between the cage pillars.
        for i in range(4):
            x = 0.112 + 0.134 * i
            pipe([p(x, 1.259, -0.595), p(x, 1.476, -0.525), p(x, 1.724, -0.438)], 0.009, "wire")
        for i in range(3):
            tube(
                p(0, 1.367 + 0.125 * i, -0.561 + i * 0.041),
                p(0.569, 1.367 + 0.125 * i, -0.561 + i * 0.041),
                0.007,
                "woven",
            )
        tube(p(0.342, 1.689, -0.443), p(0.516, 1.489, -0.541), 0.014, "scarlet")
        # Roof corner pads and a slim high brake light.
        box(p(0.439, 1.783, -0.644), (0.285, 0.046, 0.059), "rib")
        for j in range(7):
            box(p(0.328 + 0.037 * j, 1.783, -0.676), (0.03, 0.029, 0.011), "stop")
        d_link(0.29 * s, 0.511, -1.666, 0.056)
        tube(p(0.112, 1.262, -0.595), p(0.566, 1.262, -0.595), 0.013, "wire")
        tube(p(0.12, 1.717, -0.428), p(0.532, 1.717, -0.428), 0.013, "wire")
    finish("TurboKit", ao=0.096)


def truck():
    for s in SIDES:

        def p(x, y, z):
            return V((x * s, y, z))

        guard(s * 0.236, 1.354, -1.056, 0.139)
        shield(0.533 * s, 0.804, -2.259, 0.087)
        d_link(0.248 * s, 0.629, -2.326, 0.067)
        # Fill neck, quarter panel fasteners and braided remote oil lines.
        for j in range(2):
            z = -1.67 + 0.196 * j
            line(
                [
                    p(0.573, 1.356, z),
                    p(0.541, 1.431, z + 0.021),
                    p(0.488, 1.411, z + 0.127),
                    p(0.498, 1.264, z + 0.155),
                    p(0.579, 1.212, z + 0.188),
                ],
                0.017,
            )
        line(
            [
                p(0.623, 1.131, -2.071),
                p(0.691, 1.316, -2.038),
                p(0.663, 1.33, -1.794),
                p(0.596, 1.172, -1.756),
            ],
            0.019,
            "rubber",
        )
        for j in range(5):
            stud(p(0.743 + 0.061 * j, 0.824, -2.336), -Z, 0.01)
        a, b = p(0.48, 0.602, -2.265), p(0.474, 1.168, -2.203)
        tube(a, b, 0.027, "wire")
        for t in (0.118, 0.897):
            weld(a, b, t, 0.027)
        # Nylon tie-downs follow the shoulders of the spare to the clevises.
        for side in SIDES:
            centers = [
                p(0.477, 1.128, -1.671 + side * 0.442),
                p(0.365, 1.402, -1.671 + side * 0.327),
                p(0.282, 1.471, -1.671 + side * 0.252),
                p(0.013, 1.503, -1.672 + side * 0.014),
            ]
            right = V((s * 0.015, 0, -side * 0.017))
            shell(
                [
                    [pt - right, pt + right, pt + right + Y * 0.009, pt - right + Y * 0.009]
                    for pt in centers
                ],
                "amber",
                False,
            )
            mid = centers[0].lerp(centers[1], 0.57)
            tube(mid - right * 1.4, mid + right * 1.4, 0.022, "alloy")
        # Cylindrical bezel texture and ribs above the three brake modules.
        box(p(0.86, 1.217, -2.326), (0.365, 0.026, 0.026), "rib")
        for j in range(4):
            stud(p(0.734 + 0.082 * j, 1.217, -2.341), -Z, 0.007)
        # Stainless wear plates under the tail and dual safety catches.
        for j in range(4):
            tube(p(0.19, 0.781 + j * 0.04, -2.278), p(0.459, 0.781 + j * 0.04, -2.278), 0.009, "wire")
        tube(p(0.473, 0.837, -2.255), p(0.588, 1.124, -2.196), 0.023, "alloy")
        box(p(0.359, 0.941, -2.28), (0.117, 0.124, 0.033), "wire", rot(0.052 * s, "Z"))
        tube(p(0.359, 0.94, -2.294), p(0.359, 0.94, -2.312), 0.044, "alloy", 24)
        tube(p(0.359, 0.94, -2.312), p(0.359, 0.94, -2.321), 0.031, "rib", 18)
        stud(p(0.359, 0.94, -2.321), -Z, 0.016)
        tube(p(0.587, 1.11, -2.154), p(0.597, 1.28, -2.131), 0.028, "alloy")
        for k in range(3):
            stud(p(0.737 + 0.092 * k, 0.606, -2.335), -Z, 0.01)
    stud((0, 1.518, -1.673), Y, 0.035)
    finish("TruckKit", ao=0.108)


mx()
wheels()
utility()
twin()
rail()
utv()
truck()
target = Path(__file__).resolve().parents[1] / "assets/rides/hardware.glb"
bpy.ops.export_scene.gltf(
    filepath=str(target),
    export_format="GLB",
    export_yup=True,
    export_animations=False,
    export_vertex_color="ACTIVE",
)
