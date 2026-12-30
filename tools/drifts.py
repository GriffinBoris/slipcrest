"""Grow the look of open sand between ten and a few hundred metres, as two tiles.

drifts.png is open sand under the wind: short, broken swells of every size with a
long back and a steep front, and the grains sorted between them. slides.png is a
slip face: tongues of sand that ran down it, each cut into the ones before.
Run python3 tools/drifts.py with NumPy and Pillow. It takes about ten seconds.

RG are gradients along the tile, B is the shade of the grains and A the open
sky. Rows run down the wind, or down the slope. Nothing in them is larger than a
quarter of the tile, so a repeat has no landmark, and no light is baked in.
"""
from pathlib import Path
import numpy as np
from PIL import Image

N = 1024
OUT = Path(__file__).resolve().parents[1] / "assets/sand"
GRADE = .5       # Steepest gradient the bytes can hold.
KY, KX = np.fft.fftfreq(N)[:, None], np.fft.rfftfreq(N)[None, :]


def spread(a, across, down):
    return np.fft.irfft2(np.fft.rfft2(a) * np.exp(-2 * np.pi ** 2 * ((KX * across) ** 2 + (KY * down) ** 2)), (N, N))


def noise(rng, across, down):
    wave = spread(rng.normal(size=(N, N)), across, down)
    return (wave - wave.mean()) / wave.std()


def trail(a, length):
    """Carry it down the tile and let it thin out on the way."""
    return np.fft.irfft2(np.fft.rfft2(a) / (1 + 2j * np.pi * KY * length) , (N, N))


def warp(a, by):
    v, u = np.mgrid[:N, :N]
    v, u = v + by[0], u + by[1]
    iv, iu = np.floor(v).astype(int), np.floor(u).astype(int)
    fv, fu = v - iv, u - iu
    at = lambda j, i: a[(iv + j) % N, (iu + i) % N]
    return (at(0, 0) * (1 - fu) + at(0, 1) * fu) * (1 - fv) + (at(1, 0) * (1 - fu) + at(1, 1) * fu) * fv


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def drifts():
    rng = np.random.default_rng(61)
    high, shade = np.zeros((N, N)), np.zeros((N, N))
    # Short, broken swells of every size, wider than they are long. No size
    # stands out, so they never line up into ripples.
    for size in (64, 40, 25, 16, 10, 6, 3.6, 2.2):
        swell = noise(rng, size * .60, size * .34)
        high += .040 * size * swell * (size / 64) ** .12
        shade += (size / 64) ** .28 * (.55 * swell + noise(rng, size * .5, size * .4))
    # Wind pushes each one over: a long back and a short, steep front.
    lean = np.stack([-2.6 * high, np.zeros((N, N))])
    high, shade = warp(high, lean), warp(shade, lean)
    return spread(high, .6, .6), shade / shade.std() + .5 * noise(rng, .7, .7)


def slides():
    rng = np.random.default_rng(907)
    high, shade = np.zeros((N, N)), np.zeros((N, N))
    # Large and early ones first, so that the last small runs lie on top.
    widths = np.sort(rng.pareto(1.6, 330) * 9 + 8)[::-1]
    sway = noise(rng, 30, 90) * 5 + noise(rng, 8, 24) * 1.2
    for w in widths[widths < 80]:
        length = int(min(N * .62, w * rng.uniform(5, 11)))
        u0, v0 = rng.integers(0, N, 2)
        reach = int(w * 1.5) + 3
        v, u = np.mgrid[0:length, -reach:reach + 1].astype(float)
        iv, iu = (v0 + v.astype(int)) % N, (u0 + u.astype(int)) % N
        t = v / length
        # A narrow neck that opens into a rounded toe.
        half = w * (.34 + .5 * t) * np.sqrt(np.clip(1 - ((t - .86) / .14).clip(0) ** 2, 0, 1)) * step(0, .06, t)
        aside = np.abs(u + sway[iv, iu] - sway[v0, u0])
        inside = step(0, 1.6 + .09 * w, half - aside)
        # Hollow behind, thick in front, with a small bank along both sides.
        body = w * (.045 * (t - .45) + .014 * np.exp(-((half - aside) / (1.6 + .16 * w)) ** 2))
        tone = rng.uniform(-1, 1) + .9 * (t - .5)
        high[iv, iu] += inside * (body - .5 * high[iv, iu])
        shade[iv, iu] += inside * .8 * (tone - shade[iv, iu])
    # Between them the sand lies smooth. Runnels on all of it look like a blur.
    grain = noise(rng, 1.6, 3) + .8 * noise(rng, .8, 1.2)
    return spread(high, .8, .8) + .035 * grain, shade / shade.std() + .5 * grain


def openness(h):
    sky = np.zeros_like(h)
    for a in np.arange(12) * np.pi / 6:
        rise = np.zeros_like(h)
        for d in (1.5, 3, 5, 8, 13, 21):
            rise = np.maximum(rise, (np.roll(h, (int(round(d * np.sin(a))), int(round(d * np.cos(a)))), (0, 1)) - h) / d)
        sky += 1 / (1 + rise * rise)
    return sky / 12


if __name__ == "__main__":
    for name, (h, shade) in (("drifts", drifts()), ("slides", slides())):
        shade = (shade - shade.mean()) / shade.std()
        gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / 2
        gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / 2
        out = np.stack([gx / GRADE / 2 + .5, gy / GRADE / 2 + .5, .5 + shade / 6, openness(h)], -1)
        print("%s: slope rms %.3f max %.2f, clipped %.4f, sky %.2f" % (name, np.sqrt((gx * gx + gy * gy).mean()),
              np.hypot(gx, gy).max(), np.mean((out < 0) | (out > 1)), out[..., 3].min()))
        Image.fromarray(np.round(np.clip(out, 0, 1) * 255).astype(np.uint8), "RGBA").save(OUT / (name + ".png"), optimize=True)
