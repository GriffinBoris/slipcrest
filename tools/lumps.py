"""Grow the small relief of open ground, as two repeating tiles.

clods.png holds broken lumps that lie in colonies, for mud and gravel.
hollows.png holds loose sand after feet and wind: rounded hollows that meet in
soft crests, and the ripples that wind has grown on them since. Run
python3 tools/lumps.py with NumPy and Pillow. It takes about 20 seconds.

R is height, GB its gradient and A the sky left open. Heights are fractions of
the tile, so the shader can lay a field at any size. No light is baked in.
"""
from pathlib import Path
import numpy as np
from PIL import Image

N = 1024
OUT = Path(__file__).resolve().parents[1] / "assets/ground"
HEIGHT = .024    # Tile widths from the lowest hollow to the tallest mound.
GRADE = 1.1      # Steepest gradient the bytes can hold.
WIND = (-.357, .934)    # Downwind, as in SandSimulation.Wind.
CRESTS = 72      # Ripples across the tile, about a hand apart.
RIPPLE = .5      # Pixels, for a crest of unit height.


def noise(rng, length):
    k = np.hypot(np.fft.rfftfreq(N)[None, :], np.fft.fftfreq(N)[:, None]) * length
    wave = np.fft.irfft2(np.fft.rfft2(rng.normal(size=(N, N))) * np.exp(-.5 * k * k * 9), (N, N))
    return wave / wave.std()


def blur(a, s):
    k = np.hypot(np.fft.rfftfreq(N)[None, :], np.fft.fftfreq(N)[:, None])
    return np.fft.irfft2(np.fft.rfft2(a) * np.exp(-2 * (np.pi * k * s) ** 2), (N, N))


def clods():
    rng = np.random.default_rng(40817)
    # Lumps gather in loose colonies and leave smooth sand between them.
    colony = noise(rng, 170) + .55 * noise(rng, 70)
    bend = np.stack([noise(rng, 26), noise(rng, 26)]) * 2.6 + np.stack([noise(rng, 9), noise(rng, 9)]) * 1.1
    high = np.zeros((N, N))
    for _ in range(5200):
        x, y = rng.integers(0, N, 2)
        r = 3.4 * rng.pareto(1.55) + 3.4
        if r > 46 or colony[y, x] < rng.normal(.15, .55):
            continue
        # A mound is steeper on its sheltered side and trails off down the wind.
        reach = int(r * 2.6) + 6
        gy, gx = np.mgrid[-reach:reach + 1, -reach:reach + 1]
        iy, ix = (y + gy) % N, (x + gx) % N
        u, v = gx + bend[0][iy, ix], gy + bend[1][iy, ix]
        turn = rng.normal(0, .45)
        u, v = u * np.cos(turn) - v * np.sin(turn), u * np.sin(turn) + v * np.cos(turn)
        tail = np.where(v > 0, 1 + .85 * rng.random(), .82)
        d = np.hypot(u * rng.uniform(.82, 1.25), v / tail) / r
        dome = np.clip(1 - d * d, 0, 1) ** 1.6
        tall = r * rng.uniform(.12, .27) * (1 - .45 * min(1, r / 46))
        patch = high[iy, ix]
        lifted = tall * dome
        # A softened maximum: neighbours lean on each other instead of adding up.
        soft = .6
        high[iy, ix] = np.where(lifted > 0, soft * np.logaddexp(patch / soft, lifted / soft) - soft * np.log(2)
                                * np.exp(-abs(patch - lifted) / soft), patch)
    # Wind digs a shallow moat beside whatever stands in it.
    high -= .55 * blur(high, 13)
    high += .55 * noise(rng, 34) + .16 * noise(rng, 11)
    return blur(high, .8)


def warp(a, by):
    y, x = np.mgrid[:N, :N]
    y, x = y + by[0], x + by[1]
    iy, ix = np.floor(y).astype(int), np.floor(x).astype(int)
    fy, fx = y - iy, x - ix
    at = lambda j, i: a[(iy + j) % N, (ix + i) % N]
    return (at(0, 0) * (1 - fx) + at(0, 1) * fx) * (1 - fy) + (at(1, 0) * (1 - fx) + at(1, 1) * fx) * fy


