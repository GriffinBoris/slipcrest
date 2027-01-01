"""Grow dunes on a square periodic bed, whose rows run from north to south.

The wind speeds up over a rising slope and carries more sand, so the back of a dune climbs
gently to a sharp crest. Behind the crest the air is still: the sand drops there and slides, and
beyond it the ground lies low and flat. Where sand is thin, crescents cross a bare floor. The
air takes a while to load up with sand, and that length sets the size of the dunes: a strong
wind over years heaps great ones, and lighter air then grows smaller ones on their backs."""
import ctypes, pathlib, subprocess, tempfile
import numpy as np
HERE = pathlib.Path(__file__).parent; lib = pathlib.Path(tempfile.mkdtemp()) / 'land.dylib'
subprocess.run(['cc', '-O3', '-ffast-math', '-shared', '-fPIC', str(HERE / 'land.c'), '-o', str(lib)], check=True)
C = ctypes.CDLL(str(lib)); P = lambda a: a.ctypes.data_as(ctypes.c_void_p); f = ctypes.c_float; f32 = np.float32
# The bed as each of the four quarters sees it, with the wind along the rows, and back again:
# from the north, the west, the south and the east.
FACE = (lambda a: a, lambda a: a.T, lambda a: a[::-1], lambda a: a.T[::-1]); BACK = FACE[:3] + (lambda a: a[::-1].T,)


def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)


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


def blow(h, east, south, power, turns, cell, reach, A=3.2, B=1.9, still=.6, land=.2, roll=.7, broad=0):
    """One season. east and south say where the wind goes at every place, power how much sand it
    carries there, and turns how far it sways to one side in cells per row, for every march over the bed.

    How much faster it blows depends on how steep a dune is, not on how high. A lifts the wind at
    the crest and B ahead of it, which is what makes dunes grow. Below still no sand moves."""
    e, s = float(east.mean()), float(south.mean()); quarter = (0 if s > 0 else 2) if abs(s) > abs(e) else (1 if e > 0 else 3)
    view = lambda a: np.ascontiguousarray(FACE[quarter](a), f32).copy(); h, power, east, south = map(view, (h, power, east, south)); n = len(h)
    ahead, aside = {0: (south, east), 1: (east, south), 2: (-south, east), 3: (-east, south)}[quarter]; sway = np.ascontiguousarray((aside / ahead.clip(.3)).clip(-1.6, 1.6), f32)
    flux = power[0].copy(); felt = np.empty_like(h); turns = np.asarray(turns, f32)
    kz = f32(2 * np.pi / cell) * np.fft.fftfreq(n).astype('f')[:, None]; kx = f32(2 * np.pi / cell) * np.fft.rfftfreq(n).astype('f'); k = np.hypot(kx, kz); k[0, 0] = 1
    round_ = 1 / (1 + (1.5 * cell * k) ** 2)
    if broad: round_ *= (broad * k) ** 2 / (1 + (broad * k) ** 2)
    back = lambda a: np.fft.irfft2(a.astype('F'), h.shape)
    for turn in range(0, len(turns), 4):
        part = turns[turn:turn + 4].copy(); more = float(part.mean()); C.lee(P(h), n, P(sway), f(more), P(felt), f(cell), f(land))
        x = sway + f32(more); z = 1 / np.sqrt(1 + x * x); x = x * z; shape = np.fft.rfft2(felt) * round_
        speed = 1 + z * z * back(shape * (A * kz * kz / k)) + 2 * x * z * back(shape * (A * kx * kz / k)) + x * x * back(shape * (A * kx * kx / k)) + z * back(shape * (1j * B * kz)) + x * back(shape * (1j * B * kx))
        load = np.ascontiguousarray(power * ((speed - still) / (1 - still)).clip(0, 3.5) ** 1.5, f32)
        C.blow(P(h), n, P(sway), P(part), len(part), P(load), P(flux), f(cell), f(reach), f(land), f(roll))
    return BACK[quarter](h)


def enlarge(h):
    """Double the resolution of a periodic bed with a cubic filter."""
    for axis in (0, 1):
        a, b, c = np.roll(h, 1, axis), np.roll(h, -1, axis), np.roll(h, -2, axis); between = (9 * (h + b) - a - c) / 16
        h = np.stack([h, between], axis + 1).reshape([n * (2 if i == axis else 1) for i, n in enumerate(h.shape)])
    return h


def lumps(rng, n, passes):
    """Uneven ground for the wind to begin with, about 2 ** passes cells wide."""
    s = soften(rng.standard_normal((n, n)).astype('f'), passes); return s / s.std()


def fit(a, n):
    """A smooth map on a grid of n cells a side."""
    while len(a) > n: a = .25 * (a[::2, ::2] + a[1::2, ::2] + a[::2, 1::2] + a[1::2, 1::2])
    while len(a) < n: a = enlarge(a).clip(a.min(), a.max())
    return a.astype('f')


