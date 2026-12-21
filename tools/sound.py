"""Prepare mono, cycle-aligned source material for the real-time vehicle mixer."""
from pathlib import Path
import wave

import numpy as np

RATE = 44100
ROOT = Path(__file__).resolve().parents[1]
AUDIO = ROOT / "assets/audio"
recording = np.fromfile(ROOT / 'build/onboard.dat', '<f4')
rng = np.random.default_rng(211)


def save(name, signal, level=.16):
    signal = signal - np.mean(signal)
    signal = np.tanh(signal * level / np.std(signal))
    with wave.open(str(AUDIO / (name + ".wav")), "wb") as out:
        out.setparams((1, 2, RATE, 0, "NONE", "NONE"))
        out.writeframes((signal * 32000).astype("<i2").tobytes())


def steady(start, stop, period, harmonic, estimates, cutoff):
    """Remove recorded changes in shaft speed while preserving the engine's sound."""
    # Follow the strongest exhaust harmonic on short overlapping frames.
    # Restrict each peak search to the approximate firing rate of this take.
    centers = np.arange(start, stop + .015, .015)
    expected = np.interp(centers, *zip(*estimates)) * harmonic
    window = np.hanning(6144)
    frequency = []
    for t, target in zip(centers, expected):
        i = round(t * RATE) - len(window) // 2
        power = np.abs(np.fft.rfft(recording[i:i + len(window)] * window, n=RATE))
        band = round(target) + np.arange(-7, 8)
        frequency.append(np.average(band, weights=power[band] ** 4))
    # Sample at equal increments of crank angle. Period in samples is shared
    # with the playback code, which can now splice at whole firing cycles.
    take = recording[round(start * RATE):round(stop * RATE)]
    hz = np.fft.rfftfreq(len(take), 1 / RATE)
    eq = np.minimum(hz / cutoff, 1) ** 2 / (1 + (hz / 7800) ** 3)
    take = np.fft.irfft(np.fft.rfft(take) * eq, n=len(take))
    ix = np.arange(len(take))
    phase = np.cumsum(np.interp(start + ix / RATE, centers, frequency)) / (RATE * harmonic)
    frames = int(phase[-1]) * period
    out = np.interp(np.arange(frames) / period, phase, take)
    return out / np.std(out)


def join(a, b, period):
    # Find the best waveform alignment over two cycles before blending takes.
    overlap = 2 * period
    shift = np.correlate(b[:overlap + period], a[-overlap:], "valid").argmax()
    fade = np.linspace(0, 1, overlap)
    a[-overlap:] = a[-overlap:] * (1 - fade) + b[shift:shift + overlap] * fade
    return np.r_[a, b[shift + overlap:]]


# Omit the voices near the start, the gear changes and the wind buffeting
# over the microphone further down the road.
idle = steady(7.30, 11.24, 2304, 8, [(6.7, 19), (12.05, 19)], 75)
mid = steady(18.60, 20.59, 1378, 5, [(18.60, 33.6), (20., 32.6), (21.16, 31.6)], 82)
top = steady(22.72, 23.45, 700, 4, [
    (22.72, 57), (23., 61.8), (23.2, 67), (23.45, 68)], 124)
for times, track in [
    ((24.02, 25.02), [(24., 57), (24.52, 62.7), (25., 68)]),
    ((25.67, 27.04), [(25.67, 58.9), (26.22, 60.), (26.83, 64.1), (27.04, 65.)]),
]:
    top = join(top, steady(*times, 700, 4, track, 150), 700)

# The microphone picks up road and wind noise along with the exhaust.
# Average neighbouring cycles to find the repeating pressure waveform.
# Keep its phase continuous across splice points, then mix back the
# non-periodic part at a controlled level.
def clean_take(signal, period, dominant, mix):
    rows = signal[:len(signal) // period * period].reshape(-1, period)
    orders = np.fft.rfft(rows)
    average = np.apply_along_axis(
        lambda col: np.convolve(np.pad(col, (2, 2), mode="edge"),
                                [.09, .23, .36, .23, .09], mode="valid"),
        0, orders[:, :18])
    noise = rows - np.fft.irfft(average, n=period)
    phase = np.unwrap(np.angle(average[:, dominant])) / dominant
    average *= np.exp(-1j * phase[:, None] * np.arange(18))
    average[:, dominant] = .56 * np.mean(abs(average[:, dominant])) + .44 * average[:, dominant]
    # Keep the phase of the lower orders near one clean combustion event.
    # The changing overtones and the residual carry the uneven firing sound.
    anchor = average[len(average) // 7]
    stable = np.exp(1j * np.angle(anchor)) * np.mean(abs(average), axis=0)
    weight = .66 if dominant == 4 else .47
    average = weight * stable + (1 - weight) * average
    avg = np.fft.irfft(average, n=period)
    # Crossfade the pressure waveform across each firing interval.
    blend = .5 - .5 * np.cos(np.arange(period) * np.pi / period)
    tone = avg * (1 - blend) + np.roll(avg, -1, axis=0) * blend
    residual = noise.ravel()
    noise_hz = np.fft.rfftfreq(len(residual), 1 / RATE)
    residual = np.fft.irfft(np.fft.rfft(residual) / (1 + (noise_hz / 2300) ** 2))
    # Suppress microphone bumps without making the engine pump with them.
    power = np.std(residual.reshape(-1, period), axis=1)
    limit = np.minimum(1., 1.08 * np.median(power) / power)
    gain = np.interp(np.arange(len(residual)) / period, np.arange(len(power)) + .5, limit)
    return tone.ravel() + mix * residual * gain


top = clean_take(top, 700, 4, .42)
mid = clean_take(mid, 1378, 5, .73)
save("idle", idle, .182)
save("clutch", mid, .181)
save("roar", top, .182)


def band(t, mid, width):
    source = rng.normal(0, 1, len(t))
    hz = np.fft.rfftfreq(len(t), 1 / RATE)
    signal = np.fft.irfft(np.fft.rfft(source) * np.exp(-((hz - mid) / width) ** 2), n=len(t))
    return signal / np.std(signal)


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

# Exhaust events at a reference 5,400 rpm. Keep fractional firing times and
# the reflection in each cylinder group. Select new groups while running.
for name, fires, center, decay, pattern in [
    ("single", 45, 155, 435, [1, .96]),
    ("flatfour", 180, 122, 295, [1, .55, .83, .53]),
    ("twin", 180, 427, 705, [1, .66])
]:
    t = np.arange(2 * RATE) / RATE
    pulse = np.zeros(len(t))
    for i in range(fires * 2):
        at = int((i + rng.uniform(.08, .129)) * RATE / fires)
        pulse[at] = rng.uniform(.8, 1.18) * pattern[i % len(pattern)]
    k = np.arange(int(.095 * RATE)) / RATE
    shape = np.exp(-k * decay * .145) * np.sin(2 * np.pi * center * k)
    shape += .25 * np.exp(-k * decay * .30) * np.sin(2 * np.pi * center * 3.29 * k)
    tone = np.fft.irfft(np.fft.rfft(pulse) * np.fft.rfft(shape, n=len(pulse)), n=len(pulse))
    tone -= np.roll(tone, int(.0028 * RATE)) * .31
    tone += band(t, center, center * .8) * np.std(tone) * .22
    save(name, tone, .156)
