"""Render engine banks offline with NumPy. See docs/CREDITS.md for CC0 sources.

Use --fetch to populate the ignored cache from Freesound's HQ previews.
Only the rendered WAVs ship. Nothing downloads or trains in the game.
"""
import argparse
import subprocess

import numpy as np

from sound import RATE, ROOT, save

CACHE = ROOT / "build/recordings"
TAKES = {450020: 612689, 724078: 5796720, 385932: 7097737, 401551: 5820033,
         651534: 2396512, 502690: 10898992, 484764: 9342573}


def fetch():
    CACHE.mkdir(exist_ok=True, parents=True)
    for take, author in TAKES.items():
        url = f"https://cdn.freesound.org/previews/{take//1000}/{take}_{author}-hq.mp3"
        dest = CACHE / f"{take}.dat"
        mp3 = dest.with_suffix(".mp3")
        subprocess.run(["curl", "-fsSL", "--retry", "3", url, "-o", mp3], check=True)
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", mp3, "-t", "30",
                        "-ar", str(RATE), "-ac", "1", "-f", "f32le", dest], check=True)


def take(key, start, end, speed=1., track=None):
    """Read selected, voice-free intervals. Track an exhaust harmonic during pulls."""
    source = np.memmap(CACHE / f"{key}.dat", dtype="<f4", mode="r")
    a, b = round(start * RATE), round(end * RATE)
    if b > len(source):
        raise ValueError(f"{key}: incomplete recording")
    samples = source[a:b].astype(float)
    if track:
        # Follow local changes in shaft speed without forcing all combustion
        # pulses into phase. Each guide point is (seconds, harmonic Hz).
        centers = np.arange(start, end + .016, .016)
        guide = np.interp(centers, *zip(*track))
        harmonics = []
        window = np.hanning(6144)
        for t, expected in zip(centers, guide):
            i = round(t * RATE) - len(window) // 2
            magnitude = abs(np.fft.rfft(source[i:i+len(window)] * window, n=RATE))
            band = round(expected) + np.arange(-8, 9)
            harmonics.append(np.average(band, weights=magnitude[band] ** 3))
        phase = np.cumsum(np.interp(start + np.arange(b-a)/RATE, centers, harmonics)) / speed
    else:
        phase = np.arange(b-a) / speed
    return np.interp(np.arange(int(phase[-1])), phase, samples)


def shape(signal, bass=50., treble=6500., tilt=.18):
    """Control microphone rumble, very narrow resonances and aliasing on pitch-up."""
    hz = np.fft.rfftfreq(len(signal), 1/RATE)
    spec = np.fft.rfft(signal)
    spec *= np.minimum(1., hz/bass)**2 / (1 + (hz/treble)**4)
    spec *= (np.maximum(hz, 70.)/300.)**tilt
    # Reduce strong stationary harmonics without flattening every transient.
    width = max(1, round(22 * len(signal)/RATE))
    energy = np.convolve(abs(spec)**2, np.ones(width), mode="same")
    spec /= (1 + 45 * energy / energy.max())**.24
    y = np.fft.irfft(spec, n=len(signal))
    return y / y.std()


def envelopes(log_power, rng):
    """Train a small echo-state network and sample a new sequence of band levels."""
    mean, scale = log_power.mean(0), log_power.std(0).clip(.08)
    observed = (log_power - mean) / scale
    width = 32
    inputs = rng.normal(0., .22, (width, observed.shape[1]))
    recurrent = rng.normal(0., .7 / np.sqrt(width), (width, width))

    def advance(state, level):
        return np.tanh(recurrent @ state + inputs @ level)

    # The reservoir stays fixed. Fit the output weights to predict the next
    # frame, then resample entire error vectors so the bands move together.
    state = np.zeros(width)
    states = []
    for frame in observed[:-1]:
        state = advance(state, frame)
        states.append(state)
    x = np.array(states)
    readout = np.linalg.solve(x.T @ x + 3 * np.eye(width), x.T @ observed[1:])
    residual = observed[1:] - x @ readout
    level = observed[-1]
    levels = []
    for j in rng.integers(len(x), size=len(observed)):
        state = advance(state, level)
        level = np.clip(state @ readout + residual[j], -2.5, 2.5)
        levels.append(level)
    return np.asarray(levels) * scale + mean


