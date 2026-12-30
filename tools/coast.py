"""Build Kestrel Coast's north shore. Metres, +Z inland, +X east.

Terrain, shoreline, sediment and woodland boundaries share one survey.
The 2 m grid wraps east/west. Four bordered strips occupy the extension
of the existing 2048-wide relief and horizon atlases.
"""
from argparse import ArgumentParser
from pathlib import Path

import numpy as np

from layout import river
from terrain import soften as blur

DEFAULT = Path(__file__).resolve().parents[1] / "assets/sand"
PITCH, PAGES, STRIDE, ROWS = 2, 4, 2048, 768
WIDTH = (STRIDE - 2) * PAGES
SPAN = WIDTH * PITCH
X = np.arange(-SPAN // 2, SPAN // 2, PITCH, dtype="f")[None, :]
Z = np.arange(-3072, -1536, PITCH, dtype="f")[:, None]
ANGLE = X * (2 * np.pi / SPAN)


def smooth(a, b, t):
    x = np.clip((t - a) / (b - a), 0, 1)
    return x * x * (3 - 2 * x)


def mix(a, b, t):
    return a + (b - a) * t


def field(seed, length, width=None):
    # East and west neighbors agree in both value and first derivative.
    rng = np.random.default_rng(seed)
    steps = max(4, int(round(SPAN / length)))
    x = np.arange(WIDTH, dtype="f") / WIDTH * steps
    z = np.arange(ROWS, dtype="f") * PITCH / (width or length)
    nodes = rng.uniform(-1, 1, (int(z[-1]) + 2, steps)).astype("f")
    u, v = x.astype("i"), z.astype("i")
    across = mix(nodes[:, u], nodes[:, (u + 1) % steps], smooth(0, 1, x - u.astype("f")))
    return mix(across[v], across[v + 1], smooth(0, 1, z - v.astype("f"))[:, None])


def beach_line(x):
    a = x * (2 * np.pi / SPAN)
    return -2580 + 121 * np.sin(5 * a) - 45 * np.sin(12 * a) + 18 * np.sin(24 * a) + 7 * np.sin(53 * a)


def ridges(rng, cycles, length, amplitude, curve, grit):
    # A long, windward ramp and shorter reversing slip face. Crest
    # positions fork where dune trains with different fetch meet.
    phase = rng + (Z + 2440 + curve) * (2 * np.pi / length) + cycles * ANGLE
    shape = np.sin(phase) - .26 * np.sin(phase * 2) + .069 * np.sin(phase * 3)
    return amplitude * (shape + .21 * grit)


# Razorback, Whaleback and the swale through Alder Flats share this meridian.
SADDLE_X = -828


def spurs(terrain, small, fine):
    # Shorter transverse trains cross the long ridges. Wind deflection
    # at an exposed shoulder splits the brink and feeds a pair of horns.
    # The adjacent trough is scoured to pay for each deposit.
    rng = np.random.default_rng(5564)
    for _ in range(1470):
        x0 = rng.uniform(-SPAN / 2, SPAN / 2)
        z0 = rng.uniform(-2335, -1620)
        if abs(x0 - SADDLE_X) < 37 and z0 < -1880:
            continue
        height = rng.uniform(2.4, 8.7)
        half = height * rng.uniform(5.2, 11.5)
        r = half * 1.85 + 4 * height
        offset = (X[0] - x0 + SPAN / 2) % SPAN - SPAN / 2
        cols = np.flatnonzero(abs(offset) < r)
        rows = np.flatnonzero(abs(Z[:, 0] - z0) < r)
        part = np.ix_(rows, cols)
        x = offset[cols][None, :]
        z = Z[rows] - z0
        a = rng.normal(-0.44, 0.38)
        c, s = np.cos(a), np.sin(a)
        u = (c * x + s * z) / half
        v = (c * z - s * x) / height
        u = u + 0.038 * small[part] + 0.025 * fine[part]
        slip = v - ((1.1 + 0.84 * rng.random()) * u * u + 0.28 * small[part] + 0.098 * fine[part])
        reach = np.maximum(0.0, 1.0 - u * u)
        cut = np.maximum(-0.251 * slip, 0.61 * slip)
        k = np.clip((reach - cut) * 4.25, 0.0, 1.0)
        bank = np.maximum(0.0, reach - cut) * k * (2 - k)
        trough = np.maximum(0.0, reach - 0.107 * (slip + 2.65) ** 2) ** 2
        supply = trough.sum(dtype=np.float64)
        if supply > 0:
            flux = bank.sum(dtype=np.float64) / supply
            terrain[part] += 0.79 * height * (bank - trough * flux)


def dune_chain(sand, x0, z0, angle, span, height, direction, rng, rough, *, round_crown=False):
    # Work in coordinates along the axis and normal to each dune. A
    # curling brink, erosion saddles and transverse cuts split long
    # faces. In either wind regime the stoss side is the longer climb.
    c, s = np.cos(angle), np.sin(angle)
    radius = 1.32 * span + 6 * height
    offset = (X[0] - x0 + SPAN / 2) % SPAN - SPAN / 2
    cols = np.flatnonzero(abs(offset) < radius)
    rows = np.flatnonzero(abs(Z[:, 0] - z0) < radius)
    if rows.size == 0:
        return
    part = np.ix_(rows, cols)
    x = offset[cols][None, :]
    z = Z[rows] - z0
    u, v = x * c + z * s, (z * c - x * s) * direction
    # Long axis curvature includes a change of fetch near the tips.
    a, b, d, e = rng.uniform(-np.pi, np.pi, 4)
    t = u / span
    bend = min(31, span * 0.09) * (np.sin(3.3 * t + a) - np.sin(a))
    bend += min(14, height * 0.22) * (np.sin(8.1 * t + b) - np.sin(b))
    bend += min(6, height * 0.12) * (np.sin(18 * t + d) - np.sin(d))
    bend += min(2.5, height * 0.04) * rough[part]
    crest = v - bend
    r = np.abs(t)
    keel = height * (1 - r**1.77)
    saddle = np.maximum(0.0, np.sin(10 * t + e) - 0.38 * np.cos(4.5 * t + d)) ** 2
    keel -= height * 0.18 * np.minimum(1, saddle) * smooth(0.0, 0.33, r)
    keel += min(2.4, 0.064 * height) * np.sin(18 * t + b)
    up = rng.uniform(0.152, 0.281)
    down = rng.uniform(0.536, 0.644)
    # Large summits weather into narrow, rideable rounded crests.
    soften = min(height * 0.021, 0.8)
    if round_crown:
        soften += 4.46 * np.exp(-((u / 40) ** 2))
    gap = (up + down) * crest
    head = np.maximum(-up * crest, down * crest)
    face = keel - head - np.maximum(0.0, soften - abs(gap)) ** 2 * (0.25 / soften)
    # Round the foot, leaving a narrow break at the crown.
    width = min(6.5, height * 0.32)
    old = sand[part]
    sand[part] = np.maximum(old, face) + np.maximum(0.0, width - abs(old - face)) ** 2 * (
        0.25 / width
    )


def oblique(large, warp, small, fine):
    rng = np.random.default_rng(333033)
    rise = np.zeros_like(large)
    # Open a long north-facing descent with a pair of crossing ridges
    # at the foot. The central saddle looks down toward the forest.
    dune_chain(rise, SADDLE_X, -1953, 0.314, 685, 64, -1, rng, fine, round_crown=True)
    for ridge in [
        (-1054, -2156, 0.53, 370, 36, 1),
        (-582, -2159, -0.49, 329, 37, -1),
        (-303, -2002, 0.47, 455, 53, 1),
        (338, -1850, -0.91, 570, 49, -1),
        (96, -2001, -0.53, 211, 19, -1),
        (-1357, -1819, -0.82, 426, 39, 1),
        (815, -2036, 0.8, 531, 56, -1),
    ]:
        dune_chain(rise, *ridge, rng, fine)
    # A belt of oblique ridges and smaller transverse spurs between them.
    for count, low, high in ((48, 34, 62), (191, 11, 32), (928, 3.8, 14)):
        for _ in range(count):
            center = rng.uniform(-SPAN / 2, SPAN / 2)
            depth = rng.uniform(-2200, -1520)
            if low > 30 and -1450 < center < 1020:
                continue
            axis = rng.uniform(0.17, 0.98) * (1 if rng.random() < 0.67 else -1)
            height = rng.uniform(low, high)
            span = height * rng.uniform(4.2, 11.8)
            dune_chain(
                rise, center, depth, axis, span, height, 1 if rng.random() < 0.35 else -1, rng, fine
            )
    for ridge in [
        (-817, -2117, 0.17, 121, 17, -1),
        (-874, -2231, 0.59, 223, 21, 1),
        (-808, -2350, 0.34, 146, 12, 1),
        (-635, -2064, 0.91, 114, 16, 1),
        (-791, -2043, 0.73, 114, 19, -1),
        (-273, -2147, 0.81, 115, 17, 1),
        (-1051, -2079, -0.67, 246, 39, 1),
    ]:
        dune_chain(rise, *ridge, rng, fine)
    terrain = (
        23 + 9 * large + 6.8 * warp + rise + 2.38 * small + 0.67 * fine + 0.128 * field(26, 12)
    )
    spurs(terrain, small, fine)
    # A saddle carries a chute across the run-out of the main face.
    # Redistribute the sand over the foot of two smaller transverse dunes.
    meridian = X - SADDLE_X + np.sin((Z + 2056) / 51) * 6
    apron = (
        (1 - smooth(23, 91, abs(meridian))) * smooth(1982, 2079, -Z) * (1 - smooth(2320, 2418, -Z))
    )
    wash = (1 - smooth(10, 58, abs(meridian))) * (1 - smooth(25, 78, abs(Z + 1951)))
    relax(terrain, apron, (1, 2, 3, 5, 7, 9, 6, 4, 3, 2, 1))
    relax(terrain, wash, (1, 2, 3, 4, 5, 5, 4, 3, 2, 1))
    return terrain + 0.22 * apron * fine


def relax(terrain, reach, steps):
    # Each pair shares the same signed transfer. Bound both ends to
    # avoid pulling sand in or losing it at the rim of the saddle.
    rows, cols = np.nonzero(reach)
    part = np.s_[rows.min() : rows.max() + 1, cols.min() : cols.max() + 1]
    h, weight = terrain[part], reach[part]
    for step in steps:
        gap = np.minimum(weight[step:], weight[:-step])
        flux = 0.237 * (h[step:] - h[:-step]) * gap
        h[:-step] += flux
        h[step:] -= flux


def sand_sea(large, small, fine):
    warp = field(23, 270, 227)
    shear = 32 * warp + 5 * small
    back = ridges(.83, -17, 382, 18, shear, small)
    comb = ridges(1.52, -32, 195, 9.4, .51 * shear + 19 * large, small)
    arm = ridges(-.4, 16, 143, 6.1, .4 * shear - 25 * large, fine)
    foredunes = (49 + 15 * large + 8 * warp + back + mix(comb, arm, smooth(-.46, .62, warp))
                 + 2.75 * small + .68 * fine + .15 * field(26, 12))
    backdunes = oblique(large, warp, small, fine)
    # Keep the sheltered wetland and southern join intact.
    exposed = smooth(308, 480, Z - beach_line(X)) * (1 - smooth(-1740, -1540, Z))
    return mix(foredunes, backdunes, .93 * exposed)


def headlands(h, d, small, fine, grain):
    # Long sections of open beach run past a raised cape. Detached ribs
    # face back across the strand. Distances are relative to the swash
    # line rather than to a rectangular boundary in the world.
    stone = np.zeros_like(h)
    formations = [
        # X, inland, half width and depth, summit, alongshore shear
        (-594, 133, 142, 83, 54, -.31), (-455, 106, 44, 55, 23, .31),
        (-574, -102, 67, 62, 63, .37), (-492, -80, 36, 39, 39, -.12),
        (-451, -61, 13, 24, 22, .41), (-655, -88, 31, 36, 27, .23),
        (-405, -103, 16, 27, 13, -.27), (-784, -58, 48, 34, 26, -.51),
        (695, 147, 174, 96, 57, .36), (534, 117, 62, 68, 33, .57),
        (775, -79, 83, 46, 48, -.27), (676, -92, 32, 64, 29, .21),
        (628, -115, 21, 46, 41, -.31), (586, -128, 15, 21, 23, .23),
        (834, -64, 41, 28, 27, .51), (509, -33, 29, 18, 9, -.11),
        (1530, -64, 97, 75, 39, .35), (1447, -112, 45, 43, 22, .56),
        (-2178, 72, 136, 133, 39, -.24), (-2514, -122, 46, 60, 39, .37),
        (3609, 43, 155, 180, 58, .44), (3486, -151, 28, 55, 24, -.16),
        (-5964, 88, 137, 171, 62, -.16), (-6038, -155, 23, 37, 28, .11),
    ]
    fractures = field(131, 5, 6)
    for k, (x, at, width, length, rise, skew) in enumerate(formations):
        use = np.where(abs(X[0] - x) < width * 2 + length + 45)[0]
        s = slice(use[0], use[-1] + 1)
        v = d[:, s] - at
        u = X[:, s] - x + skew * v
        wind, grit = fine[:, s], grain[:, s]
        a, b = small[:, s], fractures[:, s]
        # Intersect joint planes before adding erosion. Fractures divide
        # the larger face into vertical buttresses at two different scales.
        size = min(width, length)
        r = (u + 4 * a + 3 * wind) / width
        t = (v - 4 * wind) / length
        edge = np.maximum(np.abs(r + .14*t), np.abs(t - .11*r))
        edge = np.maximum(edge, np.maximum(np.abs(.71*r + .78*t), np.abs(.69*r - .62*t)))
        cut = np.abs(np.sin(.087 * u - .037 * v + 1.21 * a + .54 * wind + k))
        crack = np.abs(np.sin(.29 * u + .135 * v + .69 * grit + wind + k))
        block = 1 - smooth(.05, .49, cut)
        joint = smooth(.17,.48,abs(.56*b + .14*grit + .3*a))
        face = size * (1-edge) + 5.1*wind + 2.9*grit + 1.45*b - (2.31+4.1*joint)*block
        # A wave-cut bench and dissected shallow skerries. Preserve the
        # through line at the main beach even around the tallest stacks.
        bench_width = np.clip(.39*size, 9, 27)
        bench = smooth(-bench_width-9, -bench_width+6, face + 3*a + 4*grit)
        shelf = .74 + 1.08*wind + .81*grit + .53*b - .63*block
        shelf += 1.72 * smooth(-12, 0, face)
        if abs(x) < 1000:
            shore = smooth(22, 43, d[:, s]) if at>0 else smooth(4, 21, -d[:, s])
            bench *= shore
        else:
            shore = 1.
        # A tilted, broken roof, with a lower lip on the seaward side.
        # The capes slope into the back dunes. Sea stacks have a steeper
        # crown, widened joints and narrow bands of exposed rock below.
        left = 1. - abs(r + .16 + .26*t)
        right = 1. - abs(r - .42 - .31*t)
        spire = np.maximum(left, right * .81) - .17*abs(t-.07)
        detachment = smooth(.04, .28, crack)
        top = (.21+.62*spire+.13*a+.11*wind+.11*grit)*rise
        top += 2.04*b - rise*(.15*block+.053*(1-detachment))
        split = abs(u-.32*v+.11*width+4*a+1.57*grit)
        if at < 0:
            # Slanted fin and the lower tooth beyond the main cleft.
            top += rise*(.15*joint+.33*smooth(.65,.95,spire+.14*wind))
            top *= .74 + .26*smooth(1,width*.32,split)
            top *= .58 + .42*smooth(-.2,.53,.3-r-.31*t)
            top -= min(4,rise*.08)*(1-crack)*block
        if at>0:
            inland = smooth(-.58, 1.14, t+.14*wind)
            top = mix(top, .55*rise + 5*a + 2*wind + .77*grit, .64)
            top *= (1 - .81*inland)
            top += .32*rise*smooth(.32,.91,spire)*(1-inland)
            top += 1.9*b + 3.81*wind + .15*rise*(joint-.54)
            top *= 1-.24*block*abs(a)
        # A resistant, dipping stratum caps the taller blocks. Their
        # irregular edges remain sharp, but the upper terraces have room
        # for a patch of soil and a few wind-stunted pines.
        tilt = -.12*u + .086*v
        if at > 0:
            cap = rise*(.71-.19*inland) + tilt + 2.85*a + 1.12*wind + .35*grit
        else:
            cap = rise*(.93-.12*abs(t+.2)) + tilt + 4.8*a + 2.27*wind + .61*grit
        top = np.maximum(2.6 + 1.46*grit, np.minimum(top, cap))
        wall = smooth(-1.73, max(3.8, .17*rise), face)*shore
        foot = np.maximum(h[:, s], mix(h[:, s], shelf, bench))
        uplift = np.minimum(top, 4 + 1.73 * np.maximum(0,face) + 2*wind + .7*grit)
        uplift = mix(uplift, top, .78)
        # Erosion follows the joints into the harder parts of the core.
        # Tilted fracture sets interrupt the cliff rather than forming
        # uninterrupted horizontal bands.
        step = 2.15 + 1.77*(a + 1)
        split_height = uplift + 5*wind + .11*v
        uplift -= .83 * step * (np.mod(split_height/step,1)-.5)
        target = mix(foot, np.maximum(foot, uplift), wall)
        # Sand aprons bury isolated outcrops, leaving streaks of basalt
        # visible until they disappear under dry dunes.
        exposure = smooth(.036, .8, target - h[:,s]) * (.75 + .25*detachment)
        exposure = np.maximum(exposure, wall*(1-smooth(0,3,foot-top)))
        stone[:, s] = np.maximum(stone[:, s], exposure)
        h[:, s] = target
    # Retreat thin remnants along open joints. A tall block must have
    # support on at least three sides. Fill only isolated holes between
    # high neighbours. Work on the raised part of the rock, sparing the
    # tidal bench, sand, creek and all of their contact elevations.
    j,i = np.nonzero((stone>.64) & (h>5.1))
    weight = smooth(5.1,11.2,h[j,i]) * smooth(.64,.85,stone[j,i])
    for _ in range(3):
        ring = np.stack([h[j+v,i+u] for u,v in ((-1,-1),(0,-1),(1,-1),
                         (-1,0),(1,0),(-1,1),(0,1),(1,1))],axis=1)
        ring.sort(axis=1)
        center = np.clip(h[j,i], ring[:,1]-1.5, ring[:,5]+1.24)
        h[j,i] = mix(h[j,i], mix(center, .5*(ring[:,3]+ring[:,4]), .20), weight)
    return stone


def shore():
    large, small = field(3, 415, 320), field(13, 99, 57)
    fine, grain = field(21, 30, 24), field(52, 9, 7)
    d = Z - beach_line(X)
    # Shelf, longshore trough, submerged breaker bar and a second shelf
    # which can re-emerge on the falling edge of a wave.
    across = d + 1.8 * fine + .32 * grain
    h = .044 * d + .053 * fine + .024 * grain
    h += .21 * np.exp(-((across + 13 + 3 * small) / 4.4) ** 2)
    h += .75 * np.exp(-((across + 48 + 12 * large) / 12) ** 2)
    h -= .18 * np.exp(-((across + 29) / 8) ** 2)
    h = mix(h, -24 + 1.7 * small, smooth(62, 239, -d))
    h = mix(h, -24, smooth(230, 270, -d))

    # Vegetated foredune, cut by wind gaps and a tidal outlet.
    back = d - (76 + 14 * small + 18 * large)
    outlet = X + 161 - 17 * np.sin((d - 41) * .018) + 4 * small
    cut = 1 - smooth(16, 54, np.abs(outlet))
    lift = 8.3 + 4.3 * large + 2.2 * small + .81 * fine
    lift *= (.52 + .48 * smooth(-.54, .06, field(68, 145))) * (1 - cut)
    beach = 2.07 + lift * np.exp(-(back / 32) ** 2) + .41 * fine + .15 * grain
    h = mix(h, beach, smooth(24, 58, d))
    # Sand scoured to the water table leaves irregular interdune bogs.
    # The center drains along a meandering channel. High sandy tongues
    # separate the wet floor into connected glades and wooded islands.
    axis = 221 + 26 * np.sin(16 * ANGLE) + 14 * np.sin(41 * ANGLE) + 6 * small
    lateral = d - axis
    creek = np.abs(lateral + 4 * fine + .85 * grain)
    creek = np.minimum(creek, np.abs(outlet) + np.maximum(0, lateral))
    floodplain = smooth(109, 158, d + 10 * fine - 11 * small)
    valley = field(56, 334, 173)
    wet = .86 + .64 * valley + .5 * small + .24 * fine + .081 * grain
    hummock = smooth(.15, .79, .77 * field(98, 94, 66) + .43 * fine)
    wet += (.84 + .35 * large) * hummock
    pools = 1 - smooth(6, 24, creek - 6 * small)
    wet = mix(wet, -.19 + .083 * fine + .044 * grain, pools)
    # The creek connects well beyond the high tide mark. No sill at the
    # seaward mouth, and gradual slopes to the side for every vehicle.
    inlet = (1 - smooth(9, 44, np.abs(outlet))) * smooth(-6, 31, d)
    h = mix(h, wet, np.maximum(floodplain, inlet))
    # The lee of the wetland rises through open parabolic dune fields.
    # A wider central basin provides a route from Razorback to the sea.
    shoulder = d - 307 - 57 * large - 16 * small + 4 * fine
    ridge = smooth(0, 316, shoulder)
    dry = sand_sea(large, small, fine)
    h = mix(h, np.maximum(7, dry), ridge)
    h += smooth(164, 280, d) * (1 - ridge) * np.maximum(0, 3.1 * large + 1.65 * fine + small + .2 * grain)
    belt = smooth(113, 174, d + 32 * small + 12 * fine)
    humus = belt * (1 - smooth(.023, .33, ridge)) * (.8 + .2 * valley)
    humus = np.maximum(humus, .8 * inlet * smooth(61, 154, d) * (1 - smooth(0, 38, lateral)))
    # Broad complexes of dry dunes can break the forest and run down
    # towards the foredune. Keep one large, named wetland near X=0.
    tongue = smooth(.45, .91, np.sin(8 * ANGLE - .8) + .36 * large - .23 * small)
    tongue *= smooth(72, 270, d) * (1 - smooth(273, 505, d))
    h += tongue * (9 + 6 * small + 4 * fine) + .19 * smooth(20, 75, shoulder) * grain
    humus *= 1 - smooth(.03, .45, tongue)

    # The valley's dry river breaks through the dunes and ends in the creek.
    valley, worked = river(h, X, Z, large, field(47, 210), small, fine, .5 * fine, grain)
    # It has no banks of its own in the marsh, where it joins the creek.
    h = mix(valley, np.minimum(h, valley), smooth(-2255, -2345, Z))
    # Silt fills its last reach. Trees follow the damp foot of both banks.
    humus = np.maximum(humus, worked * smooth(-1965, -2130, Z + 60 * small) * (1 - smooth(1.6, 5.8, h)))
    stone = headlands(h, d, small, fine, grain)
    # Near the edge the seafloor is exactly flat. This also bounds the
    # vertical step where the finite survey gives way to open ocean.
    h = mix(-24, h, smooth(-3070, -3008, Z))
    material = mix(.5 + .5 * humus, 0, stone)
    return h, material, np.clip((d + 128) / 512, 0, 1)


def settle(h, material):
    # Relax steep sandy cells before the survey is quantized. Pairwise
    # transfers from both sides of a ridge conserve volume, including at
    # the period seam. Cemented caprock and the marine shelf are fixed.
    land = h[220:].copy()
    active = (material[220:] > .48) & (land > 1.6)
    # First redistribute long oversteepened faces. These longer hops
    # initialize the local relaxation without thousands of short steps.
    for gap in (16,)*6 + (8,)*8 + (4,)*12 + (2,)*16 + (1,)*64:
        previous = land.copy()
        for i, j in ((0, gap), (gap, 0), (gap, gap), (gap, -gap)):
            left = previous[:len(land) - i]
            right = np.roll(previous[i:], -j, axis=1) if j else previous[i:]
            peak = gap * PITCH * .56 * (np.sqrt(2.) if i and j else 1.)
            delta = left - right
            rows, cols = np.nonzero((np.abs(delta) > peak) & active[:len(land) - i])
            other = (cols + j) % WIDTH
            d = delta[rows, cols]
            move = (.15 * (d - np.copysign(peak, d)) * active[rows + i, other]).astype('f')
            land[rows, cols] -= move
            land[rows + i, other] += move
    h[220:] = land


def breakers(height, material):
    # A 2 m survey of the wave-cut zone. Treat submerged skerries as
    # partial obstacles. Follow each incoming direction across the
    # periodic seam before combining the transmitted wave energies.
    h = height[:ROWS//2]
    basalt = 1 - smooth(.13, .451, material[:len(h)])
    wall = smooth(-.59, .84, h) * basalt
    rows, cols = np.nonzero(wall > .39)
    # Squared Euclidean distance to exposed rock, first alongshore
    # then across. Saturate at 48 cells.
    square = np.full(h.shape, 48**2, "f")
    for offset in range(48, -1, -1):
        for side in (-offset, offset):
            square[rows, (cols+side) % WIDTH] = offset**2
    distance = square.copy()
    for n in range(1, 49):
        np.minimum(distance[n:], square[:-n] + n*n, out=distance[n:])
        np.minimum(distance[:-n], square[n:] + n*n, out=distance[:-n])
    edge = np.maximum(0., np.sqrt(distance)*PITCH-1.)
    # The spread around the prevailing swell lets energy reach around
    # the ends of a stack. A narrow opening cuts off oblique rays first.
    # The wake recovers gradually with the distance from the obstruction.
    blocked = np.zeros_like(wall)
    total = 0
    for yaw in np.linspace(-1.15, 1.15, 21):
        dx = np.tan(yaw)
        weight = np.exp(-((yaw+.164)/.63)**2)
        decay = np.exp(-PITCH / (128 * np.cos(yaw)))
        shade = np.zeros(WIDTH, "f")
        for j in range(1, len(h)):
            step = round(j*dx) - round((j-1)*dx)
            shade = np.roll(np.maximum(shade,wall[j-1]), step)*decay
            blocked[j] += shade*weight
        total += weight
    transmission = np.sqrt(1 - .935 * np.clip(blocked / total, 0, 1))
    return np.stack((edge / 95, transmission), axis=-1)


def impacts(ground, light, survey):
    # Pick water cells on the outside of the emergent bench. The shorter
    # the downslope vector, the more gently the shelf dissipates energy.
    dz, dx = np.gradient(ground, PITCH)
    grade = np.hypot(dx, dz)
    edge, amplitude = survey[:, :, 0]*95, survey[:, :, 1]
    j, i = np.nonzero((edge > .3) & (edge < 2.) & (amplitude > .41)
                      & (ground < -.11) & (grade > .14))
    scale = -(1 - np.exp(-2.6*grade[j, i])) / grade[j, i]
    return np.stack((X[0, i], ground[j, i], Z[j, 0], dx[j, i]*scale,
                     dz[j, i]*scale, amplitude[j, i],
                     light[j, i, 3]*(512./255) - 128), axis=1).astype("<f4")


def horizon(h, slope):
    shadow = h.copy()
    for i in range(10):
        k = 1 << i
        np.maximum(shadow[k:], np.roll(shadow[:-k], -k, axis=1) - k * PITCH * slope, out=shadow[k:])
    # Edges cross the samples at an angle. Blur the steps they leave.
    return blur(np.sqrt(np.maximum(0, shadow - h)) * 32, 1)


def strips(channel):
    # One duplicated column on each side, matching the GPU half-texel
    # coordinates and the CPU bilinear sampler across an atlas seam.
    for i in range(PAGES):
        start = i * (STRIDE - 2)
        yield channel[:, np.arange(start - 1, start + STRIDE - 1) % WIDTH]


def bake(folder, proof):
    folder.mkdir(parents=True, exist_ok=True)
    h, material, exposure = shore()
    assert np.isfinite(h).all() and -96 < h.min() and h.max() < 160
    settle(h, material)
    raw = np.rint((h + 96) * 256).astype("<u2")
    h = raw.astype("f") / 256 - 96
    rgba = np.stack((horizon(h, .608), horizon(h, .162), material * 255, exposure * 255), axis=-1)
    light = np.clip(np.rint(rgba), 0, 255).astype("u1")
    waves = breakers(h, light[:,:,2].astype("f") / 255)
    impacts(h[:len(waves)], light, waves).tofile(folder / "spindrift.bin")
    exposure = np.rint(np.clip(waves, 0, 1)*255).astype("u1")
    for name, data in [("coast", raw), ("coast_light", light), ("breakers", exposure)]:
        with (folder / (name + ".bin")).open("wb") as out:
            for tile in strips(data):
                tile.tofile(out)
    print(f"North coast {SPAN} m, {h.min():.1f} to {h.max():.1f} m")
    if proof:
        from PIL import Image
        crop = slice(WIDTH // 2 - 780, WIDTH // 2 + 780)
        z = h[:, crop]
        soil = material[:, crop, None]
        base = mix(np.array([.82, .69, .48]), np.array([.13, .32, .22]), smooth(.53, .91, soil))
        base = mix(base, np.array([.35, .32, .29]), 1 - smooth(.03, .5, soil))
        base = mix(base, np.array([.06, .38, .48]), 1 - smooth(-.11, .43, z[..., None]))
        dx, dy = np.gradient(z, PITCH)
        shade = 1 + np.clip(.8 * dx + .83 * dy, -.64, .57) - .22 * smooth(.3, 4, -z)
        Image.fromarray(np.clip(255 * base * shade[..., None], 0, 255).astype("u1")).save(proof)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=DEFAULT)
    parser.add_argument("--proof", type=Path)
    args = parser.parse_args()
    bake(args.out, args.proof)
