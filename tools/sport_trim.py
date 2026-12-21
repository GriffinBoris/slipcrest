"""Workshop geometry in metres, with UV-cut printed panels.

Imported by motorsport.py. Every panel is a closed, formed shell with a
separate rubber return. Mirrored parts have their own readable cut of vinyl.
"""

from math import sin, cos, pi, tau
from sport_print import RECT
from vehicle_mesh import (
    V,
    X,
    Y,
    Z,
    bpy,
    rot,
    tube,
    pipe,
    box,
    solid,
    shell,
    section,
    ring_z,
    ring_x,
    finish,
    materials,
    loop,
    face,
)

SIDES = (-1, 1)
for key, tint in (
    ("PrintRail", "ffad09"),
    ("PrintTwin", "008ea1"),
    ("PrintAtv", "25675d"),
    ("Bakelite", "10151a"),
    ("Bronze", "ae7944"),
    ("Khaki", "80725b"),
    ("Cargo", "41453a"),
):
    m = materials["rib"].copy()
    m.name = key
    bs = m.node_tree.nodes.get("Principled BSDF").inputs
    bs["Base Color"].default_value = tuple((int(tint[i : i + 2], 16) / 255) ** 2.2 for i in (0, 2, 4)) + (
        1.0,
    )
    bs["Roughness"].default_value = 0.29 if key.startswith("Print") else 0.38 if key == "Bronze" else 0.62
    bs["Metallic"].default_value = 0.73 if key == "Bronze" else 0.066
    materials[key] = m


class Trim:
    def __init__(self, ink):
        self.ink = ink
        self.uv = {}

    def patch(self, name, rows, thickness, smooth=True, backing="rib"):
        # Lay the front on a sampled sheet. Fold the unprinted perimeter
        # back into bodywork, without stretching letters around the edges.
        x, y, w, h = RECT[name]
        n = len(rows[0])
        # Use arc length through the centreline, avoiding stretched type
        # at closely spaced stations on the hood and roof kick.
        stations = [0.0]
        for a, b in zip(rows, rows[1:]):
            stations.append(stations[-1] + sum((V(va) - V(vb)).length for va, vb in zip(a, b)) / n)
        layers = []
        for start, mat in [(V((0, 0, 0)), self.ink), (V(thickness), backing)]:
            grid = []
            for j, row in enumerate(rows):
                assert len(row) == n
                ids = loop([V(pt) + start for pt in row])
                if mat == self.ink:
                    for i, vert in enumerate(ids):
                        self.uv[vert] = (
                            (x + 5 + (w - 10) * i / (n - 1)) / 2048.0,
                            1.0 - (y + 5 + (h - 10) * stations[j] / stations[-1]) / 2048.0,
                        )
                grid.append(ids)
                if j:
                    for i in range(1, n):
                        face([grid[j - 1][i - 1], grid[j - 1][i], ids[i], ids[i - 1]], mat, smooth)
            layers.append(
                grid[0] + [r[-1] for r in grid[1:]] + grid[-1][-2::-1] + [r[0] for r in grid[-2:0:-1]]
            )
        top, bottom = layers
        for i in range(len(top)):
            face([top[i - 1], top[i], bottom[i], bottom[i - 1]], backing)

    def badge(self, name, center, right, down, thick=0.003):
        c, r, d = V(center), V(right) * 0.5, V(down) * 0.5
        self.patch(
            name,
            [[c + u * r + v * d for u in SIDES] for v in SIDES],
            r.cross(d).normalized() * thick,
            False,
        )

    def finish(self, name, reach=0.115):
        # The non-beveled path preserves topology and indices. Apply UVs per
        # corner after recalculating winding and baking cavity occlusion.
        finish(name, ao=reach)
        mesh = bpy.data.objects[name].data
        uv = mesh.uv_layers.new(name="Cut", do_init=False)
        for poly in mesh.polygons:
            if mesh.materials[poly.material_index].name == self.ink:
                for idx in poly.loop_indices:
                    uv.data[idx].uv = self.uv[mesh.loops[idx].vertex_index]


def fastener(p, axis, radius=0.009):
    p = V(p)
    a = V(axis).normalized() * radius
    tube(p - a * 0.33, p + a * 0.18, radius * 1.47, "wire", 10)
    tube(p + a * 0.12, p + a * 0.72, radius, "alloy", 6)


def case(center, size, mat, power=0.26):
    """Rounded shell with a moulded corner roll and flat centre section."""
    x, y, z = center
    w, h, d = V(size) * 0.5
    rad = min(w, h, d) * 0.18
    steps = [(0, 1), (0.28, 0.32), (1, 0)]
    profile = [
        (z + s * (d - t * rad), y, w - rad * b, h - rad * b, x)
        for s in SIDES
        for t, b in (steps if s < 0 else reversed(steps))
    ]
    section(profile, mat, power, 24)


def rod(a, b, r, mat, n=12):
    # Flexible conduit with short compression ferrules at each end.
    a, b = V(a), V(b)
    tube(a, b, r, mat, n)
    for lo, hi in ((0.018, 0.074), (0.928, 0.983)):
        tube(a.lerp(b, lo), a.lerp(b, hi), 1.24 * r, "wire", 8)


