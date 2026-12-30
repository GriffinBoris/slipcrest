"""Grow the boiling face of a dust storm as one repeating tile.

Each puff carries smaller puffs on its surface, four generations deep, like a
cauliflower. Run python3 tools/billow.py with NumPy and Pillow. It takes about
five seconds.

R is height, GB its gradient and A the light that reaches into the creases.
Heights are fractions of the tile, so the shader can lay it at any size.
"""
from pathlib import Path
import numpy as np
from PIL import Image

N = 1024
OUT = Path(__file__).resolve().parents[1] / "assets/sky/billow.png"
# Puffs in a generation, their smallest and largest radius in pixels, and how
# deep each sits in the one that carries it, in radii.
GENERATIONS = (30, 105, 190, 0), (190, 38, 76, .55), (1100, 15, 31, .68), (4200, 8, 14, .8)
GRADE = 1.6      # Steepest gradient the bytes can hold.


def blur(a, s):
    k = np.hypot(np.fft.rfftfreq(N)[None, :], np.fft.fftfreq(N)[:, None]) * s
    return np.fft.irfft2(np.fft.rfft2(a) * np.exp(-2 * np.pi**2 * k * k), (N, N))


def scatter(rng, count):
    """Even but irregular centres: a jittered grid that wraps."""
    side = int(np.ceil(np.sqrt(count)))
    cell = np.stack(np.meshgrid(np.arange(side), np.arange(side)), -1).reshape(-1, 2)
    return (cell + rng.uniform(-.1, 1.1, cell.shape)) * N / side


def grow():
    rng = np.random.default_rng(2207)
    height = np.zeros((N, N))
    for count, small, large, sunk in GENERATIONS:
        base = height.copy()
        for x, y in scatter(rng, count):
            r = rng.uniform(small, large)
            reach = np.arange(-int(r), int(r) + 1)
            cols, rows = (int(x) + reach) % N, (int(y) + reach) % N
            stretch = rng.uniform(.8, 1.25)
            d = (reach[None, :] * stretch) ** 2 + (reach[:, None] / stretch) ** 2
            dome = np.sqrt(np.maximum(0, r * r - d))
            seat = base[int(y) % N, int(x) % N] - sunk * r
            window = np.ix_(rows, cols)
            height[window] = np.where(dome > 0, np.maximum(height[window], seat + dome), height[window])
        height = blur(height, .03 * large + .8)
    return height


def main():
    height = grow()
    height = (height - height.min()) / np.ptp(height)
    metres = height * .19 * N
    gx = (np.roll(metres, -1, 1) - np.roll(metres, 1, 1)) / 2
    gy = (np.roll(metres, -1, 0) - np.roll(metres, 1, 0)) / 2
    crease = sum(np.maximum(0, blur(metres, s) - metres) / s for s in (4, 11, 30))
    light = np.exp(-1.05 * blur(crease, 1.2))
    bytes_ = np.stack([height, .5 + .5 * gx / GRADE, .5 + .5 * gy / GRADE, light], -1)
    Image.fromarray((np.clip(bytes_, 0, 1) * 255 + .5).astype(np.uint8), "RGBA").save(OUT, optimize=True)
    print(OUT.name, OUT.stat().st_size // 1024, "KiB, steepest", round(float(np.hypot(gx, gy).max()), 2))


main()
