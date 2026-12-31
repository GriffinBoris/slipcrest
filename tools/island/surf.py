"""The bed that waves break on, and what they need to know of it."""
import numpy as np
from shape import CELL, HALF, N, R, X, Y, mix, noise, smooth

# The biggest wave of a set in metres. Island.Swell takes the square of the share.
GREAT = 6.
gauss = lambda at, w: np.exp(-((Y - at) / w) ** 2)
# Three spots off Long Beach lie open to more of the ocean, two of them behind an outer bar.
EAST = smooth(1500, 1900, X) * smooth(-2100, -1750, Y) * smooth(2300, 1950, Y)
SPOTS = gauss(-760, 190), gauss(560, 190), gauss(1380, 190)


def heights(run):
    """How high the sets come in, coast by coast, so many metres from the shore."""
    open_ = np.clip(smooth(-500, -1300, X) * smooth(1900, 900, Y) + .5 * smooth(-1700, -2100, Y), 0, 1)
    beach = EAST * (3.2 + .6 * SPOTS[1] + 2.8 * np.maximum(SPOTS[0], SPOTS[2]))
    high = np.maximum(np.maximum(.9, beach), GREAT * open_)
    # The flats and the crater lie sheltered.
    flats = smooth(-900, 1100, Y) * smooth(1300, 700, abs(X + 100)); high = mix(high, .16, flats)
    # A long swell runs around the whole island, lower in its lee in the north. The
    # shallows wear it down on the way in, and the bay lets less of it through.
    swell = mix(5.4, 3.6, smooth(1100, 1900, Y)) * smooth(110, 420, run - 130 * flats)
    return mix(np.maximum(high, swell), .02, smooth(620, 420, R) * smooth(-2400, -2000, X))


def ridge(bed, run, weight, crest, out, back, slope):
    """Raise a bed to a bar: its crest so deep and so far out, a flat top, and a steep side to the sea."""
    top = -(crest + slope * np.maximum(0, run - out) + .09 * np.maximum(0, out - back - run))
    return bed + weight * np.maximum(0, top - bed)


def shape(bed, run, share, clear):
    """Bars off Long Beach and a reef edge along the open lava coast. Only the bed
    under water moves. Gaps between the bars let the water, and a rider, back out."""
    # The edges run aslant, so a wave breaks at one place first and peels from there.
    wander, uneven = noise(170, 301, 2), noise(110, 302, 2)
    gap = smooth(-.62, -.3, noise(210, 303, 1))
    low = smooth(24, 40, run) * clear
    bed = ridge(bed, run, EAST * gap * low, 1.9 + .4 * uneven, 88 + 30 * wander, 14, .125)
    bed = ridge(bed, run, EAST * np.maximum(SPOTS[0], SPOTS[2]) ** .5 * low, 3.9 + .4 * uneven, 196 + 30 * wander, 16, .125)
    return ridge(bed, run, smooth(.86, .97, share) * smooth(-1200, -1500, X) * low, 3.9 + .6 * uneven, 72 + 26 * wander, 26, .125)


def _take(a, px, pz):
    i, j = np.clip(np.floor(px).astype(int), 0, N - 2), np.clip(np.floor(pz).astype(int), 0, N - 2); u, v = (px - i).astype(np.float32), (pz - j).astype(np.float32)
    return (a[j, i] * (1 - u) + a[j, i + 1] * u) * (1 - v) + (a[j + 1, i] * (1 - u) + a[j + 1, i + 1] * u) * v


def soft(a, times):
    for _ in range(times):
        for ax in (0, 1): a = .25 * np.roll(a, 1, ax) + .5 * a + .25 * np.roll(a, -1, ax)
    return a


def shoal(bed, inshore):
    """Along the way of the waves: the shallowest water passed so far, as a height,
    the same a moment before, and how steeply the bed comes up. A wave that broke
    does not grow again, and one that left a bar behind it stands up anew."""
    bed = soft(bed.astype(np.float32), 3); lie = soft(inshore.astype(np.float32), 4); gz, gx = np.gradient(lie, CELL); size = np.maximum(np.hypot(gx, gz), .2)
    j, i = np.nonzero((inshore < 12) & (inshore > -420)); dx, dz = -gx[j, i] / size[j, i], -gz[j, i] / size[j, i]
    sill = bed.copy(); shelf = np.zeros_like(bed); here = bed[j, i]
    # Broken water goes on losing height, a little for every metre.
    for _ in range(60): sill[j, i] = np.maximum(here, np.minimum(_take(sill, i + dx, j + dz) + .012 * CELL, 0))
    shelf[j, i] = np.clip((_take(bed, i - 1.5 * dx, j - 1.5 * dz) - _take(bed, i + 1.5 * dx, j + 1.5 * dz)) / (3 * CELL), 0, .25)
    passed = sill.copy(); passed[j, i] = _take(sill, i + 24 / CELL * dx, j + 24 / CELL * dz)
    # A wall that began to curl over the slope finishes on the flat behind it.
    shelf = soft(shelf, 2)
    for _ in range(3): shelf[j, i] = np.maximum(shelf[j, i], _take(shelf, i + dx, j + dz))
    return sill, np.minimum(passed, sill), soft(shelf, 1)


