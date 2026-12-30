"""Bake Slipcrest Island into assets/island. Run: python3 tools/island/bake.py [--proof map.png]

height  4096 x 4096 u16  2 m   metres = raw / 128 - 64, mean sea level is zero
cover   2048 x 2048 x 8  4 m   shares of sand, turf, litter, mud, lava, sandstone, salt, gravel, adding up to 255
tint    2048 x 2048 x 4  4 m   sRGB colour of the bare ground from afar, then how worn a track is
state   2048 x 2048 x 4  4 m   moisture, loose depth in 1/64 m, growth, spare
water   2048 x 2048 x 4  4 m   u16 level of lakes and rivers on the height scale, zero for none, then flow x and z in 1/16 m/s
shore   2048 x 2048 x 2  4 m   (raw - 128) * 4 metres inland, share of the ocean swell that reaches this shore

Row j and column i of every file lie at x = -4096 + step * i, z = -4096 + step * j."""
import sys, time
import numpy as np
from PIL import Image
T0 = time.time()
from shape import *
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
    m = np.clip(mask, 0, 1).astype(np.float32); tint = tint * (1 - m[..., None]) + np.array(colour, np.float32) * m[..., None]
    if kind is not None: share[:] = share * (1 - m); share[kind] += m
lava = smooth(-500, -1000, X) * smooth(420, -150, Y - .25 * (X + 1500) + 140 * n1)
wet = np.clip(smooth(.9, 2., rain + .35 * n1) + .8 * np.exp(-(way / 120) ** 2), 0, 1) * (1 - lava)
over(.75 * smooth(-.6, .8, n1) * (1 - lava), [.40, .40, .20])
over(.92 * wet, [.23, .27, .11], LITTER)
over(lava * .97, [.155, .135, .125], LAVA)
over(lava * smooth(.35, .9, noise(300, 7, 3, .55) + .5 * n2) * .95, [.075, .072, .075])
over(smooth(760, 470, R) * smooth(300, 430, R + 50 * n2) * (.45 + .35 * n2) * smooth(80, 200, h), [.36, .17, .10], GRAVEL)
over(smooth(.75, 1.25, slope + .12 * n3) * (1 - stone) * (1 - erg) * (1 - lava) * .9, [.37, .33, .28], GRAVEL)
over(plain * (.8 + .2 * n2), [.60, .55, .29], TURF)
over(stone, [.63, .33, .19], STONE)
for lo, colour in ((17, [.80, .55, .36]), (28, [.66, .31, .17]), (43, [.85, .68, .49]), (52, [.70, .37, .21]), (68, [.80, .51, .32]), (80, [.72, .42, .26]), (93, [.88, .72, .54])):
    over(stone * smooth(lo, lo + 3, h + 2.5 * n2 + 1.2 * n3), colour)
over(erg * .97, [.84, .66, .43], SAND)
scrub = erg * smooth(.9, 1.7, n1 - 1.1 * smooth(900, 1700, X) + .5 * n2 + .5); over(.6 * scrub, [.42, .41, .22])
west = smooth(-700, -1100, X)[..., None]; south = (smooth(-1500, -1800, Y) * smooth(-700, -300, X) * smooth(1300, 900, X))[..., None]
beachy = (np.array([.86, .72, .51]) * (1 - south) + np.array([.84, .60, .44]) * south) * (1 - west) + np.array([.13, .12, .12]) * west
m = np.clip(np.maximum(smooth(95, 20, land) * smooth(9, 3, h) * smooth(.8, .45, slope), smooth(190, 150, land + 25 * n2) * smooth(1500, 1800, X) * (h < 9)), 0, 1) * (land > -60)
tint = tint * (1 - m[..., None]) + beachy.astype(np.float32) * m[..., None]; share *= 1 - m; share[SAND] += m
over(smooth(1.75, 1.15, glass) * smooth(1., 1.04, glass) * (h > 0) * .95, [.93, .90, .82], SAND)
over(mud * .95 * (1 - .25 * smooth(.3, 1., n2)), [.27, .215, .155], MUD); over(mud * smooth(.2, .9, n2 + .4 * n3) * .7, [.17, .145, .115])
over(salt * (.93 + .05 * n3), [.93, .91, .88], SALT); over(salt * smooth(.5, 1.1, n2) * .5, [.80, .66, .60])
under = np.clip(-h / 1.5, 0, 1) * (1 - np.clip(share[LAVA] + share[STONE], 0, 1)); over(under, [.72, .68, .52], SAND)
growth = np.clip(wet * 1.15 * smooth(-.9, .3, n1 + .8 * n2) + .35 * share[TURF], 0, 1) * (1 - share[SAND]) * smooth(1., 4., h)
moisture = np.clip(np.maximum(.75 * wet, np.maximum(mud, smooth(3, .3, h))), 0, 1) * (1 - .8 * erg)
loose = np.clip(4 * share[SAND] * np.maximum(erg, .35) + .12 * share[TURF] + .3 * share[LITTER] + .6 * share[MUD] + .15 * share[GRAVEL], 0, 3.98)
print('covered', round(time.time() - T0, 1))

