"""Grow dunes on a square periodic bed. The wind blows along the rows, from the first to the last.

It speeds up over a rising slope and carries more sand, so the back of a dune climbs gently to
a sharp crest. Behind the crest the air is still: the sand drops there and slides, and beyond
it the ground lies low and flat. Where sand is thin, crescents cross a bare floor."""
import ctypes, pathlib, subprocess, tempfile
import numpy as np
HERE = pathlib.Path(__file__).parent; lib = pathlib.Path(tempfile.mkdtemp()) / 'land.dylib'
subprocess.run(['cc', '-O3', '-ffast-math', '-shared', '-fPIC', str(HERE / 'land.c'), '-o', str(lib)], check=True)
C = ctypes.CDLL(str(lib)); P = lambda a: a.ctypes.data_as(ctypes.c_void_p); f = ctypes.c_float; f32 = np.float32


def waves(cells, low, high, seed, count=12):
    """Noise from whole numbers of cycles, so the edges meet."""
    rng = np.random.default_rng(seed); u = np.arange(cells, dtype='f') * f32(2 * np.pi / cells); values = np.zeros((cells, cells), 'f')
    for theta, scale, bias in zip(rng.uniform(0, 2 * np.pi, count), rng.uniform(low, high, count), rng.uniform(0, 2 * np.pi, count)):
        values += np.cos(round(np.cos(theta) * scale) * u + f32(bias) + round(np.sin(theta) * scale) * u[:, None])
    return values * f32(np.sqrt(2 / count))


def soften(h, passes):
    """Widening binomial filter. Each pass doubles the reach."""
    for i in range(passes):
        for axis in (0, 1): h = (np.roll(h, 1 << i, axis) + 2 * h + np.roll(h, -(1 << i), axis)) * f32(.25)
    return h


def slide(h, passes, cell, limit=.61):
    """Let sand steeper than the angle of repose run down."""
    h = np.ascontiguousarray(h, f32).copy(); C.rest(P(h), len(h), passes, f(cell), f(limit)); return h


def blow(h, winds, supply, cell, A=3.2, B=1.9, reach=20, still=.6):
    """March the wind over the bed once for each lateral drift in cells per row.

    How much faster it blows depends on how steep a dune is, not on how high. A lifts the wind at
    the crest and B ahead of it, which is what makes dunes grow. Below still no sand moves."""
    h, supply, winds = (np.ascontiguousarray(a, f32).copy() for a in (h, supply, winds)); n = len(h); flux = supply[0].copy(); felt = np.empty_like(h)
    kz = f32(2 * np.pi / cell) * np.fft.fftfreq(n).astype('f')[:, None]; kx = f32(2 * np.pi / cell) * np.fft.rfftfreq(n).astype('f'); k = np.hypot(kx, kz); k[0, 0] = 1
    for turn in range(0, len(winds), 4):
        part = winds[turn:turn + 4].copy(); sway = float(part.mean()); C.lee(P(h), n, f(sway), P(felt), f(cell)); along = (kz + sway * kx) / f32(np.hypot(1, sway))
        speed = 1 + np.fft.irfft2(np.fft.rfft2(felt) * ((A * along ** 2 / k + 1j * B * along) / (1 + (1.5 * cell * k) ** 2)).astype('F'), h.shape)
        load = np.ascontiguousarray(supply * ((speed - still) / (1 - still)).clip(0, 3.5) ** 1.5, f32)
        C.blow(P(h), n, P(part), len(part), P(load), P(flux), f(cell), f(reach))
    return h


def enlarge(h):
    """Double the resolution of a periodic bed with a cubic filter."""
    for axis in (0, 1):
        a, b, c = np.roll(h, 1, axis), np.roll(h, -1, axis), np.roll(h, -2, axis); between = (9 * (h + b) - a - c) / 16
        h = np.stack([h, between], axis + 1).reshape([n * (2 if i == axis else 1) for i, n in enumerate(h.shape)])
    return h


def seasons(rng, count):
    """The wind swings between two quarters and never blows from quite the same."""
    return rng.normal(-.3 + np.where(np.arange(count) // 12 % 2, .35, -.35), .45)


def seeds(rng, n):
    s = soften(rng.standard_normal((n, n)).astype('f'), 2); s -= soften(s, 4); return s / s.std()


def field(great, sand, seed, turns=360):
    """Dunes on cells of 4 m. Both maps have cells of 8 m: where the great dunes grow, from none
    to one, and how much sand lies there at all."""
    rng = np.random.default_rng(seed); n = len(great); k = n // 2; supply = lambda n: np.full((n, n), 6, 'f')
    # Years of wind at twice the scale.
    sheet = (3.5 + 5 * great[::2, ::2]) * (1 + .4 * waves(k, 1, 5, seed + 3, 14))
    bed = np.maximum(enlarge(blow(np.maximum(sheet + .8 * seeds(rng, k), 0), 1.2 * seasons(rng, turns), supply(k), 8)) * 2, 0)
    # Higher and with sharper crests, and thinner toward the edge of the sand.
    bed = blow(bed * (1.15 + .35 * great) * sand, seasons(rng, 60), supply(n), 8, 2, 1)
    return slide(blow(np.maximum(enlarge(bed), 0), seasons(rng, 12), supply(2 * n) * .5, 4, 2, 1), 8, 4)
