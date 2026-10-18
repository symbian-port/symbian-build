#!/usr/bin/env python3
"""Exercise one syborgshell tile through RFB and verify its serial marker."""

import argparse
import importlib.util
import re
import sys
import time
from pathlib import Path


HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("vnc_smoke", HERE / "vnc-smoke.py")
vnc_smoke = importlib.util.module_from_spec(spec)
spec.loader.exec_module(vnc_smoke)
RFBClient = vnc_smoke.RFBClient
RFBError = vnc_smoke.RFBError


def log_text(path):
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except FileNotFoundError:
        return ""


LAUNCHER_BACKGROUND = (24, 31, 44)
SELECTED_TILE = (45, 79, 112)


def tile_selected(client, scale, column):
    # Left margin of a first-row tile, clear of its icon and caption.
    return client.pixel((column * 192 + 20) * scale, 100 * scale) == SELECTED_TILE


def launcher_on_screen(client, scale):
    # The header's right edge is launcher background; SplashScreen, which
    # covers it until released, is white there.
    return (client.pixel(740 * scale, 10 * scale) == LAUNCHER_BACKGROUND
            and tile_selected(client, scale, 0))


def update_until(client, condition, message):
    while time.monotonic() < client.deadline:
        client.request_frame()
        client.read_update()
        if condition():
            return
        time.sleep(0.1)
    raise RFBError(message)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial-log", type=Path, required=True)
    parser.add_argument("--caption")
    parser.add_argument("--ready-marker")
    parser.add_argument("--launcher-only", action="store_true")
    parser.add_argument("--timeout", type=float, default=180.0)
    parser.add_argument("--scale", type=int, default=2)
    args = parser.parse_args()

    client = RFBClient("127.0.0.1", 5900, time.monotonic() + args.timeout)
    client.connect()
    try:
        update_until(
            client,
            lambda: (client.width == 768 * args.scale
                     and client.height == 640 * args.scale
                     and client.has_visible_content()
                     and launcher_on_screen(client, args.scale)
                     and "[SYBORGSHELL] READY" in log_text(args.serial_log)),
            "launcher did not reach its rendered READY state",
        )

        launcher_digest = client.digest()
        client.send_key(0xFF53)  # Right arrow; proves keyboard focus/input.
        update_until(client, lambda: tile_selected(client, args.scale, 1),
                     "launcher did not move its selection on Right arrow")

        if args.launcher_only:
            print("[PASS] launcher rendered and accepted keyboard input")
            return
        if not args.caption or not args.ready_marker:
            raise RFBError("--caption and --ready-marker are required for a launch")

        diagnostics = log_text(args.serial_log)
        tile = re.search(
            r"\[SYBORGSHELL\] APP index=(\d+).*caption=.*"
            + re.escape(args.caption), diagnostics, re.IGNORECASE)
        if not tile:
            raise RFBError(f"launcher did not enumerate {args.caption!r}")
        index = int(tile.group(1))
        column, row = index % 4, index // 4
        client.send_key(0xFF51)  # Return selection to the first tile.
        for _ in range(row):
            client.send_key(0xFF54)  # Scroll one grid row with Down.
        first_row = max(0, row - 4 + 1)
        visible_row = row - first_row
        x = int((column * (768 / 4) + (768 / 8)) * args.scale)
        y = int((54 + visible_row * 142 + 71) * args.scale)
        client.send_pointer(0, x, y)
        client.send_pointer(1, x, y)
        client.send_pointer(0, x, y)

        update_until(
            client,
            lambda: (args.ready_marker in log_text(args.serial_log)
                     and client.digest() != launcher_digest),
            f"{args.caption} did not emit {args.ready_marker!r} and render",
        )
        print(f"[PASS] launched tile {index} ({args.caption}); "
              f"framebuffer changed and {args.ready_marker} was observed")
    finally:
        client.close()


if __name__ == "__main__":
    try:
        main()
    except (OSError, RFBError) as error:
        print(f"[FAIL] {error}", file=sys.stderr)
        sys.exit(1)
