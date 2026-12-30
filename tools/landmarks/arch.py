"""A natural bridge of sandstone that the canyon of the Slot Run left standing.

Run python3 tools/landmarks/arch.py after tools/island/bake.py. The bridge and the
canyon are one body here, so its ends flow out of both walls. Only what stands out
of the survey is kept. X goes across the canyon, Z along it, and heights count from
the ground at the anchor. shaders/arch.gdshader paints it like the walls.
"""
import os

from kit import *

DATA = Path(os.environ.get("ISLAND_SURVEY", ROOT / "assets/island"))
# Match Landmarks.Sites.
ANCHOR, YAW = np.array((133.0, 1627.0)), 0.46
STEP = 0.36
CROWN, REACH = 27.5, 19.0
ALONG, ACROSS = np.array((np.sin(YAW), np.cos(YAW))), np.array((np.cos(YAW), -np.sin(YAW)))


def survey():
    """The spline through the heights that the game draws, see island.gdshaderinc."""
    raw = np.fromfile(DATA / "height.bin", "<u2").reshape(4096, 4096) / 128 - 64

    def tap(u, v):
        i, j = np.floor(u).astype(int), np.floor(v).astype(int)
        f, g = u - i, v - j
        return (raw[j, i] * (1 - f) + raw[j, i + 1] * f) * (1 - g) + (raw[j + 1, i] * (1 - f) + raw[j + 1, i + 1] * f) * g

    def at(x, z):
        u, v = (x + 4096) / 2, (z + 4096) / 2
        f, g = u % 1, v % 1
        a, b = f * (f - 1) + 0.5, g * (g - 1) + 0.5
        return (tap(u - a, v - b) + tap(u + a, v - b) + tap(u - a, v + b) + tap(u + a, v + b)) / 4
    return at


def plan(p):
    """From the plan of the landmark to the map."""
    return ANCHOR + p[..., :1] * ACROSS + p[..., 1:] * ALONG


def rock_colour(at):
    """What the sandstone nearby looks like in the survey, also over the sandy floor."""
    cover = np.fromfile(DATA / "cover.bin", "u1").reshape(2048, 2048, 8)
    tint = np.fromfile(DATA / "tint.bin", "u1").reshape(2048, 2048, 4)
    i, j = ((ANCHOR + 4096) / 4).astype(int)
    window = np.s_[j - 16:j + 17, i - 16:i + 17]
    share, c = cover[window] / 255, tint[window][..., :3] / 255
    c = np.where(c > 0.04045, ((c + 0.055) / 1.055) ** 2.4, c / 12.92)
    # Match PIGMENT and EARTH in ground.gdshader.
    pigment = np.array(((.62, .38, .17), (.231, .183, .054), (.060, .056, .022), (.076, .051, .026),
                        (.030, .025, .022), (.591, .280, .132), (.723, .669, .614), (.107, .081, .051)))
    c = c * mix(1, pigment[5] / np.maximum(0.01, share @ pigment), 0.72)
    z, x = np.mgrid[-16:17, -16:17]
    where = np.stack([(i + x) * 4 - 4096, (j + z) * 4 - 4096], -1).reshape(-1, 2)
    weight, c = (share[..., 5] ** 3).reshape(-1), c.reshape(-1, 3)
    far = np.linalg.norm(at.reshape(-1, 1, 2) - where, axis=-1)
    w = weight * np.exp(-(far / 5) ** 2) + 1e-6 * weight * np.exp(-(far / 20) ** 2)
    c = (w @ c) / w.sum(1, keepdims=True)
    return np.where(c > 0.0031308, 1.055 * c ** (1 / 2.4) - 0.055, 12.92 * c)


