"""Grow the open desert, 16.384 km square, and bake its two sun horizons.

Wind does the shaping. Each pass carries sand across the whole periodic map,
speeds up over windward slopes, drops its load in the lee of a crest and lets
steep faces slide. Deep sand gathers into long ridges that fork and rejoin.
Where the sheet runs thin, separate crescents cross a bare floor.

Launch Valley and the delivery roads around it are prepared ground with timed
courses. launch_valley.npy keeps their heights, in the units of erg.bin.
"""
import sys
from pathlib import Path

import numpy as np

N = 4096
STEP = 4
SIZE = N * STEP
tau = 2 * np.pi
ROOT = Path(__file__).resolve().parent
OUT = ROOT.parent / 'assets/sand'
f32 = np.float32

def smooth(a, b, x):
    t = np.clip((x-a)/(b-a), 0, 1)
    return t*t*(3-2*t)


def waves(cells, low, high, seed, count=12):
    # Whole numbers of cycles on each axis meet without a seam at the edge.
    rng = np.random.default_rng(seed)
    u = np.arange(cells, dtype='f')*f32(tau/cells)
    values = np.zeros((cells, cells), 'f')
    for theta, scale, bias in zip(
        rng.uniform(0, tau, count), rng.uniform(low, high, count), rng.uniform(0, tau, count)
    ):
        x = round(np.cos(theta)*scale)*u + f32(bias)
        z = round(np.sin(theta)*scale)*u[:, None]
        values += np.cos(z)*np.cos(x) - np.sin(z)*np.sin(x)
    return values*f32(np.sqrt(2/count))


def soften(h, passes):
    """Widening binomial filter. Each pass doubles the reach."""
    for i in range(passes):
        for axis in (0, 1):
            h = (np.roll(h, 1 << i, axis)+2*h+np.roll(h, -(1 << i), axis))*f32(.25)
    return h


def basin(cells):
    """The bedrock swells and old compound ridges the dunes travel over."""
    u = np.arange(cells, dtype='f')*f32(tau/cells)
    v = u[:, None]
    floor = 24 + 8*np.cos(2*u+v+1.4) + 6*np.sin(3*v-2*u+.7) + 3*np.cos(8*u-7*v)
    broad, drift = waves(cells, 6, 18, 841), waves(cells, 19, 45, 2821)
    mass = smooth(-1.1, 1.2, broad+.34*drift)
    cycle = np.mod((29*v-10*u)/tau + .115*broad + .042*drift, 1)
    lee = .215 + .035*np.sin(7*u+v)
    spine = np.where(cycle < lee, 1-cycle/lee, (cycle-lee)/(1-lee))**1.33
    return soften(floor + (5+34*mass)*spine + 2.3*broad, 3)


def slide(h, passes, cell, limit=.61):
    # Pass a quarter of the excess over the angle of repose to the lower cell.
    for _ in range(passes):
        for dz, dx in [(1, 0), (0, 1), (1, 1), (1, -1)]:
            rest = f32(limit*cell*np.hypot(dx, dz))
            fall = np.roll(h, (dz, dx), (0, 1))-h
            fall -= np.clip(fall, -rest, rest)
            fall *= f32(.25)
            h = h+fall-np.roll(fall, (-dz, -dx), (0, 1))
    return h


def blow(h, winds, supply, cell):
    """March the wind over the bed once for each lateral drift in cells per row."""
    n = len(h)
    settle, lift = f32(1-np.exp(-cell/9)), f32(1-np.exp(-cell/22))
    grip, shadow = f32(6/cell), f32(.21*cell)
    flux = supply[0].copy()
    level = None
    for turn, sway in enumerate(winds):
        if turn % 6 == 0:
            level = soften(h, 5 if cell == 8 else 6)
        shift = int(np.floor(sway))
        part = f32(sway-shift)

        def across(row):
            row = np.roll(row, shift)
            return row+part*(np.roll(row, 1)-row)

        # Start upwind of the first row, so its shelter wraps with the map.
        before = h[-41].copy()
        shade = np.full(n, -1e3, 'f')
        for z in range(-40, n):
            before = across(before)
            shade = np.maximum(before, across(shade))-shadow
            row = h[z]
            if z < 0:
                before = row
                continue
            flux = across(flux)
            flux += f32(.04)*(np.roll(flux, 1)+np.roll(flux, -1)-2*flux)
            load = supply[z]*np.clip(1+f32(.22)*(row-level[z])+grip*(row-before), 0, 3.4)
            load *= row > shade
            gain = (load-flux)*np.where(load < flux, settle, lift)
            np.minimum(gain, row*f32(.5*cell), out=gain)
            flux += gain
            before = row.copy()
            row -= gain/f32(cell)
        h = slide(h, 2, cell)
    return h