def texture(source, rng):
    """Apply the generated envelopes to real exhaust grains with continuous phase."""
    hop = 960
    frames = np.lib.stride_tricks.sliding_window_view(source, 2*hop)[::hop]
    window = np.sin(np.arange(2*hop) * (np.pi/(2*hop)))
    spectra = np.fft.rfft(frames * window)
    hz = np.fft.rfftfreq(2*hop, 1/RATE)
    bands = np.searchsorted(hz, [0, 65, 115, 170, 230, 320, 450, 650, 950,
                                 1350, 1950, 2900, 4600, 7200])
    power = np.add.reduceat(abs(spectra)**2, bands, axis=1)
    original = .5 * np.log(1e-6 + power)
    delta = np.clip(envelopes(original, rng) - original, -1., 1.)
    # Smooth across frequency to keep the fine harmonics of each take.
    centers = .5 * (hz[bands] + np.r_[hz[bands[1:]], hz[-1]])
    gains = np.array([np.interp(hz, centers, row) for row in delta])
    blocks = np.fft.irfft(spectra * np.exp(.68*gains)) * window
    result = (blocks[:-1, hop:] + blocks[1:, :hop]).ravel()
    return result / result.std()


def render():
    rng = np.random.default_rng(5400)

    def layer(*args, **kwargs):
        return texture(shape(*args, **kwargs), rng)

    def mix(name, *layers):
        size = min(len(signal) for signal in layers)
        save(name, sum(signal[:size] for signal in layers), .177)

    # Intake, piston slap and valve chatter. Leave the onboard recording
    # out of the larger engines' idle. The V8 revs end before any speech.
    mix("idle", layer(take(450020, 7.30, 11.24), 74, 5500, .26))
    mix("light_idle", layer(take(484764, 5., 13., 1.19), 62, 4300, .08))
    mix("heavy_idle", layer(take(502690, 9.25, 16.05), 52, 5300, .18))
    mix("clutch", layer(take(450020, 18.60, 20.59, 160,
                              [(18.6, 168), (20.59, 161)]), 88, 7200, .36))
    high = []
    for guide in [[(22.72, 228), (23., 247), (23.2, 268), (23.45, 272)],
                  [(24.02, 228), (24.52, 251), (25.02, 272)],
                  [(25.67, 236), (26.22, 240), (26.83, 256), (27.04, 260)]]:
        high.append(layer(take(450020, guide[0][0], guide[-1][0], 252, guide), 156, 5700, .30))
    # Crossfade overlapping microphone takes in sample time.
    top = high[0]
    fade = np.linspace(0, 1, 2100)
    for part in high[1:]:
        top[-len(fade):] += fade * (part[:len(fade)] - top[-len(fade):])
        top = np.r_[top, part[len(fade):]]
    mix("roar", top)

    # 45 Hz reference at 5400 RPM. Different transpositions and secondary
    # recordings keep the six timbres distinct at the same engine speed.
    pull = take(724078, .22, 4.32, 135, [(.22, 85), (1.71, 108), (3.2, 130), (4.32, 150)])
    run = take(724078, 7.12, 13.78, 135, [(7.12, 128), (11., 132), (13.78, 130)])
    rally = take(385932, .16, 7.84, .818)
    car = take(401551, .12, 1.92, 1.058)
    rumble = take(502690, 9.55, 15.96, 1.68)
    mix("single", layer(pull, 44, 5300, .16), .32 * layer(rally, 100, 4650, -.07))
    mix("quad", layer(run, 64, 4800, .14), .57 * layer(rally, 78, 3400, -.12))
    mix("flatfour", layer(rally, 92, 5550, -.09), .86 * layer(run, 61, 6500, .23))
    mix("twin", layer(pull, 98, 4250, .25), .39 * layer(car, 76, 3600, -.12))
    mix("triple", .79 * layer(car, 84, 4400, -.16), .65 * layer(rally, 85, 5300, -.05),
        1.15 * layer(run, 79, 4700, .16))
    mix("v8", layer(rumble, 110, 6200, .27), .79 * layer(run, 82, 4800, .13),
        .6 * layer(rally, 83, 4800, -.18))

    # Rev attacks have a strong pitch sweep. Trigger them on a new throttle
    # opening, never loop that sweep during a sustained pull.
    for name, a, b in [("surge_a", 2.32, 3.10), ("surge_b", 3.19, 4.18)]:
        rev = shape(take(651534, a, b, 1.33), 65, 5500, .26)
        t = np.arange(len(rev)) / RATE
        fade = np.clip(t/.015, 0, 1) * np.clip((t[-1] - t)/.28, 0, 1)
        save(name, rev * fade, .168)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fetch", action="store_true", help="Download CC0 recording previews")
    if parser.parse_args().fetch:
        fetch()
    render()
