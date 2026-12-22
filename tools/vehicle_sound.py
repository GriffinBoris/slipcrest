"""Bake all six motor sets from selected local ElevenLabs takes.

Inputs stay in build/eleven/takes. The game needs only the baked WAVs.
No network, API key or generation credits are needed for this step.
"""
from pathlib import Path
import wave

import numpy as np

from sound import AUDIO, RATE, ROOT, save

TAKES = ROOT / "build/eleven/takes"


def normal(signal):
    return signal / signal.std()


def take(name, start, stop, bass=47., top=6200., tilt=.08, speed=1.):
    """Trim and equalize a clean passage before resampling to its reference rate."""
    raw = np.fromfile(TAKES / (name + ".dat"), "<f4")
    y = raw[round(start*RATE):round(stop*RATE)].astype(float)
    hz = np.fft.rfftfreq(len(y), 1/RATE)
    eq = np.minimum(1, hz/bass)**2 * (np.maximum(hz, 70)/300)**tilt
    eq /= 1 + (hz/top)**4
    y = np.fft.irfft(np.fft.rfft(y) * eq, n=len(y))
    # The original UTV cuts keep both endpoints. Interpolated cuts use
    # the last sample only as the right-hand neighbor of a fractional index.
    if speed is None:
        return normal(y)
    pos = np.arange(len(y))
    return normal(np.interp(np.arange(0, len(y)-1, speed), pos, y))


def original(name):
    """Use real engine texture from the existing recording banks."""
    with wave.open(str(AUDIO / (name + ".wav")), "rb") as stream:
        assert stream.getnchannels() == 1 and stream.getframerate() == RATE
        return normal(np.frombuffer(stream.readframes(stream.getnframes()), "<i2").astype(float))


def blend(*sources):
    n = min(map(len, sources))
    return normal(sum(x[:n] for x in sources))


def even(signal):
    """Keep a rev's texture, taking out the swell that would repeat at each splice."""
    hop = RATE // 20
    levels = np.array([np.std(signal[i:i+hop]) for i in range(0, len(signal), hop)])
    gain = np.clip(np.median(levels) / (levels + .01), .53, 1.82)
    return signal * np.interp(np.arange(len(signal))/hop, np.arange(len(gain))+.5, gain)


def steady(signal, knots, reference, level=True):
    """Follow the measured engine order, preserving the individual firings."""
    ix = np.arange(len(signal))
    phase = np.cumsum(np.interp(ix/RATE, *zip(*knots)) / reference)
    corrected = np.interp(np.arange(phase[-1]), phase, signal)
    return normal(even(corrected)) if level else corrected


def balance(signal):
    """Remove the rising air rush from the truck pull without flattening the firing pulses."""
    hertz = np.fft.rfftfreq(len(signal), 1/RATE)
    spectrum = np.fft.rfft(signal)
    previous = np.zeros_like(hertz)
    result = np.zeros_like(signal)
    for cutoff in [180., 390., 820., 1700., 3400., np.inf]:
        lowpass = 1 / (1 + (hertz / cutoff)**6)
        band = np.fft.irfft(spectrum * (lowpass - previous), n=len(signal))
        result += even(even(band))
        previous = lowpass
    return normal(result)


def attack(name, signal):
    t = np.arange(len(signal)) / RATE
    fade = np.minimum(1, t/.009) * np.minimum(1, (t[-1]-t)/.25)
    save(name + "_attack", signal * fade, .144)


def motor(name, idle, mid, high, pipe):
    for band, signal in zip(("idle", "mid", "high", "pipe"), (idle, mid, high, pipe)):
        save(name + "_" + band, signal, .177)


