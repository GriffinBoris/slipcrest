"""Bake the selected ElevenLabs takes offline with numpy, scipy and soundfile.

Run from the project root. chosen.txt contains a stem and a source filename
per line. Raw takes and the selection log stay on the editing machine.
"""
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.ndimage import gaussian_filter1d
from scipy.signal import butter, resample_poly, sosfiltfilt

from bake_engines import HOP, SLOW, beat

SOURCE = Path('build/eleven/takes2')
BANK = Path('assets/audio')
RATE = 44100
AMBIENCE = 'breeze gale surf ocean creek geyser boil falls marsh leaves day night generator'.split()
WHINES = dict(spool=(900, 1400), blower=(1000, 1700))
GROUND = 'sand_slow sand_fast carve packed salt rock gravel mud spin shallow deep plane shock'.split()


def level(x):
    return x / max(x.std(), 1e-7)


def rolloff(x, low, high):
    return sosfiltfilt(butter(3, (low, high), fs=RATE, btype='bandpass', output='sos'), x)


def tilted(x, corner, rise):
    """Louder by this many decibels with every octave above the corner."""
    octaves = np.log2(np.maximum(np.fft.rfftfreq(len(x), corner / RATE), 1))
    return np.fft.irfft(np.fft.rfft(x) * 10 ** (rise * octaves / 20), len(x))


def steady(x):
    # Reduce slow changes in level without flattening individual strokes.
    power = gaussian_filter1d(x[::32] ** 2, RATE * .075 / 32)
    scale = np.sqrt(np.interp(np.arange(len(x)), np.arange(len(power)) * 32, power))
    return x / np.maximum(scale, x.std() * .42)


def held(x, low, high):
    """The whine of a take on one steady note, so the game can set its pitch."""
    note = gaussian_filter1d(beat(resample_poly(x, 80, 441), low, high), 6)
    speed = np.interp(np.arange(len(x)) / RATE, np.arange(len(note)) * HOP / SLOW, note)
    turns = np.cumsum(speed / np.median(speed))
    return np.interp(np.arange(turns[0], turns[-1]), turns, x)


def bake(name, source):
    y, rate = sf.read(SOURCE / source, always_2d=True)
    assert rate == RATE
    x = rolloff(y.mean(1), 32, 14500)
    if name in GROUND:
        # Close foley can have more 8-12 kHz hiss than tread noise.
        x = steady(rolloff(x, 53, 4800))
    elif name in WHINES:
        loud = np.flatnonzero(gaussian_filter1d(abs(x), RATE * .05) > abs(x).mean() * .5)
        x = steady(held(rolloff(x, 350, 6000)[loud[0]:loud[-1]], *WHINES[name]))
    elif name == 'valve':
        # A short breath, not a long hiss.
        x = rolloff(x, 300, 5200)
        x = x[np.argmax(abs(x) > abs(x).max() * .05):][:int(.42 * RATE)]
        x *= np.linspace(0, 1, len(x))[::-1] ** 1.6 * np.minimum(1, np.arange(len(x)) / (.012 * RATE))
    elif name == 'geyser':
        # The take builds up for three seconds. In the game the outbreak does that.
        x = steady(x[3 * RATE:int(9.4 * RATE)])
    elif name == 'breeze':
        # A deep take with a little more air in it, and nothing left that could hiss.
        x = rolloff(tilted(x, 200, 6), 90, 900)
    elif name == 'leaves':
        x = rolloff(rolloff(x, 60, 2200), 60, 2200)
    elif name in ('day', 'workshop'):
        # These run all the time, and some takes whistle above 9 kHz.
        x = rolloff(rolloff(x, 60, 6300), 60, 6300)
    elif name not in AMBIENCE:
        x = rolloff(x, 33, 6800)
        hits = np.flatnonzero(abs(x) > abs(x).max() * .022)
        x = x[max(0, hits[0] - 380):hits[-1] + 2400]
        fade = min(len(x) // 3, 2500)
        rise = 6600 if name == 'twin_start' else 132
        x[:rise] *= np.linspace(0, 1, rise)
        x[-fade:] *= np.linspace(1, 0, fade)
    # Variable loop points crossfade in sample time in the mixer. Leave the
    # entire tail available instead of adding a second fade at a fixed seam.
    x = .91 * np.tanh(level(x) * .182)
    if name in AMBIENCE or name == 'thunder':
        sf.write(BANK / (name + '.ogg'), x, RATE, subtype='VORBIS')
    else:
        sf.write(BANK / (name + '.wav'), x, RATE, subtype='PCM_16')


if __name__ == '__main__':
    # Everything an engine plays but its starter comes from bake_engines.py.
    kept = {p.stem for p in BANK.iterdir() if p.suffix != '.import' and not p.stem.endswith('_idle')}
    for row in (SOURCE / 'chosen.txt').read_text().splitlines():
        if row.split()[0] in kept:
            bake(*row.split())
