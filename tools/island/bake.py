"""Bake Slipcrest Island into assets/island. Run: python3 tools/island/bake.py [--proof map.png]

height  4096 x 4096 u16  2 m   metres = raw / 128 - 64, mean sea level is zero
cover   2048 x 2048 x 8  4 m   shares of sand, turf, litter, mud, lava, sandstone, salt, gravel, adding up to 255
tint    2048 x 2048 x 4  4 m   sRGB colour of the bare ground from afar, then how worn a track is
state   2048 x 2048 x 4  4 m   moisture, loose depth in 1/64 m, growth, spare
water   2048 x 2048 x 4  4 m   u16 level of lakes and rivers on the height scale, zero for none, then flow x and z in 1/16 m/s
shore   2048 x 2048 x 4  4 m   u16 each: metres inland = raw / 16 - 2048, the shallowest water a wave has passed on its way
        here = raw / 1024 - 60, the same 24 m farther out, how steeply the bed comes up = raw / 262144
swell   512 x 512       16 m   u16, share of the ocean swell that comes in here
fronts  i32 count, i32 points in each, then x, z of every point, the way out to sea and between which distances from the shore a
        wave can curl as f32, 3 m apart, sixty metres off the coast
tracks  i32 count, i32 points in each, then x, z and height of every point as f32, 2 m apart

Row j and column i of every file lie at x = -4096 + step * i, z = -4096 + step * j."""
import ctypes, hashlib, sys, time, types
import numpy as np
from PIL import Image
T0 = time.time()
from shape import *
import places, surf
OUT = HERE.parent.parent / 'assets' / 'island'

def finer(a):
    """Cubic interpolation from 4 m to 2 m, keeping the known samples."""
    for ax in (0, 1):
        q = np.moveaxis(a, ax, 0); p = np.concatenate([q[:1], q, q[-1:], q[-1:]])
        mid = (9 * (p[1:-2] + p[2:-1]) - p[:-3] - p[3:]) / 16
        out = np.empty((2 * len(q), *q.shape[1:]), np.float32); out[::2] = q; out[1::2] = mid; a = np.moveaxis(out, 0, ax)
    return a

# ---- what the ground is made of
gy, gx = np.gradient(h, CELL); slope = np.hypot(gx, gy)
n1, n2, n3 = noise(420, 1, 3, .55), noise(90, 2, 3, .55), noise(24, 3, 2, .55)
SAND, TURF, LITTER, MUD, LAVA, STONE, SALT, GRAVEL = range(8)
share = np.zeros((8, N, N), np.float32); share[TURF] = 1
tint = np.ones((N, N, 3), np.float32) * np.array([.52, .44, .27], np.float32); tint *= (1 + .10 * n2 + .06 * n3)[..., None]
def over(mask, colour, kind=None):
    global tint
    m = np.clip(mask, 0, 1).astype(np.float32); tint = tint * (1 - m[..., None]) + np.asarray(colour, np.float32) * m[..., None]
    if kind is not None: share[:] = share * (1 - m); share[kind] += m
lava = smooth(-500, -1000, X) * smooth(420, -150, Y - .25 * (X + 1500) + 140 * n1)
wet = np.clip(smooth(.9, 2., rain + .35 * n1) + .8 * np.exp(-(way / 120) ** 2), 0, 1) * (1 - lava)
over(.75 * smooth(-.6, .8, n1) * (1 - lava), [.40, .40, .20])
over(.92 * wet, [.255, .235, .125], LITTER)
over(lava * .97, [.205, .18, .165], LAVA)
over(lava * smooth(.35, .9, noise(300, 7, 3, .55) + .5 * n2) * .95, [.115, .11, .11])
over(smooth(760, 470, R) * smooth(300, 430, R + 50 * n2) * (.45 + .35 * n2) * smooth(80, 200, h), [.36, .17, .10], GRAVEL)
over(smooth(.75, 1.25, slope + .12 * n3) * (1 - stone) * (1 - erg) * (1 - lava) * .9, [.37, .33, .28], GRAVEL)
over(plain * (.8 + .2 * n2), [.60, .55, .29], TURF)
over(smooth(10.5, 8, np.abs(Y + 650) + 1.5 * n3 + .8 * n2) * (strip > .3) * (.8 + .15 * n2), [.55, .47, .34], GRAVEL)
over(stone, [.63, .33, .19], STONE)
for lo, colour in ((17, [.80, .55, .36]), (28, [.66, .31, .17]), (43, [.85, .68, .49]), (52, [.70, .37, .21]), (68, [.80, .51, .32]), (80, [.72, .42, .26]), (93, [.88, .72, .54])):
    over(stone * smooth(lo, lo + 3, h + 2.5 * n2 + 1.2 * n3), colour)
