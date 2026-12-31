"""Cut blocks that were never fetched, in the quarry and on its benches.

Run python3 tools/landmarks/quarry.py. The three that make a flight of steps carry
wheels: BLOCKS in tools/island/places.py keeps the ground as high as their tops.
"""
from kit import *

# Match Landmarks.Sites and BLOCKS in tools/island/places.py.
ANCHOR = np.array((-484.0, 622.0))
STEPS = [(-484.0, 617.6, 0.12, 3.6, 3.0, 0.42), (-483.6, 620.7, 0.05, 3.4, 3.1, 0.84), (-483.9, 624.0, 0.16, 3.6, 3.3, 1.26)]
# Which shape, where, how it turns, how large it is and how far it leans with the ground.
LOOSE = [
    (0, -469, 750, 2.92, 0.87, 0.7), (0, -532.5, 663.5, 2.13, 1.03, 0.6), (3, -524.5, 641, 2.9, 0.8, 0.8), (0, -520.5, 634.5, 1.0, 0.95, 0.8),
    (1, -532, 671.5, 2.88, 0.89, 0.7), (2, -545.5, 682.5, 1.45, 1.12, 1.0), (1, -545.5, 699, 1.01, 1.08, 0.9),
    (2, -490.5, 583, 0.48, 0.85, 0.9), (0, -499.5, 749, 2.36, 0.85, 0.8), (1, -535.5, 735.5, 2.35, 0.86, 0.9), (3, -520.5, 603.5, 1.16, 1.01, 0.9),
    (1, -552, 712.5, 2.74, 1.12, 0.7), (0, -566, 665, 1.38, 1.13, 0.8), (2, -567.5, 672, 1.98, 1.13, 0.6), (3, -518, 765, 2.55, 0.96, 0.9),
    (1, -564, 640, 1.26, 0.9, 1.0), (2, -535, 750.5, 1.89, 0.94, 0.9), (3, -543, 737, 2.78, 0.88, 1.0), (2, -574, 717, 2.17, 0.87, 0.7),
    (0, -578, 640, 1.82, 0.91, 0.9), (0, -540, 778.5, 1.94, 1.04, 0.9), (1, -565.5, 747, 2.02, 0.87, 1.0), (0, -592.5, 714.5, 2.65, 0.84, 0.6),
    (2, -579.5, 729, 2.58, 0.96, 0.9), (3, -550.5, 767, 2.32, 1.07, 0.7), (0, -487, 695.2, 2.5, 0.8, 0.6), (2, -484.4, 696.8, 2.46, 0.82, 0.9),
    (2, -503, 687, 2.73, 0.97, 0.8), (2, -517, 679.6, 3.02, 1.06, 0.7), (0, -514.6, 681, 2.81, 0.83, 0.7)]


def block(kit, name, size, seed, holes=(), tint=0.33):
    """A block with chipped edges. Holes lists the faces that still show halves of drill holes."""
    half, rng = np.asarray(size, "f8") / 2, np.random.default_rng(seed)
    kit.part(name, 420)
    kit.use(STONE, 0.30, np.array((1.0, 0.985, 0.955)) * tint)

    def worn(q):
        # Rounded here and split off there, as one body, so that the faces meet.
        r = np.clip(0.07 + 0.10 * noise(q, 0.9, seed) + 0.05 * noise(q, 0.25, seed + 1), 0.015, 0.30)[:, None]
        core = np.clip(q, -half + r, half - r)
        out = q - core
        far = np.linalg.norm(out, axis=1, keepdims=True)
        way = unit((q / half) ** 9 + 1e-9)
        return core + out * np.minimum(1, r / np.maximum(far, 1e-6)) + way * (0.035 * noise(q, 0.8, seed + 2, 2) + 0.012 * noise(q, 0.16, seed + 3, 2))[:, None]

    for axis in range(3):
        u, v = [(2, 1), (0, 2), (0, 1)][axis]
        for side in (-1, 1):
            a, b = (np.linspace(-half[k], half[k], max(4, int(2 * half[k] / 0.12))) for k in (u, v))
            drilled = [t for t in np.arange(-half[u] + 0.35, half[u] - 0.2, 0.58) + rng.uniform(-0.1, 0.1)] if (axis, side) in holes else []
            radius = 0.036
            for t in drilled:
                a = np.append(a[np.abs(a - t) > 1.4 * radius], t + radius * np.array((-1.05, -0.95, -0.6, 0, 0.6, 0.95, 1.05)))
            a = np.sort(a)
            A, B = np.meshgrid(a, b, indexing="ij")
            q = np.zeros((A.size, 3))
            q[:, u], q[:, v], q[:, axis] = A.ravel(), B.ravel(), side * half[axis]
            p = worn(q)
            for k, t in enumerate(drilled):
                deep = np.sqrt(np.maximum(0, radius ** 2 - (q[:, u] - t) ** 2)) * (q[:, v] > half[v] * (1 - 2 * rng.uniform(0.5, 1.1)))
                p[:, axis] -= side * deep
            f = grid(len(a), len(b))
            if (lean(p, f)[:, axis] * side).mean() < 0:
                f = f[:, ::-1]
            kit.add(p, f, q[:, [u, v]] + rng.uniform(0, 3, 2), lean(p, f))
    return half


def model():
    kit = Kit("quarry", 91)
    for k, (x, z, yaw, wide, long, high) in enumerate(STEPS):
        half = block(kit, f"step{k}", (wide, high + 0.5, long), 700 + k, ((0, 1), (2, -1)))
        kit.place(f"step{k}", *(np.array((x, z)) - ANCHOR), yaw, rise=0.02 - half[1])
    shapes = [((2.5, 1.35, 1.5), ((2, 1),)), ((1.7, 1.15, 1.25), ((0, -1),)), ((3.1, 1.6, 1.8), ((2, -1), (0, 1))), ((1.2, 0.8, 0.95), ())]
    for k, (size, holes) in enumerate(shapes):
        half = block(kit, f"block{k}", size, 720 + k, holes, (0.33, 0.30, 0.32, 0.36)[k])
        kit.solid((0, 0, 0), half - 0.12, 0.12)
    for kind, x, z, yaw, scale, lean_ in LOOSE:
        kit.place(f"block{kind}", *(np.array((x, z)) - ANCHOR), yaw, scale, rise=scale * (shapes[kind][0][1] / 2 - 0.10), lean=lean_)
    kit.bake(samples=90, ground=0.5)
    kit.write(0.012)


if __name__ == "__main__":
    model()
