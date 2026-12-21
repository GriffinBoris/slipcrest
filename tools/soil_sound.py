"""Synthesize an irregular bed of low scrapes and individual grains for the tires."""
from pathlib import Path
import wave

import numpy as np


rate = 44100
rng = np.random.default_rng(3483)
length = 4 * rate
hz = np.fft.rfftfreq(length, 1 / rate)


def filtered(center, width):
    weights = np.exp(-((hz - center) / width) ** 2)
    values = np.fft.irfft(weights * np.fft.rfft(rng.normal(size=length)))
    return values / np.std(values)


# Continuous filtered grains break up the scrape without isolated loud ticks.
scrape = filtered(181, 96) + .45 * filtered(565, 320)
swells = np.clip(.62 + .2 * filtered(6, 9), .22, 1.1)
grains = .21 + .85 * np.tanh(np.maximum(filtered(37, 80), 0)) ** 2
mix = swells * scrape + .17 * grains * (filtered(1860, 1280) + .35 * filtered(5400, 1960))
mix = np.tanh(.139 * (mix - np.mean(mix)) / np.std(mix))
target = Path(__file__).resolve().parents[1] / 'assets/audio/soil.wav'
with wave.open(str(target), 'wb') as out:
    out.setparams((1, 2, rate, 0, 'NONE', 'NONE'))
    out.writeframes((mix * 32000).astype('<i2').tobytes())