over((erg - ash).clip(0) * .97, [.84, .66, .43], SAND); over(ash * .97, [.17, .155, .15], SAND)
scrub = (erg - ash).clip(0) * smooth(.9, 1.7, n1 - 1.1 * smooth(900, 1700, X) + .5 * n2 + .5); over(.6 * scrub, [.42, .41, .22])
west = smooth(-700, -1100, X)[..., None]; south = (smooth(-1500, -1800, Y) * smooth(-700, -300, X) * smooth(1300, 900, X))[..., None]
beachy = (np.array([.86, .72, .51]) * (1 - south) + np.array([.84, .60, .44]) * south) * (1 - west) + np.array([.135, .125, .125]) * west
m = np.clip(np.maximum(smooth(95, 20, land) * smooth(9, 3, h) * smooth(.8, .45, slope), smooth(260, 60, land + 45 * n1 + 25 * n2) * smooth(1500, 1800, X) * smooth(12, 6, h + n2)), 0, 1) * (land > -60)
tint = tint * (1 - m[..., None]) + beachy.astype(np.float32) * m[..., None]; share *= 1 - m; share[SAND] += m
over(smooth(1.75, 1.15, glass) * .95, [.93, .90, .82], SAND)
over(mud * .95 * (1 - .25 * smooth(.3, 1., n2)), [.27, .215, .155], MUD); over(mud * smooth(.2, .9, n2 + .4 * n3) * .7, [.17, .145, .115])
salty = salt * smooth(8, 4, h + n3); over(salty * (.93 + .05 * n3), [.93, .91, .88], SALT); over(salty * smooth(.5, 1.1, n2) * .5, [.80, .66, .60])
under = np.clip(-h / 1.5, 0, 1) * (1 - np.clip(share[LAVA] + share[STONE], 0, 1)); over(under, np.where(west > 0, 1, 1) * (np.array([.72, .68, .52]) * (1 - west) + np.array([.15, .14, .14]) * west), SAND)
growth = np.clip(wet * 1.15 * smooth(-.9, .3, n1 + .8 * n2) + .35 * share[TURF], 0, 1) * (1 - share[SAND]) * smooth(1., 4., h)
moisture = np.clip(np.maximum(.75 * wet, np.maximum(mud, smooth(3, .3, h))), 0, 1) * (1 - .8 * erg)
loose = np.clip(4 * share[SAND] * np.maximum(erg, .35) + .12 * share[TURF] + .3 * share[LITTER] + .6 * share[MUD] + .15 * share[GRAVEL], 0, 3.98)
print('covered', round(time.time() - T0, 1))

# ---- dunes steeper than sand can stand, let go until every slip face lies at its own angle
fine_axis = -HALF + 2 * np.arange(2 * N); H2 = finer(h) + grain; E2 = finer(erg)
for w in ((slice(700, 3150), slice(1950, 3560)), (slice(2350, 3000), slice(900, 1750))):
    part = H2[w]; side = max(part.shape); room = [(0, side - k) for k in part.shape]; box = np.ascontiguousarray(np.pad(part, room, 'edge'))
    lim = np.ascontiguousarray(np.pad(np.where(E2[w] > .02, .63 + 2 * (1 - E2[w]), 1e9), room, 'edge').astype(np.float32)); C.slump(P(box), P(lim), side, f(2.), 60); H2[w] = box[:part.shape[0], :part.shape[1]]