def render():
    # Four-stroke single. The short opening rev is never in a sustained bank.
    mx = take("mxpipe", .22, 4.8, 46, 5200, .23)
    mx_idle = take("mxidle", .1, 3.91, 52, 5600, .1)
    mx_head = steady(take("thumper", 1.4, 4.62, 85, 7400, .21),
                     [(0, 140), (.67, 145), (1.09, 143), (1.52, 137), (1.92, 126),
                      (2.3, 121), (2.72, 128), (3.2, 131)], 108)
    motor("mx", blend(mx_idle, .29*original("light_idle")),
          blend(take("mxidle", .44, 3.81, speed=1.46), .48*mx),
          blend(mx_head, .27*original("roar")), blend(mx, .81*original("single"), .61*mx_head))
    attack("mx", take("mxsnap", 1.02, 1.62, 80, 6800, .23))

    # Utility quad. Keep the exhaust body, with less high-end rattle under load.
    atv = take("atload", .18, 4.76, 54, 4300, .08)
    motor("atv", blend(take("atidle", .18, 3.87, 49, 3850), .41*original("idle")),
          take("atsnap", 1.45, 3.26, 49, 4800, .16, 1.30),
          blend(take("atload", .76, 4.68, 165, 4800, .27, 1.42), .51*original("clutch")),
          blend(atv, .56*original("quad")))
    attack("atv", take("atsnap", 0, .65, 62, 5300, .07))

    # Air-cooled boxer. Remove the pitch sweep from the throttle take.
    rail = take("rlload", .28, 4.83, 70, 5400, .08)
    knots = [(0, 254), (1.4, 264), (2.25, 283), (2.7, 262), (3.2, 255), (4., 274), (4.5, 269)]
    rail = steady(rail, knots, 270)
    motor("rail", take("rlidle", .15, 3.88, 46, 6100, .14),
          take("rlsnap", .29, 3.32, 58, 6000, .15, 1.3),
          blend(rail, .83*original("flatfour")),
          blend(take("rlpipe", .23, 4.8, 53, 5600, .07), .44*rail, .68*original("flatfour")))
    attack("rail", take("rlload", .06, .67, 50, 5900, .22))

    # Two-stroke. Bring the expansion chamber up only when the engine comes on pipe.
    twin = take("twload", .22, 4.78, 79, 6100, .22)
    ring = take("ring", .71, 4.72, 150, 5100, .07, .74)
    motor("twin", take("twidle", .2, 3.85, 69, 7100, .19, 1.04),
          take("twidle", .28, 3.59, 78, 6800, .27, 1.52),
          blend(ring, .87*original("twin")), blend(twin, .47*original("twin")))
    attack("twin", take("twhard", 2.21, 2.78, 85, 7100, .14))

    # The UTV keeps the variations in level from the selected Deep audition.
    pipe = take("pipe", .34, 1.93, 48, 5200, .03, speed=None)
    idle = take("idle", .18, 4.81, 55, 6500, .26, speed=None)
    save("utv_idle", idle[:len(pipe)] + .52*pipe, .177)
    save("utv_clutch", pipe, .177)
    load = steady(take("loaded", 1.43, 5.91, 56, 6200, .15, speed=None),
                  [(0, 132), (1, 138), (2.25, 143), (3, 148), (4.5, 144)], 135, level=False)
    race = steady(take("race", .64, 5.8, 90, 5800, .04, speed=None),
                  [(0, 281), (.7, 292), (1.3, 295), (2.1, 308), (3.1, 321), (5.2, 319)], 270, level=False)
    save("utv_triple", load, .177)
    save("utv_roar", race, .177)
    onset = take("punch", 1.91, 2.49, 68, 6100, .22, speed=None)
    t = np.arange(len(onset)) / RATE
    save("utv_bark", onset * np.clip(t/.015, 0, 1) * np.clip((t[-1]-t)/.32, 0, 1), .141)
    release = take("relief", 0, .8, 450, 7700, 0., speed=None)
    t = np.arange(len(release)) / RATE
    save("utv_bypass", release * np.exp(-6*t) * np.clip(t/.02, 0, 1)
         * (.76 + .24*np.sin(2*np.pi*(22*t-9*t*t))), .105)

    # Truck. Heavy uneven pulses at idle and a separate open-header layer under load.
    v8 = take("v8pipe", .22, 4.84, 42, 5500, .16, 1.34)
    headers = take("v8hard", .16, 4.5, 61, 5200, .1, 1.21)
    growl = steady(take("big", 1.2, 2.45, 68, 5600, .18),
                   [(0, 119), (.15, 114), (.45, 123), (.68, 125), (.91, 126),
                    (1.05, 138), (1.22, 150)], 120)
    rumble = take("heavy", .15, 4.83, 50, 4400, .2, 1.44)
    motor("truck", blend(take("v8idle", .1, 3.9, 48, 5000, .12), .54*rumble),
          blend(take("v8load", .4, 5.7, 53, 5900, .08, 1.34), .48*v8),
          blend(balance(growl), .65*headers, .63*rumble[:len(growl)]), blend(v8, .4*headers, .64*original("v8"), .96*rumble))


if __name__ == "__main__":
    render()
