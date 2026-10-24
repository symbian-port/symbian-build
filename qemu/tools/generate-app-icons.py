#!/usr/bin/env python3
"""Generate 64x64 Epoc MBM icon files for each application.

Pure-Python implementation with zero external dependencies (no PIL required)
so that it can run directly inside the Symbian build container.
"""

import argparse
import math
import struct
import sys
from pathlib import Path


KWRITE_ONCE_FILE_STORE_UID = 0x10000037
KMULTI_BITMAP_FILE_IMAGE_UID = 0x10000042
KMULTI_BITMAP_FILE_IMAGE_CHECKSUM = 1194943545
SEPOC_BITMAP_HEADER_SIZE = 40
EMONOCHROME_BITMAP = 0
ECOLOR_BITMAP = 1
TWIPS_PER_PIXEL = 15

KUID_AVKON_MULTI_ICON_FILE = 0x34232342
KMIF_FILE_VERSION = 2


class Canvas:
    """A minimal 64x64 RGBA canvas with geometric primitives."""

    def __init__(self, w=64, h=64):
        self.w = w
        self.h = h
        self.pixels = [[0, 0, 0, 0] for _ in range(w * h)]

    def set_pixel(self, x, y, r, g, b, a=255):
        if 0 <= x < self.w and 0 <= y < self.h:
            idx = y * self.w + x
            if a >= 255:
                self.pixels[idx] = [r, g, b, 255]
            elif a > 0:
                dst = self.pixels[idx]
                da = dst[3] / 255.0
                sa = a / 255.0
                out_a = sa + da * (1.0 - sa)
                if out_a > 0:
                    out_r = int((r * sa + dst[0] * da * (1.0 - sa)) / out_a)
                    out_g = int((g * sa + dst[1] * da * (1.0 - sa)) / out_a)
                    out_b = int((b * sa + dst[2] * da * (1.0 - sa)) / out_a)
                    self.pixels[idx] = [min(255, out_r), min(255, out_g), min(255, out_b), int(out_a * 255)]

    def fill_rect(self, x0, y0, x1, y1, r, g, b, a=255):
        for y in range(max(0, y0), min(self.h, y1 + 1)):
            for x in range(max(0, x0), min(self.w, x1 + 1)):
                self.set_pixel(x, y, r, g, b, a)

    def draw_rect(self, x0, y0, x1, y1, r, g, b, a=255, width=1):
        self.fill_rect(x0, y0, x1, y0 + width - 1, r, g, b, a)
        self.fill_rect(x0, y1 - width + 1, x1, y1, r, g, b, a)
        self.fill_rect(x0, y0, x0 + width - 1, y1, r, g, b, a)
        self.fill_rect(x1 - width + 1, y0, x1, y1, r, g, b, a)

    def fill_rounded_rect(self, x0, y0, x1, y1, radius, r, g, b, a=255):
        for y in range(max(0, y0), min(self.h, y1 + 1)):
            for x in range(max(0, x0), min(self.w, x1 + 1)):
                dx = 0
                if x < x0 + radius:
                    dx = x0 + radius - x
                elif x > x1 - radius:
                    dx = x - (x1 - radius)
                dy = 0
                if y < y0 + radius:
                    dy = y0 + radius - y
                elif y > y1 - radius:
                    dy = y - (y1 - radius)
                if dx * dx + dy * dy <= radius * radius:
                    self.set_pixel(x, y, r, g, b, a)

    def draw_rounded_rect(self, x0, y0, x1, y1, radius, r, g, b, a=255, width=1):
        for y in range(max(0, y0), min(self.h, y1 + 1)):
            for x in range(max(0, x0), min(self.w, x1 + 1)):
                dx = 0
                if x < x0 + radius:
                    dx = x0 + radius - x
                elif x > x1 - radius:
                    dx = x - (x1 - radius)
                dy = 0
                if y < y0 + radius:
                    dy = y0 + radius - y
                elif y > y1 - radius:
                    dy = y - (y1 - radius)
                dist_sq = dx * dx + dy * dy
                if (radius - width) * (radius - width) <= dist_sq <= radius * radius:
                    self.set_pixel(x, y, r, g, b, a)
                elif dx == 0 and (y0 <= y < y0 + width or y1 - width < y <= y1):
                    self.set_pixel(x, y, r, g, b, a)
                elif dy == 0 and (x0 <= x < x0 + width or x1 - width < x <= x1):
                    self.set_pixel(x, y, r, g, b, a)

    def fill_circle(self, cx, cy, radius, r, g, b, a=255):
        for y in range(max(0, cy - radius), min(self.h, cy + radius + 1)):
            for x in range(max(0, cx - radius), min(self.w, cx + radius + 1)):
                if (x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2:
                    self.set_pixel(x, y, r, g, b, a)

    def draw_circle(self, cx, cy, radius, r, g, b, a=255, width=1):
        r_in = max(0, radius - width)
        for y in range(max(0, cy - radius), min(self.h, cy + radius + 1)):
            for x in range(max(0, cx - radius), min(self.w, cx + radius + 1)):
                d2 = (x - cx) ** 2 + (y - cy) ** 2
                if r_in ** 2 <= d2 <= radius ** 2:
                    self.set_pixel(x, y, r, g, b, a)

    def draw_line(self, x0, y0, x1, y1, r, g, b, a=255, width=1):
        dx = x1 - x0
        dy = y1 - y0
        len_sq = dx * dx + dy * dy
        half_w = width / 2.0
        min_x = max(0, int(min(x0, x1) - half_w - 1))
        max_x = min(self.w, int(max(x0, x1) + half_w + 2))
        min_y = max(0, int(min(y0, y1) - half_w - 1))
        max_y = min(self.h, int(max(y0, y1) + half_w + 2))
        for y in range(min_y, max_y):
            for x in range(min_x, max_x):
                if len_sq == 0:
                    d = math.hypot(x - x0, y - y0)
                else:
                    t = max(0.0, min(1.0, ((x - x0) * dx + (y - y0) * dy) / len_sq))
                    px = x0 + t * dx
                    py = y0 + t * dy
                    d = math.hypot(x - px, y - py)
                if d <= half_w:
                    self.set_pixel(x, y, r, g, b, a)

    def fill_polygon(self, points, r, g, b, a=255):
        min_y = max(0, min(int(p[1]) for p in points))
        max_y = min(self.h - 1, max(int(p[1]) for p in points))
        n = len(points)
        for y in range(min_y, max_y + 1):
            nodes = []
            j = n - 1
            for i in range(n):
                p1 = points[i]
                p2 = points[j]
                if (p1[1] < y <= p2[1]) or (p2[1] < y <= p1[1]):
                    x = p1[0] + (y - p1[1]) / (p2[1] - p1[1]) * (p2[0] - p1[0])
                    nodes.append(x)
                j = i
            nodes.sort()
            for k in range(0, len(nodes) - 1, 2):
                x_start = max(0, int(math.ceil(nodes[k])))
                x_end = min(self.w - 1, int(math.floor(nodes[k + 1])))
                for x in range(x_start, x_end + 1):
                    self.set_pixel(x, y, r, g, b, a)


def make_mbm_bytes(canvas, slots=2):
    """Encode Canvas as an Epoc MBM file with EColor64K bitmap and EGray2 mask."""
    w, h = canvas.w, canvas.h

    # 1. Color bitmap (EColor64K, 16bpp little endian RGB 5-6-5)
    color_bytes = bytearray()
    for y in range(h):
        for x in range(w):
            r, g, b, _ = canvas.pixels[y * w + x]
            val = (r >> 3) | ((g >> 2) << 5) | ((b >> 3) << 11)
            color_bytes.extend(struct.pack("<H", val))

    header_color = struct.pack(
        "<10i",
        SEPOC_BITMAP_HEADER_SIZE + len(color_bytes),
        SEPOC_BITMAP_HEADER_SIZE,
        w, h,
        w * TWIPS_PER_PIXEL, h * TWIPS_PER_PIXEL,
        16, ECOLOR_BITMAP, 0, 0
    )
    bmp_color = header_color + bytes(color_bytes)

    # 2. Mask bitmap (EGray2, 1bpp monochrome)
    # For BitBltMasked(..., ETrue): 0 is opaque (visible), 1 is transparent
    mask_bytes = bytearray()
    for y in range(h):
        for byte_idx in range(w // 8):
            b_val = 0
            for bit in range(8):
                x = byte_idx * 8 + bit
                a = canvas.pixels[y * w + x][3]
                if a <= 128:
                    b_val |= (1 << bit)
            mask_bytes.append(b_val)

    header_mask = struct.pack(
        "<10i",
        SEPOC_BITMAP_HEADER_SIZE + len(mask_bytes),
        SEPOC_BITMAP_HEADER_SIZE,
        w, h,
        w * TWIPS_PER_PIXEL, h * TWIPS_PER_PIXEL,
        1, EMONOCHROME_BITMAP, 0, 0
    )
    bmp_mask = header_mask + bytes(mask_bytes)

    bitmaps = [bmp_color, bmp_mask]
    if slots == 4:
        bitmaps.extend([bmp_color, bmp_mask])

    offsets = []
    pos = 20
    for bmp in bitmaps:
        offsets.append(pos)
        pos += len(bmp)

    mbm = bytearray()
    mbm.extend(struct.pack(
        "<5I",
        KWRITE_ONCE_FILE_STORE_UID,
        KMULTI_BITMAP_FILE_IMAGE_UID,
        0,
        KMULTI_BITMAP_FILE_IMAGE_CHECKSUM,
        pos
    ))
    for bmp in bitmaps:
        mbm.extend(bmp)
    mbm.extend(struct.pack("<I", len(bitmaps)))
    mbm.extend(struct.pack(f"<{len(bitmaps)}I", *offsets))
    return bytes(mbm)


def make_mif_bytes(count=2):
    """Write an S60 version 2 MIF redirecting slots to the MBM file."""
    mif = bytearray()
    mif.extend(struct.pack("<4i", KUID_AVKON_MULTI_ICON_FILE, KMIF_FILE_VERSION, 16, count))
    for index in range(count):
        mif.extend(struct.pack("<2i", -index, 0))
    return bytes(mif)


def base_badge(r_bg, g_bg, b_bg, r_bd, g_bd, b_bd):
    c = Canvas(64, 64)
    c.fill_rounded_rect(3, 3, 60, 60, 12, r_bg, g_bg, b_bg)
    c.draw_rounded_rect(3, 3, 60, 60, 12, r_bd, g_bd, b_bd, width=2)
    c.draw_line(10, 5, 54, 5, 255, 255, 255, a=100, width=1)
    return c


def create_all_icons():
    """Build all 11 application icons."""
    icons = {}

    # 1. animatedtiles (Emerald green badge, 4 3D isometric colorful tiles)
    c = base_badge(27, 94, 32, 76, 175, 80)
    def iso_tile(cx, cy, w, h, top_rgb, side_rgb):
        top = [(cx, cy - h // 2), (cx + w // 2, cy), (cx, cy + h // 2), (cx - w // 2, cy)]
        c.fill_polygon(top, *top_rgb)
        left = [(cx - w // 2, cy), (cx, cy + h // 2), (cx, cy + h // 2 + 4), (cx - w // 2, cy + 4)]
        c.fill_polygon(left, *side_rgb)
        right = [(cx, cy + h // 2), (cx + w // 2, cy), (cx + w // 2, cy + 4), (cx, cy + h // 2 + 4)]
        c.fill_polygon(right, *side_rgb)

    iso_tile(32, 18, 18, 10, (118, 255, 3), (56, 142, 60))
    iso_tile(21, 30, 18, 10, (0, 229, 255), (0, 151, 167))
    iso_tile(43, 30, 18, 10, (255, 214, 0), (245, 127, 23))
    iso_tile(32, 42, 18, 10, (255, 109, 0), (230, 81, 0))
    icons["animatedtiles"] = c

    # 2. blurpicker (Deep purple badge, glowing concentric blur aperture rings)
    c = base_badge(49, 27, 146, 126, 87, 194)
    c.draw_circle(32, 32, 23, 255, 171, 64, width=3)
    c.fill_circle(32, 32, 18, 101, 31, 255)
    c.draw_circle(32, 32, 18, 255, 215, 64, width=2)
    c.fill_circle(32, 32, 11, 255, 145, 0)
    c.fill_circle(32, 32, 5, 255, 255, 255)
    c.draw_line(32, 14, 32, 50, 255, 255, 255, a=180, width=1)
    c.draw_line(14, 32, 50, 32, 255, 255, 255, a=180, width=1)
    icons["blurpicker"] = c

    # 3. deform (Royal blue badge, magnifier warping yellow grid lens)
    c = base_badge(13, 71, 161, 66, 165, 245)
    for x in range(12, 54, 8):
        c.draw_line(x, 10, x, 54, 21, 101, 192, width=1)
    for y in range(12, 54, 8):
        c.draw_line(10, y, 54, y, 21, 101, 192, width=1)
    c.fill_circle(28, 28, 16, 255, 214, 0)
    c.fill_circle(28, 28, 13, 255, 171, 0)
    c.draw_circle(28, 28, 16, 236, 239, 241, width=3)
    c.draw_circle(28, 20, 10, 13, 71, 161, width=2)
    c.draw_line(39, 39, 53, 53, 236, 239, 241, width=5)
    icons["deform"] = c

    # 4. gradients (Graphite badge, color spectrum bars & slider knobs)
    c = base_badge(33, 33, 33, 120, 144, 156)
    spectrum = [
        (244, 67, 54), (255, 152, 0), (255, 235, 59),
        (76, 175, 80), (0, 188, 212), (33, 150, 243), (156, 39, 176)
    ]
    for i, col in enumerate(spectrum):
        c.fill_rounded_rect(10 + i * 7, 13, 15 + i * 7, 43, 2, *col)
    c.draw_line(9, 49, 55, 49, 144, 164, 174, width=2)
    c.fill_circle(20, 49, 4, 255, 255, 255)
    c.draw_circle(20, 49, 4, 55, 71, 79, width=1)
    c.fill_circle(44, 49, 4, 255, 255, 255)
    c.draw_circle(44, 49, 4, 55, 71, 79, width=1)
    icons["gradients"] = c

    # 5. helloworldbasic (Azure blue badge, Earth globe with continents & star)
    c = base_badge(2, 119, 189, 79, 195, 247)
    c.fill_circle(32, 32, 20, 2, 136, 209)
    c.draw_circle(32, 32, 20, 179, 229, 252, width=2)
    c.fill_circle(24, 27, 7, 76, 175, 80)
    c.fill_circle(39, 24, 6, 76, 175, 80)
    c.fill_circle(33, 39, 8, 76, 175, 80)
    c.draw_line(12, 32, 52, 32, 225, 245, 254, width=1)
    c.draw_circle(32, 32, 13, 225, 245, 254, width=1)
    c.draw_line(47, 14, 53, 14, 255, 214, 0, width=2)
    c.draw_line(50, 11, 50, 17, 255, 214, 0, width=2)
    icons["helloworldbasic"] = c

    # 6. nac (Slate badge, 3x3 grid with red X, cyan O, gold X)
    c = base_badge(38, 50, 56, 120, 144, 156)
    c.draw_line(24, 11, 24, 53, 207, 216, 220, width=2)
    c.draw_line(40, 11, 40, 53, 207, 216, 220, width=2)
    c.draw_line(11, 24, 53, 24, 207, 216, 220, width=2)
    c.draw_line(11, 40, 53, 40, 207, 216, 220, width=2)
    c.draw_line(14, 14, 21, 21, 255, 23, 68, width=2)
    c.draw_line(14, 21, 21, 14, 255, 23, 68, width=2)
    c.draw_circle(32, 32, 5, 0, 229, 255, width=2)
    c.draw_line(43, 43, 50, 50, 255, 214, 0, width=2)
    c.draw_line(43, 50, 50, 43, 255, 214, 0, width=2)
    icons["nac"] = c

    # 7. padnavigator (Console grey badge, gaming D-pad with yellow arrows)
    c = base_badge(33, 33, 33, 97, 97, 97)
    c.fill_rect(26, 12, 38, 52, 66, 66, 66)
    c.fill_rect(12, 26, 52, 38, 66, 66, 66)
    c.draw_rect(26, 12, 38, 52, 117, 117, 117, width=1)
    c.draw_rect(12, 26, 52, 38, 117, 117, 117, width=1)
    c.fill_circle(32, 32, 5, 48, 48, 48)
    c.fill_polygon([(32, 15), (28, 22), (36, 22)], 255, 214, 0)
    c.fill_polygon([(32, 49), (28, 42), (36, 42)], 255, 214, 0)
    c.fill_polygon([(15, 32), (22, 28), (22, 36)], 255, 214, 0)
    c.fill_polygon([(49, 32), (42, 28), (42, 36)], 255, 214, 0)
    icons["padnavigator"] = c

    # 8. pathstroke (Teal badge, red cubic curve, cyan control points, pen nib)
    c = base_badge(0, 77, 64, 38, 166, 154)
    p0 = (12, 44)
    p1 = (20, 18)
    p2 = (44, 52)
    p3 = (50, 15)
    prev = p0
    for step in range(1, 21):
        t = step / 20.0
        bx = (1 - t)**3 * p0[0] + 3 * (1 - t)**2 * t * p1[0] + 3 * (1 - t) * t**2 * p2[0] + t**3 * p3[0]
        by = (1 - t)**3 * p0[1] + 3 * (1 - t)**2 * t * p1[1] + 3 * (1 - t) * t**2 * p2[1] + t**3 * p3[1]
        c.draw_line(int(prev[0]), int(prev[1]), int(bx), int(by), 255, 61, 0, width=3)
        prev = (bx, by)
    c.draw_line(12, 44, 20, 18, 128, 203, 196, width=1)
    c.draw_line(50, 15, 44, 52, 128, 203, 196, width=1)
    c.fill_circle(20, 18, 3, 0, 229, 255)
    c.fill_circle(44, 52, 3, 0, 229, 255)
    c.fill_polygon([(48, 18), (56, 8), (59, 11), (52, 21)], 255, 160, 0)
    icons["pathstroke"] = c

    # 9. raycasting (Dungeon brick badge, 3D perspective walls & horizon doorway)
    c = base_badge(62, 39, 35, 141, 110, 99)
    c.fill_polygon([(8, 8), (25, 22), (25, 42), (8, 56)], 21, 101, 192)
    c.fill_polygon([(56, 8), (39, 22), (39, 42), (56, 56)], 25, 118, 210)
    c.fill_rect(25, 22, 39, 42, 0, 229, 255)
    for x in range(12, 54, 8):
        c.draw_line(x, 56, 32, 42, 78, 52, 46, width=1)
    icons["raycasting"] = c

    # 10. tetrix (Midnight indigo badge, colorful falling tetromino blocks)
    c = base_badge(26, 35, 126, 92, 107, 192)
    def block(bx, by, rgb):
        c.fill_rounded_rect(bx, by, bx + 9, by + 9, 2, *rgb)
        c.draw_rounded_rect(bx, by, bx + 9, by + 9, 2, 255, 255, 255, width=1)

    block(12, 16, (0, 229, 255))
    block(12, 26, (0, 229, 255))
    block(12, 36, (0, 229, 255))
    block(23, 26, (255, 234, 0))
    block(33, 26, (255, 234, 0))
    block(23, 36, (255, 234, 0))
    block(33, 36, (255, 234, 0))
    block(44, 26, (224, 64, 251))
    block(44, 36, (224, 64, 251))
    block(44, 46, (224, 64, 251))
    block(33, 46, (255, 61, 0))
    icons["tetrix"] = c

    # 11. weatherinfo (Sky blue badge, radiant golden sun & white cloud)
    c = base_badge(2, 136, 209, 129, 212, 250)
    c.fill_circle(36, 22, 10, 255, 214, 0)
    c.draw_circle(36, 22, 10, 255, 160, 0, width=1)
    for angle in range(0, 360, 45):
        rad = math.radians(angle)
        x1 = 36 + int(12 * math.cos(rad))
        y1 = 22 + int(12 * math.sin(rad))
        x2 = 36 + int(16 * math.cos(rad))
        y2 = 22 + int(16 * math.sin(rad))
        c.draw_line(x1, y1, x2, y2, 255, 193, 7, width=2)
    c.fill_circle(20, 38, 8, 255, 255, 255)
    c.fill_circle(28, 33, 10, 255, 255, 255)
    c.fill_circle(39, 35, 9, 255, 255, 255)
    c.fill_rect(20, 37, 43, 46, 255, 255, 255)
    c.fill_rounded_rect(20, 43, 43, 46, 2, 207, 216, 220)
    icons["weatherinfo"] = c

    # 12. systeminfo (Deep steel/cyan badge, microchip with pins & telemetry bars)
    c = base_badge(190, 95, 20, 255, 195, 60)
    # IC pins on all 4 sides
    for offset in (21, 28, 35, 42):
        c.fill_rect(offset, 11, offset + 2, 16, 80, 215, 255)
        c.fill_rect(offset, 47, offset + 2, 52, 80, 215, 255)
        c.fill_rect(11, offset, 16, offset + 2, 80, 215, 255)
        c.fill_rect(47, offset, 52, offset + 2, 80, 215, 255)
    # Chip package
    c.fill_rounded_rect(16, 16, 47, 47, 5, 90, 45, 15)
    c.draw_rounded_rect(16, 16, 47, 47, 5, 255, 220, 80, width=2)
    # Telemetry bars inside die
    c.fill_rect(22, 23, 38, 26, 255, 229, 0)
    c.fill_rect(22, 30, 42, 33, 60, 240, 80)
    c.fill_rect(22, 37, 33, 40, 40, 196, 255)
    icons["systeminfo"] = c

    return icons


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dest", type=Path, default=Path("/epoc32/data/z/resource/apps"),
                        help="Target directory for MBM and MIF icon files")
    args = parser.parse_args()

    icons = create_all_icons()
    args.dest.mkdir(parents=True, exist_ok=True)

    aliases = {
        "helloworldbasic": ["helloworldbasic", "helloworldbasic_aif", "helloworld"],
        "nac": ["nac", "nac_aif", "noughtsandcrosses"],
    }

    count = 0
    for name, canvas in icons.items():
        mbm_bytes_2 = make_mbm_bytes(canvas, slots=2)
        mbm_bytes_4 = make_mbm_bytes(canvas, slots=4)
        targets = aliases.get(name, [name])
        for target in targets:
            if target.endswith("_aif"):
                mbm_path = args.dest / f"{target}.mbm"
                mbm_path.write_bytes(mbm_bytes_4)
                mif_path = args.dest / f"{target}.mif"
                mif_path.write_bytes(make_mif_bytes(4))
            else:
                mbm_path = args.dest / f"{target}.mbm"
                mbm_path.write_bytes(mbm_bytes_2)
            count += 1

    print(f"[+] Successfully generated {count} MBM/MIF icon files in {args.dest}")


if __name__ == "__main__":
    sys.exit(main())
