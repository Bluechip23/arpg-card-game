#!/usr/bin/env python3
"""Square up the designer's buff / debuff icons for the skill-icon folder.

Sources: assets/sprites/paintings/status_icons/<key>.webp (.gdignore'd source
art), one per status, named by its StatusIcons key (lower snake case,
apostrophes dropped: "Bleed" -> bleed, "Life Steal" -> life_steal). They
arrive as ~1254px paintings of the glyph with a dark outline and a soft glow,
either on a transparent ground or flattened onto black or white. A flat
ground is keyed out first (see unflatten); a transparent one has any solid
matter at its edge cleared (see drop_edge_junk). The glyph is then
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
# Per-source overrides (measured), for flat grounds the defaults misread. A
# DARK_FOR ground is cleared outright, not faded like a glow.
DARK_FOR = {
    "weighted": 12,  # the vest's darkest leather (0-26) is darker than its red glow
    "locked": 70,    # a textured navy ground with a gold haze, up to ~54
    "approach": 12,  # the knight's dark cloth and armour shadows reach down to ~13
    "raged_circulation": 12,  # the gauntlet's dark metal; the red haze is HAZE_FOR's
    "repelled_block": 80,  # a dark navy ground (up to ~72) between the field lines
    "the_ledger": 6,      # dark pixel art: cover shading and outlines down to ~7
    "understanding": 6,   # the legs' shadows, and the dark inside of the halo
    "shield_ready": 6,    # the shield's dark navy field
    "brace": 6,           # the badger shield's navy, and the shadow between the two
    "rolling_flame": 6,   # the dark seams in the fire, and the rocks' outlines
    "speed_force": 30,    # a dark maroon ground (~8), not black
    "ward_of_hallow_glass": 12,  # the armour's outline and blue cloth; 6 haloes the gold swirls
}
HAZE_FOR = {  # a dark red haze in the ground: pixels under DARK with green below
    "raged_circulation": 0.2,  # this share of red count as ground (haze g/r ~0,
}                              # the gauntlet's dark violet metal ~0.45)
GROUND_SEEDS = {     # (x, y) in the source: enclosed ground the border can't reach
    "locked": [(620, 330)],  # the opening inside the shackle
    "steady": [(250, 380)],  # between the legs, above the plank
    "tighten_string": [(380, 300)],  # inside the bow, closed off by the string
    "enchanted_quiver": [(470, 380)],  # between the strap and the quiver
}
# Flat-ground pixel art: a solid backdrop (not black) with no glow, and black
# outlines darker than the backdrop, which a brightness key would eat. Ground
# is instead what matches the border's colour to within FLAT_TOL.
FLAT = {"polymorph", "armor_break", "lost_in_the_labyrinth", "frostbitten", "demonic_rage",
        "marvolos_misunderstanding"}
FLAT_TOL = 5    # their backdrops vary by <= 3; the outlines differ by >= 9
# Rectangles (left, top, right, bottom; source px, measured) painted over
# with the ground before keying: slivers of a neighbouring icon caught in a
# screenshot crop.
BLANK = {
    "focused": [(0, 0, 20, 724)],
    "steady": [(0, 0, 22, 724)],
    "morphine": [(0, 0, 18, 724)],
    "might": [(0, 90, 75, 300)],  # a curl of the next icon; the fist starts at x~105
    # Blurred interface (a blue bar, lines of text) behind the art.
    "loaded_die": [(0, 30, 130, 105), (130, 30, 222, 92)],
    "tighten_string": [(0, 0, 110, 662), (525, 200, 652, 390), (505, 290, 525, 390),
                       (585, 40, 652, 100), (628, 100, 652, 200)],
    "enchanted_quiver": [(0, 0, 310, 74), (0, 90, 150, 380)],
}
TILE = {  # full scenes with no ground to key out: a square crop, kept opaque
}
BLANK_BLUE = {  # boxes where only the bluish pixels (blue over red) are blanked:
    "enchanted_quiver": [(300, 0, 450, 66)],  # the blue bar behind the fletchings
    "loaded_die": [(130, 80, 222, 106)],       # the blue bar's fringe over the die's tip
}
GLOW_FOR = {  # per-source GLOW (in REF_SIZE px), where a thin part with no outline
    "enchanted_quiver": 8,  # (the strap) would otherwise be glow right across
}
CREVICE_FOR = {    # per-source CREVICE (in REF_SIZE px), where dark clothing
    "steady": 7,   # meets the pure-black ground through the outline
}
REF_SIZE = 1254  # source size the pixel distances below are measured at
GLOW = 28       # on a black ground: the glow reaches no deeper than this (source px)
GAIN = 2.0      # on a black ground: glow alpha is at least brightness x GAIN ...
EDGE_CORE = 249 # glyph pixels are at least this opaque; Cupid's smoke tops out ~246
CREVICE = 4     # on a black ground: dark gaps narrower than 2x this (the lines
                # between a snake's scales) can't carry the ground into a glyph
RAMP = 14       # ... and at least depth into the glow / RAMP, so a limb with no
                # outline of its own (the Poisoned Blood snake) is solid past its rim


def _grow(mask: np.ndarray, n: int) -> np.ndarray:
    """Dilate a boolean mask n steps (4-neighbour)."""
    for _ in range(n):
        g = mask.copy()
        g[1:, :] |= mask[:-1, :]
        g[:-1, :] |= mask[1:, :]
        g[:, 1:] |= mask[:, :-1]
        g[:, :-1] |= mask[:, 1:]
        mask = g
    return mask


def _shrink(mask: np.ndarray, n: int) -> np.ndarray:
    """Erode a boolean mask n steps (4-neighbour); the frame counts as set."""
    return ~_grow(~mask, n) | _frame(mask.shape, n)


def _frame(shape, n: int) -> np.ndarray:
    f = np.zeros(shape, dtype=bool)
    f[:n, :] = f[-n:, :] = f[:, :n] = f[:, -n:] = True
    return f


def unflatten_flat(img: Image.Image) -> Image.Image:
    """Clear a flat backdrop: the border-joined pixels of the border's colour."""
    rgb = np.asarray(img.convert("RGB")).astype(np.int16)
    rim = np.concatenate([rgb[0], rgb[-1], rgb[:, 0], rgb[:, -1]])
    bg = np.median(rim, axis=0)
    near = np.abs(rgb - bg).max(axis=2) <= FLAT_TOL
    m = Image.fromarray(np.pad(np.where(near, 255, 0), 1, constant_values=255).astype(np.uint8), "L").copy()
    ImageDraw.floodfill(m, (0, 0), 128)
    ground = (np.asarray(m) == 128)[1:-1, 1:-1]
    out = np.dstack([rgb, np.where(ground, 0, 255)]).astype(np.uint8)
    out[ground, :3] = 0
    return Image.fromarray(out, "RGBA")