def utility():
    skin = Trim("PrintAtv")
    # A double-lip, sealed tool chest bolted to the front rack.
    case((0, 0.941, 0.731), (0.68, 0.137, 0.326), "Cargo")
    case((0, 1.011, 0.731), (0.704, 0.036, 0.343), "Bakelite")
    case((0, 1.043, 0.732), (0.696, 0.05, 0.336), "Cargo")
    case((0, 1.066, 0.732), (0.335, 0.017, 0.278), "rib")
    skin.badge("case", (0, 1.077, 0.731), (-0.287, 0, 0), (0, 0, -0.174))
    skin.badge("back", (0, 0.951, 0.899), (0.343, 0, 0), (0, -0.063, 0))
    # Pressed reinforcement ribs on the lid flange.
    for s in SIDES:
        for i in range(5):
            z = 0.612 + i * 0.054
            box((s * 0.338, 0.953, z), (0.024, 0.094, 0.024), "Cargo", rot(0.12))
        # These close the space behind the steel handle plates and retain
        # the top strap around the cylindrical tool roll.
        for z in [-0.543, -0.777]:
            box((s * 0.227, 1.154, z), (0.041, 0.044, 0.027), "rib", rot(0.145))
            fastener((s * 0.227, 1.184, z), Y, 0.008)
    # Weather pack flaps and a sheathed tool along the exposed rear crossbar.
    case((0, 1.025, -0.863), (0.395, 0.163, 0.143), "Khaki", 0.39)
    case((0, 1.068, -0.874), (0.406, 0.099, 0.147), "Cargo", 0.32)
    box((0, 1.026, -0.948), (0.403, 0.081, 0.013), "Cargo")
    skin.badge("label", (0, 1.028, -0.956), (-0.187, 0, 0), (0, -0.046, 0))
    case((0, 0.866, -0.959), (0.59, 0.117, 0.048), "Bakelite")
    skin.badge("back", (0, 0.864, -0.985), (-0.50, 0, 0), (0, -0.089, 0))
    # Fairlead, rollers and a forged shackle on the winch.
    for h in [0.478, 0.553]:
        rod((-0.141, h, 1.135), (0.141, h, 1.135), 0.012, "alloy")
    for s in SIDES:

        def p(x, y, z):
            return (s * x, y, z)

        # Seal edges, quick latches, grip ribs, mounting hardware.
        for x in [0.198, 0.246, 0.294]:
            case(p(x, 1.068, 0.732), (0.026, 0.018, 0.29), "Cargo")
        for x in [0.236, 0.313]:
            tube(p(x, 0.824, 0.799), p(x, 0.897, 0.799), 0.013, "wire")
            tube(p(x, 0.824, 0.659), p(x, 0.897, 0.659), 0.013, "wire")
        for z in [0.557, 0.905]:
            box(p(0.237, 0.982, z), (0.061, 0.105, 0.019), "rib")
            box(p(0.237, 0.993, z), (0.048, 0.054, 0.031), "wire")
            box(p(0.237, 0.976, z + 0.018), (0.033, 0.039, 0.015), "Bronze")
            tube(p(0.202, 0.999, z + 0.012), p(0.272, 0.999, z + 0.012), 0.008, "alloy")
        # Rear roll restraints and metal buckles reach down to the rack.
        for x in [0.133, 0.164]:
            pipe(
                [
                    p(x, 0.936, -0.896),
                    p(x, 0.957, -0.953),
                    p(x, 0.988, -0.956),
                    p(x, 1.084, -0.954),
                    p(x, 1.114, -0.92),
                    p(x, 1.117, -0.826),
                    p(x, 1.082, -0.794),
                ],
                0.008,
                "woven",
                8,
            )
        box(p(0.148, 1.035, -0.959), (0.047, 0.041, 0.009), "wire")
        box(p(0.148, 1.035, -0.965), (0.024, 0.022, 0.006), "Bakelite")
        case(p(0.431, 1.003, -0.704), (0.118, 0.185, 0.218), "Cargo", 0.41)
        case(p(0.432, 1.058, -0.714), (0.123, 0.113, 0.221), "Khaki", 0.49)
        for z in [-0.783, -0.643]:
            pipe(
                [
                    p(0.431, 0.913, z),
                    p(0.493, 0.946, z),
                    p(0.498, 1.081, z),
                    p(0.468, 1.115, z),
                    p(0.401, 1.117, z),
                    p(0.375, 1.093, z),
                ],
                0.009,
                "woven",
                8,
            )
            box(p(0.5, 0.987, z), (0.013, 0.039, 0.036), "wire")
        # Factory rack uprights, rack web and turnover handles.
        for z in [-0.797, -0.491]:
            pipe(
                [p(0.32, 0.887, z), p(0.431, 0.936, z), p(0.492, 0.912, z), p(0.54, 0.822, z)],
                0.013,
                "wire",
            )
        pipe(
            [
                p(0.48, 0.877, -0.861),
                p(0.504, 0.943, -0.851),
                p(0.504, 0.961, -0.821),
                p(0.504, 0.966, -0.565),
                p(0.473, 0.916, -0.49),
            ],
            0.012,
            "rib",
        )
        box(p(0.456, 0.917, -0.724), (0.079, 0.039, 0.205), "rib")
        pipe([p(0.38, 0.919, -0.771), p(0.428, 0.911, -0.75), p(0.502, 0.911, -0.731)], 0.009, "wire")
        # Upper flares cover the factory rubbing strips. A recessed
        # volume below the flare takes the printed model panel.
        for front in (False, True):
            span = [
                (0.235, 0.513, 0.747),
                (0.319, 0.579, 0.827),
                (0.438, 0.603, 0.861),
                (0.631, 0.612, 0.864),
                (0.799, 0.607, 0.844),
                (0.892, 0.565, 0.803),
                (0.967, 0.458, 0.759),
            ]
            if front:
                span = [
                    (0.412, 0.549, 0.786),
                    (0.484, 0.587, 0.832),
                    (0.561, 0.604, 0.857),
                    (0.669, 0.612, 0.861),
                    (0.794, 0.605, 0.841),
                    (0.892, 0.559, 0.799),
                    (0.97, 0.468, 0.762),
                ]
            inv = 1 if front else -1
            shell(
                [
                    [
                        p(x + dx, y + dy, z * inv)
                        for dx, dy in [
                            (-0.082, 0.006),
                            (-0.024, 0.009),
                            (0.009, -0.017),
                            (0.012, -0.077),
                            (0.016, -0.109),
                            (0.008, -0.138),
                            (-0.014, -0.152),
                            (-0.077, -0.149),
                        ]
                    ]
                    for z, x, y in span
                ],
                "Bakelite",
            )
            pipe([p(x + 0.007, y - 0.026, z * inv) for z, x, y in span], 0.008, "wire", 8)
            for z, x, y in span[1:-1]:
                fastener(p(x + 0.014, y - 0.111, z * inv), X * s, 0.0074)
            # A rigid stamped reinforcement tucks into the flare recess.
            u = 0.641 if front else -0.613
            w = 0.292 if front else 0.383
            shell(
                [
                    [
                        p(0.608, h, d),
                        p(0.629, h - 0.012, d),
                        p(0.629, h - 0.084, d),
                        p(0.613, h - 0.098, d),
                    ]
                    for h, d in [
                        (0.823, u - w * 0.51),
                        (0.836, u - w * 0.364),
                        (0.838, u + w * 0.368),
                        (0.822, u + w * 0.51),
                    ]
                ],
                "wire",
            )
            if front:
                for k in range(5):
                    z = 0.563 + 0.038 * k
                    solid(
                        [
                            p(0.634, h, z + delta)
                            for h, delta in [
                                (0.753, -0.02),
                                (0.818, 0.002),
                                (0.818, 0.025),
                                (0.753, 0.003),
                            ]
                        ],
                        p(-0.008, 0, 0),
                        "Bakelite",
                    )
                box(p(0.636, 0.787, 0.505), (0.013, 0.044, 0.058), "Bronze")
            else:
                skin.badge("trail", p(0.632, 0.79, u), (0, 0, -s * w), (0, -0.083, 0), 0.009)
            # Rear mudflap mount, front lamp guard.
            if front:
                pipe(
                    [
                        p(0.543, 0.722, 0.872),
                        p(0.404, 0.699, 1.024),
                        p(0.279, 0.702, 1.076),
                        p(0.206, 0.744, 1.073),
                    ],
                    0.013,
                    "wire",
                )
            else:
                pipe(
                    [p(0.552, 0.694, -0.803), p(0.516, 0.609, -0.91), p(0.435, 0.523, -0.92)],
                    0.014,
                    "wire",
                )
                box(p(0.449, 0.592, -0.938), (0.25, 0.069, 0.018), "Bakelite")
                for x in [0.354, 0.453, 0.535]:
                    fastener(p(x, 0.596, -0.951), -Z, 0.009)
                for x in range(6):
                    box(p(0.351 + 0.039 * x, 0.468, -0.928), (0.018, 0.137, 0.009), "rib")
        # Quarter protection plates, cleats and tread edge.
        pipe(
            [
                p(0.553, 0.696, -0.25),
                p(0.468, 0.57, -0.221),
                p(0.423, 0.322, -0.186),
                p(0.428, 0.296, -0.133),
                p(0.424, 0.301, 0.269),
                p(0.547, 0.695, 0.424),
            ],
            0.017,
            "wire",
        )
        for k in range(7):
            z = 0.255 - k * 0.069
            box(p(0.423, 0.296, z), (0.041, 0.029, 0.023), "alloy", rot(0.27))
        # Work lights. The roof rack gets two compliant brackets and
        # two gaskets on the front of each cast lamp housing.
        pipe(
            [
                p(0.268, 0.852, 0.987),
                p(0.302, 0.888, 0.981),
                p(0.349, 0.882, 0.889),
                p(0.34, 0.851, 0.799),
            ],
            0.017,
            "wire",
        )
        tube(p(0.318, 0.876, 0.939), p(0.318, 0.971, 0.938), 0.018, "alloy")
        x = 0.322 * s
        for a, b, r, mat in [
            (0.886, 0.956, 0.074, "rib"),
            (0.956, 0.977, 0.079, "wire"),
            (0.977, 0.982, 0.067, "alloy"),
            (0.982, 0.989, 0.061, "rib"),
            (0.989, 0.993, 0.055, "led"),
        ]:
            tube((x, 0.958, a), (x, 0.958, b), r, mat, 24)
        for a in [-1, 0, 1]:
            tube((x + 0.028 * a, 0.901, 0.998), (x + 0.028 * a, 1.017, 0.998), 0.004, "wire", 6)
        # Steel skid and synthetic line guide.
        box(p(0.137, 0.517, 1.128), (0.042, 0.124, 0.023), "wire")
        tube(p(0.125, 0.474, 1.141), p(0.125, 0.555, 1.141), 0.017, "alloy", 16)
        fastener(p(0.16, 0.512, 1.137), Z, 0.009)
        pipe([p(0.179, 0.496, 1.05), p(0.141, 0.332, 1.059), p(0.053, 0.264, 0.981)], 0.018, "wire")
    solid(
        [(-0.183, 0.442, 1.103), (0.183, 0.442, 1.103), (0.101, 0.286, 0.993), (-0.101, 0.286, 0.993)],
        (0, -0.013, 0),
        "alloy",
    )
    for i in range(7):
        box((-0.097 + 0.032 * i, 0.391, 1.069), (0.019, 0.078, 0.012), "rib", rot(0.59))
    ring_z(0, 0.44, 1.164, 0.031, 0.009, "cherry", 20)
    tube((0, 0.404, 1.16), (0, 0.395, 1.119), 0.013, "wire")
    skin.finish("Utility")


