#!/usr/bin/env python3
"""Square up the designer's buff / debuff icons for the skill-icon folder.

Sources: assets/sprites/paintings/status_icons/<key>.webp (.gdignore'd source
art), one per status, named by its StatusIcons key (lower snake case,
apostrophes dropped: "Bleed" -> bleed). They arrive as ~1254px paintings of
the glyph alone on a transparent ground, with a soft glow and a faint haze
out to the edges. The glyph is found by its solid alpha (the haze is ignored),
cropped with a small margin, padded to a square and shrunk to SIZE (the
craftpix icon packs' export size, so these sit at the same texel density as
every other icon).

Output: assets/textures/craftpix/icons/status_<key>.png, which
scripts/ui/skill_icon_art.gd maps in STATUS as "status_<key>".
Run: python3 tools/cut_status_icons.py   (Pillow)
"""
import glob
import os

from PIL import Image

SRC_DIR = "assets/sprites/paintings/status_icons"
OUT = "assets/textures/craftpix/icons/status_%s.png"
SIZE = 48
SOLID = 40      # alpha above this counts as the glyph when finding its bounds
MARGIN = 0.04   # of the glyph's longer side, kept round it so the glow shows
HAZE = 8        # alpha at or under this is cleared (the faint haze)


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
        img = Image.open(path).convert("RGBA")
        cut(img).save(OUT % key)
        print("%-16s %s -> %dx%d" % (key, img.size, SIZE, SIZE))


if __name__ == "__main__":
    main()