def field(great, sand, winds, stars, seed, fill=None, push=None, low=None):
    """Dunes on cells of 2 m from maps with cells of 4 m: where the great ones grow, from none to one,
    and how much sand lies there at all. winds are the trade wind and the seasons that break it,
    each as the way it goes in radians from south to east and its strength from place to place.
    stars is where they balance: a map for each star dune, one in its middle. push moves the great dunes
    south by so many metres, low is the share of their height that stays, and fill is where middle
    dunes of their own grow on the flats between."""
    rng = np.random.default_rng(seed); n = len(great); lanes = waves(n, 2, 9, seed + 1, 14); stay = smooth(.1, .6, sand)

    def years(h, cell, rounds, turns, power, winds, sway=.4, loss=3, stay=stay, rng=rng, **how):
        """Every wind in its season, round after round. What leaves the sand for good is gone."""
        ways = [(np.sin(fit(way, len(h))), np.cos(fit(way, len(h))), power * fit(strength, len(h))) for way, strength in winds]; kept = fit(stay, len(h)) ** (loss / rounds)
        for _ in range(rounds):
            for east, south, strength in ways: h = blow(h, east, south, strength, rng.normal(rng.normal(0, sway), .15, turns), cell, **how) * kept
        return h
    # Centuries of trade wind at twice the scale heap the great dunes, and lighter air sharpens them.
    even = lambda way: way.mean() + .5 * (way - way.mean()); trade = [(even(winds[0][0]), np.ones_like(sand))]; k = n // 4
    h = np.maximum((3.5 + 5 * fit(great, k)) * (1 + .4 * waves(k, 1, 5, seed + 2, 14)) + .8 * lumps(rng, k, 2), 0)
    h = np.maximum(enlarge(years(h, 8, 30, 12, 6, trade, .45, 0, reach=20, roll=0)) * 2, 0); h *= (1.15 + .35 * fit(great, n // 2)) * fit(sand, n // 2)
    h = years(h, 8, 5, 12, 6, trade, .45, 0, reach=20, A=2, B=1, roll=0)
    # Where three winds cancel out, the sand they bring stays and grows arms.
    if len(stars):
        h += 60 * fit(sum(s ** 2 for s in stars), n // 2) * (1 + .2 * lumps(rng, n // 2, 2)); near = fit(1 - np.prod([1 - smooth(.12, .5, s) for s in stars], 0), n // 2)
        for _ in range(40):
            for wind in rng.permutation(3): way = fit(even(winds[wind][0]), n // 2) + rng.normal(0, .3); h = blow(h, np.sin(way), np.cos(way), 6 * near, rng.normal(0, .1, 4), 8, 20, roll=.5)
    if push is not None:
        row = (np.arange(n // 2)[:, None] - fit(push, n // 2) / 8) % (n // 2); j = row.astype(int); at = np.arange(n // 2); h = ((1 - row + j) * h[j, at] + (row - j) * h[(j + 1) % (n // 2), at]).astype('f') * fit(low, n // 2)
    # Middle dunes on their backs and in the flats between. Such a wind feels what is as long as they are.
    h = np.maximum(enlarge(h), 0); h = np.maximum(h + sand * (2.5 * (1 + .9 * lanes).clip(0, 2.2) + .27 * lumps(rng, n, 4) * (h + 1).clip(0, 3)), 0); how = dict(reach=8, roll=.5, land=.4, broad=50)
    h = years(h, 4, 9, 8, 3, winds, **how); h = years(h, 4, 7, 8, 3, winds, A=1.5, B=.6, **how)
    if fill is not None:
        # The flats that are left get sand of their own, but where small dunes stand already they stay.
        # The wind there turns from one flat to the next and hardly within one, so these dunes keep
        # broad backs, curve and fork, and each flat looks its own way.
        south, east = np.gradient(soften(h, 4), 4.); own = np.random.default_rng(seed + 7); swirl = .6 * waves(n, 2, 4, seed + 7, 14)
        old = smooth(.25, .7, np.sqrt(soften((h - soften(h, 3)) ** 2, 4))); flat = smooth(.23, .1, np.hypot(south, east)) * fill * (1 - .8 * old)
        turned = [(way + swirl, np.maximum(strength, .8) if i == 0 else np.maximum(.2 * strength, .07)) for i, (way, strength) in enumerate(winds)]
        more = years(np.maximum(flat * 5 * (1 + .55 * lumps(own, n, 4)), 0), 4, 11, 8, 3.2, turned, .28, 2, smooth(.05, .6, flat), own, reach=8, A=2.7, B=1.4, roll=.4, land=.3)
        # Loose sand lies on and between them, for the light wind at the end. What blows over a great
        # crest comes down in its lee, where nothing moves, and hides the edge of the floor.
        loose = fill * (1 - old * (1 - smooth(.1, 1, soften(more, 3)))) * 1.3 * (lumps(own, n, 2) - .4).clip(0); h += more
        h = np.maximum(h, stay * (.6 * soften(h, 4) * (1 + .7 * lumps(own, n, 4)) - 2).clip(0, 3.5)) + loose
        stay = np.maximum(stay, smooth(.05, .5, fill))
    # Small ones over everything, and with them the crests of the others turn sharp again. The wind
    # leaves some stretches alone, which stay smooth enough for speed.
    h = np.maximum(enlarge(h), 0); lanes = np.roll(lanes, n // 6, 1); loose = 0 if fill is None else .3 * fit(fill, 2 * n)
    h += (.45 * (1 + .9 * fit(lanes, 2 * n)).clip(0, 2) + loose) * fit(sand, 2 * n) * (1 + .6 * lumps(rng, 2 * n, 3)).clip(0)
    light = [(way, strength * (.25 + .75 * smooth(-.9, .1, lanes))) for way, strength in winds]; how = dict(reach=2.6, land=.3)
    h = years(h, 2, 4, 4, .7, light, stay=stay, **how); return slide(years(h, 2, 5, 4, .7, light, stay=stay, A=1.5, B=.6, **how), 6, 2)
