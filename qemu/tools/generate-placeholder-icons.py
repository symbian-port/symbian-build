#!/usr/bin/env python3
"""Generate a bitmap-backed MIF/MBM pair for an S60 icon file.

The S60 icon sources (iconlist.txt plus the epoc32/s60 SVG/BMP tree) were not
part of the open source release, and the container has no bmconv, mifconv or
SVG rasterizer. AknIcon only needs every MBG identifier to resolve, so this
writes a version 2 MIF whose entries all redirect to an uncompressed MBM.
That is the layout mifconv emits for BMP sources: a non-positive offset is
the negated MBM index. Each icon is a small blank EColor64K bitmap with an
all-black (fully transparent) EGray2 mask, so icons draw nothing but
CAknIconManager and CFbsBitmap::Load succeed.
"""

import argparse
import re
import struct
import sys
from pathlib import Path


KMIF_ID_FIRST = 16384
KUID_AVKON_MULTI_ICON_FILE = 0x34232342
KMIF_FILE_VERSION = 2

# Values from graphicstools/gdi_tools/bmconv/BMCONV.H.
KWRITE_ONCE_FILE_STORE_UID = 0x10000037
KMULTI_BITMAP_FILE_IMAGE_UID = 0x10000042
KMULTI_BITMAP_FILE_IMAGE_CHECKSUM = 1194943545
SEPOC_BITMAP_HEADER_SIZE = 40
EMONOCHROME_BITMAP = 0
ECOLOR_BITMAP = 1
TWIPS_PER_PIXEL = 15


def mbg_slots(path):
    values = [int(v) for v in re.findall(r"=\s*(\d+)\s*,?", path.read_text(errors="replace"))]
    if not values or min(values) != KMIF_ID_FIRST:
        raise ValueError(f"{path}: expected MIF identifiers starting at {KMIF_ID_FIRST}")
    count = max(values) - KMIF_ID_FIRST + 1
    # mifconv allocates an icon/mask pair per source even without a mask.
    return count + (count & 1)


def line_bytes(width, bits_per_pixel):
    pixels_per_word = 32 // bits_per_pixel
    return (width + pixels_per_word - 1) // pixels_per_word * 4


def epoc_bitmap(width, height, bits_per_pixel, color):
    num_bytes = line_bytes(width, bits_per_pixel) * height
    # Monochrome masks used with BitBltMasked(..., ETrue) invert 1 (white) to 0
    # (transparent). All-1 bytes make the placeholder mask fully transparent.
    fill = b"\xff" if color == EMONOCHROME_BITMAP else b"\x00"
    data = fill * num_bytes
    header = struct.pack(
        "<10i", SEPOC_BITMAP_HEADER_SIZE + len(data), SEPOC_BITMAP_HEADER_SIZE,
        width, height, width * TWIPS_PER_PIXEL, height * TWIPS_PER_PIXEL,
        bits_per_pixel, color, 0, 0)
    return header + data


def write_mbm(path, count, size):
    icon = epoc_bitmap(size, size, 16, ECOLOR_BITMAP)
    mask = epoc_bitmap(size, size, 1, EMONOCHROME_BITMAP)
    bitmaps = [icon if index % 2 == 0 else mask for index in range(count)]
    offsets = []
    position = 20
    for bitmap in bitmaps:
        offsets.append(position)
        position += len(bitmap)
    with path.open("wb") as out:
        out.write(struct.pack("<5I", KWRITE_ONCE_FILE_STORE_UID,
                              KMULTI_BITMAP_FILE_IMAGE_UID, 0,
                              KMULTI_BITMAP_FILE_IMAGE_CHECKSUM, position))
        for bitmap in bitmaps:
            out.write(bitmap)
        out.write(struct.pack("<I", count))
        out.write(struct.pack(f"<{count}I", *offsets))


def write_mif(path, count):
    with path.open("wb") as out:
        out.write(struct.pack("<4i", KUID_AVKON_MULTI_ICON_FILE,
                              KMIF_FILE_VERSION, 16, count))
        for index in range(count):
            out.write(struct.pack("<2i", -index, 0))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mbg", type=Path, help="generated MBG header listing the icon IDs")
    parser.add_argument("output", type=Path, help="target path without extension")
    parser.add_argument("--size", type=int, default=16, help="placeholder size in pixels")
    args = parser.parse_args()

    try:
        count = mbg_slots(args.mbg)
    except (OSError, ValueError) as error:
        print(f"[!] {error}", file=sys.stderr)
        return 1
    args.output.parent.mkdir(parents=True, exist_ok=True)
    write_mbm(args.output.with_suffix(".mbm"), count, args.size)
    write_mif(args.output.with_suffix(".mif"), count)
    print(f"[+] {args.output.name}: {count} placeholder icon slots")
    return 0


if __name__ == "__main__":
    sys.exit(main())
