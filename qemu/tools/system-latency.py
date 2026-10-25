#!/usr/bin/env python3
"""Measure input-to-redraw latency on the Syborg full-system ROM over RFB.

Run by qemu/scripts/system-latency.sh after it has booted the system ROM.
Each interaction waits for a quiet screen, sends one input event and times
the first framebuffer update that shows the expected result (latency) and
the last update before the screen goes quiet again (settle). Scenarios:

  launcher-arrow           Right/Left moves the launcher highlight
  helloworld-menu-open     Options opens HelloWorldBasic's menu
  helloworld-menu-close    Cancel closes it again
  weatherinfo-menu-open    the same for the Qt WeatherInfo demo
  weatherinfo-menu-select  picking Helsinki closes it and redraws the view
  <app>-launch / <app>-exit  one sample each, for reference

Results go to a JSON file with per-sample values, summaries and the
CLOCK_MONOTONIC windows that pcprof.py uses. `--compare A.json B.json`
prints the median and p90 change between two runs.
"""

import argparse
import importlib.util
import json
import os
import re
import socket
import statistics
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, HERE / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


smoke = load("system_vnc_smoke", "system-vnc-smoke.py")
RFBClient, RFBError = smoke.RFBClient, smoke.RFBError

QUIET_S = 0.15          # no update for this long means the screen is idle
MENU_MIN_BLACK = 40      # black text samples that mean the menu is open
METRICS = ("latency_ms", "settle_ms", "serial_bytes", "throws", "cpu_ms")


def now_ns():
    return int(time.monotonic() * 1e9)


class Qemu:
    """Host-side counters for the QEMU process and its monitor socket."""

    def __init__(self, monitor_path):
        self.pid = self._find_pid()
        self.monitor_path = monitor_path
        self.ticks_per_s = os.sysconf("SC_CLK_TCK")

    @staticmethod
    def _find_pid():
        for entry in os.listdir("/proc"):
            if entry.isdigit():
                try:
                    if Path(f"/proc/{entry}/comm").read_text().strip() == "qemu-system-arm":
                        return int(entry)
                except OSError:
                    continue
        return None

    def cpu_ms(self):
        if self.pid is None:
            return 0.0
        fields = Path(f"/proc/{self.pid}/stat").read_text().rsplit(")", 1)[1].split()
        return (int(fields[11]) + int(fields[12])) * 1000.0 / self.ticks_per_s

    def jit_stats(self):
        """Parse the counters from the monitor's "info jit"."""
        if not self.monitor_path:
            return {}
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(5)
        try:
            sock.connect(self.monitor_path)
            self._read_prompt(sock)
            sock.sendall(b"info jit\n")
            text = self._read_prompt(sock)
        except OSError:
            return {}
        finally:
            sock.close()
        stats = {}
        for line in text.splitlines():
            match = re.match(r"^((?:TLB|TB|host)[A-Za-z0-9 ]*?)\s+(-?\d+)\s*$", line.strip())
            if match:
                stats[match.group(1)] = int(match.group(2))
        return stats

    @staticmethod
    def _read_prompt(sock):
        data = b""
        while not data.endswith(b"(qemu) "):
            chunk = sock.recv(65536)
            if not chunk:
                break
            data += chunk
        return data.decode("latin-1")


class SerialLog:
    def __init__(self, path):
        self.path = path

    def size(self):
        try:
            return self.path.stat().st_size
        except FileNotFoundError:
            return 0

    def since(self, offset):
        with open(self.path, "rb") as log:
            log.seek(offset)
            return log.read().decode("utf-8", "replace")


