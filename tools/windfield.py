"""Generate periodic flow, deposition and scour controls for the desert.

The four independent spectral noise fields contain no lighting or ground
elevation. Two rotated scales are combined at runtime in world coordinates.
"""
from pathlib import Path
import numpy as np

N = 256
DEST = Path(__file__).resolve().parents[1] / "assets/sand/windfield.bin"


def controls():
    rng = np.random.default_rng(230887)
    x = np.fft.rfftfreq(N)[None, :]
    y = np.fft.fftfreq(N)[:, None]
    channels = []
    for i, length in enumerate([9., 10., 6., 4.5]):
        # Elongate the deposition field along the prevailing wind. Short
        # gusts break the continuity of the longer banks and blowouts.
        envelope = np.zeros_like(x + y)
        for scale, gain in [(1., 1.), (.48, .31), (.22, .094)]:
            r2 = (x * (1.55 if i == 2 else 1.))**2 + y**2
            envelope += gain * np.exp(-.5 * r2 * (length * scale * np.pi)**2)
        f = np.fft.rfft2(rng.standard_normal((N, N))) * envelope
        f[0, 0] = 0.
        field = np.fft.irfft2(f)
        channels.append(np.tanh(.48 * field / field.std()))
    return np.rint(127.5 + 127.5 * np.stack(channels, axis=-1)).astype("u1")


if __name__ == "__main__":
    DEST.write_bytes(controls().tobytes())
