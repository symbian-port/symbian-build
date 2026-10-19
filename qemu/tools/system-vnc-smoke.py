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


# Each demo's first frame only counts once it shows content that broken math
# cannot produce: Deform's lens is a yellow radial gradient (qSqrt goes through
# euser's Math::Sqrt) and WeatherInfo's sun is an SVG icon. Rects are native
# pixels inside the 640x480 Avkon layout, clear of the status pane and CBA.
CONTENT_CHECKS = {
    "deform": ((12, 53, 570, 439),
               lambda r, g, b: r > 200 and g > 200 and b < 170 and r - b > 60),
    "weatherinfo": ((0, 41, 640, 439),
                    lambda r, g, b: r > 230 and 150 < g < 235 and b < 110),
}
MIN_CONTENT_SAMPLES = 40

# The skinless Options menu draws black item text over the faded application,
# which never contains pure black. Its rows are 68 px apart from y=54; the
# third (WeatherInfo's Helsinki) follows Avkon's "Active Applications" and
# "Your weather". The rect stops above a black block the menu leaves near the
# softkeys.
LEFT_SOFTKEY = (60, 460)
MENU_TEXT_RECT = (0, 41, 640, 370)
MENU_THIRD_ROW = (140, 190)


def content_samples(client, scale, check):
    (x0, y0, x1, y1), matches = check
    return sum(1 for y in range(y0, y1, 2) for x in range(x0, x1, 2)
               if matches(*client.pixel(x * scale, y * scale)))


def menu_text_samples(client, scale):
    return content_samples(client, scale,
                           (MENU_TEXT_RECT, lambda r, g, b: r == g == b == 0))


def tap(client, scale, point):
    x, y = point[0] * scale, point[1] * scale
    client.send_pointer(0, x, y)
    client.send_pointer(1, x, y)
    client.send_pointer(0, x, y)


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
    parser.add_argument("--options-menu", action="store_true",
                        help="after launch, open Options and pick its third row")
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

        check = CONTENT_CHECKS.get(args.caption.lower())
        if check is None:
            raise RFBError(f"no content check defined for {args.caption!r}")
        update_until(
            client,
            lambda: (args.ready_marker in log_text(args.serial_log)
                     and client.digest() != launcher_digest
                     and content_samples(client, args.scale, check) >= MIN_CONTENT_SAMPLES),
            f"{args.caption} did not emit {args.ready_marker!r} and render its content",
        )
        print(f"[PASS] launched tile {index} ({args.caption}); "
              f"{args.ready_marker} was observed and its content rendered")

        if args.options_menu:
            # The menu's scroll bar once killed the app because the skin has
            # no scroll bar graphics; the launcher then replaced the menu.
            tap(client, args.scale, LEFT_SOFTKEY)
            update_until(
                client,
                lambda: menu_text_samples(client, args.scale) >= MIN_CONTENT_SAMPLES,
                f"{args.caption} did not draw its Options menu",
            )
            tap(client, args.scale, MENU_THIRD_ROW)
            update_until(
                client,
                lambda: (menu_text_samples(client, args.scale) == 0
                         and content_samples(client, args.scale, check) >= MIN_CONTENT_SAMPLES),
                f"{args.caption} did not close its Options menu and redraw",
            )
            print(f"[PASS] {args.caption} opened its Options menu and ran its third item")
    finally:
        client.close()


if __name__ == "__main__":
    try:
        main()
    except (OSError, RFBError) as error:
        print(f"[FAIL] {error}", file=sys.stderr)
        sys.exit(1)
