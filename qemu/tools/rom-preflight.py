#!/usr/bin/env python3
"""Validate and normalize a flattened Symbian ROM definition.

The historical StemKit OBY was generated on a case-insensitive filesystem.
This tool resolves every input to its real Linux spelling, rejects destination
collisions, and checks the E32 import graph before rombuild is allowed to run.
"""

import argparse
import concurrent.futures
import os
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path


ENTRY_RE = re.compile(
    r"^(?P<prefix>\s*(?:primary|secondary|extension|variant|device|file|data)"
    r"(?:\[[^]]+\])?\s*=\s*)(?P<source>[^\s\"]+)(?P<suffix>\s+\"?[^\"\s]+\"?.*)$",
    re.IGNORECASE,
)
DEST_RE = re.compile(r"^\s*(?:primary|secondary|extension|variant|device|file|data)"
                     r"(?:\[[^]]+\])?\s*=\s*[^\s\"]+\s+\"?([^\"\s]+)", re.I)
IMPORT_RE = re.compile(r"^\d+ imports from (\S+)$", re.MULTILINE)
E32_SUFFIXES = {".exe", ".dll", ".fsy", ".ldd", ".pdd", ".prt", ".ani"}


def canonical_module(name: str) -> str:
    name = name.replace("\\", "/").rsplit("/", 1)[-1].lower()
    stem, suffix = os.path.splitext(name)
    stem = re.sub(r"\{[^}]*\}|\[[^]]*\]", "", stem)
    return stem + suffix


_CASE_INDEX = None

def get_case_index():
    global _CASE_INDEX
    if _CASE_INDEX is None:
        _CASE_INDEX = {}
        for r in ["/epoc32/release/armv5/urel", "/epoc32/data", "/epoc32/rombuild", "/epoc32/winscw"]:
            if os.path.isdir(r):
                for directory, dirs, files in os.walk(r):
                    for name in dirs + files:
                        actual = os.path.join(directory, name)
                        _CASE_INDEX[actual.lower()] = actual
    return _CASE_INDEX

def resolve_case_fast(path: str) -> str:
    path = os.path.normpath(path.replace("\\", "/").replace("DEBUG_DIR", "urel"))
    if os.path.exists(path):
        return path
    idx = get_case_index()
    res = idx.get(path.lower())
    if res:
        return res
    root = "/" + path.lstrip("/").split("/", 1)[0]
    if root not in ("/epoc32", "") and os.path.isdir(root):
        for directory, dirs, files in os.walk(root):
            for name in dirs + files:
                actual = os.path.join(directory, name)
                idx[actual.lower()] = actual
        return idx.get(path.lower(), path)
    return path


def check_e32_imports(entry, modules):
    number, source, destination = entry
    result = subprocess.run(
        ["elf2e32", "--dump=i", f"--e32input={source}"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        universal_newlines=True,
        check=False,
    )
    errors = []
    if not (result.returncode and not IMPORT_RE.search(result.stdout)):
        for imported in IMPORT_RE.findall(result.stdout):
            module = canonical_module(imported)
            if module not in modules:
                errors.append((number, destination, imported))
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("oby", type=Path)
    parser.add_argument("--resolve-case", action="store_true",
                        help="rewrite source paths to their actual Linux spelling")
    parser.add_argument("--skip-imports", action="store_true")
    args = parser.parse_args()

    lines = args.oby.read_text(encoding="utf-8", errors="replace").splitlines(True)
    entries = []
    destinations = defaultdict(list)
    missing = []
    rewritten = 0

    for number, line in enumerate(lines, 1):
        if re.match(r"^\s*REM(?:\s|$)", line, re.I):
            continue
        match = ENTRY_RE.match(line.rstrip("\r\n"))
        if not match:
            continue
        source = os.path.normpath(match.group("source").replace("\\", "/").replace("DEBUG_DIR", "urel"))
        dest_match = DEST_RE.match(line)
        if not dest_match:
            continue
        destination = dest_match.group(1).replace("\\", "/")
        destinations[destination.lower()].append(number)

        actual = source if os.path.exists(source) else resolve_case_fast(source)
        if not os.path.exists(actual):
            missing.append((number, source))
        elif args.resolve_case and actual != match.group("source"):
            newline = "\n" if line.endswith("\n") else ""
            lines[number - 1] = match.group("prefix") + actual + match.group("suffix") + newline
            rewritten += 1
        entries.append((number, actual, destination))

    duplicates = {name: nums for name, nums in destinations.items() if len(nums) > 1}
    if duplicates:
        print("[!] duplicate ROM destinations:", file=sys.stderr)
        for name, numbers in sorted(duplicates.items()):
            print(f"  {name}: lines {', '.join(map(str, numbers))}", file=sys.stderr)

    if missing:
        print(f"[!] {len(missing)} ROM input(s) are missing:", file=sys.stderr)
        for number, source in missing[:100]:
            print(f"  line {number}: {source}", file=sys.stderr)
        if len(missing) > 100:
            print(f"  ... and {len(missing) - 100} more", file=sys.stderr)

    if args.resolve_case and rewritten:
        args.oby.write_text("".join(lines), encoding="utf-8")

    import_errors = []
    if not missing and not duplicates and not args.skip_imports:
        modules = {canonical_module(Path(destination).name) for _, _, destination in entries}
        for line in lines:
            if re.match(r"^\s*REM(?:\s|$)", line, re.I):
                continue
            alias = re.match(r"^\s*alias\s+\S+\s+(\S+)", line, re.I)
            if alias:
                modules.add(canonical_module(alias.group(1)))

        e32_entries = [
            (num, src, dst) for num, src, dst in entries
            if dst.lower().startswith("sys/bin/") and Path(src).suffix.lower() in E32_SUFFIXES
        ]
        with concurrent.futures.ThreadPoolExecutor(max_workers=16) as pool:
            futures = [pool.submit(check_e32_imports, e, modules) for e in e32_entries]
            for f in concurrent.futures.as_completed(futures):
                import_errors.extend(f.result())

    if import_errors:
        print(f"[!] {len(import_errors)} unresolved E32 import(s):", file=sys.stderr)
        for number, destination, imported in import_errors[:100]:
            print(f"  line {number}: {destination} -> {imported}", file=sys.stderr)
        if len(import_errors) > 100:
            print(f"  ... and {len(import_errors) - 100} more", file=sys.stderr)

    if missing or duplicates or import_errors:
        return 1
    print(f"[+] ROM preflight passed: {len(entries)} inputs, "
          f"{len(destinations)} unique destinations, {rewritten} case fix(es)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