def beadlock():
    """Recessed, split-spoke centres, removable rim clamps and valve guards.

    The standardized coordinates are fractions of tire width and radius.
    The bead land is sized to mate with Balloon at X=0.405, R=0.433.
    """
    ring_x([(-0.4, 0.457), (0.4, 0.457), (0.396, 0.399), (-0.396, 0.399)], "wire", 48)
    tube((-0.312, 0, 0), (0.312, 0, 0), 0.153, "wire", 24)
    for s in SIDES:

        def lip(profile, mat, n=48):
            ring_x([(s * x, r) for x, r in profile], mat, n, False)

        lip(
            [
                (0.408, 0.412),
                (0.419, 0.477),
                (0.453, 0.506),
                (0.468, 0.494),
                (0.468, 0.404),
                (0.46, 0.388),
                (0.429, 0.383),
                (0.414, 0.387),
            ],
            "gold",
        )
        lip([(0.468, 0.476), (0.471, 0.481), (0.473, 0.488), (0.467, 0.491)], "alloy")
        lip(
            [(0.426, 0.39), (0.438, 0.392), (0.42, 0.374), (0.278, 0.367), (0.268, 0.385), (0.382, 0.413)],
            "rib",
        )
        lip(
            [
                (0.293, 0.183),
                (0.322, 0.184),
                (0.345, 0.159),
                (0.347, 0.118),
                (0.337, 0.105),
                (0.289, 0.101),
            ],
            "wire",
            32,
        )
        # The legs split toward the outer barrel, with a relieved centre
        # to keep the ventilated brake visible at low approach angles.
        for k in range(6):
            a = rot(k * tau / 6)

            def q(x, y, z):
                return a @ V((x * s, y, z))

            for sign in SIDES:
                shell(
                    [
                        [
                            q(x + dx, y, (z + dz) * sign)
                            for dx, dz in [
                                (-0.077, -width),
                                (-0.01, -width),
                                (0, -width + 0.009),
                                (0, width - 0.009),
                                (-0.01, width),
                                (-0.077, width),
                            ]
                        ]
                        for x, y, z, width in [
                            (0.314, 0.119, 0.02, 0.019),
                            (0.342, 0.195, 0.044, 0.043),
                            (0.353, 0.301, 0.082, 0.032),
                            (0.406, 0.38, 0.135, 0.035),
                        ]
                    ],
                    "wire",
                    False,
                )
                solid(
                    [
                        q(0.347, 0.207, sign * 0.035),
                        q(0.356, 0.301, sign * 0.087),
                        q(0.385, 0.345, sign * 0.124),
                        q(0.361, 0.297, sign * 0.069),
                    ],
                    (-s * 0.011, 0, 0),
                    "gold",
                )
            a = rot((k + 0.5) * tau / 6)
            tube(q(0.323, 0.136, 0), q(0.347, 0.136, 0), 0.036, "rib", 10)
            tube(q(0.338, 0.136, 0), q(0.372, 0.136, 0), 0.021, "alloy", 6)
        tube((0.296 * s, 0, 0), (0.384 * s, 0, 0), (0.104, 0.096), "rib", 20)
        tube((0.383 * s, 0, 0), (0.407 * s, 0, 0), (0.096, 0.071), "alloy", 20)
        tube((0.405 * s, 0, 0), (0.415 * s, 0, 0), 0.061, "rib", 16)
        tube((0.412 * s, 0, 0), (0.417 * s, 0, 0), 0.029, "gold", 6)
        for k in range(20):
            m = rot((k + 0.5) * tau / 20)
            tube(m @ V((0.467 * s, 0.432, 0)), m @ V((0.478 * s, 0.432, 0)), 0.023, "rib", 8)
            tube(m @ V((0.471 * s, 0.432, 0)), m @ V((0.484 * s, 0.432, 0)), 0.015, "alloy", 6)
        tube((s * 0.325, 0.381, 0), (s * 0.412, 0.33, 0), 0.012, "alloy", 8)
        tube((s * 0.392, 0.341, 0), (s * 0.429, 0.321, 0), 0.017, "rib", 8)
    finish("BeadHub", ao=0.24)


def lugs(hardpack):
    """Staggered chevron blocks with siped outside shoulders.

    Size the pad from actual polar radius so its top stays tangent to the
    tire. The raised toe and chamfer continue past the shoulder collapse.
    """
    n = 37 if hardpack else 25
    for i in range(n):
        for side in SIDES:
            phase = (i + 0.25 * side) / n

            def block(left, right, root, top, phase, shift, sweep, width):
                def corner(u, v, r):
                    theta = phase * tau + (sweep * u + v * width) * tau / n
                    rail = left + u * (right - left)
                    return (rail * side, (r - shift * u) * cos(theta), (r - shift * u) * sin(theta))

                outer = [
                    (0.0, -0.26),
                    (0.2, -0.52),
                    (0.92, -0.41),
                    (1.0, -0.24),
                    (1.0, 0.37),
                    (0.53, 0.49),
                    (0.18, 0.42),
                    (0.0, 0.29),
                ]
                shell(
                    [
                        [corner((u - 0.5) * h + 0.5, (v - 0.05) * h + 0.05, r) for u, v in outer]
                        for h, r in [(1.0, root), (0.91, top - 0.018), (0.76, top)]
                    ],
                    "rubber",
                    False,
                )

            block(0.011, 0.201, 0.889, 0.999, phase, 0.009, 0.146, 0.462 if hardpack else 0.51)
            if hardpack or i % 2:
                block(
                    0.208, 0.365, 0.864, 0.975, phase + 0.37 / n, 0.04, -0.166, 0.407 if hardpack else 0.47
                )
            else:
                block(0.184, 0.349, 0.852, 0.966, phase + 0.44 / n, 0.029, 0.187, 0.396)
            block(0.342, 0.475, 0.802, 0.933, phase - 0.21 / n, 0.132, -0.23, 0.46)
    finish("Hardpack" if hardpack else "Trail", ao=0.22)