def fronts(inshore, sill, shelf, share):
    """Lines along the coast, sixty metres out, wherever a storm wave could curl:
    place, the way out to sea and between which distances from the shore, every three metres."""
    at = soft(inshore.astype(np.float32), 4) + 60; gz, gx = np.gradient(at, CELL)
    # Walk the contour cell by cell, always with the sea to the left.
    code = lambda j, i: (at[j, i] > 0) * 1 + (at[j, i + 1] > 0) * 2 + (at[j + 1, i + 1] > 0) * 4 + (at[j + 1, i] > 0) * 8
    a = at > 0; mixed = a[:-1, :-1].astype(int) + a[:-1, 1:] + a[1:, 1:] + a[1:, :-1]; todo = np.zeros((N, N), bool); todo[:-1, :-1] = (mixed > 0) & (mixed < 4)
    lines = []
    def cross(j, i, side):
        (ja, ia), (jb, ib) = (((j, i), (j, i + 1)), ((j, i + 1), (j + 1, i + 1)), ((j + 1, i + 1), (j + 1, i)), ((j + 1, i), (j, i)))[side]
        t = at[ja, ia] / (at[ja, ia] - at[jb, ib]); return ia + t * (ib - ia), ja + t * (jb - ja)
    corner = lambda j, i, k: a[((j, i), (j, i + 1), (j + 1, i + 1), (j + 1, i))[k % 4]]
    for j0, i0 in np.argwhere(todo):
        if not todo[j0, i0]: continue
        j, i, line = int(j0), int(i0), []; enter = next(k for k in range(4) if corner(j, i, k) and not corner(j, i, k + 1))
        for _ in range(40000):
            todo[j, i] = False; line.append(cross(j, i, enter))
            leave = next(k % 4 for k in range(enter + 1, enter + 4) if corner(j, i, k + 1) and not corner(j, i, k))
            j, i = j + (-1, 0, 1, 0)[leave], i + (0, 1, 0, -1)[leave]; enter = (leave + 2) % 4
            if not (0 <= j < N - 1 and 0 <= i < N - 1) or (j, i) == (j0, i0): break
        if len(line) < 12: continue
        p = np.array(line); s = np.concatenate([[0], np.hypot(*np.diff(p, axis=0).T).cumsum()]) * CELL; grid = np.linspace(0, s[-1], int(s[-1] / 3) + 1); p = np.stack([np.interp(grid, s, p[:, k]) for k in (0, 1)], 1)
        n = -np.stack([_take(gx, *p.T), _take(gz, *p.T)], 1); n = np.stack([np.convolve(np.pad(n[:, k], 5, 'edge'), np.ones(11) / 11, 'valid') for k in (0, 1)], 1); n /= np.maximum(np.hypot(*n.T), .01)[:, None]
        # Where a storm wave could break over a bed steep enough for a curl, at any tide.
        near, far = np.full(len(p), 999.), np.zeros(len(p))
        for run in range(12, 320, 4):
            q = p + n * (run - 60) / CELL; deep = -_take(sill, *q.T); high = 1.35 * GREAT * _take(share, *q.T) ** 2
            high = np.minimum(high * np.clip(1.28 * high / np.maximum(.1, deep - 1), .3, 1.6) ** .25, .8 * np.maximum(0, deep + 1)); least = np.maximum(1.2, .68 * (deep - 1))
            here = (high > least) & (12.49 * _take(shelf, *q.T) > .3 * np.sqrt(least)); near[here] = np.minimum(near[here], run); far[here] = run
        curls = far > 0
        curls = np.convolve(curls, np.ones(9), 'same') > 0; edges = np.flatnonzero(np.diff(np.concatenate([[0], curls.astype(int), [0]])))
        lines += [np.hstack([p[b:e] * CELL - HALF, n[b:e], near[b:e, None], far[b:e, None]]).astype('<f4') for b, e in zip(edges[::2], edges[1::2]) if e - b > 8]
    return lines
