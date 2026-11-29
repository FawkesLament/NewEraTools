"""Convert the P2.5 soak direction PNGs to 128x128 uncompressed 32-bit TGA.

WoW FontString |T markup cannot ship a 1254px source; 128x128 is sharp at the
callout's inline display size.
"""

from __future__ import print_function

import os

from PIL import Image

SIZE = 128
FOOTER = b"\x00\x00\x00\x00\x00\x00\x00\x00TRUEVISION-XFILE.\x00"

SOURCES = (
    ("clockwise.png", "clockwise.tga"),
    ("counter-clockwise.png", "counter_clockwise.tga"),
)


def write_tga(path, image):
    width, height = image.size
    pixels = image.load()
    header = bytearray(18)
    header[2] = 2
    header[12] = width & 255
    header[13] = (width >> 8) & 255
    header[14] = height & 255
    header[15] = (height >> 8) & 255
    header[16] = 32
    header[17] = 8
    body = bytearray(width * height * 4)
    i = 0
    for y in range(height - 1, -1, -1):
        for x in range(width):
            r, g, b, a = pixels[x, y]
            body[i] = b
            body[i + 1] = g
            body[i + 2] = r
            body[i + 3] = a
            i += 4
    with open(path, "wb") as handle:
        handle.write(header)
        handle.write(body)
        handle.write(FOOTER)


def convert(src_name, dest_name):
    raw_dir = os.path.dirname(os.path.abspath(__file__))
    out_dir = os.path.normpath(os.path.join(raw_dir, ".."))
    image = Image.open(os.path.join(raw_dir, src_name)).convert("RGBA")
    resample = getattr(Image, "Resampling", Image).LANCZOS
    image = image.resize((SIZE, SIZE), resample)
    dest = os.path.join(out_dir, dest_name)
    write_tga(dest, image)
    print("wrote", dest, SIZE, "x", SIZE)


def main():
    for src_name, dest_name in SOURCES:
        convert(src_name, dest_name)


if __name__ == "__main__":
    main()
