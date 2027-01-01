"""Cut recorded engine pulls into cycles for src/audio/Pull.cs.

Run from the project root with numpy, scipy, soundfile and ffmpeg. Each bank in
assets/audio/<machine>_pull.wav holds a few pulls through the rev range. The two
low bits of a sample mark the cycles: 1 starts one that repeats the last one
cleanly, 2 starts one to leave out, 3 starts a take. The game plays whichever cycles
match the revs, so pitch, texture and beat always belong together. Each part of the
range has one take and its colour is evened out, so the sound climbs without a leap.
"""
import subprocess
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.ndimage import gaussian_filter1d, median_filter
from scipy.signal import butter, sosfiltfilt

SOURCE = Path('build/engines')
BANK = Path('assets/audio')
RATE, SLOW, HOP = 44100, 8000, 160

# Take, start and end in seconds, slowest and fastest beat to look for in hertz.
# Beats is how many of those make a cycle that repeats. Shelf voices the machine:
# decibels below 120 Hz and above 3 kHz, and corner is where its pipe starts to fall
# off. Idle adds its take and where it is steady.
MACHINES = dict(
    mx=dict(beats=1, shelf=(2, -1), idle=('671044', 10, 21), pulls=[
        ('mxlowb-0', 2.3, 5, 34, 80), ('mx_pull-0', .05, 6.2, 60, 190)]),
    atv=dict(beats=1, shelf=(0, -2), corner=150, idle=('379915', 8.9, 12.05), pulls=[
        ('../eleven/takes2/atv_high-1', .7, 2.7, 40, 90)]),
    rail=dict(beats=4, shelf=(4, -3), idle=('675200', 1.5, 9), pulls=[('railc-0', 2.4, 9.8, 55, 190)]),
    twin=dict(beats=2, shelf=(-3, 0), idle=('twinidle-1', .5, 7.5), pulls=[
        ('724077', 1, 3.7, 30, 68), ('twin_pull-0', 1.8, 7, 60, 130)]),
    utv=dict(beats=2, shelf=(-2, 0), idle=('utvidle-1', .5, 7.5), pulls=[('utv_pull-1', .8, 5.2, 40, 215)]),
    truck=dict(beats=4, shelf=(6, -2), idle=('truckidle-1', .5, 7.5), pulls=[('truckd-1', .3, 9.5, 45, 280)]))


def load(name, start, end, rate=RATE):
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', SOURCE / (name + '.mp3'), '-ac', '1', '-ar', str(rate),
                          '-f', 'f32le', '-'], capture_output=True, check=True).stdout
    return np.frombuffer(raw, '<f4').astype(float)[int(start * rate):int(end * rate)]


def band(x, low, high):
    return sosfiltfilt(butter(2, (low, high), fs=RATE, btype='bandpass', output='sos'), x)


def steady(x):
    # A pull gets louder as it climbs. The game sets the level itself.
    power = np.sqrt(gaussian_filter1d(x[::32] ** 2, RATE * .06 / 32))
    power = np.interp(np.arange(len(x)), np.arange(len(power)) * 32, power)
    return x / np.maximum(power, power.max() * .05)


