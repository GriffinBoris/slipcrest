"""Pack the material scans of the landmarks into two stacked textures.

Fetch them first with python3 tools/ground-sources.py --landmarks. Each layer is
1024 pixels square. scans.webp holds colour with its broad stains evened out, so
that a repeat does not show, and form.webp the XY of the normal and the
roughness. Run python3 tools/landmarks/scans.py from the repository root.
"""
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
REFS, OUT = ROOT / "build/landmarks/refs", ROOT / "assets/landmarks"
SIZE = 1024
# In the order of the kinds in relic.gdshader, with the share of the broad
# brightness that is taken out.
LAYERS = (("rust_coarse_01", 0.7), ("rusty_metal_05", 0.5), ("rusty_metal_04", 0.3), ("rough_wood", 0.6), ("dirty_concrete", 0.4),
          ("worn_mossy_plasterwall", 0.4), ("dark_rock", 0.7), ("rock_boulder_dry", 0.7), ("sandstone_cracks", 0.7))


def load(name, channel):
    image = Image.open(REFS / f"{name}-{channel}.jpg").convert("RGB")
    return np.asarray(image.resize((SIZE, SIZE), Image.LANCZOS), "f4") / 255


def blur(field, r):
    f = np.fft.rfft2(field)
    y, x = np.fft.fftfreq(SIZE)[:, None], np.fft.rfftfreq(SIZE)[None]
    return np.fft.irfft2(f * np.exp(-2 * (np.pi * r) ** 2 * (x * x + y * y)), field.shape)


def layer(name, even):
    colour = load(name, "Diffuse")
    light = colour @ np.array([0.27, 0.62, 0.11], "f4")
    broad = blur(light, 90)
    colour = colour * (light.mean() / np.maximum(broad, 0.05))[..., None] ** even * (0.35 + 0.65 * load(name, "AO")[..., :1])
    normal, rough = load(name, "nor_gl"), load(name, "Rough")[..., :1]
    print(name, "mean", np.round((colour.reshape(-1, 3) ** 2.2).mean(0), 3), "rough", round(float(rough.mean()), 2))
    return colour, np.concatenate([normal[..., :2], rough], -1)


def save(name, stack, quality):
    pixels = np.clip(np.concatenate(stack) * 255 + 0.5, 0, 255).astype("u1")
    Image.fromarray(pixels, "RGB").save(OUT / name, quality=quality, method=6)
    print(name, (OUT / name).stat().st_size // 1024, "KB")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    colours, forms = zip(*[layer(*spec) for spec in LAYERS])
    save("scans.webp", colours, 84)
    save("form.webp", forms, 86)
