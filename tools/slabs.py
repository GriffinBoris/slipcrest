"""Fine ground for the few places whose rock or paving a wheel has to feel.

A slab is a square of 512 m sampled every quarter of a metre. Four bytes per
sample: the change to the two-metre survey (512ths of a metre, less 64), the
share of bare rock, and the height of loose boulders in 64ths of a metre.
Boulders are drawn as models, so only wheels read that last byte. The change
fades to nothing inside every edge. Match src/simulation/terrain/Slab.cs.
"""
from json import loads
from pathlib import Path
from struct import unpack

import numpy as np

from layout import mix, smooth

SAND = Path(__file__).resolve().parents[1] / "assets/sand"
SIDE, PITCH = 2048, 0.25


def axes(x0, z0):
    step = np.arange(SIDE, dtype="f") * PITCH
    return x0 + step[None, :], z0 + step[:, None]


def survey(x, z):
    """The bed that the two-metre survey gives, before any slab."""
    erg = np.fromfile(SAND / "erg.bin", "<u2").reshape(4096, 4096)
    change = np.fromfile(SAND / "sundial.bin", "<u2").reshape(2048, 2048)
    return bilinear(erg, x / 4, z / 4) / 128 - 128 + bilinear(change, (x + 2048) / 2, (z + 1536) / 2) / 128 - 256


def exposure(x, z):
    light = np.memmap(SAND / "sundial_light.bin", "u1", "r", shape=(2048, 2048, 4))
    return bilinear(np.asarray(light[..., 2]), (x + 2048) / 2, (z + 1536) / 2) / 255


def bilinear(data, u, v):
    u, v = u[0].astype("f8"), v[:, 0].astype("f8")
    i, j = np.floor(u).astype("i"), np.floor(v).astype("i")
    f, g = (u - i).astype("f"), (v - j).astype("f")[:, None]
    n, m = data.shape

    def row(k):
        line = data[k % n].astype("f")
        return mix(line[:, i % m], line[:, (i + 1) % m], f)

    return mix(row(j), row(j + 1), g)


def noise(rng, pitch):
    """Interpolated lattice in metres, from -1 to 1."""
    grid = np.arange(SIDE, dtype="f") * PITCH / pitch
    k = grid.astype("i")
    t = smooth(0, 1, grid - k)
    data = rng.uniform(-1, 1, (k[-1] + 2,) * 2).astype("f")
    row = mix(data[k], data[k + 1], t[:, None])
    return mix(row[:, k], row[:, k + 1], t)


def soften(field, reach):
    """Three box averages, close to a Gaussian of that reach in metres."""
    n = max(1, round(reach / PITCH))
    for axis in (0, 1) * 3:
        wide = np.pad(field, [(n + 1, n) if i == axis else (0, 0) for i in (0, 1)], "edge").astype("f8")
        total = np.moveaxis(np.cumsum(wide, axis), axis, 0)
        field = np.moveaxis((total[2 * n + 1:] - total[:-2 * n - 1]) / (2 * n + 1), 0, axis)
    return field.astype("f")


def lowest(field, reach):
    """Smallest value within a square of that half width in metres."""
    left = round(reach / PITCH)
    while left:
        step = min(left, 8)
        for axis in (0, 1):
            wide = np.pad(field, [(step, step) if i == axis else (0, 0) for i in (0, 1)], "edge")
            out = np.moveaxis(field, axis, 0).copy()
            wide = np.moveaxis(wide, axis, 0)
            for i in range(2 * step + 1):
                np.minimum(out, wide[i:i + len(out)], out=out)
            field = np.moveaxis(out, 0, axis)
        left -= step
    return field


def meshes(file):
    """Points and triangles of every model in a GLB."""
    raw = file.read_bytes()
    size = unpack("<I", raw[12:16])[0]
    scene, blob = loads(raw[20:20 + size]), raw[28 + size:]

    def read(i):
        entry = scene["accessors"][i]
        view = scene["bufferViews"][entry["bufferView"]]
        kind = {5126: "<f4", 5125: "<u4", 5123: "<u2"}[entry["componentType"]]
        wide = {"SCALAR": 1, "VEC3": 3}[entry["type"]]
        return np.frombuffer(blob, kind, entry["count"] * wide, view.get("byteOffset", 0) + entry.get("byteOffset", 0)).reshape(-1, wide)

    parts = {node["name"]: scene["meshes"][node["mesh"]]["primitives"][0] for node in scene["nodes"] if "mesh" in node}
    return {name: (read(part["attributes"]["POSITION"]), read(part["indices"]).reshape(-1, 3)) for name, part in parts.items()}


