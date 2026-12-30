#!/usr/bin/env python3
"""Pack the plant views drawn by tools/stand_bake.gd into the far form atlases.

Each plant owns nine square layers: eight sides, then the view from above.
`*.png` keeps pigment and coverage, `*_form.png` the normal and the depth. The
table of sizes goes to stand_forms.gdshaderinc.
"""
import json
import re
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
VIEWS = ROOT / "build/stands"
SHEETS = {"trees": (range(0, 8), 512), "scrub": (range(8, 25), 128)}
ROWS = 4


def linear(c):
    return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)


def gamma(c):
    return np.where(c <= .0031308, c * 12.92, 1.055 * np.maximum(c, 1e-9) ** (1 / 2.4) - .055)


def shrink(image, side):
    """Average whole areas. A plain filter would skip the thin twigs."""
    out = image
    for axis in (0, 1):
        out = np.moveaxis(out, axis, 0)
        edges = np.linspace(0, len(out), side + 1)
        total = np.concatenate([np.zeros((1, *out.shape[1:])), np.cumsum(out, 0)])
        low = np.floor(edges).astype(int)
        part = (edges - low).reshape(-1, *[1] * (out.ndim - 1))
        at = total[low] + part * (total[np.minimum(low + 1, len(out))] - total[low])
        out = np.moveaxis((at[1:] - at[:-1]) / (edges[1] - edges[0]), 0, axis)
    return out


def bleed(colour, weight):
    """Fill the empty texels from their surroundings, so no mip turns dark."""
    if len(weight) == 1:
        return colour / np.maximum(weight, 1e-6)
    half = lambda a: a.reshape(len(a) // 2, 2, len(a) // 2, 2, -1).mean((1, 3))
    wide = bleed(half(colour), half(weight))
    wide = wide.repeat(2, 0).repeat(2, 1)
    solid = np.clip(weight * 1.6, 0, 1)
    return colour / np.maximum(weight, 1e-6) * solid + wide * (1 - solid)


def outline(cover):
    """Half widths at evenly spaced rows of the narrowest hull around a crown."""
    side = len(cover)
    away = np.abs(np.arange(side) + .5 - side / 2) / (side / 2) + 1 / side
    need = np.array([(away * (row > .02)).max() for row in cover])
    t = np.linspace(0, ROWS - 1, side)
    width = np.array([need[np.abs(t - k) < 1].max() for k in range(ROWS)])
    for _ in range(24):
        for k in range(ROWS):
            least = 0.
            for j in np.nonzero(np.abs(t - k) < .999)[0]:
                share = 1 - abs(t[j] - k)
                other = k + (1 if t[j] > k else -1)
                rest = 0 if not 0 <= other < ROWS else width[other]
                least = max(least, (need[j] - (1 - share) * rest) / share)
            width[k] = min(width[k], .5 * width[k] + .5 * max(least, .02))
    return np.minimum(width + .015, 1)


def pack(model, side):
    """One row of the atlas, and the outline and crown measured from it."""
    paint = np.zeros((side, side * 9, 4), "u1")
    form = np.zeros((side, side * 9, 3), "u1")
    cover = np.zeros((side, side))
    crown = np.zeros(2)
    for d in range(9):
        images = [np.asarray(Image.open(VIEWS / f"{model}_{d}_{n}.png"), "f8") / 255 for n in range(2)]
        alpha = np.stack([images[0][..., 3], images[1][..., 3]]).min(0)[..., None] > .5
        share = shrink(alpha * 1., side)
        pigment = linear(images[0][..., :3])
        colour = bleed(shrink(pigment * alpha, side), share)
        shape = bleed(shrink(images[1][..., :3] * alpha, side), share)
        tile = np.s_[:, d * side:(d + 1) * side]
        paint[tile] = np.round(255 * np.clip(np.dstack([gamma(colour), share]), 0, 1))
        form[tile] = np.round(255 * np.clip(shape, 0, 1))
        if d == 8:
            continue
        cover = np.maximum(cover, share[..., 0])
        rows = 1 - (np.arange(side) + .5) / side
        # Bark is redder than any leaf, so the hue tells the crown from the trunk.
        weight = shrink((pigment[..., 1:2] > pigment[..., :1] * .80) & alpha, side)[..., 0].sum(1)
        if weight.sum() < 1:
            weight = share[..., 0].sum(1)
        middle = (rows * weight).sum() / weight.sum()
        crown += [middle, np.sqrt((((rows - middle) ** 2) * weight).sum() / weight.sum())]
    return paint, form, outline(cover), crown / 8


def main():
    frames = json.loads((VIEWS / "frames.json").read_text())
    jobs = [(model, side) for models, side in SHEETS.values() for model in models]
    with ProcessPoolExecutor(6) as pool:
        packed = list(pool.map(pack, *zip(*jobs)))
    hulls = [p[2] for p in packed]
    crowns = [(f["middle"] - f["half"] + 2 * f["half"] * middle, min(2.1 * deviation, .52) * 2 * f["half"])
              for f, (*_, (middle, deviation)) in zip(frames, packed)]
    for name, (models, _) in SHEETS.items():
        for suffix, part in (("", 0), ("_form", 1)):
            image = np.concatenate([packed[m][part] for m in models])
            path = ROOT / f"assets/ground/{name}{suffix}.png"
            Image.fromarray(image).save(path)
            # The importer cuts the sheet into layers and has to know its rows.
            settings = path.with_suffix(".png.import")
            settings.write_text(re.sub(r"(slices/vertical=)\d+", rf"\g<1>{len(models)}", settings.read_text()))
    lines = ["// Written by tools/stands.py. Do not edit.",
             "// Half width, middle and half height of each view in metres, then the first layer.",
             f"const vec4 FORM_SIZE[{len(frames)}]={{"]
    first = {m: 9 * i for models, _ in SHEETS.values() for i, m in enumerate(models)}
    row = lambda values: "\tvec4(" + ",".join(f"{v:.3f}" for v in values) + ")"
    lines.append(",\n".join(row((f["wide"], f["middle"], f["half"], first[i])) for i, f in enumerate(frames)) + "};")
    lines += ["// Outline of the card from top to foot, as parts of the half width.", f"const vec4 FORM_HULL[{len(frames)}]={{"]
    lines.append(",\n".join(row(h) for h in hulls) + "};")
    lines += ["// Height of the middle of the crown and half its depth.", f"const vec2 FORM_CROWN[{len(frames)}]={{"]
    lines.append(",\n".join(f"\tvec2({a:.3f},{b:.3f})" for a, b in crowns) + "};")
    (ROOT / "shaders/stand_forms.gdshaderinc").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
