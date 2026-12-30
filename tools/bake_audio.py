"""Bake the selected ElevenLabs takes offline with numpy, scipy and soundfile.

Run from the project root. chosen.txt contains a stem and a source filename
per line. Raw takes and the selection log stay on the editing machine.
"""
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.ndimage import gaussian_filter1d
from scipy.signal import butter, sosfiltfilt

SOURCE = Path('build/eleven/takes2')
BANK = Path('assets/audio')
RATE = 44100
RPM = dict(idle=1400, low=2750, mid=4600, high=7200, limit=9500, coast=5200, intake=5900)
FIRINGS = dict(mx=1, atv=1, rail=4, twin=4, utv=3, truck=8)  # per two revolutions
AMBIENCE = 'breeze wind gale blowing surf ocean creek marsh leaves day night generator crusher workshop'.split()
GROUND = 'spool chain belt sand_slow sand_fast carve packed salt rock gravel mud spin shallow deep plane shock rattle'.split()


def level(x):
    return x / max(x.std(), 1e-7)


def rolloff(x, low, high):
    return sosfiltfilt(butter(3, (low, high), fs=RATE, btype='bandpass', output='sos'), x)


def steady(x):
    # Reduce slow changes in level without flattening individual strokes.
    power = gaussian_filter1d(x[::32] ** 2, RATE * .075 / 32)
    scale = np.sqrt(np.interp(np.arange(len(x)), np.arange(len(power)) * 32, power))
    return x / np.maximum(scale, x.std() * .42)


def motor(x, kind, band):
    # The takes have good pipe colour but the requested RPM is approximate.
    # Excite their smoothed spectral envelope with timed combustion pulses.
    # Keep the actual recording underneath for valve, air and exhaust noise.
    period = round(RATE * 120 / (FIRINGS[kind] * RPM[band]))
    length = len(x) // period * period
    x = steady(x[:length])
    freq = np.fft.rfftfreq(length, 1 / RATE)
    envelope = gaussian_filter1d(abs(np.fft.rfft(x)), 38 * length / RATE)
    pulse = np.zeros(length)
    # Uneven bank pressure gives the truck and boxer a slower underlying beat.
    weights = {'truck': [1, .46, .85, .42, .66, .94, .52, .71],
               'rail': [1, .76, .62, .86], 'twin': [1, .81]}.get(kind, [1])
    pulse[::period] = np.resize(weights, length // period)
    colour = (envelope / envelope.max()) ** .52 / (1 + (freq / 1700) ** 2)
    response = np.fft.rfft(pulse) * colour * (freq / (freq + 48))
    fired = np.fft.irfft(response / (1 + 1j * freq / 650), length)
    texture = rolloff(x, 45, 5100 if kind == 'twin' else 7400)
    body = .33 if band == 'intake' else .65 if band == 'coast' else 1.1
    return level(texture) + level(fired) * body


def bake(name, source):
    y, rate = sf.read(SOURCE / source, always_2d=True)
    assert rate == RATE
    x = rolloff(y.mean(1), 32, 14500)
    kind, _, band = name.partition('_')
    if kind in FIRINGS and band in RPM:
        x = motor(x, kind, band)
    elif name in GROUND:
        # Close foley can have more 8-12 kHz hiss than tread noise.
        x = steady(rolloff(x, 53, 4800))
    elif name in ('leaves', 'blowing', 'day'):
        x = rolloff(x, 110, 6300)
    elif name not in AMBIENCE:
        x = rolloff(x, 33, 6800)
        hits = np.flatnonzero(abs(x) > abs(x).max() * .022)
        x = x[max(0, hits[0] - 380):hits[-1] + 2400]
        fade = min(len(x) // 3, 2500)
        x[:132] *= np.linspace(0, 1, 132)
        x[-fade:] *= np.linspace(1, 0, fade)
    # Variable loop points crossfade in sample time in the mixer. Leave the
    # entire tail available instead of adding a second fade at a fixed seam.
    x = .91 * np.tanh(level(x) * .182)
    if name in AMBIENCE or name == 'thunder':
        sf.write(BANK / (name + '.ogg'), x, RATE, subtype='VORBIS')
    else:
        sf.write(BANK / (name + '.wav'), x, RATE, subtype='PCM_16')


if __name__ == '__main__':
    for row in (SOURCE / 'chosen.txt').read_text().splitlines():
        bake(*row.split())
