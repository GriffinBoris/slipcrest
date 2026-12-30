"""Bake the mud that machines and riders carry. The tile covers half a metre.

R is the lumpy thickness of a caked layer, spread evenly from 0 to 1 so that a
threshold also sets its coverage. G falls to 0 along the shrinkage cracks of
dry clay. B holds thrown drops. A drop shows once the splatter passes one minus
its value, so few land at first and more fill in between. A gives each cracked
flake its own number, which decides when it falls off.
Run: python3 tools/mud.py
"""
from pathlib import Path

import numpy as np
from PIL import Image

SIZE = 1024
rng = np.random.default_rng(61204)
f = np.fft.fftfreq(SIZE, d=1 / SIZE)
scale = np.hypot(f[None, :], f[:, None])
y, x = np.mgrid[:SIZE, :SIZE] / SIZE


def noise(low, high, slope=1.4):
    band = np.exp(-(scale / high)**2) * (1 - np.exp(-(scale / low)**2))
    band *= np.maximum(scale, 1)**-slope
    field = np.fft.ifft2(np.fft.fft2(rng.standard_normal((SIZE, SIZE))) * band).real
    return field / field.std()


def spread(field):
    order = np.empty(field.size)
    order[np.argsort(field, axis=None)] = np.linspace(0, 1, field.size)
    return order.reshape(field.shape)


def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def cells(count, bend):
    """Distance to the nearest edge in cell widths, and a number per cell."""
    u = x * count + bend * noise(3, 24)
    v = y * count + bend * noise(3, 24)
    seeds = rng.uniform(.08, .92, (count, count, 2))
    number = spread(rng.random((count, count)))
    i, j = np.floor(u).astype(int), np.floor(v).astype(int)
    steps = [(a, b) for a in range(-2, 3) for b in range(-2, 3)]

    def arm(a, b):
        seed = seeds[(j + b) % count, (i + a) % count]
        return i + a + seed[..., 0] - u, j + b + seed[..., 1] - v

    near, home, own = np.full(u.shape, 9.), np.zeros((2, *u.shape)), np.zeros(u.shape)
    for a, b in steps:
        dx, dy = arm(a, b)
        closer = dx * dx + dy * dy < near
        near = np.where(closer, dx * dx + dy * dy, near)
        home = np.where(closer, (dx, dy), home)
        own = np.where(closer, number[(j + b) % count, (i + a) % count], own)
    edge = np.full(u.shape, 9.)
    for a, b in steps:
        dx, dy = arm(a, b)
        wx, wy = dx - home[0], dy - home[1]
        width = np.hypot(wx, wy)
        gap = ((dx + home[0]) * wx + (dy + home[1]) * wy) / np.maximum(2 * width, 1e-6)
        edge = np.where(width > 1e-6, np.minimum(edge, gap), edge)
    return edge, own


def drops():
    field = np.zeros((SIZE, SIZE))
    # Coarse clods land first. Fine specks fill the space between them.
    for count, small, large in ((45, 13, 28), (420, 5, 13), (4200, 1.4, 5)):
        for _ in range(count):
            r = small * (large / small)**rng.random()
            cx, cy = rng.uniform(0, SIZE, 2)
            turn = rng.normal(np.pi / 2, .7)
            stretch = 1 + max(0, rng.normal(.25, .5))
            n = int(r * stretch * 1.5) + 2
            gy, gx = np.mgrid[-n:n + 1, -n:n + 1]
            along = (gx * np.cos(turn) + gy * np.sin(turn)) / stretch
            across = -gx * np.sin(turn) + gy * np.cos(turn)
            # A drop runs out into a tail and breaks into lobes at its rim.
            across = across * (1 + .3 * along / r)
            angle = np.arctan2(across, along)
            lobes = 1 + .07 * np.sin(2 * angle + rng.uniform(0, 6)) + .045 * np.sin(5 * angle + rng.uniform(0, 6))
            d = np.hypot(along, across) / (r * lobes)
            shape = rng.random()**.8 * (.8 + .2 * np.sqrt(np.clip(1 - d * d, 0, 1))) * smooth(1.12, .88, d)
            rows, columns = (gy + int(cy)) % SIZE, (gx + int(cx)) % SIZE
            field[rows, columns] = np.maximum(field[rows, columns], shape)
    return field


edge, own = cells(17, .16)
inner, _ = cells(37, .35)
crack = np.minimum(smooth(.0, .085, edge), .62 + .38 * smooth(.0, .09, inner))
lumps = spread(noise(3, 22, 1.2) + .34 * noise(16, 60, 1) + .08 * noise(60, 200, .5))
texture = np.stack([lumps, crack, drops(), own], axis=-1)
path = Path(__file__).resolve().parent.parent / "assets/rides/mud.png"
Image.fromarray((np.clip(texture, 0, 1) * 255 + .5).astype(np.uint8), "RGBA").save(path, optimize=True)
print(path, path.stat().st_size)