# ---- the two streams: one level that never climbs, a bed below it and low banks beside it
level = np.zeros((2 * N, 2 * N), np.float32); near = np.full((2 * N, 2 * N), 1e9, np.float32); fx = np.zeros_like(level); fz = np.zeros_like(level)
def stream(points, half, tail=None):
    P_ = np.array(points, float); pts = np.concatenate([np.linspace(a, b, max(2, int(np.hypot(*(b - a)) / 2)), endpoint=False) for a, b in zip(P_, P_[1:])])
    k = np.ones(27) / 27; pts = np.stack([np.convolve(np.pad(pts[:, q], 13, 'edge'), k, 'valid') for q in (0, 1)], 1)
    s = np.arange(len(pts)) * 2.; d = np.gradient(pts, axis=0); d /= np.hypot(*d.T)[:, None]
    pts = pts + np.stack([-d[:, 1], d[:, 0]], 1) * (13 * np.sin(s / 71) + 7 * np.sin(s / 29 + 1))[:, None] * np.minimum(1, np.minimum(s, s[-1] - s) / 80)[:, None]
    at = lambda x, y: H2[int((OY - y + HALF) / 2), int((x + HALF) / 2)]
    lev = np.minimum.accumulate([min(at(x + a, y + b) for a in (-12, 0, 12) for b in (-12, 0, 12)) for x, y in pts]) - .3
    if tail is not None: lev = np.maximum(lev, tail)
    lev = np.maximum(np.convolve(np.pad(lev, 37, 'edge'), np.ones(75) / 75, 'valid'), .15); fall = np.clip(-np.gradient(lev) / 2, 0, .2); d = np.gradient(pts, axis=0); d /= np.hypot(*d.T)[:, None]
    for (x, y), l, (dx, dy), g in zip(pts, lev, d, fall):
        c, r = int((x + HALF) / 2), int((OY - y + HALF) / 2); w = slice(r - 45, r + 46), slice(c - 45, c + 46)
        q = np.hypot(fine_axis[w[1]][None, :] - x, (OY - fine_axis[w[0]])[:, None] - y).astype(np.float32); closer = q < near[w]
        near[w] = np.where(closer, q, near[w]); level[w] = np.where(closer, l, level[w]); v = .7 + 7 * np.sqrt(g); fx[w] = np.where(closer, dx * v, fx[w]); fz[w] = np.where(closer, -dy * v, fz[w])
    return lev[-1]
stream(RIVER, 6); stream(FEED, 4)
bend = np.repeat(np.repeat(noise(26, 121, 2), 2, 0), 2, 1); width = 5.5 + 1.8 * bend; bed = level - 1.05 + .3 * bend; bank = level + .35 + .10 * np.maximum(near - width, 0)
cut = smooth(width * .55, width * 1.35, near); shaped = bed * (1 - cut) + bank * cut; keep = smooth(16, 60, near); ashore = finer(smooth(-5, 25, land)); river = (near < 85) & (ashore > 0)
H2 = np.where(river, H2 + (shaped - H2) * (1 - keep) * ashore, H2).astype(np.float32)
H2 = np.where(river & (near > width * 1.35), np.maximum(H2, (level + .3 - .12 * np.maximum(near - 16, 0)) * (ashore > .5) - 99 * (ashore <= .5)), H2).astype(np.float32)
stand = np.where((near < 14) & (level > 0), level, 0); pool = finer(np.where((glass < 1.35), 23.2, 0).astype(np.float32)); stand = np.where(pool > 11, 23.2, stand)
stand = np.where(stand > H2 - .8, stand, 0)
print('watered', round(time.time() - T0, 1))

# ---- tracks: the easiest way between places, worn in and cut into steep ground as shelf roads
SPOT = dict(wreck=(2912, -300), south=(1700, -1700), north=(1960, 2190), lake=(1130, 470), blow=(1414, 200), kite=(60, -520), slotn=(430, -1060), slots=(640, -2170), salt=(-1230, -1690), black=(-2120, -1330),
    cone=(-820, -900), rim=(-820, -30), cove=(-1330, -150), ash=(-1330, -1010), ford=(-430, 735), flats=(-60, 1190), gun=(-2235, 1050), crest=(-1500, 640), east=(900, 1950))
