"""Build Slipcrest's original three-cylinder and cross-plane V8 exhaust banks.

Run python3 tools/exhaust.py with NumPy. These are dry mono banks, prepared
at 5,400 rpm. Vehicle speed, spool/load, collector choice and interpolation
between firing cycles are applied in the live mixer.
"""
from pathlib import Path
import wave

import numpy as np

RATE = 44_100
CYCLE = RATE // 45  # two crank revolutions
N = 135 * CYCLE
ASSETS = Path(__file__).resolve().parents[1] / "assets/audio"


def write(name, samples):
    y = samples - samples.mean()
    y = np.tanh(y * (.167 / y.std()))
    with wave.open(str(ASSETS / (name + ".wav")), "wb") as stream:
        stream.setparams((1, 2, RATE, 0, "NONE", "NONE"))
        stream.writeframes((32000 * y).astype("<i2").tobytes())


def noise(rng, center, width):
    hz = np.fft.rfftfreq(N, 1 / RATE)
    eq = np.exp(-((hz - center) / width) ** 2) * np.minimum(1., (hz / 48.) ** 2)
    y = np.fft.irfft(np.fft.rfft(rng.standard_normal(N)) * eq)
    return y / y.std()


def exhaust(rng, turbo):
    # On a cross-plane crank the two banks see uneven intervals even
    # though the firing sequence as a whole has a pulse every 90 degrees.
    sides = [0, 0, 0] if turbo else [0, 1, 0, 0, 1, 0, 1, 1]
    tube = [0, .046, -.032] if turbo else [0, .03, -.018, .02, 0, .05, -.014, -.033]
    intervals = CYCLE / len(sides)
    wave = np.zeros(N)
    for bank in range(1 if turbo else 2):
        pulses = np.zeros(N)
        for cycle in range(N // CYCLE):
            for i, collector in enumerate(sides):
                if collector != bank:
                    continue
                # Slightly different header lengths and pressure each time.
                event = i + .14 + tube[i] + rng.normal(0., .014)
                at = cycle * CYCLE + event * intervals
                j = int(at)
                amplitude = rng.uniform(.79, 1.21)
                pulses[j:j + 2] += amplitude * np.array([1 - (at - j), at - j])
        t = np.arange(round(RATE * .095)) / RATE
        bore = 242. if turbo else 140. - bank * 14.
        body = np.sin(np.pi * 2 * t * bore) * np.exp(-t * (114. if turbo else 79.))
        bark = np.sin(np.pi * 2 * t * (bore * 3.17)) * np.exp(-t * 310)
        snap = np.sin(np.pi * 2 * t * (bore * 8.73)) * np.exp(-t * 860)
        response = body + (.32 if turbo else .43) * bark + .26 * snap
        tone = np.fft.irfft(np.fft.rfft(pulses) * np.fft.rfft(response, N))
        echo = .0017 if turbo else .0046 + .0003 * bank
        tone -= .47 * np.roll(tone, round(RATE * echo))
        tone += .16 * np.roll(tone, round(RATE * echo * 2.4))
        if bank:
            tone = np.roll(tone, round(RATE * .00118)) * .63
        wave += tone
    wave /= wave.std()
    wave += .21 * noise(rng, 410, 315) + .073 * noise(rng, 1100, 620)
    if turbo:
        # A narrow turbine whistle wanders above a broader intake hiss.
        # Broadband modulation keeps it from turning into a sustained beep.
        intake = noise(rng, 2480, 1180) * .11 + noise(rng, 1615, 64) * .079
        wave += intake * (1. + .23 * noise(rng, 12, 8))
    else:
        wave += .22 * noise(rng, 101, 64) + .092 * noise(rng, 1840, 890)
    return wave


if __name__ == "__main__":
    write("triple", exhaust(np.random.default_rng(3400), True))
    write("v8", exhaust(np.random.default_rng(8150), False))