def unflatten(img: Image.Image, key: str = "") -> Image.Image:
    """Lift a glyph flattened onto black or white back onto transparency.

    The ground is read off the picture's border. White is handled as black
    on the inverted picture: laid over white, a pixel's inverse is its own
    inverse laid over black, so the same split applies and the colour is
    inverted back after.
    """
    rgb = np.asarray(img.convert("RGB"))
    rim = np.concatenate([rgb[0], rgb[-1], rgb[:, 0], rgb[:, -1]])
    if rim.mean() > 128:
        out = np.asarray(_unflatten_black(Image.fromarray(255 - rgb, "RGB"), key)).copy()
        out[..., :3] = 255 - out[..., :3]
        out[..., :3][out[..., 3] == 0] = 0
        return Image.fromarray(out, "RGBA")
    return _unflatten_black(img, key)


def _unflatten_black(img: Image.Image, key: str = "") -> Image.Image:
    """Lift a glyph painted onto black back onto transparency.

    A straight colour-to-alpha would thin the dark outline along with the
    ground, so the picture is split three ways. The ground (and the faint
    tail of the glow) is the dark region joined to the border. The glow is
    the bright region joined to that, stopping at the dark outline, and no
    more than GLOW pixels in from the ground (an outline with a gap would
    otherwise let it run on into the glyph). Both get alpha from brightness
    and their colour un-darkened, which is the inverse of the glow having
    been laid over black (so over black they look exactly as painted). Everything past that (outline and glyph) stays
    fully opaque.
    """
    rgb = np.asarray(img.convert("RGB"), dtype=np.float32)
    bright = rgb.max(axis=2)
    h, w = bright.shape
    cutoff = DARK_FOR.get(key, DARK)
    # The pixel distances are measured on the usual ~1254px sources; scale
    # them for a smaller (or larger) painting.
    k = max(h, w) / REF_SIZE
    crevice = max(1, round(CREVICE_FOR.get(key, CREVICE) * k))
    glow, ramp = max(1, round(GLOW_FOR.get(key, GLOW) * k)), RAMP * k
    # One pixel of ground round the edge so a single seed reaches the border.
    dark = np.zeros((h + 2, w + 2), dtype=np.uint8)
    is_dark = bright < cutoff
    if key in HAZE_FOR:
        is_dark |= (bright < DARK) & (rgb[..., 1] < HAZE_FOR[key] * rgb[..., 0])
    dark[1:-1, 1:-1] = np.where(is_dark, 255, 0)
    dark[0, :] = dark[-1, :] = dark[:, 0] = dark[:, -1] = 255
    # Erode first so the fill cannot squeeze down thin dark cracks inside the
    # glyph, then grow the result back out over the dark it was taken from.
    open_dark = _shrink(dark == 255, crevice)
    m = Image.fromarray(np.where(open_dark, 255, 0).astype(np.uint8), "L").copy()  # fromarray is read-only: floodfill would no-op
    ImageDraw.floodfill(m, (0, 0), 128)
    for x, y in GROUND_SEEDS.get(key, []):
        if m.getpixel((x + 1, y + 1)) != 255:
            raise SystemExit("%s: ground seed %s is not on dark ground" % (key, (x, y)))
        ImageDraw.floodfill(m, (x + 1, y + 1), 128)
    ground = _grow(np.asarray(m) == 128, crevice) & (dark == 255)
    # Merge the ground into the bright pixels and fill again: the glow ring.
    merged = np.where(ground | (np.pad(bright, 1) >= cutoff), 255, 0).astype(np.uint8)
    m = Image.fromarray(merged, "L").copy()
    ImageDraw.floodfill(m, (0, 0), 128)
    reach = ground.copy()
    depth = np.zeros(reach.shape, dtype=np.float32)  # steps in from the ground
    for step in range(1, glow + 1):
        grown = _grow(reach, 1)
        depth[grown & ~reach] = step
        reach = grown
    soft = ((np.asarray(m) == 128) & reach)[1:-1, 1:-1]
    depth = depth[1:-1, 1:-1]
    # Any alpha at or above brightness/255 keeps the look over black exact,
    # since the colour is divided by it below; more only firms up the glyph.
    glow_a = np.maximum(bright / 255.0 * GAIN, depth / ramp)
    a = np.where(soft, np.minimum(1.0, glow_a), 1.0)
    if key in DARK_FOR:
        # An overridden ground is textured, not black: clear it outright
        # rather than leave its texture as a faint haze.
        a = np.where(ground[1:-1, 1:-1], 0.0, a)
    col = np.where(soft[..., None], rgb / np.maximum(a, 1e-3)[..., None], rgb)
    out = np.dstack([np.clip(col, 0, 255), a * 255.0]).round().astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def drop_edge_junk(img: Image.Image) -> Image.Image:
    """Clear solid matter joined to the picture's edge (Cupid's smoke).

    No glyph reaches the edge, so anything solid that does is leftover
    background. The glyph's core (alpha >= EDGE_CORE, past which the smoke
    never gets) is shrunk by CREVICE so a thin bridge does not count, the
    pieces touching the frame are dropped, and alpha is kept only within
    CREVICE + 2 px of what is left. A picture with
    nothing solid at its edge is returned untouched.
    """
    rgba = np.asarray(img).copy()
    solid = rgba[..., 3] > SOLID
    if not np.concatenate([solid[0], solid[-1], solid[:, 0], solid[:, -1]]).any():
        return img
    h, w = solid.shape
    core = _shrink(rgba[..., 3] >= EDGE_CORE, CREVICE) & ~_frame(solid.shape, CREVICE)
    lab = Image.fromarray(np.where(core, 255, 0).astype(np.uint8), "L").copy()
    left = core.copy()
    keep = np.zeros_like(core)
    while left.any():
        y, x = np.unravel_index(np.argmax(left), left.shape)
        ImageDraw.floodfill(lab, (int(x), int(y)), 64)
        piece = np.asarray(lab) == 64
        lab.paste(0, mask=Image.fromarray(np.where(piece, 255, 0).astype(np.uint8), "L"))
        left &= ~piece
        ys, xs = np.nonzero(piece)
        pad = CREVICE + 1
        if ys.min() > pad and xs.min() > pad and ys.max() < h - 1 - pad and xs.max() < w - 1 - pad:
            keep |= piece
    near = _grow(keep, CREVICE + 2)
    rgba[..., 3] = np.where(near, rgba[..., 3], 0)
    return Image.fromarray(rgba, "RGBA")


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
        mask = os.path.join(SRC_DIR, "masks", key + ".png")
        if os.path.exists(mask):
            # A scene with no ground to key (clouds, rock, cloth) but a clean
            # outline: a hand-checked silhouette mask, made once (GrabCut) and
            # kept beside the painting, is its alpha.
            img = img.convert("RGB")
            img.putalpha(Image.open(mask).convert("L"))
            cut(img).save(OUT % key)
            print("%-16s %s -> masked %dx%d" % (key, img.size, SIZE, SIZE))
            continue
        if key in TILE:
            img.convert("RGB").crop(TILE[key]).resize((SIZE, SIZE), Image.LANCZOS).convert("RGBA").save(OUT % key)
            print("%-16s %s -> tile %dx%d" % (key, img.size, SIZE, SIZE))
            continue
        if key in BLANK:
            img = img.convert("RGB")
            px = np.asarray(img)
            rim = np.concatenate([px[0], px[-1], px[:, 0], px[:, -1]])
            ground = tuple(int(v) for v in np.median(rim, axis=0))
            draw = ImageDraw.Draw(img)
            for box in BLANK[key]:
                draw.rectangle((box[0], box[1], box[2] - 1, box[3] - 1), fill=ground)
        if key in BLANK_BLUE:
            px = np.asarray(img.convert("RGB")).copy()
            for x0, y0, x1, y1 in BLANK_BLUE[key]:
                box = px[y0:y1, x0:x1].astype(np.int16)
                box[box[..., 2] > box[..., 0]] = 0
                px[y0:y1, x0:x1] = box
            img = Image.fromarray(px, "RGB")
        if (img.mode in ("RGBA", "LA", "PA") or "transparency" in img.info) \
                and img.convert("RGBA").getchannel("A").getextrema()[0] < 255:
            img = drop_edge_junk(img.convert("RGBA"))
        else:
            # Flattened art: key out its ground. No junk pass here, as such
            # pictures may run to the edge on purpose (a tile, a cut-off boot).
            # An alpha channel that is opaque everywhere counts as flattened.
            img = img.convert("RGB")
            img = unflatten_flat(img) if key in FLAT else unflatten(img, key)
        cut(img).save(OUT % key)
        print("%-16s %s -> %dx%d" % (key, img.size, SIZE, SIZE))


if __name__ == "__main__":
    main()
