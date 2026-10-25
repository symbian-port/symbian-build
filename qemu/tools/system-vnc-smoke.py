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
BaseRFBClient = vnc_smoke.RFBClient
RFBError = vnc_smoke.RFBError
import struct


class RFBClient(BaseRFBClient):
    def send_key(self, keysym):
        self.sock.sendall(struct.pack("!BB2xI", 4, 1, keysym))
        time.sleep(0.02)
        self.sock.sendall(struct.pack("!BB2xI", 4, 0, keysym))
        time.sleep(0.03)


def log_text(path):
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except FileNotFoundError:
        return ""


LAUNCHER_BACKGROUND = (24, 31, 44)
SELECTED_TILE = (45, 79, 112)
SCREEN_WIDTH = 640
SCREEN_HEIGHT = 480
GRID_COLUMNS = 4
TILE_WIDTH = SCREEN_WIDTH // GRID_COLUMNS


def tile_selected(client, scale, column):
    # Left margin of a first-row tile, clear of its icon and caption.
    return client.pixel((column * TILE_WIDTH + 20) * scale, 100 * scale) == SELECTED_TILE


# Each demo's first frame only counts once it shows content that broken math
# cannot produce: Deform's lens is a yellow radial gradient (qSqrt goes through
# euser's Math::Sqrt) and WeatherInfo's sun is an SVG icon. Rects are native
# pixels inside the 640x480 Avkon layout, clear of the status pane and CBA.
#
# The other checks follow the same rule. Each rect stays inside the maximized
# application's content area and clear of the Avkon panes.
def pure_black(r, g, b):
    return max(r, g, b) < 20


