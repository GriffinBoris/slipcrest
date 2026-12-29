"""Build Kestrel Coast's north shore. Metres, +Z inland, +X east.

Terrain, shoreline, sediment and woodland boundaries share one survey.
The 2 m grid wraps east/west. Four bordered strips occupy the extension
of the existing 2048-wide relief and horizon atlases.
"""
from argparse import ArgumentParser
from pathlib import Path

import numpy as np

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


def sand_sea(large, small, fine):
    warp = field(23, 270, 227)
    shear = 32 * warp + 5 * small
    back = ridges(.83, -17, 382, 18, shear, small)
    comb = ridges(1.52, -32, 195, 9.4, .51 * shear + 19 * large, small)
    arm = ridges(-.4, 16, 143, 6.1, .4 * shear - 25 * large, fine)
    return (49 + 15 * large + 8 * warp + back + mix(comb, arm, smooth(-.46, .62, warp))
            + 2.75 * small + .68 * fine + .15 * field(26, 12))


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

    # Resistant ribs at each end of the main bay, then sea stacks left
    # where a narrower strip was removed by wave action.
    stone = np.zeros_like(h)
    for x, at, width, length, rise, skew in [
            (-538, 81, 101, 153, 31, -.19), (-608, -82, 57, 76, 22, .21),
            (-520, -126, 37, 36, 13, -.14), (-438, -174, 22, 29, 14, .36),
            (666, 53, 116, 207, 34, .47), (624, -174, 49, 48, 21, .21),
            (784, -60, 36, 70, 8, .10), (1530, -64, 97, 75, 28, .35),
            (-2178, 60, 95, 133, 26, -.24), (-2514, -122, 46, 60, 14, .37),
            (3609, 43, 155, 180, 49, .44), (-5964, 88, 137, 171, 51, -.16)]:
        use = np.where(np.abs(X[0] - x) < width * 2 + length)[0]
        s = slice(use[0], use[-1] + 1)
        u = X[:, s] - x + skew * (d[:, s] - at) + 6 * small[:, s] + 3 * fine[:, s]
        edge = np.sqrt((u / width)**2 + ((d[:, s] - at) / length)**2)
        edge += .14 * fine[:, s] + .054 * grain[:, s] + .036 * np.sin(u * .17) + .08 * small[:, s]
        weight = 1 - smooth(.64, 1.36, edge)
        cap = rise * (.86 + .21 * small[:, s] - .32 * edge)
        cap += 1.64 * fine[:, s] + .51 * grain[:, s] + .36 * np.sin(u * .127)
        h[:, s] = mix(h[:, s], np.maximum(h[:, s], cap), weight)
        stone[:, s] = np.maximum(stone[:, s], weight)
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


def horizon(h, slope):
    shadow = h.copy()
    for i in range(10):
        k = 1 << i
        np.maximum(shadow[:-k], np.roll(shadow[k:], -k, axis=1) - k * PITCH * slope, out=shadow[:-k])
    return np.sqrt(np.maximum(0, shadow - h)) * 32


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
    for name, data in [("coast", raw), ("coast_light", np.clip(np.rint(rgba), 0, 255).astype("u1"))]:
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
