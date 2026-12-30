"""Grow dunes on a square periodic bed. The wind blows along the rows, from the first to the last.

Each pass carries sand across the bed, speeds up over windward slopes, drops its load in the
lee of a crest and lets steep faces slide. Where sand is plentiful it builds long ridges with
smaller dunes on their backs. Where the sheet runs thin, crescents cross a bare floor."""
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


def blow(h, winds, supply, cell):
    """March the wind over the bed once for each lateral drift in cells per row."""
    h, supply, winds = (np.ascontiguousarray(a, f32).copy() for a in (h, supply, winds)); flux = supply[0].copy()
    for turn in range(0, len(winds), 6):
        part = winds[turn:turn + 6].copy(); level = np.ascontiguousarray(soften(h, 5 if cell == 8 else 6), f32)
        C.blow(P(h), len(h), P(part), len(part), P(supply), P(level), P(flux), f(cell))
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


def field(great, sand, seed, turns=(110, 170, 200), swing=1.):
    """Dunes on cells of 4 m. Both maps have cells of 8 m: where the great dunes grow, from none
    to one, and how much sand lies there at all."""
    rng = np.random.default_rng(seed); n = len(great); bed = 0
    # The same wind at four times and at twice the scale.
    for k, scale in ((n // 4, 4), (n // 2, 2)):
        sheet = np.maximum(9.5 * (1 + .42 * waves(k, 1, 4, seed + scale, 14)), 1.2); supply = np.clip(7.6 * (1 + .2 * waves(k, 1, 3, seed + scale + 7)), 5.2, 10)
        high = blow(np.maximum(sheet + 1.6 * seeds(rng, k), 0), swing * seasons(rng, turns[scale == 2]), supply, 8) * scale
        for _ in range(scale // 2): high = enlarge(high)
        bed = bed + high * (.8 if scale == 4 else .6)
    sheet = np.maximum((4.2 + 2.6 * great) * (1 + .5 * waves(n, 2, 7, seed + 3, 14)), .25); supply = np.clip((6.3 + 1.6 * great) * (1 + .2 * waves(n, 1, 4, seed + 5)), 4.4, 10)
    bed = blow(great * bed + np.maximum(sheet + 1.3 * seeds(rng, n), 0), swing * seasons(rng, turns[2]), supply, 8)
    # Thin the sand out toward the edge and let the wind draw the last dunes there.
    bed = blow(bed * sand, swing * seasons(rng, 24), supply * (.35 + .65 * sand), 8)
    return slide(blow(np.maximum(enlarge(bed), 0), swing * seasons(rng, 12), enlarge(supply) * .5, 4), 8, 4)
