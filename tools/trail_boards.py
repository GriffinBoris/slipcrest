"""Paint the directional trail signs using the bundled OFL fonts."""
import numpy as np
from PIL import Image, ImageDraw, ImageFont

from sundial import LINES, SAND, path

FONT = SAND.parent / "fonts"
W, H = 768, 192
atlas = Image.new("RGB", (W * 2, H * 8), "#142325")
rng = np.random.default_rng(317)
paper, ink, orange = "#ffefd0", "#12242a", "#fe6927"


def label(draw, origin, text, size, color, anchor="lm", face="BarlowCondensed-BlackItalic.ttf"):
    font = ImageFont.truetype(str(FONT / face), size)
    if face == "Outfit.ttf":
        font.set_variation_by_axes([780])
    draw.text(origin, text, font=font, fill=color, anchor=anchor)


for i, (name, (_, points)) in enumerate(LINES.items()):
    # Eight pixels of gutter give mipmaps room to filter across the edges.
    panel = Image.new("RGB", (W, H), ink)
    draw = ImageDraw.Draw(panel)
    draw.rounded_rectangle((12, 12, 755, 179), 13, outline=paper, width=4)
    draw.rounded_rectangle((22, 22, 166, 169), 8, fill=orange)
    label(draw, (94, 88), f"{i + 1:02}", 120, ink, "mm")
    label(draw, (185, 113), name.upper(), 76, paper)
    km = np.linalg.norm(np.diff(path(points)[:, :2], axis=0), axis=1).sum() * .001
    label(draw, (190, 47), "S U N D I A L     /     O H V", 23, orange, face="Outfit.ttf")
    draw.line((487, 48, 617, 48), fill="#5d7770", width=3)
    label(draw, (724, 47), f"{km / 1.609344:.1f} MI", 25, paper, "rm", "Outfit.ttf")
    for x in (33, 734):
        for y in (33, 158):
            draw.ellipse((x - 5, y - 4, x + 5, y + 6), fill="#010e11")
            draw.ellipse((x - 4, y - 4, x + 4, y + 4), fill="#969c99")
            draw.line((x - 3, y - 1, x + 2, y - 3), "#eef3ec", width=2)
    # Streaks in the enamel and chips on the lower edge.
    y = np.arange(H)[:, None] / H
    stain = rng.normal(0, .018, (H, W)) + rng.normal(0, .026, W)
    rgb = np.asarray(panel) * (1 + stain[..., None])
    worn = rng.random((H, W)) < .0008 + .039 * y**12
    rgb[worn] = (136, 101, 69)
    atlas.paste(Image.fromarray(np.clip(rgb, 0, 255).astype("u1")), (i % 2 * W, i // 2 * H))

# White swatch for the painted posts, metal frame and sign back.
ImageDraw.Draw(atlas).rectangle((0, H * 7, 2 * W, H * 8), fill="white")
atlas.save(SAND / "trail_boards.png", optimize=True)
