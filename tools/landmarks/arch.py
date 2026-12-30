"""A natural bridge of sandstone across one of the Painted Slots.

Run python3 tools/landmarks/arch.py. Its ends run far into both walls, so it fits
whatever the survey makes of them. X goes across the canyon, Z along it.
"""
from kit import *

# The shade of the walls. Bring it in line with the ground shader.
TINT = (0.36, 0.26, 0.25)
RISE, SPAN = 11.5, 10.5


def line(t):
    """The middle of the span from one wall to the other, for t from -1 to 1."""
    x = SPAN * np.sin(t * np.pi / 2) * (1 + 0.12 * np.abs(t) ** 3)
    y = RISE - 0.9 - 13.0 * np.abs(t) ** 2.7 + 0.7 * t
    return x, y


def span(kit):
    kit.part("arch", 0, chunk=9)
    kit.use(SANDSTONE, 0.35, TINT)
    t = np.linspace(-1.12, 1.12, 140)
    a = np.linspace(0, 2 * np.pi, 125)
    x, y = line(t)
    d = unit(np.stack([np.gradient(x), np.gradient(y)], -1))
    out = np.stack([-d[:, 1], d[:, 0]], -1)
    out *= np.sign(out[:, 1:2] * 1 + 1e-9)
    # Thick at the walls and slender where the wind has worked longest.
    thick = mix(1.25, 3.0, smooth(0.15, 1.0, np.abs(t))) * (1 + 0.10 * noise(t[:, None] * (1, 0) * 4, 1.0, 11, 2))
    deep = mix(2.5, 5.2, smooth(0.0, 1.0, np.abs(t + 0.08))) * (1 + 0.14 * noise(t[:, None] * (1, 0) * 4, 1.2, 12, 2))
    A = a[None]
    c, s = np.cos(A), np.sin(A)
    # Square with worn corners.
    r = (np.abs(c) ** 3.2 + np.abs(s) ** 3.2) ** (-1 / 3.2)
    up, side = s * r * thick[:, None], c * r * deep[:, None] + (0.9 * noise(t[:, None] * (1, 0) * 3, 1.0, 13, 2))[:, None]
    # The underside is hollowed.
    up = np.where(s < 0, up * (0.80 + 0.20 * np.abs(c)), up)
    p = np.stack([x[:, None] + out[:, :1] * up, y[:, None] + out[:, 1:] * up, side], -1)

    # Beds run level through the whole bridge and weather back by their own hardness.
    rng = np.random.default_rng(21)
    warp = 0.55 * noise(p, 9.0, 14, 2) + 0.05 * p[..., 2] + 0.03 * p[..., 0]
    q = (p[..., 1] + warp) / 0.62
    i, g = np.floor(q).astype(int), q - np.floor(q)
    hard = rng.uniform(0, 1, 97)[i % 97]
    worn = 0.72 * hard ** 1.6 * (1 - np.abs(2 * g - 1) ** 7) + 0.10 * (1 - smooth(0, 0.16, np.minimum(g, 1 - g)))
    fine = np.abs((p[..., 1] + warp) / 0.17 % 1 - 0.5)
    face = np.abs(c) * r > 0.55
    push = (-worn - 0.05 * fine) * mix(0.12, 1.0, face.astype(float))
    # Hollows of the wind, and blocks that broke out along joints.
    push = push - 0.45 * np.clip(noise(p, 3.4, 15, 2) - 0.30, 0, 1) + 0.09 * noise(p, 1.1, 16, 4)
    joint = p[..., 0] / 2.7 + 0.25 * noise(p, 5.0, 17, 2)
    near = np.minimum(joint % 1, 1 - joint % 1)
    push = push - 0.22 * np.exp(-(near / 0.035) ** 2)
    push = push + 0.24 * (rng.random(97)[np.floor(joint).astype(int) % 97] - 0.5)
    normal = unit(np.stack([out[:, :1] * s, out[:, 1:] * s, c * np.ones_like(up)], -1))
    p = p + normal * push[..., None]
    p[:, -1] = p[:, 0]
    points, f = p.reshape(-1, 3), grid(*p.shape[:2])
    f = f if (lean(points, f) * normal.reshape(-1, 3)).sum() > 0 else f[:, ::-1]
    n = lean(points, f).reshape(p.shape)
    n[:, 0] = n[:, -1] = unit(n[:, 0] + n[:, -1])
    kit.add(points, f, np.stack([np.broadcast_to(x[:, None], up.shape), p[..., 1] + p[..., 2]], -1), n)
    # A chain of rounded boxes.
    knots = np.linspace(-1.1, 1.1, 13)
    for a0, a1 in zip(knots, knots[1:]):
        m = (a0 + a1) / 2
        (x0, y0), (x1, y1) = line(a0), line(a1)
        long = np.hypot(x1 - x0, y1 - y0)
        ux = np.array(((x1 - x0) / long, (y1 - y0) / long, 0))
        th, de = np.interp(m, t, thick), np.interp(m, t, deep)
        with kit.at(((x0 + x1) / 2, (y0 + y1) / 2, 0), np.stack([ux, np.cross(Z, ux), Z])):
            ball = 0.55 * th
            kit.solid((0, 0, 0), (long / 2, 0.88 * th - ball, 0.93 * de - ball), ball)


def arch():
    kit = Kit("arch", 81)
    span(kit)
    kit.bake(samples=110, ground=0.40)
    kit.write(0.03)


if __name__ == "__main__":
    arch()
