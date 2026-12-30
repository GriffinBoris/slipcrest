#!/usr/bin/env python3
"""Survey the woodland floor: hummocks, silted hollows and roots.

Writes assets/sand/loam.bin, 512 x 512 RGBA8 over a 16 m tile. R is height in
1.25 mm steps around 128, GB the slopes (x 224) and A how deep a point lies in
its hollow. TerrainField and surface.gdshaderinc both read it.
"""

from pathlib import Path

import numpy as np

N = 512
SPAN = 16.0
STEP = SPAN / N
OUT = Path(__file__).resolve().parents[1] / "assets/sand/loam.bin"


def band(rng, low, high, angle=0.0, stretch=1.0):
    """Tiling noise with wavelengths between low and high metres, unit RMS."""
    k = np.fft.fftfreq(N, STEP)
    kx, kz = np.meshgrid(k, k)
    c, s = np.cos(angle), np.sin(angle)
    r = np.hypot((c * kx + s * kz) * stretch, c * kz - s * kx)
    with np.errstate(divide="ignore"):
        wave = np.where(r > 0, 1 / np.maximum(r, 1e-9), 1e9)
    gain = np.exp(-((np.log(wave) - np.log(low * high) / 2) / (np.log(high / low) / 2)) ** 2 / 2)
    gain[0, 0] = 0
    out = np.fft.ifft2(np.fft.fft2(rng.standard_normal((N, N))) * gain).real
    return out / out.std()


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def gradient(h):
    return ((np.roll(h, -1, 1) - np.roll(h, 1, 1)) / (2 * STEP),
            (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / (2 * STEP))


def blur(h, radius):
    k = np.fft.fftfreq(N, STEP)
    kx, kz = np.meshgrid(k, k)
    return np.fft.ifft2(np.fft.fft2(h) * np.exp(-2 * (np.pi * radius) ** 2 * (kx * kx + kz * kz))).real


def field():
    rng = np.random.default_rng(70214)

    # Zero crossings of a noise field form one connected net of drains. The
    # ground between them rises into rounded, vegetated hummocks.
    net = band(rng, 2.1, 5.4) + .24 * band(rng, .7, 1.5)
    mound = np.sqrt(net * net + .05)
    mound = 1 - np.exp(-1.25 * mound)
    swell = band(rng, 5.0, 11.0)
    lumps = band(rng, .34, .95)
    crumbs = band(rng, .12, .30)
    bed = .150 * mound + .017 * swell + .0078 * lumps * (.35 + mound) + .0020 * crumbs

    # Roots run in long bent lines and dive under the soil for part of the way.
    for angle, low, width in ((.5, 3.1, .070), (2.2, 2.6, .055)):
        line = band(rng, low, low * 1.9, angle, .42) + .10 * band(rng, .8, 1.6)
        gx, gz = gradient(line)
        away = np.abs(line) / np.maximum(np.hypot(gx, gz), .5)
        shown = smooth(.25, 1.1, band(rng, 2.4, 6.0))
        bed += .042 * shown * np.exp(-(away / width) ** 2) * (.5 + .5 * mound)

    # Silt settles level in the drains, so standing water has a flat floor.
    low = np.percentile(bed, 15)
    bed = low + .012 * np.logaddexp(0, (bed - low) / .012)
    bed = blur(bed, .022)
    return bed - bed.mean()


def pack(bed):
    h = np.rint(bed / .00125) + 128
    assert h.min() >= 0 and h.max() <= 255
    dx, dz = gradient(bed)
    deep = 1 - smooth(-.058, .026, bed - .35 * blur(bed, 1.4))
    print("Height in metres", np.percentile(bed, [0, 5, 25, 50, 75, 95, 100]).round(3), "rms", bed.std().round(4))
    print("Gradient", np.percentile(np.hypot(dx, dz), [50, 90, 99, 100]).round(3))
    print("Hollow", np.percentile(deep, [5, 25, 50, 75, 95]).round(3))
    data = np.stack([h, 128 + 224 * dx, 128 + 224 * dz, 255 * deep], axis=-1)
    return np.rint(np.clip(data, 0, 255)).astype("u1")


if __name__ == "__main__":
    pack(field()).tofile(OUT)
