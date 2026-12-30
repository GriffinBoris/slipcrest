#!/usr/bin/env python3
"""Broken rock for cliff faces, as one repeating 12 m square.

Rock splits along planes, so the relief is made of flat, tilted faces at
several sizes that step past one another, and not of a noise field. Each step
leaves a lit arris above and a shaded recess below. Writes assets/ground/crag.png: the XY of the normal, the tone of each
block and the open sky in its recesses.

    python3 tools/crag.py [preview.png]
"""
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image

SIZE = int(os.environ.get('CRAG_SIZE', 2048))
SPAN = 12.0
TEXEL = SPAN / SIZE
rng = np.random.default_rng(417)

axis = (np.arange(SIZE, dtype=np.float32) + 0.5) * TEXEL
X, Y = np.meshgrid(axis, axis)
freq = np.fft.fftfreq(SIZE, TEXEL)
KX, KY = np.meshgrid(freq[: SIZE // 2 + 1], freq)
KX = np.abs(KX)
RADIUS = np.hypot(KX, KY)


def filtered(field, response):
    return np.fft.irfft2(np.fft.rfft2(field) * response, s=field.shape).astype(np.float32)


def blur(field, sigma):
    return filtered(field, np.exp(-2 * (np.pi * sigma * RADIUS) ** 2))


def noise(low, high, power=1.5, stretch=1.0):
    """Repeating noise between two wavelengths in metres, zero mean, unit deviation."""
    r = np.hypot(KX, KY / stretch)
    band = np.where(r > 0, np.maximum(r, 1e-6) ** -power, 0) * np.exp(-((r * high) ** 2)) * (1 - np.exp(-((r * low) ** 2)))
    out = filtered(rng.standard_normal((SIZE, SIZE)), band)
    return out / out.std()


def blocks(cols, rows, rise, tilt, warp, square=4, lean=0.0):
    """Flat tilted faces that step up and down where they meet. Returns height, distance to a joint and tone."""
    w, h = SPAN / cols, SPAN / rows
    px, py = X + warp[0], Y + warp[1]
    cx = (np.arange(cols) + 0.5 + rng.uniform(-0.46, 0.46, (rows, cols))) * w
    cy = (np.arange(rows)[:, None] + 0.5 + rng.uniform(-0.46, 0.46, (rows, cols))) * h
    # Most neighbours sit almost level and read as one face. A few step far.
    lift = rng.normal(0, 1, (rows, cols))
    lift = np.sign(lift) * np.abs(lift) ** 1.9 * 0.42 * rise
    gx = rng.normal(0, tilt, (rows, cols))
    gy = rng.normal(0, tilt * 0.8, (rows, cols))
    # Uneven reach gives large slabs beside small wedges.
    reach = rng.uniform(0, 0.5, (rows, cols))
    shade = rng.uniform(-1, 1, (rows, cols))
    ix, iy = np.floor(px / w).astype(int), np.floor(py / h).astype(int)
    best = np.full(px.shape, 1e9, np.float32)
    second = best.copy()
    height = np.zeros_like(best)
    tone = np.zeros_like(best)
    for dy in range(-2, 3):
        for dx in range(-2, 3):
            i, j = (ix + dx) % cols, (iy + dy) % rows
            ox = px - (cx[j, i] + (ix + dx - i) * w)
            oy = py - (cy[j, i] + (iy + dy - j) * h)
            # Joints run in two leaning sets, so blocks are nearer to bricks than to cells.
            a, b = np.abs(ox + lean * oy) / w, np.abs(oy - 0.6 * lean * ox) / h
            d = ((a**square + b**square) ** (2 / square) - reach[j, i]).astype(np.float32)
            first = d < best
            second = np.where(first, best, np.minimum(second, d))
            height = np.where(first, lift[j, i] + gx[j, i] * ox + gy[j, i] * oy, height).astype(np.float32)
            tone = np.where(first, shade[j, i], tone).astype(np.float32)
            best = np.minimum(best, d)
    return height, (second - best) * min(w, h) * 0.5, tone


def ramp(low, high, v):
    t = np.clip((v - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def worn(height, width):
    """Round the arrises. Two widths keep a crisp edge inside a soft one."""
    return 0.55 * blur(height, width) + 0.45 * blur(height, width * 0.35)


def build():
    wide = [noise(0.9, 5, 1.7) * 0.16 for _ in range(2)]
    fine = [noise(0.10, 0.9, 1.4) * 0.028 for _ in range(2)]
    warp = [a + b for a, b in zip(wide, fine)]
    big, gap1, tone1 = blocks(5, 3, 0.50, 0.13, warp, 7, 0.16)
    mid, gap2, tone2 = blocks(12, 7, 0.24, 0.17, warp, 6, -0.12)
    small, gap3, tone3 = blocks(30, 22, 0.095, 0.20, [0.5 * a + b for a, b in zip(wide, fine)], 4, 0.2)
    chip, _, tone4 = blocks(74, 60, 0.030, 0.22, [f * 0.6 for f in fine], 3, -0.25)

    # Some faces stay whole. Others have shattered into the smaller sizes.
    broken = ramp(-0.6, 1.0, noise(0.8, 4) + 0.5 * tone1)
    crumbled = ramp(-0.1, 1.3, noise(0.35, 2.4) + 0.6 * tone2)
    height = worn(big, 0.055) + worn(mid, 0.026) * (0.30 + 0.70 * broken)
    height += worn(small, 0.011) * (0.10 + 0.90 * crumbled) + worn(chip, 0.006) * (0.15 + 0.85 * crumbled)
    height += 0.030 * noise(0.08, 1.4, 1.5) + 0.0028 * noise(0.010, 0.10, 0.8) + 0.006 * noise(0.03, 0.5, 1.2, 4)

    # A few of the joints have opened. They fade in and out along their length.
    seam = np.exp(-gap1 / 0.022) * ramp(0.2, 1.2, noise(0.4, 2.4)) + 0.5 * np.exp(-gap2 / 0.012) * ramp(0.3, 1.3, noise(0.3, 1.6))
    height -= 0.09 * seam
    height = blur(height, 0.6 * TEXEL)

    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / (2 * TEXEL)
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) / (2 * TEXEL)
    normal = np.stack([-dx, -dy, np.ones_like(dx)], -1)
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)

    shade = np.zeros_like(height)
    for sigma, weight in ((0.015, 0.26), (0.05, 0.34), (0.16, 0.42), (0.5, 0.40)):
        shade += weight * np.clip((blur(height, sigma) - height) / (sigma * 0.8), 0, 1.4)
    sky = np.clip(1.03 - shade, 0.08, 1)

    tone = 0.5 + 0.12 * tone1 + 0.11 * tone2 * broken + 0.09 * tone3 * crumbled + 0.05 * tone4 * crumbled
    tone += 0.05 * noise(0.03, 0.8, 1.1) - 0.20 * np.clip(shade - 0.25, 0, 1)
    return height, normal, np.clip(tone, 0, 1), sky


if __name__ == '__main__':
    height, normal, tone, sky = build()
    root = Path(__file__).resolve().parent.parent
    out = np.dstack([normal[..., 0] * 0.5 + 0.5, normal[..., 1] * 0.5 + 0.5, tone, sky])
    Image.fromarray((out * 255 + 0.5).astype(np.uint8), 'RGBA').save(root / 'assets/ground/crag.png', optimize=True)
    print('height', height.min(), height.max(), 'slope', np.abs(normal[..., :2]).mean(), 'tone', tone.mean(), 'sky', sky.mean())
    if len(sys.argv) > 1:
        sun = np.array([0.55, 0.55, 0.62])
        lit = np.clip(normal @ (sun / np.linalg.norm(sun)), 0, 1)
        grey = (0.75 * lit + 0.25 * sky) * (0.35 + 0.9 * tone) * (0.4 + 0.6 * sky)
        Image.fromarray((np.clip(grey, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)).save(sys.argv[1])