def twin_wings(skin, side, front):
    # Inner seam, outside lip and arch height at each formed station.
    # The split rails at the tip of each wing curl under the main pressing.
    if front:
        profile = [
            (0.241, 0.225, 0.371, 0.575),
            (0.314, 0.192, 0.437, 0.667),
            (0.378, 0.171, 0.481, 0.742),
            (0.462, 0.165, 0.54, 0.801),
            (0.562, 0.185, 0.583, 0.833),
            (0.659, 0.227, 0.598, 0.837),
            (0.739, 0.231, 0.597, 0.826),
            (0.811, 0.197, 0.573, 0.803),
            (0.881, 0.182, 0.544, 0.775),
            (0.925, 0.212, 0.505, 0.751),
            (0.952, 0.298, 0.472, 0.733),
        ]
    else:
        profile = [
            (-0.306, 0.263, 0.398, 0.691),
            (-0.367, 0.211, 0.485, 0.774),
            (-0.446, 0.175, 0.54, 0.827),
            (-0.526, 0.163, 0.584, 0.862),
            (-0.611, 0.156, 0.603, 0.874),
            (-0.69, 0.157, 0.614, 0.873),
            (-0.775, 0.174, 0.613, 0.858),
            (-0.852, 0.179, 0.603, 0.831),
            (-0.911, 0.202, 0.579, 0.795),
            (-0.951, 0.261, 0.516, 0.756),
            (-0.958, 0.344, 0.489, 0.738),
        ]
    sheet = []
    edge = []
    inner = []
    outer = []
    # A high central bead has a concave step leading to the painted edge.
    for i, (z, lo, hi, y) in enumerate(profile):
        taper = 0.64 + 0.36 * sin(i * pi / (len(profile) - 1))

        def at(t, dy):
            x = lo + (hi - lo) * t
            return V((x * side, y + dy * taper, z))

        line = [
            at(t, h)
            for t, h in [
                (0.0, -0.054),
                (0.088, -0.025),
                (0.19, -0.009),
                (0.32, -0.004),
                (0.49, -0.002),
                (0.635, 0.004),
                (0.761, 0.0),
                (0.873, -0.011),
                (0.954, -0.029),
                (1.0, -0.047),
            ]
        ]
        sheet.append(line if side == (1 if front else -1) else line[::-1])
        inner.append(at(0.033, -0.052))
        edge.append(
            [
                at(t, h)
                for t, h in [
                    (0.856, -0.02),
                    (0.97, -0.043),
                    (1.006, -0.05),
                    (1.022, -0.078),
                    (1.018, -0.085),
                    (0.972, -0.099),
                    (0.904, -0.069),
                ]
            ]
        )
        outer.append(at(1.012, -0.061))
    skin.patch("scoop" if front else "tail", sheet, (0, -0.018, 0), True, "ink")
    shell(edge, "ink")
    pipe(outer, 0.0052, "lagoon", 8)
    pipe(inner, 0.012, "ink", 8)
    for idx in [2, 5, 8]:
        z, lo, hi, y = profile[idx]
        x = lo + (hi - lo) * 0.145
        fastener((side * x, y - 0.017, z), Y, 0.008)
    # Base mouldings integrate the wing edges with the brake guards and
    # heel cups, keeping clear of the tire at full bump.
    if front:
        shell(
            [
                [(side * x, y + dy, z + dz) for x, dy, dz in shape]
                for z, y, shape in [
                    (
                        0.251,
                        0.555,
                        [
                            (0.219, 0.034, 0),
                            (0.364, 0.027, 0.006),
                            (0.356, -0.017, 0.008),
                            (0.24, -0.067, 0.011),
                        ],
                    ),
                    (
                        0.246,
                        0.48,
                        [
                            (0.226, 0.023, 0),
                            (0.327, 0.027, -0.003),
                            (0.317, -0.018, 0.013),
                            (0.243, -0.046, 0.01),
                        ],
                    ),
                    (
                        0.237,
                        0.37,
                        [
                            (0.235, 0.024, 0),
                            (0.285, 0.023, 0.003),
                            (0.282, -0.012, 0.015),
                            (0.236, -0.022, 0.018),
                        ],
                    ),
                ]
            ],
            "ink",
        )
    else:
        shell(
            [
                [(side * x, y + dy, z + dz) for x, dy, dz in shape]
                for z, y, shape in [
                    (
                        -0.322,
                        0.662,
                        [
                            (0.239, 0.018, -0.014),
                            (0.404, 0.031, -0.006),
                            (0.404, -0.032, -0.011),
                            (0.231, -0.063, 0.011),
                        ],
                    ),
                    (
                        -0.237,
                        0.493,
                        [
                            (0.267, 0.032, 0.012),
                            (0.395, 0.018, 0.0),
                            (0.393, -0.029, -0.016),
                            (0.29, -0.072, -0.012),
                        ],
                    ),
                    (
                        -0.172,
                        0.241,
                        [
                            (0.276, 0.026, -0.018),
                            (0.418, 0.026, -0.013),
                            (0.424, -0.025, -0.021),
                            (0.288, -0.031, -0.022),
                        ],
                    ),
                ]
            ],
            "ink",
        )
        pipe(
            [(side * 0.405, 0.617, -0.293), (side * 0.401, 0.487, -0.248), (side * 0.424, 0.248, -0.195)],
            0.009,
            "lagoon",
            8,
        )


