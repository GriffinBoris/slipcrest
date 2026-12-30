"""Record where the sea cliffs meet the ground. See docs/ENGINE.md.

The ground shader banks sand and broken stone against this line. Each of the two
384 x 512 m sheets has a texel per metre with the distance to the nearest foot,
from 255 on the line to 0 at five metres.
"""

import json
import struct
from pathlib import Path

import numpy as np
from fit_bluffs import survey

ROOT = Path(__file__).resolve().parents[1]
REACH = 5.0
WIDE, DEEP = 384, 512
SHEETS, NORTH = (-768, 500), -2780


def meshes(path):
    data = path.read_bytes()
    size = struct.unpack_from("<I", data, 12)[0]
    scene, blob = json.loads(data[20 : 20 + size]), data[28 + size :]

    def read(index):
        a = scene["accessors"][index]
        view = scene["bufferViews"][a["bufferView"]]
        kind = {5126: "<f4", 5125: "<u4", 5123: "<u2"}[a["componentType"]]
        width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
        start = view.get("byteOffset", 0) + a.get("byteOffset", 0)
        return np.frombuffer(blob, kind, a["count"] * width, start).reshape(-1, width)

    for node in scene["nodes"]:
        part = scene["meshes"][node["mesh"]]["primitives"][0]
        points = read(part["attributes"]["POSITION"]) + np.array(node["translation"])
        yield points, read(part["indices"]).reshape(-1, 3).astype("i4")


def along(a, b, spacing=0.35):
    """Points at an even spacing on every segment from a to b."""
    count = np.maximum(1, np.ceil(np.linalg.norm(b - a, axis=1) / spacing).astype("i"))
    index = np.repeat(np.arange(len(a)), count)
    f = (np.arange(len(index)) - np.repeat(np.cumsum(count) - count, count)) / count[index]
    return a[index] + (b - a)[index] * f[:, None]


def feet():
    height = survey()
    for points, faces in meshes(ROOT / "assets/ground/bluffs/breakers.glb"):
        over = points[:, 1] - height(points[:, 0], points[:, 2])
        edge = np.sort(np.vstack([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1)
        edge, used = np.unique(edge, axis=0, return_counts=True)
        # Each edge that passes through the ground marks one point of the line.
        a, b = edge.T
        cross = over[a] * over[b] < 0
        t = (over[a] / (over[a] - over[b] + 1e-9))[cross, None]
        yield points[a[cross]] * (1 - t) + points[b[cross]] * t
        # A hem that stops short of the ground needs a bank under it as well.
        hem = (used == 1) & (np.abs(over[a]) < 2.2) & (np.abs(over[b]) < 2.2)
        yield along(points[a[hem]], points[b[hem]])


def main():
    line = np.vstack(list(feet()))
    result = np.full((DEEP, 2 * WIDE), REACH, "f4")
    for page, west in enumerate(SHEETS):
        x, z = line[:, 0] - west - 0.5, line[:, 2] - NORTH - 0.5
        inside = (x > -REACH) & (x < WIDE + REACH) & (z > -REACH) & (z < DEEP + REACH)
        x, z = x[inside], z[inside]
        for dz in range(-5, 7):
            for dx in range(-5, 7):
                i, j = np.floor(x).astype("i") + dx, np.floor(z).astype("i") + dz
                keep = (i >= 0) & (i < WIDE) & (j >= 0) & (j < DEEP)
                d = np.hypot(i - x, j - z)[keep]
                np.minimum.at(result, (j[keep], i[keep] + page * WIDE), d)
    image = np.rint(255 * (1 - np.clip(result / REACH, 0, 1))).astype("u1")
    (ROOT / "assets/sand/cliff_foot.bin").write_bytes(image.tobytes())
    print(f"{len(line)} points, {np.count_nonzero(image)} m2 within {REACH:.0f} m of a cliff")


if __name__ == "__main__":
    main()