def seasons(rng, count, cell):
    # The wind swings between two quarters and never blows from quite the same.
    quarter = np.where(np.arange(count)//12 % 2, .35, -.35)
    return rng.normal(-.3+quarter, .45)


def sample(h, x, z):
    """Periodic cubic interpolation at fractional cells."""
    i, j = np.floor(x), np.floor(z)
    def weights(t):
        t = t.astype('f')
        return ((1-t)**3/6, (3*t**3-6*t*t+4)/6, (-3*t**3+3*t*t+3*t+1)/6, t**3/6)
    a, b = weights(x-i), weights(z-j)
    i, j = i.astype('i'), j.astype('i')
    result = np.zeros_like(x, dtype='f')
    for dz in range(4):
        for dx in range(4):
            result += a[dx]*b[dz]*h[(j+dz-1) % len(h), (i+dx-1) % len(h)]
    return result


def dunes():
    half = N//2
    rng = np.random.default_rng(4)
    sand = np.maximum(10*(1+.5*waves(half, 4, 16, 77, 14)), .8)
    seeds = soften(rng.standard_normal((half, half)).astype('f'), 2)
    seeds -= soften(seeds, 4)
    supply = np.clip(7.6*(1+.2*waves(half, 3, 9, 913)), 5.2, 10)
    bed = np.maximum(sand+1.6*seeds/seeds.std(), 0)
    bed = blow(bed, seasons(rng, 400, 8), supply, 8)
    # Bend the ridges with the regional wind, then sharpen brinks at 4 m.
    line = np.arange(N, dtype='f')*.5
    turn, stray = 30*waves(N, 2, 5, 51), 26*waves(N, 2, 5, 52)
    fine = np.maximum(sample(bed, line[None]+stray, line[:, None]+turn), 0)
    fine = blow(fine, seasons(rng, 12, 4), np.repeat(np.repeat(supply, 2, 0), 2, 1)*.5, 4)
    return slide(fine, 8, 4)


def berth(ground, bed, cell):
    """Cells to move the dunes by, so the open-desert starts get a good line.

    The field repeats, so sliding it costs nothing. Score every offset at once
    for the crest below each start and for a clean fall to the south of it.
    """
    n = len(bed)
    total = np.zeros((n, n), 'f')
    for x, z in [(-1990, 2106), (-5216, 7240)]:
        def height(dx, dz):
            i, j = (x+dx)//cell % n, (z+dz)//cell % n
            # Element [b, a] is the height once the dunes move by (a, b).
            return ground[j, i]+np.roll(bed[::-1, ::-1], (j+1, i+1), (0, 1))
        here = height(0, 0)
        line = [height(0, d) for d in range(16, 193, 16)]
        fall, grade = here-line[-1], (height(0, -8)-height(0, 8))/16
        score = np.minimum(fall, 26)-1.4*abs(here-line[1]-3)-70*abs(grade-.06)
        score -= 60*abs(height(-8, 0)-height(8, 0))/16
        for a, b in zip([here, *line], line):
            score -= 14*np.maximum(0, abs(a-b)/16-.5)
        for d in range(32, 193, 32):
            score -= .4*np.maximum(0, abs(height(-16, d)-height(16, d))-5)
        # A start needs a level stance and somewhere to go before all else.
        total += np.minimum(score, 12)
    shift = np.unravel_index(np.argmax(total), total.shape)
    print("Dunes moved by", shift[1]*cell, shift[0]*cell, "m, start score", total.max())
    return shift


def ribs(h):
    """Height of any sawtooth that alternates over five samples or more."""
    worst = np.zeros_like(h)
    for dz, dx in [(0, 1), (1, 0), (1, 1), (1, -1)]:
        def along(field, k):
            return np.roll(field, (-k*dz, -k*dx), (0, 1))
        bend = along(h, 1)-2*h+along(h, -1)
        run = [bend]+[along(bend, k) for k in (1, 2, 3)]
        size = np.minimum.reduce([abs(b) for b in run])
        for a, b in zip(run, run[1:]):
            size[a*b >= 0] = 0
        for k in range(4):
            np.maximum(worst, along(size, -k), out=worst)
    return worst


def settle(h):
    """Smooth the washboard that sliding sand leaves at the sample pitch."""
    for _ in range(3):
        weight = smooth(.03, .10, ribs(h))
        h = h+weight*(soften(h, 1)-h)
    return h


def prepare(h):
    """Set the surveyed ground back into the desert, with a skirt around it."""
    survey = np.load(ROOT/'launch_valley.npy').astype('f')/128-128
    rows, columns = survey.shape
    x = (STEP*np.arange(columns)-640)[None]
    z = (STEP*np.arange(rows)-440)[:, None]
    # Roads keep the lie of the valley under a quarter of the dunes. The
    # timed lanes keep every digit of the survey.
    away = smooth(52, 150, np.maximum(abs(x), abs(z-162)-388))
    for px, pz, rx, rz in [(-214, -238, 90, 110), (338, 370, 93, 90), (-484, 540, 62, 268)]:
        away = away*smooth(0, 88, np.maximum(abs(x-px)-rx, abs(z-pz)-rz))
    lane = np.maximum(abs(x)-60, abs(z-215)-355)
    away = (.25+.75*away)*smooth(0, 90, lane)
    patch = np.ix_(z[:, 0]//STEP % N, x[0]//STEP % N)
    h[patch] = survey+(h[patch]-survey)*away
    # A dune can meet the skirt too steeply. Let it slide, then restore the
    # exact survey.
    h = settle(slide(h, 24, STEP))
    h[patch] = np.where(away > 0, h[patch], survey)
    return h


def twilight(h):
    occ = h.copy()
    for i in range(10):
        k = 1 << i
        np.maximum(occ, np.roll(occ, (-k, -k), (0, 1))-f32(STEP*.162*k), out=occ)
    shade = np.clip((occ-h)*38, 0, 255)
    return shade.reshape(2048, 2, 2048, 2).mean((1, 3)).astype('u1')


def horizon(h):
    # A parallel sun from (1, 0.608, 1). Prefix maxima along the light ray
    # find the height of the highest intervening ridge. Near shadows use real geometry.
    occ = h.copy()
    for i in range(9):
        k = 1 << i
        np.maximum(occ, np.roll(occ, (-k, -k), (0, 1))-f32(STEP*.608*k), out=occ)
    return np.rint(np.clip((occ-h)*56, 0, 255)).astype('u1')


if __name__ == '__main__':
    if len(sys.argv) > 1:
        OUT = Path(sys.argv[1])
    ground = basin(N)
    bed = dunes()
    shift = berth(ground[::2, ::2], bed[::2, ::2], 2*STEP)
    ground = prepare(ground+np.roll(bed, (2*shift[0], 2*shift[1]), (0, 1)))
    assert ground.min() > -128 and ground.max() < 384
    slope = np.hypot(*np.gradient(ground, STEP))
    print('Height', ground.min(), ground.mean(), ground.max(), 'slope', np.percentile(slope, [50, 98, 100]))
    quant = np.rint((ground+128)*128).astype('<u2')
    quant.tofile(OUT/'erg.bin')
    ground = quant.astype('f')/128-128
    horizon(ground).tofile(OUT/'horizon.bin')
    twilight(ground).tofile(OUT/'twilight.bin')