def twin_trim():
    skin = Trim("PrintTwin")
    # A dorsal intake, twin side gills and race plate run the length of
    # the narrow two-stroke's radiator cover. The peak breaks at the nose.
    top = [
        (0.326, 0.889, 0.119),
        (0.437, 0.881, 0.123),
        (0.498, 0.865, 0.119),
        (0.567, 0.833, 0.091),
        (0.637, 0.785, 0.078),
        (0.72, 0.744, 0.113),
        (0.806, 0.716, 0.149),
        (0.849, 0.677, 0.151),
        (0.88, 0.615, 0.117),
    ]
    crown = [
        [
            (u * w, y - 0.033 * abs(u) ** 2.2, z)
            for u in [-1.0, -0.85, -0.57, -0.3, 0.0, 0.3, 0.57, 0.85, 1.0]
        ]
        for z, y, w in top
    ]
    skin.patch("nose", crown, (0, -0.046, -0.006))
    for s in SIDES:

        def p(x, y, z):
            return (s * x, y, z)

        twin_wings(skin, s, True)
        twin_wings(skin, s, False)
        pipe([p(w, y - 0.037, z) for z, y, w in top], 0.01, "ink", 8)
        # Twin cheek supports tie the radiator to each fender, with the
        # brace under the return and the retaining cap above it.
        for z, x, y in [
            (0.511, 0.349, 0.801),
            (0.679, 0.334, 0.821),
            (-0.568, 0.345, 0.849),
            (-0.778, 0.349, 0.829),
        ]:
            a = 0.436 if z > 0 else -0.523
            pipe(
                [p(0.144, 0.592, a), p(0.197, 0.645, z), p(x - 0.04, 0.699, z), p(x, y, z)], 0.013, "wire"
            )
            tube(p(x, y - 0.026, z), p(x, y + 0.012, z), 0.023, "rib")
        # Projector pods, cast-in lip and contact arms.
        tube(p(0.154, 0.753, 0.539), p(0.154, 0.753, 0.607), 0.083, "Bakelite", 24)
        ring_z(0.154 * s, 0.753, 0.624, 0.074, 0.009, "alloy", 24)
        ring_z(0.154 * s, 0.753, 0.62, 0.082, 0.007, "ink", 20)
        tube(p(0.151, 0.695, 0.544), p(0.155, 0.576, 0.645), 0.018, "wire")
        solid(
            [
                p(0.109, 0.795, 0.646),
                p(0.114, 0.753, 0.741),
                p(0.157, 0.65, 0.787),
                p(0.154, 0.56, 0.701),
                p(0.151, 0.586, 0.525),
                p(0.138, 0.687, 0.493),
            ],
            p(-0.042, 0, 0),
            "Bakelite",
        )
        pipe(
            [
                p(0.165, 0.717, 0.564),
                p(0.243, 0.744, 0.585),
                p(0.258, 0.753, 0.637),
                p(0.258, 0.754, 0.711),
                p(0.197, 0.707, 0.748),
                p(0.116, 0.709, 0.746),
            ],
            0.014,
            "ink",
        )
        pipe([p(0.102, 0.743, 0.705), p(0.247, 0.762, 0.716), p(0.307, 0.788, 0.766)], 0.012, "lagoon")
        solid(
            [p(0.118, 0.71, 0.67), p(0.137, 0.694, 0.844), p(0.163, 0.584, 0.759), p(0.153, 0.59, 0.678)],
            p(-0.024, 0, 0),
            "ink",
        )
        for j in range(3):
            z = 0.692 + 0.034 * j
            box(p(0.151, 0.634 + j * 0.009, z), (0.014, 0.063, 0.013), "wire", rot(-0.33))
        # Front scuff guards, toggle bolts and retaining clamps.
        tube(p(0.096, 0.575, 0.91), p(0.096, 0.605, 0.847), 0.019, "alloy")
        fastener(p(0.096, 0.568, 0.956), Z, 0.009)
        # Radiator core, corner trim and the lower forked braces.
        pipe(
            [
                p(0.129, 0.592, 0.869),
                p(0.155, 0.57, 0.876),
                p(0.161, 0.416, 0.864),
                p(0.088, 0.342, 0.824),
            ],
            0.014,
            "wire",
            10,
        )
        for j in range(6):
            x = 0.013 + j * 0.021
            tube(p(x, 0.421, 0.878), p(x, 0.522, 0.869), 0.004, "wire", 6)
        tube(p(0.121, 0.342, 0.799), p(0.116, 0.516, 0.892), 0.011, "alloy")
        pipe([p(0.085, 0.539, 0.911), p(0.092, 0.486, 0.894), p(0.144, 0.425, 0.881)], 0.009, "wire", 8)
        rod(p(0.116, 0.301, 0.766), p(0.113, 0.331, 0.822), 0.023, "wire")
        # Rear plate behind the leg and forward scoop beside the knee.
        skin.patch(
            "quad",
            [
                [p(x, y, z) for z in ([a, b] if s > 0 else [b, a])]
                for x, y, a, b in [
                    (0.227, 0.754, -0.122, -0.396),
                    (0.235, 0.718, -0.141, -0.423),
                    (0.233, 0.597, -0.173, -0.396),
                    (0.228, 0.558, -0.226, -0.356),
                ]
            ],
            p(-0.022, 0, 0),
        )
        pipe(
            [
                p(0.159, 0.715, -0.823),
                p(0.248, 0.726, -0.854),
                p(0.317, 0.744, -0.85),
                p(0.391, 0.737, -0.848),
                p(0.431, 0.781, -0.848),
            ],
            0.014,
            "wire",
        )
        for x, z in [(0.236, -0.17), (0.236, -0.377)]:
            fastener(p(x, 0.717, z), X * s, 0.006)
        # Split stays and auxiliary rub rail to the fender lip, outside
        # the flexible portion of the exhaust guard.
        pipe(
            [
                p(0.188, 0.648, -0.963),
                p(0.224, 0.649, -0.926),
                p(0.265, 0.712, -0.911),
                p(0.324, 0.722, -0.919),
            ],
            0.009,
            "alloy",
            8,
        )
        pipe(
            [
                p(0.172, 0.646, -0.903),
                p(0.212, 0.656, -0.842),
                p(0.288, 0.661, -0.89),
                p(0.301, 0.721, -0.932),
            ],
            0.009,
            "wire",
            8,
        )
        pipe([p(0.168, 0.626, -0.468), p(0.178, 0.689, -0.58), p(0.189, 0.719, -0.778)], 0.031, "rib", 10)
        for i in range(5):
            box(p(0.232, 0.487 + 0.016 * i, 0.299), (0.038, 0.011, 0.148), "wire", rot(0.08))
        # Exhaust bands, retained race cans, twin bridge and coolant hoses.
        rod(p(0.151, 0.669, -0.462), p(0.171, 0.674, -0.661), 0.011, "alloy")
        for z in [-0.701, -0.756]:
            tube(p(0.179, 0.647, z), p(0.179, 0.648, z - 0.012), 0.062, "wire", 20)
        pipe(
            [
                p(0.187, 0.68, -0.967),
                p(0.187, 0.632, -0.967),
                p(0.185, 0.626, -1.02),
                p(0.185, 0.669, -1.02),
            ],
            0.013,
            "wire",
        )
        tube(p(0.185, 0.626, -1.013), p(0.184, 0.626, -1.027), 0.017, "wire")
        fastener(p(0.185, 0.626, -1.026), -Z, 0.007)
        pipe(
            [
                p(0.139, 0.36, 0.072),
                p(0.192, 0.423, 0.047),
                p(0.207, 0.53, 0.08),
                p(0.164, 0.665, 0.134),
                p(0.18, 0.701, 0.202),
            ],
            0.009,
            "rib",
            8,
        )
        pipe(
            [
                p(0.178, 0.338, -0.131),
                p(0.217, 0.437, -0.163),
                p(0.171, 0.565, -0.189),
                p(0.139, 0.703, -0.218),
            ],
            0.009,
            "wire",
            8,
        )
        # Taut seat with a genuine lower pan. Existing hand position and
        # rider hip point stay intact.
        pipe(
            [
                p(0.099, 0.802, -0.766),
                p(0.138, 0.822, -0.615),
                p(0.151, 0.779, -0.374),
                p(0.119, 0.722, -0.163),
                p(0.098, 0.82, 0.07),
            ],
            0.007,
            "lagoon",
            8,
        )
        pipe(
            [
                p(0.117, 0.739, -0.731),
                p(0.114, 0.629, -0.59),
                p(0.135, 0.512, -0.361),
                p(0.119, 0.438, -0.276),
            ],
            0.02,
            "wire",
        )
        for i in range(7):
            angle = (i - 3) * 0.32
            tube(
                p(0.052 * cos(angle), 0.874, 0.129 + 0.052 * sin(angle)),
                p(0.052 * cos(angle), 0.894, 0.129 + 0.052 * sin(angle)),
                0.008,
                "wire",
                6,
            )
        # Rear lamp mounting ears under the rear cowl.
        tube(p(0.067, 0.686, -0.905), p(0.072, 0.744, -0.792), 0.013, "wire")
        for k in range(4):
            x = 0.083 + 0.023 * k
            box(p(x, 0.746, -0.903), (0.006, 0.029, 0.015), "wire")
        pipe([p(0.086, 0.737, -0.874), p(0.146, 0.706, -0.82), p(0.16, 0.604, -0.77)], 0.012, "rib")
    case((0, 0.755, -0.815), (0.245, 0.107, 0.161), "ink")
    case((0, 0.622, -0.844), (0.179, 0.143, 0.087), "rib")
    skin.badge("catch", (0, 0.767, -0.899), (-0.222, 0, 0), (0, -0.048, 0))
    for z, y, width in [
        (-0.675, 0.86, 0.119),
        (-0.642, 0.86, 0.124),
        (-0.609, 0.86, 0.128),
        (-0.576, 0.856, 0.132),
        (-0.543, 0.851, 0.137),
        (-0.51, 0.843, 0.137),
        (-0.477, 0.836, 0.137),
        (-0.444, 0.83, 0.137),
        (-0.411, 0.823, 0.139),
        (-0.378, 0.816, 0.14),
    ]:
        pipe(
            [(x * width, y - 0.016 * abs(x) ** 4, z) for x in [-1.0, -0.75, -0.5, 0.0, 0.5, 0.75, 1.0]],
            0.009,
            "rib",
            8,
        )
    # A high loop clears the number plate and enters the steering stem.
    pipe(
        [(0, 0.895, 0.129), (-0.007, 0.948, 0.168), (-0.008, 0.95, 0.228), (0, 0.919, 0.257)], 0.008, "rib"
    )
    section(
        [
            (0.346, 0.862, 0.106, 0.018, 0),
            (0.381, 0.868, 0.104, 0.032, 0),
            (0.456, 0.864, 0.095, 0.023, 0),
            (0.517, 0.855, 0.079, 0.017, 0),
        ],
        "ink",
        0.44,
    )
    # Forward return follows the last edge of the printed centreline
    # and rolls into the perforated radiator face behind the brush guard.
    shell(
        [
            [
                (x * w, y + h, z + dz)
                for x, h, dz in [
                    (-1, -0.049, -0.008),
                    (-1, -0.027, 0.008),
                    (-0.78, -0.009, 0.016),
                    (-0.42, -0.003, 0.021),
                    (0, 0, 0.022),
                    (0.42, -0.003, 0.021),
                    (0.78, -0.009, 0.016),
                    (1, -0.027, 0.008),
                    (1, -0.049, -0.008),
                ]
            ]
            for z, y, w in [
                (0.863, 0.612, 0.126),
                (0.872, 0.596, 0.129),
                (0.869, 0.551, 0.136),
                (0.843, 0.531, 0.134),
            ]
        ],
        "ink",
    )
    for x in [-0.083, -0.041, 0.0, 0.041, 0.083]:
        box((x, 0.589, 0.891), (0.024, 0.034, 0.005), "rib", rot(0.15))
    for j in range(5):
        z = 0.376 + 0.024 * j
        box((0, 0.896 - 0.003 * j, z), (0.157 - j * 0.006, 0.011, 0.013), "Bakelite", rot(0.14))
    solid(
        [(-0.157, 0.423, 0.865), (0.157, 0.423, 0.865), (0.128, 0.266, 0.79), (-0.128, 0.266, 0.79)],
        (0, -0.007, -0.024),
        "wire",
    )
    for k in range(-3, 4):
        box((k * 0.032, 0.357, 0.836), (0.014, 0.069, 0.016), "rib", rot(0.44))
    skin.finish("TwinCarrier")


