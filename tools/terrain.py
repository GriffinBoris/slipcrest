"""Grow the desert, 16.384 km square, and bake its two sun horizons.

layout.py says where the ground lies low and where nothing shelters it. The
wind does the rest. Each pass carries sand across the whole periodic map,
speeds up over windward slopes, drops its load in the lee of a crest and lets
steep faces slide. In the open east and south it builds dunes 40 to 70 m high
with smaller ones riding on their backs. In the valley the sheet runs thin and
separate crescents cross a bare floor.

Launch Valley and the delivery roads around it are prepared ground with timed
courses. launch_valley.npy keeps their heights, in the units of erg.bin.
"""
import sys
from pathlib import Path

import numpy as np

from layout import HERON, LAKE, MIRAGE, PLATEAUS, RIVER, SEA_LINE, TRAILS, along, inside, river, smooth

N = 4096
STEP = 4
SIZE = N * STEP
tau = 2 * np.pi
ROOT = Path(__file__).resolve().parent
OUT = ROOT.parent / 'assets/sand'
f32 = np.float32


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


def spread(cells):
    """World coordinates of a square periodic grid. The start is at [0, 0]."""
    line = np.arange(cells, dtype='f')*f32(SIZE/cells)
    line -= SIZE*(line >= SIZE/2)
    return line[None], line[:, None]


def enlarge(h):
    """Double the resolution of a periodic grid with a cubic filter."""
    for axis in (0, 1):
        a, b, c = np.roll(h, 1, axis), np.roll(h, -1, axis), np.roll(h, -2, axis)
        between = (9*(h+b)-a-c)/16
        h = np.stack([h, between], axis+1).reshape([n*(2 if i == axis else 1) for i, n in enumerate(h.shape)])
    return h


def lie(cells):
    """Height of the bare ground under the sand.

    Trails that cross open ground were laid on it, and the river has cut down
    to its own bed. A distance-weighted mean of both fills in the rest.
    """
    x, z = spread(cells)
    marks = [k for _, knots in TRAILS.values() for k in knots
             if not any(inside(deck[2], *np.array(k[:2], 'f')) > -45 for deck in PLATEAUS.values())]
    marks += [(a, b, h+3) for a, b, h, _ in RIVER]
    marks += [(MIRAGE[0]+dx, MIRAGE[1]+dz, MIRAGE[4]+3) for dx in (-200, 0, 200) for dz in (-600, -300, 0, 300, 600)]
    marks += [(LAKE[0]+dx, LAKE[1]+dz, 33) for dx in (-150, 0, 150) for dz in (-100, 100)]
    marks += [(0, 0, 15), (0, 250, 16), (-214, -238, 41), (338, 370, 34), (-484, 390, 30), (-484, 740, 34)]
    # The valley opens to the sea and the land rises slowly to the south.
    marks += [(dx, -1500, 13+.012*abs(dx-300)) for dx in range(-2600, 2700, 400)]
    marks += [(dx, 2450, 46) for dx in range(-2600, 2700, 400)]
    marks += [(-2300, dz, 58) for dz in range(-1200, 2300, 400)]
    marks += [(2300, dz, 38) for dz in range(-1200, 2300, 400)]
    total, weight = np.zeros((cells, cells), 'f'), np.zeros((cells, cells), 'f')
    for a, b, h in marks:
        w = 1/((x-f32(a))**2+(z-f32(b))**2+f32(4900))**f32(1.6)
        total += w*f32(h)
        weight += w
    home = total/weight
    away = 34+7*waves(cells, 3, 9, 841)
    edge = np.maximum(abs(x), abs(z-450)*.82)
    return home+(away-home)*smooth(2000, 3900, edge)


def exposure(cells):
    """Where the great dunes grow, and how much loose sand lies elsewhere."""
    x, z = spread(cells)
    open_sea = smooth(-160, 420, inside(SEA_LINE, x, z))
    open_sea = np.maximum(open_sea, smooth(-3400, -5200, x))
    # Farther out, sand seas and stony plains take turns.
    patches = smooth(-.9, .5, waves(cells, 3, 8, 913))
    far = smooth(3000, 5000, np.maximum(abs(x), abs(z)))
    great = open_sea*(1+(patches-1)*far)
    beach = smooth(-900, -1450, z)*smooth(420, 40, x)
    return great, beach


def great_dunes():
    """The same wind at four times the scale, on cells of 32 m."""
    n = 512
    rng = np.random.default_rng(11)
    sand = np.maximum(9.5*(1+.42*waves(n, 3, 10, 77, 14)), 1.2)
    seeds = soften(rng.standard_normal((n, n)).astype('f'), 2)
    seeds -= soften(seeds, 4)
    supply = np.clip(7.6*(1+.2*waves(n, 2, 6, 913)), 5.2, 10)
    bed = np.maximum(sand+1.6*seeds/seeds.std(), 0)
    bed = blow(bed, seasons(rng, 330, 8), supply, 8)
    return enlarge(enlarge(bed*4))