CONTENT_CHECKS = {
    "deform": ((12, 53, 570, 439),
               lambda r, g, b: r > 200 and g > 200 and b < 170 and r - b > 60),
    "weatherinfo": ((0, 41, 640, 439),
                    lambda r, g, b: r > 230 and 150 < g < 235 and b < 110),
    # The stroked red curve through the draggable control points.
    "pathstroke": ((12, 53, 500, 439), lambda r, g, b: r > 180 and g < 80 and b < 80),
    # The default linear gradient's saturated blue stops.
    "gradients": ((14, 55, 440, 439), lambda r, g, b: b > 200 and r < 90 and g < 170),
    # The texture-mapped blue walls of the first-person view.
    "raycasting": ((0, 41, 318, 439), lambda r, g, b: b > 120 and r < 40 and g < 40),
    # The green Qt logo and tile pixmaps, decoded from the resource file.
    "animatedtiles": ((0, 41, 574, 439), lambda r, g, b: g > 140 and r < 110 and b < 90),
    # The yellow icons on the pad, decoded and transformed in the scene.
    "padnavigator": ((0, 41, 454, 439), lambda r, g, b: r > 200 and g > 170 and b < 70),
    # The orange icons, sharp at the front and blurred around the ring.
    "blurpicker": ((4, 45, 394, 335),
                   lambda r, g, b: r > 180 and 90 < g < 180 and b < 80),
    # The board frame and QLCDNumber segments; FOLLOW_UPS starts a game.
    "tetrix": ((0, 41, 548, 409), pure_black),
    # The 3x3 grid lines; FOLLOW_UPS plays a move.
    "noughts and crosses": ((0, 41, 640, 439), pure_black),
    # HelloWorldBasic's view is a plain white clear, so FOLLOW_UPS checks
    # its Options menu instead.
    "helloworld": ((0, 41, 640, 439), lambda r, g, b: (r, g, b) == (255, 255, 255)),
    # System Info's cyan accent bars and RAM usage progress bar.
    "system info": ((10, 50, 630, 430), lambda r, g, b: b > 200 and g > 180 and r < 40),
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

# Qt sets its softkeys after the first frame; a tap before then hits an empty
# button. The label is text on the control pane (either black or light theme).
RIGHT_SOFTKEY = (580, 460)
RIGHT_SOFTKEY_LABEL = (520, 443, 638, 477)

def softkey_label_pixel(r, g, b):
    return max(r, g, b) < 20 or min(r, g, b) > 200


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
    return (client.pixel(620 * scale, 10 * scale) == LAUNCHER_BACKGROUND
            and tile_selected(client, scale, 0))


def launcher_in_front(client, scale):
    # The launcher owns the full VGA screen and its header is distinct from
    # every application's status pane.
    return client.pixel(620 * scale, 10 * scale) == LAUNCHER_BACKGROUND


def update_until(client, condition, message):
    while time.monotonic() < client.deadline:
        client.request_frame()
        client.read_update()
        if condition():
            return
        time.sleep(0.1)
    raise RFBError(message)


def app_index(diagnostics, caption):
    tile = re.search(
        r"\[SYBORGSHELL\] APP index=(\d+).*caption=.*"
        + re.escape(caption), diagnostics, re.IGNORECASE)
    if not tile:
        raise RFBError(f"launcher did not enumerate {caption!r}")
    return int(tile.group(1))


def content_check(caption):
    check = CONTENT_CHECKS.get(caption.lower())
    if check is None:
        raise RFBError(f"no content check defined for {caption!r}")
    return check


def wait_for_content(client, args, caption, marker, check, launcher_digest, since=0):
    update_until(
        client,
        lambda: (marker in log_text(args.serial_log)[since:]
                 and client.digest() != launcher_digest
                 and content_samples(client, args.scale, check) >= MIN_CONTENT_SAMPLES),
        f"{caption} did not emit {marker!r} and render its content",
    )


def exercise_options_menu(client, scale, caption, check):
    # The menu's scroll bar once killed the app because the skin has
    # no scroll bar graphics; the launcher then replaced the menu.
    tap(client, scale, LEFT_SOFTKEY)
    update_until(
        client,
        lambda: menu_text_samples(client, scale) >= MIN_CONTENT_SAMPLES,
        f"{caption} did not draw its Options menu",
    )
    tap(client, scale, MENU_THIRD_ROW)
    update_until(
        client,
        lambda: (menu_text_samples(client, scale) == 0
                 and content_samples(client, scale, check) >= MIN_CONTENT_SAMPLES),
        f"{caption} did not close its Options menu and redraw",
    )
    print(f"[PASS] {caption} opened its Options menu and ran its third item")


def save_framebuffer(client, path):
    import zlib
    import struct
    width = client.width
    height = client.height
    raw_data = bytearray()
    for y in range(height):
        raw_data.append(0)  # Filter type 0 (None)
        for x in range(width):
            r, g, b = client.pixel(x, y)
            raw_data.extend((r, g, b))
    png = b"\x89PNG\r\n\x1a\n"
    ihdr_data = struct.pack("!IIBBBBB", width, height, 8, 2, 0, 0, 0)
    ihdr_crc = zlib.crc32(b"IHDR" + ihdr_data) & 0xffffffff
    png += struct.pack("!I", len(ihdr_data)) + b"IHDR" + ihdr_data + struct.pack("!I", ihdr_crc)
    compressed = zlib.compress(bytes(raw_data), 6)
    idat_crc = zlib.crc32(b"IDAT" + compressed) & 0xffffffff
    png += struct.pack("!I", len(compressed)) + b"IDAT" + compressed + struct.pack("!I", idat_crc)
    iend_crc = zlib.crc32(b"IEND") & 0xffffffff
    png += struct.pack("!I", 0) + b"IEND" + struct.pack("!I", iend_crc)
    with open(path, "wb") as f:
        f.write(png)


def launch_by_pointer(client, args, caption, marker, launcher_digest):
    since = len(log_text(args.serial_log))
    index = app_index(log_text(args.serial_log), caption)
    move_selection(client, 1, index)
    time.sleep(0.05)
    launcher_digest = client.digest()
    client.send_key(0xFF0D)
    launched = re.compile(
        rf"\[SYBORGSHELL\] LAUNCH index={index} .* error=(-?\d+)")
    update_until(
        client,
        lambda: launched.search(log_text(args.serial_log)[since:]) is not None,
        f"launcher did not start tile {index} ({caption})",
    )
    error = int(launched.search(log_text(args.serial_log)[since:]).group(1))
    if error != 0:
        raise RFBError(f"launcher could not start {caption}: error {error}")

    check = content_check(caption)
    wait_for_content(client, args, caption, marker, check, launcher_digest, since)
    update_until(
        client,
        lambda: not launcher_in_front(client, args.scale),
        f"{caption} did not take the screen",
    )
    time.sleep(0.5)
    client.request_frame()
    client.read_update()
    print(f"[PASS] launched tile {index} ({caption}); "
          f"{marker} was observed and its content rendered")
    if getattr(args, "save_png", None):
        save_framebuffer(client, args.save_png)
    if args.options_menu:
        exercise_options_menu(client, args.scale, caption, check)


def move_selection(client, selected, index):
    # The launcher moves its selection by one tile on Left/Right and by a
    # grid row on Up/Down, and scrolls to keep it visible.
    delta = index - selected
    while delta >= 4:
        client.send_key(0xFF54)
        delta -= 4
    while delta <= -4:
        client.send_key(0xFF52)
        delta += 4
    for _ in range(abs(delta)):
        client.send_key(0xFF53 if delta > 0 else 0xFF51)


def launch_and_exit(client, args, entry, selected):
    caption, separator, marker = entry.partition("|")
    if not separator or not caption or not marker:
        raise RFBError(f"--sequence entry {entry!r} is not CAPTION|MARKER")
    client.deadline = time.monotonic() + args.timeout
    since = len(log_text(args.serial_log))
    index = app_index(log_text(args.serial_log), caption)
    check = content_check(caption)
    launcher_digest = client.digest()

    move_selection(client, selected, index)
    client.send_key(0xFF0D)  # Return launches the selected tile.
    launched = re.compile(
        rf"\[SYBORGSHELL\] LAUNCH index={index} .* error=(-?\d+)")
    update_until(
        client,
        lambda: launched.search(log_text(args.serial_log)[since:]) is not None,
        f"launcher did not start tile {index} ({caption})",
    )
    error = int(launched.search(log_text(args.serial_log)[since:]).group(1))
    if error != 0:
        raise RFBError(f"launcher could not start {caption}: error {error}")
    wait_for_content(client, args, caption, marker, check, launcher_digest, since)
    follow_up = FOLLOW_UPS.get(caption.lower())
    if follow_up:
        follow_up(client, args.scale, caption, check)

    update_until(
        client,
        lambda: content_samples(client, args.scale, (RIGHT_SOFTKEY_LABEL, softkey_label_pixel)) >= 10,
        f"{caption} did not label its right softkey")
    exiting = len(log_text(args.serial_log))
    tap(client, args.scale, RIGHT_SOFTKEY)
    update_until(
        client,
        lambda: ("[SYBORGSHELL] FOREGROUND" in log_text(args.serial_log)[exiting:]
                 and launcher_in_front(client, args.scale)),
        f"{caption} did not exit to the launcher from its right softkey",
    )
    time.sleep(0.15)
    print(f"[PASS] {caption}: launched tile {index}, observed {marker}, "
          "rendered its content and exited to the launcher")
    return index


def cancel_options_menu(client, scale, caption, check):
    tap(client, scale, LEFT_SOFTKEY)
    update_until(client, lambda: menu_text_samples(client, scale) >= MIN_CONTENT_SAMPLES,
                 f"{caption} did not draw its Options menu")
    tap(client, scale, RIGHT_SOFTKEY)  # Cancel
    update_until(client, lambda: menu_text_samples(client, scale) == 0,
                 f"{caption} did not close its Options menu on Cancel")
    print(f"[PASS] {caption} opened and cancelled its Options menu")


# Start is a NoFocus push button, so only the pointer reaches it. The falling
# piece is the first thing drawn in one of the seven piece colours.
TETRIX_START = (108, 379)
TETRIX_BOARD = (188, 48, 360, 396)
TETRIX_COLOURS = {(0xCC, 0x66, 0x66), (0x66, 0xCC, 0x66), (0x66, 0x66, 0xCC), (0xCC, 0xCC, 0x66),
                  (0xCC, 0x66, 0xCC), (0x66, 0xCC, 0xCC), (0xDA, 0xAA, 0x00)}


def start_tetrix(client, scale, caption, check):
    tap(client, scale, TETRIX_START)
    update_until(
        client,
        lambda: content_samples(client, scale, (TETRIX_BOARD,
                                                lambda r, g, b: (r, g, b) in TETRIX_COLOURS))
                >= MIN_CONTENT_SAMPLES,
        f"{caption} did not drop a piece after Start")
    print(f"[PASS] {caption} started a game")


# Grid lines are at x=213/426 and y=173/306; the mark is drawn in black inside
# the tapped cell.
NAC_CENTRE = (319, 239)
NAC_CENTRE_CELL = (223, 183, 416, 296)


def play_noughts_and_crosses(client, scale, caption, check):
    tap(client, scale, NAC_CENTRE)
    update_until(client,
                 lambda: content_samples(client, scale, (NAC_CENTRE_CELL, pure_black)) >= 20,
                 f"{caption} did not draw a mark in the tapped cell")
    print(f"[PASS] {caption} played the centre cell")


# The grey JPEG background needs Qt's qjpeg plug-in stub; without it the view
# stays white. The ring starts with the grey calculator in front, and a tap on
# the right half turns the orange system-users icon into its place.
BLURPICKER_BACKGROUND = (0, 45, 110, 435)
BLURPICKER_FRONT = (300, 280, 390, 370)
BLURPICKER_RIGHT_HALF = (500, 240)


def turn_blurpicker(client, scale, caption, check):
    update_until(
        client,
        lambda: content_samples(client, scale, (BLURPICKER_BACKGROUND,
                                                lambda r, g, b: r == g == b and r < 235))
                >= MIN_CONTENT_SAMPLES,
        f"{caption} did not draw its JPEG background")
    front = (BLURPICKER_FRONT, check[1])
    if content_samples(client, scale, front):
        raise RFBError(f"{caption} did not start with the calculator in front")
    tap(client, scale, BLURPICKER_RIGHT_HALF)
    update_until(client, lambda: content_samples(client, scale, front) >= MIN_CONTENT_SAMPLES,
                 f"{caption} did not turn its ring on a tap")
    print(f"[PASS] {caption} drew its background and turned its ring on a tap")


# Animated Tiles starts with its 64 tiles stacked in the centre (x 292-348),
# and a timer then moves them onto an ellipse. Overlapping tiles hide each
# other's logos on its left arc, so the check looks for the green logos on
# its right arc, above the buttons.
ANIMATEDTILES_ELLIPSE_RIGHT = (400, 80, 500, 276)


def wait_for_tile_ellipse(client, scale, caption, check):
    update_until(
        client,
        lambda: content_samples(client, scale, (ANIMATEDTILES_ELLIPSE_RIGHT, check[1]))
                >= MIN_CONTENT_SAMPLES,
        f"{caption} did not move its tiles onto the startup ellipse")
    print(f"[PASS] {caption} played its startup animation")


# Extra interaction for a sequence entry, run after its content check.
FOLLOW_UPS = {
    "animatedtiles": wait_for_tile_ellipse,
    "blurpicker": turn_blurpicker,
    "helloworld": cancel_options_menu,
    "tetrix": start_tetrix,
    "noughts and crosses": play_noughts_and_crosses,
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial-log", type=Path, required=True)
    parser.add_argument("--caption")
    parser.add_argument("--ready-marker")
    parser.add_argument("--launcher-only", action="store_true")
    parser.add_argument("--options-menu", action="store_true",
                        help="after launch, open Options and pick its third row")
    parser.add_argument("--sequence", action="append", default=[],
                        metavar="CAPTION|MARKER",
                        help="launch, check and exit each application in turn; "
                             "--timeout then applies to each application")
    parser.add_argument("--save-png", help="save rendered framebuffer to PNG file")
    parser.add_argument("--timeout", type=float, default=180.0)
    parser.add_argument("--scale", type=int, default=2)
    args = parser.parse_args()

    client = RFBClient("127.0.0.1", 5900, time.monotonic() + args.timeout)
    client.connect()
    try:
        update_until(
            client,
            lambda: (client.width == SCREEN_WIDTH * args.scale
                     and client.height == SCREEN_HEIGHT * args.scale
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
        if args.sequence:
            selected = 1
            for entry in args.sequence:
                selected = launch_and_exit(client, args, entry, selected)
            print(f"[PASS] {len(args.sequence)} applications launched and exited in one boot")
            return
        if not args.caption or not args.ready_marker:
            raise RFBError("--caption and --ready-marker are required for a launch")
        launch_by_pointer(client, args, args.caption, args.ready_marker, launcher_digest)
    finally:
        client.close()


if __name__ == "__main__":
    try:
        main()
    except (OSError, RFBError) as error:
        print(f"[FAIL] {error}", file=sys.stderr)
        sys.exit(1)