def twin_controls():
    """Grips, adjusters and real lever assemblies turn with the handlebar."""
    for s in SIDES:

        def p(x, y, z):
            return (x * s, y, z)

        case(p(0.248, 1.036, 0.305), (0.067, 0.064, 0.063), "Bakelite")
        tube(p(0.283, 1.035, 0.282), p(0.299, 1.035, 0.277), 0.047, "rib", 20)
        tube(p(0.219, 1.035, 0.296), p(0.232, 1.035, 0.293), 0.028, "alloy", 12)
        box(p(0.24, 1.049, 0.275), (0.026, 0.023, 0.011), "cherry")
        pipe(
            [p(0.242, 1.027, 0.323), p(0.251, 1.06, 0.366), p(0.288, 1.03, 0.383), p(0.297, 1.023, 0.382)],
            0.009,
            "alloy",
            8,
        )
        pipe(
            [
                p(0.226, 1.052, 0.317),
                p(0.135, 1.072, 0.395),
                p(0.06, 1.031, 0.408),
                p(0.043, 0.923, 0.364),
                p(0.047, 0.906, 0.291),
            ],
            0.006,
            "rib",
            8,
        )
        for x in [0.283, 0.313, 0.343]:
            box(p(x, 1.028, 0.414 - (x - 0.283) * 0.352), (0.009, 0.039, 0.011), "ink", rot(0.27))
        fastener(p(0.416, 1.045, 0.362), Z, 0.007)


