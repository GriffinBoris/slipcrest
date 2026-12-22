"""Prepare mono wind, landing and tire sounds for the real-time vehicle mixer."""
from pathlib import Path
import wave

import numpy as np

RATE = 44100
ROOT = Path(__file__).resolve().parents[1]
AUDIO = ROOT / "assets/audio"
rng = np.random.default_rng(211)


def save(name, signal, level=.16):
    signal = signal - np.mean(signal)
    signal = np.tanh(signal * level / np.std(signal))
    with wave.open(str(AUDIO / (name + ".wav")), "wb") as out:
        out.setparams((1, 2, RATE, 0, "NONE", "NONE"))
        out.writeframes((signal * 32000).astype("<i2").tobytes())


def band(t, mid, width):
    source = rng.normal(0, 1, len(t))
    hz = np.fft.rfftfreq(len(t), 1 / RATE)
    signal = np.fft.irfft(np.fft.rfft(source) * np.exp(-((hz - mid) / width) ** 2), n=len(t))
    return signal / np.std(signal)


if __name__ == "__main__":
    # The rider's speed and the weather supply the wind envelope in the game.
    t = np.arange(4 * RATE) / RATE
    save('wind', band(t, 330, 270) + .73 * band(t, 132, 110) + .25 * band(t, 1200, 630), .121)
    scrub = band(t, 1100, 870) * .59 + .4 * band(t, 5900, 2800) + band(t, 480, 310)
    save('scrub', scrub * (.42 + .78 * rng.random(len(t)) ** 3 + .10 * band(t, 30, 24)), .135)

    # Landing is a one-shot. Vary its pitch and level per contact in the mixer.
    t = np.arange(int(.63 * RATE)) / RATE
    save('land', np.minimum(t * 450, 1) * (
        np.exp(-15*t) * (2 * band(t, 99, 81) + np.sin(2*np.pi*(124*t - 66*t*t)))
        + np.exp(-8*t) * (band(t, 710, 380) * .51 + .25 * band(t, 3600, 1500))), .125)