def bridge(x, y, z):
    """Metres to the bridge before the weather got at it."""
    t = np.abs(x + 1.2) / REACH
    middle = CROWN - 13.5 * t ** 2.3 + 0.05 * x + 0.8 * noise(x[..., None] * (1, 0), 14, 31)
    thick = 2.4 + 4.2 * smooth(0.25, 1.15, t) + 0.35 * noise(x[..., None] * (1, 0), 6, 32)
    deep = 3.1 + 5.2 * smooth(0.15, 1.15, t) + 0.6 * noise(x[..., None] * (1, 0), 8, 33)
    side = z - 1.8 * noise(x[..., None] * (1, 0), 17, 34) - 0.06 * x
    # Across the line and not straight up, so the haunches keep their girth.
    lean_ = 13.5 * 2.3 * t ** 1.3 / REACH
    up = (y - middle) / np.sqrt(1 + lean_ ** 2)
    # The wind hollows the underside, and the top lies as flat as its bed.
    up = np.where(up < 0, up * (1.10 - 0.10 * np.clip(np.abs(side) / deep, 0, 1)), up * 1.12)
    a, b = np.abs(up) / thick, np.abs(side) / deep
    k = (a ** 2.8 + b ** 2.8) ** (1 / 2.8)
    return (k - 1) * np.minimum(thick, deep) * 0.9


def weather(p, world):
    """How far the face stands back. Beds run level through the bridge and the walls."""
    level_ = p[..., 1] + 0.02 * world[..., 0] - 0.012 * world[..., 1] + 0.7 * noise(p, 13, 41, 2)
    out = 0
    for size, deep, seed in ((3.4, 0.75, 5), (1.15, 0.30, 6)):
        hard = np.random.default_rng(seed).uniform(0, 1, 97)
        q = level_ / size
        i, g = np.floor(q).astype(int), q % 1
        # A ledge breaks off sharply above and is undercut by the soft bed below.
        step = smooth(0.80, 1.0, g)
        out = out + deep * mix(hard[i % 97], hard[(i + 1) % 97], step)
    spall = np.clip(noise(p * (1, 0.6, 1), 5.5, 43, 2) - 0.25, 0, 1)
    return out + 0.9 * spall + 0.30 * noise(p, 2.4, 44, 3) + 0.10 * noise(p, 0.9, 45, 2)


def nets(f, low, step):
    """The zero surface of a field as quads around every crossed edge."""
    inside = f < 0
    count = np.zeros(np.array(f.shape) - 1)
    total = np.zeros((*count.shape, 3))
    corner = lambda a, k: a[tuple(slice(k_, n - 1 + k_) for k_, n in zip(k, f.shape))]
    for axis in range(3):
        for u in (0, 1):
            for v in (0, 1):
                k0 = np.insert([u, v], axis, 0)
                k1 = np.insert([u, v], axis, 1)
                a, b = corner(f, k0), corner(f, k1)
                hit = (a < 0) != (b < 0)
                t = np.where(hit, a / np.where(hit, a - b, 1), 0)
                at = np.zeros((*count.shape, 3)) + k0
                at[..., axis] = t
                total += at * hit[..., None]
                count += hit
    cells = np.argwhere(count > 0)
    number = np.full(count.shape, -1)
    number[tuple(cells.T)] = np.arange(len(cells))
    points = low + step * (cells + total[tuple(cells.T)] / count[tuple(cells.T)][:, None])
    faces = []
    for axis in range(3):
        u, v = [(1, 2), (2, 0), (0, 1)][axis]
        a = np.moveaxis(inside, axis, 0)
        i = np.argwhere(np.moveaxis(a[:-1] != a[1:], 0, axis))
        i = i[(i[:, u] > 0) & (i[:, v] > 0) & (i[:, u] < f.shape[u] - 1) & (i[:, v] < f.shape[v] - 1)]
        du, dv = np.eye(3, dtype=int)[u], np.eye(3, dtype=int)[v]
        q = np.stack([number[tuple((i - d).T)] for d in (du + dv, dv, 0 * du, du)], 1)
        flip = ~inside[tuple(i.T)]
        q = np.where(flip[:, None], q[:, ::-1], q)
        faces += [q[:, [0, 1, 2]], q[:, [0, 2, 3]]]
    return points, np.vstack(faces)