# ---- the two streams: one level that never climbs, a bed below it and low banks beside it
fine_axis = -HALF + 2 * np.arange(2 * N); H2 = finer(h)
level = np.zeros((2 * N, 2 * N), np.float32); near = np.full((2 * N, 2 * N), 1e9, np.float32); fx = np.zeros_like(level); fz = np.zeros_like(level)
def stream(points, half, tail=None):
    P_ = np.array(points, float); pts = np.concatenate([np.linspace(a, b, max(2, int(np.hypot(*(b - a)) / 6)), endpoint=False) for a, b in zip(P_, P_[1:])])
    k = np.ones(9) / 9; pts = np.stack([np.convolve(np.pad(pts[:, q], 4, 'edge'), k, 'valid') for q in (0, 1)], 1)
    s = np.arange(len(pts)) * 6.; d = np.gradient(pts, axis=0); d /= np.hypot(*d.T)[:, None]
    pts = pts + np.stack([-d[:, 1], d[:, 0]], 1) * (13 * np.sin(s / 71) + 7 * np.sin(s / 29 + 1))[:, None] * np.minimum(1, np.minimum(s, s[-1] - s) / 80)[:, None]
    at = lambda x, y: H2[int((OY - y + HALF) / 2), int((x + HALF) / 2)]
    lev = np.minimum.accumulate([min(at(x + a, y + b) for a in (-12, 0, 12) for b in (-12, 0, 12)) for x, y in pts]) - .3
    if tail is not None: lev = np.maximum(lev, tail)
    lev = np.maximum(np.convolve(np.pad(lev, 12, 'edge'), np.ones(25) / 25, 'valid'), .15); fall = np.clip(-np.gradient(lev) / 6, 0, .2); d = np.gradient(pts, axis=0); d /= np.hypot(*d.T)[:, None]
    for (x, y), l, (dx, dy), g in zip(pts, lev, d, fall):
        c, r = int((x + HALF) / 2), int((OY - y + HALF) / 2); w = slice(r - 45, r + 46), slice(c - 45, c + 46)
        q = np.hypot(fine_axis[w[1]][None, :] - x, (OY - fine_axis[w[0]])[:, None] - y).astype(np.float32); closer = q < near[w]
        near[w] = np.where(closer, q, near[w]); level[w] = np.where(closer, l, level[w]); v = .7 + 7 * np.sqrt(g); fx[w] = np.where(closer, dx * v, fx[w]); fz[w] = np.where(closer, -dy * v, fz[w])
    return lev[-1]
stream(RIVER, 6); stream(FEED, 4)
bend = np.repeat(np.repeat(noise(26, 121, 2), 2, 0), 2, 1); width = 5.5 + 1.8 * bend; bed = level - 1.05 + .3 * bend; bank = level + .35 + .10 * np.maximum(near - width, 0)
cut = smooth(width * .55, width * 1.35, near); shaped = bed * (1 - cut) + bank * cut; keep = smooth(16, 60, near); river = near < 85
H2 = np.where(river, shaped * (1 - keep) + np.maximum(H2, np.minimum(bank, H2 + 6)) * keep, H2).astype(np.float32)
stand = np.where((near < 14) & (level > 0), level, 0); pool = finer(np.where((glass < 1.35), 23.2, 0).astype(np.float32)); stand = np.where(pool > 11, 23.2, stand)
stand = np.where(stand > H2 - .8, stand, 0)
print('watered', round(time.time() - T0, 1))

# ---- write
OUT.mkdir(parents=True, exist_ok=True)
u8 = lambda a: np.clip(np.rint(a), 0, 255).astype(np.uint8)
scale = lambda a: np.clip(np.rint((a + 64) * 128), 0, 65535).astype('<u2')
scale(np.maximum(H2, -60)).tofile(OUT / 'height.bin')
q = np.moveaxis(share, 0, 2) * 255; low = np.floor(q); need = (255 - low.sum(2)).astype(int); order = np.argsort(-(q - low), 2); rank = np.argsort(order, 2); (low + (rank < need[..., None])).astype(np.uint8).tofile(OUT / 'cover.bin')
np.dstack([u8(tint * 255), np.zeros((N, N), np.uint8)]).tofile(OUT / 'tint.bin')
np.dstack([u8(moisture * 255), u8(loose * 64), u8(growth * 255), np.zeros((N, N), np.uint8)]).tofile(OUT / 'state.bin')
some = np.where(stand[::2, ::2] > 0, scale(stand[::2, ::2]), 0).astype('<u2'); flow = lambda a: np.where(near[::2, ::2] < 14, np.clip(np.rint(a[::2, ::2] * 16), -127, 127), 0).astype(np.int8)
np.dstack([some.view(np.uint8).reshape(N, N, 2), flow(fx).view(np.uint8), flow(fz).view(np.uint8)]).tofile(OUT / 'water.bin')
swell = np.clip(.32 + .68 * np.maximum(smooth(-500, -1300, X) * smooth(1900, 900, Y), smooth(1300, 2000, X) * smooth(2500, 1700, Y)) + .3 * smooth(-1700, -2100, Y), 0, 1) * (1 - .75 * smooth(-900, 1500, Y) * smooth(1300, 600, abs(X + 100))) * (1 - .7 * smooth(620, 420, R) * smooth(-2400, -2000, X))
np.dstack([u8(128 + land / 4), u8(255 * swell)]).tofile(OUT / 'shore.bin')
print('land km2', round(float((H2 > 0).mean() * 8.192 ** 2), 2), 'peak', round(float(H2.max())), 'lowest', round(float(H2.min())), round(time.time() - T0, 1), 's')
if '--proof' in sys.argv:
    gy, gx = np.gradient(H2, 2.); nz = 1 / np.sqrt(1 + gx * gx + gy * gy); sh = np.clip((gx * .55 + gy * .55 + .63) * nz, 0, 1)[::2, ::2, None]
    c = tint * 255 * (.35 + .95 * sh); sea = np.array([40, 110, 135]) * np.exp(np.minimum(h, 0) / 14)[..., None] + 12; c = np.where(h[..., None] < 0, sea, c); c = np.where(stand[::2, ::2, None] > H2[::2, ::2, None], [45, 120, 130], c)
    Image.fromarray(c.clip(0, 255).astype(np.uint8)).save(sys.argv[sys.argv.index('--proof') + 1])
