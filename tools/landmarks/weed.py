"""The weed that a tide leaves in a line: straps, stems and torn scraps with their
own shadows, drawn from above. It repeats along its length, and its edge is ragged.

Run python3 tools/landmarks/weed.py. One metre is 512 pixels.
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

WIDE, HIGH, TWICE = 1024, 512, 2
ROOT = Path(__file__).resolve().parents[2]


def strap(rng, long, wide):
    """A curled strip around the origin as two rows of points."""
    n = 26
    s = np.linspace(0, 1, n)
    bend = np.cumsum(rng.normal(0, 0.07) + rng.normal(0, 0.17, n))
    line = np.cumsum(np.stack([np.cos(bend), np.sin(bend)], -1), 0) * long / n
    line -= line.mean(0)
    t = np.gradient(line, axis=0)
    t /= np.linalg.norm(t, axis=1, keepdims=True)
    # It lies flat in some places and on its edge in others.
    w = wide * (np.sin(np.pi * np.clip(s * 1.04, 0, 1)) ** 0.35) * (0.45 + 0.55 * np.abs(np.sin(s * rng.uniform(2, 9) + rng.uniform(0, 6)))) / 2
    side = np.stack([-t[:, 1], t[:, 0]], -1) * w[:, None]
    return line + side, line, line - side


def weed():
    rng = np.random.default_rng(17)
    w, h = WIDE * TWICE, HIGH * TWICE
    picture = np.zeros((h, w, 3), "f4")
    solid = np.zeros((h, w), "f4")
    kinds = np.array([(27, 22, 15), (42, 31, 18), (54, 38, 21), (35, 36, 19), (70, 56, 36), (18, 15, 11)], "f4")
    count = 1500
    for i in range(count):
        # The latest and thinnest straps lie on top.
        top = i / count
        kind = rng.choice(6, p=(0.30, 0.24, 0.14, 0.14, 0.05, 0.13))
        thin = rng.random() < 0.35 + 0.3 * top
        long, wide = (rng.uniform(80, 330), rng.uniform(3, 7)) if thin else (rng.uniform(60, 300), rng.uniform(10, 34))
        middle = np.array((rng.uniform(0, w), np.clip(rng.normal(0.5, 0.135), 0.1, 0.9) * h))
        a = rng.normal(0, 0.8)
        turn = np.array(((np.cos(a), np.sin(a)), (-np.sin(a), np.cos(a))))
        rows = [row @ turn + middle for row in strap(rng, long * TWICE / 2, wide * TWICE / 2)]
        every = np.concatenate(rows)
        pad = 14
        x0, y0 = np.floor(every.min(0)).astype(int) - pad
        x1, y1 = np.ceil(every.max(0)).astype(int) + pad
        if y0 < 4 or y1 > h - 4:
            continue
        size = (x1 - x0, y1 - y0)
        rows = [row - (x0, y0) for row in rows]
        body = Image.new("L", size)
        ImageDraw.Draw(body).polygon([tuple(p) for p in np.concatenate([rows[0], rows[2][::-1]])], fill=255)
        light = Image.new("L", size, 110)
        pen = ImageDraw.Draw(light)
        pen.line([tuple(p) for p in (rows[0] + rows[1]) / 2], fill=175, width=max(2, int(wide * 0.45)))
        pen.line([tuple(p) for p in rows[1]], fill=78, width=2)
        shade = Image.new("L", size)
        shade.paste(body, (4, 6))
        shade = np.asarray(shade.filter(ImageFilter.GaussianBlur(6)), "f4") / 255
        body = np.asarray(body.filter(ImageFilter.GaussianBlur(0.8)), "f4") / 255
        light = np.asarray(light.filter(ImageFilter.GaussianBlur(1.6)), "f4") / 128
        ys, xs = np.arange(y0, y1), np.arange(x0, x1) % w
        at = np.ix_(ys, xs)
        order = rng.uniform(0.4, 1)
        tone = kinds[kind] * rng.uniform(0.7, 1.35) * (0.62 + 0.5 * top)
        old = picture[at] * (1 - 0.62 * shade)[..., None]
        picture[at] = old * (1 - body[..., None]) + tone * light[..., None] * body[..., None]
        # Alpha is the order in which straps vanish where the weed thins out.
        solid[at] = np.where(body > 0.5, order, np.maximum(solid[at], body * order))
    # Colour runs out over the edge, so that no pale rim shows in the distance.
    empty, fill = solid < 0.05, np.broadcast_to(kinds[0], picture.shape).copy()
    for n in (256, 64, 16, 4):
        block = lambda q: q.reshape(h // n, n, w // n, n, -1).mean((1, 3))
        share = block(solid)
        mean = block(picture * solid[..., None]) / np.maximum(share, 1e-4)
        fill = np.where(np.repeat(np.repeat(share > 0.02, n, 0), n, 1), np.repeat(np.repeat(mean, n, 0), n, 1), fill)
    picture = np.where(empty[..., None], fill, picture)
    out = np.dstack([np.clip(picture * 1.9, 0, 255), solid * 255]).astype("u1")
    image = Image.fromarray(out, "RGBA").resize((WIDE, HIGH), Image.LANCZOS)
    path = ROOT / "assets/landmarks/weed.webp"
    image.save(path, quality=82, alpha_quality=80, method=6, exact=True)
    print(f"{path.name}: {path.stat().st_size / 1024:.0f} KB, {np.mean(solid > 0.3):.2f} covered")
    return image


if __name__ == "__main__":
    image = weed()
    if (ROOT / "build/look").exists():
        sand = Image.new("RGBA", image.size, (205, 175, 130, 255))
        sand.alpha_composite(image)
        sand.convert("RGB").save(ROOT / "build/look/weed.png")
