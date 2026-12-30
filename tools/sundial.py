"""Bake the two-metre survey of the map: plateaus, riverbed, salt pan and trails.

layout.py holds the plan. All heights here are changes to the four-metre erg,
so Launch Valley, its roads and the edges of the region stay exactly as they
are.
"""
from argparse import ArgumentParser
from pathlib import Path
from struct import pack

import numpy as np

from layout import LAKE, MIRAGE, PLATEAUS, TRAILS, inside, mix, path, river, smooth
from terrain import soften as blur

SAND = Path(__file__).resolve().parents[1] / "assets/sand"
SIZE, PITCH = 2048, 2
X0, Z0 = -2048, -1536
Z, X = np.ogrid[Z0:Z0 + 4096:2, X0:X0 + 4096:2]
Z, X = Z.astype("f"), X.astype("f")


def noise(rng, pitch):
    """Interpolated lattice in metres. Intentionally aperiodic across the tile."""
    grid = np.arange(SIZE, dtype="f") * PITCH / pitch
    k = grid.astype("i")
    t = smooth(0, 1, grid - k.astype("f"))
    data = rng.uniform(-1, 1, size=(k[-1] + 2,) * 2).astype("f")
    row = mix(data[k], data[k + 1], t[:, None])
    return mix(row[:, k], row[:, k + 1], t)


def desert(folder):
    erg = np.fromfile(folder / "erg.bin", "<u2").reshape(4096, 4096)
    i, j = X.astype("i") // 4, Z.astype("i") // 4
    def row(y):
        return mix(erg[y, i].astype("f"), erg[y, i+1].astype("f"), (X % 4) * .25)
    return mix(row(j), row(j+1), (Z % 4) * .25) / 128 - 128