class Boulder:
    """The top of a rock seen from above, every hundredth of its own size."""
    HALF, STEP = 1.4, 0.01

    def __init__(self, points, faces):
        n = round(2 * self.HALF / self.STEP) + 1
        self.top = np.full((n, n), -9, "f")
        for a, b, c in points[faces]:
            det = (b[0] - a[0]) * (c[2] - a[2]) - (c[0] - a[0]) * (b[2] - a[2])
            if abs(det) < 1e-9:
                continue
            low = np.floor((np.minimum(np.minimum(a, b), c)[[0, 2]] + self.HALF) / self.STEP).astype("i")
            high = np.ceil((np.maximum(np.maximum(a, b), c)[[0, 2]] + self.HALF) / self.STEP).astype("i") + 1
            part = slice(low[1], high[1]), slice(low[0], high[0])
            u = np.arange(low[0], high[0]) * self.STEP - self.HALF - a[0]
            v = np.arange(low[1], high[1])[:, None] * self.STEP - self.HALF - a[2]
            s = (u * (c[2] - a[2]) - v * (c[0] - a[0])) / det
            t = (v * (b[0] - a[0]) - u * (b[2] - a[2])) / det
            level = np.where((s >= -1e-4) & (t >= -1e-4) & (s + t <= 1.0001), a[1] + s * (b[1] - a[1]) + t * (c[1] - a[1]), -9)
            self.top[part] = np.maximum(self.top[part], level)

    def raise_on(self, stones, height, x0, z0, x, y, z, yaw, size):
        """Set this rock on the ground at a turn about +Y."""
        i, j, n = round((x - x0) / PITCH), round((z - z0) / PITCH), int(self.HALF * size / PITCH) + 1
        part = slice(j - n, j + n + 1), slice(i - n, i + n + 1)
        dx = x0 + np.arange(i - n, i + n + 1) * PITCH - x
        dz = z0 + np.arange(j - n, j + n + 1)[:, None] * PITCH - z
        c, s = np.cos(yaw), np.sin(yaw)
        u = np.rint(((c * dx - s * dz) / size + self.HALF) / self.STEP).astype("i")
        v = np.rint(((s * dx + c * dz) / size + self.HALF) / self.STEP).astype("i")
        inside = (u >= 0) & (v >= 0) & (u < len(self.top)) & (v < len(self.top))
        top = np.where(inside, self.top[np.clip(v, 0, len(self.top) - 1), np.clip(u, 0, len(self.top) - 1)], -9)
        stones[part] = np.maximum(stones[part], y + top * size - height[part])


def write(name, bed, height, rock, stones):
    inner = np.minimum.reduce([np.arange(SIDE), np.arange(SIDE)[::-1]]) * PITCH
    fade = smooth(1, 9, np.minimum(inner[None, :], inner[:, None]))
    change = np.rint(((height - bed) * fade + 64) * 512)
    assert change.min() > 0 and change.max() < 65535 and stones.max() < 3.98
    out = np.empty((SIDE, SIDE, 4), "u1")
    out[..., :2] = change.astype("<u2")[..., None].view("u1")
    out[..., 2] = np.rint(np.clip(rock, 0, 1) * 255)
    out[..., 3] = np.ceil(np.maximum(0, stones) * 64)
    out.tofile(SAND / f"{name}.bin")
    return bed + change / 512 - 64


def relight(x0, z0, height):
    """Ridge shadows of a slab in the two-metre light map."""
    from sundial import PITCH as STEP, X, Z, horizon

    h = survey(X, Z)
    i, j = (x0 + 2048) // STEP, (z0 + 1536) // STEP
    part = slice(j, j + SIDE // 8), slice(i, i + SIDE // 8)
    h[part] = height.reshape(SIDE // 8, 8, SIDE // 8, 8).mean((1, 3))
    light = np.memmap(SAND / "sundial_light.bin", "u1", "r+", shape=(2048, 2048, 4))
    for channel, slope in enumerate((0.608, 0.162)):
        light[part[0], part[1], channel] = np.clip(np.rint(horizon(h, slope)[part]), 0, 255)
    light.flush()
