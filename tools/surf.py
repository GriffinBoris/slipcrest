"""Generate the short-wave slope spectrum and foam lookup for Kestrel Coast."""
from pathlib import Path

import numpy as np

SIZE, METRES = 1024, 24
rng = np.random.default_rng(17822)
k = 2 * np.pi * np.fft.fftfreq(SIZE, d=METRES / SIZE)
kx, kz = k[None, :], k[:, None]
freq = np.maximum(.001, np.hypot(kx, kz))
seed = np.fft.fft2(rng.standard_normal((SIZE, SIZE)))
# Wind favors short crests approximately parallel to the shore. The four
# longer swells are evaluated in world coordinates in surf.gdshaderinc.
energy = np.exp(-(3.4 / freq)**2 - (freq / 53)**2) * (.19 + ((kz - .22 * kx) / freq)**4)
spectrum = seed * np.sqrt(energy) / freq**2
r = np.fft.ifft2(1j * kx * spectrum).real
g = np.fft.ifft2(1j * kz * spectrum).real


def warp(power):
    phase = np.fft.fft2(rng.standard_normal((SIZE, SIZE)))
    field = np.fft.ifft2(phase * np.exp(-(freq / 32)**2) / (.8 + freq)**power).real
    return field / field.std()


density = warp(1.21)
z, x = np.ogrid[:SIZE, :SIZE]


def lace(n):
    # Distance to the next-nearest air cell leaves fine, irregular filaments.
    u = (x * n / SIZE + .37 * warp(1.63) + .13 * density).astype('f')
    v = (z * n / SIZE + .28 * warp(1.46)).astype('f')
    jitter = rng.uniform(.11, .89, (n, n, 2)).astype('f')
    i, j = np.floor(u).astype('i'), np.floor(v).astype('i')
    first, second = np.full_like(u, 10), np.full_like(u, 10)
    for a in range(-1, 2):
        for b in range(-1, 2):
            du = a + jitter[(j + b) % n, (i + a) % n, 0] - (u - i)
            dv = b + jitter[(j + b) % n, (i + a) % n, 1] - (v - j)
            d = (du * du + dv * dv).astype('f')
            second = np.minimum(second, np.maximum(first, d))
            first = np.minimum(first, d)
    return np.exp(-9 * (np.sqrt(second) - np.sqrt(first)))


foam = .60 * lace(52) + .40 * lace(107)
gain = .174 / g.std()
data = np.stack((.5 + r * gain, .5 + g * gain, .5 + .19 * density, foam), axis=-1)
out = Path(__file__).resolve().parents[1] / "assets/sand/surf.bin"
np.rint(np.clip(data, 0, 1) * 255).astype('u1').tofile(out)
