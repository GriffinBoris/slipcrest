"""Cut the sounds of breaking trees from three packs of CC0 recordings.

Run from the project root with numpy, scipy and soundfile. The packs are listed in
docs/CREDITS.md and stay on the editing machine, unpacked below build/trees/dl.
"""
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, resample_poly, sosfiltfilt

PACKS = Path('build/trees/dl')
LEAVES = Path('build/eleven/takes2')
BANK = Path('assets/audio')
RATE = 44100
LONG = 'a/wood_impact/{}.mp3.flac'

# A trunk that breaks: the recording that splinters, the second of its first crack, how long it
# goes on, and the blow below it.
TRUNKS = [('crack04', .215, 1.15, 'impactwood14'), ('crack06', 1.6, .62, 'impactwood10'), ('crack02', .625, .95, 'impactwood12')]
SNAPS = ['c/bfh1_wood_breaking_04.ogg', 'b/wood_breaking_01.ogg', 'c/bfh1_wood_breaking_03.ogg']
TWIGS = ['c/bfh1_wood_breaking_01.ogg', 'b/wood_cracking_02.ogg', 'b/wood_cracking_04.ogg', 'c/bfh1_wood_breaking_04.ogg', 'b/wood_falling_02.ogg']


def read(path):
    y, rate = sf.read(path, always_2d=True)
    return resample_poly(y.mean(1), 147, 160) if rate == 48000 else y.mean(1)


def band(x, low, high):
    return sosfiltfilt(butter(2, (low, high), fs=RATE, btype='bandpass', output='sos'), x)


def start(x):
    """From just before the real blow on, whatever stirred ahead of it."""
    return x[max(0, np.argmax(abs(x) > abs(x).max() * .6) - 90):]


def add(x, y, at, gain):
    i = int(at * RATE)
    n = min(len(y), len(x) - i)
    x[i:i + n] += y[:n] * gain / max(abs(y).max(), 1e-7)


def save(name, x, loud, rise=60):
    fade = min(len(x) // 3, 4000)
    x[:rise] *= np.linspace(0, 1, rise)
    x[-fade:] *= np.linspace(1, 0, fade) ** 2
    x = np.tanh(1.6 * x / abs(x).max())
    sf.write(BANK / f'{name}.wav', x * loud / abs(x).max(), RATE, subtype='PCM_16')


def trunk(i, splinters, first, lasts, blow):
    x = np.zeros(int((lasts + .25) * RATE))
    wood = read(PACKS / LONG.format(splinters))[int(first * RATE):]
    # Close to a helmet and a motor, without the bright edge of the recording.
    add(x, band(wood, 90, 5200), 0, 1)
    add(x, band(start(read(PACKS / LONG.format(blow))), 45, 1400), .004, .8)
    save(f'crack{i}', x, .9)


def snap(i, path):
    x = np.zeros(int(.34 * RATE))
    add(x, band(start(read(PACKS / path)), 180, 4600), 0, 1)
    # Lower and a moment later, a second fibre.
    add(x, band(resample_poly(start(read(PACKS / TWIGS[i])), 7, 5), 150, 3000), .035 + .02 * i, .55)
    save(f'snap{i}', x, .7)


def crown(i):
    """Branches come down: leaves that rush up and die away, and twigs that break on the way."""
    some = np.random.default_rng(40 + i)
    lasts = 1.9 + .5 * i
    t = np.arange(int(lasts * RATE)) / RATE
    falls = .95 + .3 * i
    leaves = band(read(LEAVES / f'leaves-{i}.mp3')[RATE:][:len(t)], 160, 3800)
    x = np.zeros(len(t))
    swell = np.where(t < falls, .18 + .82 * (t / falls) ** 2, np.exp(-(t - falls) / .22))
    add(x, leaves / leaves.std() * swell, 0, .8)
    for _ in range(16 + 4 * i):
        at = falls * some.beta(3, 1.2) + .12 * some.random()
        y = band(resample_poly(start(read(PACKS / TWIGS[some.integers(len(TWIGS))])), int(some.integers(9, 17)), 10), 140, 3600)
        add(x, y, at, some.uniform(.12, .42))
    add(x, band(start(read(PACKS / LONG.format('crack08'))), 60, 1600), falls, .6)
    save(f'crown{i}', x, .75, 5000)


if __name__ == '__main__':
    for i, row in enumerate(TRUNKS):
        trunk(i, *row)
    for i, path in enumerate(SNAPS):
        snap(i, path)
    for i in range(2):
        crown(i)
