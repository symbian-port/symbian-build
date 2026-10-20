#!/usr/bin/env python3
"""Summarise guest PC samples written by QEMU_PCSAMPLE (QEMU patch 0010).

Each sample line is "<monotonic ns> <PC> <LR> <CPSR> <CONTEXTIDR> <halted>".
PCs are mapped to ROM modules through a ROMBUILD log and to functions through
the module's .sym file (ROM offset + 0x8000), or the stub ELF for the
hand-built runtime DLLs (ROM offset = ELF address). Run inside the build
container, where /epoc32 and the GCCE toolchain exist:

    python3 pcprof.py --samples out/run/latency/x/pcsample.txt \\
        --romlog out/rom/ROMBUILD.LOG --windows out/run/latency/x.json
"""

import argparse
import bisect
import collections
import json
import os
import re
import subprocess
import sys

NM = "/opt/symbian/toolchains/gcce/bin/arm-none-symbianelf-nm"
WS = os.environ.get("WORKSPACE_DIR", "/workspace")
STUB_ELFS = {"drtaeabi.dll": "drtaeabi.elf", "dfpaeabi.dll": "dfpaeabi.elf"}
MODES = {0x10: "usr", 0x11: "fiq", 0x12: "irq", 0x13: "svc", 0x17: "abt",
         0x1b: "und", 0x1f: "sys"}


def parse_romlog(path):
    """Return sorted (code_start, code_end, module_path) tuples."""
    modules = []
    current = start = None
    with open(path, encoding="latin-1") as log:
        for line in log:
            if line.startswith("Processing file "):
                current, start = line[len("Processing file "):].strip(), None
            elif current and line.startswith("Code start addr:"):
                start = int(line.split(":")[1], 16)
            elif current and start is not None and line.startswith("Code size:"):
                modules.append((start, start + int(line.split(":")[1], 16), current))
                current = None
    modules.sort()
    return modules


class Symbols:
    """Function lookup for one module, loaded on first use."""

    def __init__(self, module_path):
        self.addresses, self.names, self.bias = [], [], 0
        name = os.path.basename(module_path)
        if name in STUB_ELFS:
            source = os.path.join(WS, "out", "stubs", STUB_ELFS[name])
        else:
            source = os.path.realpath(module_path) + ".sym"
            self.bias = 0x8000
        if not os.path.exists(source):
            return
        out = subprocess.run([NM, "-n", "-C", "--defined-only", source],
                             stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                             universal_newlines=True).stdout
        for line in out.splitlines():
            parts = line.split(" ", 2)
            if len(parts) == 3 and parts[1] in "tTwW" and not parts[2].startswith("$"):
                self.addresses.append(int(parts[0], 16) & ~1)  # Thumb bit
                self.names.append(parts[2])

    def lookup(self, offset):
        address = offset + self.bias
        i = bisect.bisect_right(self.addresses, address) - 1
        return self.names[i] if i >= 0 else f"+0x{offset:x}"


class Resolver:
    def __init__(self, romlog):
        self.modules = parse_romlog(romlog)
        self.starts = [m[0] for m in self.modules]
        self.symbols = {}

    def module(self, pc):
        i = bisect.bisect_right(self.starts, pc) - 1
        if i >= 0 and pc < self.modules[i][1]:
            return self.modules[i]
        return None

    def resolve(self, pc):
        """Return (module name, function name) for a PC."""
        found = self.module(pc)
        if not found:
            return (f"<0x{pc >> 16:04x}xxxx>", "?")
        start, _, path = found
        if path not in self.symbols:
            self.symbols[path] = Symbols(path)
        return (os.path.basename(path), self.symbols[path].lookup(pc - start))


def read_samples(path):
    with open(path) as samples:
        for line in samples:
            fields = line.split()
            if len(fields) == 6:
                yield (int(fields[0]), int(fields[1], 16), int(fields[2], 16),
                       int(fields[3], 16), int(fields[4], 16), fields[5] == "1")


def load_windows(path, names):
    with open(path) as report:
        windows = json.load(report).get("windows", [])
    if names:
        windows = [w for w in windows if any(re.search(n, w["name"]) for n in names)]
    return windows


def percent(count, total):
    return f"{100.0 * count / total:5.1f}%" if total else "  n/a"


def report(title, samples, resolver, top):
    total = len(samples)
    busy = [s for s in samples if not s[5]]
    print(f"\n=== {title}: {total} samples, idle {percent(total - len(busy), total)} ===")
    if not busy:
        return
    modes = collections.Counter(MODES.get(s[3] & 0x1f, hex(s[3] & 0x1f)) for s in busy)
    print("busy by mode: " + ", ".join(f"{m} {percent(n, len(busy))}"
                                       for m, n in modes.most_common()))

    modules, functions, callers = (collections.Counter(), collections.Counter(),
                                   collections.defaultdict(collections.Counter))
    asid_modules = collections.defaultdict(collections.Counter)
    for _, pc, lr, cpsr, context, _ in busy:
        module, function = resolver.resolve(pc)
        modules[module] += 1
        functions[(module, function)] += 1
        callers[(module, function)][resolver.resolve(lr & ~1)] += 1
        if cpsr & 0x1f == 0x10 and module.endswith(".exe"):
            asid_modules[context & 0xff][module] += 1

    print(f"\n{'busy %':>7}  module")
    for module, n in modules.most_common(top):
        print(f"{percent(n, len(busy)):>7}  {module}")
    print(f"\n{'busy %':>7}  function (top callers via LR)")
    for (module, function), n in functions.most_common(top):
        print(f"{percent(n, len(busy)):>7}  {module}: {function}")
        for (caller_module, caller), m in callers[(module, function)].most_common(2):
            print(f"{'':>11}<- {percent(m, n)} {caller_module}: {caller}")

    asids = collections.Counter(s[4] & 0xff for s in busy)
    print(f"\n{'busy %':>7}  ASID (largest user-mode .exe)")
    for asid, n in asids.most_common(8):
        owner = asid_modules[asid].most_common(1)
        print(f"{percent(n, len(busy)):>7}  {asid:3d} {owner[0][0] if owner else '-'}")


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--samples", required=True)
    parser.add_argument("--romlog", default=os.path.join(WS, "out/rom/ROMBUILD.LOG"))
    parser.add_argument("--windows", help="system-latency.py JSON with measurement windows")
    parser.add_argument("--window", action="append", default=[], metavar="REGEX",
                        help="only windows whose name matches (repeatable)")
    parser.add_argument("--top", type=int, default=25)
    args = parser.parse_args()

    resolver = Resolver(args.romlog)
    samples = list(read_samples(args.samples))
    if not args.windows:
        report("all samples", samples, resolver, args.top)
        return
    groups = collections.OrderedDict()
    for window in load_windows(args.windows, args.window):
        # Repeated interactions of one scenario share a name; pool them.
        groups.setdefault(window["name"], []).append((window["start_ns"], window["end_ns"]))
    for name, spans in groups.items():
        selected = [s for s in samples if any(a <= s[0] <= b for a, b in spans)]
        report(f"{name} ({len(spans)} windows)", selected, resolver, args.top)


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        sys.exit(0)
