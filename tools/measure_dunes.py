"""Estimate dune scale along 120 wind-aligned profiles through erg.bin.

Run python3 tools/measure_dunes.py [paths to individual erg.bin files].
Measures the base height field before the stunt district and live sand.
"""
import argparse
from pathlib import Path

import numpy as np

from terrain import N, OUT, STEP


def measure(path):
    raw = np.memmap(path, dtype="<u2", mode="r", shape=(N, N))
    relief, spacing = [], []
    z = np.arange(-8000, 8000, STEP)
    distance = STEP * np.hypot(1, .35)
    for start in np.linspace(1350, 8000, 120):
        x = np.rint((start - .35 * z) / STEP).astype(int)
        profile = raw[(z // STEP) % N, x % N].astype(float) / 128 - 128
        h = np.convolve(profile, np.ones(3) / 3, mode="valid")
        peaks = np.flatnonzero((h[1:-1] > h[:-2]) & (h[1:-1] >= h[2:])) + 1
        crests = []
        for i in peaks:
            # Reject small ripples. Require a drop on both sides within
            # about 90 m, then measure relief on the higher face.
            if i < 21 or i + 21 >= len(h):
                continue
            left = h[i] - h[i - 21:i].min()
            right = h[i] - h[i + 1:i + 22].min()
            if min(left, right) >= 2.5:
                crests.append(i)
                relief.append(max(left, right))
        spacing.extend(np.diff(crests) * distance)
    print(path)
    for label, data in [("Local relief", relief), ("Crest spacing", spacing)]:
        if not data:
            raise ValueError(f"No measurements for {label} in {path}")
        median = np.median(data)
        print(f"  {label} median over {len(data):,} samples: {median:.1f} m ({median / .3048:.0f} ft)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="*", type=Path, default=[OUT / "erg.bin"])
    for file in parser.parse_args().files:
        measure(file)
