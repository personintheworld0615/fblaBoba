"""Packs the HDR reflection map into an 8-bit PNG the Flutter shader can read.

Usage: python3 encode_room.py room.hdr assets/two_d/room_reflection.png
Needs Pillow and numpy. Stored value = sqrt(linear / 16); the shader undoes it.
"""

import sys

import numpy as np
from PIL import Image


def read_hdr(path):
    data = open(path, "rb").read()
    head, rest = data.split(b"\n\n", 1)
    size, body = rest.split(b"\n", 1)
    _, h, _, w = size.split()
    h, w = int(h), int(w)
    buf = np.frombuffer(body, np.uint8)
    out = np.zeros((h, w, 4), np.uint8)
    p = 0
    for y in range(h):
        assert buf[p] == 2 and buf[p + 1] == 2, "expected RLE scanlines"
        p += 4
        for c in range(4):
            x = 0
            while x < w:
                n = int(buf[p])
                if n > 128:
                    out[y, x : x + n - 128, c] = buf[p + 1]
                    x += n - 128
                    p += 2
                else:
                    out[y, x : x + n, c] = buf[p + 1 : p + 1 + n]
                    x += n
                    p += 1 + n
    scale = np.ldexp(1.0, out[..., 3].astype(int) - 136)
    return out[..., :3] * scale[..., None]


rgb = read_hdr(sys.argv[1])
print("mean", rgb.mean((0, 1)), "max", rgb.max())
packed = np.sqrt(np.clip(rgb / 16.0, 0, 1))
Image.fromarray((packed * 255 + 0.5).astype(np.uint8)).save(sys.argv[2], optimize=True)