def trails():
    # Work in the footprint of each short segment. Heights on overlapping
    # aprons are weighted to avoid a discontinuity at the nearest-line divide.
    distance, width, target, weight = (np.zeros((SIZE, SIZE), "f") for _ in range(4))
    distance.fill(1000)
    routes = []
    for label, (shoulder, knots) in TRAILS.items():
        points = path(knots)
        routes.append(points)
        for (ax, az, ah), (bx, bz, bh) in zip(points, points[1:]):
            def region(a, b, origin):
                return slice(int((min(a, b) - origin - 66) // PITCH),
                             int((max(a, b) - origin + 66) // PITCH + 2))
            span = region(az, bz, Z0), region(ax, bx, X0)
            u, v = X[:, span[1]] - ax, Z[span[0], :] - az
            dx, dz = bx - ax, bz - az
            t = np.clip((u * dx + v * dz) / (dx * dx + dz * dz), 0, 1)
            sq = (u - dx * t)**2 + (v - dz * t)**2
            near = sq < distance[span]**2
            distance[span][near] = np.sqrt(sq[near])
            width[span][near] = shoulder
            k = np.exp(-sq / 164) * np.hypot(dx, dz)
            target[span] += k * mix(ah, bh, t)
            weight[span] += k
    return distance, width, target / np.maximum(weight, 1.e-20), routes


def joints(rng, x, z, pitch, stretch, trend):
    """Metres to the nearest joint of an uneven network, and how far it opened."""
    angle = np.deg2rad(np.float32(trend))
    u = (x * np.cos(angle) + z * np.sin(angle)) / pitch
    v = (z * np.cos(angle) - x * np.sin(angle)) / (pitch * stretch)
    u, v = u - u.min() + 1, v - v.min() + 1
    m = int(max(u.max(), v.max())) + 3
    seat, key = rng.uniform(.08, .92, (2, m, m)).astype("f"), rng.random((m, m)).astype("f")
    i, j = u.astype("i"), v.astype("i")
    near = [np.full_like(u, 1e9), 0., 0., 0.]
    second = [np.full_like(u, 1e9), 0., 0., 0.]
    for dj in (-1, 0, 1):
        for di in (-1, 0, 1):
            a, b = i + di, j + dj
            du, dv = a + seat[0, b, a] - u, b + seat[1, b, a] - v
            cell = [du * du + dv * dv, du, dv, key[b, a]]
            first = cell[0] < near[0]
            runner = np.where(first, near[0], cell[0]) < second[0]
            second = [np.where(runner, np.where(first, n, c), o) for n, c, o in zip(near, cell, second)]
            near = [np.where(first, c, n) for n, c in zip(near, cell)]
    # The joint is the bisector of the two closest blocks. Both blocks give
    # it the same share, so its width is constant along each side.
    gap = np.hypot(second[1] - near[1], second[2] - near[2])
    return (second[0] - near[0]) / (2 * gap) * pitch, smooth(.38, 1, (near[3] + second[3]) % 1)


def escarpment(heights, rock, drift, x, z, base, warp, grit, weather, lobes, faults, deck):
    """Sheer jointed sandstone over an apron of debris, with sand ramps."""
    crest, dip, outline = deck
    corners = np.array(outline, "f")
    # The apron is up to 180 m deep and a ramp up to 330 m long.
    low, high = corners.min(0) - 350, corners.max(0) + 350
    region = tuple(slice(max(0, int((a - o) / PITCH)), max(0, int((b - o) / PITCH)))
                   for a, b, o in ((low[1], high[1], Z0), (low[0], high[0], X0)))
    p, q = x[region], z[region]
    d = inside(outline, p, q)
    small = d.max()
    detail, chips, wind, lobe = warp[region], grit[region], weather[region], lobes[region]
    distance, opened, crevice, split = (f[region] for f in faults)
    # Water works back along the open joints and leaves alcoves in the rim.
    d += (lobe * 15 + wind * 11 + detail * 5 + chips * 1.1) * min(1., small / 62)
    d -= 19 * opened * np.exp(-(distance / 13)**2) * (1 - smooth(8, 58, d))
    centre = corners.mean(0)
    level = crest - dip * (p - centre[0]) + .008 * (q - centre[1]) + wind * 3.7
    toe = base[region]
    section = (level - toe) / 106
    w = np.clip(.48 + .65 * section, .55, 1.7)
    s = d / w
    # Concave debris, a lower band, a bench of soft beds, the main wall and
    # a thin caprock. The bench narrows and widens around the mesa.
    bench = 5 + 5 * lobe
    rise = (.30 * smooth(-101, -8, s)**1.35 + .13 * smooth(-19, -11, s)
            + .07 * smooth(-12, bench, s) + .385 * smooth(bench, bench + 9, s)
            + .115 * smooth(bench + 12, bench + 15, s))
    deck = smooth(14, 40, s)
    weathering = (.8 * detail + .45 * chips) * smooth(-90, -20, s) * (1 - .6 * deck)
    weathering += deck * (2.6 * lobe + 1.1 * detail)
    wall = smooth(-24, -9, s)
    reach = 2 + 4.6 * opened
    weathering -= wall * opened * (13 - 7 * deck) * (1 - smooth(.3, 1, distance / reach))
    weathering -= wall * split * (2.1 - 1.1 * deck) * (1 - smooth(.2, 2.3, crevice))
    cap = mix(toe, level, rise) + weathering
    outcrop = np.maximum(heights[region], cap)
    exposed = .22 * smooth(-96, -35, s) + .78 * smooth(-22, -13, s)
    exposed *= 1 - deck * (.28 + .5 * smooth(-.25, .55, wind - lobe))
    exposed *= smooth(-9, -1, cap - outcrop)
    rock[region] = np.maximum(rock[region], exposed)
    heights[region] = outcrop
    # Wind out of the north piles sand against the walls it meets. A bank
    # reaches the rim at a grade a loaded truck can climb, one in every half
    # kilometre of wall.
    out = (bench + 15 - s) * w
    crown = level + .6 - .37 * np.maximum(0, out) - .2 * np.maximum(0, -out)
    for (ax, az), (bx, bz) in zip(outline, outline[1:] + outline[:1]):
        run = np.hypot(bx - ax, bz - az)
        # The outlines run clockwise on the map, so a wall that faces north
        # goes from west to east.
        if run < 130 or (bx - ax) / run < .45:
            continue
        across = (p - (ax + bx) / 2) * (bx - ax) / run + (q - (az + bz) / 2) * (bz - az) / run
        ramp = crown - .52 * (np.sqrt(np.maximum(0, np.abs(across + 7 * lobe) - 9)**2 + 36) - 6)
        facing = (p - ax) * (bz - az) / run - (q - az) * (bx - ax) / run
        drift[region] = np.maximum(drift[region], mix(-1000, ramp + .5 * detail, smooth(-60, -10, facing)))


def flow(h):
    """Steepest of eight downhill directions, no wrapped drainage at borders."""
    pitch = np.float32(PITCH)
    cell = np.arange(h.size, dtype=np.int32).reshape(h.shape)
    down = np.full(h.shape, h.size, dtype=np.int32)
    grade = np.zeros_like(h)
    for dz, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)):
        a = slice(max(0, -dz), h.shape[0] - max(0, dz)), slice(max(0, -dx), h.shape[1] - max(0, dx))
        b = slice(max(0, dz), h.shape[0] + min(0, dz)), slice(max(0, dx), h.shape[1] + min(0, dx))
        drop = (h[a] - h[b]) / (pitch * (np.float32(1.414214) if dx and dz else 1))
        np.copyto(down[a], cell[b], where=drop > grade[a])
        np.maximum(grade[a], drop, out=grade[a])

    # Each hop doubles the collected upstream reach. One extra index is a
    # drain beyond all sinks. No sorting, recursion or direction cycles.
    target = np.append(down.ravel(), np.int32(h.size))
    area = np.ones(h.size + 1, dtype="f")
    for _ in range(14):
        if target[:-1].min() >= h.size:
            break
        area += np.bincount(target, area, minlength=h.size + 1)
        target = target[target]
        area[-1] = 0
    return grade, area[:-1].reshape(h.shape)


def weathered(h, exposed, fault):
    # Simplified stream-power incision, in relative units. Drainage forms
    # before the road is cut. The resistant beds recede more slowly than
    # the soft intervening strata. Keep the original wind-shaped dunes.
    for i in range(3):
        gradient, area = flow(h)
        bedding = h + .017 * X - .009 * Z + .87 * fault
        soft = .38 + .62 * smooth(-.93, .84, np.sin(bedding * .32))
        power = area**.44 * np.minimum(2, gradient)**.81
        cut = soft * exposed * np.minimum(3.3, power * .29)
        # Small slumps widen incisions. Ignore the isolated screen-space
        # sample that would otherwise become a grid-sized shaft.
        shoulders = sum(np.roll(cut, d, axis) for d in (-1, 1) for axis in (0, 1)) * .25
        h = h - .49 * cut - .51 * shoulders
    return h


def relief(base, distance, width, target):
    rng = np.random.default_rng(92011)
    a, b, c, d, e, f, g = (noise(rng, i) for i in (320, 139, 62, 29, 13, 6, 3))
    # Structural joints run in two directions, sheared by broad faults.
    x = X + a * 38 + b * 17 + c * 9 + d * 2.6
    z = Z + noise(rng, 192) * 19 - c * 7 + noise(rng, 28) * 3
    chips = e + .61 * f + .41 * g
    wear = d + .43 * e
    rock = np.zeros_like(base)
    drift = np.full_like(base, -1000)
    relief = base.copy()
    faults = (*joints(rng, x + 7 * d, z + 5 * e, 92, 1.9, 14), *joints(rng, x + 5 * e, z + 4 * d, 27, 1.4, -31))
    # The decks are part of the bed. A rider can traverse the top, use
    # a cleft as a climb, or follow the channel underneath the escarpment.
    for deck in PLATEAUS.values():
        escarpment(relief, rock, drift, x, z, base, wear, chips, b, c, faults, deck)

    relief = weathered(relief, rock, wear)
    # Bank the sand after the rain has cut the rock. It has no gullies.
    bank = drift - relief
    rock *= 1 - smooth(-.6, 1.2, bank)
    relief = np.maximum(relief, drift) + .7 * np.maximum(0, 1 - np.abs(bank) / 1.7)**2

    # Fine sediment settles in an old lake bed west of Razorback and in the
    # wide pan of Mirage Flats. Their shores rise gently to the dunes.
    grain = .036 * c + .028 * d + .041 * e + .012 * f
    lake = np.hypot((x - LAKE[0]) * .69, z - LAKE[1])
    playa = 1 - smooth(109, 315, lake)
    relief = mix(relief, 31.7 + grain + .042 * np.maximum(0, lake - 64), playa)
    rock *= 1 - playa
    rim = np.hypot((x - MIRAGE[0]) / MIRAGE[2], (z - MIRAGE[1]) / MIRAGE[3])
    pan = 1 - smooth(1., 1.42, rim)
    relief = mix(relief, MIRAGE[4] + .4 * grain + 9 * np.maximum(0, rim - .93), pan)
    rock *= 1 - pan
    relief, worked = river(relief, X, Z, a, b, c, d, e, f)
    rock *= 1 - worked

    # Carve bends through the outcrop. Widen low runs into drainage fans.
    # Keep a continuous graded shelf in cuts, with a short crown and a berm.
    toe = distance - width
    cut = relief - target
    outside = smooth(1, 62, toe)
    # Side ravines follow joints through the sandstone. A debris fan
    # collects below each scarp. Local beds create resistant rock shelves.
    fault = np.sin(.034 * X + .019 * Z + 2.1 * c + .44 * e)
    cleft = (1 - smooth(.04, .67, abs(fault))) * (.76 + .45 * d)
    flank = np.clip(29 + 14 * c + 12 * b + 8 * a + 3 * e + 19 * cleft, 16., 79.)
    depth = np.clip(toe - 1.1, 0, None)
    bend = np.maximum(0, 7.4 + 4.3 * d + 6.8 * b + 3 * chips)
    bench = smooth(0., 18 + bend, depth) * .13
    headwall = .66 * smooth(bend + 3.7, bend + flank, depth)
    cap = .21 * smooth(bend + flank * .74, bend + flank * 1.43, depth)
    channel = (1 - np.minimum(1, bench + headwall + cap)) * (1 - smooth(48, 63, distance))
    channel = mix(channel, 1 - outside, smooth(0, 19, -cut))
    crown = .019 * np.maximum(0, 5 - distance)
    berm = .24 * np.exp(-((toe - 1.78) / 1.54)**2) * (.9 + .61 * d)
    washboard = .20 * c + .13 * d + .069 * e + .018 * f
    shelf = target + crown + berm + washboard
    rock = np.maximum(rock, smooth(8, 34, cut) * smooth(3, 14, toe) * (1 - outside))
    rock *= smooth(-1.2, 5.7, toe)

    # Preserve the delivery and MX loop and the nearby timing strip. Fade
    # to the original dune field on all four sides, including distant LOD.
    edge = np.maximum(abs(X), abs(Z - 512))
    core = np.maximum(np.maximum(-342-X, X-420), np.maximum(-335-Z, Z-293))
    mine = np.hypot(X - 296, Z - 360) - 127
    racing = np.hypot(X, np.maximum(abs(Z - 113) - 445, 0)) - 53
    jump = np.hypot(X + 484, np.maximum(abs(Z - 567) - 191, 0)) - 58
    return_leg = np.maximum(abs(X - 96) - 184, abs(Z - 333) - 70)
    protected = np.minimum.reduce([core, mine, racing, jump, return_leg])
    weight = smooth(0, 69, protected) * (1 - smooth(1730, 2020, edge))
    # The spur follows the unmodified approach beside the drag strip. Only
    # start grading beyond each junction with an existing service road.
    apron = np.where((X > -256) & (X < 120) & (Z > -200), smooth(282, 304, Z), 1.)
    apron = np.where((X > 120) & (X < 450) & (Z > 250), smooth(446, 466, Z), apron)
    apron = np.where((X < -256) & (Z < 40), smooth(311, 337, -X), apron)
    delta = mix((relief - base) * weight, shelf - base, channel * apron)
    # Break the upper beds into jointed ledges. The shallower sandy
    # shoulders can still be driven off the graded line.
    bed = (base + delta + .017 * X - .009 * Z + .69 * b + .31 * d) / 21
    t = bed - np.floor(bed)
    terrace = 21 * (.42 * (smooth(.26, .78, t) - t))
    delta += rock * weight * smooth(6., 19., toe) * (terrace + .4 * chips)
    # A broad sandy chute continues the launch line between the two
    # central walls. Two wind ramps share a shallow, long landing bench.
    # Higher, steeper lips on the outside reward choosing a line.
    axis = X + 9 + 7 * np.sin(.019 * Z)
    edge = np.abs(axis)
    chute = (1 - smooth(40, 77, edge + 2.4 * wear)) * smooth(514, 586, Z) * (1 - smooth(876, 965, Z))
    chute *= smooth(17, 57, distance)
    knots = [(496, 0, 21), (548, 0, 32), (601, 0, 38.5), (634, 0, 41.6),
             (661, 0, 47.4), (690, 0, 47.3), (739, 0, 51.6), (782, 0, 53.5),
             (825, 0, 47.3), (868, 0, 36.8), (910, 0, 32), (970, 0, 33.2)]
    roll = path(knots)
    surge = np.interp(Z + .07 * axis, roll[:, 0], roll[:, 2]).astype("f")
    bank = .00155 * axis**2 * (.56 + .53 * d + .25 * e)
    rim = (1.5 + 3.6 * smooth(13, 48, edge)) * np.exp(-((Z - 657 + .09 * axis) / 14)**2)
    loose = (.31 * d + .17 * e + .056 * f) * (.5 + .8 * smooth(21, 51, edge))
    delta = mix(delta, surge + bank + rim + loose - base, chute)
    rock *= 1 - chute
    # Loose sand cannot rest on a wall. Whatever the passes above decided,
    # faces past the angle of repose are bare sandstone.
    face = np.hypot(*np.gradient(base + delta, PITCH))
    for axis in (0, 1):
        face = (np.roll(face, 1, axis) + 2 * face + np.roll(face, -1, axis)) * .25
    rock = np.maximum(rock, smooth(.76, 1.12, face))
    # Let the trail join the existing lanes without a vertical kerb.
    track = 1 - np.clip(distance / 12., 0., 1.)
    # Earthworks retain a compact wearing course over very different beds.
    # A bench cut into the original bluff has less loose debris beneath it
    # than a filled draw. Large joints accumulate deeper pockets of fines.
    # Keep the pre-grading relief here so runtime contacts need no ray tests.
    fill = smooth(-13., 5., -cut)
    fan = smooth(-.67, .88, .69 * c + .52 * d + .38 * e + .27 * f + .55 * cleft)
    deposit = .26 + .44 * fill + (.23 + .23 * fill) * fan
    # Four-metre samples at 5 mm precision. Include a halo for the graded
    # shoulders and bilinear lookups. Zeroes outside it compress well.
    cover = np.where(distance <= 13., deposit, 0.)[::2, ::2]
    return delta, rock * weight, track, cover


def horizon(h, slope):
    shadow = h.copy()
    for i in range(11):
        k = 1 << i
        a = shadow[k:, :-k]
        np.maximum(a, shadow[:-k, k:] - k * PITCH * slope, out=a)
    # Square root encoding preserves centimetres near the contact and
    # leaves enough overhead for the crowns of trees and sandstone arches.
    # Edges cross the samples at an angle. Blur the steps they leave.
    return blur(np.sqrt(np.maximum(0, shadow - h)) * 32, 1)


def bake(folder, proof):
    folder.mkdir(parents=True, exist_ok=True)
    base = desert(folder)
    distance, width, target, routes = trails()
    delta, rock, track, cover = relief(base, distance, width, target)
    assert np.isfinite(delta).all() and abs(delta).max() < 255
    raw = np.rint(delta * 128 + 32768).astype("<u2")
    h = base + raw.astype("f") / 128 - 256
    raw.tofile(folder / "sundial.bin")
    assert np.isfinite(cover).all() and 0 <= cover.min() <= cover.max() <= 1.275
    np.rint(cover * 200).astype("u1").tofile(folder / "subgrade.bin")
    light = np.stack([horizon(h, .608), horizon(h, .162), rock * 255, track * 255], axis=-1)
    np.clip(np.rint(light), 0, 255).astype("u1").tofile(folder / "sundial_light.bin")
    with (folder / "trails.bin").open("wb") as dest:
        dest.write(pack("<4sI", b"SC01", len(routes)))
        for name, line in zip(TRAILS, routes):
            label = name.encode("utf-8")
            dest.write(pack("<IH", len(line), len(label)))
            dest.write(label)
            dest.write(line[:, :2].astype("<f4").tobytes())
    total = sum(np.linalg.norm(np.diff(line[:, :2], axis=0), axis=1).sum() for line in routes)
    print(f"{len(routes)} trails, {total:.0f} m. Bed {h.min():.1f} to {h.max():.1f} m.")
    if proof:
        from PIL import Image
        grad = np.gradient(h, PITCH)
        light = (.62 + .59 * np.clip(-grad[0] * .7 - grad[1] * .7, -1, 1))
        color = mix(np.array([.9,.74,.56]), np.array([.66,.34,.19]), rock[...,None])
        color = color * light[...,None] * (1 + .36 * (h[...,None] - 64) / 80)
        color = mix(color, np.array([.04,.84,.94]), track[...,None])
        Image.fromarray(np.clip(color[::-1,::-1]*255,0,255).astype("u1")).save(proof)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=SAND, help="folder with erg.bin, also takes the result")
    parser.add_argument("--proof", type=Path, help="optional relief plot with the trails")
    args = parser.parse_args()
    bake(args.out, args.proof)
