#!/usr/bin/env python3
"""Where rain gathers on the rock of the canyons and where it falls over their rims. Reads the
finished survey and writes assets/island/floods.bin. Run it again after every bake, because
tools/check compares the height map it was made from."""
import hashlib, heapq, pathlib, struct
import numpy as np

ISLAND = pathlib.Path(__file__).resolve().parent.parent / 'assets/island'
raw = (ISLAND / 'height.bin').read_bytes()
height = np.frombuffer(raw, '<u2').reshape(4096, 4096).astype(np.float32) / 128 - 64

# The canyon country, on a grid of four metres.
X0, X1, Z0, Z1 = -1100, 1400, 900, 2500
PITCH = 4


def ground(x, z):
    u, v = (np.asarray(x) + 4096) / 2, (np.asarray(z) + 4096) / 2
    i, j = np.floor(u).astype(int), np.floor(v).astype(int)
    f, g = u - i, v - j
    return (height[j, i] * (1 - f) + height[j, i + 1] * f) * (1 - g) + (height[j + 1, i] * (1 - f) + height[j + 1, i + 1] * f) * g


def drain(h):
    """The way of the water out of every cell, over the lowest brim of each hollow, and the square
    metres that drain through the cell. Starts at the sea and the edges and floods inwards."""
    n, m = h.shape
    to, done, order, queue = np.full(n * m, -1), np.zeros(n * m, bool), [], []
    for k in range(n * m):
        r, c = divmod(k, m)
        if h[r, c] <= 0 or r in (0, n - 1) or c in (0, m - 1):
            heapq.heappush(queue, (h[r, c], k))
            done[k] = True
    flat = h.ravel()
    while queue:
        level, k = heapq.heappop(queue)
        order.append(k)
        r, c = divmod(k, m)
        for a in range(max(0, r - 1), min(n, r + 2)):
            for b in range(max(0, c - 1), min(m, c + 2)):
                q = a * m + b
                if not done[q]:
                    done[q], to[q] = True, k
                    heapq.heappush(queue, (max(flat[q], level + 1e-4 * PITCH * np.hypot(a - r, b - c)), q))
    area = np.full(n * m, float(PITCH ** 2))
    for k in reversed(order):
        if to[k] >= 0:
            area[to[k]] += area[k]
    return to, area


def falls(h, to, area, least=560, most=60000, drop=11, apart=45):
    """Rims where the water of a plateau goes down a wall. The edge itself, the way out and the area behind it."""
    n, m = h.shape
    flat, found = h.ravel(), []
    for k in np.argsort(-area):
        if area[k] < least:
            break
        end = k
        for _ in range(4):
            end = to[end] if to[end] >= 0 else end
        if area[k] > most or flat[k] - flat[end] < drop or flat[end] < 1:
            continue
        x, z = X0 + PITCH * (k % m), Z0 + PITCH * (k // m)
        out = np.array([end % m - k % m, end // m - k // m], float)
        out /= np.hypot(*out)
        if any(np.hypot(x - a[0], z - a[2]) < apart for a in found):
            continue
        # The edge is where it first goes down steeper than it goes ahead.
        s = np.arange(-6, 12, .5)
        y = ground(x + out[0] * s, z + out[1] * s)
        steep = np.flatnonzero(y[:-2] - y[2:] > 1.1)
        if not len(steep):
            continue
        lip = s[steep[0]]
        x, z = x + out[0] * lip, z + out[1] * lip
        if ground(x, z) - ground(x + 9 * out[0], z + 9 * out[1]) > .7 * drop:
            found.append((x, float(ground(x, z)), z, *out, area[k]))
    return found


if __name__ == '__main__':
    h = height[(Z0 + 4096) // 2:(Z1 + 4096) // 2:PITCH // 2, (X0 + 4096) // 2:(X1 + 4096) // 2:PITCH // 2].astype(float)
    to, area = drain(h)
    rims = falls(h, to, area)
    out = hashlib.sha256(raw).digest() + struct.pack('<i', len(rims)) + np.array(rims, '<f4').tobytes()
    (ISLAND / 'floods.bin').write_bytes(out)
    print(f'{len(rims)} falls, {len(out) / 1000:.1f} kB')
    for x, y, z, ox, oz, a in rims:
        print(f'  ({x:.0f},{z:.0f}) edge at {y:.1f} m, goes {ox:.2f},{oz:.2f}, {a:.0f} m2')