def rail_trim():
    skin = Trim("PrintRail")
    # Cold formed bonnet with a recessed intake duct between raised cheeks.
    # Keep the centre below the instrument binnacle.
    top = [
        (0.51, 0.945, 0.351),
        (0.611, 0.934, 0.361),
        (0.702, 0.929, 0.362),
        (0.785, 0.918, 0.352),
        (0.894, 0.892, 0.322),
        (0.979, 0.87, 0.294),
        (1.083, 0.832, 0.254),
        (1.182, 0.807, 0.21),
        (1.273, 0.787, 0.186),
        (1.356, 0.733, 0.176),
        (1.403, 0.656, 0.168),
        (1.414, 0.591, 0.151),
    ]

    def hood(z, y, w):
        return [
            (x * w, y + dy, z)
            for x, dy in [
                (-1, -0.11),
                (-0.898, -0.032),
                (-0.72, -0.009),
                (-0.647, -0.011),
                (-0.583, -0.022),
                (-0.35, 0.001),
                (0, 0.004),
                (0.35, 0.001),
                (0.583, -0.022),
                (0.647, -0.011),
                (0.72, -0.009),
                (0.898, -0.032),
                (1, -0.11),
            ]
        ]

    skin.patch("bonnet", [hood(*params) for params in top], (0, -0.027, -0.012))
    section(
        [
            (0.653, 0.922, 0.133, 0.012, 0),
            (0.736, 0.929, 0.153, 0.032, 0),
            (0.82, 0.931, 0.147, 0.04, 0),
            (0.87, 0.938, 0.126, 0.035, 0),
        ],
        "rib",
        0.4,
    )
    case((0, 0.942, 0.873), (0.224, 0.042, 0.015), "Bakelite")
    for k in range(-8, 9):
        box((k * 0.012, 0.943, 0.883), (0.003, 0.033, 0.005), "wire", rot(0.22, "Z"))
    skin.badge("catch", (0, 0.971, 0.819), (-0.159, 0, 0), (0, 0.003, -0.04))
    # Laminated roof with a rolled drip edge, rear kick and front visor.
    roof = [
        (0.304, 1.605, 0.322),
        (0.279, 1.651, 0.351),
        (0.219, 1.664, 0.355),
        (0.097, 1.674, 0.371),
        (-0.014, 1.677, 0.38),
        (-0.136, 1.681, 0.387),
        (-0.244, 1.68, 0.396),
        (-0.353, 1.667, 0.399),
        (-0.43, 1.67, 0.392),
        (-0.485, 1.694, 0.372),
    ]
    skin.patch(
        "roof",
        [
            [
                (-u * w, y - 0.028 * u**4, z)
                for u in [-1.0, -0.92, -0.8, -0.57, -0.26, 0, 0.26, 0.57, 0.8, 0.92, 1.0]
            ]
            for z, y, w in roof
        ],
        (0, -0.013, 0),
    )
    case((0, 1.593, -0.414), (0.723, 0.079, 0.076), "Bakelite")
    for k in range(-7, 8):
        # A segmented chase lamp faces the following driver, with corner
        # amber markers flanking the illuminated brake quadrants.
        x = k * 0.045
        box((x, 1.594, -0.453), (0.041, 0.052, 0.011), "wire")
        box((x, 1.594, -0.462), (0.036, 0.044, 0.011), "stop" if abs(k) < 5 else "amber")
        for q in [-1, 1]:
            box((x + 0.012 * q, 1.594, -0.47), (0.004, 0.043, 0.005), "rib")
    for s in SIDES:

        def p(x, y, z):
            return V((x * s, y, z))

        def order(row):
            return row if s > 0 else row[::-1]

        pipe([p(w, y - 0.033, z) for z, y, w in roof], 0.012, "rib", 8)
        pipe([p(w - 0.016, y - 0.023, z) for z, y, w in roof[1:]], 0.007, "amber", 8)
        pipe([p(0.335, 1.543, -0.357), p(0.335, 1.607, -0.433), p(0.345, 1.651, -0.458)], 0.017, "wire")
        for idx in [2, 5, 7]:
            z, y, w = roof[idx]
            tube(p(w * 0.86, y - 0.074, z), p(w * 0.86, y - 0.013, z), 0.016, "wire")
            fastener(p(w * 0.86, y - 0.013, z), Y, 0.009)
        # Rain cap and a perforated A pillar gusset meet the cage.
        pipe(
            [p(0.305, 1.619, 0.236), p(0.327, 1.57, 0.272), p(0.34, 1.522, 0.303), p(0.353, 1.473, 0.337)],
            0.035,
            "rib",
        )
        for y, z in [(1.48, 0.335), (1.548, 0.289)]:
            fastener(p(0.378, y, z), X * s, 0.008)
        solid(
            [p(0.328, 1.623, 0.213), p(0.328, 1.613, 0.096), p(0.349, 1.483, 0.333)],
            p(0.011, 0, 0),
            "wire",
        )
        pipe([p(w, y - 0.11, z) for z, y, w in top], 0.016, "amber", 10)
        for j in (1, 4, 8):
            z, y, w = top[j]
            fastener(p(0.72 * w, y - 0.009, z), Y, 0.009)
        # The bonnet falls into a separate chamfered fairing, carrying
        # louvers above the opening for the upper wishbone.
        stations = [
            (0.32, 0.386, 0.804, 0.41),
            (0.511, 0.405, 0.835, 0.389),
            (0.642, 0.398, 0.817, 0.394),
            (0.762, 0.38, 0.791, 0.446),
            (0.909, 0.353, 0.756, 0.572),
            (1.126, 0.307, 0.73, 0.627),
            (1.306, 0.245, 0.67, 0.588),
            (1.385, 0.198, 0.614, 0.51),
        ]
        shell(
            [
                [
                    p(x + dx, h, z)
                    for dx, h in [
                        (-0.084, y),
                        (-0.018, y + 0.012),
                        (0.006, y - 0.024),
                        (0.004, (y + low) / 2),
                        (-0.016, low),
                        (-0.104, low + 0.021),
                    ]
                ]
                for z, x, y, low in stations
            ],
            "amber",
            False,
        )
        for k in range(5):
            z = 0.616 + 0.04 * k
            x = 0.412 - 0.0065 * k
            y = 0.59 + 0.022 * k
            solid(
                [
                    p(x, y - 0.065, z),
                    p(x, y + 0.134 - 0.025 * k, z + 0.03),
                    p(x, y + 0.131 - 0.025 * k, z + 0.051),
                    p(x, y - 0.057, z + 0.021),
                ],
                p(-0.011, 0, 0),
                "Bakelite",
            )

        # The outer door bows to follow its welded tube, then rolls inward
        # at the lower sill. Both sides read the same print from outside.
        def cheek(y, aft, front, lift):
            return order(
                [
                    p(
                        0.442 + lift + 0.013 * sin(t * pi),
                        y + 0.012 * (1.0 - t),
                        front * (1.0 - t) + aft * t,
                    )
                    for t in [0, 0.17, 0.33, 0.5, 0.67, 0.83, 1]
                ]
            )

        skin.patch(
            "door",
            [
                cheek(y, a, b, dx)
                for y, a, b, dx in [
                    (0.767, -0.376, 0.401, 0.001),
                    (0.743, -0.384, 0.468, 0.011),
                    (0.64, -0.379, 0.49, 0.017),
                    (0.532, -0.369, 0.491, 0.017),
                    (0.432, -0.347, 0.465, 0.008),
                    (0.391, -0.301, 0.387, -0.005),
                ]
            ],
            p(-0.027, 0, 0),
        )
        pipe(
            [p(0.423, 0.36, -0.367), p(0.447, 0.366, -0.317), p(0.454, 0.37, 0.405), p(0.43, 0.379, 0.56)],
            0.02,
            "wire",
        )
        for k in range(10):
            z = -0.266 + k * 0.071
            fastener(p(0.446 + 0.013 * cos(z * 3.1), 0.411, z), X * s, 0.0055)
        for y, z in [(0.731, -0.349), (0.741, 0.413), (0.463, 0.441), (0.47, -0.323)]:
            fastener(p(0.461, y, z), X * s, 0.009)
        # Short triangular sail panel on a three-point bracket.
        skin.patch(
            "race",
            [
                order([p(0.401, y, z) for z in (a, b)])
                for y, a, b in [
                    (1.269, -0.403, -0.658),
                    (1.226, -0.406, -0.711),
                    (1.154, -0.398, -0.759),
                    (1.043, -0.406, -0.788),
                    (0.994, -0.425, -0.771),
                ]
            ],
            p(-0.013, 0, 0),
        )
        for y, z in [(1.243, -0.448), (1.201, -0.67), (1.036, -0.712), (1.043, -0.448)]:
            rod(p(0.329, y, z), p(0.398, y, z), 0.009, "wire")
            fastener(p(0.403, y, z), X * s, 0.006)
        pipe(
            [
                p(0.341, 1.298, -0.554),
                p(0.344, 1.246, -0.683),
                p(0.369, 1.07, -0.774),
                p(0.377, 0.972, -0.782),
                p(0.391, 0.818, -0.619),
            ],
            0.02,
            "wire",
        )

        # A webbing half-net sits outside the elbow. A gap above the net
        # leaves the visor and side mirrors visible from either side.
        def point(q, r):
            h = 0.842 + 0.385 * r
            return p(
                0.426 - 0.036 * r + 0.004 * sin(q * 5), h, -0.418 + 0.045 * r + (0.982 - 0.146 * r) * q
            )

        for r in [0.04, 0.279, 0.519, 0.755, 0.997]:
            solid(
                [point(a, r + v) for a, v in [(0, 0), (1, 0), (1, 0.043), (0, 0.043)]],
                p(-0.008, 0, 0),
                "woven",
            )
        for j in range(8):
            q = 0.024 + 0.136 * j
            solid(
                [point(q + u, v) for u, v in [(0, -0.05), (0.017, -0.05), (0.017, 1.062), (0, 1.062)]],
                p(0.006, 0, 0),
                "woven",
            )
            rod(point(q, -0.17), point(q, 0.04), 0.011, "wire", 8)
        pipe([point(-0.034, 1.028), point(1.043, 1.028)], 0.014, "rib")
        for q in [0.0, 1.0]:
            c = point(q, 1.026)
            tube(c - p(0.048, 0, 0), c + p(0.012, 0, 0), 0.023, "wire")
            fastener(c + p(0.011, 0, 0), X * s, 0.008)
        for q in [0.0, 0.981]:
            pipe([point(q + 0.01, -0.099), point(q + 0.01, 1.04)], 0.012, "woven", 8)
        box(p(0.405, 1.189, 0.404), (0.017, 0.087, 0.032), "cherry", rot(-0.216))
        # Shrunk-fabric head bolster, harness guides and mirror pod.
        case(p(0.173, 1.164, -0.364), (0.116, 0.303, 0.147), "woven", 0.49)
        pipe(
            [
                p(0.138, 1.283, -0.431),
                p(0.164, 1.302, -0.424),
                p(0.194, 1.29, -0.422),
                p(0.194, 1.158, -0.432),
            ],
            0.008,
            "amber",
            8,
        )
        box(p(0.159, 1.272, -0.341), (0.078, 0.043, 0.062), "rib")
        case(p(0.484, 1.177, 0.471), (0.149, 0.099, 0.051), "rib", 0.59)
        # Frame gussets, remote pump and electrical lines.
        for z, y in [(0.588, 0.733), (-0.438, 0.782)]:
            rod(p(0.368, y, z), p(0.43, y, z), 0.029, "wire")
            fastener(p(0.428, y, z), X * s, 0.01)
        rod(p(0.291, 0.828, 1.076), p(0.301, 0.88, 1.06), 0.018, "wire")
        # Two over-centre door catches join the webbing to the sill.
        for z in [0.377, -0.313]:
            solid(
                [
                    p(0.426, 0.834, z - 0.026),
                    p(0.427, 0.836, z + 0.031),
                    p(0.447, 0.753, z + 0.024),
                    p(0.447, 0.744, z - 0.019),
                ],
                p(0.009, 0, 0),
                "rib",
            )
            box(p(0.446, 0.785, z), (0.018, 0.036, 0.048), "wire")
            fastener(p(0.455, 0.787, z), X * s, 0.007)
        pipe(
            [
                p(0.181, 0.971, 0.622),
                p(0.221, 0.936, 0.735),
                p(0.292, 0.907, 0.841),
                p(0.307, 0.901, 1.032),
            ],
            0.008,
            "rib",
            8,
        )
        # Receiver spar under each number board, connecting the rearward
        # pair of panel standoffs to the main cage upright.
        pipe(
            [
                p(0.327, 1.216, -0.423),
                p(0.327, 1.2, -0.667),
                p(0.327, 1.038, -0.711),
                p(0.327, 1.036, -0.448),
                p(0.365, 1.046, -0.422),
            ],
            0.013,
            "wire",
        )
        # Capped ends and return loop on the bull bar. Lower service pan
        # sweeps up beneath it.
        pipe(
            [
                p(0.544, 0.446, 1.459),
                p(0.567, 0.462, 1.469),
                p(0.557, 0.504, 1.478),
                p(0.502, 0.525, 1.488),
                p(0.461, 0.517, 1.48),
            ],
            0.026,
            "wire",
        )
        tube(p(0.377, 0.518, 1.481), p(0.426, 0.518, 1.481), 0.031, "amber")
        rod(p(0.215, 0.613, 1.405), p(0.369, 0.516, 1.475), 0.021, "wire")
        pipe([p(0.333, 0.539, 1.482), p(0.192, 0.622, 1.482), p(0.166, 0.613, 1.487)], 0.013, "wire")
        # The folded radiator shroud meets the grille support and kick plate.
        pipe([p(0.133, 0.577, 1.41), p(0.164, 0.616, 1.472), p(0.213, 0.618, 1.461)], 0.015, "wire")
        pipe(
            [
                p(0.318, 0.72, 1.139),
                p(0.339, 0.638, 1.242),
                p(0.338, 0.503, 1.269),
                p(0.293, 0.428, 1.214),
            ],
            0.018,
            "wire",
        )
        # Exposed intake: short fuel rails, injector leads and the centre
        # valley cover between the ram tubes.
        rod(p(0.059, 0.91, -1.307), p(0.058, 0.91, -0.874), 0.019, "Bronze")
        for i in range(3):
            z = -0.991 - 0.117 * i
            tube(p(0.056, 0.912, z), p(0.151, 0.92, z), 0.012, "alloy")
            tube(p(0.103, 0.91, z), p(0.132, 0.916, z), 0.017, "rib")
            pipe(
                [
                    p(0.083, 0.91, z),
                    p(0.061, 0.934, z - 0.007),
                    p(0.043, 0.9, z - 0.032),
                    p(0.046, 0.843, z - 0.027),
                ],
                0.006,
                "cherry",
                8,
            )
            for k in [-1, 0, 1]:
                tube(p(0.115, 0.989, z + 0.018 * k), p(0.202, 1.003, z + 0.018 * k), 0.003, "rib", 6)
            pipe(
                [p(0.175, 0.887, z), p(0.205, 0.867, z - 0.01), p(0.225, 0.861, z - 0.035)],
                0.009,
                "wire",
                8,
            )
            tube(p(0.138, 0.954, z), p(0.145, 0.962, z), 0.045, "alloy", 20)
        rod(p(0.104, 0.751, -1.279), p(0.104, 0.75, -1.415), 0.014, "wire")
        pipe(
            [
                p(0.052, 0.869, -0.921),
                p(0.069, 0.888, -0.841),
                p(0.24, 0.89, -0.799),
                p(0.315, 0.916, -0.764),
                p(0.335, 1.07, -0.738),
                p(0.26, 1.092, -0.702),
            ],
            0.013,
            "rib",
        )
        # Braided return lines meet both collector flanges.
        pipe(
            [
                p(0.189, 0.756, -1.235),
                p(0.248, 0.732, -1.297),
                p(0.241, 0.722, -1.42),
                p(0.222, 0.746, -1.488),
            ],
            0.012,
            "wire",
        )
        # Slotted exhaust guards and welded tips.
        for j in range(7):
            z = -1.106 - j * 0.035
            y = 0.832 + 0.004 * j
            tube(p(0.248, y, z), p(0.248, y + 0.0015, z - 0.009), 0.066, "wire", 20)
        pipe(
            [
                p(0.251, 0.82, -1.494),
                p(0.293, 0.77, -1.493),
                p(0.392, 0.695, -1.432),
                p(0.434, 0.586, -1.293),
            ],
            0.014,
            "wire",
        )
        ring_z(s * 0.247, 0.885, -1.526, 0.03, 0.006, "alloy", 24)
        tube(p(0.248, 0.885, -1.525), p(0.248, 0.887, -1.532), 0.023, "Bakelite", 20)
        # Backlit marker housings and impact frame.
        case(p(0.337, 0.717, -1.375), (0.174, 0.091, 0.054), "rib")
        for j in range(4):
            box(p(0.276 + j * 0.039, 0.714, -1.409), (0.032, 0.053, 0.017), "stop")
        pipe(
            [
                p(0.394, 0.565, -1.33),
                p(0.416, 0.602, -1.429),
                p(0.36, 0.644, -1.506),
                p(0.225, 0.656, -1.522),
                p(0.135, 0.627, -1.502),
            ],
            0.021,
            "wire",
        )
        rod(p(0.349, 0.697, -1.338), p(0.347, 0.653, -1.498), 0.014, "wire")
        pipe(
            [
                p(0.406, 0.551, -1.32),
                p(0.412, 0.481, -1.48),
                p(0.293, 0.396, -1.554),
                p(0.097, 0.397, -1.553),
            ],
            0.021,
            "wire",
        )
        fastener(p(0.108, 0.432, -1.571), -Z, 0.008)
    case((0, 0.768, -1.124), (0.131, 0.131, 0.464), "rib")
    case((0, 0.814, -1.127), (0.091, 0.072, 0.389), "amber")
    for i in range(6):
        box((0, 0.849, -0.982 - 0.049 * i), (0.062, 0.012, 0.014), "wire")
    case((0, 0.402, -1.545), (0.268, 0.154, 0.039), "Bakelite")
    skin.badge("plate", (0, 0.403, -1.57), (-0.239, 0, 0), (0, -0.115, 0))
    # Snap-retained cooler tank above the crawl skid.
    case((0, 0.608, -1.372), (0.29, 0.079, 0.117), "wire")
    for s in SIDES:
        pipe(
            [
                (s * 0.134, 0.591, -1.415),
                (s * 0.157, 0.618, -1.467),
                (s * 0.142, 0.628, -1.516),
                (s * 0.107, 0.644, -1.524),
            ],
            0.015,
            "wire",
        )
    tube((-0.14, 0.629, -1.505), (0.14, 0.629, -1.505), 0.022, "wire")
    # A ventilated kick plate and a fabric tow eye on the lower front brace.
    solid(
        [(-0.256, 0.471, 1.473), (0.256, 0.471, 1.473), (0.184, 0.312, 1.279), (-0.184, 0.312, 1.279)],
        (0, -0.01, -0.027),
        "alloy",
    )
    for i in range(-3, 4):
        box((i * 0.044, 0.408, 1.399), (0.021, 0.126, 0.014), "rib", rot(0.867))
    pipe(
        [
            (-0.089, 0.522, 1.477),
            (-0.092, 0.507, 1.538),
            (-0.076, 0.476, 1.559),
            (-0.037, 0.473, 1.559),
            (-0.03, 0.518, 1.48),
        ],
        0.011,
        "cherry",
    )
    skin.finish("RailCarrier")