def beat(x, low, high, stiff=60):
    """The strongest line in the spectrum, followed through the take every 20 ms."""
    n, size = 1600, 16384
    frames = np.lib.stride_tricks.sliding_window_view(np.pad(x, n // 2), n)[::HOP] * np.hanning(n)
    power = np.log(abs(np.fft.rfft(frames, size)) + 1e-5)
    freq = np.fft.rfftfreq(size, 1 / SLOW)
    a, b = np.searchsorted(freq, (low, high))
    step = max(1, (b - a) // 260)
    freq, power = freq[a:b:step], power[:, a:b:step]
    jump = stiff * abs(np.log(freq)[:, None] - np.log(freq)[None])
    cost, back = power[0].copy(), []
    for row in power[1:]:
        reach = cost[None] - jump
        back.append(reach.argmax(1))
        cost = row + reach.max(1)
    path = [cost.argmax()]
    for row in back[::-1]:
        path.append(row[path[-1]])
    return freq[path[::-1]]


def cut(x, rate, beats):
    """Marks one cycle apart, each where the sound best repeats, and how well it does."""
    y, times = band(x, 30, 1500), np.arange(len(rate)) * HOP / SLOW
    at, marks, fit = int(.05 * RATE), [], [1]
    while True:
        speed = np.interp(at / RATE, times, rate)
        length = beats * RATE / speed
        size = int(max(length, .022 * RATE))
        slack = max(3, int(.09 * RATE / speed * min(beats, 2)))
        head = at - size // 2
        if head < 0:
            at += int(length)
            continue
        marks.append(at)
        if at + length * 1.12 + size >= len(y):
            return np.array(marks), np.array(fit)
        last = y[head:head + size]
        offsets = np.arange(-slack, slack + 1)
        near = head + int(length)
        views = np.lib.stride_tricks.sliding_window_view(y[near - slack:near + slack + size], size)[:len(offsets)]
        score = views @ last / (np.linalg.norm(views, axis=1) * np.linalg.norm(last) + 1e-9) - .12 * (offsets / slack) ** 2
        fit.append(score.max())
        at += int(length) + offsets[score.argmax()]


CENTRES = np.geomspace(30, 11000, 60)


def colour(x):
    n = 4096
    frames = np.lib.stride_tricks.sliding_window_view(x, n)[::n] * np.hanning(n)
    power, freq = (abs(np.fft.rfft(frames)) ** 2).mean(0), np.fft.rfftfreq(n, 1 / RATE)
    tone = np.array([10 * np.log10(power[(freq > c / 1.3) & (freq < c * 1.3)].mean() + 1e-9) for c in CENTRES])
    return tone - tone[(CENTRES > 80) & (CENTRES < 1500)].mean()


def tint(x, gain):
    freq = np.fft.rfftfreq(len(x), 1 / RATE)
    gain = np.interp(np.log(np.maximum(freq, 20)), np.log(CENTRES), gain)
    return np.fft.irfft(np.fft.rfft(x) * 10 ** (gain / 20), len(x))


def even(x, rate, wanted):
    """Holds one colour from the bottom of a take to its top. Every band is at least as wide
    as the beat, so it holds a harmonic at any revs and none swells as it passes through."""
    n, hop = 4096, 1024
    window = np.hanning(n + 1)[:n]
    frames = np.lib.stride_tricks.sliding_window_view(np.pad(x, n), n)[::hop] * window
    spectrum, freq = np.fft.rfft(frames), np.fft.rfftfreq(n, 1 / RATE)
    speed = np.interp((np.arange(len(frames)) * hop - n / 2) / RATE, np.arange(len(rate)) * HOP / SLOW, rate)[:, None]
    power = np.cumsum(np.pad(abs(spectrum) ** 2, ((0, 0), (1, 0))), 1)
    middle = np.maximum(CENTRES[None], speed)
    edges = [np.minimum(CENTRES / 1.3, middle - speed / 2), np.maximum(CENTRES * 1.3, middle + speed / 2)]
    low, high = (np.array([np.interp(e / freq[1] + .5, np.arange(power.shape[1]), p) for e, p in zip(edge, power)]) for edge in edges)
    tone = 10 * np.log10((high - low) / (edges[1] - edges[0]) + 1e-9)
    tone = gaussian_filter1d(gaussian_filter1d(tone, .18 * RATE / hop, axis=0), 1, axis=1)
    tone -= tone[:, (CENTRES > 80) & (CENTRES < 1500)].mean(1, keepdims=True)
    gain = np.clip(wanted - tone, -14, 14)
    bins = np.log(np.maximum(freq, 20))
    spectrum *= 10 ** (np.array([np.interp(bins, np.log(CENTRES), g) for g in gain]) / 20)
    out, total = np.zeros(len(frames) * hop + n), np.zeros(len(frames) * hop + n)
    for i, frame in enumerate(np.fft.irfft(spectrum, n)):
        out[i * hop:i * hop + n] += frame * window
        total[i * hop:i * hop + n] += window ** 2
    return (out / np.maximum(total, 1e-3))[n:n + len(x)]


def average(x, marks, good):
    """One cycle of the take, whatever its revs."""
    y, phase = band(x, 30, 700), np.linspace(0, 1, 256, endpoint=False)
    cycles = [y[(a + phase * (b - a)).astype(int)] for a, b, ok in zip(marks[:-1], marks[1:], good) if ok]
    return np.mean([c / (c.std() + 1e-9) for c in cycles], 0)


def bake(name, beats, shelf, idle, pulls, corner=400):
    takes = [steady(band(load(p, a, b), 26, 11500)) for p, a, b, *_ in pulls]
    tones = [colour(x) for x in takes]
    # What an open pipe sounds like a few metres away: full up to its corner, then
    # falling. Meet it half way, or a clean take hums on its lowest note.
    voice = .3 * np.mean(tones, 0) + .7 * (8 - 9 * np.log2(1 + (CENTRES / corner) ** 1.3) / 1.3)
    voicing = shelf[0] / (1 + (CENTRES / 120) ** 4) + shelf[1] / (1 + (3000 / CENTRES) ** 4)
    bank, first = [], None
    for x, tone, (take, start, end, low, high) in zip(takes, tones, pulls):
        rate = beat(load(take, start, end, SLOW), low, high)
        marks, fit = cut(x, rate, beats)
        speed = 1 / np.diff(marks)
        good = (fit[1:] > .45) & (abs(speed / median_filter(speed, 9) - 1) < .1)
        # Takes differ in microphone and distance. Bring them to one colour and
        # start their cycles on the same pulse, so the voice can move between them.
        x = steady(even(tint(x, np.clip(voice - tone, -15, 12) + voicing), rate, voice + voicing))
        shape = average(x, marks, good)
        first = shape if first is None else first
        turn = np.fft.irfft(np.fft.rfft(first) * np.conj(np.fft.rfft(shape)), 256).argmax() / 256
        turn = turn - 1 if turn > .5 else turn
        starts = marks[:-1] - (turn * np.diff(marks)).astype(int)
        x = np.round(5570 * np.clip(x, -5.8, 5.8)).astype(int) & ~3
        keep = starts > 0
        starts, good = starts[keep], good[keep]
        x[0] |= 3
        x[starts] |= np.where(good, 1, 2)
        x[min(len(x) - 1, starts[-1] + marks[-1] - marks[-2])] |= 2
        bank.append(x)
        rates = beats * RATE / np.diff(starts)
        print(f'{name:6} {take:12} {len(starts):4} cycles, {np.percentile(rates, 3):4.0f} to {np.percentile(rates, 97):4.0f} Hz, '
              f'{good.mean():4.0%} clean, repeat {np.median(fit):.2f}, turned {turn:+.2f}')
    sf.write(BANK / f'{name}_pull.wav', np.concatenate(bank).astype('<i2'), RATE, subtype='PCM_16')
    x = steady(band(load(*idle), 26, 9000)) if name != 'mx' else band(load(*idle), 26, 9000)
    x = tint(x, np.clip(.7 * (voice - colour(x)), -10, 8) + voicing)
    sf.write(BANK / f'{name}_idle.wav', .91 * np.tanh(x / x.std() * .182), RATE, subtype='PCM_16')


if __name__ == '__main__':
    for machine, recipe in MACHINES.items():
        bake(machine, **recipe)
