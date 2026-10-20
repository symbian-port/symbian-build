#!/usr/bin/env python3
"""Dependency-free RFB client used by the Syborg GUI smoke test."""

import argparse
import hashlib
import select
import socket
import struct
import sys
import time


class RFBError(RuntimeError):
    pass


class RFBClient:
    def __init__(self, host, port, deadline):
        self.host = host
        self.port = port
        self.deadline = deadline
        self.sock = None
        self.width = 0
        self.height = 0
        self.bytes_per_pixel = 0
        self.name = ""
        self.framebuffer = bytearray()
        self.last_update_time = None

    def _remaining(self):
        remaining = self.deadline - time.monotonic()
        if remaining <= 0:
            raise RFBError("timed out waiting for the VNC server")
        return remaining

    def _read_exact(self, size):
        data = bytearray()
        while len(data) < size:
            self.sock.settimeout(min(2.0, self._remaining()))
            try:
                chunk = self.sock.recv(size - len(data))
            except socket.timeout:
                continue
            if not chunk:
                raise RFBError("VNC server closed the connection")
            data.extend(chunk)
        return bytes(data)

    def connect(self):
        last_error = None
        while self.sock is None:
            self._remaining()
            try:
                self.sock = socket.create_connection(
                    (self.host, self.port), timeout=min(1.0, self._remaining())
                )
                # Requests and input events are tiny; don't let Nagle hold them.
                self.sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            except OSError as error:
                last_error = error
                time.sleep(0.1)
        try:
            self._handshake()
        except Exception:
            self.sock.close()
            self.sock = None
            raise
        if last_error:
            print(f"VNC became available after: {last_error}")

    def _handshake(self):
        version = self._read_exact(12)
        if not version.startswith(b"RFB 003."):
            raise RFBError(f"unexpected RFB version: {version!r}")
        self.sock.sendall(b"RFB 003.008\n")

        count = self._read_exact(1)[0]
        if count == 0:
            reason_length = struct.unpack("!I", self._read_exact(4))[0]
            reason = self._read_exact(reason_length).decode("utf-8", "replace")
            raise RFBError(f"VNC security negotiation failed: {reason}")
        security_types = self._read_exact(count)
        if 1 not in security_types:
            raise RFBError("VNC server does not offer unauthenticated local access")
        self.sock.sendall(b"\x01")
        security_result = struct.unpack("!I", self._read_exact(4))[0]
        if security_result != 0:
            raise RFBError(f"VNC security result was {security_result}")

        self.sock.sendall(b"\x01")  # Shared ClientInit.
        server_init = self._read_exact(24)
        self.width, self.height = struct.unpack("!HH", server_init[:4])
        bits_per_pixel = server_init[4]
        if bits_per_pixel not in (8, 16, 32):
            raise RFBError(f"unsupported pixel depth: {bits_per_pixel} bpp")
        self.bytes_per_pixel = bits_per_pixel // 8
        (self.big_endian, self.red_max, self.green_max, self.blue_max,
         self.red_shift, self.green_shift, self.blue_shift) = struct.unpack(
            "!xxBxHHHBBB", server_init[4:17])
        name_length = struct.unpack("!I", server_init[20:24])[0]
        self.name = self._read_exact(name_length).decode("utf-8", "replace")
        self._resize(self.width, self.height)

        # Request only raw rectangles plus the standard DesktopSize pseudo-encoding.
        self.sock.sendall(struct.pack("!BBHii", 2, 0, 2, 0, -223))

    def _resize(self, width, height):
        self.width = width
        self.height = height
        self.framebuffer = bytearray(width * height * self.bytes_per_pixel)

    def request_frame(self, incremental=False):
        self.sock.sendall(
            struct.pack("!BBHHHH", 3, int(incremental), 0, 0, self.width, self.height)
        )

    def wait_readable(self, timeout):
        """Return True once the server has sent data, False after timeout s."""
        readable, _, _ = select.select([self.sock], [], [], max(0.0, timeout))
        return bool(readable)

    def read_update(self):
        """Read one FramebufferUpdate; last_update_time is when it completed."""
        while True:
            message_type = self._read_exact(1)[0]
            if message_type == 0:
                header = self._read_exact(3)
                rectangle_count = struct.unpack("!H", header[1:3])[0]
                raw_rectangles = 0
                for _ in range(rectangle_count):
                    x, y, width, height, encoding = struct.unpack(
                        "!HHHHi", self._read_exact(12)
                    )
                    if encoding == -223:
                        self._resize(width, height)
                        continue
                    if encoding != 0:
                        raise RFBError(f"unexpected VNC encoding: {encoding}")
                    if x + width > self.width or y + height > self.height:
                        raise RFBError("VNC rectangle lies outside the framebuffer")
                    row_size = width * self.bytes_per_pixel
                    pixels = self._read_exact(row_size * height)
                    for row in range(height):
                        source = row * row_size
                        target = ((y + row) * self.width + x) * self.bytes_per_pixel
                        self.framebuffer[target : target + row_size] = pixels[
                            source : source + row_size
                        ]
                    raw_rectangles += 1
                self.last_update_time = time.monotonic()
                return raw_rectangles
            if message_type == 2:  # Bell.
                continue
            if message_type == 3:  # ServerCutText.
                length = struct.unpack("!I", self._read_exact(7)[3:7])[0]
                self._read_exact(length)
                continue
            raise RFBError(f"unexpected VNC server message: {message_type}")

    def send_key(self, keysym):
        for down in (1, 0):
            self.sock.sendall(struct.pack("!BB2xI", 4, down, keysym))

    def send_pointer(self, button_mask, x, y):
        self.sock.sendall(struct.pack("!BBHH", 5, button_mask, x, y))

    def pixel(self, x, y):
        """Return the (r, g, b) value at x, y in the server's channel ranges."""
        offset = (y * self.width + x) * self.bytes_per_pixel
        value = int.from_bytes(
            self.framebuffer[offset : offset + self.bytes_per_pixel],
            "big" if self.big_endian else "little",
        )
        return ((value >> self.red_shift) & self.red_max,
                (value >> self.green_shift) & self.green_max,
                (value >> self.blue_shift) & self.blue_max)

    def digest(self):
        return hashlib.sha256(self.framebuffer).hexdigest()

    def has_visible_content(self):
        pixel_size = self.bytes_per_pixel
        pixels = self.framebuffer
        if not pixels:
            return False
        seen = set()
        step = max(pixel_size, (len(pixels) // 32768 // pixel_size) * pixel_size)
        for offset in range(0, len(pixels) - pixel_size + 1, step):
            seen.add(bytes(pixels[offset : offset + pixel_size]))
            if len(seen) > 1:
                return True
        return False

    def close(self):
        if self.sock is not None:
            self.sock.close()


def capture_until(client, predicate, failure_message):
    while True:
        client.request_frame()
        client.read_update()
        if predicate():
            return
        if time.monotonic() >= client.deadline:
            raise RFBError(failure_message)
        time.sleep(0.1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=5900)
    parser.add_argument("--timeout", type=float, default=20.0)
    parser.add_argument("--expect-width", type=int, default=1536)
    parser.add_argument("--expect-height", type=int, default=1280)
    args = parser.parse_args()

    client = RFBClient(args.host, args.port, time.monotonic() + args.timeout)
    try:
        client.connect()
        capture_until(
            client,
            lambda: (
                client.width == args.expect_width
                and client.height == args.expect_height
                and client.has_visible_content()
            ),
            "Syborg framebuffer did not reach the expected rendered state",
        )
        x = client.width // 2
        y = client.height // 2
        client.send_pointer(0, x, y)
        client.send_pointer(1, x, y)
        client.send_pointer(0, x, y)
        client.request_frame()
        client.read_update()
        focused_digest = client.digest()

        for keysym in (ord("v"), ord("e"), ord("r"), 0xFF0D):
            client.send_key(keysym)

        capture_until(
            client,
            lambda: client.digest() != focused_digest,
            "framebuffer did not change after VNC keyboard input",
        )
        print(
            "[PASS] VNC rendered "
            f"{client.width}x{client.height} ({client.name}); keyboard input changed the framebuffer"
        )
    finally:
        client.close()


if __name__ == "__main__":
    try:
        main()
    except (OSError, RFBError) as error:
        print(f"[FAIL] {error}", file=sys.stderr)
        sys.exit(1)
