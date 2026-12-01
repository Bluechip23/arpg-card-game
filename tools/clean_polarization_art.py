#!/usr/bin/env python3
"""Polarization's painting came with a glowing "-" on the man and "+" on the
orc; the designer asked for both gone (2026-12-01). Each is covered with a
round patch of the paint beside it, Poisson-blended in (OpenCV).
Run once on the designer's original:
  python3 tools/clean_polarization_art.py original.webp out.png 308,275 1454,252
(the two pairs are where each patch is taken from). The cleaned painting is
what assets/sprites/paintings/card_art_polarization.webp holds.
"""
import sys, cv2, numpy as np
from PIL import Image
src_path, out_path = sys.argv[1], sys.argv[2]
im = np.array(Image.open(src_path).convert("RGB"))[:, :, ::-1].copy()
R = 52
def clone(img, centre, source):
    # A round patch of the paint beside the sign, Poisson-blended over it.
    cx, cy = centre; sx, sy = source
    patch = img[sy - R - 2:sy + R + 3, sx - R - 2:sx + R + 3].copy()
    mask = np.zeros(patch.shape[:2], np.uint8)
    cv2.circle(mask, (R + 2, R + 2), R, 255, -1)
    return cv2.seamlessClone(patch, img, mask, (cx, cy), cv2.NORMAL_CLONE)
src = im.copy()
out = clone(im, (258, 347), tuple(int(v) for v in sys.argv[3].split(",")))
patch_src = src  # sources are read from the untouched painting
cx, cy = 1479, 335; sx, sy = (int(v) for v in sys.argv[4].split(","))
patch = src[sy - R - 2:sy + R + 3, sx - R - 2:sx + R + 3].copy()
mask = np.zeros(patch.shape[:2], np.uint8); cv2.circle(mask, (R + 2, R + 2), R, 255, -1)
out = cv2.seamlessClone(patch, out, mask, (cx, cy), cv2.NORMAL_CLONE)
Image.fromarray(out[:, :, ::-1]).save(out_path, quality=95)
rgb = out[:, :, ::-1]
a = Image.fromarray(rgb[197:497, 108:408]).resize((600, 600)); b = Image.fromarray(rgb[185:485, 1329:1629]).resize((600, 600))
s = Image.new("RGB", (1200, 600)); s.paste(a, (0, 0)); s.paste(b, (600, 0)); s.save(out_path + ".check.png")