def dunes():
    half = N//2
    rng = np.random.default_rng(4)
    great, beach = exposure(half)
    seeds = soften(rng.standard_normal((half, half)).astype('f'), 2)
    seeds -= soften(seeds, 4)
    sheet = np.maximum((5+2.6*great+7*beach)*(1+.45*waves(half, 6, 22, 78, 14)), .25)
    supply = np.clip((6.3+1.6*great+2.2*beach)*(1+.2*waves(half, 3, 9, 914)), 4.4, 10)
    bed = great*great_dunes()+np.maximum(sheet+1.3*seeds/seeds.std(), 0)
    bed = blow(bed, seasons(rng, 230, 8), supply, 8)
    # Bend the ridges with the regional wind, then sharpen brinks at 4 m.
    line = np.arange(N, dtype='f')*.5
    turn, stray = 22*waves(N, 2, 5, 51), 20*waves(N, 2, 5, 52)
    fine = np.maximum(sample(bed, line[None]+stray, line[:, None]+turn), 0)
    fine = blow(fine, seasons(rng, 12, 4), np.repeat(np.repeat(supply, 2, 0), 2, 1)*.5, 4)
    return slide(fine, 8, 4)


def near_valley():
    """Slices and coordinates of the square around the start, in map order."""
    x, z = spread(N)
    rows, columns = np.flatnonzero(abs(z[:, 0]) < 2600), np.flatnonzero(abs(x[0]) < 2600)
    rows, columns = rows[np.argsort(z[rows, 0])], columns[np.argsort(x[0, columns])]
    return np.ix_(rows, columns), x[:, columns], z[rows]


def clear(sand):
    """Water and salt keep their beds free of dunes."""
    part, x, z = near_valley()
    distance, _, width = along(RIVER, x, z, 260)
    bare = 1-smooth(18, 175, distance-width)
    pan = np.hypot((x-MIRAGE[0])/MIRAGE[2], (z-MIRAGE[1])/MIRAGE[3])
    bare = np.maximum(bare, 1-smooth(.98, 1.34, pan))
    bare = np.maximum(bare, 1-smooth(150, 330, np.hypot((x-LAKE[0])*.69, z-LAKE[1])))
    bare = np.maximum(bare, 1-smooth(95, 245, np.hypot(x-HERON[0], (z-HERON[1])*1.3)))
    sand[part] *= 1-.94*bare
    return sand


def drain(h):
    """The river runs on past the edge of the canyon survey, down to the coast."""
    part, x, z = near_valley()
    broad, small = (waves(N, low, high, seed)[part]*f32(.5) for low, high, seed in [(55, 105, 31), (150, 290, 32)])
    h[part] = river(h[part], x, z, 0, broad, small)[0]
    return h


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
    patch = np.ix_(z[:, 0]//STEP % N, x[0]//STEP % N)
    ragged = 26*waves(N, 60, 170, 33)[patch]

    def outside(half_x, half_z, middle):
        """Distance from a rounded rectangle on the axis of the lanes."""
        return np.hypot(np.maximum(abs(x)-half_x, 0), np.maximum(abs(z-middle)-half_z, 0))

    away = smooth(8, 150, outside(40, 410, 162)+ragged)
    for px, pz, rx, rz in [(-214, -238, 90, 110), (338, 370, 93, 90), (-484, 540, 62, 268)]:
        away = away*smooth(0, 88, np.maximum(abs(x-px)-rx, abs(z-pz)-rz))
    away = (.25+.75*away)*smooth(0, 95, outside(60, 355, 215))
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
        np.maximum(occ, np.roll(occ, (k, -k), (0, 1))-f32(STEP*.162*k), out=occ)
    # At this sun the edge of a shadow runs along single samples. Blur the steps.
    shade = np.clip((occ-h)*38, 0, 255).reshape(2048, 2, 2048, 2).mean((1, 3))
    return soften(shade, 1).astype('u1')


def horizon(h):
    # A parallel sun from (1, 0.608, -1), over the sea, so that slip faces lie
    # in half shade. Match DesertSky.Ray. Prefix maxima along the light ray
    # find the height of the highest intervening ridge. Near shadows use real geometry.
    occ = h.copy()
    for i in range(9):
        k = 1 << i
        np.maximum(occ, np.roll(occ, (k, -k), (0, 1))-f32(STEP*.608*k), out=occ)
    # Slip faces and cut banks cross the samples at an angle. Blur the steps.
    return np.rint(soften(np.clip((occ-h)*56, 0, 255), 1)).astype('u1')


if __name__ == '__main__':
    if len(sys.argv) > 1:
        OUT = Path(sys.argv[1])
        OUT.mkdir(parents=True, exist_ok=True)
    ground = prepare(drain(enlarge(enlarge(lie(N//4)))+clear(dunes())))
    assert ground.min() > -128 and ground.max() < 384
    slope = np.hypot(*np.gradient(ground, STEP))
    print('Height', ground.min(), ground.mean(), ground.max(), 'slope', np.percentile(slope, [50, 98, 100]))
    quant = np.rint((ground+128)*128).astype('<u2')
    quant.tofile(OUT/'erg.bin')
    ground = quant.astype('f')/128-128
    horizon(ground).tofile(OUT/'horizon.bin')
    twilight(ground).tofile(OUT/'twilight.bin')
