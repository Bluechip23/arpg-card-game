#!/usr/bin/env python3
"""Square up the designer's buff / debuff icons for the skill-icon folder.

Sources: assets/sprites/paintings/status_icons/<key>.webp (.gdignore'd source
art), one per status, named by its StatusIcons key (lower snake case,
apostrophes dropped: "Bleed" -> bleed, "Life Steal" -> life_steal). They
arrive as ~1254px paintings of the glyph with a dark outline and a soft glow,
either on a transparent ground (the debuffs) or flattened onto black (the
buffs). A black ground is keyed out first (see unflatten). The glyph is then
found by its solid alpha (the haze is ignored), cropped with a small margin,
padded to a square and shrunk to SIZE (the craftpix icon packs' export size,
so these sit at the same texel density as every other icon).

Output: assets/textures/craftpix/icons/status_<key>.png, which
scripts/ui/skill_icon_art.gd maps in STATUS as "status_<key>".
Run: python3 tools/cut_status_icons.py   (Pillow)
"""
import glob
import os

import numpy as np
from PIL import Image, ImageDraw

SRC_DIR = "assets/sprites/paintings/status_icons"
OUT = "assets/textures/craftpix/icons/status_%s.png"
SIZE = 48
SOLID = 40      # alpha above this counts as the glyph when finding its bounds
MARGIN = 0.04   # of the glyph's longer side, kept round it so the glow shows
HAZE = 8        # alpha at or under this is cleared (the faint haze)
DARK = 45       # on a black ground: brightness under this is ground or outline


def unflatten(img: Image.Image) -> Image.Image:
    """Lift a glyph painted onto black back onto transparency.

    A straight colour-to-alpha would thin the dark outline along with the
    ground, so the picture is split three ways. The ground (and the faint
    tail of the glow) is the dark region joined to the border. The glow is
    the bright region joined to that, stopping at the dark outline. Both get
    alpha from brightness and their colour un-darkened, which is the inverse
    of the glow having been laid over black. Everything past the outline
    (outline and glyph) stays fully opaque.
    """
    rgb = np.asarray(img.convert("RGB"), dtype=np.float32)
    bright = rgb.max(axis=2)
    h, w = bright.shape
    # One pixel of ground round the edge so a single seed reaches the border.
    dark = np.zeros((h + 2, w + 2), dtype=np.uint8)
    dark[1:-1, 1:-1] = np.where(bright < DARK, 255, 0)
    dark[0, :] = dark[-1, :] = dark[:, 0] = dark[:, -1] = 255
    m = Image.fromarray(dark, "L").copy()  # fromarray is read-only: floodfill would no-op
    ImageDraw.floodfill(m, (0, 0), 128)
    ground = np.asarray(m) == 128
    # Merge the ground into the bright pixels and fill again: the glow ring.
    merged = np.where(ground | (np.pad(bright, 1) >= DARK), 255, 0).astype(np.uint8)
    m = Image.fromarray(merged, "L").copy()
    ImageDraw.floodfill(m, (0, 0), 128)
    soft = (np.asarray(m) == 128)[1:-1, 1:-1]
    a = np.where(soft, bright / 255.0, 1.0)
    col = np.where(soft[..., None], rgb / np.maximum(a, 1e-3)[..., None], rgb)
    out = np.dstack([np.clip(col, 0, 255), a * 255.0]).round().astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def cut(img: Image.Image) -> Image.Image:
    a = img.getchannel("A")
    img.putalpha(a.point(lambda v: 0 if v <= HAZE else v))
    x0, y0, x1, y1 = a.point(lambda v: 255 if v > SOLID else 0).getbbox()
    side = max(x1 - x0, y1 - y0)
    side += int(side * MARGIN * 2)
    cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
    sq = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    box = (cx - side // 2, cy - side // 2, cx - side // 2 + side, cy - side // 2 + side)
    sq.paste(img.crop(box), (0, 0))
    return sq.resize((SIZE, SIZE), Image.LANCZOS)


def main() -> None:
    for path in sorted(glob.glob(os.path.join(SRC_DIR, "*.*"))):
        key, ext = os.path.splitext(os.path.basename(path))
        if ext.lower() not in (".webp", ".png", ".jpg"):
            continue
        img = Image.open(path)
        if img.mode in ("RGBA", "LA", "PA") or "transparency" in img.info:
            img = img.convert("RGBA")
        else:
            img = unflatten(img)
        cut(img).save(OUT % key)
        print("%-16s %s -> %dx%d" % (key, img.size, SIZE, SIZE))


if __name__ == "__main__":
    main()