class Harness:
    def __init__(self, args):
        self.args = args
        self.scale = args.scale
        self.client = RFBClient("127.0.0.1", args.port, time.monotonic() + args.timeout)
        self.serial = SerialLog(args.serial_log)
        self.qemu = Qemu(args.monitor)
        self.results = {}
        self.windows = []

    # -- framebuffer predicates -------------------------------------------

    def black_samples(self, rect, step=2):
        """Count pure-black native pixels on a step grid inside rect.

        Uses whole rows of 32-bit pixels instead of pixel() so a menu check
        costs a few ms rather than tens of ms per update.
        """
        client = self.client
        if client.bytes_per_pixel != 4:
            return smoke.content_samples(client, self.scale, (rect, smoke.pure_black))
        mask = ((client.red_max << client.red_shift) | (client.green_max << client.green_shift)
                | (client.blue_max << client.blue_shift))
        pixels = memoryview(client.framebuffer).cast("I")
        x0, y0, x1, y1 = rect
        count = 0
        for y in range(y0, y1, step):
            row = (y * self.scale) * client.width
            for value in pixels[row + x0 * self.scale:row + x1 * self.scale:step * self.scale]:
                if not value & mask:
                    count += 1
        return count

    def menu_open(self):
        return self.black_samples(smoke.MENU_TEXT_RECT) >= MENU_MIN_BLACK

    def menu_closed(self):
        return self.black_samples(smoke.MENU_TEXT_RECT) == 0

    # -- RFB helpers -------------------------------------------------------

    def read_pending(self, timeout):
        """Keep one incremental request outstanding; read one update if it
        arrives within timeout. Returns its completion time or None."""
        self.client.request_frame(incremental=True)
        if not self.client.wait_readable(timeout):
            return None
        self.client.read_update()
        return self.client.last_update_time

    def wait_quiet(self, quiet=QUIET_S, limit=10.0):
        """Wait until no update arrives for `quiet` seconds. Returns the
        time of the last update seen, or None if the screen never settled."""
        end = time.monotonic() + limit
        last = None
        while time.monotonic() < end:
            arrived = self.read_pending(quiet)
            if arrived is None:
                return last if last is not None else time.monotonic()
            last = arrived
        return None

    def update_until(self, condition, message, limit=None):
        end = time.monotonic() + (limit or self.args.timeout)
        while time.monotonic() < end:
            if condition():
                return
            self.read_pending(min(0.5, max(0.0, end - time.monotonic())))
        if condition():
            return
        raise RFBError(message)

    # -- measurement -------------------------------------------------------

    def measure(self, name, action, predicate, limit=15.0):
        quiet = self.wait_quiet() is not None
        serial_before = self.serial.size()
        cpu_before = self.qemu.cpu_ms()
        start = time.monotonic()
        start_ns = now_ns()
        action()
        latency = None
        last_frame = start
        while time.monotonic() < start + limit:
            # Poll as well as wait for frames: a predicate can also depend on
            # serial output that arrives after the last redraw. Latency is
            # still the time of the frame that first satisfies it.
            arrived = self.read_pending(min(0.1, start + limit - time.monotonic()))
            if arrived is not None:
                last_frame = arrived
            if predicate():
                latency = last_frame - start
                break
        if latency is None:
            raise RFBError(f"{name}: expected redraw did not appear within {limit:.0f} s")
        settled = self.wait_quiet(limit=limit)
        end_ns = now_ns()
        text = self.serial.since(serial_before)
        sample = {
            "latency_ms": round(latency * 1000.0, 1),
            "settle_ms": round(((settled or time.monotonic()) - start) * 1000.0, 1),
            "serial_bytes": self.serial.size() - serial_before,
            "throws": text.count("[DRT] throw"),
            "cpu_ms": round(self.qemu.cpu_ms() - cpu_before, 1),
            "quiet_before": quiet,
        }
        self.results.setdefault(name, []).append(sample)
        self.windows.append({"name": name, "start_ns": start_ns, "end_ns": end_ns})
        return sample

    def scenario(self, name, body):
        stats_before = self.qemu.jit_stats()
        print(f"--- {name}", flush=True)
        body()
        stats_after = self.qemu.jit_stats()
        delta = {k: stats_after[k] - stats_before.get(k, 0)
                 for k in stats_after if not k.startswith("TB count")}
        if delta:
            self.results.setdefault("_jit", {})[name] = delta

    # -- scenarios ---------------------------------------------------------

    def boot(self):
        self.client.connect()
        scale = self.scale
        self.update_until(
            lambda: (self.client.width == smoke.SCREEN_WIDTH * scale
                     and self.client.height == smoke.SCREEN_HEIGHT * scale
                     and smoke.launcher_on_screen(self.client, scale)
                     and "[SYBORGSHELL] READY" in self.serial.since(0)),
            "launcher did not reach its rendered READY state")
        # Let first-boot work (AppArc scans, splash teardown) finish.
        self.wait_quiet(quiet=2.0, limit=60.0)
        self.selected = 0
        # Host CPU of an idle launcher, with a VNC request outstanding as an
        # interactive viewer keeps one: the cost of the refresh ticks.
        cpu_before, start = self.qemu.cpu_ms(), time.monotonic()
        self.read_pending(5.0)
        self.idle_cpu_percent = round(
            (self.qemu.cpu_ms() - cpu_before) / ((time.monotonic() - start) * 10.0), 1)

    def launcher_arrow(self):
        for rep in range(self.args.reps):
            key, column = (0xFF53, 1) if rep % 2 == 0 else (0xFF51, 0)
            self.measure("launcher-arrow", lambda: self.client.send_key(key),
                         lambda: smoke.tile_selected(self.client, self.scale, column))
        self.selected = 0 if self.args.reps % 2 == 0 else 1

    def app_menus(self, caption, label, marker, close_name, close_point):
        client, scale = self.client, self.scale
        index = smoke.app_index(self.serial.since(0), caption)
        check = smoke.content_check(caption)
        since = self.serial.size()
        smoke.move_selection(client, self.selected, index)
        self.selected = index
        self.wait_quiet()

        def launched():
            return (marker in self.serial.since(since)
                    and smoke.content_samples(client, scale, check) >= smoke.MIN_CONTENT_SAMPLES)
        self.measure(f"{label}-launch", lambda: client.send_key(0xFF0D), launched, limit=120.0)
        self.update_until(
            lambda: smoke.content_samples(client, scale, (smoke.RIGHT_SOFTKEY_LABEL, smoke.softkey_label_pixel)) >= 10,
            f"{caption} did not label its right softkey")

        for _ in range(self.args.menu_reps):
            self.measure(f"{label}-menu-open",
                         lambda: smoke.tap(client, scale, smoke.LEFT_SOFTKEY), self.menu_open)
            self.measure(f"{label}-{close_name}",
                         lambda: smoke.tap(client, scale, close_point), self.menu_closed)
            # A tap that lands on the application's own softkeys instead of
            # the menu would exit it, and later taps would hit launcher tiles.
            if "[SYBORGSHELL] FOREGROUND" in self.serial.since(since):
                raise RFBError(f"{caption} left the foreground during its menu scenario")

        exiting = self.serial.size()
        self.measure(f"{label}-exit", lambda: smoke.tap(client, scale, smoke.RIGHT_SOFTKEY),
                     lambda: ("[SYBORGSHELL] FOREGROUND" in self.serial.since(exiting)
                              and smoke.launcher_in_front(client, scale)), limit=60.0)

    def run(self):
        self.boot()
        wanted = self.args.scenario
        if "launcher" in wanted:
            self.scenario("launcher", self.launcher_arrow)
        if "helloworld" in wanted:
            self.scenario("helloworld", lambda: self.app_menus(
                "HelloWorld", "helloworld", "[HELLOWORLDBASIC] READY",
                "menu-close", smoke.RIGHT_SOFTKEY))
        if "weatherinfo" in wanted:
            # Qt's menu draws no Cancel softkey: the right softkey position
            # is still WeatherInfo's Exit. Pick the third row (Helsinki), as
            # the smoke test does, which closes the menu and redraws.
            self.scenario("weatherinfo", lambda: self.app_menus(
                "weatherinfo", "weatherinfo", "[WEATHERINFO] READY offline=1",
                "menu-select", smoke.MENU_THIRD_ROW))
        self.client.close()

    def report(self):
        scenarios = {}
        for name, samples in self.results.items():
            if name.startswith("_"):
                continue
            scenarios[name] = {"samples": samples, "summary": summarise(samples)}
        return {
            "label": self.args.label,
            "scale": self.scale,
            "idle_cpu_percent": getattr(self, "idle_cpu_percent", None),
            "env": {k: os.environ.get(k) for k in
                    ("QEMU_GUI_REFRESH_MS", "QEMU_VNC_REFRESH_MS", "QEMU_PCSAMPLE")},
            "scenarios": scenarios,
            "jit": self.results.get("_jit", {}),
            "windows": self.windows,
        }


