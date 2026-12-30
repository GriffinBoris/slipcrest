#!/usr/bin/env python3
"""Where the desert holds water: a map for the plants, made from the ground.

tools/runoff.gd samples the heights. Rain fills every hollow and runs downhill
from there. The channels of assets/sand/runoff.bin: the share of that water,
the talus below a cliff, where runoff sinks in, and moving sand that no root can
hold.
"""
import heapq
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
SIDE, STEP = 384, 16.
SEA = -1900


def smooth(a, b, t):
    u = np.clip((t - a) / (b - a), 0, 1)
    return u * u * (3 - 2 * u)


def blur(a, reach):
    """A box filter, three times over."""
    for _ in range(3):
        for axis in (0, 1):
            pad = np.pad(a, [(reach + 1, reach) if n == axis else (0, 0) for n in (0, 1)], "edge")
            total = np.cumsum(pad, axis)
            a = (np.take(total, range(2 * reach + 1, pad.shape[axis]), axis)
                 - np.take(total, range(pad.shape[axis] - 2 * reach - 1), axis)) / (2 * reach + 1)
    return a


def drain(high, rain, soak):
    """Water that passes each cell. A flood from the rim finds the way out of
    each hollow, and every cell on the way keeps a share."""
    side = len(high)
    level, to = high.astype(float).copy(), np.full(side * side, -1)
    seen = np.zeros((side, side), bool)
    seen[0], seen[-1], seen[:, 0], seen[:, -1] = True, True, True, True
    queue = [(level[j, i], j, i) for j, i in np.argwhere(seen)]
    heapq.heapify(queue)
    order = []
    while queue:
        now, j, i = heapq.heappop(queue)
        order.append(j * side + i)
        for dj in (-1, 0, 1):
            for di in (-1, 0, 1):
                b, a = j + dj, i + di
                if 0 <= b < side and 0 <= a < side and not seen[b, a]:
                    seen[b, a] = True
                    level[b, a] = max(level[b, a], now + 1e-4)
                    to[b * side + a] = j * side + i
                    heapq.heappush(queue, (level[b, a], b, a))
    water, soak = rain.ravel().copy(), soak.ravel()
    for n in reversed(order):
        if to[n] >= 0:
            water[to[n]] += water[n] * (1 - soak[n])
    return water.reshape(side, side)


def main():
    high = np.fromfile(ROOT / "build/runoff.f32", "<f4").reshape(SIDE, SIDE)
    z = (np.arange(SIDE)[:, None] - SIDE / 2) * STEP
    gz, gx = np.gradient(high, STEP)
    steep = np.hypot(gx, gz)
    cliff = smooth(.55, 1.1, steep)
    # Rock sheds the rain and sand soaks it up, faster where dunes stand high.
    broad = blur(high, 1)
    rough = blur(np.abs(high - blur(high, 3)), 3)
    rock = np.clip(3 * blur(cliff, 3), 0, 1)
    loose = smooth(1.4, 4, rough) * (1 - rock)
    water = drain(broad, .03 + rock, .012 + .05 * loose)
    stream = blur(smooth(2.5, 4.9, np.log(water)), 1)
    stream = np.clip(2.4 * stream, 0, 1)
    talus = np.clip(4.5 * blur(cliff, 3), 0, 1) * (1 - smooth(.35, .6, steep))
    # Only the lower side of the cliff gets the water, not the deck above it.
    talus *= smooth(-2, 8, blur(high, 4) - high)
    maps = np.dstack([stream * (z > SEA), talus * (z > SEA), loose])
    (ROOT / "assets/sand/runoff.bin").write_bytes(np.round(255 * np.clip(maps, 0, 1)).astype("u1").tobytes())


if __name__ == "__main__":
    main()