WAYS = 'wreck-blow blow-lake lake-kite kite-slotn slotn-slots slots-south south-wreck kite-cone cone-salt salt-black black-ash-cone kite-rim rim-cove rim-ford ford-flats flats-lake flats-east east-north north-wreck ford-crest crest-gun crest-rim'.split()
M = 1024; coarse = np.ascontiguousarray(H2[::4, ::4]); sunk = np.maximum(coarse < .9, stand[::4, ::4] > 0); LEAST = .3
fee = np.ascontiguousarray(((1 + 40 * sunk + .5 * share[LAVA][::2, ::2] + .35 * share[LITTER][::2, ::2] + .4 * share[SAND][::2, ::2] * (coarse > 9) + 16 * E2[::4, ::4] * smooth(.27, .6, np.hypot(*np.gradient(coarse, 8.)))) * np.exp(.55 * noise(150, 131, 2)[::2, ::2])).clip(LEAST).astype(np.float32)); C.route.restype = ctypes.c_int
side_ = np.full((2 * N, 2 * N), 1e9, np.float32); road = np.zeros_like(side_); gone = np.zeros_like(side_); tracks = []
cell = lambda p: int(round((OY - p[1] + HALF) / 8)) * M + int(round((p[0] + HALF) / 8)); spot = lambda pts: np.clip(((pts + HALF) / 2).round().astype(int), 0, 2 * N - 1).T
even = lambda a, w: np.convolve(np.pad(a, w, 'edge'), np.ones(2 * w + 1) / (2 * w + 1), 'valid')
def find(points, fee):
    """The easiest way from point to point, rounded, one place every two metres."""
    path = np.empty(0, np.int32); ends = [cell(p) for p in points]
    for a, b in zip(ends, ends[1:]):
        part = np.empty(20000, np.int32); m = C.route(P(coarse), P(fee), M, f(8.), f(.15), f(LEAST), a, b, P(part), 20000); assert m > 1, points; path = np.concatenate([path[:-1], part[:m][::-1]])
    pts = np.stack([path % M, path // M], 1) * 8. - HALF
    for _ in range(3):
        pts = np.stack([even(a, 5) for a in even_steps(pts).T], 1)
    return pts
def even_steps(pts): s = np.concatenate([[0], np.hypot(*np.diff(pts, axis=0).T).cumsum()]); at = np.linspace(0, s[-1], int(s[-1] / 2) + 1); return np.stack([np.interp(at, s, pts[:, k]) for k in (0, 1)], 1)
def join(pts, others):
    """Where it runs beside an earlier track for long, it takes the course of that one. Two pairs of ruts would tear each other apart."""
    if not others: return pts
    old = np.concatenate(others)[:, :2]; off = np.hypot(pts[:, None, 0] - old[None, :, 0], pts[:, None, 1] - old[None, :, 1]); near = off.argmin(1); by = np.concatenate([[0], off.min(1) < 7, [0]]).astype(int)
    for a, b in np.flatnonzero(np.diff(by)).reshape(-1, 2): by[a + 1:b + 1] = b - a > 20
    return even_steps(pts + even(by[1:-1].astype(float), 6)[:, None] * (old[near] - pts))
def tread(pts):
    """The next one likes to follow it."""
    path = np.unique(((pts[:, 1] + HALF) / 8).round().astype(int) * M + ((pts[:, 0] + HALF) / 8).round().astype(int)); fee.reshape(-1)[path] = np.maximum(LEAST, .45 * fee.reshape(-1)[path])
for way_ in WAYS:
    pts = laid[way_] if way_ in laid else join(find([SPOT[k] for k in way_.split('-')], fee), tracks)
    # Where it runs along an earlier track, it starts or ends at the junction.
    q = spot(pts); alone = np.flatnonzero(side_[q[1], q[0]] > 7)
    if len(alone) > 75: pts = pts[max(0, alone[0] - 2):alone[-1] + 3]
    laid[way_] = pts = pts.astype(np.float32); tread(pts)
    q = spot(pts); y = even(H2[q[1], q[0]], 12); gap = np.hypot(*np.diff(pts, axis=0).T); limit = .25
    for _ in range(600):
        g = np.clip(np.abs(np.diff(y)) - limit * gap, 0, None) * np.sign(np.diff(y)); y[:-1] += .5 * g; y[1:] -= .5 * g
    tracks.append(pts)
    # Measure to the line between two points, so a shoulder runs straight past the grid.
    off = np.abs(H2[q[1], q[0]] - y)
    for i in range(len(pts) - 1):
        (x, z_), (dx, dz) = pts[i], pts[i + 1] - pts[i]
        c, r = int((x + .5 * dx + HALF) / 2), int((z_ + .5 * dz + HALF) / 2); w = slice(r - 9, r + 10), slice(c - 9, c + 10)
        px, pz = fine_axis[w[1]][None, :] - x, fine_axis[w[0]][:, None] - z_; t = np.clip((px * dx + pz * dz) / (dx * dx + dz * dz), 0, 1)
        d = np.hypot(px - t * dx, pz - t * dz).astype(np.float32); closer = d < side_[w]
        side_[w] = np.where(closer, d, side_[w]); road[w] = np.where(closer, y[i] + t * (y[i + 1] - y[i]), road[w]); gone[w] = np.where(closer, off[i] + t * (off[i + 1] - off[i]), gone[w])
# Behind the beach one line keeps to the crests, and three more find the gentle sides to climb up to it. X and Z, as in places.py.
CRESTS = [(2590, -905), (2427, -864), (2540, -590), (2618, -224), (2441, 172), (2584, 554), (2570, 760), (2556, 900), (2594, 1090), (2474, 1364), (2330, 1560)]
RISES = [[(2880, -180), (2618, -224)], [(2925, 200), (2441, 172)], [(2885, 790), (2556, 900)]]
ground = H2[::2, ::2]; below = smooth(2.5, -1.5, ground - blur(ground, 60))[::2, ::2]; over_ = np.ascontiguousarray((fee + 7 * below).astype(np.float32))
climbs = []
for line, cost in ((CRESTS, over_), *((r, fee) for r in RISES)): climbs.append(join(find([(x, OY - z) for x, z in line], cost), tracks + climbs))
gy, gx = np.gradient(blur(h, 30), CELL); steep = np.maximum(finer(smooth(.08, .2, np.hypot(gx, gy))), smooth(.25, .8, gone)) * (1 - E2) * (stand == 0) * smooth(18, 13, side_); o = np.maximum(side_ - 3.4, 0)
H2 += (np.clip(H2, road - 1.1 * o, road + 1.5 * o) - H2) * steep; wear = np.clip(1.25 - side_ / 4.6, 0, 1)
# Fords are shallow enough for a bike, and no track dips below the tide.
H2 = np.where((stand > 0) | (side_ < 14), np.maximum(H2, np.where(stand > 0, stand - .42, .35) - 1.2 * smooth(6, 14, side_)), H2).astype(np.float32)

# ---- places that were dug and built. Only the first 24 tracks have a name and a time, the others are just worn in.
isle = types.SimpleNamespace(high=H2, stand=stand, share=share, tint=tint, moisture=moisture, loose=loose, growth=growth, wear=np.zeros((N, N), np.float32), fx=np.where(near < 14, fx, 0), fz=np.where(near < 14, fz, 0))
places.meadow(isle, plain, strip); places.fray(isle, (plain, salt, smooth(1.75, 1.15, glass), stone), np.maximum(smooth(.28, .5, slope), smooth(.8, 1, strip)))
(dug, pit), wet = places.pit(isle, tracks), places.swamp(isle, tracks); tracks += [dug[0], wet[0], *dug[1:], *wet[1:]]; places.leaps(isle, tracks[:len(WAYS)], erg); tracks += places.descent(isle, tracks); places.geysers(isle); tracks += places.ridge(isle); hewn, stone_pit = places.quarry(isle); tracks += hewn; fern, gorge = places.fall(isle); tracks += fern + climbs; tracks += places.ship(isle) + places.mine(isle) + places.plane(isle) + places.bars(isle); H2, stand = isle.high, isle.stand
wear *= 1 - .9 * E2; wear4 = np.maximum(wear[::2, ::2], isle.wear)
for i, pts in enumerate(tracks): q = spot(pts); tracks[i] = np.column_stack([pts, H2[q[1], q[0]]]).astype('<f4')
print('tracked', round(time.time() - T0, 1), 'km', round(sum(np.hypot(*np.diff(t[:, :2], axis=0).T).sum() for t in tracks) / 1000, 1))

# ---- write
OUT.mkdir(parents=True, exist_ok=True)
u8 = lambda a: np.clip(np.rint(a), 0, 255).astype(np.uint8)
scale = lambda a: np.clip(np.rint((a + 64) * 128), 0, 65535).astype('<u2')
q = np.moveaxis(share, 0, 2) * 255; low = np.floor(q); need = (255 - low.sum(2)).astype(int); order = np.argsort(-(q - low), 2); rank = np.argsort(order, 2); (low + (rank < need[..., None])).astype(np.uint8).tofile(OUT / 'cover.bin')
np.dstack([u8(tint * 255), u8(wear4 * 255)]).tofile(OUT / 'tint.bin')
np.dstack([u8(moisture * 255), u8(loose * 64), u8(growth * 255), np.zeros((N, N), np.uint8)]).tofile(OUT / 'state.bin')
some = np.where(stand[::2, ::2] > 0, scale(stand[::2, ::2]), 0).astype('<u2'); flow = lambda a: np.clip(np.rint(a[::2, ::2] * 16), -127, 127).astype(np.int8)
np.dstack([some.view(np.uint8).reshape(N, N, 2), flow(isle.fx).view(np.uint8), flow(isle.fz).view(np.uint8)]).tofile(OUT / 'water.bin')
# from the water's edge itself, leaving out the stacks, pools and sandbars that stand off it
above = (H2 > 0) & ~isle.bars; above[np.repeat(np.repeat((stack > 2) & (land <= 0), 2, 0), 2, 1)] = False
def away(mask): m = np.ascontiguousarray(mask.astype(np.uint8)); out = np.empty(mask.shape, np.float32); C.distance(P(m), P(out), len(m)); return out * 2
def big(mask):
    """Drop patches less than 24 m across."""
    return away(away(~mask) > 12) < 12.1
above = big(above); above = ~big(~above); far = away(~above) - away(above); inshore = far[::2, ::2]
swell = np.sqrt(surf.heights(-inshore) / surf.GREAT); clear = smooth(8, 40, away(np.repeat(np.repeat(stack > .1, 2, 0), 2, 1))[::2, ::2])
H2 = np.where(far < -20, H2 + finer(surf.shape(h, -inshore, swell, clear) - h), H2); high = scale(np.maximum(H2, -60)); high.tofile(OUT / 'height.bin'); (OUT / 'sheet.bin').write_bytes(places.sheets([pit, stone_pit, gorge], high / 128. - 64))
sill, passed, shelf = surf.shoal(np.where(stack > .1, depth, H2[::2, ::2]), inshore); u16 = lambda a: np.clip(np.rint(a), 0, 65535).astype('<u2')
np.dstack([u16((inshore + 2048) * 16), u16((sill + 60) * 1024), u16((passed + 60) * 1024), u16(shelf * 262144)]).tofile(OUT / 'shore.bin'); u16(65535 * swell[::4, ::4]).tofile(OUT / 'swell.bin')
def lines(name, rows):
    with open(OUT / name, 'wb') as out: out.write(np.array([len(rows)] + [len(r) for r in rows], '<i4').tobytes()); [out.write(r.tobytes()) for r in rows]
lines('tracks.bin', tracks); breaks = surf.fronts(inshore, sill, shelf, swell); lines('fronts.bin', breaks)
with open(LAID, 'wb') as out: np.savez_compressed(out, **laid)
# tools/check compares this with the scripts, so an old survey is noticed.
(OUT / 'sources.txt').write_text(hashlib.sha256(b''.join(f.read_bytes() for f in sorted(HERE.glob('*.[pc]*')))).hexdigest() + '\n')
print('curling coast km', round(sum(map(len, breaks)) * .003, 1), 'in', len(breaks))
print('land km2', round(float((H2 > 0).mean() * 8.192 ** 2), 2), 'peak', round(float(H2.max())), 'lowest', round(float(H2.min())), round(time.time() - T0, 1), 's')
if '--proof' in sys.argv:
    gy, gx = np.gradient(H2, 2.); nz = 1 / np.sqrt(1 + gx * gx + gy * gy); sh = np.clip((gx * .55 + gy * .55 + .63) * nz, 0, 1)[::2, ::2, None]
    c = (tint * (1 - .3 * wear4[..., None]) + .09 * wear4[..., None]) * 255 * (.35 + .95 * sh); sea = np.array([40, 110, 135]) * np.exp(np.minimum(h, 0) / 14)[..., None] + 12; c = np.where(h[..., None] < 0, sea, c); c = np.where(stand[::2, ::2, None] > H2[::2, ::2, None], [45, 120, 130], c)
    Image.fromarray(c.clip(0, 255).astype(np.uint8)).save(sys.argv[sys.argv.index('--proof') + 1])