def percentile(values, fraction):
    ordered = sorted(values)
    index = min(len(ordered) - 1, max(0, int(round(fraction * (len(ordered) - 1)))))
    return ordered[index]


def summarise(samples):
    summary = {"n": len(samples)}
    for metric in METRICS:
        values = [s[metric] for s in samples]
        summary[metric] = {"median": statistics.median(values),
                           "p90": percentile(values, 0.9), "max": max(values)}
    return summary


def print_summary(report):
    print(f"\nidle QEMU host CPU: {report.get('idle_cpu_percent')}%")
    print(f"\n{'scenario':<24}{'n':>3} {'latency med/p90 ms':>20} {'settle med':>11}"
          f" {'serial B':>9} {'throws':>7} {'cpu ms':>7}")
    for name, data in report["scenarios"].items():
        s = data["summary"]
        print(f"{name:<24}{s['n']:>3} {s['latency_ms']['median']:>10.1f}/{s['latency_ms']['p90']:<9.1f}"
              f" {s['settle_ms']['median']:>11.1f} {s['serial_bytes']['median']:>9.0f}"
              f" {s['throws']['median']:>7.0f} {s['cpu_ms']['median']:>7.0f}")
    for name, delta in report.get("jit", {}).items():
        flushes = {k: v for k, v in delta.items() if k.startswith("TLB flush") and v}
        print(f"jit {name}: " + ", ".join(f"{k}={v}" for k, v in sorted(flushes.items())))


