"""Fit scanned basalt ledges to the current survey. See docs/TESTING.md."""

import json
import struct
from pathlib import Path
from shutil import copyfile

import numpy as np
from coast import beach_line, smooth

ROOT = Path(__file__).resolve().parents[1]
ORIGINALS = ROOT / "build/coast/basalt"
RESULT = ROOT / "assets/ground/bluffs"
# Name, source, shore sign (+ inland), left/right extent, reference
# height, vertical scale, toe shift and the amount of forward relief.
PATCHES = [
    ("NorthWall", 1, 1, -684, -518, 13, 3.11, 3.0, 1.37),
    ("Notch", 4, 1, -549, -437, 9, 1.36, 1.6, 0.52),
    ("Petrel", 4, -1, -642, -536, 12, 4.22, -0.68, 0.94),
    ("Tooth", 1, -1, -529, -471, 10, 2.41, -0.64, 1.04),
    ("EastWall", 4, 1, 640, 805, 11, 2.78, 3.2, 0.97),
    ("EastShelves", 1, 1, 510, 607, 10, 1.51, 1.5, 0.81),
    ("Fang", 1, -1, 702, 810, 11, 3.37, -0.66, 1.12),
    ("Spur", 4, -1, 770, 862, 9, 1.37, -0.43, 0.78),
]


def survey():
    data = np.fromfile(ROOT / "assets/sand/coast.bin", "<u2").reshape(4, 768, 2048)
    field = np.hstack([a[:, 1:-1] for a in data]).astype("f") / 256 - 96

    def height(x, z):
        col, row = x * 0.5 + 4092, (z + 3072) * 0.5
        i, j = col.astype("i"), row.astype("i")
        u, v = col - i, row - j
        a = field[j, i] * (1 - u) + field[j, i + 1] * u
        b = field[j + 1, i] * (1 - u) + field[j + 1, i + 1] * u
        return a * (1 - v) + b * v

    return height


def fit(height, name, source, sign, low, high, level, scale, toe, relief):
    scan = np.load(ORIGINALS / f"coastal_cliff_{source:02d}.npz")
    (u, y, w), uv, index = scan["xyz"].T, scan["uv"], scan["index"]
    f = (u - u.min()) / np.ptp(u)
    x = low + (high - low) * (1 - f if sign > 0 else f)
    # Track the exposed front of the headland along a fixed contour.
    # Filter narrow cracks only in this contour, preserving the folds
    # and overhangs of the scan in all three dimensions.
    line = np.arange(low - 15, high + 16, 0.5)
    d = np.arange(0, 160, 0.5)[:, None]
    h = height(line, beach_line(line) + sign * d)
    front = np.argmax(h > level, axis=0).astype("f") * 0.5
    if np.any(front == 0):
        use = front > 0
        front = np.interp(line, line[use], front[use])
    kernel = np.exp(-((np.arange(-19, 20) / 9) ** 2))
    center = np.interp(x, line, np.convolve(front, kernel / kernel.sum(), "same"))
    # Both cliff fronts look out into the bay. Sink the ends and the
    # back of the cap inside the survey so both banks stay continuous.
    end = 1 - smooth(0.0, 0.119, np.minimum(f, 1 - f))
    cap = smooth(6.7, 9.2, y)
    warp = 0.13 * np.sin(u * 0.23 + 0.43 * source) + 0.08 * np.sin(u * 0.48 + 3) - 0.06 * np.sin(u * 0.066)
    altitude = y * scale * (1 + warp) + toe
    depth = center + (altitude - level) * 0.32 - relief * (w + 1.0) + 9 * cap + 7.1 * end
    z = beach_line(x) + sign * depth
    bed = height(x, z)
    altitude = np.minimum(altitude, bed + 21.0)
    altitude = np.minimum(altitude, bed - 0.37 + (1 - end) * 31)
    altitude = np.minimum(altitude, bed - 0.37 + (1 - cap) * 22)
    position = np.column_stack((x, altitude, z)).astype("f")
    # Join only actual open edges to the bed, not the UV islands.
    _, unique = np.unique(scan["xyz"], axis=0, return_inverse=True)
    unique = unique.reshape(-1)
    edges = index[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)
    _, first, count = np.unique(np.sort(unique[edges], axis=1), axis=0, return_index=True, return_counts=True)
    rim = edges[first[count == 1]]
    rim = rim[np.any(altitude[rim] > bed[rim], axis=1)]
    # Form a short, sloping return at holes and ends so no sheet is open
    # when viewed from below. Both faces share the collision mesh.
    if len(rim):
        top = rim.reshape(-1)
        under = position[top].copy()
        under[:, 2] += sign * np.maximum(0.25, 0.39 * (altitude[top] - bed[top]))
        under[:, 1] = np.minimum(altitude[top] - 0.57, height(under[:, 0], under[:, 2]) - 0.43)
        a, b = rim.T
        c, e = np.arange(len(top)).reshape(-1, 2).T + len(position)
        skirt = np.vstack((np.stack((b, a, c), axis=1), np.stack((c, e, b), axis=1)))
        position = np.vstack((position, under))
        uv = np.vstack((uv, uv[top] + np.array([0.0, 0.0038], dtype="f")))
        index = np.vstack((index, skirt))
    # Eliminate buried triangles while preserving space for the looser
    # sand above the first exposed ledge.
    delta = position[:, 1] - height(position[:, 0], position[:, 2])
    index = index[np.max(delta[index], axis=1) > -1.45]
    compact, index = np.unique(index.ravel(), return_inverse=True)
    index = index.reshape(-1, 3)[:, ::-1]
    position, uv = position[compact], uv[compact]
    normal = np.zeros_like(position)
    a, b, c = position[index].transpose(1, 0, 2)
    raw = np.cross(b - a, c - a)
    raw /= np.maximum(0.001, np.linalg.norm(raw, axis=1, keepdims=True))
    for i in range(3):
        np.add.at(normal, index[:, i], raw)
    norm = np.linalg.norm(normal, axis=1, keepdims=True)
    normal = np.where(norm > 0.0001, normal / np.maximum(norm, 0.0001), np.array([[0, 1, 0]], "f"))
    print(
        name,
        len(index),
        "faces,",
        round(np.mean(delta > 0) * 100),
        "% exposed, height",
        round(float(altitude.max()), 1),
    )
    return name, source, position, uv, normal, index


