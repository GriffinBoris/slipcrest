#!/usr/bin/env python3
"""Repeating 3D noise for the cumulus deck.

Red is the body of a cloud: soft folds broken into round cells, so its surface
swells outwards in lobes. Green is finer cells that wear away the edges. The
128 slices lie on one 16 by 8 sheet, build/sky/vapour.png. Only the bake in
tools/cumulus.gd reads it, so it never ships with the game.

    python3 tools/vapour.py
"""
from pathlib import Path

import numpy as np
from PIL import Image

SIZE = 128
rng = np.random.default_rng(5150)
axis = (np.arange(SIZE, dtype=np.float32) + 0.5) / SIZE


def cells(count):
    """One at the centre of each cell, falling to zero between them."""
    seeds = rng.random((count, count, count, 3), dtype=np.float32)
    at = axis * count
    base = np.floor(at).astype(int)
    f = at - base
    best = np.full((SIZE, SIZE, SIZE), 9.0, np.float32)
    for dz in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                s = seeds[np.ix_((base + dz) % count, (base + dy) % count, (base + dx) % count)]
                d = (s[..., 0] + dx - f[None, None, :]) ** 2 + (s[..., 1] + dy - f[None, :, None]) ** 2 + (s[..., 2] + dz - f[:, None, None]) ** 2
                np.minimum(best, d, out=best)
    return 1 - np.clip(np.sqrt(best), 0, 1)


def folds(octaves):
    k = np.fft.fftfreq(SIZE, 1 / SIZE)
    r = np.sqrt(k[:, None, None] ** 2 + k[None, :, None] ** 2 + np.fft.rfftfreq(SIZE, 1 / SIZE)[None, None, :] ** 2)
    band = np.where(r > 0, np.maximum(r, 1) ** -2.6, 0) * (1 - np.exp(-((r / 3) ** 4))) * np.exp(-((r / octaves) ** 2))
    out = np.fft.irfftn(np.fft.rfftn(rng.standard_normal((SIZE,) * 3)) * band, s=(SIZE,) * 3, axes=(0, 1, 2))
    return np.clip(0.5 + out / out.std() * 0.19, 0, 1).astype(np.float32)


def stretch(v):
    low, high = np.percentile(v, (0.5, 99.5))
    return np.clip((v - low) / (high - low), 0, 1)


lobes = 0.60 * cells(4) + 0.27 * cells(9) + 0.13 * cells(18)
body = stretch(0.42 * folds(20) + 0.58 * stretch(lobes))
wear = stretch(0.56 * cells(8) + 0.29 * cells(16) + 0.15 * cells(32))
sheet = np.zeros((SIZE * 8, SIZE * 16, 3), np.uint8)
for z in range(SIZE):
    y, x = z // 16 * SIZE, z % 16 * SIZE
    sheet[y : y + SIZE, x : x + SIZE, 0] = body[z] * 255 + 0.5
    sheet[y : y + SIZE, x : x + SIZE, 1] = wear[z] * 255 + 0.5
out = Path(__file__).resolve().parent.parent / 'build/sky/vapour.png'
out.parent.mkdir(parents=True, exist_ok=True)
Image.fromarray(sheet).save(out, optimize=True)
print('body', body.mean(), 'wear', wear.mean(), out.stat().st_size)