def compare(path_a, path_b):
    a, b = (json.loads(Path(p).read_text()) for p in (path_a, path_b))
    print(f"{'scenario':<24} {'metric':<13} {a['label'][:16]:>16} {b['label'][:16]:>16} {'change':>8}")
    for name in a["scenarios"]:
        if name not in b["scenarios"]:
            continue
        for metric in ("latency_ms", "settle_ms", "serial_bytes", "cpu_ms"):
            for stat in ("median", "p90"):
                old = a["scenarios"][name]["summary"][metric][stat]
                new = b["scenarios"][name]["summary"][metric][stat]
                change = f"{100.0 * (new - old) / old:+.0f}%" if old else "-"
                print(f"{name:<24} {metric + ' ' + stat:<13} {old:>16.1f} {new:>16.1f} {change:>8}")


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--compare", nargs=2, metavar=("A.json", "B.json"))
    parser.add_argument("--serial-log", type=Path)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--label", default="run")
    parser.add_argument("--monitor", help="QEMU monitor unix socket for info jit")
    parser.add_argument("--port", type=int, default=5900)
    parser.add_argument("--scale", type=int, default=1)
    parser.add_argument("--reps", type=int, default=30, help="launcher arrow presses")
    parser.add_argument("--menu-reps", type=int, default=10, help="menu open/close pairs per app")
    parser.add_argument("--scenario", action="append",
                        choices=("launcher", "helloworld", "weatherinfo"))
    parser.add_argument("--timeout", type=float, default=180.0)
    args = parser.parse_args()

    if args.compare:
        compare(*args.compare)
        return
    if not args.serial_log or not args.out:
        parser.error("--serial-log and --out are required for a measurement")
    args.scenario = args.scenario or ["launcher", "helloworld", "weatherinfo"]

    harness = Harness(args)
    try:
        harness.run()
    finally:
        report = harness.report()
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(report, indent=1))
        print_summary(report)
        print(f"\nwrote {args.out}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RFBError) as error:
        print(f"[FAIL] {error}", file=sys.stderr)
        sys.exit(1)
