"""Detect repeated recorded passages, dropouts and clipping in tests/listen.gd."""
import sys
import wave

import numpy as np


def peak_match(samples, rate):
    # Emphasize fine detail. Adjacent combustion pulses naturally resemble
    # each other. A repeating recording also repeats its broadband noise.
    delta = np.diff(samples)
    n = len(delta)
    size = 1 << (2 * n - 1).bit_length()
    corr = np.fft.irfft(abs(np.fft.rfft(delta, size)) ** 2)
    energy = np.r_[0., np.cumsum(delta ** 2)]
    lags = np.arange(round(rate * .65), min(round(4 * rate), int(.72 * n)))
    norm = np.sqrt(energy[n - lags] * (energy[n] - energy[lags]))
    return np.max(corr[lags] / np.maximum(norm, 1e-10))


def strongest_tone(samples, rate):
    """Median energy in the loudest 15 Hz band, in overlapping 200 ms frames."""
    n = rate // 5
    frames = np.lib.stride_tricks.sliding_window_view(samples, n)[::n // 4]
    power = abs(np.fft.rfft(frames * np.hanning(n))) ** 2
    bands = power[:, :-2] + power[:, 1:-1] + power[:, 2:]
    return np.median(bands.max(1) / np.maximum(power.sum(1), 1e-10))


def check(path):
    with wave.open(path) as audio:
        assert audio.getnchannels() == 2 and audio.getsampwidth() == 2
        rate = audio.getframerate()
        data = np.frombuffer(audio.readframes(audio.getnframes()), "<i2")
        stereo = data.astype(float).reshape(-1, 2) / 32768.
    assert len(stereo) >= 41.9 * rate
    assert np.max(abs(stereo)) < 1., "clipping"
    assert np.max(abs(stereo[int(41*rate):])) < .001, "mute"
    for name, start, end in [
        ("idle", .5, 5.95), ("mid", 6.6, 11.95), ("high", 12.6, 21.95),
        ("dig", 22.6, 30.95), ("pair", 31.6, 39.95),
    ]:
        segment = stereo[round(start * rate):round(end * rate)]
        if name == "pair":
            assert np.std(segment[:, 0] - segment[:, 1]) > .01, "identical riders"
        score = max(peak_match(channel, rate) for channel in segment.T)
        print(f"{name:>5}   peak waveform match {score:.3f}")
        assert score < .70, f"{name} repeats a recorded passage"
        if name == "high":
            share = strongest_tone(segment.mean(axis=1), rate)
            print(f"        strongest tone {share:.1%} of power")
            assert share < .40, "a single whistle dominates the sustained engine"
        frames = rate // 50
        blocks = segment[:len(segment) // frames * frames].reshape(-1, frames, 2)
        assert np.std(blocks, axis=1).min() > .004, f"{name} dropout"


if __name__ == "__main__":
    check(sys.argv[1])