def hollows():
    rng = np.random.default_rng(77123)
    colony = noise(rng, 150) + .5 * noise(rng, 60)
    worked = np.clip(.60 + .40 * colony, .12, 1.1)
    bend = np.stack([noise(rng, 40), noise(rng, 40)]) * 4
    # Waves folded near zero. The fold is a rounded crest between two bowls, and
    # no slope is steeper than loose sand can hold.
    bowls = lambda length, soft: warp(-np.sqrt(noise(rng, length) ** 2 + soft), bend)
    high = 3.6 * bowls(31, .22) + 1.05 * bowls(17, .3)
    high = blur(worked * (high - high.mean()) + 1.6 * noise(rng, 60), 1.6)
    return high + ripples(rng, high)


def ripples(rng, high):
    """Wind ripples that know the ground: a Swift-Hohenberg field in the wind.

    Crests grow where the ground faces the wind or stands proud of it, bend and
    fork on the way, and die in the lee and at the bottom of a hollow.
    """
    ky, kx = np.fft.fftfreq(N)[:, None] * N, np.fft.rfftfreq(N)[None, :] * N
    along, across = kx * WIND[0] + ky * WIND[1], kx * WIND[1] - ky * WIND[0]
    # One wavelength, and crests that lie across the wind and resist turning.
    settle = 3.2 * ((along ** 2 + across ** 2) / CRESTS ** 2 - 1) ** 2 + 3 * (across / CRESTS) ** 2
    shape = blur(high, 7)
    gx = (np.roll(shape, -1, 1) - np.roll(shape, 1, 1)) / 2
    gy = (np.roll(shape, -1, 0) - np.roll(shape, 1, 0)) / 2
    windward = gx * WIND[0] + gy * WIND[1]
    proud = shape - blur(high, 55)
    grow = np.clip(-.12 + 4.6 * windward + .05 * proud + .34 * noise(rng, 80), -.9, .5)
    u = .1 * blur(rng.normal(size=(N, N)), 2)
    dt = .35
    for step in range(240):
        # Gusts keep nudging the crests, so they never line up for good.
        if step % 12 == 0 and step < 200:
            u += .30 * noise(rng, 5) * (grow > -.3)
        force = u + dt * (grow * u + .35 * u * u - u ** 3)
        u = np.fft.irfft2(np.fft.rfft2(force) / (1 + dt * settle), (N, N))
    # Grains avalanche down the sheltered face, so each crest leans downwind.
    u = warp(u, np.stack([-WIND[1] * u, -WIND[0] * u]) * 2.6)
    u = warp(u, np.stack([noise(rng, 58), noise(rng, 58)]) * 5)
    u -= blur(u, 20)
    print("ripples: %.2f px rms on %.0f%% of the tile" % (RIPPLE * u.std(), 100 * np.mean(blur(u * u, 14) > .05)))
    return RIPPLE * u


def openness(h):
    """Mean cosine-weighted sky over sixteen directions."""
    sky = np.zeros_like(h)
    for a in np.arange(16) * np.pi / 8:
        rise = np.zeros_like(h)
        for d in (1.5, 3, 5, 8, 13, 21, 34):
            shift = np.roll(h, (int(round(d * np.sin(a))), int(round(d * np.cos(a)))), (0, 1))
            rise = np.maximum(rise, (shift - h) / d)
        sky += 1 / (1 + rise * rise)
    return sky / 16


if __name__ == "__main__":
    for name, h in (("clods", clods()), ("hollows", hollows())):
        h -= np.median(h)
        span = HEIGHT * N
        gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / 2
        gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / 2
        steep = np.hypot(gx, gy)
        out = np.stack([h / span + .5, gx / GRADE / 2 + .5, gy / GRADE / 2 + .5, openness(h)], -1)
        print("%s: height %.1f..%.1f px of %.1f, slope rms %.3f max %.2f, clipped %.4f" % (
            name, h.min(), h.max(), span, np.sqrt((steep ** 2).mean()), steep.max(), np.mean((out < 0) | (out > 1))))
        Image.fromarray(np.round(np.clip(out, 0, 1) * 255).astype(np.uint8), "RGBA").save(OUT / (name + ".png"), optimize=True)
