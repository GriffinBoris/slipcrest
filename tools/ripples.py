"""Grow the transverse wind-ripple field shared by every scale of dry sand.

A Swift-Hohenberg flow with a preferred wind direction organises noise into
long, nearly parallel crests that wander, pinch out and fork the way real
ripples do. Stop it early, before the forks heal. The result tiles. x is
crosswind, y is downwind, and one tile holds WAVES crests, so the shader can
draw both hand-wide ripples and metre-wide megaripples with it.

R, G are the ground slopes, B is height and A is the sky left open by the
neighbouring crests. Run: python3 tools/ripples.py
"""
from pathlib import Path

import numpy as np
from PIL import Image

SIZE, GROW, WAVES = 1024, 512, 32
SLOPE = .64  # Full-scale slope of the R and G channels.
rng = np.random.default_rng(40817)
f = np.fft.fftfreq(GROW, d=1 / GROW)
fx, fy = f[None, :], f[:, None]
kx, ky = fx / WAVES, fy / WAVES


def noise(cells, amount):
    band = np.exp(-(np.hypot(fx, fy) / cells)**2)
    field = np.fft.ifft2(np.fft.fft2(rng.standard_normal((GROW, GROW))) * band).real
    return amount * field / field.std()


def enlarge(field):
    # Resample the band-limited crests in frequency space, without a seam.
    source = np.fft.fftshift(np.fft.fft2(field))
    wide = np.zeros((SIZE, SIZE), complex)
    edge = (SIZE - GROW) // 2
    wide[edge:edge + GROW, edge:edge + GROW] = source
    return np.fft.ifft2(np.fft.ifftshift(wide)).real * (SIZE / GROW)**2


# Growth varies between sheltered hollows and open sand. Each patch of noise
# picks its own crests, and they fork where neighbouring patches meet.
growth = .42 + noise(6, .17)
veer = noise(5, .26)
linear = -1.2 * (kx**2 + ky**2 - 1)**2 - .62 * kx**2
step = .5
decay = 1 / (1 - step * (linear - .2))
bed = noise(90, .2)
for _ in range(74):
    spectrum = np.fft.fft2(bed)
    # The local wind turns the preferred axis: an extra cross derivative.
    twist = np.fft.ifft2(-kx * ky * spectrum).real * veer
    push = (growth + .2) * bed + .3 * bed**2 - bed**3 + twist
    bed = np.fft.ifft2((spectrum + step * np.fft.fft2(push)) * decay).real

bed = enlarge(bed - bed.mean())
bed /= bed.std()
wave = SIZE / WAVES
# Lean each crest downwind: a long stoss slope and a short, steep lee face.
y, x = np.mgrid[:SIZE, :SIZE]
at = y - .055 * wave * bed
low = np.floor(at).astype(int)
t = at - low
bed = bed[low % SIZE, x] * (1 - t) + bed[(low + 1) % SIZE, x] * t

# Heights are in wavelengths. Real ripples stand about a fifteenth as high.
height = (bed - bed.mean()) / bed.std() * .0235
# Positive where the ground falls away, like every other bed normal here.
sx = (np.roll(height, 1, 1) - np.roll(height, -1, 1)) * wave / 2
sy = (np.roll(height, 1, 0) - np.roll(height, -1, 0)) * wave / 2
shade = np.zeros_like(height)
for reach in (.12, .22, .36, .5):
    d = max(1, round(reach * wave))
    rise = np.maximum(np.roll(height, d, 0), np.roll(height, -d, 0)) - height
    shade = np.maximum(shade, rise / reach)
image = np.stack([.5 + sx / (2 * SLOPE), .5 + sy / (2 * SLOPE), .5 + height * 5., 1 - np.clip(shade * 1.9, 0, 1)], -1)
print(f'slope rms {sx.std():.3f} {sy.std():.3f}  peak {np.abs(sy).max():.3f}  height {height.min():.3f}..{height.max():.3f}')
target = Path(__file__).parents[1] / 'assets/sand/crests.png'
Image.fromarray(np.uint8(np.clip(image * 255 + .5, 0, 255)), 'RGBA').save(target)
