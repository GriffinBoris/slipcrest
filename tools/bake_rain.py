"""Cut the loops of rain and of a river in flood from CC0 recordings.

Run from the project root like bake_wood.py. The recordings are listed in docs/CREDITS.md
and stay on the editing machine, unpacked below build/rainsound. The mixer fades the ends
into each other, so a loop needs no seam of its own.
"""
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import resample_poly

from bake_wood import BANK, RATE, band, read

PACKS = Path('build/rainsound')
RIVER = PACKS / 'a/AustralWaves_CC0_Ambience_Pack/02_River_High_Flow.mp3'
LASTS = 14


def calm(x):
    """The stretch of a recording that changes least in level."""
    blocks = np.log(x[:len(x) // 4410 * 4410].reshape(-1, 4410).std(1) + 1e-6)
    n = LASTS * 10
    at = min(range(0, len(blocks) - n + 1, 5), key=lambda i: np.ptp(blocks[i:i + n]))
    return x[at * 4410:][:LASTS * RATE]


def save(name, x):
    sf.write(BANK / f'{name}.ogg', .91 * np.tanh(x / x.std() * .182), RATE, subtype='VORBIS')


if __name__ == '__main__':
    # Nothing above this, or rain on for minutes hisses.
    save('rain', band(calm(read(PACKS / 'b/3.ogg')), 120, 5200))
    save('downpour', band(calm(read(PACKS / 'b/2.ogg')), 60, 4200))
    # Three quarters as fast a river is a bigger one, and half as fast it is what one feels of it.
    river = read(RIVER)
    near, deep = calm(resample_poly(river, 4, 3)), calm(resample_poly(river[60 * RATE:180 * RATE], 2, 1))
    near, deep = band(near, 70, 2600), band(deep, 35, 260)
    save('flood', near / near.std() + .8 * deep / deep.std())