def crest_meshes():
    # Preserve the fixed two-metre silhouette of the narrow ribs inside
    # the camera-following clipmap. The live surface crosses above this
    # shell at close range. Hidden border triangles seal the intersection.
    h = np.fromfile(ROOT / "assets/sand/coast.bin", "<u2").reshape(4, 768, 2048)
    h = np.hstack([a[:, 1:-1] for a in h]).astype("f") / 256 - 96
    t = np.fromfile(ROOT / "assets/sand/coast_light.bin", "u1").reshape(4, 768, 2048, 4)
    rock = np.clip((128.0 - np.hstack([a[:, 1:-1, 2] for a in t]).astype("f")) / 127.0, 0.0, 1.0)
    x = np.arange(h.shape[1])[None, :] * 2 - 8184
    z = np.arange(h.shape[0])[:, None] * 2 - 3072
    for name, start, end in [("Petrel", -919, -363), ("Fang", 401, 929)]:
        for section in range(2):
            mid = (start + end) // 4 * 2
            a, b = (start, mid) if section == 0 else (mid, end)
            # Dilation over the original field keeps seam elevations identical.
            exposed = (rock > 0.012) & (h > -0.87)
            rows, cols = np.nonzero(exposed & (x > start - 10) & (x < end + 10))
            keep = np.zeros_like(exposed)
            for i in range(-2, 3):
                for j in range(-2, 3):
                    keep[rows + i, cols + j] = True
            j, i = np.nonzero(keep & (x >= a) & (x < b))
            address = j * h.shape[1] + i
            corners = np.stack([address, address + 1, address + h.shape[1], address + h.shape[1] + 1], axis=1)
            # Choose the saddle diagonal with less vertical separation.
            heights = h.ravel()[corners]
            other = abs(heights[:, 0] - heights[:, 3]) < abs(heights[:, 1] - heights[:, 2])
            triangles = corners[:, [0, 2, 1, 1, 2, 3]]
            triangles[other] = corners[other][:, [0, 2, 3, 0, 3, 1]]
            keys, indices = np.unique(triangles.ravel(), return_inverse=True)
            v, u = np.unravel_index(keys, h.shape)
            level = h[v, u]
            p = np.stack((x[0, u], level, z[v, 0]), axis=1).astype("f")
            normal = np.stack(
                (h[v, u - 1] - h[v, u + 1], np.full_like(level, 4), h[v - 1, u] - h[v + 1, u]), axis=1
            )
            normal /= np.linalg.norm(normal, axis=1, keepdims=True)
            sky = np.zeros_like(level)
            for dx, dz in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)):
                slope = np.maximum.reduce([(h[v + r * dz, u + r * dx] - level) / (2 * r) for r in (1, 3, 8, 17)])
                slope = np.maximum(0, slope) / np.hypot(dx, dz)
                sky += (slope / np.sqrt(1 + slope * slope)) * 0.125
            uv = np.column_stack((rock[v, u], 1 - sky)).astype("f")
            print(name, section, len(indices) // 3, "survey faces", len(p), "vertices")
            yield f"{name}_{section}", 0, p, uv, normal, indices.reshape(-1, 3)


def write(shapes, file):
    # One local origin per shelf, letting the engine generate unrelated
    # levels of detail and cull each shelf independently.
    payload = bytearray()
    doc = dict(
        asset={"version": "2.0", "generator": "Slipcrest bluff fit"},
        scene=0,
        scenes=[{"nodes": []}],
        nodes=[],
        meshes=[],
        accessors=[],
        bufferViews=[],
    )

    def stream(data, kind):
        data = np.ascontiguousarray(data)
        payload.extend(b"\0" * (-len(payload) % 4))
        view = len(doc["bufferViews"])
        doc["bufferViews"].append(
            dict(
                buffer=0,
                byteOffset=len(payload),
                byteLength=data.nbytes,
                target=34963 if kind == "SCALAR" else 34962,
            )
        )
        payload.extend(data.tobytes())
        item = dict(bufferView=view, componentType=5123 if kind == "SCALAR" else 5126, count=len(data), type=kind)
        if kind == "VEC3":
            item.update(min=data.min(0).tolist(), max=data.max(0).tolist())
        doc["accessors"].append(item)
        return view

    for label, source, xyz, uv, normal, index in shapes:
        assert len(xyz) < 65536 and np.isfinite(xyz).all()
        center = np.round(xyz.mean(0))
        streams = dict(
            POSITION=stream(xyz - center, "VEC3"), NORMAL=stream(normal, "VEC3"), TEXCOORD_0=stream(uv, "VEC2")
        )
        primitive = dict(attributes=streams, indices=stream(index.ravel().astype("<u2"), "SCALAR"))
        doc["scenes"][0]["nodes"].append(len(doc["nodes"]))
        doc["nodes"].append(
            dict(mesh=len(doc["meshes"]), name=f"Cliff{source}_{label}", translation=center.tolist())
        )
        doc["meshes"].append(dict(primitives=[primitive], name=label))
    payload.extend(b"\0" * (-len(payload) % 4))
    doc["buffers"] = [dict(byteLength=len(payload))]
    blob = json.dumps(doc, separators=(",", ":")).encode("utf8")
    blob += b" " * (-len(blob) % 4)
    with (RESULT / file).open("wb") as out:
        out.write(struct.pack("<4sIII4s", b"glTF", 2, len(blob) + len(payload) + 28, len(blob), b"JSON"))
        out.write(blob)
        out.write(struct.pack("<I4s", len(payload), b"BIN\0"))
        out.write(payload)


if __name__ == "__main__":
    RESULT.mkdir(exist_ok=True)
    for i in [1, 4]:
        key = f"coastal_cliff_{i:02d}"
        for layer in ("diff", "arm", "nor_gl"):
            copyfile(ORIGINALS / key / "textures" / f"{key}_{layer}_2k.jpg", RESULT / f"rock{i}_{layer}.jpg")
    height = survey()
    write([fit(height, *patch) for patch in PATCHES], "breakers.glb")
    write(crest_meshes(), "reefs.glb")