def arch():
    kit = Kit("arch", 81)
    at = survey()
    home = float(at(*ANCHOR))
    low, high = np.array((-29.0, 4.0, -17.0)), np.array((29.0, 40.0, 17.0))
    axes = [np.arange(a, b, STEP) for a, b in zip(low, high)]
    p = np.stack(np.meshgrid(*axes, indexing="ij"), -1)
    flat = plan(p[:, 0][..., [0, 2]])
    hill = at(flat[..., 0], flat[..., 1]) - home
    gx, gz = np.gradient(hill, STEP)
    steep = np.sqrt(1 + gx ** 2 + gz ** 2)
    ground = (p[..., 1] - hill[:, None]) / steep[:, None]
    span = bridge(*np.moveaxis(p, -1, 0))
    world = np.broadcast_to(flat[:, None], (*p.shape[:3], 2))
    near = np.abs(span) < 4
    worn = np.zeros(span.shape)
    worn[near] = weather(p[near], world[near])
    # The weather fades out where the bridge turns into a wall of the survey.
    span = span + worn * smooth(0.0, 3.5, ground) - 0.35
    blend = 5.0
    h = np.clip(0.5 + 0.5 * (ground - span) / blend, 0, 1)
    both = mix(ground, span, h) - blend * h * (1 - h)
    points, faces = nets(both, low, STEP)
    # What the game draws anyway is left out. The rim dives below it.
    q = plan(points[:, [0, 2]])
    under = at(q[:, 0], q[:, 1]) - home
    e = 0.5
    grade = np.stack([at(q[:, 0] + e, q[:, 1]) - at(q[:, 0] - e, q[:, 1]), at(q[:, 0], q[:, 1] + e) - at(q[:, 0], q[:, 1] - e)], -1) / (2 * e)
    out = unit(np.stack([-grade @ ACROSS, np.ones(len(q)), -grade @ ALONG], -1))
    free = (points[:, 1] - under) * out[:, 1]
    edge = np.any((points < low + 1.5 * STEP) | (points > high - 2.5 * STEP), axis=1)
    keep = (free[faces] > 0.02).any(1) & ~edge[faces].any(1)
    faces = faces[keep]
    normal = lean(points, faces)
    calm = smooth(0.25, 0.0, free)[:, None]
    normal = unit(mix(normal, out, calm))
    points = points - out * 0.22 * calm
    used = np.unique(faces)
    name = np.zeros(len(points), int)
    name[used] = np.arange(len(used))
    faces, points, normal, free = name[faces], points[used], normal[used], free[used]
    print(len(faces), "triangles, underside", round(points[np.abs(points[:, 0]) < 3, 1].min(), 1), "m above the way")

    kit.part("arch", 0, look=ROCK, chunk=12)
    kit.use(SANDSTONE, 0.35)
    # U holds the way to the wall it grew from, so the shader can meet its light.
    kit.add(points, faces, np.stack([np.clip(free, 0, 8), points[:, 1]], -1), normal, tint=rock_colour(plan(points[:, [0, 2]])))
    x, z = np.meshgrid(np.arange(-60, 61, 2.0), np.arange(-60, 61, 2.0), indexing="ij")
    w = plan(np.stack([x, z], -1))
    walls = np.stack([x, at(w[..., 0], w[..., 1]) - home - 0.3, z], -1).reshape(-1, 3), grid(*x.shape)
    if lean(*walls)[:, 1].sum() < 0:
        walls = walls[0], walls[1][:, ::-1]
    # A chain of rounded boxes down the middle.
    knots = np.linspace(-14, 13, 9)
    for a, b in zip(knots, knots[1:]):
        inner = [points[np.abs(points[:, 0] - k) < 0.6] for k in (a, b)]
        inner = [np.percentile(q, 5, 0) / 2 + np.percentile(q, 95, 0) / 2 for q in inner]
        p0, p1 = np.array((a, *inner[0][1:])), np.array((b, *inner[1][1:]))
        ux = unit(p1 - p0)
        uy = unit(np.cross(np.cross(ux, Y), ux))
        with kit.at((p0 + p1) / 2, np.stack([ux, uy, np.cross(ux, uy)])):
            kit.solid((0, 0, 0), (np.linalg.norm(p1 - p0) / 2, 0.8, 1.5), 1.3)
    kit.bake(samples=160, ground=0.45, floor=-50, extra=walls)
    kit.write(0.04)


if __name__ == "__main__":
    arch()
